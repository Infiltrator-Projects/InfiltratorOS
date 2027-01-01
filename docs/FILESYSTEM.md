# Native filesystem skeleton

Each independent format has one Common V2 shared object under `/System/Filesystems`. Applications use the capabilities exposed by that module; BOOT integration through the same canonical module remains the target. The generic kernel adapter is planned in the [OS runtime contract](FILESYSTEM_SO_RUNTIME_CONTRACT.md).

InfiltratorOS defines a small, human-readable native filesystem model alongside the conventional Debian/Linux hierarchy during the transition period. The Linux base may continue to use `/bin`, `/usr`, `/etc`, `/var` and other compatibility paths, but new Infiltrator executables do not extend the old `/usr/bin` application namespace.

The native skeleton is:

```text
/
├── System/
│   ├── Commands/
│   ├── Libraries/
│   ├── Installation/
│   ├── Devices/
│   ├── Filesystems/
│   ├── Kernel/
│   │   ├── Images/
│   │   ├── Modules/
│   │   ├── Firmware/
│   │   ├── Headers/
│   │   └── Debug/
│   ├── Resources/
│   │   ├── Calendars/
│   │   ├── Clocks/
│   │   ├── DataTypes/
│   │   │   ├── Images/
│   │   │   ├── Video/
│   │   │   ├── Audio/
│   │   │   ├── Archives/
│   │   │   └── Documents/
│   │   ├── Documentation/
│   │   ├── Fonts/
│   │   ├── Locales/
│   │   ├── Icons/
│   │   └── Themes/
│   └── Preferences/
├── Programs/
├── Users/
├── Volumes/
└── Temporary/
```

## Meaning

`/Programs` is the one authoritative native namespace for user-launchable applications. The physical location does not change according to whether an application arrived with InfiltratorOS, from the Infiltrator repository, from a standalone Debian package, or from a local native build. Calculator, System Monitor and System Settings therefore all belong in `/Programs`.

`/System` is reserved for operating-system capabilities and implementation components. `/System/Commands` is for genuine command helpers rather than GUI applications; `/System/Libraries`, `/System/Devices` and `/System/Filesystems` identify their corresponding infrastructure roles. There is deliberately no `/System/Programs`.

`/System/Kernel` holds kernel images, hardware firmware and versioned hardware-driver modules. The native module loader uses `/System/Kernel/Modules/InfiltratorOS-<kernel-release>/`; it does not require a matching `/lib/modules` tree. Hardware drivers such as Wi-Fi, sound and input devices still need kernel modules where they are not built in. Filesystem providers belong under `/System/Filesystems` as shared objects; the target design does not require a separate filesystem kernel module for each provider. The currently qualified kernel retains built-in EXT4 support for the existing root filesystem: the generic bridge from the kernel to filesystem shared objects is not yet implemented. Physical hardware and early-initramfs integration still require qualification. Mint's existing kernel and boot files remain the recovery path.

`/System/Resources` contains discoverable capabilities and shared presentation resources. Calendars and clocks belong under `Resources`, not under `Preferences`: a calendar or clock implementation is a capability, while selecting one is a preference. `/System/Preferences` is reserved for system-wide policy and configuration.

`/System/Resources/Fonts` is the persistent native Linux font cache. InfiltratorOS currently installs **23** verified MB Corpo/Daimler faces there from `assets/fonts/SHA256SUMS`. The three preferred UI roles are `mb_corpo_a_title_cond_regular.ttf` (brand), `mb_corpo_s_title_bold.ttf` (emphasis), and `mb_corpo_s_title_regular.ttf` (body). They are the committed newer, named font assets, not the older three-file archive identities still referenced by some pinned Libraries/Common revisions. InfiltratorOS owns the canonical repository copies under `assets/fonts/` and verifies them during package construction. The Debian package installs all TTFs directly into the native folder and installs the checksum inventory under `/System/Resources/Documentation/InfiltratorOS-fonts.sha256`, with no intermediate `Seed` directory. The helper verifies the installed font resources and registers Fontconfig. The fonts are owned by the InfiltratorOS package; individual application uninstallers must never remove them.

`/Users` is the root of user-owned spaces, but the InfiltratorOS package creates no named user directory; account/setup machinery owns user lifecycle. `/Volumes` is the native mount/volume presentation root and InfiltratorOS installation never clears it. The public scratch tree at `/Temporary` is shared with every local account. The installer sets directory mode `0777` without a sticky bit, ordinary file mode `0666` and existing executable mode `0777`. Other users can read, change and delete this data. Where the filesystem supports default POSIX ACLs, ordinary new files and folders inherit sharing. An application can still request a stricter creation mode. Setup skips special files, symbolic links, nested mounts and multiply linked files so access changes stay within scratch storage.

The installer uses `/System/Installation` for its short-lived workers, locks, status, boot configuration digest and recoverable failures. Legacy recovery entries move into a private `legacy.*` directory before public access is enabled. The installer never executes entries from this archive. Workers are removed when the dispatcher has finished. Successful runs leave a status summary and a disposable log archive. If archiving or a worker fails, the diagnostic records remain for recovery.

## DataTypes

On fresh installs and upgrades, InfiltratorOS creates five directories under `/System/Resources/DataTypes` for `Images`, `Video`, `Audio`, `Archives` and `Documents`. These five and the existing filesystem, clock and calendar directories make up the eight provider directories. The package sets their owner to `root:root` and their mode to `0755`. Independent provider packages install and update their own `.so` files. An OS upgrade leaves those files in place.

Both the native `.run` installer and the downloadable `.deb` install the same module path. The native installer builds a package first. The shared directories contain the modules, and the installers stay outside the resource tree.

| Directory under `/System/Resources/DataTypes` | Formats |
|---|---|
| `Images` | JPEG, PNG, SVG, BMP, AVIF, GIF, TIFF |
| `Video` | MPEG, H.264, H.265, AV1 |
| `Audio` | MP3, FLAC, AAC |
| `Archives` | ZIP, TAR, 7Z, GZIP, LZMA, ZSTD, MP4, MKV, AVI |
| `Documents` | PDF, ODF |

The default OS installation selects all 25 providers. Each package uses the lowercase project name. Its only file has the same name followed by `.so`. Examples include `Images/image-jpeg.so`, `Video/video-h264.so` and `Archives/archive-mp4.so`. The worker obtains each native installer from its own latest stable release, verifies it, builds the package and checks that the installed package owns the expected module. Image Viewer runs from `/Programs/image-viewer` and uses these image modules to open files. Additional formats can use the same directories. Add a format to `packaging/datatype-resources.json` to include it in the default installation.

## Executable discovery

The native command search path is `/System/Commands:/Programs` ahead of the inherited host PATH. InfiltratorOS installs that policy through `/etc/profile.d/90-infiltratoros-native-path.sh`. Standalone Infiltrator application packages may establish the same two native entries independently so installation order does not matter. GUI desktop launchers use absolute `/Programs/...` paths and therefore do not depend on a new login session.

No native Infiltrator application is mirrored into `/usr/bin` merely for compatibility. The Linux base can keep its historical paths while the Infiltrator namespace grows independently.

## Filesystem outputs installed by InfiltratorOS

These destinations apply to every provider in the [established](../packaging/filesystem-resources.json) and [additional](../packaging/filesystem-additional.json) catalogues.

| Release output | Installed destination | Example |
| --- | --- | --- |
| PDF manual | `/System/Resources/Documentation/<provider-repository>.pdf` | `/System/Resources/Documentation/Filesystem-OFS.pdf` |
| Format shared object | `/System/Filesystems/<catalogue filename>.so` | `/System/Filesystems/OFS.so` |
InfiltratorOS verifies the selected provider's release and calls its native RUN in system-package mode. The installer checks the installed package version, optimisation metadata, file ownership, PDF header and Common V2 entry in the shared object's ELF dynamic symbol table. It reports an error if the object also imports or exports an older filesystem interface. Existing provider releases that still expose an older interface must be migrated before they satisfy this check.

## Planned boot and modular filesystem integration

InfiltratorOS verifies and executes BOOT's independently published native `.run`, leaving the actual EFI files, drivers and firmware registration entirely to that installer under `/EFI/InfiltratorOS/BOOT`. The OS does not separately deploy the selected Common V2 `.so` modules into firmware. BOOT's current EFI drivers are transitional; the future Common V2 firmware profile and the generic kernel bridge still require separate qualification. Setup's future root preparation will need that bridge and the selected module in the early boot environment. The boot-image filesystem and runtime root filesystem may differ.

Filesystem limitations must be represented honestly: Setup may adapt the layout to avoid missing symbolic links when safe, but it cannot treat duplicated files as hard links or claim unsupported namespace, permission, mapping or durability semantics. A format that can hold a boot image does not automatically qualify as a system root. For the detailed, phased cross-project contract, see [Bootable Filesystem Integration Contract](https://github.com/Infiltrator-Projects/Filesystems/blob/main/docs/BOOTABLE_FILESYSTEM_CONTRACT.md).

Defragmenter's OS worker verifies the two native launchables `/Programs/defragmenter` and `/Programs/defragmenter-test-media`, desktop entries, and product documentation/resources under `/System/Resources`. Defragmenter's CMake installation and Debian package builder place its private executables under `/System/Commands/Defragmenter`, exactly where InfiltratorOS checks them. The package explicitly rejects the older `/System/Filesystems/Defragmenter` private-executable layout; that directory is not a home for independent filesystem `.so` providers. See [validation of the helper paths](VALIDATION.md#defragmenter-private-helper-path-verification). Linux desktop entries and icon caches remain in their conventional integration locations. InfiltratorOS does not create duplicate executables or compatibility symlinks.

## Transitional status

The active Linux kernel remains in the distribution's existing boot/module/firmware locations until a future migration is explicitly designed and qualified. Temporal modules occupy the native `/System/Resources/Calendars` and `/System/Resources/Clocks` directories; the OS does not install a duplicate `/usr/lib/infiltrator/temporal` tree.

The hierarchy should stay small. New top-level directories require a distinct user-visible role rather than mirroring implementation detail.

InfiltratorOS installs native helpers under `/System/Commands/InfiltratorOS/`. The package owns all 23 fonts and the two inventories under `/System/Resources/Documentation/`. The installer downloads the shared icon catalogue when required and places 1,233 files directly under `/System/Resources/Icons/`. It retains no archive or `Seed` directory. The stock Mint Calendar is replaced **only in the user's Cinnamon panel configuration**, after installing the independently packaged Infiltrator Calendar. This is a reversible per-user operation and does not purge Cinnamon. Files stays alongside Nemo until Files is production-complete; InfiltratorOS does not replace the default file manager.
