#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The package supplies a checksum inventory. Only setup fetches the artwork.
set -eu
umask 022
export LC_ALL=C

ROOT=${INFILTRATR_NATIVE_ROOT:-}
case "$ROOT" in ''|/*) ;; *) echo 'Native root must be absolute' >&2; exit 2 ;; esac
ICON_ROOT="$ROOT/System/Resources/Icons"
MANIFEST="$ROOT/System/Installation/Checksums/icons.sha256"
LEGACY_ROOT="$ICON_ROOT/mercedes"
URL='https://raw.githubusercontent.com/Infiltrator-Projects/InfiltratorOS/87e538689759a5508ee6b246f875140a30d8a9f5/assets/icons/mercedes-icons-v1.tar.xz'
ARCHIVE_SHA256='8d55ccbe5f1eefe3800ab12578a641524742b9482410d95757317434523b342c'
MANIFEST_SHA256='b2ec2614020d4ce67a06bd4af255b96d5ac882cbdd2040e89b83140c40b24b4a'

case "${1:-}" in ''|--remove) ;; *) exit 2 ;; esac
for path in "$ROOT/System" "$ROOT/System/Resources" "$ROOT/System/Installation" "$ROOT/System/Installation/Checksums" \
            "$ICON_ROOT" "$LEGACY_ROOT"; do
    [ ! -L "$path" ] || { echo "Unsafe icon path: $path" >&2; exit 3; }
done
# Verify the exact list of permitted names before using it for installation
# or removal, including when the collection is already present.
[ -f "$MANIFEST" ] && [ ! -L "$MANIFEST" ] &&
    [ "$(sha256sum < "$MANIFEST")" = "$MANIFEST_SHA256  -" ] || {
    echo "Missing or invalid icon inventory: $MANIFEST" >&2; exit 4;
}
while read -r digest flat; do
    category="$ICON_ROOT/${flat%/*}"
    [ ! -L "$category" ] || { echo "Unsafe icon destination: $category" >&2; exit 3; }
    path="$ICON_ROOT/$flat"
    if [ -L "$path" ] || { [ -e "$path" ] && [ ! -f "$path" ]; }; then
        echo "Unsafe icon destination: $path" >&2; exit 3
    fi
done < "$MANIFEST"

if [ "${1:-}" = --remove ]; then
    [ -d "$ICON_ROOT" ] || exit 0
    cd "$ICON_ROOT"
    # Only unmodified catalogue files can be removed. Never fetch on uninstall.
    sha256sum -c --strict "$MANIFEST" 2>/dev/null |
        sed -n 's/: OK$//p' | xargs -r -d '\n' rm -f --
    exit 0
fi

mkdir -p "$ICON_ROOT"
verify_icons() (cd "$1" && sha256sum --check --strict --status "$MANIFEST")

if ! verify_icons "$ICON_ROOT" 2>/dev/null; then
    # Keep staging private and on the destination filesystem for atomic renames.
    work=$(mktemp -d "$ICON_ROOT/.install.XXXXXXXX")
    trap 'rm -rf -- "$work"' EXIT
    trap 'exit 1' HUP INT TERM
    archive="$work/icons.tar.xz"
    echo 'InfiltratorOS: downloading the shared icon catalogue.'
    wget --no-config --no-hsts --https-only --max-redirect=0 --timeout=30 --tries=3 \
        -nv -O "$archive" "$URL" || {
        echo 'InfiltratorOS: could not download the icon catalogue.' >&2; exit 5;
    }
    [ "$(sha256sum < "$archive")" = "$ARCHIVE_SHA256  -" ] || {
        echo 'InfiltratorOS: icon archive checksum mismatch.' >&2; exit 5;
    }

    # Match each original entry to the reviewed destination in archive order.
    # Verify a complete private extraction before installing the first file.
    mkdir "$work/ready"
    tar -xJf "$archive" -C "$work" --no-same-owner --no-same-permissions
    (cd "$work/mercedes" && sha256sum --strict --status -c "$work/SHA256SUMS") || exit 5
    test "$(wc -l < "$work/SHA256SUMS")" -eq 1233
    exec 3< "$MANIFEST"
    while read -r digest source; do
        read -r expected relative <&3 || exit 5
        [ "$digest" = "$expected" ] || exit 5
        target="$ICON_ROOT/$relative"
        if ! cmp -s -- "$work/mercedes/$source" "$target"; then
            install -Dm0644 -- "$work/mercedes/$source" "$work/ready/$relative"
        fi
    done < "$work/SHA256SUMS"
    exec 3<&-
    for category in "$work/ready"/*; do
        [ -d "$category" ] || continue
        mkdir -p -- "$ICON_ROOT/${category##*/}"
        mv -f -t "$ICON_ROOT/${category##*/}" -- "$category/"*
    done
    verify_icons "$ICON_ROOT" || exit 5
    # Remove only verified, unmodified files from either earlier layout.
    while read -r digest source; do
        app=${source%%/*}
        rest=${source#*/}
        variant=${rest%%/*}
        flat=$app-$variant-${rest#*/}
        if [ ! -L "$ICON_ROOT/$flat" ] && [ -f "$ICON_ROOT/$flat" ] &&
           cmp -s -- "$work/mercedes/$source" "$ICON_ROOT/$flat"; then
            rm -f -- "$ICON_ROOT/$flat"
        fi
        previous="$LEGACY_ROOT/$source"
        if [ ! -L "$LEGACY_ROOT/$app" ] && [ ! -L "$LEGACY_ROOT/$app/$variant" ] &&
           [ ! -L "$previous" ] && [ -f "$previous" ] &&
           cmp -s -- "$work/mercedes/$source" "$previous"; then
            rm -f -- "$previous"
        fi
    done < "$work/SHA256SUMS"
    for app in adapter connect eco-coach finance logbook remote-parking; do
        [ ! -L "$LEGACY_ROOT/$app" ] || continue
        for variant in default night; do
            rmdir -- "$LEGACY_ROOT/$app/$variant" 2>/dev/null || :
        done
        rmdir -- "$LEGACY_ROOT/$app" 2>/dev/null || :
    done
    rmdir -- "$LEGACY_ROOT" 2>/dev/null || :
    rm -rf -- "$work"
    trap - EXIT HUP INT TERM
fi
