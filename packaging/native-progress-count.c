/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "native-progress-count.h"
#include "native-datatype-path.h"
#include "installer-status.h"
#include <stdbool.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>

/* Only the signed dispatcher decides which jobs exist in this installation.
 * The complete catalogues are for release verification, NOT progress counting. */
static bool starts_with(const char *text, const char *prefix)
{
    return strncmp(text, prefix, strlen(prefix)) == 0;
}

static bool valid_slug(const char *slug)
{
    if (strcmp(slug, "system-monitor") == 0 ||
        strcmp(slug, "calculator") == 0 ||
        strcmp(slug, "calendar") == 0 ||
        strcmp(slug, "boot") == 0 ||
        strcmp(slug, "files") == 0 ||
        strcmp(slug, "defragmenter") == 0 ||
        strcmp(slug, "intuition") == 0 || strcmp(slug, "gadtools") == 0 ||
        strcmp(slug, "asl") == 0 || strcmp(slug, "graphics") == 0 ||
        strcmp(slug, "expansion") == 0 || strcmp(slug, "filesystem") == 0 ||
        strcmp(slug, "dos") == 0 || strcmp(slug, "image-viewer") == 0) return true;
    return starts_with(slug, "calendar-") || starts_with(slug, "clock-") ||
           starts_with(slug, "filesystem-") || native_datatype_folder(slug, strlen(slug));
}

/* The phase is a single atomically replaced token, not a simulated timer.
 * Malformed, unavailable or stale (different stage) data cannot advance it. */
NativeProgressPhase native_progress_phase(const char *status_directory)
{
    if (!status_directory || !*status_directory) return NATIVE_PHASE_UNKNOWN;
    char path[4096], token[64];
    if (snprintf(path, sizeof(path), "%s/../phase", status_directory) >=
        (int)sizeof(path)) return NATIVE_PHASE_UNKNOWN;
    FILE *stream = fopen(path, "r");
    if (!stream) return NATIVE_PHASE_UNKNOWN;
    bool valid = fgets(token, sizeof(token), stream) != NULL && fgetc(stream) == EOF &&
                 !ferror(stream);
    if (fclose(stream) != 0) valid = false;
    if (!valid) return NATIVE_PHASE_UNKNOWN;
    static const char *const names[] = {
        "", "unpacking\n", "fonts\n", "icons\n", "boot\n", "components\n", "verifying\n"
    };
    for (unsigned int i = 1; i < sizeof(names) / sizeof(names[0]); ++i)
        if (strcmp(token, names[i]) == 0) return (NativeProgressPhase)i;
    return NATIVE_PHASE_UNKNOWN;
}

int native_progress_load_jobs(const char *status_directory, NativeProgressJobs *jobs)
{
    if (!jobs) return -1;
    memset(jobs, 0, sizeof(*jobs));
    if (!status_directory || !*status_directory) return -1;
    char path[4096];
    if (snprintf(path, sizeof(path), "%s/../selected.list", status_directory) >=
        (int)sizeof(path)) return -1;
    FILE *stream = fopen(path, "r");
    if (!stream) return -1;
    size_t capacity = 0;
    char line[NATIVE_PROGRESS_SLUG_MAX];
    while (fgets(line, sizeof(line), stream)) {
        size_t length = strlen(line);
        if (length < 2 || line[length - 1] != '\n') goto invalid;
        line[--length] = '\0';
        if (strspn(line, "abcdefghijklmnopqrstuvwxyz0123456789-") != length ||
            !valid_slug(line) || jobs->count == INT_MAX) goto invalid;
        for (int index = 0; index < jobs->count; ++index)
            if (strcmp(line, jobs->slugs[index]) == 0) goto invalid;
        if ((size_t)jobs->count == capacity) {
            size_t next = capacity ? capacity * 2U : 32U;
            if (next <= capacity || next > SIZE_MAX / sizeof(*jobs->slugs)) goto invalid;
            void *expanded = realloc(jobs->slugs, next * sizeof(*jobs->slugs));
            if (!expanded) goto invalid;
            jobs->slugs = expanded;
            capacity = next;
        }
        memcpy(jobs->slugs[jobs->count++], line, length + 1U);
    }
    if (ferror(stream) || jobs->count == 0) goto invalid;
    (void)fclose(stream);
    return jobs->count;
invalid:
    (void)fclose(stream);
    native_progress_free_jobs(jobs);
    return -1;
}

void native_progress_free_jobs(NativeProgressJobs *jobs)
{
    if (!jobs) return;
    free(jobs->slugs);
    jobs->slugs = NULL;
    jobs->count = 0;
}

int native_progress_total_jobs(const char *status_directory)
{
    NativeProgressJobs jobs;
    const int count = native_progress_load_jobs(status_directory, &jobs);
    native_progress_free_jobs(&jobs);
    return count;
}

int native_progress_summary(const char *directory, NativeProgressSummary *summary)
{
    if (!summary) return -1;
    memset(summary, 0, sizeof(*summary));
    NativeProgressJobs jobs;
    if (native_progress_load_jobs(directory, &jobs) < 0) return -1;
    summary->total = jobs.count;
    for (int i = 0; i < jobs.count; ++i) {
        char path[4096];
        InstallerStatus row;
        const char *slug = jobs.slugs[i];
        int size = snprintf(path, sizeof(path), "%s/%s-install.status", directory, slug);
        if (size < 0 || size >= (int)sizeof(path) || !installer_status_read(path, &row)) {
            ++summary->queued;
            continue;
        }
        if (row.progress > 0) summary->fraction += row.progress / 100.0;
        if (!strcmp(row.state, "complete")) ++summary->complete;
        else if (!strcmp(row.state, "failed") || !strcmp(row.state, "timeout")) {
            ++summary->failed;
            if (!strcmp(slug, "boot")) summary->boot_failed = 1;
            if (!summary->first_failure[0])
                snprintf(summary->first_failure, sizeof(summary->first_failure), "%s", slug);
        } else {
            bool active = !strcmp(row.state, "running");
            if ((active && summary->running == 0) || !summary->active[0]) {
                snprintf(summary->active, sizeof(summary->active), "%s", slug);
                snprintf(summary->activity, sizeof(summary->activity), "%s", row.stage);
            }
            if (active) ++summary->running;
            else ++summary->queued;
        }
    }
    native_progress_free_jobs(&jobs);
    summary->fraction /= summary->total;
    return summary->total;
}

const char *native_progress_run_status(const char *status_directory)
{
    NativeProgressSummary summary;
    if (native_progress_summary(status_directory, &summary) < 0 ||
        summary.queued || summary.running) return "running";
    return summary.failed ? "failed" : "complete";
}
