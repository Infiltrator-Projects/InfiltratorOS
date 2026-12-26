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
trust)
    efi=/sys/firmware/efi/efivars
    guid=8be4df61-93ca-11d2-aa0d-00e098032b8c
    for flag in SecureBoot SetupMode; do
        value=$(od -An -tu1 -j4 -N1 "$efi/$flag-$guid" | tr -d '[:space:]')
        echo "$flag=$value"
        if [[ $flag == SecureBoot ]]; then test "$value" = 1; else test "$value" = 0; fi
    done
    for flag in "$efi"/MokSBStateRT-*; do
        [[ -e $flag ]] || continue
        value=$(od -An -tu1 -j4 -N1 "$flag" | tr -d '[:space:]')
        echo "MokSBStateRT=$value"
        test "$value" = 0
    done
    export LC_ALL=C
    mokutil --sb-state | grep -Fx 'SecureBoot enabled'
    cat /sys/kernel/security/lockdown
    grep -Eq '\[(integrity|confidentiality)\]' /sys/kernel/security/lockdown
    # Some mokutil versions return 1 when an enrolled certificate is found.
    # Require its explicit verdict and an identical DER certificate exported
    # from the running Shim's enrolled key database.
    verdict=$(mokutil --test-key /root/vm-owner/boot.cer 2>&1) || :
    grep -Ex '/root/vm-owner/boot.cer is (already )?enrolled' <<< "$verdict"
    (
        keys=$(mktemp -d)
        trap 'rm -rf -- "$keys"' EXIT
        cd "$keys"
        mokutil --export
        matched=0
        for cert in *.der; do
            if cmp -s -- "$cert" /root/vm-owner/boot.cer; then matched=1; fi
        done
        [[ $matched == 1 ]]
        echo 'Guest owner certificate matched the exported MOK byte for byte'
    )
    openssl x509 -in /root/vm-owner/boot.crt -noout -subject -fingerprint -sha256
    dpkg-query -W shim-signed grub-efi-amd64-signed mokutil
    sbverify --list /boot/efi/EFI/ubuntu/shimx64.efi
    sbverify --list "/boot/vmlinuz-$(uname -r)"
    dmesg | grep -iE 'secure ?boot|locked down|UEFI:.*MokList|disposable VM owner' | head -30 || true
    ;;
bootlog)
    status_folder
    if [[ -e $status/boot-native.log ]]; then
        grep -iE 'shim|signing|enrolled|secure boot|MOK|BootOrder|Boot Manager|firmware|not trusted|failure|error:' "$status/boot-native.log" | tail -70 || true
    fi
    ;;
signed-files)
    target=/boot/efi/EFI/InfiltratorOS/BOOT
    [[ -s $target/BOOTX64.EFI && -s $target/shimx64.efi ]]
    cmp "$target/shimx64.efi" /boot/efi/EFI/ubuntu/shimx64.efi
    sha256sum "$target/shimx64.efi" "$target/BOOTX64.EFI"
    sbverify --cert /root/vm-owner/boot.crt "$target/BOOTX64.EFI"
    test -z "$(find "$target" -iname '*.key' -print -quit)"
    count=0
    while IFS= read -r -d '' driver; do
        sbverify --cert /root/vm-owner/boot.crt "$driver" > /dev/null
        sha256sum "$driver"
        count=$((count+1))
    done < <(find "$target" -type f -ipath '*/drivers*/*.efi' -print0 | sort -z)
    echo "signed_drivers=$count"
    ((count>0))
    ;;
builds)
    status_folder
    cat "$status/smart-build-timings.log"
    ;;
seed)
    dpkg -i ./infiltrator-filesystem-{bfs,hfs,minix3}_*_amd64.deb
    dpkg-query -W -f='${Package}\t${Version}\t${X-Infiltrator-Native-Profile}\n' infiltrator-filesystem-{bfs,hfs,minix3}
    test "$(dpkg-query -W -f='${Version}' infiltrator-filesystem-bfs)" = 1.1.1
    for pkg in infiltrator-filesystem-{hfs,minix3}; do
        test "$(dpkg-query -W -f='${Version}' "$pkg")" = 1.0.24
    done
    sha256sum /System/Filesystems/{BFS,HFS,MINIX3}.so
    ;;
install)
    test ! -e /boot/efi/EFI/InfiltratorOS
    test ! -e /var/lib/dpkg/info/infiltratoros.list
    # Reuse the reported public scratch layout, without preinstalling BOOT.
    old=/Temporary/InfiltratorOS
    install -d -m 1777 /Temporary
    install -d -m 0755 -o 1000 -g 1000 "$old"
    mkdir -p "$old/legacy/public" "$old/native-worker.example/font-rollback"
    echo 'preserve' > "$old/legacy/public/notes"
    echo 'previous' > "$old/native-worker.example/font-rollback/test"
    chmod 0600 "$old/legacy/public/notes"
    stat -c '%n %u:%g %a' /Temporary "$old"
    apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=240 -y install ./infiltratoros_1.0.165_amd64.deb > /root/install.log 2>&1 || { tail -60 /root/install.log; exit 1; }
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
    efibootmgr -v | grep -i "^Boot$current" | grep -iF '\EFI\InfiltratorOS\BOOT\shimx64.efi'
    [[ $(efibootmgr | awk -F'[: ,]+' '/^BootOrder:/ {print $2}') == "$current" ]]
    test "$(tail -c 24 /sys/firmware/efi/efivars/Boot"$current"-8be4df61-93ca-11d2-aa0d-00e098032b8c | tr -d '\000')" = BOOTX64.EFI
    bash "$0" signed-files
    dpkg-query -W -f='${Package}\t${Version}\t${X-Infiltrator-Native-Profile}\n' infiltrator-filesystem-{bfs,hfs,minix3}
    sha256sum /System/Filesystems/{BFS,HFS,MINIX3}.so
    bash "$0" trust
    test -s /boot/efi/EFI/InfiltratorOS/BOOT/BOOTX64.EFI
    test "$(dpkg-query -W -f='${Version}' infiltratoros)" = 1.0.165
    bash "$0" packages | awk -F'\t' '$2!="install ok installed" || $4!="present" {print; err++} END {if(NR!=103||err) exit 1}'
    systemctl is-active graphical.target
    pgrep -u oscheck -x cinnamon
    test -z "$(dpkg --audit)"
    test -z "$(find "$root" -maxdepth 1 -name 'native-worker.*' -print -quit)"
    grep -qx previous "$root"/legacy.*/native-worker.example/font-rollback/test
    sudo -u nobody grep -qx public /Temporary/InfiltratorOS/legacy/public/notes
    echo 'All 104 results verified, 103 installed packages, signed BOOT through Shim, Secure Boot enforced and Cinnamon active.'
    ;;
esac
