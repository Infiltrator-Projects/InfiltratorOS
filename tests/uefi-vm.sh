#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Disposable nested guest only. No product or firmware changes on the runner.
set -euo pipefail
[[ ${RUNNER_ENVIRONMENT:-} == github-hosted && $(id -u) != 0 ]]
repo=$PWD
dir=$RUNNER_TEMP/vm
mkdir -p "$dir/evidence"
cd "$dir"
out=$dir/evidence
deb=infiltratoros_1.0.164_amd64.deb
base=https://github.com/Infiltrator-Projects/InfiltratorOS/releases/download/v1.0.164
opts=(-i "$dir/guest-key" -o BatchMode=yes -o IdentitiesOnly=yes -o UserKnownHostsFile="$dir/hosts" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=6 -o LogLevel=ERROR)
guest() { ssh -p 22022 "${opts[@]}" oscheck@127.0.0.1 "$@"; }
run_guest() { guest sudo bash /home/oscheck/vm-guest.sh "$@"; }
monitor() { printf '%s\n' "$*" | socat -t1 - UNIX-CONNECT:"$dir/monitor" >/dev/null 2>&1; }
picture() {
    monitor "screendump $dir/frame.ppm" || return 0
    if [[ -s frame.ppm ]]; then pnmtopng frame.ppm > "$out/$1.png" || true; rm -f frame.ppm; fi
}
download() { curl --retry 3 --retry-delay 2 --fail -sSL -o "$2" "$1"; }
launch() {
    local threads mem accel cpu
    threads=$(nproc)
    mem=$(awk '/^MemTotal:/ {print int($2 / 1024 * 0.74)}' /proc/meminfo)
    # Each invocation is a separate hosted step. Recheck the runner device
    # so the build machine and cold boot expose the same CPU features.
    sudo setfacl -m u:"$(id -un)":rw /dev/kvm
    [[ -r /dev/kvm && -w /dev/kvm ]]
    accel=kvm
    cpu=host
    echo "accel=$accel cpu=$cpu threads=$threads memoryMiB=$mem" | tee -a "$out/machine"
    rm -f monitor vm.pid
    qemu-system-x86_64 -name ios-check -machine q35,accel="$accel" -cpu "$cpu" -smp "$threads" -m "$mem" \
        -drive if=pflash,unit=0,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
        -drive if=pflash,unit=1,format=raw,file="$dir/variables.fd" \
        -drive if=virtio,format=qcow2,file="$dir/guest.qcow2",discard=unmap,cache=writeback \
        -device virtio-net-pci,netdev=nic0,mac=52:54:00:16:10:04 \
        -netdev user,id=nic0,hostfwd=tcp:127.0.0.1:22022-:22 -device virtio-rng-pci \
        -display none -vga std -serial "file:$out/$phase.serial" \
        -monitor "unix:$dir/monitor,server=on,wait=off" -pidfile vm.pid -daemonize "$@"
}
wait_boot() {
    local start=$SECONDS next=4 elapsed
    while (( SECONDS - start < $1 )); do
        elapsed=$((SECONDS-start))
        if (( elapsed >= next )); then
            picture "$phase-$elapsed"
            if (( elapsed < 36 )); then next=$((elapsed+6)); else next=$((elapsed+40)); fi
        fi
        if guest 'test -d /sys/firmware/efi && cat /proc/sys/kernel/random/boot_id' > "$out/$phase.id" 2>/dev/null; then
            echo "$phase boot ID $(cat "$out/$phase.id") after $elapsed seconds"
            return 0
        fi
        sleep 2
    done
    tail -n 30 "$out/$phase.serial" || true
    return 1
}
iso=linuxmint-22.3-cinnamon-64bit.iso
case $1 in
start)
    df -h .
    sudo apt-get -o Acquire::Retries=3 update -qq
    sudo apt-get install -y -qq --no-install-recommends qemu-system-x86 qemu-utils ovmf cloud-image-utils genisoimage netpbm socat acl aria2 p7zip-full > host-apt.log
    mint=https://mirrors.edge.kernel.org/linuxmint/stable/22.3
    curl --retry 2 --max-time 45 -fsSL "$mint/sha256sum.txt" -o mint-checks
    grep -F "$iso" mint-checks > "$out/mint.sha256"
    ;;
media)
    echo "a081ab202cfda17f6924128dbd2de8b63518ac0531bcfe3f1a1b88097c459bd4  $iso" > pinned
    if ! sha256sum -c pinned 2>/dev/null; then
        aria2c -o "$iso" -s 6 -x 4 --allow-overwrite=true --auto-file-renaming=false --file-allocation=none \
            --max-tries=4 --connect-timeout=15 --timeout=40 --summary-interval=30 --console-log-level=warn \
            "https://mirrors.edge.kernel.org/linuxmint/stable/22.3/$iso" \
            "https://mirrors.dotsrc.org/linuxmint-cd/stable/22.3/$iso" \
            "https://mirrors.ocf.berkeley.edu/linuxmint/stable/22.3/$iso"
    fi
    sha256sum -c pinned
    sha256sum -c "$out/mint.sha256"
    # Only the verified, non-bootable squashfs is attached. The hybrid ISO
    # must not take precedence over the cloud setup disk in OVMF.
    7z e -y "$iso" casper/filesystem.squashfs
    test -s filesystem.squashfs
    ;;
bootstrap)
    qemu-img create -f qcow2 mint.qcow2 52G
    image=noble-server-cloudimg-amd64.img
    url=https://cloud-images.ubuntu.com/noble/current
    download "$url/SHA256SUMS" cloud-sums
    download "$url/$image" "$image"
    awk -v file="$image" '$2==file || $2=="*"file {print $1"  "file}' cloud-sums > "$out/image.sha256"
    sha256sum -c "$out/image.sha256"
    qemu-img info "$image"
    mv "$image" guest.qcow2
    qemu-img resize -f qcow2 guest.qcow2 52G
    cp /usr/share/OVMF/OVMF_VARS_4M.fd variables.fd
    ssh-keygen -q -t ed25519 -N '' -f guest-key
    cat > user-data <<EOF
#cloud-config
users:
  - name: oscheck
    shell: /bin/bash
    groups: [sudo, video, audio]
    lock_passwd: true
    sudo: ALL=(ALL) NOPASSWD:ALL
    ssh_authorized_keys:
      - $(cat guest-key.pub)
ssh_pwauth: false
disable_root: true
EOF
    printf 'instance-id: ios-164\nlocal-hostname: ios-vm\n' > meta-data
    cloud-localds seed.img user-data meta-data
    phase=initial
    launch -drive if=virtio,format=raw,file="$dir/seed.img",readonly=on \
        -drive if=none,id=mint,format=qcow2,file="$dir/mint.qcow2",discard=unmap \
        -device virtio-blk-pci,drive=mint,serial=ios-mint-target \
        -drive if=none,id=live,format=raw,file="$dir/filesystem.squashfs",readonly=on \
        -device virtio-blk-pci,drive=live,serial=ios-mint-source
    wait_boot 135
    guest 'sudo cloud-init status --wait || test $? = 2'
    ;;
populate)
    scp -P 22022 "${opts[@]}" "$repo/tests/mint-guest-image.sh" oscheck@127.0.0.1:
    guest 'sudo bash /home/oscheck/mint-guest-image.sh' | tee "$out/mint-setup"
    ;;
mintboot)
    guest 'sudo sync && sudo systemctl poweroff' || true
    for ((i=0;i<120;i++)); do [[ -s vm.pid ]] || break; sleep 1; done
    [[ ! -s vm.pid ]]
    rm -f hosts guest.qcow2 seed.img filesystem.squashfs
    mv mint.qcow2 guest.qcow2
    cp /usr/share/OVMF/OVMF_VARS_4M.fd variables.fd
    phase=mint
    launch
    wait_boot 270
    # Use independent expected package names, including both PDF-only records.
    jq -r '.[] | [.package, .resource] | @tsv' "$repo"/packaging/{temporal-resources,filesystem-resources,filesystem-additional}.json > inventory.tsv
    printf '%s\t%s\n' system-monitor /Programs/system-monitor calculator /Programs/calculator calendar /usr/libexec/calendar-about files /Programs/files defragmenter /Programs/defragmenter >> inventory.tsv
    test "$(wc -l < inventory.tsv)" -eq 103
    scp -P 22022 "${opts[@]}" inventory.tsv "$repo/tests/vm-guest.sh" oscheck@127.0.0.1:
    ;;
desktop)
    run_guest desktop | tee "$out/baseline"
    picture baseline
    ;;
install)
    # Test both the reported legacy updater and the current published upgrade.
    for version in 1.0.155 1.0.159 1.0.164; do
        pkg="infiltratoros_${version}_amd64.deb"
        base="https://github.com/Infiltrator-Projects/InfiltratorOS/releases/download/v$version"
        for ((i=0;i<60;i++)); do
            if curl -fsSL -o sums "$base/SHA256SUMS.txt"; then break; fi
            sleep 20
        done
        download "$base/$pkg" "$pkg"
        grep -F "  $pkg" sums | sha256sum -c -
        case "$version" in
            1.0.155) expected=a2c07a0320d212b19829cc6e45006a800f4f0aa4909d3194b2b8e9ec1451eba3 ;;
            1.0.159) expected=359f9ddc69145c30870ee0232ec7a628a75c6bf3182df5391ca36c1486129ea5 ;;
            1.0.164) expected=257f53f09ddbdce448b9b4640452a0398b55a29e0b55659023b97db0d145f14b ;;
        esac
        echo "$expected  $pkg" | sha256sum -c -
        sha256sum "$pkg" >> "$out/package.sha256"
        scp -P 22022 "${opts[@]}" "$pkg" oscheck@127.0.0.1:
    done
    run_guest install | tee "$out/apt-install"
    picture installing
    ;;
watch)
    start=$SECONDS
    while :; do
        line=$(run_guest progress)
        echo "$(date -u +%T) $line" | tee -a "$out/progress"
        if [[ $line != running* ]] || (( SECONDS-start >= $2 )); then break; fi
        sleep 25
    done
    run_guest report > "$out/records-current"
    run_guest activity > "$out/activity"
    run_guest errors > "$out/diagnostics-current"
    picture "progress-$2"
    df -h .
    echo "progress=$(echo "$line" | tr -cd 'A-Za-z0-9 -' | tr ' ' '-')" >> "$GITHUB_OUTPUT"
    ;;
audit)
    run_guest snapshot | tee "$out/before-reboot"
    run_guest report > "$out/records-before"
    run_guest errors > "$out/diagnostics-before"
    guest 'sudo cat /proc/sys/kernel/random/boot_id' > "$out/before.id"
    guest 'sudo test ! -e /run/ios-164-random-boot-test && sudo touch /run/ios-164-random-boot-test'
    guest 'sudo cat /System/Installation/last-provision.status' | tee "$out/summary"
    if grep -q '^state=running$' "$out/summary"; then echo 'Queue still active, refusing power off'; exit 1; fi
    picture before-poweroff
    ;;
reboot)
    guest 'sudo sync && sudo systemctl poweroff' || true
    for ((i=0;i<120;i++)); do [[ -s vm.pid ]] || break; sleep 1; done
    [[ ! -s vm.pid ]]
    cp variables.fd installed-variables.fd
    phase=installed
    launch
    if ! wait_boot 175; then
        echo 'Boot did not return unaided. Recording firmware and guest display.'
        picture boot-timeout
        tail -50 "$out/installed.serial"
        exit 1
    fi
    ! cmp -s "$out/before.id" "$out/installed.id" || exit 1
    guest 'test ! -e /run/ios-164-random-boot-test'
    for ((i=0;i<60;i++)); do guest 'pgrep -x -u oscheck cinnamon >/dev/null' && break; sleep 2; done
    sleep 7
    picture cinnamon-start
    sleep 35
    picture installed-desktop
    guest 'DISPLAY=:0 xwininfo -root -tree | head -100' > "$out/desktop-windows" || true
    run_guest snapshot | tee "$out/after-reboot"
    run_guest packages > "$out/installed-packages.tsv"
    run_guest report > "$out/records-after"
    guest 'dpkg-query -W cinnamon; cat /etc/linuxmint/info; stat -c "%n %u:%g %a" /Temporary /Temporary/InfiltratorOS /System/Installation' | tee "$out/permissions"
    ;;
verify)
    test "$(wc -l < "$out/records-after")" -eq 104
    grep -qx 'state=complete' "$out/summary"
    test "$(grep -c ' complete ' "$out/records-after")" -eq 104
    run_guest verify
    ;;
collect)
    if [[ -s vm.pid ]]; then
        picture final
        run_guest errors > "$out/diagnostics-final" || true
        run_guest report > "$out/records-final" || true
        run_guest snapshot > "$out/last-state" || true
        guest 'sudo tail -n 80 /var/log/apt/term.log' > "$out/apt-last" || true
        guest 'sudo tail -n 150 /boot/efi/EFI/InfiltratorOS/BOOT/boot.log' > "$out/boot-log" || true
        guest 'sudo sync && sudo systemctl poweroff' || true
        # Only the throwaway guest is stopped. No host firmware is accessed.
    fi
    for f in "$out"/*.serial; do
        [[ -s "$f" ]] || continue
        sed -i '/BEGIN .* KEY/,/END .* KEY/d' "$f"
    done
    ls -lh "$out/"
    ;;
esac
