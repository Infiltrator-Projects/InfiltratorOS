#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Boot a disposable copy; the downloadable development disk stays pristine.
set -euo pipefail
[[ $# = 2 ]] || { echo "Usage: $0 DEVELOPMENT-IMAGE EVIDENCE-DIRECTORY" >&2; exit 2; }
image=$(realpath "$1")
mkdir -p "$2"
work=$(realpath "$2")
[[ ! -e "$work/development-test.img" ]]
cp --sparse=always "$image" "$work/development-test.img"
boot() (
    local number=$1 log="$work/development-serial-$1.log"
    local qemu_pid= console_fd
    trap 'if [[ -n $qemu_pid ]]; then kill "$qemu_pid" 2>/dev/null || true; wait "$qemu_pid" 2>/dev/null || true; fi' EXIT
    cp /usr/share/OVMF/OVMF_VARS_4M.fd "$work/development-vars-$number.fd"
    mkfifo "$work/development-console-$number.fifo"
    exec {console_fd}<>"$work/development-console-$number.fifo"
    timeout 180 qemu-system-x86_64 -machine q35,accel=tcg -cpu max -m 768 \
        -display none -monitor none -chardev stdio,id=serial,signal=off \
        -serial chardev:serial -no-reboot -nic user,model=e1000,restrict=on \
        -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
        -drive "if=pflash,format=raw,file=$work/development-vars-$number.fd" \
        -drive "if=none,format=raw,id=root,file=$work/development-test.img" \
        -device nvme,drive=root,serial=infiltrator-development \
        <&"$console_fd" > "$log" 2>"$work/development-qemu-$number.log" &
    qemu_pid=$!
    await_text() {
        local wanted=$1
        for attempt in {1..1500}; do
            grep -Fq "$wanted" "$log" 2>/dev/null && return 0
            kill -0 "$qemu_pid" 2>/dev/null || break
            sleep 0.1
        done
        tail -n 80 "$log" "$work/development-qemu-$number.log" >&2 || true
        return 1
    }
    await_text 'InfiltratorOS native development console'
    printf '%s\n' identity >&"$console_fd"
    await_text 'uid: 65534 gid: 65534'
    printf '%s\n' uname >&"$console_fd"
    await_text 'kernel: 0.1.9'
    printf '%s\n' 'cd /System/Commands' pwd >&"$console_fd"
    await_text 'cwd: /System/Commands'
    printf '%s\n' 'ls /System/Resources' >&"$console_fd"
    await_text 'entry: Icons'
    printf '%s\n' 'cat /System/State/boot-count' >&"$console_fd"
    await_text 'end file'
    printf '%s\n' 'cat /run/network-lease' >&"$console_fd"
    await_text 'address=10.0.2.15 gateway=0.0.0.0 dns=0.0.0.0'
    await_text 'file: /run/network-lease'
    printf '%s\n' 'cat /proc/net/route' >&"$console_fd"
    await_text 'file: /proc/net/route'
    printf '%s\n' exit >&"$console_fd"
    exec {console_fd}>&-
    if ! wait "$qemu_pid"; then
        tail -n 80 "$log" "$work/development-qemu-$number.log" >&2 || true
        return 1
    fi
    qemu_pid=
    trap - EXIT
    tr -d '\r' < "$log" > "$work/development-normalized-$number.log"
    local normalized="$work/development-normalized-$number.log"
    ! grep -Fq INFILTRATOR_SYSTEM_FAILURE "$normalized"
    grep -Fxq "INFILTRATOR_SYSTEM_READY kernel=0.1.9 boot=$number" "$normalized"
    grep -Fxq 'INFILTRATOR_NETWORK_READY address=10.0.2.15 gateway=0.0.0.0 dns=0.0.0.0' "$normalized"
    grep -Fxq 'uid: 65534 gid: 65534' "$normalized"
    grep -Fxq 'entry: Fonts' "$normalized"
    grep -Fxq 'entry: Icons' "$normalized"
    grep -Fxq 'INFILTRATOR_SYSTEM_SHUTDOWN' "$normalized"
    awk -v expected="$number" '$0=="file: /System/State/boot-count" {if (getline > 0 && $0==expected) found=1} END {exit !found}' "$normalized"
    awk '$0=="file: /run/network-lease" {if (getline > 0 && $0=="address=10.0.2.15 gateway=0.0.0.0 dns=0.0.0.0") found=1} END {exit !found}' "$normalized"
    # Require the connected subnet and no default route, not merely a marker.
    awk '$0=="file: /proc/net/route" {reading=1; next}
        reading && $0=="end file" {reading=0}
        reading && $1=="eth0" {if ($2=="00000000") bad=1;
            if ($2=="0002000A" && $3=="00000000" && $8=="00FFFFFF") subnet=1}
        END {exit !(subnet && !bad)}' "$normalized"
    dd if="$work/development-test.img" of="$work/development-readback.img" bs=1M skip=65 count=128 status=none
    e2fsck -fn "$work/development-readback.img" > "$work/development-fsck-$number.log" 2>&1
    debugfs -R 'cat /System/State/boot-count' "$work/development-readback.img" \
        > "$work/development-state-$number.txt" 2>>"$work/development-debugfs.log"
    grep -Fxq "$number" "$work/development-state-$number.txt"
)
boot 1
boot 2
echo INFILTRATOR_DEVELOPMENT_TWO_BOOTS_PASS | tee "$work/development-result.txt"
