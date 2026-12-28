#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests operate as the unprivileged desktop user, only on synthetic data.
set -euo pipefail
[[ $# == 1 && $(id -u) != 0 && "$RUNNER_ENVIRONMENT" = github-hosted ]]
evidence=$PWD/evidence
work=$(mktemp -d)
export HOME="$work/home" XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/data"
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
pid=
cleanup() {
    if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
case "$1" in
calculator)
    python3 - <<'PY'
from decimal import Decimal
import subprocess
for expr, expected in (("2+3*4", 14), ("(2+3)*4", 20), ("sqrt(144)", 12),
                       ("2^10", 1024), ("0.1+0.2", Decimal("0.3"))):
    result = subprocess.check_output(["/Programs/calculator", "/cli", expr], text=True).strip()
    print(expr, result, flush=True)
    if Decimal(result) != expected:
        raise ValueError("wrong calculator value")
if subprocess.run(["/Programs/calculator", "/cli", "1/0"]).returncode != 1:
    raise ValueError("division by zero was not rejected")
PY
    ;;
calendar)
    gjs tests/release-calendar.js
    ;;
system-monitor)
    sleep 80 &
    pid=$!
    strace -f -qq -e trace=%file -o "$work/monitor.trace" /Programs/system-monitor --pgo-train
    grep -m1 -E '"/proc/stat".*= [0-9]+' "$work/monitor.trace"
    grep -m1 -E "\"/proc/$pid(/|\").*= [0-9]+" "$work/monitor.trace"
    kill -0 "$pid"
    ;;
files)
    mkdir "$work/source" "$work/destination" "$work/moved"
    printf 'test\000bytes\377\001\n' > "$work/source/Copy me.bin"
    printf 'second\n' > "$work/source/Second file.txt"
    # Each transfer uses two real windows. Identify each by its loaded
    # location, so a transient GTK window cannot receive the keyboard input.
    /Programs/files "$work/source" "$work/destination" "$work/moved" &
    pid=$!
    trap 'xdotool search --onlyvisible --name . getwindowname %@ || true
          find "$work" -maxdepth 2 -type f -print
          scrot -o "$evidence/files-screen.png" || true' ERR
    focus_folder() {
        local window
        window=$(timeout 25 xdotool search --sync --onlyvisible --all --pid "$pid" --name "/$1$" | head -n1)
        xdotool windowraise "$window" windowfocus --sync "$window"
        test "$(xdotool getwindowfocus)" = "$window"
        xdotool getwindowname "$window"
        sleep 1
    }
    sleep 2
    for action in copy move; do
        if [[ $action == copy ]]; then
            source=source
            dest=destination
            key=c
            clipboard_mode=copy
        else
            source=destination
            dest=moved
            key=x
            clipboard_mode=cut
        fi
        focus_folder "$source"
        xdotool key --clearmodifiers --delay 80 ctrl+a
        sleep .5
        xdotool key --clearmodifiers --delay 80 "ctrl+$key"
        sleep .5
        target=$work/$dest
        timeout 5 xclip -selection clipboard -o -target x-special/gnome-copied-files > "$work/transfer"
        cat "$work/transfer"
        grep -Fxq "$clipboard_mode" "$work/transfer"
        grep -Fxq "file://$work/$source/Copy%20me.bin" "$work/transfer"
        grep -Fxq "file://$work/$source/Second%20file.txt" "$work/transfer"
        focus_folder "$dest"
        xdotool key --clearmodifiers --delay 80 ctrl+v
        for i in {1..60}; do
            if [[ -s "$target/Copy me.bin" && -s "$target/Second file.txt" ]]; then break; fi
            kill -0 "$pid"
            sleep .25
        done
        for file in 'Copy me.bin' 'Second file.txt'; do
            cmp "$work/source/$file" "$target/$file"
        done
        echo "Verified $action of both files byte for byte"
        sleep 1
    done
    test -z "$(ls -A "$work/destination")"
    kill -0 "$pid"
    ;;
defragmenter)
    # The pinned consumer supplies the fixture writer and result verifier only.
    # Use the installed application engine, mapper and installed filesystem modules for the operation.
    engine=/System/Commands/Defragmenter/defragmenter-operation-engine
    mapper=/System/Commands/Defragmenter/defragmenter-mapper
    cd consumer/defragger
    common=$PWD/shared/infiltratr-common
    sed "s/@DEFRAGMENTER_PACKAGE_VERSION@/$(cat VERSION)/" src/core/version.h.in > "$work/version.h"
    cc -O2 -D_GNU_SOURCE -D_FILE_OFFSET_BITS=64 \
      -Itest_media -Inative -Isrc/core -I"$work" -I"$common/include" \
      -ffunction-sections -fdata-sections -Wl,--gc-sections \
      tests/test_test_media_raw.c tests/test_media_catalogue_fixture.c \
      test_media/test_media_{raw,core,common_v2,reserved}.c \
      native/filesystem_module_host.c src/core/ld_*.c \
      "$common"/src/{arithmetic,core,token,posix,posix_io,posix_path,filesystem_module_loader,format,escape,posix_numeric}.c \
      -o "$work/media" -lpthread -lcrypto -ldl -lm
    "$engine" --list-installed-modules
    # Neither generation of swap has a file namespace.
    for fs in swap0 swap; do
        image=$work/$fs.img
        "$work/media" qualify-create "$fs" "$image"
        "$work/media" verify "$fs" "$image"
        rm -f "$image"
    done
    for fs in ext2 xfs4 xfs; do
      for op in defrag growth-defrag; do
          image=$work/${fs}-$op.img
          "$work/media" qualify-create "$fs" "$image"
          [[ -f $image && ! -L $image && -O $image ]]
          "$work/media" verify "$fs" "$image"
          "$engine" analyse-json "$image" --filesystem "$fs" > "$evidence/${fs}-$op-before.json"
          "$mapper" "$image" --fstype "$fs" --cells 128 > "$evidence/${fs}-$op-map.json"
          "$engine" "$op" "$image" --filesystem "$fs" --write --confirm "$image"
          "$engine" analyse-json "$image" --filesystem "$fs" > "$evidence/${fs}-$op-after.json"
          if [[ $op == defrag ]]; then check=verify-packed; else check=verify-growth; fi
          "$work/media" "$check" "$fs" "$image"
          python3 - "$evidence/${fs}-$op" <<'PY'
import json, sys
with open(sys.argv[1] + "-before.json") as f:
    before = json.load(f)
with open(sys.argv[1] + "-after.json") as f:
    after = json.load(f)
with open(sys.argv[1] + "-map.json") as f:
    mapped = json.load(f)
print("Files", before["regular_files"], "fragmented", before["fragmented_files"], "->", after["fragmented_files"])
assert before["regular_files"] == after["regular_files"] > 0
assert mapped["fragmented_files"] == before["fragmented_files"] > 0
assert after["fragmented_files"] == 0
PY
          rm -f "$image"
      done
    done
    ;;
*) exit 2 ;;
esac
echo "PASS $1"
