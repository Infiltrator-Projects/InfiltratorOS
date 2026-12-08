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
fi
printf 'Supervisor recovery and existing directory contracts passed.\n'
