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
[ "$(sort -u "$work/all" | wc -l)" -eq 108 ]
[ "$(wc -l < "$work/all")" -eq 108 ]
grep '^filesystem-' "$work/all" > "$work/filesystems"
[ "$(wc -l < "$work/filesystems")" -eq 48 ]
export INFILTRATOROS_SELECTED_APPLICATIONS='' INFILTRATOROS_SELECTED_TEMPORAL='' INFILTRATOROS_SELECTED_FILESYSTEMS=''
[ "$("$worker" --plan)" = boot ]
"$worker" --catalogue | cmp - "$work/all"
while IFS= read -r slug; do
    INFILTRATOROS_SELECTED_FILESYSTEMS=${slug#filesystem-} "$worker" --plan > "$work/plan"
    printf '%s\n' boot "$slug" | cmp - "$work/plan"
done < "$work/filesystems"
INFILTRATOROS_SELECTED_FILESYSTEMS='swap,xfs,xfs4,swap0,sysv,swap' "$worker" --plan > "$work/plan"
printf '%s\n' boot filesystem-xfs4 filesystem-xfs filesystem-swap0 filesystem-swap filesystem-sysv | cmp - "$work/plan"
INFILTRATOROS_SELECTED_FILESYSTEMS='minix3,minix1,minix2,minix1' "$worker" --plan > "$work/plan"
printf '%s\n' boot filesystem-minix1 filesystem-minix2 filesystem-minix3 | cmp - "$work/plan"
if INFILTRATOROS_SELECTED_FILESYSTEMS=minix "$worker" --plan > "$work/plan" 2>/dev/null; then exit 1; fi
[ ! -s "$work/plan" ]
export INFILTRATOROS_SELECTED_APPLICATIONS=' Files, calculator ,FILES' INFILTRATOROS_SELECTED_TEMPORAL='clock-binary' INFILTRATOROS_SELECTED_FILESYSTEMS='ofs'
"$worker" --plan > "$work/plan"
printf '%s\n' calculator files boot clock-binary filesystem-ofs | cmp - "$work/plan"
for group in APPLICATIONS TEMPORAL FILESYSTEMS; do
    if env "INFILTRATOROS_SELECTED_$group=unknown" "$worker" --plan > "$work/plan" 2>/dev/null; then exit 1; fi
    [ ! -s "$work/plan" ]
done
if "$worker" --component ../files 2>/dev/null; then exit 1; fi
echo 'All 108 native entries, all 48 filesystem selections and mixed subsets passed.'
