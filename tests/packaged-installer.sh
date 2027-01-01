#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Only on a clean hosted VM. Never install live packages through postinst, BOOT
# or a live install. Inspect the real executables extracted from the DEB.
set -euo pipefail
[[ ${RUNNER_ENVIRONMENT:-} == github-hosted && $# == 1 && ! -e /System && ! -e /Temporary/InfiltratorOS ]]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
deb=$(realpath "$1")
c++ -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic tests/native-package-layout-test.cpp -o "$work/layout"
"$work/layout" "$deb"
sudo sh tests/documentation-upgrade.sh
dpkg-deb -e "$deb" "$work/control"
for phase in preinst postinst prerm; do
    sed -n '/^provision_lock() ($/,/^)/p' "$work/control/$phase" > "$work/$phase.lock"
    test -s "$work/$phase.lock"
    cmp "$work/preinst.lock" "$work/$phase.lock"
done
sh tests/installer-lock.sh "$work/preinst.lock" "$work"
if dpkg-deb -f "$deb" Pre-Depends Depends | grep -Eq '(^|[[:space:],|])(util-linux|fdisk)([[:space:],|:]|$)'; then
    exit 1
fi
dpkg-deb -x "$deb" "$work/image"
# Fetch the pinned catalogue with the packaged helper, in the disposable image.
icons="$work/image/System/Resources/Icons"
test -d "$icons" && test -z "$(find "$icons" -mindepth 1 -print -quit)"
INFILTRATR_NATIVE_ROOT="$work/image" "$work/image/System/Commands/InfiltratorOS/Ensure Native Icons"
test "$(find "$icons" -type f | wc -l)" -eq 1233
test "$(find "$icons" -mindepth 1 -type d | wc -l)" -eq 7
(cd "$icons" && sha256sum --strict --quiet -c ../../Installation/Checksums/icons.sha256)
echo "Verified 1,233 icons from GitHub. Package size $(stat -c %s "$deb") bytes."
mkdir "$work/runtime"
sed -n '/^__INFILTRATOROS_NATIVE_BUNDLE_BEGIN__$/,/^__INFILTRATOROS_NATIVE_BUNDLE_END__$/p' \
    "$work/control/postinst" | sed '1d;$d' | base64 -d | tar -xzf - -C "$work/runtime"
sh tests/component-plan.sh "$work/runtime/native-component-worker"
# A user-owned folder must be public while executable and recovery files
# remain protected outside /Temporary. Include a legacy failed stage.
sudo install -d -m 0755 -o 1000 -g 1000 /Temporary/InfiltratorOS
sudo install -d -m 0700 /Temporary/InfiltratorOS/native-worker.old/font-rollback
sudo touch /Temporary/InfiltratorOS/native-worker.old/font-rollback/recover
sudo install -m 0600 /dev/null /Temporary/InfiltratorOS/old-log
sudo sh "$work/control/preinst" upgrade 1.0.155
test "$(stat -c '%u:%g:%a' /Temporary/InfiltratorOS)" = 1000:1000:777
test "$(stat -c %a /Temporary)" = 777
test "$(stat -c %a /Temporary/InfiltratorOS/old-log)" = 666
test "$(stat -c '%u:%g:%a' /System/Installation)" = 0:0:755
sudo sh -c 'test -f /System/Installation/Recovery/legacy.*/native-worker.old/font-rollback/recover'
sudo -u nobody sh -c 'echo shared > /Temporary/InfiltratorOS/old-log; mkdir /Temporary/check-shared'
sudo -u nobody test ! -w /System/Installation
test "$(stat -c %a /Temporary/check-shared)" = 777
sudo sh "$work/control/postrm" abort-upgrade 1.0.155
echo "Packaged preinst shared scratch, preserved the old recovery data and handled abort."
sudo mkdir -p /System/Installation/{Work,Records,Locks}
sudo sh tests/native-build-isolation.sh "$work/runtime/native-component-worker" /System/Installation
# A separate process inspects the widgets after the real window's first refresh.
cc -std=c11 -O2 -Wall -Wextra -Werror -fPIC -shared tests/progress-window-test.c -o "$work/widgets.so" \
    $(pkg-config --cflags --libs gtk+-3.0) -lm
sudo mkdir -p /System/Resources
sudo cp -a "$work/image/System/Resources/Fonts" /System/Resources/
ui="$work/runtime/native-install-progress"
"$ui" --check-fonts /System/Resources/Fonts
fonts="$work/image/System/Resources/Fonts"
for face in "MB Corpo S/Text Condensed Regular.ttf" "MB Corpo S/Title Bold.ttf"; do
    mv "$fonts/$face" "$work/missing-face.ttf"
    if "$ui" --check-fonts "$fonts" 2>"$work/expected-font-error"; then
        echo "Missing font accepted: $face" >&2
        exit 1
    fi
    grep -Fq "$face" "$work/expected-font-error"
    mv "$work/missing-face.ttf" "$fonts/$face"
done
stage="$work/native-worker.window"
status="$stage/status"
mkdir -p "$status"
window() {
    echo "Inspecting $1 window"
    timeout 30s xvfb-run -a env LD_PRELOAD="$work/widgets.so" PROGRESS_EXPECT="$1" "$ui" --aggregate "$status"
}
record() {
    printf 'state=%s\nprogress=%s\nstage=Fixture\ndetail=\n' "$2" "$3" > "$status/$1-install.status"
}
summary() {
    printf 'state=complete\nstage=%s\ntotal=2\n' "$1" | sudo tee /System/Installation/Records/last-provision.status >/dev/null
}
summary "$work/unrelated"
echo unpacking > "$stage/phase"
window unpacking
echo boot > "$stage/phase"
window boot
printf '%s\n' boot calculator > "$stage/selected.list"
record boot complete 100
record calculator running 50
echo components > "$stage/phase"
window components
record calculator complete 100
echo verifying > "$stage/phase"
window verifying
record calculator failed 100
touch "$stage/FAILED"
window failed
rm -r "$stage"
summary "$stage"
window complete
echo 'Packaged progress, phase indicators, counts and Close contrast passed.'
