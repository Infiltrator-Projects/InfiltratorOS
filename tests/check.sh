#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Test native InfiltratorOS code. Do not invoke the retired Python workers or
# compile/test independent provider source trees in this repository.
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT"
# Component-owned build prerequisites may include Python (e.g. PDF generation).
# The OS dispatcher itself must not invoke Python.
if grep -Fq '"/usr/bin/python3"' packaging/native-component-worker.cpp; then echo "Unexpected match on installer contract" >&2; exit 1; fi
if grep -Fq 'execute({"python3"' packaging/native-component-worker.cpp; then echo "Unexpected match on installer contract" >&2; exit 1; fi
for script in packaging/boot-state.sh packaging/ensure-native-icons.sh packaging/ensure-native-fonts.sh debian/preinst debian/postinst debian/prerm debian/postrm; do
    sh -n "$script"
done
grep -Fq 'infiltratr_theme_resolve(' packaging/native-install-progress.c
grep -Fq 'required_fonts_visible("/System/Resources/Fonts")' packaging/native-install-progress.c
grep -Fq 'pango_font_map_load_font(' packaging/native-install-progress.c
grep -Fq 'pkg-config --libs gtk+-3.0 pangoft2 fontconfig' scripts/build-deb.sh
grep -Fq 'infiltratr-common/src/design.c' scripts/build-deb.sh
grep -Fq 'Waiting for the verified final installation result' packaging/native-install-progress.c
grep -Fq 'required(initramfs)' packaging/select-theme.c
grep -Fq '"--kill-after=30s"' packaging/native-orchestrator.cpp
grep -Fq '"86300s"' packaging/native-orchestrator.cpp
if grep -Fq '"plymouth-set-default-theme"' packaging/select-theme.c; then echo "Unexpected match on installer contract" >&2; exit 1; fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT HUP INT TERM

# Fault-injection tests deliberately exercise real production error paths.
# Capture their diagnostics rather than showing successful negative tests as
# installer errors. A genuine regression still prints the complete transcript
# and propagates the original exit status; verbose mode exposes all diagnostics.
run_fault_test() {
    description=$1
    shift
    if "$@" >"$WORK/fault-test.log" 2>&1; then
        if [ "${INFILTRATOROS_TEST_VERBOSE:-0}" = 1 ]; then
            cat "$WORK/fault-test.log"
        fi
        printf '%s: passed\n' "$description"
    else
        result=$?
        printf '%s: FAILED (exit %s)\n' "$description" "$result" >&2
        cat "$WORK/fault-test.log" >&2
        return "$result"
    fi
}
c++ -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic -pthread \
    $(pkg-config --cflags libcurl json-c openssl) -Isrc/infiltratr-common/include \
    tests/native-component-test.cpp -o "$WORK/native-component-test" \
    $(pkg-config --libs libcurl json-c openssl) -ldl
"$WORK/native-component-test"
cp packaging/*.json "$WORK/"
sh tests/component-plan.sh "$WORK/native-component-test"
if [ "${1:-}" = --disposable-ci ]; then
    [ "${RUNNER_ENVIRONMENT:-}" = github-hosted ] || exit 2
    sudo "$WORK/native-component-test" --rollback-fixture /var/tmp
    sudo sh tests/supervisor-recovery.sh
fi
cc -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -c packaging/native-progress-count.c -o "$WORK/orchestrator-progress.o"
cc -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -c packaging/installer-status.c -o "$WORK/orchestrator-status.o"
c++ -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic \
    tests/native-orchestrator-test.cpp "$WORK/orchestrator-status.o" "$WORK/orchestrator-progress.o" -o "$WORK/native-orchestrator-test"
run_fault_test 'Native worker supervision and failure recovery' "$WORK/native-orchestrator-test"

for test in native-release-contract select-theme-command; do
    cc -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic \
       "tests/$test-test.c" -o "$WORK/$test-test"
    if [ "$test" = select-theme-command ]; then
        run_fault_test 'Plymouth, GRUB and initramfs activation and failure handling' "$WORK/$test-test"
    else
        "$WORK/$test-test"
    fi
done
sh tests/native-icons.sh
sh tests/bootstrap-fonts.sh
sh tests/supervisor-recovery.sh

sh tests/shared-temporary.sh
sh tests/boot-state.sh
sh tests/font-cache.sh
grep -Fq '"/System/Installation/Work/native-worker."' packaging/start-native-install.c

mkdir -p "$WORK/native-checks"
printf '%s\n' 'known-good-native-installer' > "$WORK/native.run"
digest="$(sha256sum "$WORK/native.run" | cut -d' ' -f1)"
printf '%s  %s\n' "$digest" "test-native-installer.run" > "$WORK/native-checks/Calculator.sha256"
cc -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic \
    tests/native-download-test.c -o "$WORK/native-download-test"
"$WORK/native-download-test" "$WORK/native-checks" \
    "https://github.com/Infiltrator-Projects/Calculator/releases/download/v1.2.3/test-native-installer.run" \
    "$WORK/native.run"
# GNU sha256sum escapes filenames containing backslashes unless --zero is used.
printf '%s\n' 'known-good-native-installer' > "$WORK/native\path.run"
"$WORK/native-download-test" "$WORK/native-checks" \
    "https://github.com/Infiltrator-Projects/Calculator/releases/download/v1.2.3/test-native-installer.run" \
    "$WORK/native\path.run"
cc -std=c11 -O2 -DNDEBUG -Wall -Wextra -Werror -Wpedantic \
    tests/native-progress-count-test.c packaging/native-progress-count.c \
    packaging/installer-status.c -o "$WORK/native-progress-count-test"
"$WORK/native-progress-count-test"
grep -Fq 'native_progress_summary(' packaging/native-install-progress.c
grep -Fq '"--aggregate"' packaging/start-native-install.c
grep -Fq 'provision_lock try 9' debian/postinst
if grep -En 'util-linux|(^|[[:space:]/])(flock|findmnt|mountpoint|sfdisk|lsblk|udevadm|partx)([[:space:]"]|$)' \
    debian/control.in debian/preinst debian/postinst debian/prerm packaging/installer-lock.sh \
    packaging/boot-state.sh packaging/native-component-worker.cpp; then
    echo "Unexpected external installer tool" >&2
    exit 1
fi
grep -Fq 'provision.lock' debian/postinst
grep -Fq 'Worker exited without a terminal status' packaging/native-orchestrator.cpp
if grep -Fq 'failed_filesystem_prerequisite' packaging/native-orchestrator.cpp; then echo "Unexpected match on installer contract" >&2; exit 1; fi
if grep -Fq 'boot_release=$(gh api' .github/workflows/build-deb.yml; then echo "Unexpected match on installer contract" >&2; exit 1; fi
if grep -Fq 'live-release-check' .github/workflows/build-deb.yml; then echo "Unexpected match on installer contract" >&2; exit 1; fi
if grep -Fq 'publish_summary timeout' debian/postinst; then echo "Unexpected match on installer contract" >&2; exit 1; fi
if grep -Fq 'rm -rf -- "$STATUS_ROOT"' debian/postinst; then echo "Unexpected match on installer contract" >&2; exit 1; fi
for contract in process status; do
    cc -std=c11 -O2 -DNDEBUG -Wall -Wextra -Werror -Wpedantic \
       "tests/installer-$contract-test.c" "packaging/installer-$contract.c" \
       -o "$WORK/$contract-test"
    "$WORK/$contract-test"
done
sh -n packaging/activate-program-icons.sh
grep -Fq 'OnlyShowIn=X-Cinnamon;' packaging/infiltrator-program-icons.desktop
grep -Fq 'metadata::custom-icon' packaging/activate-program-icons.sh
if grep -q -E '(^|[[:space:],])python3([[:space:],]|$)' debian/control.in; then echo "Unexpected match on installer contract" >&2; exit 1; fi
echo 'Native C/C++ installer contracts passed.'
