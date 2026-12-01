#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# All images are ordinary files. Never mount or write to a host block device.
set -euo pipefail
[[ $# = 3 ]] || { echo "Usage: independent-root.sh KERNEL DEB EVIDENCE-DIRECTORY" >&2; exit 2; }
kernel=$(realpath "$1")
deb=$(realpath "$2")
mkdir -p "$3"
work=$(realpath "$3")
[[ ! -e "$work/disk.img" ]] || { echo "Refusing to overwrite existing trial" >&2; exit 1; }
source=$(cd "$(dirname "$0")/.." && pwd)
root="$work/root"
mkdir -p "$root"/{dev,proc,sys,run,tmp,Programs,Temporary,Volumes,System/State,System/Commands/Init,System/Commands/Qualification,System/Commands/Console,System/Resources}
chmod 1777 "$root/tmp"
printf "%s\n" "private-console-fixture" > "$root/System/State/console-private"
chmod 0600 "$root/System/State/console-private"
dpkg-deb -x "$deb" "$work/package"
for kind in Fonts Icons; do
    cp -a "$work/package/System/Resources/$kind" "$root/System/Resources/"
    test -n "$(find "$root/System/Resources/$kind" -type f -print -quit)"
done
# No Mint root, no Debian maintainer scripts, no distribution init.
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/init.c" "$source/independent/service-supervisor.c" -o "$root/System/Commands/Init/init"
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/boot-state.c" -o "$root/System/Commands/Qualification/boot-state"
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/network.c" "$source/independent/dhcp.c" -o "$root/System/Commands/Qualification/network"
cc -std=c11 -O2 -Wall -Wextra -Werror \
    "$source/tests/independent-network-oracle.c" -o "$work/network-oracle"
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/service-supervisor.c" "$source/tests/independent-service-test.c" \
    -o "$root/System/Commands/Qualification/service-test"
"$root/System/Commands/Qualification/service-test" > "$work/service-host.log"
grep -Fxq INDEPENDENT_ROOT_SERVICE_LIFECYCLE_PASS "$work/service-host.log"
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/service-supervisor.c" "$source/tests/independent-identity-test.c" \
    -o "$root/System/Commands/Qualification/identity-test"
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/device.c" -o "$root/System/Commands/Qualification/device"
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/service-manager.c" "$source/tests/independent-manager-test.c" \
    -o "$root/System/Commands/Qualification/manager-test"
"$root/System/Commands/Qualification/manager-test" > "$work/manager-host.log"
grep -Fxq INDEPENDENT_ROOT_CONCURRENT_SERVICES_PASS "$work/manager-host.log"
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/console.c" -o "$root/System/Commands/Console/console"
install -m 0755 "$(command -v busybox)" "$root/System/Commands/Qualification/busybox"
(cd "$root" && find System/Resources/Fonts System/Resources/Icons -type f -print0 |
    LC_ALL=C sort -z | xargs -0 -r sha256sum > System/Resources/qualification.sha256)
test -s "$root/System/Resources/qualification.sha256"
cp "$root/System/Resources/qualification.sha256" "$work/resource-manifest.sha256"

# GPT disk: 64 MiB FAT ESP at 1 MiB, 128 MiB EXT4 root at 65 MiB.
# EFI fallback is confined to this disposable image, never a host ESP.
truncate -s 196M "$work/disk.img"
sgdisk -n 1:2048:+64M -t 1:ef00 -n 2:133120:+128M -t 2:8300 "$work/disk.img"
truncate -s 64M "$work/esp.img"
mkfs.fat -F 32 "$work/esp.img"
mmd -i "$work/esp.img" ::/EFI ::/EFI/BOOT
mcopy -i "$work/esp.img" "$kernel" ::/EFI/BOOT/BOOTX64.EFI
truncate -s 128M "$work/root.img"
mkfs.ext4 -q -F -b 4096 -d "$root" "$work/root.img"
dd if="$work/esp.img" of="$work/disk.img" bs=1M seek=1 conv=notrunc status=none
dd if="$work/root.img" of="$work/disk.img" bs=1M seek=65 conv=notrunc status=none
sgdisk -p "$work/disk.img" > "$work/partitions.txt"
sha256sum "$kernel" "$deb" "$work/disk.img" > "$work/input-hashes.txt"

boot() (
    local number=$1 marker=$2 log="$work/serial-$1.log"
    local oracle_pid qemu_pid= ready=0 console_fd
    "$work/network-oracle" > "$work/network-oracle-$number.log" 2>&1 &
    oracle_pid=$!
    trap 'if [[ -n $qemu_pid ]]; then kill "$qemu_pid" 2>/dev/null || true; wait "$qemu_pid" 2>/dev/null || true; fi; kill "$oracle_pid" 2>/dev/null || true; wait "$oracle_pid" 2>/dev/null || true' EXIT
    for attempt in {1..50}; do
        if grep -Fxq ORACLE_READY "$work/network-oracle-$number.log"; then ready=1; break; fi
        kill -0 "$oracle_pid" || return 1
        sleep 0.1
    done
    [[ $ready = 1 ]] || return 1
    cp /usr/share/OVMF/OVMF_VARS_4M.fd "$work/vars-$number.fd"
    # A real serial input channel, separate from the guest's output log.
    # Opening both ends avoids blocking on FIFO connection setup.
    mkfifo "$work/console-$number.fifo"
    exec {console_fd}<>"$work/console-$number.fifo"
    timeout 180 qemu-system-x86_64 -machine q35,accel=tcg -cpu max -m 768 \
        -display none -monitor none -chardev stdio,id=serial,signal=off \
        -serial chardev:serial -no-reboot -nic user,model=e1000 \
        -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
        -drive "if=pflash,format=raw,file=$work/vars-$number.fd" \
        -drive "if=none,format=raw,id=root,file=$work/disk.img" \
        -device nvme,drive=root,serial=independent-root \
        <&"$console_fd" > "$log" 2>"$work/qemu-$number.log" &
    qemu_pid=$!
    local console_ready=0
    for attempt in {1..1500}; do
        if grep -Fq INDEPENDENT_ROOT_CONSOLE_READY "$log" 2>/dev/null; then
            console_ready=1; break
        fi
        if ! kill -0 "$qemu_pid" 2>/dev/null; then break; fi
        sleep 0.1
    done
    if [[ $console_ready != 1 ]]; then
        tail -n 80 "$log" "$work/qemu-$number.log" >&2 || true
        return 1
    fi
    printf '%s\n' 'identity' 'uname' 'cd /System/Commands' 'pwd' 'ls' \
        'cat /System/State/boot-count' 'cat /System/State/console-private' \
        'unrecognised-command' 'exit' >&"$console_fd"
    exec {console_fd}>&-
    if ! wait "$qemu_pid"; then
        tail -n 80 "$log" "$work/qemu-$number.log" >&2 || true
        return 1
    fi
    qemu_pid=
    wait "$oracle_pid"
    trap - EXIT
    grep -Fxq ORACLE_EXCHANGE_PASS "$work/network-oracle-$number.log"
    tr -d '\r' < "$log" > "$work/normalized-$number.log"
    local normalized="$work/normalized-$number.log"
    if grep -q INDEPENDENT_ROOT_FAIL "$normalized" ||
        ! grep -Fxq 'INDEPENDENT_ROOT_PID1_PASS kernel=0.1.9' "$normalized" ||
        ! grep -Fxq INDEPENDENT_ROOT_RESOURCES_PASS "$normalized" ||
        ! grep -Eq '^INDEPENDENT_ROOT_DEVICE nvme0n1p2 [0-9]+:[0-9]+$' "$normalized" ||
        ! grep -Fxq 'INDEPENDENT_ROOT_DHCP_PASS address=10.0.2.15 gateway=10.0.2.2 dns=10.0.2.3' "$normalized" ||
        ! grep -Fxq INDEPENDENT_ROOT_NETWORK_PASS "$normalized" ||
        ! grep -Fxq INDEPENDENT_ROOT_CONCURRENT_SERVICES_PASS "$normalized" ||
        ! grep -Fxq INDEPENDENT_ROOT_SERVICE_LIFECYCLE_PASS "$normalized" ||
        ! grep -Fxq INDEPENDENT_ROOT_PID1_RESTART_PASS "$normalized" ||
        ! grep -Fxq INDEPENDENT_ROOT_PID1_ORPHAN_PASS "$normalized" ||
        ! grep -Fxq INDEPENDENT_ROOT_RESTRICTED_SERVICE_PASS "$normalized" ||
        ! grep -Fxq "$marker" "$normalized" ||
        ! grep -Fxq INDEPENDENT_ROOT_CONSOLE_READY "$normalized" ||
        ! grep -Fxq 'uid: 65534 gid: 65534' "$normalized" ||
        ! grep -Fxq 'kernel: 0.1.9' "$normalized" ||
        ! grep -Fxq 'cwd: /System/Commands' "$normalized" ||
        ! grep -Fxq 'entry: Console' "$normalized" ||
        ! grep -Fxq 'entry: Init' "$normalized" ||
        ! grep -Fxq 'file: /System/State/boot-count' "$normalized" ||
        ! grep -Fxq 'error cat: Permission denied' "$normalized" ||
        ! grep -Fxq 'error command: unknown command or invalid arguments' "$normalized" ||
        ! grep -Fxq INDEPENDENT_ROOT_CONSOLE_EXIT "$normalized" ||
        ! grep -Fxq INDEPENDENT_ROOT_CLEAN_SHUTDOWN_PASS "$normalized"; then
        tail -n 100 "$normalized" >&2
        return 1
    fi
    # The exact count must appear in the console file response, not merely
    # as an unrelated boot-log line. The protected fixture must stay hidden.
    if ! awk -v expected="$number" '$0=="file: /System/State/boot-count" {if (getline > 0 && $0==expected) found=1} END {exit !found}' "$normalized" ||
        grep -Fq private-console-fixture "$normalized"; then
        return 1
    fi
    dd if="$work/disk.img" of="$work/readback.img" bs=1M skip=65 count=128 status=none
    e2fsck -fn "$work/readback.img" > "$work/fsck-$number.log" 2>&1
    debugfs -R 'cat /System/State/boot-count' "$work/readback.img" \
        > "$work/state-$number.txt" 2> "$work/debugfs-$number.log"
    grep -Fxq "$number" "$work/state-$number.txt"
)
boot 1 INDEPENDENT_ROOT_FIRST_WRITE_PASS
boot 2 INDEPENDENT_ROOT_PERSISTENCE_PASS
sha256sum "$work/disk.img" > "$work/final-disk.sha256"
echo INDEPENDENT_ROOT_TWO_UEFI_BOOTS_PASS | tee "$work/result.txt"
