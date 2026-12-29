#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Test the embedded helper with two independent opens of the same file.
set -eu
. "$1"
STATUS_ROOT=$2
exec 9>"$STATUS_ROOT/installer.lock"
exec 8>"$STATUS_ROOT/installer.lock"
provision_lock try 9
if provision_lock try 8; then exit 1; else [ "$?" -eq 1 ]; fi
provision_lock unlock 9
provision_lock wait 8
if provision_lock try 9; then exit 1; else [ "$?" -eq 1 ]; fi
provision_lock unlock 8
provision_lock try 9
exec 9>&-
if provision_lock try 9; then exit 1; else [ "$?" -eq 2 ]; fi
provision_lock try 8
provision_lock unlock 8
test -z "$(find "$STATUS_ROOT" -name '.lock-helper.*' -print -quit)"
echo 'Packaged installation lock ownership, contention, close and cleanup passed.'
