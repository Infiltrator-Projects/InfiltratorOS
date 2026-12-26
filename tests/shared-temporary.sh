#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
# Run on the project filesystem. Some /tmp mounts disable POSIX ACLs.
work=$(mktemp -d "$PWD/.shared-storage-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cc -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic tests/shared-temporary-test.c -o "$work/prepare"
temp="$work/Temporary"
state="$work/System/Installation"
mkdir -p "$state" "$temp/a/b" "$temp/InfiltratorOS/native-worker.failed/font-rollback" "$temp/.infiltratoros-preserved.test/original"
chmod 1777 "$temp"
chmod 0700 "$temp/a" "$temp/a/b"
echo recovery > "$temp/InfiltratorOS/native-worker.failed/font-rollback/user-font"
echo old > "$temp/.infiltratoros-preserved.test/original/log"
echo data > "$temp/a/b/notes"
echo external > "$work/outside"
chmod 0600 "$temp/a/b/notes" "$work/outside"
ln -s "$work/outside" "$temp/link"
ln "$work/outside" "$temp/linked"
mkfifo "$temp/pipe"
ln -s "$temp" "$work/indirect"
if "$work/prepare" "$work/indirect" "$state"; then exit 1; fi
"$work/prepare" "$temp" "$state"
test "$(stat -c %a "$temp")" = 777
test "$(stat -c %a "$temp/a/b")" = 777
test "$(stat -c %a "$temp/a/b/notes")" = 666
test "$(stat -c %a "$work/outside")" = 600
test -p "$temp/pipe"
test -L "$temp/link"
umask 077
mkdir "$temp/a/b/new"
echo public > "$temp/a/b/new/test"
test "$(stat -c %a "$temp/a/b/new")" = 777
test "$(stat -c %a "$temp/a/b/new/test")" = 666
"$work/prepare" "$temp" "$state"
set -- "$state"/legacy.*
test "$#" -eq 1
test "$(stat -c %a "$1")" = 700
grep -qx recovery "$1/native-worker.failed/font-rollback/user-font"
grep -qx old "$1/.infiltratoros-preserved.test/original/log"
echo 'Shared directories, inherited file access, isolated recovery and external link preservation passed.'
