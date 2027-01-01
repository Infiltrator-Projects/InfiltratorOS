native_font_path() {
    case "$1" in
        daimler_cac_app_regular.ttf) printf '%s\n' 'Daimler CAC/App Regular.ttf' ;;
        daimler_cac_regular.ttf) printf '%s\n' 'Daimler CAC/Regular.ttf' ;;
        daimler_cs_app_demi.ttf) printf '%s\n' 'Daimler CS/App Demi.ttf' ;;
        daimler_cs_app_regular.ttf) printf '%s\n' 'Daimler CS/App Regular.ttf' ;;
        daimler_cs_demi.ttf) printf '%s\n' 'Daimler CS/Demi.ttf' ;;
        daimler_cs_regular.ttf) printf '%s\n' 'Daimler CS/Regular.ttf' ;;
        mb_corpo_a_screen_1_cond_regular.ttf) printf '%s\n' 'MB Corpo A/Screen 1 Condensed Regular.ttf' ;;
        mb_corpo_a_screen_2_cond_regular.ttf) printf '%s\n' 'MB Corpo A/Screen 2 Condensed Regular.ttf' ;;
        mb_corpo_a_text_cond_regular.ttf) printf '%s\n' 'MB Corpo A/Text Condensed Regular.ttf' ;;
        mb_corpo_a_title_cond_regular.ttf) printf '%s\n' 'MB Corpo A/Title Condensed Regular.ttf' ;;
        mb_corpo_a_title_regular.ttf) printf '%s\n' 'MB Corpo A/Title Regular.ttf' ;;
        mb_corpo_s_text_bold.ttf) printf '%s\n' 'MB Corpo S/Text Bold.ttf' ;;
        mb_corpo_s_text_cond_bold.ttf) printf '%s\n' 'MB Corpo S/Text Condensed Bold.ttf' ;;
        mb_corpo_s_text_cond_light.ttf) printf '%s\n' 'MB Corpo S/Text Condensed Light.ttf' ;;
        mb_corpo_s_text_cond_regular.ttf) printf '%s\n' 'MB Corpo S/Text Condensed Regular.ttf' ;;
        mb_corpo_s_text_light.ttf) printf '%s\n' 'MB Corpo S/Text Light.ttf' ;;
        mb_corpo_s_text_regular.ttf) printf '%s\n' 'MB Corpo S/Text Regular.ttf' ;;
        mb_corpo_s_title_bold.ttf) printf '%s\n' 'MB Corpo S/Title Bold.ttf' ;;
        mb_corpo_s_title_cond_bold.ttf) printf '%s\n' 'MB Corpo S/Title Condensed Bold.ttf' ;;
        mb_corpo_s_title_cond_light.ttf) printf '%s\n' 'MB Corpo S/Title Condensed Light.ttf' ;;
        mb_corpo_s_title_cond_regular.ttf) printf '%s\n' 'MB Corpo S/Title Condensed Regular.ttf' ;;
        mb_corpo_s_title_light.ttf) printf '%s\n' 'MB Corpo S/Title Light.ttf' ;;
        mb_corpo_s_title_regular.ttf) printf '%s\n' 'MB Corpo S/Title Regular.ttf' ;;
        *) return 1 ;;
    esac
}

# SPDX-License-Identifier: GPL-3.0-or-later
# This code is embedded in preinst and postrm at package build time. The
# verified bootstrap archive supplies source bytes, never a second font
# search directory. Install only the five UI roles into the canonical
# resource directory; dpkg subsequently owns the complete resource payload.
bootstrap_font_names='mb_corpo_a_title_cond_regular.ttf mb_corpo_s_title_bold.ttf mb_corpo_s_text_regular.ttf mb_corpo_s_text_cond_regular.ttf mb_corpo_a_screen_2_cond_regular.ttf'

bootstrap_font_directory() (
    root=$1
    case "$root" in ''|/*) ;; *) return 1 ;; esac
    # Never follow a symlink or write through an untrusted directory.
    for directory in "$root/System" "$root/System/Resources" "$root/System/Resources/Fonts" "$root/System/Resources/Fonts/MB Corpo A" "$root/System/Resources/Fonts/MB Corpo S"; do
        [ ! -L "$directory" ] || return 1
        if [ ! -d "$directory" ]; then mkdir -m 0755 -- "$directory" || return 1; fi
        [ "$(find "$directory" -maxdepth 0 -type d -uid "$(id -u)" ! -perm /022 -print)" = "$directory" ] || return 1
    done
)

bootstrap_install_fonts() (
    run=$1
    root=$2
    destination="$root/System/Resources/Fonts"
    journal="$run/font-rollback"
    source="$run/bootstrap-fonts"
    bootstrap_font_directory "$root" || return 1
    # Validate the complete five-face source and all destinations before
    # modifying the first installed font.
    for font in $bootstrap_font_names; do
        relative=$(native_font_path "$font") || return 1
        [ -s "$source/$font" ] && [ ! -L "$source/$font" ] || return 1
        [ ! -L "$destination/$relative" ] || return 1
        if [ -e "$destination/$relative" ]; then
            [ -f "$destination/$relative" ] || return 1
        fi
    done
    mkdir -m 0700 -- "$journal" || return 1
    for font in $bootstrap_font_names; do
        relative=$(native_font_path "$font") || return 1
        target="$destination/$relative"
        if [ -f "$target" ] && cmp -s -- "$source/$font" "$target"; then
            continue
        fi
        if [ -f "$target" ]; then
            cp -a -- "$target" "$journal/$font.original" || return 1
        else
            touch "$journal/$font.absent" || return 1
        fi
        # The journal is published before replacement. On abort only bytes
        # installed by this bootstrap may be removed or replaced.
        digest=$(sha256sum -- "$source/$font") || return 1
        printf '%s\n' "${digest%% *}" > "$journal/$font.sha256" || return 1
        temporary=$(mktemp "$destination/.infiltrator-font.XXXXXXXX") || return 1
        if ! install -m 0644 -- "$source/$font" "$temporary" ||
           ! mv -fT -- "$temporary" "$target"; then
            rm -f -- "$temporary"
            return 1
        fi
    done
    # Ensure the actual canonical files match the sealed sources before GTK
    # starts. Remove the extracted source copies, not the installed faces.
    for font in $bootstrap_font_names; do
        relative=$(native_font_path "$font") || return 1
        cmp -s -- "$source/$font" "$destination/$relative" || return 1
    done
    rm -rf -- "$source"
)

bootstrap_rollback_fonts() (
    run=$1
    root=$2
    journal="$run/font-rollback"
    destination="$root/System/Resources/Fonts"
    [ -d "$journal" ] && [ ! -L "$journal" ] || return 0
    bootstrap_font_directory "$root" || return 1
    for font in $bootstrap_font_names; do
        relative=$(native_font_path "$font") || return 1
        [ -f "$journal/$font.sha256" ] || continue
        target="$destination/$relative"
        [ ! -L "$target" ] || continue
        if [ -e "$target" ]; then
            [ -f "$target" ] || continue
            digest=$(cat "$journal/$font.sha256") || return 1
            # An external edit or dpkg's restoration of different bytes is
            # not ours to overwrite.
            printf '%s  %s\n' "$digest" "$target" | sha256sum -c - >/dev/null 2>&1 || continue
        fi
        if [ -f "$journal/$font.original" ]; then
            temporary=$(mktemp "$destination/.infiltrator-font.XXXXXXXX") || return 1
            if ! cp -a -- "$journal/$font.original" "$temporary" ||
               ! mv -fT -- "$temporary" "$target"; then
                rm -f -- "$temporary"
                return 1
            fi
        elif [ -f "$journal/$font.absent" ]; then
            rm -f -- "$target" || return 1
        fi
    done
    rm -rf -- "$journal"
)
