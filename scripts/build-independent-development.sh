#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Assemble only regular disk-image files. Never mount host disks or host ESPs.
set -euo pipefail
umask 022
[[ $# = 3 ]] || { echo "Usage: $0 KERNEL DEB EMPTY-OUTPUT-DIRECTORY" >&2; exit 2; }
kernel=$(realpath "$1")
deb=$(realpath "$2")
[[ -f $kernel && -f $deb ]]
mkdir -p "$3"
work=$(realpath "$3")
[[ -z $(find "$work" -mindepth 1 -maxdepth 1 -print -quit) ]] || {
    echo "Refusing nonempty development image output directory" >&2; exit 1;
}
source=$(cd "$(dirname "$0")/.." && pwd)
root="$work/root"
mkdir -p "$root"/{dev,proc,sys,run,Programs,Temporary,Volumes,System/State,System/Commands/Init,System/Commands/Console,System/Commands/Network,System/Resources}
chmod 1777 "$root/Temporary"
dpkg-deb -x "$deb" "$work/package"
for kind in Fonts Icons; do
    cp -a "$work/package/System/Resources/$kind" "$root/System/Resources/"
    test -n "$(find "$root/System/Resources/$kind" -type f -print -quit)"
done
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/system-init.c" "$source/independent/system-state.c" \
    "$source/independent/service-supervisor.c" -o "$root/System/Commands/Init/init"
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/console.c" -o "$root/System/Commands/Console/console"
cc -std=c11 -O2 -static -Wall -Wextra -Werror \
    "$source/independent/network.c" "$source/independent/dhcp.c" \
    -o "$root/System/Commands/Network/network"
# This is the same deliberately transitional virtual NVMe/FAT/EXT4 layout
# as the pinned kernel qualification. No test executables enter the image.
truncate -s 196M "$work/development.img"
sgdisk -n 1:2048:+64M -t 1:ef00 -n 2:133120:+128M -t 2:8300 "$work/development.img"
truncate -s 64M "$work/esp.img"
mkfs.fat -F 32 "$work/esp.img"
mmd -i "$work/esp.img" ::/EFI ::/EFI/BOOT
mcopy -i "$work/esp.img" "$kernel" ::/EFI/BOOT/BOOTX64.EFI
truncate -s 128M "$work/root.img"
# Fakeroot records target ownership without changing the actual host owners.
fakeroot -- bash -c 'chown -hR 0:0 "$1"; mkfs.ext4 -q -F -b 4096 -d "$1" "$2"' _ "$root" "$work/root.img"
e2fsck -fn "$work/root.img" > "$work/development-initial-fsck.log" 2>&1
for path in /System/Commands/Init/init /System/Commands/Console/console \
            /System/Commands/Network/network /System/State /System/Resources; do
    debugfs -R "stat $path" "$work/root.img" > "$work/development-owner.txt" 2>>"$work/development-debugfs.log"
    grep -Eq 'User:[[:space:]]+0[[:space:]]+Group:[[:space:]]+0([[:space:]]|$)' "$work/development-owner.txt"
done
dd if="$work/esp.img" of="$work/development.img" bs=1M seek=1 conv=notrunc status=none
dd if="$work/root.img" of="$work/development.img" bs=1M seek=65 conv=notrunc status=none
sgdisk -v "$work/development.img" > "$work/development-gpt.log"
(cd "$work" && sha256sum development.img > development.img.sha256)
sha256sum "$kernel" "$deb" > "$work/development-inputs.sha256"
echo INFILTRATOR_DEVELOPMENT_IMAGE_BUILT
