#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs exclusively inside an ephemeral QEMU guest.
set -euo pipefail
[[ $(hostname) == ios-vm && -d /sys/firmware/efi && -f /home/oscheck/inventory.tsv && $EUID == 0 ]]
cd /home/oscheck
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
root=/Temporary/InfiltratorOS
summary=$root/last-provision.status
status_folder() {
    stage=$(sed -n 's/^stage=//p' "$summary")
    [[ "$stage" == "$root"/native-worker.* ]]
    if [[ -d "$stage/status" ]]; then
        status=$stage/status
    else
        status=/root/installer-records/status
        if [[ ! -d $status ]]; then
            mkdir -p /root/installer-records
            tar -xzf "$root/Logs/last-provision-logs.tar.gz" -C /root/installer-records
        fi
    fi
}
case "$1" in
desktop)
    cat /etc/os-release
    lsblk -f
    df -h /
    efibootmgr -v || true
    # Preserve the network configuration and account after seed removal.
    touch /etc/cloud/cloud-init.disabled
    systemctl stop apt-daily.timer apt-daily-upgrade.timer || true
    apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=240 update -qq
    packages=(efibootmgr plymouth initramfs-tools ntfs-3g dbus-x11 xserver-xorg xserver-xorg-video-all x11-xserver-utils lightdm lightdm-gtk-greeter cinnamon cinnamon-session nemo gnome-calculator gnome-system-monitor)
    apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=240 -y --no-install-recommends install "${packages[@]}" > /root/desktop.log || { tail -45 /root/desktop.log; exit 1; }
    mkdir -p /etc/lightdm/lightdm.conf.d
    session=cinnamon
    if [[ -f /usr/share/xsessions/cinnamon2d.desktop ]]; then session=cinnamon2d; fi
    cat > /etc/lightdm/lightdm.conf.d/90-vm.conf <<EOF
[Seat:*]
autologin-user=oscheck
autologin-user-timeout=0
autologin-session=$session
user-session=$session
greeter-session=lightdm-gtk-greeter
EOF
    systemctl set-default graphical.target
    systemctl enable lightdm || true
    systemctl restart lightdm || true
    for ((n=0;n<40;n++)); do pgrep -xu oscheck cinnamon && break; sleep 1; done
    loginctl list-sessions
    pgrep -a -u oscheck -x cinnamon || tail -20 /var/log/lightdm/lightdm.log || true
    efibootmgr -v
    findmnt /boot/efi
    df -h /
    ;;
install)
    # Reproduce a user-owned temporary directory before the real install.
    [[ ! -e /Temporary/InfiltratorOS ]]
    install -d -m1777 /Temporary
    install -d -o 1000 -g 1000 -m0755 /Temporary/InfiltratorOS
    echo 'preserve' > /Temporary/InfiltratorOS/sentinel
    stat -c '%n %u:%g %a' /Temporary /Temporary/InfiltratorOS
    dpkg-deb --control infiltratoros_1.0.161_amd64.deb /root/control
    if bash /root/control/preinst upgrade 1.0.155 >/root/precheck 2>&1; then
        echo 'Existing user-owned directory accepted unexpectedly'
        exit 1
    fi
    grep -F 'unsafe or inaccessible temporary directory: /Temporary/InfiltratorOS' /root/precheck
    keeper=$(mktemp -d /Temporary/legacy.XXXXXXXX)
    mv -T "$root" "$keeper/old"
    install -d -o root -g root -m0755 "$root"
    grep -qx preserve "$keeper/old/sentinel"
    echo "Preserved the original directory at $keeper/old"
    apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=240 -y install ./infiltratoros_1.0.161_amd64.deb > /root/install.log 2>&1 || { tail -60 /root/install.log; exit 1; }
    tail -20 /root/install.log
    cat "$summary"
    ;;
progress|report|errors)
    status_folder
    shopt -s nullglob
    files=("$status"/*-install.status)
    if [[ $1 == progress ]]; then
        state=$(sed -n 's/^state=//p' "$summary")
        printf '%s ' "$state"
        if (( ${#files[@]} )); then
            awk -F= '/^state=/ {n[$2]++} END {print n["complete"]+0,"ready",n["failed"]+0,"failed",n["running"]+0,"active"}' "${files[@]}"
        else echo 'bootstrapping'; fi
    elif [[ $1 == report ]]; then
        if (( ${#files[@]} )); then
            awk -F= '/^state=/ {s=$2} /^stage=/ {t=$2} /^detail=/ {file=FILENAME; sub("^.*/","",file);sub("-install.status$","",file);print file,s,t,substr($0,8)}' "${files[@]}" | sort
        fi
    else
        cat "$summary"
        tail -15 "$stage/dispatcher.log" 2>/dev/null || true
        tail -15 "$status/smart-build-timings.log" 2>/dev/null || true
        for f in "${files[@]}"; do
            grep -qx state=failed "$f" || continue
            echo "=== ${f##*/}"
            cat "$f"
            for log in "${f%-install.status}"-*.log; do echo "--- ${log##*/}"; tail -35 "$log"; done
        done
    fi
    ;;
snapshot)
    uname -a
    cat /proc/cmdline /proc/sys/kernel/random/boot_id
    efibootmgr -v
    findmnt /
    findmnt /boot/efi
    ls -lah /boot/efi/EFI/InfiltratorOS/BOOT/ || true
    systemctl is-system-running || true
    systemctl --failed --no-pager
    loginctl list-sessions
    pgrep -a -u oscheck -x cinnamon || true
    dpkg-query -W infiltratoros || true
    df -h /
    ;;
packages)
    while IFS=$'\t' read -r pkg res; do
        identity=$(dpkg-query -W -f='${Status}\t${Version}' "$pkg" 2>/dev/null || true)
        present=missing
        if [[ -s "$res" || -d "$res" ]]; then present=present; fi
        printf '%s\t%s\t%s\t%s\n' "$pkg" "$identity" "$present" "$res"
    done < inventory.tsv
    ;;
verify)
    current=$(efibootmgr | awk '/BootCurrent:/ {print $2}')
    [[ -n $current ]]
    efibootmgr -v | grep -i "^Boot$current" | grep -iF '\EFI\InfiltratorOS\BOOT\BOOTX64.EFI'
    test -s /boot/efi/EFI/InfiltratorOS/BOOT/BOOTX64.EFI
    test "$(dpkg-query -W -f='${Version}' infiltratoros)" = 1.0.161
    bash "$0" packages | awk -F'\t' '$2!="install ok installed" || $4!="present" {print; err++} END {if(NR!=103||err) exit 1}'
    systemctl is-active graphical.target
    pgrep -u oscheck -x cinnamon
    test -z "$(dpkg --audit)"
    echo 'All 104 results verified, 103 installed packages, BOOT selected and Cinnamon active.'
    ;;
esac
