# SPDX-License-Identifier: GPL-3.0-or-later
# Embedded in postinst. Absence of proof always takes the normal configure
# path. The root argument is empty on the host and a private tree in tests.
boot_snapshot() (
    root=$1
    themes="$root/usr/share/plymouth/themes"
    base="$themes/infiltratoros/infiltratoros"
    selector="$root/System/Commands/InfiltratorOS/Select Theme"
    [ "$(readlink -f "$themes/default.plymouth")" = "$base.plymouth" ] || return 1
    sha256sum "$selector" "$base.plymouth" "$base.script" "$base.png" \
        "$root/etc/plymouth/plymouthd.conf" || return 1
    # Track the bootloader configuration and generated menu when applicable.
    if [ -x "$root/usr/sbin/update-grub" ] && [ -f "$root/etc/default/grub" ]; then
        [ -s "$root/boot/grub/grub.cfg" ] || return 1
        sha256sum "$root/usr/sbin/update-grub" "$root/etc/default/grub" \
            "$root/boot/grub/grub.cfg" || return 1
    fi
    # Preserve the order independently of directory enumeration or locale.
    export LC_ALL=C
    for dir in "$root/etc/default/grub.d" "$root/etc/grub.d" "$root/etc/initramfs-tools" \
               "$root/usr/share/initramfs-tools/hooks"; do
        [ -d "$dir" ] || continue
        find "$dir" \( -type f -o -type l \) -printf '%p %m %s %T@ %C@ %l\n' \
            > "$2" || return 1
        sort "$2" || return 1
    done
    # Reuse only if every installed kernel still has its generated image.
    # Device, inode, length and nanosecond change times avoid hashing large
    # initrds on every run and detect replacement or edits in place.
    for kernel in "$root"/boot/vmlinuz-*; do
        initrd="$root/boot/initrd.img-${kernel##*/vmlinuz-}"
        [ -s "$kernel" ] && [ -s "$initrd" ] || return 1
    done
    stat -L -c '%n %d %i %s %y %z' "$root"/boot/vmlinuz-* "$root"/boot/initrd.img-* \
        "$root/usr/sbin/update-initramfs" || return 1
)

# BOOT looks beside the kernel for Linux options. With a separate /boot
# volume its fallback cannot see /etc/fstab on the root filesystem.
write_split_boot_options() (
    dir=$1
    uuid=$2
    cmdline=$3
    for name in boot_linux.conf boot-linux.conf; do
        [ ! -e "$dir/$name" ] && [ ! -L "$dir/$name" ] || return 0
    done
    case "$uuid" in ''|*[!a-fA-F0-9-]*) echo 'Cannot identify the root filesystem for BOOT' >&2; return 1 ;; esac
    options="ro root=UUID=$uuid"
    # Carry the existing subvolume choice without copying transient kernel
    # arguments, credentials, an old initrd path or emergency boot flags.
    set -f
    for arg in $cmdline; do
        case "$arg" in
            rootflags=*)
                case "$arg" in *[!a-zA-Z0-9=@_.,/:-]*) return 1 ;; esac
                options="$options $arg"
                ;;
        esac
    done
    config=$(mktemp "$dir/.infiltratoros-linux.XXXXXXXX") || return 1
    trap 'rm -f -- "$config"' EXIT
    printf '"Boot with normal options" "%s quiet splash"\n"Boot into single-user mode" "%s single"\n' \
        "$options" "$options" > "$config" || return 1
    chmod 0644 "$config" || return 1
    mv -nT -- "$config" "$dir/boot_linux.conf" || return 1
)

# Match the actual root and /boot in the current mount namespace.
# A separate /boot/efi alone must never add root options beside the kernel.
prepare_split_boot() (
    root=$1
    info="$root/proc/self/mountinfo"
    [ -r "$info" ] || return 1
    split=0
    device=
    source=
    set -f
    while IFS=' ' read -r id parent number subtree target options tail; do
        case "$target" in
            /boot) [ "$split" -eq 0 ] || return 1; split=1 ;;
            /)
                [ -z "$device" ] || return 1
                case "$number" in ''|*[!0-9:]*|:*|*:|*:*:*) return 1 ;; *:*) ;; *) return 1 ;; esac
                device=$number
                # Skip mount-specific optional fields before the separator.
                set -- $tail
                while [ "$#" -gt 0 ] && [ "$1" != - ]; do shift; done
                [ "$#" -ge 4 ] || return 1
                source=$3
                ;;
        esac
    done < "$info" || return 1
    [ -n "$device" ] || return 1
    [ "$split" -eq 1 ] || return 0
    for name in boot_linux.conf boot-linux.conf; do
        [ ! -e "$root/boot/$name" ] && [ ! -L "$root/boot/$name" ] || return 0
    done
    node="$root/dev/block/$device"
    if [ ! -e "$node" ]; then
        # Btrfs subvolumes may report an anonymous device number.
        case "$source" in *..*|*\\*) return 1 ;; /dev/*) node="$root$source" ;; *) return 1 ;; esac
    fi
    [ -b "$node" ] || { [ -n "$root" ] && [ -f "$node" ]; } || return 1
    uuid=
    set +f
    for link in "$root"/dev/disk/by-uuid/*; do
        [ "$link" -ef "$node" ] || continue
        [ -z "$uuid" ] || return 1
        uuid=${link##*/}
    done
    cmdline=$(cat "$root/proc/cmdline") || return 1
    write_split_boot_options "$root/boot" "$uuid" "$cmdline"
)

configure_boot() (
    root=$1
    prepare_split_boot "$root" || return 1
    stamp="$2/Checksums/boot-config.sha256"
    temporary=$(mktemp -d "$2/.boot-check.XXXXXXXX") || return 1
    trap 'rm -rf -- "$temporary"' EXIT
    snapshot() {
        boot_snapshot "$root" "$temporary/files" > "$temporary/state" &&
            sha256sum < "$temporary/state" > "$temporary/digest"
    }
    if [ -f "$stamp" ] && [ ! -L "$stamp" ] && snapshot &&
       cmp -s "$stamp" "$temporary/digest"; then
        echo 'InfiltratorOS boot configuration is current.'
        return 0
    fi
    # Invalidate before changing anything, including a retry after interruption.
    rm -f -- "$stamp" || return 1
    "$root/System/Commands/InfiltratorOS/Select Theme" configure || return 1
    if snapshot; then
        mv -fT -- "$temporary/digest" "$stamp" || return 1
    fi
    return 0
)
