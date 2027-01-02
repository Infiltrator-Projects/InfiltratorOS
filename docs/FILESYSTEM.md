# Native filesystem layout

The installed tree has five roots. `/Programs` holds the eight desktop launchers. `/System` holds machine-wide code, resources and state. `/Users` contains personal folders, `/Volumes` holds mount points and `/Temporary` is public scratch space. Local users can read, change and delete one another's scratch files. Account and volume names come from the live system.

| Under `/System` | Contents |
|---|---|
| `Commands` | Helpers grouped by owner. For example, `Files/Move to Trash` and `System Settings/Set Time`. |
| `Devices` | Device interfaces. |
| `Installation` | `Checksums`, `Locks`, `Logs`, `Records`, `Recovery` and `Work`. |
| `Kernel` | One folder per release and a shared `Firmware` directory. |
| `Libraries` | Three storage libraries, four shared interface libraries and 127 providers in eight families. |
| `Preferences` | Machine-wide settings. |
| `Resources` | `Fonts`, `Icons`, `Locales`, `Manuals` and `Themes`. |

## Storage

| Installed path | Package | Purpose |
|---|---|---|
| `/System/Libraries/Expansion.so` | `expansion` | Disk and partition discovery |
| `/System/Libraries/Filesystem.so` | `filesystem` | Registry for filesystem handlers |
| `/System/Libraries/DOS.so` | `dos` | Volume and file access through the registry |
| `/System/Libraries/Filesystems/*.so` | 48 individual provider packages | Format-specific handlers |

## Meaning

Folders and desktop launchers use readable names with spaces. An installed helper names its action within its owner's folder. Package identifiers keep their original spelling. Use absolute paths and pass each filename as a single argument.

Each kernel release keeps `Kernel.img`, `Kernel.config`, `Kernel.map`, `Modules`, `Headers`, `Debug` and available `Runtime` tools together under `/System/Kernel/<version>`. The host distribution's kernel remains the recovery option. The generic kernel adapter described in the [runtime contract](FILESYSTEM_SO_RUNTIME_CONTRACT.md) remains planned.

`/System/Libraries` groups shared code by function. Calendars, Clocks and Filesystems sit alongside the five file-format families below. Interface contains `ASL.so`, `GadTools.so`, `Graphics.so` and `Intuition.so`. Each provider owns its own module and, when supplied, a matching PDF in `/System/Resources/Manuals/<family>`. Application manuals live in `Manuals/Programs`.

The package supplies 23 font faces grouped by family. The installer verifies the 1,233 shared icons and organises them into Actions, Devices, Media, Navigation, Places, Status and Vehicles. Application packages supply their own artwork in `Icons/Programs`. The two inventories live in `/System/Installation/Checksums`. The source manifests retain the original archive names.

The installer runs in `Installation/Work`, keeps its summary in `Installation/Records/last-provision.status` and archives completed logs in `Installation/Logs`. Supervised failures and historical recovery folders remain under `Installation/Recovery`. Unknown user files are preserved.

## File format providers

| Directory under `/System/Libraries` | Formats |
|---|---|
| `Images` | JPEG, PNG, SVG, BMP, AVIF, GIF, TIFF |
| `Video` | MPEG, H.264, H.265, AV1 |
| `Audio` | MP3, FLAC, AAC |
| `Archives` | ZIP, TAR, 7Z, GZIP, LZMA, ZSTD, MP4, MKV, AVI |
| `Documents` | PDF, ODF |

The default installation selects all 25 file-format providers. For example, the package `image-jpeg` supplies `/System/Libraries/Images/JPEG.so`. Both the native installer and the portable DEB use the same installed path.

## Executable discovery

The native command search path is `/System/Commands:/Programs` ahead of the inherited host PATH. InfiltratorOS installs that policy through `/etc/profile.d/90-infiltratoros-native-path.sh`. Standalone Infiltrator application packages may establish the same two native entries independently so installation order does not matter. GUI desktop launchers use absolute `/Programs/...` paths and therefore do not depend on a new login session.

No native Infiltrator application is mirrored into `/usr/bin` merely for compatibility. The Linux base can keep its historical paths while the Infiltrator namespace grows independently.

## Filesystem outputs installed by InfiltratorOS

These destinations apply to every provider in the [established](../packaging/filesystem-resources.json) and [additional](../packaging/filesystem-additional.json) catalogues.

| Release output | Installed destination | Example |
| --- | --- | --- |
| PDF manual | `/System/Resources/Manuals/Filesystems/<catalogue filename>.pdf` | `/System/Resources/Manuals/Filesystems/OFS.pdf` |
| Format shared object | `/System/Libraries/Filesystems/<catalogue filename>.so` | `/System/Libraries/Filesystems/OFS.so` |
InfiltratorOS verifies the selected provider's release and calls its native RUN in system-package mode. The installer checks the installed package version, optimisation metadata, file ownership, PDF header and Common V2 entry in the shared object's ELF dynamic symbol table. It reports an error if the object also imports or exports an older filesystem interface. Existing provider releases that still expose an older interface must be migrated before they satisfy this check.

## Planned boot and modular filesystem integration

InfiltratorOS verifies and executes BOOT's independently published native `.run`, leaving the actual EFI files, drivers and firmware registration entirely to that installer under `/EFI/InfiltratorOS/BOOT`. The OS does not separately deploy the selected Common V2 `.so` modules into firmware. BOOT's current EFI drivers are transitional; the future Common V2 firmware profile and the generic kernel bridge still require separate qualification. Setup's future root preparation will need that bridge and the selected module in the early boot environment. The boot-image filesystem and runtime root filesystem may differ.

Filesystem limitations must be represented honestly: Setup may adapt the layout to avoid missing symbolic links when safe, but it cannot treat duplicated files as hard links or claim unsupported namespace, permission, mapping or durability semantics. A format that can hold a boot image does not automatically qualify as a system root. For the detailed, phased cross-project contract, see [Bootable Filesystem Integration Contract](https://github.com/Infiltrator-Projects/Filesystems/blob/main/docs/BOOTABLE_FILESYSTEM_CONTRACT.md).

Defragmenter's OS worker verifies the two native launchables `/Programs/Defragmenter` and `/Programs/Defragmenter Test Media`, desktop entries, and product documentation/resources under `/System/Resources`. Defragmenter's CMake installation and Debian package builder place its private executables under `/System/Commands/Defragmenter`, exactly where InfiltratorOS checks them. The package explicitly rejects the older `/System/Libraries/Filesystems/Defragmenter` private-executable layout; that directory is not a home for independent filesystem `.so` providers. See [validation of the helper paths](VALIDATION.md#defragmenter-private-helper-path-verification). Linux desktop entries and icon caches remain in their conventional integration locations. InfiltratorOS does not create duplicate executables or compatibility symlinks.

## Transitional status

The active Linux kernel remains in the distribution's existing boot/module/firmware locations until a future migration is explicitly designed and qualified. Temporal modules occupy the native `/System/Libraries/Calendars` and `/System/Libraries/Clocks` directories; the OS does not install a duplicate `/usr/lib/infiltrator/temporal` tree.

The hierarchy should stay small. New top-level directories require a distinct user-visible role rather than mirroring implementation detail.

The stock Mint Calendar is replaced **only in the user's Cinnamon panel configuration**, after installing the independently packaged Infiltrator Calendar. This is a reversible per-user operation and does not purge Cinnamon. Files stays alongside Nemo until Files is production-complete; InfiltratorOS does not replace the default file manager.
