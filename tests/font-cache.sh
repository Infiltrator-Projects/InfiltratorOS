#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/System/Resources/Fonts"
# Substitute only the two absolute host paths so the real registration branch runs.
sed "s|native_path /|native_path $work/|g" packaging/ensure-native-fonts.sh > "$work/register"
cat > "$work/bin/fc-cache" <<'EOF'
#!/bin/sh
set -eu
[ "$#" -eq 1 ] && [ "$1" = "$TEST_ROOT/System/Resources/Fonts" ] || exit 3
echo called >> "$TEST_ROOT/count"
exit "$CACHE_RESULT"
EOF
chmod +x "$work/bin/fc-cache"
unset INFILTRATR_NATIVE_ROOT
export TEST_ROOT="$work" PATH="$work/bin:$PATH" CACHE_RESULT=0
sh "$work/register"
test -s "$work/etc/fonts/conf.d/90-infiltrator-native-fonts.conf"
rc=0
CACHE_RESULT=1 sh "$work/register" 2>"$work/log" || rc=$?
[ "$rc" = 5 ] && grep -q 'could not be registered' "$work/log" || exit 1
[ "$(wc -l < "$work/count")" -eq 2 ]
echo 'Fontconfig registration and error propagation passed.'
