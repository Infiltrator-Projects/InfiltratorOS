# SPDX-License-Identifier: GPL-3.0-or-later
# The shared temporary root is sticky and writable by all users. Keep the
# privileged installation directory installer-owned and non-writable by
# other users; never follow symlinks or take over an untrusted directory.
prepare_status_root() (
    root=$1
    parent=${root%/*}
    owner="$(id -u):$(id -g)"
    fail() {
        echo "InfiltratorOS: unsafe or inaccessible temporary directory: $1" >&2
        return 1
    }
    if [ -L "$parent" ]; then
        fail "$parent"; return 1
    fi
    if [ ! -d "$parent" ]; then
        mkdir -m 0755 -- "$parent" || return 1
    fi
    if [ -L "$parent" ] || [ "$(stat -c '%u:%g' -- "$parent")" != "$owner" ]; then
        fail "$parent"; return 1
    fi
    chmod 1777 -- "$parent" || return 1
    if [ -L "$root" ]; then
        fail "$root"; return 1
    fi
    if [ ! -d "$root" ]; then
        mkdir -m 0755 -- "$root" || return 1
    fi
    if [ -L "$root" ] || [ "$(stat -c '%u' -- "$root")" != "$(id -u)" ]; then
        fail "$root"; return 1
    fi
    mode=$(stat -c '%a' -- "$root") || return 1
    if [ "$((0$mode & 022))" -ne 0 ]; then
        fail "$root"; return 1
    fi
)

# Called with the provision lock held. Preserve the stage and its logs, never
# remove a possibly orphaned worker's source or package files.
recover_abandoned_supervisor() (
    root=$1
    summary="$root/last-provision.status"
    [ -f "$summary" ] && [ ! -L "$summary" ] || return 0
    grep -Fxq 'state=running' "$summary" || return 0
    previous=$(sed -n 's/^stage=//p' "$summary")
    case "$previous" in "$root"/native-worker.*) ;; *) return 1 ;; esac
    [ "${previous%/*}" = "$root" ] && [ -d "$previous" ] && [ ! -L "$previous" ] &&
        [ "$(stat -c '%u:%a' "$previous")" = "$(id -u):755" ] || return 1
    [ -f "$previous/supervisor-started" ] || return 0
    printf '%s\n' 'Previous provisioning supervisor terminated; retained for diagnosis.' > "$previous/FAILED" || return 1
    temporary=$(mktemp "$root/.recovered-summary.XXXXXXXX") || return 1
    printf 'state=failed\nstage=%s\n' "$previous" > "$temporary" || return 1
    chmod 0644 "$temporary" && mv -fT -- "$temporary" "$summary"
)
