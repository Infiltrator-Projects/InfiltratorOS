#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Only run via the disposable GitHub-hosted component jobs. BOOT is tested
# separately by tests/uefi-vm.sh inside a fresh guest with its own EFI disk.
set -euo pipefail
[[ $# = 3 && $1 = --disposable-ci && $(id -u) = 0 && $RUNNER_ENVIRONMENT = github-hosted ]]
group=$2
logs=$(realpath "$3")
[[ ! -e /System/Installation && -d $logs ]]
install -d -m 0755 /System/Installation
install -d -m 0777 /Temporary
stage=$(mktemp -d /System/Installation/native-worker.verify.XXXXXXXX)
control=$(mktemp -d)
cleanup() {
    rc=$?
    trap - EXIT
    if [[ -d "$stage/status" ]]; then
        cp -a "$stage/status" "$logs/" || true
        if [[ $rc != 0 ]]; then
            for status in "$stage"/status/*-install.status; do
                [[ -f "$status" ]] || continue
                if ! grep -qx state=complete "$status"; then
                    cat "$status"
                    tail -n 24 "${status%-install.status}-build.log" || true
                fi
            done
        fi
    fi
    for file in "$stage/selected.list" "$stage/catalogue.list"; do
        [[ ! -f "$file" ]] || cp "$file" "$logs/"
    done
    chmod -R a+rX "$logs"
    rm -rf -- "$stage" "$control"
    exit "$rc"
}
trap cleanup EXIT
if [[ $group == filesystem || $group == calendar || $group == clock || $group == app-calendar ]]; then
    # Exercise the current worker with the manifests from the same commit.
    c++ -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic -pthread \
        $(pkg-config --cflags libcurl json-c openssl) -Isrc/infiltratr-common/include \
        packaging/native-component-worker.cpp -o "$stage/native-component-worker" \
        $(pkg-config --libs libcurl json-c openssl) -ldl
    cp packaging/filesystem-resources.json packaging/filesystem-additional.json \
       packaging/temporal-resources.json packaging/datatype-resources.json "$stage/"
    catalogue_count=138
else
    # The pinned 1.0.171 runtime predates the 21 DataTypes providers.
    catalogue_count=108
    deb=$control/os.deb
    curl -fsSL --proto '=https' --proto-redir '=https' --retry 4 --max-time 240 \
        https://github.com/Infiltrator-Projects/InfiltratorOS/releases/download/v1.0.171/infiltratoros_1.0.171_amd64.deb -o "$deb"
    echo "75c19e9e514b70c65c449cabe58938d34a201d94cd96bfe3c7858b59a8ca36fe  $deb" | sha256sum -c -
    dpkg-deb -e "$deb" "$control/scripts"
    sed -n '/^__INFILTRATOROS_NATIVE_BUNDLE_BEGIN__$/,/^__INFILTRATOROS_NATIVE_BUNDLE_END__$/p' \
        "$control/scripts/postinst" | sed '1d;$d' | base64 -d | tar -xzf - -C "$stage"
fi
mkdir -p "$stage/status"
"$stage/native-component-worker" --catalogue > "$stage/catalogue.list"
test "$(sort -u "$stage/catalogue.list" | wc -l)" -eq "$catalogue_count"
case "$group" in
    filesystem) count=48 ;;
    calendar) count=31 ;;
    clock) count=23 ;;
    app-calendar) count=4; selection=(calendar calendar-gregorian clock-standard-24 clock-standard-12) ;;
    app-defragmenter) count=6; selection=(defragmenter filesystem-ext2 filesystem-xfs4 filesystem-xfs filesystem-swap0 filesystem-swap) ;;
    app-files|app-calculator|app-system-monitor) count=1; selection=("${group#app-}") ;;
    *) exit 2 ;;
esac
if [[ $group = app-* ]]; then
    printf '%s\n' "${selection[@]}" > "$stage/selected.list"
else
    grep "^$group-" "$stage/catalogue.list" > "$stage/selected.list"
fi
test "$(sort -u "$stage/selected.list" | wc -l)" -eq "$count"
if grep -q '^filesystem-' "$stage/selected.list"; then
    source "$(dirname "$0")/filesystem-packages.sh" "$stage"
fi
while read -r slug; do
    [[ $slug != boot ]]
    grep -Fxq "$slug" "$stage/catalogue.list"
done < "$stage/selected.list"
env INFILTRATOROS_INSTALL_RUNTIME="$stage" "$stage/native-component-worker" --queue
test ! -e "$stage/status/boot-install.status"
while read -r slug; do
    grep -qx 'state=complete' "$stage/status/$slug-install.status"
    grep -qx 'progress=100' "$stage/status/$slug-install.status"
    case "$slug" in
        filesystem-*) pkg=${filesystem_packages[$slug]} ;;
        calendar-*|clock-*) pkg=infiltrator-$slug ;;
        *) pkg=$slug ;;
    esac
    test "$(dpkg-query -W -f='${Status}' "$pkg")" = 'install ok installed'
    version=$(dpkg-query -W -f='${Version}' "$pkg")
    [[ "$version" == *+native* ]]
    case "$slug" in
        calendar|calendar-*|clock-*)
            dpkg-query -W -f='${Depends}\n${Pre-Depends}\n' "$pkg" > "$control/requirements"
            if [[ $slug == calendar ]]; then
                binaries=(/usr/lib/x86_64-linux-gnu/libcalendar.so.0.0.0 /usr/libexec/calendar-about)
            else
                mapfile -t binaries < <(dpkg-query -L "$pkg" | grep -E '^/System/Resources/(Calendars|Clocks)/[^/]+\.so$')
                test "${#binaries[@]}" -eq 1
            fi
            for binary in "${binaries[@]}"; do
                readelf -dW "$binary" >> "$control/requirements"
                strings -a "$binary" >> "$control/requirements"
            done
            if grep -Ei 'libicu|icu-devtools|icu-i18n|ucal_open|udat_format' "$control/requirements"; then
                echo "Unexpected ICU dependency in $pkg" >&2
                exit 1
            fi
            ;;
    esac
    printf '%s\t%s\n' "$pkg" "$version" | tee -a "$logs/installed.tsv"
done < "$stage/selected.list"
test "$(wc -l < "$logs/installed.tsv")" -eq "$count"
