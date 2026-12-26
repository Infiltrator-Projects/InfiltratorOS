#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs exclusively inside an ephemeral QEMU guest.
set -euo pipefail
[[ $(hostname) == ios-vm && -d /sys/firmware/efi && -f /home/oscheck/inventory.tsv && $EUID == 0 ]]
cd /home/oscheck
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
root=/System/Installation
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
    if [[ -d /etc/cloud ]]; then touch /etc/cloud/cloud-init.disabled; fi
    systemctl stop apt-daily.timer apt-daily-upgrade.timer || true
    apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=240 update -qq
    cat /etc/linuxmint/info
    dpkg-query -W cinnamon
    dpkg --compare-versions "$(dpkg-query -W -f='${Version}' cinnamon)" ge 6.4
    for ((n=0;n<40;n++)); do pgrep -xu oscheck cinnamon && break; sleep 1; done
    loginctl list-sessions
    pgrep -a -u oscheck -x cinnamon || tail -20 /var/log/lightdm/lightdm.log || true
    efibootmgr -v
    findmnt /boot/efi
    df -h /
    ;;
install)
    old=/Temporary/InfiltratorOS
    env INFILTRATOROS_SELECTED_APPLICATIONS='' INFILTRATOROS_SELECTED_FILESYSTEMS='' INFILTRATOROS_SELECTED_TEMPORAL='' \
        apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=240 -y install ./infiltratoros_1.0.155_amd64.deb > /root/baseline.log 2>&1 || { tail -55 /root/baseline.log; exit 1; }
    for ((i=0;i<240;i++)); do
        grep -qx state=running "$old/last-provision.status" || break
        sleep 3
    done
    cat "$old/last-provision.status"
    if grep -qx state=running "$old/last-provision.status"; then exit 1; fi
    dpkg-query -W infiltratoros
    efibootmgr -v
    chmod 1777 /Temporary
    chown 1000:1000 "$old"
    chmod 0755 "$old"
    mkdir -p "$old/legacy/public" "$old/native-worker.example/font-rollback"
    echo 'preserve' > "$old/legacy/public/notes"
    echo 'previous' > "$old/native-worker.example/font-rollback/test"
    chmod 0600 "$old/legacy/public/notes"
    stat -c '%n %u:%g %a' /Temporary "$old"
    if apt-get -y install ./infiltratoros_1.0.159_amd64.deb > /root/reproduce.log 2>&1; then
        echo "1.0.159 unexpectedly accepted the user-owned directory"
        exit 1
    fi
    grep -F 'unsafe or inaccessible temporary directory: /Temporary/InfiltratorOS' /root/reproduce.log
    apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=240 -y install ./infiltratoros_1.0.164_amd64.deb > /root/install.log 2>&1 || { tail -60 /root/install.log; exit 1; }
    stat -c '%n %u:%g %a' /Temporary "$old" "$old/legacy/public" "$old/legacy/public/notes" "$root"
    grep -qx previous "$root"/legacy.*/native-worker.example/font-rollback/test
    test ! -e "$old/native-worker.example"
    test "$(stat -c %a "$root"/legacy.*)" = 700
    sudo -u nobody sh -c 'echo public >> /Temporary/InfiltratorOS/legacy/public/notes; mkdir /Temporary/shared-check'
    test "$(stat -c %a /Temporary/shared-check)" = 777
    sudo -u nobody test ! -w "$root"
    tail -20 /root/install.log
    cat "$summary"
    ;;
activity)
    status_folder
    cat "$summary"
    df -h /
    tail -30 "$status/smart-build-timings.log" || true
    ps -eo comm,etime,pcpu --sort=-pcpu | head -15 || true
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
    test "$(dpkg-query -W -f='${Version}' infiltratoros)" = 1.0.164
    bash "$0" packages | awk -F'\t' '$2!="install ok installed" || $4!="present" {print; err++} END {if(NR!=103||err) exit 1}'
    systemctl is-active graphical.target
    pgrep -u oscheck -x cinnamon
    test -z "$(dpkg --audit)"
    test -z "$(find "$root" -maxdepth 1 -name 'native-worker.*' -print -quit)"
    grep -qx previous "$root"/legacy.*/native-worker.example/font-rollback/test
    sudo -u nobody grep -qx public /Temporary/InfiltratorOS/legacy/public/notes
    echo 'All 104 results verified, 103 installed packages, BOOT selected and Cinnamon active.'
    ;;
esac
