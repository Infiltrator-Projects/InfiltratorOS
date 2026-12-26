#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/packaging/supervisor-recovery.sh"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
stage=$(mktemp -d "$work/native-worker.XXXXXXXX")
chmod 0755 "$stage"
printf 'state=running\nstage=%s\n' "$stage" > "$work/last-provision.status"
recover_abandoned_supervisor "$work"
grep -Fxq 'state=running' "$work/last-provision.status"
touch "$stage/supervisor-started"
printf 'preserve logs\n' > "$stage/dispatcher.log"
recover_abandoned_supervisor "$work"
grep -Fxq 'state=failed' "$work/last-provision.status"
test -f "$stage/FAILED"
grep -Fxq 'preserve logs' "$stage/dispatcher.log"
# Upgrade a legacy 0755 temporary root without changing protected state.
parent="$work/existing"
mkdir -m 0755 "$parent"
legacy="$parent/InfiltratorOS"
mkdir -m 0755 "$legacy"
printf 'old diagnostic\n' > "$legacy/last-provision.status"
original=$(stat -c '%u:%g:%a:%i' "$legacy")
prepare_status_root "$legacy"
test "$(stat -c '%a' "$parent")" = 1777
test "$(stat -c '%u:%g:%a:%i' "$legacy")" = "$original"
grep -Fxq 'old diagnostic' "$legacy/last-provision.status"
prepare_status_root "$legacy"
test "$(stat -c '%a' "$parent")" = 1777
test "$(stat -c '%u:%g:%a:%i' "$legacy")" = "$original"
prepare_status_root "$parent/new"
test "$(stat -c '%a' "$parent/new")" = 755
mkdir -m 0777 "$parent/unsafe"
if prepare_status_root "$parent/unsafe"; then exit 1; fi
ln -s "$legacy" "$parent/link"
if prepare_status_root "$parent/link"; then exit 1; fi
if [ "$(id -u)" = 0 ]; then
    mkdir -m 0755 "$parent/foreign"
    chown 65534:65534 "$parent/foreign"
    if prepare_status_root "$parent/foreign"; then exit 1; fi

    # Reproduce a real upgrade from the 1.0.155 layout. A user-created
    # directory and its untrusted data must stay intact and out of the run.
    old="$work/user-owned/InfiltratorOS"
    mkdir -p "$old"
    chmod 1777 "$work/user-owned"
    chmod 0755 "$old"
    chown 1000:1000 "$old"
    printf 'preserve\n' > "$old/manual.log"
    printf 'outside\n' > "$work/sentinel"
    ln -s "$work/sentinel" "$old/last-provision.status"
    ln -s "$work/sentinel" "$old/preinstall-fake.pending"
    original=$(stat -c '%u:%g:%a:%i' "$old")
    exec 7>"$old/provision.lock"
    flock -n 7
    if prepare_status_root "$old"; then echo 'Moved active run' >&2; exit 1; fi
    test "$(stat -c '%u:%g:%a:%i' "$old")" = "$original"
    flock -u 7
    exec 7>&-
    prepare_status_root "$old"
    set -- "$work/user-owned"/.infiltratoros-preserved.*
    test "$#" -eq 1
    test "$(stat -c '%u:%a' "$1")" = 0:700
    test "$(stat -c '%u:%g:%a:%i' "$1/original")" = "$original"
    grep -Fxq preserve "$1/original/manual.log"
    test -L "$1/original/last-provision.status"
    grep -Fxq outside "$work/sentinel"
    test "$(stat -c '%u:%g:%a' "$old")" = 0:0:755
    test -z "$(ls -A "$old")"
    identity=$(stat -c '%i' "$old")
    prepare_status_root "$old"
    test "$(stat -c '%i' "$old")" = "$identity"
    echo 'UID 1000 migration, locked stage refusal and safe retry passed.'
fi
printf 'Supervisor recovery and existing directory contracts passed.\n'
