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
    linux-image-generic grub-efi-amd64-signed shim-signed mokutil sbsigntool openssl systemd-resolved openssh-server efibootmgr grub-efi-amd64-bin grub2-common initramfs-tools \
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
# A disk installation does not need the live image verification service.
# Remove the live-only package only when APT would leave the desktop intact.
if dpkg-query -W -f='${Status}' casper 2>/dev/null | grep -qx 'install ok installed'; then
    if apt-get -s purge casper | awk '/^(Remv|Purg) / && $2 !~ /^(casper|ubiquity.*|lupin-casper|live-boot.*|mint-live.*)$/ {bad=1} END {exit bad}'; then
        apt-get purge -y casper
    fi
fi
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
update-grub
# Install the distribution-signed first and second stages unchanged.
esp=/boot/efi/EFI
mkdir -p "$esp/ubuntu" "$esp/BOOT"
pick_signed() {
    for component in "$@"; do
        if [[ -s $component ]] && sbverify --list "$component" 2>&1 | grep -q 'signature 1'; then
            printf '%s\n' "$component"
            return
        fi
    done
    echo "Missing signed distribution component $1" >&2
    return 1
}
shim=$(pick_signed /usr/lib/shim/shimx64.efi.signed /usr/lib/shim/shimx64.efi.signed.latest /usr/lib/shim/shimx64.efi.signed.*)
grub=$(pick_signed /usr/lib/grub/x86_64-efi-signed/grubx64.efi.signed)
mm=$(pick_signed /usr/lib/shim/mmx64.efi /usr/lib/shim/mmx64.efi.signed)
cp "$shim" "$esp/ubuntu/shimx64.efi"
cp "$shim" "$esp/BOOT/BOOTX64.EFI"
uuid=$(awk '$2=="/" {sub(/^UUID=/,"",$1); print $1}' /etc/fstab)
[[ "$uuid" =~ ^[0-9a-fA-F-]{36}$ ]]
for target in "$esp/ubuntu" "$esp/BOOT"; do
    cp "$grub" "$target/grubx64.efi"
    cp "$mm" "$target/mmx64.efi"
    printf 'search --no-floppy --fs-uuid --set=root %s\nset prefix=($root)/boot/grub\nconfigfile $prefix/grub.cfg\n' "$uuid" > "$target/grub.cfg"
done
for component in "$shim" "$grub" "$mm"; do sbverify --list "$component"; done
# This test signing identity exists solely in the disposable guest.
# Provision only its public certificate in the guest MOK store.
install -d -m 0700 /root/vm-owner
umask 077
openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 7 -subj '/CN=InfiltratorOS disposable VM owner/' \
    -keyout /root/vm-owner/boot.key -out /root/vm-owner/boot.crt 2>/dev/null
openssl x509 -in /root/vm-owner/boot.crt -outform DER -out /root/vm-owner/boot.cer
openssl x509 -in /root/vm-owner/boot.crt -noout -subject -fingerprint -sha256
CHROOT
cp "$m/root/vm-owner/boot.crt" /root/owner-public.crt
sync
umount -R "$m"
echo 'Linux Mint 22.3 EFI system disk populated.'
