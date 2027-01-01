#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
# Report the last named assembly stage on any otherwise silent shell failure.
stage='initialising'
trap 'rc=$?; if [ "$rc" -ne 0 ]; then printf "InfiltratorOS package build failed during %s (exit %s)\\n" "$stage" "$rc" >&2; fi' EXIT

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
VERSION="$(tr -d '\r\n' < "$ROOT/VERSION")"
# Validate the staging path before deleting any previous build.
printf '%s\n' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
# Compile the pinned first-party Common implementation, never copy its colours.
test "$(dpkg --print-architecture)" = amd64
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "$ROOT" log -1 --format=%ct 2>/dev/null || printf 0)}"
case "$SOURCE_DATE_EPOCH" in ""|*[!0-9]*) echo "Invalid SOURCE_DATE_EPOCH" >&2; exit 1 ;; esac
export SOURCE_DATE_EPOCH

# Cache individual compilation units when ccache is available. Linking and
# package assembly always use the current source and version.
compile_c() {
    if command -v ccache >/dev/null 2>&1; then ccache cc "$@"; else cc "$@"; fi
}
compile_cxx() {
    if command -v ccache >/dev/null 2>&1; then ccache c++ "$@"; else c++ "$@"; fi
}

DIST="$ROOT/dist"
WORK="$ROOT/.build/infiltratoros_${VERSION}"
PKGROOT="$WORK/root"
# Application workers remain only in the signed maintainer-script bundle;
# they are staged under /System/Installation during installation.
RUNTIME_BUILD="$WORK/native-runtime"
THEME_DIR="$PKGROOT/usr/share/plymouth/themes/infiltratoros"
FONT_DIR="$PKGROOT/System/Resources/Fonts"
RESOURCE_MANIFEST_DIR="$PKGROOT/System/Installation/Checksums"
SYSTEM_ROOT="$PKGROOT/System"
ARTWORK="$ROOT/assets/infiltratoros.png"
FONT_MANIFEST="$ROOT/assets/fonts/SHA256SUMS"
rm -rf "$WORK"
mkdir -p \
    "$PKGROOT/DEBIAN" \
    "$RUNTIME_BUILD" \
    "$THEME_DIR" \
    "$DIST" \
    "$PKGROOT/etc/profile.d" \
    "$PKGROOT/etc/xdg/autostart" \
    "$PKGROOT/System/Commands/InfiltratorOS" \
    "$FONT_DIR" \
    "$RESOURCE_MANIFEST_DIR" \
    "$SYSTEM_ROOT/Commands" \
    "$SYSTEM_ROOT/Devices" \
    "$SYSTEM_ROOT/Installation" \
    "$SYSTEM_ROOT/Kernel/Firmware" \
    "$SYSTEM_ROOT/Preferences" \
    "$SYSTEM_ROOT/Libraries/Archives" \
    "$SYSTEM_ROOT/Libraries/Audio" \
    "$SYSTEM_ROOT/Libraries/Calendars" \
    "$SYSTEM_ROOT/Libraries/Clocks" \
    "$SYSTEM_ROOT/Libraries/Documents" \
    "$SYSTEM_ROOT/Libraries/Filesystems" \
    "$SYSTEM_ROOT/Libraries/Images" \
    "$SYSTEM_ROOT/Libraries/Interface" \
    "$SYSTEM_ROOT/Libraries/Video" \
    "$SYSTEM_ROOT/Resources/Fonts" \
    "$SYSTEM_ROOT/Resources/Icons" \
    "$SYSTEM_ROOT/Resources/Locales" \
    "$SYSTEM_ROOT/Resources/Themes" \
    "$SYSTEM_ROOT/Resources/Manuals/Calendars" \
    "$SYSTEM_ROOT/Resources/Manuals/Clocks" \
    "$SYSTEM_ROOT/Resources/Manuals/Filesystems" \
    "$SYSTEM_ROOT/Resources/Manuals/Programs" \
    "$PKGROOT/Programs" \
    "$PKGROOT/Users" \
    "$PKGROOT/Volumes" \
    "$PKGROOT/Temporary"
chmod 0777 "$PKGROOT/Temporary"
stage='verifying artwork and fonts'
test -f "$FONT_MANIFEST"
(cd "$ROOT/assets/fonts" && sha256sum -c SHA256SUMS)
# Only the filename and checksum inventory ships in the DEB. The installer
# retrieves the matching catalogue after the progress window is visible.
stage='preparing the icon inventory'
tar -xOJf "$ROOT/assets/icons/mercedes-icons-v1.tar.xz" SHA256SUMS > "$WORK/icon-names"
cut -c1-64 "$WORK/icon-names" > "$WORK/source-digests"
cut -c1-64 "$ROOT/assets/icons/installed.sha256" > "$WORK/installed-digests"
cmp "$WORK/source-digests" "$WORK/installed-digests"
install -m 0644 "$ROOT/assets/icons/installed.sha256" "$RESOURCE_MANIFEST_DIR/icons.sha256"

stage='staging Debian files and fonts'
sed "s/@VERSION@/$VERSION/g" "$ROOT/debian/control.in" > "$PKGROOT/DEBIAN/control"
install -m 0755 "$ROOT/debian/postinst" "$PKGROOT/DEBIAN/postinst"
install -m 0755 "$ROOT/debian/prerm" "$PKGROOT/DEBIAN/prerm"
install -m 0755 "$ROOT/debian/preinst" "$PKGROOT/DEBIAN/preinst"
install -m 0755 "$ROOT/debian/postrm" "$PKGROOT/DEBIAN/postrm"
for script in preinst postinst postrm; do
    sed -i "s/@VERSION@/$VERSION/g" "$PKGROOT/DEBIAN/$script"
done
compile_c -std=c11 -Os -s -Wall -Wextra -Wpedantic -Werror \
    "$ROOT/packaging/installer-lock.c" -o "$WORK/provision-lock"
lock_payload=$(base64 -w0 "$WORK/provision-lock")
lock_digest=$(sha256sum < "$WORK/provision-lock" | cut -d ' ' -f1)
sed -e "s|@LOCK_PAYLOAD@|$lock_payload|" -e "s|@LOCK_SHA256@|$lock_digest|" \
    "$ROOT/packaging/installer-lock.sh" > "$WORK/installer-lock.sh"
for script in preinst postinst prerm; do
    sed -i "/^# @INSTALL_LOCK_FUNCTION@$/r $WORK/installer-lock.sh" "$PKGROOT/DEBIAN/$script"
done
# Share the rollback implementation between Debian's two control scripts;
# it is not an installed OS command or a persistent resource.
for script in preinst postrm; do
    sed -i "/^# @BOOTSTRAP_FONT_FUNCTIONS@$/r $ROOT/packaging/bootstrap-fonts.sh" "$PKGROOT/DEBIAN/$script"
done
for script in preinst postinst; do
    sed -i "/^# @SUPERVISOR_RECOVERY_FUNCTIONS@$/r $ROOT/packaging/supervisor-recovery.sh" "$PKGROOT/DEBIAN/$script"
done
sed -i "/^# @BOOT_STATE_FUNCTIONS@$/r $ROOT/packaging/boot-state.sh" "$PKGROOT/DEBIAN/postinst"
install -m 0755 "$ROOT/packaging/ensure-native-fonts.sh" \
    "$PKGROOT/System/Commands/InfiltratorOS/Ensure Native Fonts"
install -m 0755 "$ROOT/packaging/ensure-native-icons.sh" \
    "$PKGROOT/System/Commands/InfiltratorOS/Ensure Native Icons"
install -m 0644 "$ROOT/assets/fonts/installed.sha256" "$RESOURCE_MANIFEST_DIR/fonts.sha256"
exec 3< "$RESOURCE_MANIFEST_DIR/fonts.sha256"
while IFS= read -r entry; do
    font_file=${entry#*  }
    IFS= read -r target <&3 || exit 1
    [ "${entry%% *}" = "${target%% *}" ] || exit 1
    install -D -m 0644 "$ROOT/assets/fonts/$font_file" "$FONT_DIR/${target#*  }"
done < "$FONT_MANIFEST"
exec 3<&-
(cd "$FONT_DIR" && sha256sum -c "$RESOURCE_MANIFEST_DIR/fonts.sha256")
install -m 0644 "$ROOT/packaging/infiltrator-native-path.sh" \
    "$PKGROOT/etc/profile.d/90-infiltratoros-native-path.sh"
# Compile the per-user Cinnamon integration with GSettings directly in C.
compile_c -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic \
    $(pkg-config --cflags gio-2.0 json-c) \
    -c "$ROOT/packaging/activate-calendar.c" -o "$WORK/activate-calendar.o"
cc "$WORK/activate-calendar.o" \
    -o "$PKGROOT/System/Commands/InfiltratorOS/Activate Calendar" \
    $(pkg-config --libs gio-2.0 json-c)
install -m 0644 "$ROOT/packaging/infiltrator-calendar.desktop" \
    "$PKGROOT/etc/xdg/autostart/infiltrator-calendar.desktop"
install -m 0755 "$ROOT/packaging/activate-program-icons.sh" \
    "$PKGROOT/System/Commands/InfiltratorOS/Activate Program Icons"
install -m 0644 "$ROOT/packaging/infiltrator-program-icons.desktop" \
    "$PKGROOT/etc/xdg/autostart/infiltrator-program-icons.desktop"

compile_c -std=c11 -O2 -Wall -Wextra -Werror \
    -c "$ROOT/packaging/stage-theme.c" -o "$WORK/stage-theme.o"
cc "$WORK/stage-theme.o" -o "$WORK/stage-theme"
"$WORK/stage-theme" "$ROOT/plymouth/infiltratoros.plymouth" \
    "$ROOT/plymouth/infiltratoros.script" "$ARTWORK" "$THEME_DIR"
compile_c -std=c11 -O2 -Wall -Wextra -Werror -c "$ROOT/packaging/select-theme.c" \
    -o "$WORK/select-theme.o"
cc "$WORK/select-theme.o" -o "$PKGROOT/System/Commands/InfiltratorOS/Select Theme"

# Keep the udev integration in the conversion package. The executable and
# the actual versioned module loader live in the native System hierarchy.
compile_c -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic \
    -c "$ROOT/packaging/load-native-driver.c" -o "$WORK/load-native-driver.o"
cc "$WORK/load-native-driver.o" -o "$PKGROOT/System/Commands/InfiltratorOS/Load Native Driver"
install -D -m 0644 "$ROOT/packaging/81-infiltratoros-drivers.rules" \
    "$PKGROOT/etc/udev/rules.d/81-infiltratoros-drivers.rules"

# Store the static provider catalogues in the temporary seal,
# not in the installed OS filesystem. All invocation paths use one C++ worker.
stage='compiling native worker'
compile_cxx -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic -pthread \
    $(pkg-config --cflags libcurl json-c openssl) -I"$ROOT/src/infiltratr-common/include" \
    -c "$ROOT/packaging/native-component-worker.cpp" -o "$WORK/native-component-worker.o"
c++ -pthread "$WORK/native-component-worker.o" -o "$WORK/native-component-worker" \
    $(pkg-config --libs libcurl json-c openssl) -ldl
for inventory in temporal-resources.json filesystem-resources.json filesystem-additional.json datatype-resources.json; do
    install -m 0644 "$ROOT/packaging/$inventory" "$RUNTIME_BUILD/$inventory"
done

# These shared objects have no product profile or version dependency.
stage='compiling installer UI and shared objects'
for unit in installer-process installer-status native-progress-count; do
    compile_c -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic \
        -c "$ROOT/packaging/$unit.c" -o "$WORK/$unit.o"
done
compile_c -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic \
    $(pkg-config --cflags gtk+-3.0 pangoft2 fontconfig) \
    -I"$ROOT/src/infiltratr-common/include" \
    -c "$ROOT/src/infiltratr-common/src/design.c" -o "$WORK/design.o"

# The early window and the normal retry share a single build. The worker
# selects a component by its verified inventory entry, never by executable name.
install -m 0755 "$WORK/native-component-worker" "$RUNTIME_BUILD/native-component-worker"
compile_c -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic \
    -c "$ROOT/packaging/start-native-install.c" -o "$WORK/start-native-install.o"
cc "$WORK/start-native-install.o" "$WORK/installer-process.o" \
    -o "$RUNTIME_BUILD/start-native-install"
compile_c -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic \
    "-DINFILTRATOROS_VERSION=\"$VERSION\"" \
    $(pkg-config --cflags gtk+-3.0 pangoft2 fontconfig) \
    -I"$ROOT/src/infiltratr-common/include" \
    -c "$ROOT/packaging/native-install-progress.c" -o "$WORK/native-install-progress.o"
cc "$WORK/native-install-progress.o" "$WORK/native-progress-count.o" \
    "$WORK/installer-status.o" "$WORK/design.o" \
    -o "$RUNTIME_BUILD/native-install-progress" $(pkg-config --libs gtk+-3.0 pangoft2 fontconfig)

stage='compiling dispatcher and validating staged files'
# The embedded OS dispatcher and worker implementations are native C/C++.
compile_cxx -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic \
    -c "$ROOT/packaging/native-orchestrator.cpp" -o "$WORK/native-orchestrator.o"
c++ "$WORK/native-orchestrator.o" "$WORK/installer-status.o" "$WORK/native-progress-count.o" \
    -o "$RUNTIME_BUILD/orchestrate-native-install"
# The early window needs only these five actual font roles, not the complete
# resource collection. Embed a separately sealed bootstrap in preinst so dpkg
# can display the real UI before unpacking its package-owned resource files.
stage='assembling and verifying bootstrap bundle'
BOOTSTRAP="$WORK/bootstrap"
mkdir -p "$BOOTSTRAP/bootstrap-fonts"
for tool in start-native-install native-install-progress; do
    install -m 0755 "$RUNTIME_BUILD/$tool" "$BOOTSTRAP/$tool"
done
for font in mb_corpo_a_title_cond_regular.ttf mb_corpo_s_title_bold.ttf \
            mb_corpo_s_text_regular.ttf mb_corpo_s_text_cond_regular.ttf \
            mb_corpo_a_screen_2_cond_regular.ttf; do
    install -m 0644 "$ROOT/assets/fonts/$font" "$BOOTSTRAP/bootstrap-fonts/$font"
done
tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 \
    --numeric-owner -czf "$WORK/bootstrap.tar.gz" -C "$BOOTSTRAP" .
bootstrap_digest=$(sha256sum "$WORK/bootstrap.tar.gz" | cut -d' ' -f1)
sed -i "s/@BOOTSTRAP_SHA256@/$bootstrap_digest/g" "$PKGROOT/DEBIAN/preinst"
cat >> "$PKGROOT/DEBIAN/preinst" <<'BOOTSTRAP_MARKER'
: <<'__INFILTRATOROS_BOOTSTRAP_END__'
__INFILTRATOROS_BOOTSTRAP_BEGIN__
BOOTSTRAP_MARKER
base64 -w 76 "$WORK/bootstrap.tar.gz" >> "$PKGROOT/DEBIAN/preinst"
printf '%s\n' '__INFILTRATOROS_BOOTSTRAP_END__' >> "$PKGROOT/DEBIAN/preinst"
for script in preinst postrm prerm; do
    sh -n "$PKGROOT/DEBIAN/$script"
done
sh "$PKGROOT/DEBIAN/preinst" --verify-bootstrap-bundle

# The package contains one maintainer-script-driven installation transaction.
# The internal workers exist only in this integrity-checked
# embedded bundle, NOT as permanent entries in the installed filesystem.
stage='assembling and verifying native installer bundle'
tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 \
    --numeric-owner -czf "$WORK/native-runtime.tar.gz" -C "$RUNTIME_BUILD" .
runtime_digest=$(sha256sum "$WORK/native-runtime.tar.gz" | cut -d' ' -f1)
sed -i "s/@NATIVE_RUNTIME_SHA256@/$runtime_digest/g" "$PKGROOT/DEBIAN/postinst"
cat >> "$PKGROOT/DEBIAN/postinst" <<'RUNTIME_MARKER'
: <<'__INFILTRATOROS_NATIVE_BUNDLE_END__'
__INFILTRATOROS_NATIVE_BUNDLE_BEGIN__
RUNTIME_MARKER
base64 -w 76 "$WORK/native-runtime.tar.gz" >> "$PKGROOT/DEBIAN/postinst"
printf '%s\n' '__INFILTRATOROS_NATIVE_BUNDLE_END__' >> "$PKGROOT/DEBIAN/postinst"
sh -n "$PKGROOT/DEBIAN/postinst"
sh "$PKGROOT/DEBIAN/postinst" --verify-installer-bundle
stage='building Debian package'
OUT="$DIST/infiltratoros_${VERSION}_amd64.deb"
dpkg-deb --root-owner-group --build "$PKGROOT" "$OUT"
echo "$OUT"
