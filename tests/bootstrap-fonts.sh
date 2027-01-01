#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Exercise the actual preinst font installer and rollback against a private
# fake system root. The host font directory is never modified by this test.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/packaging/bootstrap-fonts.sh"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
system="$work/system"
run="$work/run"
fonts="$system/System/Resources/Fonts"
mkdir -p "$system" "$run/bootstrap-fonts"
for font in $bootstrap_font_names; do
    cp "$ROOT/assets/fonts/$font" "$run/bootstrap-fonts/$font"
done
bootstrap_install_fonts "$run" "$system"
test ! -e "$run/bootstrap-fonts"
test "$(find "$fonts" -type f -name '*.ttf' | wc -l)" -eq 5
for font in $bootstrap_font_names; do
    cmp "$ROOT/assets/fonts/$font" "$fonts/$(native_font_path "$font")"
done
bootstrap_rollback_fonts "$run" "$system"
test "$(find "$fonts" -type f | wc -l)" -eq 0

# An upgrade must restore previous bytes but leave unchanged fonts, unrelated
# resources and externally modified files alone.
mkdir "$run/bootstrap-fonts"
for font in $bootstrap_font_names; do
    cp "$ROOT/assets/fonts/$font" "$run/bootstrap-fonts/$font"
done
printf 'old font\n' > "$fonts/MB Corpo S/Text Regular.ttf"
chmod 0600 "$fonts/MB Corpo S/Text Regular.ttf"
cp "$ROOT/assets/fonts/mb_corpo_s_title_bold.ttf" "$fonts/MB Corpo S/Title Bold.ttf"
printf 'unrelated font\n' > "$fonts/custom.ttf"
bootstrap_install_fonts "$run" "$system"
test ! -e "$run/bootstrap-fonts"
cmp "$ROOT/assets/fonts/mb_corpo_s_text_regular.ttf" "$fonts/MB Corpo S/Text Regular.ttf"
printf 'external edit\n' > "$fonts/MB Corpo A/Title Condensed Regular.ttf"
bootstrap_rollback_fonts "$run" "$system"
grep -Fxq 'old font' "$fonts/MB Corpo S/Text Regular.ttf"
test "$(stat -c %a "$fonts/MB Corpo S/Text Regular.ttf")" = 600
cmp "$ROOT/assets/fonts/mb_corpo_s_title_bold.ttf" "$fonts/MB Corpo S/Title Bold.ttf"
grep -Fxq 'external edit' "$fonts/MB Corpo A/Title Condensed Regular.ttf"
grep -Fxq 'unrelated font' "$fonts/custom.ttf"
test ! -e "$fonts/MB Corpo A/Screen 2 Condensed Regular.ttf"

# Refuse unsafe destinations before modifying any installed face.
mkdir "$run/bootstrap-fonts"
for font in $bootstrap_font_names; do
    cp "$ROOT/assets/fonts/$font" "$run/bootstrap-fonts/$font"
done
ln -s "$fonts/custom.ttf" "$fonts/MB Corpo A/Screen 2 Condensed Regular.ttf"
if bootstrap_install_fonts "$run" "$system"; then
    echo 'Accepted an unsafe font destination' >&2; exit 1
fi
grep -Fxq 'old font' "$fonts/MB Corpo S/Text Regular.ttf"
grep -Fxq 'unrelated font' "$fonts/custom.ttf"
test ! -e "$run/font-rollback"
printf 'Canonical interface font installation and rollback contracts passed.\n'
