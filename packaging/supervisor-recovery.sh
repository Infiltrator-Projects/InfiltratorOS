# SPDX-License-Identifier: GPL-3.0-or-later
# Installation binaries and recovery records cannot share the public tree.
# Check both levels before trusting a lock, journal or existing run directory.
prepare_status_root() (
    root=$1
    for path in "${root%/*}" "$root" "$root/Checksums" "$root/Locks" "$root/Records" "$root/Recovery" "$root/Work"; do
        [ ! -L "$path" ] || return 1
        if [ ! -e "$path" ]; then mkdir -m 0755 -- "$path" || return 1; fi
        if [ ! -d "$path" ] || [ "$(stat -c %u -- "$path")" != "$(id -u)" ]; then
            echo "InfiltratorOS: unsafe installation directory: $path" >&2
            return 1
        fi
        mode=$(stat -c %a -- "$path") || return 1
        [ "$((0$mode & 022))" -eq 0 ] || return 1
    done
)

# A pre-1.0.163 worker can still be using the old installation directory.
# Check inherited descriptors without opening paths in the public tree.
check_legacy_workers() (
    [ -d /proc/self/fd ] || return 1
    busy=$(find /proc/[0-9]*/fd -maxdepth 1 -type l \
        \( -lname "$1/provision.lock" -o -lname "$1/provision-pending.lock" \
           -o -lname "$1/native-install.lock" \) -print -quit 2>/dev/null || :)
    if [ -n "$busy" ]; then
        echo 'A previous InfiltratorOS installation is active. Retry after it finishes.' >&2
        return 1
    fi
)

# Called with the provision lock held. Preserve the stage and its logs, never
# remove a possibly orphaned worker's source or package files.
recover_abandoned_supervisor() (
    root=$1
    summary="$root/Records/last-provision.status"
    [ -f "$summary" ] && [ ! -L "$summary" ] || return 0
    grep -Fxq 'state=running' "$summary" || return 0
    previous=$(sed -n 's/^stage=//p' "$summary")
    case "$previous" in "$root/Work"/native-worker.*) ;; *) return 1 ;; esac
    [ "${previous%/*}" = "$root/Work" ] && [ -d "$previous" ] && [ ! -L "$previous" ] &&
        [ "$(stat -c '%u:%a' "$previous")" = "$(id -u):755" ] || return 1
    [ -f "$previous/supervisor-started" ] || return 0
    printf '%s\n' 'Previous provisioning supervisor terminated; retained for diagnosis.' > "$previous/FAILED" || return 1
    temporary=$(mktemp "$root/Records/.recovered-summary.XXXXXXXX") || return 1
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
    [ "${stage%/*}" = "$root/Work" ] && [ -d "$stage" ] && [ ! -L "$stage" ] || return 1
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


# Migrate only known installer-owned state after taking the provisioning lock.
# Unknown files and unresolved jobs remain intact.
migrate_installation_records() (
    base=$1
    for path in "$base"/*.lock "$base"/boot-config.sha256 "$base"/last-provision.status "$base"/legacy.* "$base"/native-worker.*; do
        [ -e "$path" ] && [ ! -L "$path" ] || continue
        [ "$(stat -c %u -- "$path")" = "$(id -u)" ] || continue
        case "${path##*/}" in
            provision.lock|provision-pending.lock)
                # The new lock has already been acquired. An empty, inactive
                # legacy lock contains no installation data.
                if [ -f "$path" ] && [ ! -s "$path" ] && [ -f "$base/Locks/${path##*/}" ]; then
                    rm -f -- "$path" || return 1
                    continue
                fi
                group=Locks ;;
            *.lock) [ -f "$path" ] || continue; group=Locks ;;
            boot-config.sha256) group=Checksums ;;
            last-provision.status)
                if grep -qx 'state=running' "$path"; then
                    group=Recovery
                else
                    group=Records
                fi ;;
            native-worker.*) [ -f "$path/FAILED" ] && [ -f "$path/SUPERVISOR_REAPED" ] || continue; group=Recovery ;;
            legacy.*) group=Recovery ;;
            *) continue ;;
        esac
        target="$base/$group/${path##*/}"
        if [ ! -e "$target" ] && [ ! -L "$target" ]; then mv -T -- "$path" "$target" || return 1; fi
    done
)
