#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs real provider source installers on an explicitly disposable GitHub
# hosted machine. Never executes BOOT or the full OS integration package.
set -euo pipefail
[[ $# = 3 && $1 = --disposable-ci && $(id -u) = 0 ]] || {
    echo 'Usage: native-live-integration.sh --disposable-ci TOOLS LOG-DIRECTORY' >&2
    exit 2
}
tools=$(realpath "$2")
logs=$(realpath "$3")
mkdir -p "$logs"
# Select every shipped driver through the same manifest used by the installer.
"$tools/native-component-worker" --catalogue > "$logs/inventory.list"
mapfile -t filesystems < <(grep '^filesystem-' "$logs/inventory.list")
test "${#filesystems[@]}" -eq 48
test "$(printf '%s\n' "${filesystems[@]}" | sort -u | wc -l)" -eq 48
# Exercise the default file provider selection from the actual installation plan.
"$tools/native-component-worker" --plan > "$logs/default.list"
cmp "$logs/inventory.list" "$logs/default.list"
test "$(wc -l < "$logs/default.list")" -eq 141
for lib in asl gadtools intuition graphics expansion filesystem dos; do grep -Fxq "$lib" "$logs/default.list"; done
grep -Fxq image-viewer "$logs/default.list"
grep -Fxq image-bmp "$logs/default.list"
grep -Fxq image-avif "$logs/default.list"
grep -Fxq image-gif "$logs/default.list"
grep -Fxq image-tiff "$logs/default.list"
# Use the installer's selectors. Image Viewer also begins with "image-".
env INFILTRATOROS_SELECTED_APPLICATIONS='' INFILTRATOROS_SELECTED_TEMPORAL='' \
    INFILTRATOROS_SELECTED_FILESYSTEMS='' "$tools/native-component-worker" --plan > "$logs/providers.list"
mapfile -t datatypes < <(grep -vx boot "$logs/providers.list")
test "${#datatypes[@]}" -eq 25
slugs=(asl gadtools intuition graphics dos expansion filesystem image-viewer "${datatypes[@]}" "${filesystems[@]}" clock-binary calendar-islamic-umalqura)
source "$(dirname "$0")/filesystem-packages.sh" "$tools"
package_name() {
    case "$1" in
        filesystem-*) echo "${filesystem_packages[$1]}" ;;
        *) echo "$1" ;;
    esac
}
for slug in "${slugs[@]}"; do
    name=$(package_name "$slug")
    if dpkg-query -W -f='${Status}' "$name" 2>/dev/null | grep -q '^install ok installed$'; then
        echo "Unexpected pre-existing package: $name" >&2
        exit 1
    fi
done
install -d -m0777 /Temporary
install -d -m0755 /System/Installation/{Locks,Records,Work}
stage=$(mktemp -d /System/Installation/Work/native-worker.live.XXXXXXXX)
cleanup() {
    rc=$?
    trap - EXIT
    if [[ -d "$stage/status" ]]; then
        # Preserve the runner's ownership of the parent for the unprivileged media checks.
        cp -a "$stage/status" "$logs/" || true
        if [[ $rc != 0 ]]; then
            for log in "$stage"/status/*-build.log; do
                [[ ! -f "$log" ]] || tail -n 25 "$log" >&2
            done
        fi
    fi
    for file in "$stage/selected.list" "$stage/catalogue.list"; do
        [[ ! -f "$file" ]] || cp "$file" "$logs/"
    done
    chmod -R a+rX "$logs"
    rm -rf -- "$stage"
    exit "$rc"
}
trap cleanup EXIT
mkdir -p "$stage/status"
install -m0755 "$tools/native-component-worker" "$stage/native-component-worker"
for file in filesystem-resources.json filesystem-additional.json temporal-resources.json datatype-resources.json; do
    install -m0644 "$tools/$file" "$stage/$file"
done
"$stage/native-component-worker" --catalogue > "$stage/catalogue.list"
# Install the library by itself before the viewer exists. The full queue
# must recognise the resulting native package and leave it in place.
printf '%s\n' asl > "$stage/selected.list"
env INFILTRATOROS_INSTALL_RUNTIME="$stage" "$stage/native-component-worker" --queue
requester=/System/Libraries/Interface/ASL.so
test -s "$requester"
test ! -e "/Programs/Image Viewer"
dpkg-query -L asl | grep -Fx "$requester"
nm -D --defined-only --format=posix "$requester" | awk '{print $1}' | grep -Fx AslRequest
sha256sum "$requester" > "$logs/requester.sha256"
cp "$stage/status/asl-install.status" "$logs/library-only.status"
printf '%s\n' "${slugs[@]}" > "$stage/selected.list"
env INFILTRATOROS_INSTALL_RUNTIME="$stage" "$stage/native-component-worker" --queue
for slug in "${slugs[@]}"; do
    grep -qx 'state=complete' "$stage/status/$slug-install.status"
    grep -qx 'progress=100' "$stage/status/$slug-install.status"
    name=$(package_name "$slug")
    test "$(dpkg-query -W -f='${Status}' "$name")" = 'install ok installed'
    version=$(dpkg-query -W -f='${Version}' "$name")
    [[ "$version" =~ \+native(1|pgo[0-9]+)$ ]]
    printf '%s %s\n' "$slug" "$version" >> "$logs/installed-versions.txt"
done
grep -qx 'stage=Already current' "$stage/status/asl-install.status"
sha256sum --check "$logs/requester.sha256"
for lib in Expansion Filesystem DOS; do
    resource="/System/Libraries/$lib.so"
    test -s "$resource"
    dpkg-query -L "${lib,,}" | grep -Fx "$resource"
    readelf -d "$resource" | grep -F "Library soname: [$lib.so]"
done
readelf -d /System/Libraries/DOS.so | grep -F 'Shared library: [Filesystem.so]'
dpkg-query -W -f='${Depends}\n' dos | grep -F 'filesystem (>= 0.1.0)'
if dpkg-query -W -f='${Depends} ${Pre-Depends} ${Recommends}' image-viewer | grep -Eq 'asl|gadtools|intuition|graphics'; then
    echo 'Image Viewer must install independently of all desktop libraries' >&2
    exit 1
fi
test -x "/Programs/Image Viewer"
desktop=/usr/share/applications/image-viewer.desktop
dpkg-query -L image-viewer | grep -Fx "/Programs/Image Viewer"
dpkg-query -L image-viewer | grep -Fx "$desktop"
grep -Fx 'Exec="/Programs/Image Viewer" %f' "$desktop"
for slug in "${datatypes[@]}"; do
    case "${slug%%-*}" in
        image) folder=Images ;;
        video) folder=Video ;;
        audio) folder=Audio ;;
        archive) folder=Archives ;;
        document) folder=Documents ;;
        *) exit 1 ;;
    esac
    resource=$(awk -F'"' -v pkg="$slug" '$2=="package"{found=$4==pkg} found && $2=="resource"{print $4;exit}' "$stage/datatype-resources.json")
    [[ $resource == /System/Libraries/"$folder"/*.so ]]
    test -s "$resource"
    dpkg-query -L "$slug" | grep -Fx "$resource"
    version=$(dpkg-query -W -f='${Version}' "$slug")
    if [[ $folder == Images ]]; then minimum=0.2.3; else minimum=0.0.5; fi
    dpkg --compare-versions "${version%%+native*}" ge "$minimum"
    test -z "$(dpkg-query -W -f='${Depends}${Pre-Depends}${Recommends}${Suggests}${Enhances}' "$slug")"
    nm -D --undefined-only "$resource" > "$logs/$slug-imports.txt"
    readelf -dW "$resource" > "$logs/$slug-dynamic.txt"
    test ! -s "$logs/$slug-imports.txt"
    if grep -F '(NEEDED)' "$logs/$slug-dynamic.txt"; then exit 1; fi
    nm -D --defined-only --format=posix "$resource" | awk '{print $1}' |
        grep -Fx "infiltratr_${slug%%-*}_provider_v1"
done
echo "All 25 file providers passed native installation, ownership and ABI export checks"
for slug in "${filesystems[@]}"; do
    id=${slug#filesystem-}
    resource=${filesystem_modules[$slug]}
    [[ $resource == /System/Libraries/Filesystems/*.so ]]
    dpkg-query -L "$(package_name "$slug")" | grep -Fx "$resource" > /dev/null
    test -s "$resource"
    "$stage/native-component-worker" --validate-common-v2 "$resource" "$id"
    nm -D --undefined-only "$resource" > "$logs/$id-imports.txt"
    readelf -dW "$resource" > "$logs/$id-dynamic.txt"
    readelf -SW "$resource" > "$logs/$id-sections.txt"
    if [[ -s "$logs/$id-imports.txt" ]] || grep -F '(NEEDED)' "$logs/$id-dynamic.txt" ||
       grep -F '.infiltrator_boot' "$logs/$id-sections.txt"; then
        echo "$id must be a single standalone driver" >&2
        exit 1
    fi
done
test -s /System/Resources/Manuals/Filesystems/VMFS6.pdf
test -s '/System/Libraries/Calendars/Islamic Umm al-Qura.so'
for pair in filesystem-ofs=0.1.32 filesystem-ffs=1.0.39 filesystem-pfs3=1.1.4 filesystem-vmfs=0.4.0 filesystem-sysv=1.0.4 filesystem-swap0=0.1.1 filesystem-swap=1.1.0 filesystem-xfs4=0.1.0 filesystem-xfs=1.1.0 filesystem-qnx6=0.5.0 filesystem-btrfs=1.0.23 filesystem-ntfs=1.0.117 filesystem-ufs1=1.0.114 filesystem-vmfs6=0.1.0 calendar-islamic-umalqura=1.0.14 filesystem-efs=0.1.18 filesystem-minix1=1.0.4 filesystem-minix2=1.0.4; do
    version=$(dpkg-query -W -f='${Version}' "$(package_name "${pair%=*}")")
    dpkg --compare-versions "${version%%+native*}" ge "${pair#*=}"
done
test ! -e "$stage/status/boot-install.status"
echo "All 48 installed filesystem packages passed ownership, descriptor and standalone linkage checks"
cat "$logs/installed-versions.txt"
# Repeat every selection through the direct single-component entry point.
# A verified current version must not be compiled or installed a second time.
for slug in "${slugs[@]}"; do
    cp "$stage/status/$slug-install.status" "$logs/$slug-first.status"
    name=$(package_name "$slug")
    before=$(dpkg-query -W -f='${Version}' "$name")
    env INFILTRATOROS_INSTALL_RUNTIME="$stage" "$stage/native-component-worker" --component "$slug"
    grep -qx 'state=complete' "$stage/status/$slug-install.status"
    if ! grep -qx 'stage=Already current' "$stage/status/$slug-install.status"; then
        # A GitHub release can advance during the full live run. Only a strict
        # version increase permits a fresh retry of the same skip assertion.
        after=$(dpkg-query -W -f='${Version}' "$name")
        echo "$slug changed during verification from $before to $after"
        dpkg --compare-versions "$after" gt "$before"
        [[ "$after" =~ \+native(1|pgo[0-9]+)$ ]]
        env INFILTRATOROS_INSTALL_RUNTIME="$stage" "$stage/native-component-worker" --component "$slug"
        grep -qx 'state=complete' "$stage/status/$slug-install.status"
        grep -qx 'stage=Already current' "$stage/status/$slug-install.status"
        test "$(dpkg-query -W -f='${Version}' "$name")" = "$after"
    fi
done
echo "Single-component reinstall recognised all verified current packages"
