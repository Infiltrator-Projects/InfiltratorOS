#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
worker=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unset INFILTRATOROS_SELECTED_APPLICATIONS INFILTRATOROS_SELECTED_TEMPORAL INFILTRATOROS_SELECTED_FILESYSTEMS INFILTRATOROS_SELECTED_DATATYPES
"$worker" --catalogue > "$work/all"
"$worker" --plan > "$work/plan"
cmp "$work/all" "$work/plan"
[ "$(sort -u "$work/all" | wc -l)" -eq 141 ]
[ "$(wc -l < "$work/all")" -eq 141 ]
grep -Fxq image-viewer "$work/all"
for library in intuition gadtools asl graphics expansion filesystem dos; do grep -Fxq "$library" "$work/all"; done
grep '^filesystem-' "$work/all" > "$work/filesystems"
[ "$(wc -l < "$work/filesystems")" -eq 48 ]
export INFILTRATOROS_SELECTED_APPLICATIONS='' INFILTRATOROS_SELECTED_TEMPORAL='' INFILTRATOROS_SELECTED_FILESYSTEMS=''
# An unset DataTypes selector chooses all 25 even when other provider groups are empty.
printf '%s\n' boot image-jpeg image-png image-svg image-bmp image-avif image-gif image-tiff video-mpeg video-h264 video-h265 video-av1 \
    audio-mp3 audio-flac audio-aac archive-zip archive-tar archive-7z archive-gzip archive-lzma \
    archive-zstd archive-mp4 archive-mkv archive-avi document-pdf document-odf > "$work/datatypes"
"$worker" --plan | cmp - "$work/datatypes"
export INFILTRATOROS_SELECTED_DATATYPES=''
[ "$("$worker" --plan)" = boot ]
INFILTRATOROS_SELECTED_APPLICATIONS=expansion "$worker" --plan > "$work/plan"
printf '%s\n' expansion boot | cmp - "$work/plan"
INFILTRATOROS_SELECTED_APPLICATIONS=filesystem "$worker" --plan > "$work/plan"
printf '%s\n' filesystem boot | cmp - "$work/plan"
INFILTRATOROS_SELECTED_APPLICATIONS=dos "$worker" --plan > "$work/plan"
printf '%s\n' filesystem dos boot | cmp - "$work/plan"
INFILTRATOROS_SELECTED_APPLICATIONS='DOS,filesystem,Expansion,dos' INFILTRATOROS_SELECTED_FILESYSTEMS=ntfs "$worker" --plan > "$work/plan"
printf '%s\n' expansion filesystem dos boot filesystem-ntfs | cmp - "$work/plan"
INFILTRATOROS_SELECTED_APPLICATIONS=asl "$worker" --plan > "$work/plan"
printf '%s\n' asl boot | cmp - "$work/plan"
INFILTRATOROS_SELECTED_APPLICATIONS=asl,image-viewer,intuition,gadtools "$worker" --plan > "$work/plan"
printf '%s\n' image-viewer intuition gadtools asl boot | cmp - "$work/plan"
INFILTRATOROS_SELECTED_APPLICATIONS=image-viewer "$worker" --plan > "$work/plan"
printf '%s\n' image-viewer boot | cmp - "$work/plan"
INFILTRATOROS_SELECTED_APPLICATIONS=image-viewer INFILTRATOROS_SELECTED_DATATYPES=image-jpeg,image-png,image-svg "$worker" --plan > "$work/plan"
printf '%s\n' image-viewer boot image-jpeg image-png image-svg | cmp - "$work/plan"
# A format selection never selects its own application or requester.
INFILTRATOROS_SELECTED_DATATYPES=image-jpeg "$worker" --plan > "$work/plan"
printf '%s\n' boot image-jpeg | cmp - "$work/plan"
INFILTRATOROS_SELECTED_DATATYPES=image-tiff,image-avif,image-bmp,image-gif,image-avif "$worker" --plan > "$work/plan"
printf '%s\n' boot image-bmp image-avif image-gif image-tiff | cmp - "$work/plan"
if INFILTRATOROS_SELECTED_DATATYPES=image-viewer "$worker" --plan > "$work/plan" 2>/dev/null; then exit 1; fi
[ ! -s "$work/plan" ]
while IFS= read -r slug; do
    [ "$slug" != boot ] || continue
    INFILTRATOROS_SELECTED_DATATYPES=$slug "$worker" --plan > "$work/plan"
    printf '%s\n' boot "$slug" | cmp - "$work/plan"
done < "$work/datatypes"
INFILTRATOROS_SELECTED_DATATYPES=' Audio-MP3, archive-zip, AUDIO-MP3' "$worker" --plan > "$work/plan"
printf '%s\n' boot audio-mp3 archive-zip | cmp - "$work/plan"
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
for group in APPLICATIONS TEMPORAL FILESYSTEMS DATATYPES; do
    if env "INFILTRATOROS_SELECTED_$group=unknown" "$worker" --plan > "$work/plan" 2>/dev/null; then exit 1; fi
    [ ! -s "$work/plan" ]
done
if "$worker" --component ../files 2>/dev/null; then exit 1; fi
echo 'All 141 native entries, 25 file providers, 48 filesystem selections and mixed subsets passed.'
