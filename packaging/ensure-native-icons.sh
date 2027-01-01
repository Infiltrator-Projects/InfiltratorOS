#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The package supplies a checksum inventory. Only setup fetches the artwork.
set -eu
umask 022
export LC_ALL=C

ROOT=${INFILTRATR_NATIVE_ROOT:-}
case "$ROOT" in ''|/*) ;; *) echo 'Native root must be absolute' >&2; exit 2 ;; esac
ICON_ROOT="$ROOT/System/Resources/Icons"
MANIFEST="$ROOT/System/Resources/Documentation/InfiltratorOS-icons.sha256"
LEGACY_ROOT="$ICON_ROOT/mercedes"
URL='https://raw.githubusercontent.com/Infiltrator-Projects/InfiltratorOS/87e538689759a5508ee6b246f875140a30d8a9f5/assets/icons/mercedes-icons-v1.tar.xz'
ARCHIVE_SHA256='8d55ccbe5f1eefe3800ab12578a641524742b9482410d95757317434523b342c'
MANIFEST_SHA256='07ba4d2a00b8641828f5c90b6152df50478b625d942d4e2f8cda86bc0e696678'

case "${1:-}" in ''|--remove) ;; *) exit 2 ;; esac
for path in "$ROOT/System" "$ROOT/System/Resources" "$ROOT/System/Resources/Documentation" \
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

    # Flatten the app and day/night names, including archive hard-link targets.
    mkdir "$work/flat" "$work/ready"
    tar -xJf "$archive" -C "$work/flat" --no-same-owner --no-same-permissions \
        --transform='s,^mercedes/,,;s,/,-,g' --wildcards 'mercedes/*'
    verify_icons "$work/flat" || {
        echo 'InfiltratorOS: extracted icons do not match the inventory.' >&2; exit 5;
    }
    # Publish independent files, leaving valid installed icons untouched.
    set --
    while read -r digest flat; do
        if [ ! -f "$ICON_ROOT/$flat" ] || ! cmp -s -- "$work/flat/$flat" "$ICON_ROOT/$flat"; then
            set -- "$@" "$work/flat/$flat"
        fi
    done < "$MANIFEST"
    if [ "$#" -gt 0 ]; then
        install -m 0644 -t "$work/ready" -- "$@"
        mv -f -t "$ICON_ROOT" -- "$work/ready/"*
    fi
    verify_icons "$ICON_ROOT" || {
        echo 'InfiltratorOS: installed icon verification failed.' >&2; exit 5;
    }
    rm -rf -- "$work"
    trap - EXIT HUP INT TERM
fi

# Migrate only unchanged old layout entries when a legacy directory exists.
[ -d "$LEGACY_ROOT" ] || exit 0
# Locally modified and custom legacy icons are preserved.
for app in adapter connect eco-coach finance logbook remote-parking; do
    for variant in default night; do
        dir="$LEGACY_ROOT/$app/$variant"
        [ ! -L "$LEGACY_ROOT/$app" ] && [ ! -L "$dir" ] || {
            echo "Unsafe legacy icon directory: $dir" >&2; exit 3;
        }
    done
done
while IFS= read -r entry || [ -n "$entry" ]; do
    [ -n "$entry" ] || continue
    digest=${entry%%  *}
    flat=${entry#*  }
    case "$flat" in *..*|*/*|*[!a-zA-Z0-9._-]*|'') continue ;; esac
    case "$digest" in *[!0-9a-f]*|'') continue ;; esac
    [ "${#digest}" -eq 64 ] || continue
    [ -f "$ICON_ROOT/$flat" ] && [ ! -L "$ICON_ROOT/$flat" ] || continue
    for app in adapter connect eco-coach finance logbook remote-parking; do
        case "$flat" in "$app"-*) ;; *) continue ;; esac
        for variant in default night; do
            prefix="$app-$variant-"
            case "$flat" in "$prefix"*) ;; *) continue ;; esac
            filename=${flat#"$prefix"}
            previous="$LEGACY_ROOT/$app/$variant/$filename"
            if [ -f "$previous" ] && [ ! -L "$previous" ] && \
                printf '%s  %s\n' "$digest" "$previous" | sha256sum -c - >/dev/null 2>&1; then
                if cmp -s -- "$previous" "$ICON_ROOT/$flat"; then rm -f -- "$previous"; fi
            fi
            break
        done
        break
    done
done < "$MANIFEST"
for app in adapter connect eco-coach finance logbook remote-parking; do
    for variant in default night; do
        rmdir -- "$LEGACY_ROOT/$app/$variant" 2>/dev/null || :
    done
    rmdir -- "$LEGACY_ROOT/$app" 2>/dev/null || :
done
rmdir -- "$LEGACY_ROOT" 2>/dev/null || :
