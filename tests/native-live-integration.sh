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
slugs=(filesystem-btrfs filesystem-ofs clock-binary filesystem-efs calendar-islamic-umalqura filesystem-vmfs6)
for slug in "${slugs[@]}"; do
    name="infiltrator-$slug"
    if dpkg-query -W -f='${Status}' "$name" 2>/dev/null | grep -q '^install ok installed$'; then
        echo "Unexpected pre-existing package: $name" >&2
        exit 1
    fi
done
install -d -m0777 /Temporary
install -d -m0755 /System/Installation
stage=$(mktemp -d /System/Installation/native-worker.live.XXXXXXXX)
cleanup() {
    rc=$?
    trap - EXIT
    if [[ -d "$stage/status" ]]; then
        cp -a "$stage/status/." "$logs/" || true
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
for file in filesystem-resources.json filesystem-additional.json temporal-resources.json; do
    install -m0644 "$tools/$file" "$stage/$file"
done
"$stage/native-component-worker" --catalogue > "$stage/catalogue.list"
printf '%s\n' "${slugs[@]}" > "$stage/selected.list"
env INFILTRATOROS_INSTALL_RUNTIME="$stage" "$stage/native-component-worker" --queue
for slug in "${slugs[@]}"; do
    grep -qx 'state=complete' "$stage/status/$slug-install.status"
    grep -qx 'progress=100' "$stage/status/$slug-install.status"
    test "$(dpkg-query -W -f='${Status}' "infiltrator-$slug")" = 'install ok installed'
    version=$(dpkg-query -W -f='${Version}' "infiltrator-$slug")
    [[ "$version" =~ \+native(1|pgo[0-9]+)$ ]]
    printf '%s %s\n' "$slug" "$version" >> "$logs/installed-versions.txt"
done
for id in btrfs ofs efs vmfs6; do
    resource="/System/Filesystems/${id^^}.so"
    test -s "$resource"
    "$stage/native-component-worker" --validate-common-v2 "$resource" "$id"
done
test -s /System/Resources/Documentation/Filesystem-VMFS6.pdf
test -s '/System/Resources/Calendars/Islamic Umm al-Qura Calendar.so'
module=/System/Filesystems/BTRFS.so
test -z "$(nm -D --undefined-only "$module")"
readelf -dW "$module" > "$logs/btrfs-dynamic.txt"
readelf -SW "$module" > "$logs/btrfs-sections.txt"
if grep -F '(NEEDED)' "$logs/btrfs-dynamic.txt" || grep -F '.infiltrator_boot' "$logs/btrfs-sections.txt"; then
    echo 'Btrfs must be a single standalone driver' >&2
    exit 1
fi
for pair in filesystem-btrfs=1.0.22 filesystem-vmfs6=0.1.0 calendar-islamic-umalqura=1.0.14 filesystem-efs=0.1.18; do
    version=$(dpkg-query -W -f='${Version}' "infiltrator-${pair%=*}")
    dpkg --compare-versions "${version%%+native*}" ge "${pair#*=}"
done
test ! -e "$stage/status/boot-install.status"
echo "Real provider build, installation and descriptor contracts passed"
# Repeat every selection through the direct single-component entry point.
# A verified current version must not be compiled or installed a second time.
for slug in "${slugs[@]}"; do
    cp "$stage/status/$slug-install.status" "$logs/$slug-first.status"
    env INFILTRATOROS_INSTALL_RUNTIME="$stage" "$stage/native-component-worker" --component "$slug"
    grep -qx 'state=complete' "$stage/status/$slug-install.status"
    grep -qx 'stage=Already current' "$stage/status/$slug-install.status"
done
echo "Single-component reinstall recognised all verified current packages"
