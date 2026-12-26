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
    # Older installations can leave this exact name owned by a desktop
    # user. Preserve the entire directory without trusting any of its files
    # as root, including lock names, pending journals and symlinks.
    if [ -d "$root" ] && [ "$(stat -c %u -- "$root")" != "$(id -u)" ]; then
        [ "$(id -u)" = 0 ] && [ "${root##*/}" = InfiltratorOS ] &&
            [ "$(stat -c %d -- "$root")" = "$(stat -c %d -- "$parent")" ] || {
                fail "$root"; return 1;
            }
        if mountpoint -q -- "$root"; then fail "$root"; return 1; fi
        # An inherited flock may outlive the process that acquired it. Check
        # open descriptors without opening lock paths in a user-owned tree.
        [ -d /proc/self/fd ] || { fail "$root"; return 1; }
        busy=$(find /proc/[0-9]*/fd -maxdepth 1 -type l \
            \( -lname "$root/provision.lock" -o -lname "$root/provision-pending.lock" \
               -o -lname "$root/native-install.lock" \) -print -quit 2>/dev/null || :)
        if [ -n "$busy" ]; then
            echo "InfiltratorOS installation is active. Retry after it finishes." >&2
            return 1
        fi
        saved=$(mktemp -d "$parent/.infiltratoros-preserved.XXXXXXXX") || return 1
        if ! mv -T -- "$root" "$saved/original"; then
            rmdir -- "$saved" 2>/dev/null || :
            fail "$root"; return 1
        fi
        echo "InfiltratorOS preserved the previous user-owned directory at $saved/original." >&2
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


# The protected parent prevents replacement of Logs itself. Users may
# unlink any completed log inside it. Never consume files from this
# untrusted directory as installer input or open them for root writes.
prepare_disposable_logs() (
    root=$1
    logs="$root/Logs"
    if [ ! -e "$logs" ] && [ ! -L "$logs" ]; then
        mkdir -m 0755 -- "$logs" || return 1
    fi
    if [ -L "$logs" ] || [ ! -d "$logs" ] ||
       [ "$(stat -c '%u' -- "$logs")" != "$(id -u)" ]; then
        echo "InfiltratorOS: unsafe log directory: $logs" >&2
        return 1
    fi
    chmod 0777 -- "$logs" || return 1
    # Migrate the previous archive under the existing provision lock.
    # A rename replaces a directory entry rather than following a symlink.
    previous="$root/last-provision-logs.tar.gz"
    if [ -f "$previous" ] && [ ! -L "$previous" ]; then
        mv -fT -- "$previous" "$logs/last-provision-logs.tar.gz" || return 1
    fi
)

# Called only after the dispatcher has reaped all workers and reported success.
# Archive regular diagnostic files, not source trees, installers or rollback DEBs.
# Publish the completed archive into disposable, user-clearable storage.
archive_completed_run() (
    root=$1
    stage=$2
    [ "${stage%/*}" = "$root" ] && [ -d "$stage" ] && [ ! -L "$stage" ] || return 1
    case "${stage##*/}" in native-worker.*) ;; *) return 1 ;; esac
    [ -f "$stage/SUPERVISOR_REAPED" ] || return 1
    archive=$(mktemp "$root/.provision-logs.XXXXXXXX") || return 1
    trap 'rm -f -- "$archive"' EXIT
    (
        cd "$stage" || exit 1
        # Only the known top-level diagnostics and immediate status records.
        printf '%s\0' dispatcher.log selected.list phase > .archive-files || exit 1
        find status -maxdepth 1 -type f \( -name '*.log' -o -name '*.status' \) \
            -print0 >> .archive-files || exit 1
        tar --null --no-recursion -czf "$archive" -T .archive-files
    ) || return 1
    chmod 0600 "$archive" || return 1
    prepare_disposable_logs "$root" || return 1
    mv -fT -- "$archive" "$root/Logs/last-provision-logs.tar.gz" || return 1
)
