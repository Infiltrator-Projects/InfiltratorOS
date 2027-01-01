#!/bin/sh
# Verify the installer with the actual Git archive. Intercept only the network.
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
archive="$ROOT/assets/icons/mercedes-icons-v1.tar.xz"
helper="$ROOT/packaging/ensure-native-icons.sh"
mkdir -p "$WORK/reference" "$WORK/bin"
tar -xJf "$archive" -C "$WORK/reference"
(cd "$WORK/reference/mercedes" && sha256sum --strict --quiet -c "$WORK/reference/SHA256SUMS")
manifest="$WORK/icons.sha256"
cp "$ROOT/assets/icons/installed.sha256" "$manifest"
test "$(wc -l < "$manifest")" -eq 1233

cat > "$WORK/bin/wget" <<'WGET'
#!/bin/sh
set -eu
while [ "$1" != -O ]; do shift; done
test "$#" -eq 3
echo "$3" >> "$REQUESTS"
case "$3" in
    https://raw.githubusercontent.com/Infiltrator-Projects/InfiltratorOS/*/assets/icons/mercedes-icons-v1.tar.xz) ;;
    *) exit 6 ;;
esac
case "${RESPONSE:-ok}" in
    offline) exit 4 ;;
    damaged) echo 'bad archive' > "$2" ;;
    ok) cp "$ARCHIVE" "$2" ;;
esac
WGET
chmod +x "$WORK/bin/wget"
export PATH="$WORK/bin:$PATH" ARCHIVE="$archive" REQUESTS="$WORK/downloads"
stage_icons() {
    mkdir -p "$1/System/Resources/Icons" "$1/System/Installation/Checksums"
    cp "$manifest" "$1/System/Installation/Checksums/icons.sha256"
}
verify_icons() {
    INFILTRATR_NATIVE_ROOT="$1" sh "$helper"
}
snapshot() {
    find "$icons" -type f -printf '%P %i %T@\n' | sort
}
fresh="$WORK/fresh"
stage_icons "$fresh"
icons="$fresh/System/Resources/Icons"
verify_icons "$fresh" 2>"$WORK/check.log" || { cat "$WORK/check.log"; exit 1; }
test ! -s "$WORK/check.log"
test "$(wc -l < "$REQUESTS")" -eq 1
test "$(find "$icons" -type f | wc -l)" -eq 1233
test "$(find "$icons" -mindepth 1 -type d | wc -l)" -eq 7
test -z "$(find "$icons" -type f ! -links 1 -print -quit)"
(cd "$icons" && sha256sum --strict --quiet -c "$manifest")
snapshot > "$WORK/before"
RESPONSE=offline verify_icons "$fresh"
snapshot > "$WORK/after"
cmp "$WORK/before" "$WORK/after"
test "$(wc -l < "$REQUESTS")" -eq 1

# Preserve all valid files during failed downloads and targeted repair.
rm "$icons/Navigation/Arrow Link.png"
printf 'damaged\n' > "$icons/Navigation/Arrow Right.png"
printf 'local\n' > "$icons/custom.svg"
snapshot > "$WORK/before"
for failure in offline damaged; do
    if RESPONSE=$failure verify_icons "$fresh" > "$WORK/rejected" 2>&1; then
        echo "Accepted a failed transfer ($failure)" >&2; exit 1
    fi
    test -z "$(find "$icons" -mindepth 1 -type d -name ".install.*" -print -quit)"
    snapshot > "$WORK/after"
    cmp "$WORK/before" "$WORK/after"
done
grep -q 'icon archive checksum mismatch' "$WORK/rejected"
verify_icons "$fresh" 2>"$WORK/check.log" || { cat "$WORK/check.log"; exit 1; }
test ! -s "$WORK/check.log"
test "$(wc -l < "$REQUESTS")" -eq 4
(cd "$icons" && sha256sum --strict --quiet -c "$manifest")
snapshot | grep -Fv -e 'Navigation/Arrow Link.png ' -e 'Navigation/Arrow Right.png ' > "$WORK/repaired"
grep -Fv 'Navigation/Arrow Right.png ' "$WORK/before" > "$WORK/unchanged"
cmp "$WORK/unchanged" "$WORK/repaired"
grep -qx 'local' "$icons/custom.svg"

# Removing the OS never needs the network or removes a user's own artwork.
printf 'customised\n' > "$icons/Navigation/Arrow Link.png"
INFILTRATR_NATIVE_ROOT="$fresh" sh "$helper" --remove
test "$(wc -l < "$REQUESTS")" -eq 4
test "$(find "$icons" -type f | wc -l)" -eq 2
grep -qx 'local' "$icons/custom.svg"
grep -qx 'customised' "$icons/Navigation/Arrow Link.png"

upgrade="$WORK/upgrade"
stage_icons "$upgrade"
icons="$upgrade/System/Resources/Icons"
cp -a "$WORK/reference/mercedes" "$icons/"
printf 'shared custom icon\n' > "$icons/custom.svg"
verify_icons "$upgrade"
test ! -e "$icons/mercedes"
test "$(find "$icons" -type f | wc -l)" -eq 1234
grep -qx 'shared custom icon' "$icons/custom.svg"

preserve="$WORK/preserve"
stage_icons "$preserve"
icons="$preserve/System/Resources/Icons"
cp -a "$WORK/reference/mercedes" "$icons/"
changed="$icons/mercedes/adapter/default/arrow_link_icon.png"
rm "$changed"
printf 'locally modified icon\n' > "$changed"
printf 'local addition\n' > "$icons/mercedes/custom.svg"
verify_icons "$preserve"
grep -qx 'locally modified icon' "$changed"
grep -qx 'local addition' "$icons/mercedes/custom.svg"
test "$(find "$icons/mercedes" -type f | wc -l)" -eq 2

unsafe="$WORK/unsafe"
stage_icons "$unsafe"
icons="$unsafe/System/Resources/Icons"
printf 'outside sentinel\n' > "$WORK/sentinel"
mkdir -p "$icons/Navigation"
ln -s "$WORK/sentinel" "$icons/Navigation/Arrow Link.png"
if verify_icons "$unsafe" >"$WORK/unsafe-log" 2>&1; then
    echo 'Accepted an unsafe icon symlink' >&2; exit 1
fi
grep -q 'Unsafe icon destination:' "$WORK/unsafe-log"
grep -qx 'outside sentinel' "$WORK/sentinel"
rm "$icons/Navigation/Arrow Link.png"
sed -i '1d' "$unsafe/System/Installation/Checksums/icons.sha256"
if verify_icons "$unsafe" >"$WORK/invalid-log" 2>&1; then
    echo 'Accepted a truncated icon inventory' >&2; exit 1
fi
grep -q 'invalid icon inventory' "$WORK/invalid-log"
test "$(wc -l < "$REQUESTS")" -eq 6
echo 'Icon download, offline reuse, repair, removal and legacy migration passed.'
