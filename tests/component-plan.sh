#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
worker=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unset INFILTRATOROS_SELECTED_APPLICATIONS INFILTRATOROS_SELECTED_TEMPORAL INFILTRATOROS_SELECTED_FILESYSTEMS
"$worker" --catalogue > "$work/all"
"$worker" --plan > "$work/plan"
cmp "$work/all" "$work/plan"
[ "$(sort -u "$work/all" | wc -l)" -eq 104 ]
[ "$(wc -l < "$work/all")" -eq 104 ]
grep '^filesystem-' "$work/all" > "$work/filesystems"
[ "$(wc -l < "$work/filesystems")" -eq 44 ]
export INFILTRATOROS_SELECTED_APPLICATIONS='' INFILTRATOROS_SELECTED_TEMPORAL='' INFILTRATOROS_SELECTED_FILESYSTEMS=''
[ "$("$worker" --plan)" = boot ]
"$worker" --catalogue | cmp - "$work/all"
while IFS= read -r slug; do
    INFILTRATOROS_SELECTED_FILESYSTEMS=${slug#filesystem-} "$worker" --plan > "$work/plan"
    printf '%s\n' boot "$slug" | cmp - "$work/plan"
done < "$work/filesystems"
export INFILTRATOROS_SELECTED_APPLICATIONS=' Files, calculator ,FILES' INFILTRATOROS_SELECTED_TEMPORAL='clock-binary' INFILTRATOROS_SELECTED_FILESYSTEMS='ofs'
"$worker" --plan > "$work/plan"
printf '%s\n' calculator files boot clock-binary filesystem-ofs | cmp - "$work/plan"
for group in APPLICATIONS TEMPORAL FILESYSTEMS; do
    if env "INFILTRATOROS_SELECTED_$group=unknown" "$worker" --plan > "$work/plan" 2>/dev/null; then exit 1; fi
    [ ! -s "$work/plan" ]
done
if "$worker" --component ../files 2>/dev/null; then exit 1; fi
echo 'All 104 native entries, all 44 filesystem selections and mixed subsets passed.'
