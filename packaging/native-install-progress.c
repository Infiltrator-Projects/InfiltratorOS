// SPDX-License-Identifier: GPL-3.0-or-later
#define _GNU_SOURCE
#include <limits.h>
#include <gtk/gtk.h>
#include <sys/file.h>
#include <fcntl.h>
#include <unistd.h>
#include <pango/pangocairo.h>
#include <pango/pangofc-font.h>
#include <pango/pangofc-fontmap.h>
#include <fontconfig/fontconfig.h>
#include "infiltratr/design.h"
#include "native-progress-count.h"
#include <errno.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { METRIC_READY, METRIC_RUNNING, METRIC_QUEUED, METRIC_FAILED, METRIC_COUNT };
enum { CHIP_RESOURCES, CHIP_BOOT, CHIP_COMPONENTS, CHIP_VERIFY, CHIP_COUNT };

typedef struct {
    GtkWidget *window;
    GtkWidget *title;
    GtkWidget *stage;
    GtkWidget *detail;
    GtkWidget *bar;
    GtkWidget *percent;
    GtkWidget *metrics;
    GtkWidget *metric_values[METRIC_COUNT];
    GtkWidget *close_button;
    GtkWidget *chips[CHIP_COUNT];
    GtkWidget *chip_marks[CHIP_COUNT];
    GtkWidget *chip_spinners[CHIP_COUNT];
    int chip_states[CHIP_COUNT];
    char status_path[4096];
    gboolean ready_notified;
    guint close_timer_id;
} Ui;

static void set_progress(Ui *ui, double fraction)
{
    if (fraction < 0.0) {
        gtk_widget_hide(ui->percent);
        gtk_progress_bar_pulse(GTK_PROGRESS_BAR(ui->bar));
        return;
    }
    char text[16];
    snprintf(text, sizeof(text), "%d%%", (int)(fraction * 100.0));
    gtk_label_set_text(GTK_LABEL(ui->percent), text);
    gtk_widget_show(ui->percent);
    gtk_progress_bar_set_fraction(GTK_PROGRESS_BAR(ui->bar), fraction);
}

static void set_detail(Ui *ui, const char *text)
{
    gtk_label_set_text(GTK_LABEL(ui->detail), text);
    gtk_widget_set_visible(ui->detail, text[0] != '\0');
}

static void set_metrics(Ui *ui, int ready, int total, int running, int queued, int failed)
{
    char values[METRIC_COUNT][24];
    snprintf(values[METRIC_READY], sizeof(values[METRIC_READY]), "%d / %d", ready, total);
    snprintf(values[METRIC_RUNNING], sizeof(values[METRIC_RUNNING]), "%d", running);
    snprintf(values[METRIC_QUEUED], sizeof(values[METRIC_QUEUED]), "%d", queued);
    snprintf(values[METRIC_FAILED], sizeof(values[METRIC_FAILED]), "%d", failed);
    for (int i = 0; i < METRIC_COUNT; ++i)
        gtk_label_set_text(GTK_LABEL(ui->metric_values[i]), values[i]);
    GtkStyleContext *failure = gtk_widget_get_style_context(ui->metric_values[METRIC_FAILED]);
    if (failed) gtk_style_context_add_class(failure, "has-failure");
    else gtk_style_context_remove_class(failure, "has-failure");
    gtk_widget_show(ui->metrics);
}

static void cancel_success_close(Ui *ui)
{
    if (ui->close_timer_id != 0U) {
        g_source_remove(ui->close_timer_id);
        ui->close_timer_id = 0U;
    }
}

static gboolean close_after_success(gpointer data)
{
    Ui *ui = data;
    ui->close_timer_id = 0U;
    if (GTK_IS_WIDGET(ui->window)) gtk_widget_destroy(ui->window);
    return G_SOURCE_REMOVE;
}

/* The run outcome remains after successful cleanup of the per-run manifests.
 * Match the recorded stage exactly; never read another installation's result. */
static int finished_run_outcome(const char *status_path, int *total)
{
    char aborted[4096];
    *total = 0;
    if (snprintf(aborted, sizeof(aborted), "%s/../early-failed", status_path) < (int)sizeof(aborted) &&
        g_file_test(aborted, G_FILE_TEST_IS_REGULAR)) return 2;
    if (snprintf(aborted, sizeof(aborted), "%s/../FAILED", status_path) < (int)sizeof(aborted) &&
        g_file_test(aborted, G_FILE_TEST_IS_REGULAR)) return 2;
    FILE *file = fopen("/System/Installation/Records/last-provision.status", "r");
    if (!file) return 0;
    char state[64], stage[4096], expected[4096], count[64];
    *total = 0;
    const int valid = fgets(state, sizeof(state), file) != NULL &&
                      fgets(stage, sizeof(stage), file) != NULL;
    if (valid && fgets(count, sizeof(count), file) && strncmp(count, "total=", 6) == 0) {
        char *end = NULL;
        const long value = strtol(count + 6, &end, 10);
        if (value > 0 && value <= INT_MAX &&
            end != NULL && strcmp(end, "\n") == 0) *total = (int)value;
    }
    (void)fclose(file);
    if (!valid || strncmp(stage, "stage=", 6) != 0) return 0;
    const size_t length = strlen(stage);
    if (length < 8 || stage[length - 1] != '\n') return 0;
    stage[length - 1] = '\0';
    if (snprintf(expected, sizeof(expected), "%s/status", stage + 6) >=
            (int)sizeof(expected) || strcmp(expected, status_path) != 0) return 0;
    if (strcmp(state, "state=complete\n") == 0) return 1;
    if (strcmp(state, "state=failed\n") == 0) return 2;
    if (strcmp(state, "state=timeout\n") == 0) return 3;
    // A running supervisor retains the provision lock, inherited by the
    // dispatcher and its workers. A free lock after supervisor launch means
    // no cooperating writer remains. Do not infer this during dpkg unpack.
    if (snprintf(aborted, sizeof(aborted), "%s/../supervisor-started", status_path) < (int)sizeof(aborted) &&
        g_file_test(aborted, G_FILE_TEST_IS_REGULAR)) {
        int fd = open("/System/Installation/Locks/provision.lock", O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
        if (fd >= 0) {
            int available = flock(fd, LOCK_SH | LOCK_NB);
            if (available == 0) (void)flock(fd, LOCK_UN);
            (void)close(fd);
            if (available == 0) return 2;
        }
    }
    return 0;
}

/* The preparation substeps share one indicator. A failed BOOT remains
 * visible while independent hosted components continue. */
static void update_phase_chips(Ui *ui, NativeProgressPhase phase, int outcome,
                               const NativeProgressSummary *jobs)
{
    int current = phase == NATIVE_PHASE_VERIFYING ? CHIP_VERIFY :
                  phase == NATIVE_PHASE_COMPONENTS ? CHIP_COMPONENTS :
                  phase == NATIVE_PHASE_BOOT ? CHIP_BOOT : CHIP_RESOURCES;
    for (int i = 0; i < CHIP_COUNT; ++i) {
        int state = outcome == 1 || i < current ? 2 : i == current ? (outcome > 1 ? 3 : 1) : 0;
        if (outcome != 1 && ((i == CHIP_BOOT && jobs->boot_failed) ||
                             (i == CHIP_COMPONENTS && jobs->failed > jobs->boot_failed)))
            state = 3;
        if (ui->chip_states[i] == state) continue;
        ui->chip_states[i] = state;
        GtkStyleContext *style = gtk_widget_get_style_context(ui->chips[i]);
        const char *classes[] = {"phase-pending", "phase-active", "phase-complete", "phase-failed"};
        for (size_t j = 0; j < G_N_ELEMENTS(classes); ++j)
            gtk_style_context_remove_class(style, classes[j]);
        gtk_style_context_add_class(style, classes[state]);
        gtk_label_set_text(GTK_LABEL(ui->chip_marks[i]), state == 2 ? "✓" : state == 3 ? "!" : "○");
        gtk_widget_set_visible(ui->chip_marks[i], state != 1);
        gtk_widget_set_visible(ui->chip_spinners[i], state == 1);
        if (state == 1) gtk_spinner_start(GTK_SPINNER(ui->chip_spinners[i]));
        else gtk_spinner_stop(GTK_SPINNER(ui->chip_spinners[i]));
        const char *tips[] = {"Pending", "In progress", "Completed", "Failed"};
        gtk_widget_set_tooltip_text(ui->chips[i], tips[state]);
        atk_object_set_description(gtk_widget_get_accessible(ui->chips[i]), tips[state]);
    }
}

static const char *preparation_activity(NativeProgressPhase phase)
{
    switch (phase) {
    case NATIVE_PHASE_UNPACKING: return "Installing packaged fonts and system resources…";
    case NATIVE_PHASE_FONTS: return "Verifying and registering system fonts…";
    case NATIVE_PHASE_ICONS: return "Checking and installing the shared icons…";
    case NATIVE_PHASE_BOOT: return "Configuring Plymouth and checking boot files…";
    case NATIVE_PHASE_COMPONENTS: return "Preparing native components…";
    case NATIVE_PHASE_VERIFYING: return "Verifying installed components…";
    default: return "Preparing the installation environment…";
    }
}

static gboolean refresh_status(gpointer data)
{
    Ui *ui = data;
    int final_total = 0;
    const int outcome = finished_run_outcome(ui->status_path, &final_total);
    const NativeProgressPhase phase = native_progress_phase(ui->status_path);
    NativeProgressSummary jobs = {0};
    if (outcome != 1) native_progress_summary(ui->status_path, &jobs);
    update_phase_chips(ui, phase, outcome, &jobs);
    if (jobs.total)
        set_metrics(ui, jobs.complete, jobs.total, jobs.running, jobs.queued, jobs.failed);
    else
        gtk_widget_hide(ui->metrics);
    if (outcome == 1) {
        gtk_label_set_text(GTK_LABEL(ui->title), "Upgrade complete");
        gtk_label_set_text(GTK_LABEL(ui->stage), "All selected components are ready.");
        set_detail(ui, "");
        set_progress(ui, 1.0);
        if (final_total > 0) set_metrics(ui, final_total, final_total, 0, 0, 0);
        gtk_widget_show(ui->close_button);
        if (!ui->close_timer_id) ui->close_timer_id = g_timeout_add_seconds(8U, close_after_success, ui);
        return G_SOURCE_REMOVE;
    }

    char detail[512] = {0};
    if (jobs.failed)
        snprintf(detail, sizeof(detail), "Failed component · %s  |  Logs in /System/Installation/Recovery", jobs.first_failure);
    else if (outcome > 1)
        snprintf(detail, sizeof(detail), "Logs in /System/Installation/Recovery");
    set_detail(ui, detail);
    if (outcome > 1) {
        gtk_label_set_text(GTK_LABEL(ui->title),
                           outcome == 2 ? "Upgrade needs attention" : "Upgrade timed out");
        gtk_label_set_text(GTK_LABEL(ui->stage), "Review the installation logs.");
        gtk_widget_hide(ui->percent);
        gtk_progress_bar_set_fraction(GTK_PROGRESS_BAR(ui->bar),
            jobs.total ? (double)jobs.complete / jobs.total : 0.0);
        gtk_widget_show(ui->close_button);
        return G_SOURCE_REMOVE;
    }

    gtk_widget_hide(ui->close_button);
    // Job progress is provisional until the supervisor publishes success.
    const gboolean verifying = phase == NATIVE_PHASE_VERIFYING ||
        (jobs.total && jobs.complete + jobs.failed == jobs.total);
    set_progress(ui, jobs.total && !verifying ? MIN(jobs.fraction, 0.99) : -1.0);
    const char *title = verifying ? "Verifying installation" :
                        phase == NATIVE_PHASE_BOOT ? "Configuring boot" :
                        phase == NATIVE_PHASE_COMPONENTS ? "Installing components" :
                        "Preparing system resources";
    gtk_label_set_text(GTK_LABEL(ui->title), title);
    if (verifying) {
        gtk_label_set_text(GTK_LABEL(ui->stage), "Waiting for the verified final installation result");
    } else if (jobs.active[0]) {
        char activity[512];
        for (char *p = jobs.active; *p; ++p) {
            if (*p == '-') *p = ' ';
            else if (p == jobs.active || p[-1] == ' ') *p = g_ascii_toupper(*p);
        }
        snprintf(activity, sizeof(activity), "%s · %s", jobs.active, jobs.activity);
        gtk_label_set_text(GTK_LABEL(ui->stage), activity);
    } else gtk_label_set_text(GTK_LABEL(ui->stage), preparation_activity(phase));
    return G_SOURCE_CONTINUE;
}

static void close_clicked(GtkButton *button, gpointer data)
{
    (void)button;
    Ui *ui = data;
    cancel_success_close(ui);
    gtk_widget_destroy(ui->window);
}


/* Check the files that Pango actually selects for the roles in the GTK CSS. */
static bool required_fonts_visible(const char *directory)
{
    static const struct {
        const char *family;
        const char *file;
        PangoWeight weight;
    } roles[] = {
        {"MB Corpo A Title Cond WEB", "MB Corpo A/Title Condensed Regular.ttf", PANGO_WEIGHT_NORMAL},
        {"MB Corpo S Title WEB", "MB Corpo S/Title Bold.ttf", PANGO_WEIGHT_BOLD},
        {"MB Corpo S Text WEB", "MB Corpo S/Text Regular.ttf", PANGO_WEIGHT_NORMAL},
        {"MB Corpo S Text WEB Cond", "MB Corpo S/Text Condensed Regular.ttf", PANGO_WEIGHT_NORMAL},
        {"MB Corpo A Screen2 Cond WEB", "MB Corpo A/Screen 2 Condensed Regular.ttf", PANGO_WEIGHT_NORMAL}
    };
    FcConfig *config = FcConfigGetCurrent();
    PangoFontMap *map = pango_cairo_font_map_get_default();
    if (!config || !PANGO_IS_FC_FONT_MAP(map) ||
        !FcConfigAppFontAddDir(config, (const FcChar8 *)directory))
        return false;
    pango_fc_font_map_config_changed(PANGO_FC_FONT_MAP(map));
    PangoContext *context = pango_font_map_create_context(map);
    PangoFontDescription *description = pango_font_description_new();
    pango_font_description_set_size(description, 12 * PANGO_SCALE);
    bool valid = true;
    for (size_t i = 0; i < G_N_ELEMENTS(roles); ++i) {
        pango_font_description_set_family(description, roles[i].family);
        pango_font_description_set_weight(description, roles[i].weight);
        PangoFont *font = pango_font_map_load_font(map, context, description);
        FcChar8 *file = NULL;
        char *expected = g_build_filename(directory, roles[i].file, NULL);
        valid = PANGO_IS_FC_FONT(font) &&
                FcPatternGetString(pango_fc_font_get_pattern(PANGO_FC_FONT(font)),
                                   FC_FILE, 0, &file) == FcResultMatch &&
                strcmp((const char *)file, expected) == 0;
        g_free(expected);
        if (font) g_object_unref(font);
        if (!valid) {
            fprintf(stderr, "InfiltratorOS: %s did not resolve to %s.\n",
                    roles[i].family, roles[i].file);
            break;
        }
    }
    pango_font_description_free(description);
    g_object_unref(context);
    return valid;
}

static bool system_prefers_dark(void)
{
    GSettingsSchemaSource *source = g_settings_schema_source_get_default();
    if (source) {
        GSettingsSchema *schema =
            g_settings_schema_source_lookup(source, "org.gnome.desktop.interface", TRUE);
        if (schema) {
            if (g_settings_schema_has_key(schema, "color-scheme")) {
                GSettings *settings = g_settings_new("org.gnome.desktop.interface");
                gchar *scheme = g_settings_get_string(settings, "color-scheme");
                bool dark = g_strcmp0(scheme, "prefer-dark") == 0;
                bool light = g_strcmp0(scheme, "prefer-light") == 0;
                g_free(scheme);
                g_object_unref(settings);
                g_settings_schema_unref(schema);
                if (dark || light) return dark;
            } else {
                g_settings_schema_unref(schema);
            }
        }
    }
    GtkSettings *settings = gtk_settings_get_default();
    if (!settings) return false;
    gboolean prefer_dark = FALSE;
    gchar *theme_name = NULL;
    g_object_get(settings, "gtk-application-prefer-dark-theme", &prefer_dark,
                 "gtk-theme-name", &theme_name, NULL);
    gchar *lower = theme_name ? g_ascii_strdown(theme_name, -1) : NULL;
    bool dark = prefer_dark || (lower && strstr(lower, "dark") != NULL);
    g_free(lower);
    g_free(theme_name);
    return dark;
}

static bool install_common_theme(void)
{
    const InfiltratrThemePalette *palette =
        infiltratr_theme_resolve(INFILTRATR_THEME_SYSTEM, system_prefers_dark());
    const InfiltratrDesignMetrics *metrics = infiltratr_design_metrics();
    const InfiltratrTypography *typography = infiltratr_typography();
    if (!infiltratr_theme_palette_is_valid(palette) ||
        !infiltratr_design_metrics_is_valid(metrics) ||
        !infiltratr_typography_is_valid(typography)) return false;
    char *css = g_strdup_printf(
        "window { background-color:#%06x; color:#%06x; }"
        "label { color:#%06x; font-family:'MB Corpo S Text WEB'; font-weight:400; }"
        "#installer-brand { font-family:'%s'; color:#%06x; font-size:36px; font-weight:400; }"
        "#installer-brand-accent { background-color:#%06x; min-height:2px; border-radius:1px; }"
        "#installer-card { background-color:#%06x; border:1px solid #%06x; border-radius:%upx; }"
        "#installer-title { font-family:'MB Corpo S Title WEB'; color:#%06x;"
        " font-size:22px; font-weight:700; }"
        "#installer-subtitle, #installer-detail { color:#%06x; font-size:14px; }"
        "#installer-stage { color:#%06x; font-size:15px; }"
        "#installer-percent { font-family:'MB Corpo A Screen2 Cond WEB'; color:#%06x; font-size:30px; }"
        ".installer-metric { background-color:#%06x; border:1px solid #%06x; border-radius:%upx; padding:10px 12px; }"
        ".installer-metric-value { font-family:'MB Corpo S Title WEB'; color:#%06x;"
        " font-size:24px; font-weight:700; }"
        ".installer-metric-value.has-failure { color:#%06x; }"
        ".installer-metric-caption { color:#%06x; font-size:13px; }"
        "#installer-divider { background-color:#%06x; min-height:1px; }"
        "#installer-activity-accent { background-color:#%06x; min-width:3px; border-radius:1px; }"
        "#installer-activity-caption { color:#%06x; font-size:11px; font-weight:700; letter-spacing:1px; }"
        ".installer-phase { background-color:#%06x; border:1px solid #%06x; border-radius:16px; padding:5px 8px; }"
        ".installer-phase label { font-size:12px; }"
        ".installer-phase.phase-pending label { color:#%06x; }"
        ".installer-phase.phase-active { border-color:#%06x; }"
        ".installer-phase.phase-active spinner, .installer-phase.phase-complete .phase-mark { color:#%06x; }"
        ".installer-phase.phase-failed { border-color:#%06x; }"
        ".installer-phase.phase-failed .phase-mark { color:#%06x; }"
        "#installer-progress trough { background-color:#%06x; border:0; box-shadow:none;"
        " border-radius:%upx; min-height:10px; }"
        "#installer-progress progress { background-color:#%06x; background-image:none;"
        " border:0; box-shadow:none; border-radius:%upx; min-height:10px; }"
        "#installer-close { background-color:#%06x; background-image:none;"
        " border:1px solid #%06x; border-radius:%upx; min-width:80px; padding:8px 14px; }"
        "#installer-close label { color:#%06x; font-family:'MB Corpo S Title WEB';"
        " font-size:15px; font-weight:700; }"
        "#installer-close:hover { background-color:#%06x; }"
        "#installer-close:focus { outline:2px solid #%06x; }",
        palette->background_rgb, palette->text_rgb,
        palette->text_rgb, typography->brand_family, palette->title_rgb, palette->neutral_accent_rgb,
        palette->card_rgb, palette->border_rgb, metrics->panel_radius,
        palette->heading_rgb, palette->muted_rgb, palette->text_rgb, palette->neutral_accent_rgb,
        palette->operation_rgb, palette->border_rgb, metrics->control_radius, palette->title_rgb,
        palette->fault_rgb, palette->muted_rgb,
        palette->border_rgb, palette->neutral_accent_rgb, palette->muted_rgb,
        palette->operation_rgb, palette->border_rgb, palette->muted_rgb,
        palette->neutral_accent_rgb, palette->neutral_accent_rgb, palette->fault_rgb, palette->fault_rgb,
        palette->operation_rgb, metrics->control_radius,
        palette->neutral_accent_rgb, metrics->control_radius,
        palette->neutral_accent_rgb, palette->neutral_accent_rgb, metrics->control_radius,
        palette->accent_foreground_rgb, palette->accent_hover_rgb, palette->selected_summary_rgb);
    if (!css) return false;
    GtkCssProvider *provider = gtk_css_provider_new();
    GError *error = NULL;
    gtk_css_provider_load_from_data(provider, css, -1, &error);
    g_free(css);
    if (error) {
        g_error_free(error);
        g_object_unref(provider);
        return false;
    }
    gtk_style_context_add_provider_for_screen(
        gdk_screen_get_default(), GTK_STYLE_PROVIDER(provider),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    g_object_unref(provider);
    return true;
}

static GtkWidget *text_label(const char *name, const char *text)
{
    GtkWidget *label = gtk_label_new(text);
    gtk_widget_set_name(label, name);
    gtk_label_set_xalign(GTK_LABEL(label), 0.0F);
    gtk_label_set_line_wrap(GTK_LABEL(label), TRUE);
    gtk_label_set_line_wrap_mode(GTK_LABEL(label), PANGO_WRAP_WORD_CHAR);
    return label;
}

static void add_metrics(Ui *ui, GtkWidget *card, unsigned int spacing)
{
    static const char *const captions[METRIC_COUNT] = {"Ready", "Running", "Queued", "Failed"};
    static const char *const ids[METRIC_COUNT] = {"metric-ready", "metric-running", "metric-queued", "metric-failed"};
    ui->metrics = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, (gint)spacing);
    gtk_box_set_homogeneous(GTK_BOX(ui->metrics), TRUE);
    for (int i = 0; i < METRIC_COUNT; ++i) {
        GtkWidget *cell = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2);
        gtk_style_context_add_class(gtk_widget_get_style_context(cell), "installer-metric");
        ui->metric_values[i] = gtk_label_new("0");
        gtk_widget_set_name(ui->metric_values[i], ids[i]);
        GtkWidget *caption = gtk_label_new(captions[i]);
        gtk_style_context_add_class(gtk_widget_get_style_context(ui->metric_values[i]),
                                    "installer-metric-value");
        gtk_style_context_add_class(gtk_widget_get_style_context(caption), "installer-metric-caption");
        gtk_box_pack_start(GTK_BOX(cell), ui->metric_values[i], FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(cell), caption, FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(ui->metrics), cell, TRUE, TRUE, 0);
    }
    gtk_box_pack_start(GTK_BOX(card), ui->metrics, FALSE, FALSE, 0);
    gtk_widget_show_all(ui->metrics);
    gtk_widget_set_no_show_all(ui->metrics, TRUE);
    gtk_widget_hide(ui->metrics);
}

/* Use an ordinary GTK box with explicit content margins inside the styled
 * frame. GtkContainer border-width on the frame itself leaves its CSS border
 * adjacent to the child allocation on some themes. */
static void add_activity(Ui *ui, GtkWidget *card, unsigned int spacing)
{
    GtkWidget *divider = gtk_separator_new(GTK_ORIENTATION_HORIZONTAL);
    gtk_widget_set_name(divider, "installer-divider");
    gtk_box_pack_start(GTK_BOX(card), divider, FALSE, FALSE, 2);

    GtkWidget *heading = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    GtkWidget *accent = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    gtk_widget_set_name(accent, "installer-activity-accent");
    gtk_box_pack_start(GTK_BOX(heading), accent, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(heading), text_label("installer-activity-caption", "CURRENT ACTIVITY"),
                       TRUE, TRUE, 0);
    gtk_box_pack_start(GTK_BOX(card), heading, FALSE, FALSE, 0);

    ui->stage = text_label("installer-stage", "Preparing native installation…");
    gtk_label_set_max_width_chars(GTK_LABEL(ui->stage), 64);
    gtk_box_pack_start(GTK_BOX(card), ui->stage, FALSE, FALSE, 0);
    ui->detail = text_label("installer-detail", "");
    gtk_widget_set_no_show_all(ui->detail, TRUE);
    gtk_box_pack_start(GTK_BOX(card), ui->detail, FALSE, FALSE, 0);

    static const char *const names[CHIP_COUNT] = {"Resources", "Boot", "Components", "Verification"};
    static const char *const ids[CHIP_COUNT] = {"phase-resources", "phase-boot", "phase-components", "phase-verify"};
    GtkWidget *row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, (gint)spacing);
    gtk_widget_set_name(row, "installer-phases");
    for (int i = 0; i < CHIP_COUNT; ++i) {
        ui->chip_states[i] = -1;
        GtkWidget *chip = ui->chips[i] = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 5);
        gtk_widget_set_name(chip, ids[i]);
        gtk_style_context_add_class(gtk_widget_get_style_context(chip), "installer-phase");
        ui->chip_marks[i] = gtk_label_new("○");
        gtk_style_context_add_class(gtk_widget_get_style_context(ui->chip_marks[i]), "phase-mark");
        gtk_widget_set_no_show_all(ui->chip_marks[i], TRUE);
        ui->chip_spinners[i] = gtk_spinner_new();
        gtk_widget_set_size_request(ui->chip_spinners[i], 14, 14);
        gtk_widget_set_no_show_all(ui->chip_spinners[i], TRUE);
        gtk_box_pack_start(GTK_BOX(chip), ui->chip_marks[i], FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(chip), ui->chip_spinners[i], FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(chip), gtk_label_new(names[i]), FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(row), chip, FALSE, FALSE, 0);
    }
    gtk_box_pack_start(GTK_BOX(card), row, FALSE, FALSE, 0);
}

// The acknowledgement is written by the unprivileged GUI after GTK's first
// draw, not merely after exec. The privileged launcher may then permit dpkg
// to unpack the full payload while the same window is already visible.
static gboolean early_window_cancelled(const char *status_path)
{
    const char *early = g_getenv("INFILTRATOROS_EARLY_PROGRESS");
    if (!early || strcmp(early, "1") != 0) return FALSE;
    char path[4096];
    return snprintf(path, sizeof(path), "%s/../early-ui-cancelled", status_path) < (int)sizeof(path) &&
           g_file_test(path, G_FILE_TEST_IS_REGULAR);
}

static gboolean acknowledge_first_frame(GtkWidget *widget, cairo_t *cr, gpointer data)
{
    (void)cr;
    Ui *ui = data;
    if (ui->ready_notified || !gtk_widget_get_mapped(widget)) return FALSE;
    if (early_window_cancelled(ui->status_path)) {
        gtk_widget_hide(widget);
        gtk_main_quit();
        return FALSE;
    }
    ui->ready_notified = TRUE;
    char path[4096];
    if (snprintf(path, sizeof(path), "%s/../gui-ready", ui->status_path) >= (int)sizeof(path) ||
        !g_file_test(path, G_FILE_TEST_IS_REGULAR)) return FALSE;
    FILE *ready = fopen(path, "w");
    if (ready) {
        (void)fputs("drawn\n", ready);
        (void)fclose(ready);
    }
    return FALSE;
}

int main(int argc, char **argv)
{
    if (argc == 3 && strcmp(argv[1], "--check-fonts") == 0)
        return required_fonts_visible(argv[2]) ? EXIT_SUCCESS : EXIT_FAILURE;
    if (argc == 3 && strcmp(argv[1], "--run-status") == 0) {
        puts(native_progress_run_status(argv[2]));
        return EXIT_SUCCESS;
    }
    if (argc != 3 || strcmp(argv[1], "--aggregate") != 0 ||
        strlen(argv[2]) >= sizeof(((Ui *)0)->status_path)) return EXIT_FAILURE;
    if (!gtk_init_check(&argc, &argv)) return EXIT_FAILURE;

    /* Common owns semantic colours, and unresolved fonts are an error. */
    // The early and normal windows resolve the very same canonical directory.
    // preinst installs the required faces here before launching the early UI.
    if (!required_fonts_visible("/System/Resources/Fonts") || !install_common_theme()) {
        fprintf(stderr, "InfiltratorOS: verified fonts or Common theme unavailable.\n");
        GtkWidget *error = gtk_message_dialog_new(NULL, GTK_DIALOG_MODAL,
            GTK_MESSAGE_ERROR, GTK_BUTTONS_CLOSE,
            "InfiltratorOS cannot resolve its verified fonts or Common theme. "
            "See /System/Installation for installation details.");
        gtk_dialog_run(GTK_DIALOG(error));
        gtk_widget_destroy(error);
        return EXIT_FAILURE;
    }

    Ui ui;
    memset(&ui, 0, sizeof(ui));
    g_strlcpy(ui.status_path, argv[2], sizeof(ui.status_path));

    const InfiltratrDesignMetrics *metrics = infiltratr_design_metrics();
    ui.window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(ui.window), "InfiltratorOS " INFILTRATOROS_VERSION);
    gtk_window_set_default_size(GTK_WINDOW(ui.window), 660, -1);
    gtk_window_set_resizable(GTK_WINDOW(ui.window), TRUE);
    gtk_container_set_border_width(GTK_CONTAINER(ui.window), metrics->screen_padding);

    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, (gint)metrics->control_spacing + 8);
    gtk_container_add(GTK_CONTAINER(ui.window), box);

    GtkWidget *brand_header = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2);
    gtk_box_pack_start(GTK_BOX(box), brand_header, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(brand_header), text_label("installer-brand", "InfiltratorOS"),
                       FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(brand_header),
                       text_label("installer-subtitle", "Upgrader for Debian-based systems"),
                       FALSE, FALSE, 0);

    GtkWidget *brand_accent = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
    gtk_widget_set_name(brand_accent, "installer-brand-accent");
    gtk_widget_set_size_request(brand_accent, 44, 2);
    gtk_widget_set_halign(brand_accent, GTK_ALIGN_START);
    gtk_widget_set_margin_top(brand_accent, 8);
    gtk_box_pack_start(GTK_BOX(brand_header), brand_accent, FALSE, FALSE, 0);

    GtkWidget *frame = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    gtk_widget_set_name(frame, "installer-card");
    gtk_box_pack_start(GTK_BOX(box), frame, FALSE, FALSE, 0);
    GtkWidget *card = gtk_box_new(GTK_ORIENTATION_VERTICAL, (gint)metrics->control_spacing + 4);
    const gint padding = (gint)metrics->content_padding + 8;
    gtk_widget_set_margin_start(card, padding);
    gtk_widget_set_margin_end(card, padding);
    gtk_widget_set_margin_top(card, padding);
    gtk_widget_set_margin_bottom(card, padding);
    gtk_box_pack_start(GTK_BOX(frame), card, FALSE, FALSE, 0);

    GtkWidget *headline = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, (gint)metrics->control_spacing);
    gtk_box_pack_start(GTK_BOX(card), headline, FALSE, FALSE, 0);
    ui.title = text_label("installer-title", "Preparing system resources");
    gtk_box_pack_start(GTK_BOX(headline), ui.title, TRUE, TRUE, 0);
    ui.percent = gtk_label_new(NULL);
    gtk_widget_set_name(ui.percent, "installer-percent");
    gtk_widget_set_no_show_all(ui.percent, TRUE);
    gtk_box_pack_end(GTK_BOX(headline), ui.percent, FALSE, FALSE, 0);

    ui.bar = gtk_progress_bar_new();
    gtk_widget_set_name(ui.bar, "installer-progress");
    gtk_progress_bar_set_show_text(GTK_PROGRESS_BAR(ui.bar), FALSE);
    gtk_box_pack_start(GTK_BOX(card), ui.bar, FALSE, FALSE, 0);

    add_metrics(&ui, card, metrics->compact_spacing);
    add_activity(&ui, card, metrics->compact_spacing);

    ui.close_button = gtk_button_new_with_label("Close");
    gtk_widget_set_name(ui.close_button, "installer-close");
    gtk_widget_set_halign(ui.close_button, GTK_ALIGN_END);
    gtk_widget_show(gtk_bin_get_child(GTK_BIN(ui.close_button)));
    gtk_widget_set_no_show_all(ui.close_button, TRUE);
    g_signal_connect(ui.close_button, "clicked", G_CALLBACK(close_clicked), &ui);
    gtk_box_pack_end(GTK_BOX(box), ui.close_button, FALSE, FALSE, 0);

    g_signal_connect(ui.window, "destroy", G_CALLBACK(gtk_main_quit), NULL);
    g_signal_connect_after(ui.window, "draw", G_CALLBACK(acknowledge_first_frame), &ui);
    const gboolean keep_refreshing = refresh_status(&ui);
    if (early_window_cancelled(ui.status_path)) return EXIT_FAILURE;
    gtk_widget_show_all(ui.window);
    if (keep_refreshing) g_timeout_add(250U, refresh_status, &ui);
    gtk_main();
    return EXIT_SUCCESS;
}
