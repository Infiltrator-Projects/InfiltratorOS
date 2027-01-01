#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
. ./packaging/boot-state.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
themes="$root/usr/share/plymouth/themes"
base="$themes/infiltratoros/infiltratoros"
state="$root/status"
selector="$root/System/Commands/InfiltratorOS/Select Theme"
mkdir -p "$state/Checksums" "$themes/infiltratoros" "$(dirname "$selector")" "$root/etc/plymouth" \
    "$root/etc/default" "$root/boot/grub" "$root/etc/initramfs-tools" "$root/usr/sbin"
mkdir -p "$root/proc/self" "$root/dev/block" "$root/dev/disk/by-uuid"
info="$root/proc/self/mountinfo"
printf '%s\n' '4 1 8:2 / / rw shared:2 - ext4 /dev/sda2 rw' \
    '5 4 8:1 / /boot/efi rw - vfat /dev/sda1 rw' > "$info"
for file in "$base.plymouth" "$base.png" "$base.script" "$root/etc/plymouth/plymouthd.conf" \
    "$root/etc/default/grub" "$root/boot/grub/grub.cfg" "$root/usr/sbin/update-grub" \
    "$root/usr/sbin/update-initramfs" "$root/boot/vmlinuz-test" "$root/boot/initrd.img-test"; do
    echo fixture > "$file"
done
ln -s "$base.plymouth" "$themes/default.plymouth"
chmod +x "$root/usr/sbin/"*
export CALLS="$root/calls" RESULT=0
cat > "$selector" <<'EOF'
#!/bin/sh
[ "$1" = configure ] || exit 2
echo configure >> "$CALLS"
exit "$RESULT"
EOF
chmod +x "$selector"
run() {
    configure_boot "$root" "$state"
    [ "$(wc -l < "$CALLS")" -eq "$1" ] || { echo "Expected $1 configure calls" >&2; exit 1; }
}
run 1
run 1
echo new >> "$base.png"
run 2
echo changed >> "$root/etc/default/grub"
run 3
echo hook > "$root/etc/initramfs-tools/hook"
run 4
echo changed >> "$root/boot/vmlinuz-test"
run 5
echo changed >> "$root/boot/initrd.img-test"
run 6
echo changed >> "$root/boot/grub/grub.cfg"
if RESULT=1 configure_boot "$root" "$state"; then exit 1; fi
[ ! -e "$state/Checksums/boot-config.sha256" ]
run 8
run 8
rm "$root/boot/initrd.img-test"
run 9
run 10
echo restored > "$root/boot/initrd.img-test"
rm "$root/usr/sbin/update-grub"
run 11
run 11
rm "$themes/default.plymouth"
run 12
run 13
echo 'Boot configuration reuse, invalidation and interrupted retry passed.'

separate=$root/other-boot
mkdir "$separate"
if write_split_boot_options "$separate" "" 'ro'; then exit 1; fi
if write_split_boot_options "$separate" 'bad"uuid' 'ro'; then exit 1; fi
test ! -e "$separate/boot_linux.conf"
write_split_boot_options "$separate" 91a1-4022 'root=LABEL=old rw rootflags=subvol=@ initrd=old debug'
grep -Fxq '"Boot with normal options" "ro root=UUID=91a1-4022 rootflags=subvol=@ quiet splash"' "$separate/boot_linux.conf"
grep -Fxq '"Boot into single-user mode" "ro root=UUID=91a1-4022 rootflags=subvol=@ single"' "$separate/boot_linux.conf"
echo custom > "$separate/boot_linux.conf"
write_split_boot_options "$separate" 91a1-4023 ''
grep -qx custom "$separate/boot_linux.conf"
mv "$separate/boot_linux.conf" "$separate/boot-linux.conf"
write_split_boot_options "$separate" 91a1-4023 ''
test ! -e "$separate/boot_linux.conf"
grep -qx custom "$separate/boot-linux.conf"
echo 'Separate boot volume configuration and administrator settings passed.'

test ! -e "$root/boot/boot_linux.conf"
echo '6 4 8:3 / /boot rw - ext4 /dev/sda3 rw' >> "$info"
echo 'ro rootflags=subvol=@ initrd=discard' > "$root/proc/cmdline"
touch "$root/dev/block/8:2" "$root/dev/block/8:3"
ln -s ../../block/8:3 "$root/dev/disk/by-uuid/2222-1234"
if prepare_split_boot "$root"; then exit 1; fi
test ! -e "$root/boot/boot_linux.conf"
ln -s ../../block/8:2 "$root/dev/disk/by-uuid/abcd-4567"
prepare_split_boot "$root"
grep -Fq 'root=UUID=abcd-4567 rootflags=subvol=@ quiet splash' "$root/boot/boot_linux.conf"
rm "$root/boot/boot_linux.conf"
sed -i 's|8:2 / / rw shared:2 - ext4 /dev/sda2|0:42 /@ / rw - btrfs /dev/sda2|' "$info"
ln -s block/8:2 "$root/dev/sda2"
prepare_split_boot "$root"
grep -Fq 'root=UUID=abcd-4567 ' "$root/boot/boot_linux.conf"
echo 'Mount namespace, split boot and subvolume root identification passed.'
