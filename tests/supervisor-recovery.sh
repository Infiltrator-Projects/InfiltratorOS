#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/packaging/supervisor-recovery.sh"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/Work" "$work/Records"
stage=$(mktemp -d "$work/Work/native-worker.XXXXXXXX")
chmod 0755 "$stage"
printf 'state=running\nstage=%s\n' "$stage" > "$work/Records/last-provision.status"
recover_abandoned_supervisor "$work"
grep -Fxq 'state=running' "$work/Records/last-provision.status"
touch "$stage/supervisor-started"
printf 'preserve logs\n' > "$stage/dispatcher.log"
recover_abandoned_supervisor "$work"
grep -Fxq 'state=failed' "$work/Records/last-provision.status"
test -f "$stage/FAILED"
grep -Fxq 'preserve logs' "$stage/dispatcher.log"
# Existing private state must never become shared.
parent="$work/existing"
mkdir -m 0755 "$parent"
legacy="$parent/InfiltratorOS"
mkdir -m 0755 "$legacy"
printf 'old diagnostic\n' > "$legacy/last-provision.status"
original=$(stat -c '%u:%g:%a:%i' "$legacy")
prepare_status_root "$legacy"
test "$(stat -c '%a' "$parent")" = 755
test "$(stat -c '%u:%g:%a:%i' "$legacy")" = "$original"
grep -Fxq 'old diagnostic' "$legacy/last-provision.status"
touch "$legacy/image-jpeg.lock" "$legacy/boot-config.sha256" "$legacy/personal"
mkdir "$legacy/legacy.test" "$legacy/native-worker.test"
touch "$legacy/native-worker.test/FAILED" "$legacy/native-worker.test/SUPERVISOR_REAPED"
migrate_installation_records "$legacy"
migrate_installation_records "$legacy"
grep -Fxq 'old diagnostic' "$legacy/Records/last-provision.status"
test -f "$legacy/Locks/image-jpeg.lock"
test -f "$legacy/Checksums/boot-config.sha256"
test -f "$legacy/personal"
test -d "$legacy/Recovery/legacy.test"
test -f "$legacy/Recovery/native-worker.test/FAILED"
prepare_status_root "$legacy"
test "$(stat -c '%a' "$parent")" = 755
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

    old="$work/old/InfiltratorOS"
    mkdir -p "$old"
    chown 1000:1000 "$old"
    if prepare_status_root "$old"; then exit 1; fi
    exec 7>"$old/provision.lock"
    flock -n 7
    if check_legacy_workers "$old"; then echo 'Missed active installer' >&2; exit 1; fi
    exec 7>&-
    check_legacy_workers "$old"
    echo 'Active legacy worker and private-directory checks passed.'
fi
printf 'Supervisor recovery and existing directory contracts passed.\n'
