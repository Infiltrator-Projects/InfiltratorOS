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
    qemu-system-x86_64 -name ios-check -machine q35,accel="$accel",smm=on -global driver=cfi.pflash01,property=secure,value=on -cpu "$cpu" -smp "$threads" -m "$mem" \
        -drive if=pflash,unit=0,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd \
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
    sudo apt-get install -y -qq --no-install-recommends qemu-system-x86 qemu-utils ovmf cloud-image-utils genisoimage netpbm socat acl aria2 p7zip-full python3-virt-firmware > host-apt.log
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
    cp /usr/share/OVMF/OVMF_VARS_4M.ms.fd variables.fd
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
    guest 'sudo openssl x509 -in /root/owner-public.crt -outform PEM' > owner-public.crt
    openssl x509 -noout -in owner-public.crt -fingerprint -sha256 | tee "$out/owner-fingerprint"
    ;;
mintboot)
    guest 'sudo sync && sudo systemctl poweroff' || true
    for ((i=0;i<120;i++)); do [[ -s vm.pid ]] || break; sleep 1; done
    [[ ! -s vm.pid ]]
    rm -f hosts guest.qcow2 seed.img filesystem.squashfs
    mv mint.qcow2 guest.qcow2
    virt-fw-vars --input /usr/share/OVMF/OVMF_VARS_4M.ms.fd --sb \
        --add-mok "$(cat /proc/sys/kernel/random/uuid)" owner-public.crt --output mint-variables.fd
    mv mint-variables.fd variables.fd
    sha256sum /usr/share/OVMF/OVMF_CODE_4M.secboot.fd /usr/share/OVMF/OVMF_VARS_4M.ms.fd > "$out/firmware.sha256"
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
    run_guest trust | tee "$out/secure-baseline"
    run_guest desktop | tee "$out/baseline"
    sleep 10
    picture baseline
    ;;
baseline-filesystems)
    scp -P 22022 "${opts[@]}" "$repo/tests/mint-filesystem-versions.sh" "$repo/tests/filesystem-versions.txt" oscheck@127.0.0.1:
    guest 'sudo bash /home/oscheck/mint-filesystem-versions.sh baseline' | tee "$out/old-packages"
    ;;
test-native|test-compare)
    guest "sudo bash /home/oscheck/mint-filesystem-versions.sh ${1#test-}" | tee "$out/${1#test-}"
    ;;
evidence)
    if [[ -s vm.pid ]]; then
        picture mint-desktop
        guest 'sudo bash -c "cd /root/parity && tar -czf - --ignore-failed-read ./*-mint ./*-apt ./*-policy ./*-errors"' > "$out/mint-results.tar.gz" || true
        guest 'sudo sync && sudo systemctl poweroff' || true
    fi
    ;;
esac
