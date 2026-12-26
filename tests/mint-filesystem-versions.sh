#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# This script is only for the disposable Mint guest built in this test.
set -euo pipefail
export LC_ALL=C DEBIAN_FRONTEND=noninteractive
[[ $EUID == 0 && $(hostname) == ios-vm && -d /sys/firmware/efi ]]
grep -qx 'RELEASE=22.3' /etc/linuxmint/info
cd /home/oscheck
org=https://github.com/Infiltrator-Projects
feed=https://infiltrator-projects.github.io/Infiltrator-Repository
root=/root/parity
install -d -m700 "$root"
cd "$root"
fetch() {
    local url=$1 path=$2 digest=$3
    curl --retry 4 -fsSL --max-time 120 "$url" -o "$path"
    echo "$digest  $path" | sha256sum -c -
}
declare -a packages=()
while read -r id repo old prior version run_sha prior_sha sha; do
    packages+=("infiltrator-filesystem-$id")
done < /home/oscheck/filesystem-versions.txt
[[ ${#packages[@]} == 3 ]]
query() { dpkg-query -W -f='${Version}' "$1"; }
diagnostics() {
    echo "VM audit failed at line $1"
    for f in ./*-mint ./*-errors ./*-apt ./*.log /System/Installation/native-worker.*/status/*.{status,log}; do
        [[ -s $f ]] || continue
        echo "--- $f"
        tail -12 "$f"
    done
}
trap 'diagnostics "$LINENO"' ERR
case "$1" in
baseline)
    command -v mintupdate-cli
    dpkg-query -W mintupdate cinnamon
    [[ ! -e /System/Installation ]]
    install -d -m0777 /Temporary
    install -d -m0755 /System/Installation
    apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=240 update -qq
    apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=240 -y --no-install-recommends install \
        build-essential cmake binutils dpkg-dev dpkg-repack git curl jq pkg-config libssl-dev libsqlite3-dev xz-utils > tools.log 2>&1
    ios=infiltratoros_1.0.164_amd64.deb
    fetch "$org/InfiltratorOS/releases/download/v1.0.164/$ios" "$ios" 257f53f09ddbdce448b9b4640452a0398b55a29e0b55659023b97db0d145f14b
    dpkg-deb -e "$ios" control
    mkdir tools original previous
    sed -n '/^__INFILTRATOROS_NATIVE_BUNDLE_BEGIN__$/,/^__INFILTRATOROS_NATIVE_BUNDLE_END__$/p' control/postinst |
        sed '1d;$d' | base64 -d | tar -xzf - -C tools
    stage=$(mktemp -d /System/Installation/native-worker.parity.XXXXXXXX)
    echo "$stage" > stage.path
    install -m0755 tools/native-component-worker "$stage/"
    install -m0644 tools/{filesystem-resources,filesystem-additional,temporal-resources}.json "$stage/"
    "$stage/native-component-worker" --catalogue > catalogue
    mkdir "$stage/status"
    while read -r id repo old prior version run_sha prior_sha sha; do
        test ! -f "/var/lib/dpkg/info/infiltrator-filesystem-$id.list"
        run="filesystem-$id-1.0.0-native-installer.run"
        fetch "$org/$repo/releases/download/v1.0.0/$run" "$run" "$run_sha"
        bash "$run" --profile aggressive --system-package-mode --build-only --output "$root/original" > "$id-original.log" 2>&1
        deb="infiltrator-filesystem-${id}_${prior}_amd64.deb"
        fetch "$org/$repo/releases/download/v$prior/$deb" "previous/$deb" "$prior_sha"
        echo "filesystem-$id" >> "$stage/selected.list"
    done < /home/oscheck/filesystem-versions.txt
    dpkg -i original/*.deb
    while read -r id repo old prior version rest; do
        test "$(query "infiltrator-filesystem-$id")" = "$old"
    done < /home/oscheck/filesystem-versions.txt
    dpkg-query -W "${packages[@]}"
    ;;
native)
    stage=$(cat stage.path)
    export INFILTRATOROS_INSTALL_RUNTIME="$stage"
    "$stage/native-component-worker" --queue
    while read -r id repo old prior version rest; do
        test "$(query "infiltrator-filesystem-$id")" = "$version"
        grep -qx 'state=complete' "$stage/status/filesystem-$id-install.status"
        grep -qx 'stage=Native installation complete' "$stage/status/filesystem-$id-install.status"
        if [[ $id != bfs ]]; then
            test "$(dpkg-query -W -f='${X-Infiltrator-Native-Profile}' "infiltrator-filesystem-$id")" = aggressive
        fi
    done < /home/oscheck/filesystem-versions.txt
    dpkg-query -W "${packages[@]}"
    echo 'PASS: published InfiltratorOS 1.0.164 worker built and upgraded all three native packages'
    ;;
compare)
    # Use the live beta index with an isolated APT cache. Only install the
    # three files independently pinned to the release digests in the test.
    stage=$(cat stage.path)
    export INFILTRATOROS_INSTALL_RUNTIME="$stage"
    idx=dists/beta/main/binary-amd64/Packages
    cache=$(mktemp -d /var/tmp/parity.XXXXXXXX)
    chmod 0755 "$cache"
    mkdir -p "$cache/empty" "$cache/lists/partial" "$cache/debs"
    printf 'deb [arch=amd64] %s beta main\n' "$feed" > "$cache/sources.list"
    cat > "$cache/mint.conf" <<EOF
Dir::Etc::sourcelist "$cache/sources.list";
Dir::Etc::sourceparts "$cache/empty";
Dir::State::lists "$cache/lists";
Dir::Cache::pkgcache "";
Dir::Cache::srcpkgcache "";
EOF
    attempt=0
    until (( attempt >= 70 )); do
        attempt=$((attempt+1))
        if curl -fsSL --max-time 30 "$feed/$idx.gz?parity=$(date +%s)" -o "$cache/public.gz" &&
            gzip -dc "$cache/public.gz" > "$cache/Packages"; then
            current=0
            while read -r id repo old prior version run_sha prior_sha sha; do
                if grep -Fxq "SHA256: $sha" "$cache/Packages"; then current=$((current+1)); fi
            done < /home/oscheck/filesystem-versions.txt
            if [[ $current == 3 ]]; then break; fi
        fi
        echo "Waiting for public beta index ($attempt)"
        sleep 20
    done
    test "${current:-0}" == 3
    sha256sum "$cache/Packages"
    curl -fsSL --retry 4 --max-time 45 "$feed/dists/beta/Release?parity=$(date +%s)" -o "$cache/Release"
    grep -F "$(sha256sum "$cache/Packages" | cut -d' ' -f1)" "$cache/Release" | grep -F 'main/binary-amd64/Packages'
    install -m0644 "$cache/Release" "$cache/lists/infiltrator-projects.github.io_Infiltrator-Repository_dists_beta_Release"
    install -m0644 "$cache/Packages" "$cache/lists/infiltrator-projects.github.io_Infiltrator-Repository_dists_beta_main_binary-amd64_Packages"
    while read -r id repo old prior version run_sha prior_sha sha; do
        name=infiltrator-filesystem-$id
        deb="${name}_${version}_amd64.deb"
        filename=$(awk -v RS='' -v pkg="$name" -v v="$version" -v hash="$sha" '
          index("\n"$0"\n","\nPackage: "pkg"\n") && index("\n"$0"\n","\nVersion: "v"\n") &&
          index("\n"$0"\n","\nSHA256: "hash"\n") {for(i=1;i<=NF;i++)if($i=="Filename:")print $(i+1)}
        ' "$cache/Packages")
        [[ ${filename#./} == "pool/main/$deb" ]]
        fetch "$feed/${filename#./}" "$cache/debs/$deb" "$sha"
        test "$(dpkg-deb -f "$cache/debs/$deb" Version)" = "$version"
        test "$(dpkg-deb -f "$cache/debs/$deb" Package)" = "$name"
        if [[ $id != bfs ]]; then
            test "$(dpkg-deb -f "$cache/debs/$deb" X-Infiltrator-Native-Profile)" = portable
        fi
    done < /home/oscheck/filesystem-versions.txt
    check_policy() {
        local mode=$1 pkg expect id repo old prior version rest
        echo "----- $mode -----"
        APT_CONFIG="$cache/mint.conf" apt-cache policy "${packages[@]}" | tee "$mode-policy"
        (cd / && sudo -Hu oscheck env DISPLAY=:0 APT_CONFIG="$cache/mint.conf" LC_ALL=C mintupdate-cli list) > "$mode-mint" 2>"$mode-errors" || { cat "$mode-errors"; exit 1; }
        cat "$mode-errors"
        if grep -E 'Traceback|Exception|Error:' "$mode-errors"; then exit 1; fi
        grep -E 'infiltrator-filesystem-(bfs|hfs|minix3)[[:space:]]' "$mode-mint" || true
        APT_CONFIG="$cache/mint.conf" apt-get -s --only-upgrade install "${packages[@]}" > "$mode-apt"
        while read -r id repo old prior version rest; do
            pkg="infiltrator-filesystem-$id"
            case "$mode" in
                original) expect=$old ;;
                previous) expect=$prior ;;
                *) expect=$version ;;
            esac
            test "$(query "$pkg")" = "$expect"
            test "$(awk -v key="$pkg:" '$1==key{found=1} found && /Candidate:/{print $2;exit}' "$mode-policy")" = "$version"
            if [[ $expect == "$version" ]]; then
                if grep -Fq "$pkg " "$mode-mint" || grep -Fq "Inst $pkg " "$mode-apt"; then exit 1; fi
                test -s "/System/Filesystems/${id^^}.so"
                "$stage/native-component-worker" --validate-common-v2 "/System/Filesystems/${id^^}.so" "$id"
                "$stage/native-component-worker" --component "filesystem-$id"
                grep -qx 'stage=Already current' "$stage/status/filesystem-$id-install.status"
                echo "PASS $mode $pkg=$version module verified, installer current, no Mint update"
            else
                grep -F "Inst $pkg " "$mode-apt" | grep -F "($version "
                awk -v pkg="$pkg" -v v="$version" '$2==pkg && $3==v {found++} END{exit found!=1}' "$mode-mint"
                echo "PASS $mode $pkg=$expect Mint offers $version"
            fi
        done < /home/oscheck/filesystem-versions.txt
    }
    check_policy native
    # Reset only the three packages created in this temporary VM. Compare
    # the laptop versions and former APT candidates in separate passes.
    for initial in original previous; do
        dpkg --remove "${packages[@]}"
        dpkg -i "$initial"/*.deb
        check_policy "$initial"
        apt-get -o DPkg::Lock::Timeout=240 -y --no-install-recommends install "$cache"/debs/*.deb
        check_policy "$initial-upgraded"
    done
    test -z "$(dpkg --audit)"
    dpkg-query -W "${packages[@]}"
    echo 'PASS: all native and beta versions match, no repeat upgrades'
    ;;
*) exit 2 ;;
esac
