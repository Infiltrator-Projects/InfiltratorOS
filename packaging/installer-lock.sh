# SPDX-License-Identifier: GPL-3.0-or-later
# Each dpkg phase runs independently, including before unpack. Stage the
# verified helper only for the lock operation in the protected status root.
provision_lock() (
    umask 077
    lockdir=$(mktemp -d "$STATUS_ROOT/.lock-helper.XXXXXXXX") || exit 2
    trap 'rm -rf -- "$lockdir"' EXIT
    printf '%s' '@LOCK_PAYLOAD@' | base64 -d > "$lockdir/lock" || exit 2
    printf '%s  %s\n' '@LOCK_SHA256@' "$lockdir/lock" | sha256sum -c - >/dev/null || exit 2
    chmod 0700 "$lockdir/lock" || exit 2
    "$lockdir/lock" "$@"
)
