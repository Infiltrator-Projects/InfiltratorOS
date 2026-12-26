#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Run in the disposable bootstrap guest only. Populate a second, blank
# virtio disk from the verified Mint Cinnamon live filesystem.
set -euo pipefail
[[ $EUID == 0 && $(hostname) == ios-vm && -d /sys/firmware/efi ]]
trap 'echo "Failed at image validation line $LINENO" >&2' ERR
lsblk -o NAME,SERIAL,SIZE,FSTYPE,MOUNTPOINT
dev=$(readlink -e /dev/disk/by-id/virtio-ios-mint-target)
iso=$(readlink -e /dev/disk/by-id/virtio-ios-mint-source)
[[ $dev =~ ^/dev/vd[a-z]$ && -b $dev && -b $iso && $iso != "$dev" ]]
[[ $(blockdev --getsize64 "$dev") = 55834574848 && -z $(lsblk -nr -o FSTYPE "$dev" | tr -d '[:space:]') ]]
[[ "$(findmnt -no SOURCE /)" != "$dev"* ]]
[[ $(lsblk -dn -o SERIAL "$dev") == ios-mint-target && "$(lsblk -nr -o TYPE "$dev")" == disk ]]
[[ $(blockdev --getro "$dev") == 0 && $(blockdev --getro "$iso") == 1 ]]
test -z "$(wipefs --noheadings -o TYPE "$dev")"
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
trap 'echo "Failed at Mint bootstrap line $LINENO" >&2' ERR
apt-get -o Acquire::Retries=3 -qq update
apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=240 -y -qq install squashfs-tools dosfstools fdisk > /root/image-tools.log
mkdir -p /mnt/mint
unsquashfs -s "$iso"
printf 'label: gpt\nsize=512M,type=U\ntype=L\n' | sfdisk "$dev"
udevadm settle
mkfs.fat -F32 -n EFI "$dev"1
mkfs.ext4 -q -L Mint "$dev"2
mount "$dev"2 /mnt/mint
m=/mnt/mint
unsquashfs -no-progress -f -d "$m" "$iso" > /root/extract.log
grep -qx 'RELEASE=22.3' "$m/etc/linuxmint/info"
cat "$m/etc/linuxmint/info"
mkdir -p "$m/boot/efi"
mount "$dev"1 "$m/boot/efi"
printf 'UUID=%s / ext4 defaults 0 1\nUUID=%s /boot/efi vfat umask=0077 0 2\n' \
    "$(blkid -s UUID -o value "$dev"2)" "$(blkid -s UUID -o value "$dev"1)" > "$m/etc/fstab"
for path in dev sys proc; do mount --rbind "/$path" "$m/$path"; mount --make-rslave "$m/$path"; done
mount -t tmpfs tmpfs "$m/run"
echo ios-vm > "$m/etc/hostname"
printf '127.0.0.1 localhost\n127.0.1.1 ios-vm\n::1 localhost\n' > "$m/etc/hosts"
rm -f "$m/etc/resolv.conf"
cp -L /run/systemd/resolve/resolv.conf "$m/etc/resolv.conf"
# Use the distribution's Ubuntu base for the guest kernel and SSH.
mkdir -p "$m/etc/apt/sources.list.d" "$m/etc/apt/original-sources"
find "$m/etc/apt/sources.list.d" -maxdepth 1 -type f -exec mv -t "$m/etc/apt/original-sources" {} +
: > "$m/etc/apt/sources.list"
cp /etc/apt/sources.list.d/ubuntu.sources "$m/etc/apt/sources.list.d/"
cp /home/oscheck/.ssh/authorized_keys "$m/root/test.pub"
chroot "$m" /bin/bash -es <<'CHROOT'
set -eu
trap 'echo "Mint chroot line $LINENO" >&2' ERR
export DEBIAN_FRONTEND=noninteractive
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod +x /usr/sbin/policy-rc.d
apt-get -o Acquire::Retries=3 update -qq
apt-get -o Acquire::Retries=3 -o Dpkg::Options::=--force-confold -y --no-install-recommends install \
    linux-image-generic systemd-resolved openssh-server efibootmgr grub-efi-amd64-bin grub2-common initramfs-tools \
    > /root/install-mint.log 2>&1 || { tail -60 /root/install-mint.log; exit 1; }
rm -f /usr/sbin/policy-rc.d
dpkg-query -W cinnamon linux-image-generic
useradd -m -s /bin/bash -G sudo,video,audio -p '*' oscheck
install -d -m0700 -o oscheck -g oscheck /home/oscheck/.ssh
install -m0600 -o oscheck -g oscheck /root/test.pub /home/oscheck/.ssh/authorized_keys
rm /root/test.pub
echo 'oscheck ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/90-oscheck
chmod 0440 /etc/sudoers.d/90-oscheck
mkdir -p /etc/lightdm/lightdm.conf.d /etc/default/grub.d /etc/netplan
printf '[Seat:*]\nautologin-user=oscheck\nautologin-user-timeout=0\nuser-session=cinnamon\nautologin-session=cinnamon\n' > /etc/lightdm/lightdm.conf
printf 'network:\n  version: 2\n  renderer: NetworkManager\n  ethernets:\n    wired:\n      match:\n        name: "en*"\n      dhcp4: true\n' > /etc/netplan/01-test.yaml
chmod 0600 /etc/netplan/01-test.yaml
ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
ssh-keygen -A
systemctl enable NetworkManager ssh systemd-resolved
ln -sf /lib/systemd/system/lightdm.service /etc/systemd/system/display-manager.service
systemctl set-default graphical.target
printf 'GRUB_DISABLE_OS_PROBER=true\nGRUB_TIMEOUT=2\nGRUB_CMDLINE_LINUX="console=tty0 console=ttyS0,115200"\n' > /etc/default/grub.d/99-test.cfg
test -n "$(ls /boot/vmlinuz-*)"
update-initramfs -u -k all
grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ubuntu --no-nvram --no-uefi-secure-boot
grub-install --target=x86_64-efi --efi-directory=/boot/efi --removable --no-nvram --no-uefi-secure-boot
update-grub
test -s /boot/efi/EFI/BOOT/BOOTX64.EFI
CHROOT
sync
umount -R "$m"
echo 'Linux Mint 22.3 EFI system disk populated.'
