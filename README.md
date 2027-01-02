# InfiltratorOS

InfiltratorOS is the operating-system integration project for the Infiltrator Projects family. **The current deliverable is an amd64 Debian/Linux Mint integration package**, not yet a standalone replacement kernel or completed graphical Setup installer. It packages the approved Plymouth theme, establishes native directories and shared resources, and provisions independently released applications and system modules.

**ELEGANCE is the InfiltratorOS design approach:** artistic, visually sophisticated craftsmanship in interfaces, themes, documentation and source-code presentation. It does not mean minimalism, shortened comments or reduced technical depth. See [Engineering Philosophy](docs/PHILOSOPHY.md#elegance--the-artistic-design-authority).

The product is **source-first and hardware-native by design**. Qualified native installers compile verified component source for the target machine; a portable Debian package is not silently described as a locally optimised build. The Linux foundation and current boot integration are transitional.

The active source version is defined by [VERSION](VERSION). For published binaries and immutable release history, use [GitHub Releases](https://github.com/Infiltrator-Projects/InfiltratorOS/releases), not old version-specific instructions embedded in this README.

## Bottom-up development checkpoint

This repository currently implements only the Linux-hosted upgrader. Standalone operating system experiments are outside the current implementation scope. The current package is the Linux-hosted integration baseline. See the [independent OS roadmap](docs/INDEPENDENT_OS_ROADMAP.md) for the ordered transition to a standalone bootable system and the evidence required at each step.


## What is installed

| Component | Current orchestration |
| --- | --- |
| BOOT | InfiltratorOS downloads BOOT's latest published `boot-<version>-native-installer.run` from [BOOT](https://github.com/Infiltrator-Projects/Boot), checks the GitHub release asset's SHA-256 and size, then runs it with **no arguments**. BOOT itself builds locally, installs only under `/EFI/InfiltratorOS/BOOT` on the EFI System Partition and manages its own UEFI firmware entry. InfiltratorOS reads BOOT's embedded SBAT release identity for the current-version shortcut and relies on BOOT's own native installer for deployment; it does not independently verify the EFI driver inventory, NVRAM priority or Secure Boot trust, install a second BOOT package or run a separate firmware installer. BOOT releases are published as stable GitHub releases; separate physical hardware boot qualification remains outstanding. |
| Kernel | The independent InfiltratorOS Kernel is a separate project. BOOT installation is not contingent on compiling or installing that kernel; the distribution kernel and existing GRUB installation remain independent. Kernel installation and physical boot qualification require their own workflow. |
| Storage libraries | `/System/Libraries/Expansion.so`, `/System/Libraries/Filesystem.so` and `/System/Libraries/DOS.so` provide device discovery, handler registration and file access. |
| Desktop libraries | `/System/Libraries/Interface/Intuition.so`, `/System/Libraries/Interface/GadTools.so`, `/System/Libraries/Interface/Graphics.so` and `/System/Libraries/Interface/ASL.so` each have an independent installer. |
| Applications | [System Monitor](https://github.com/Infiltrator-Projects/System-Monitor), [Calculator](https://github.com/Infiltrator-Projects/Calculator), [Calendar](https://github.com/Infiltrator-Projects/Calendar), [Files](https://github.com/Infiltrator-Projects/Files), [Defragmenter](https://github.com/Infiltrator-Projects/Defragmenter) and [Image Viewer](https://github.com/Infiltrator-Projects/Image-Viewer) |
| Time capabilities | 31 independently released calendars and 23 clocks, specified by [the temporal catalogue](packaging/temporal-resources.json) |
| Filesystems | Five established providers (FAT12, FAT16, FAT32, OFS and exFAT) plus 43 additional runtime providers, specified by [the filesystem catalogues](packaging/filesystem-resources.json) and [additional catalogue](packaging/filesystem-additional.json) |
| File providers | [25 independent providers](packaging/datatype-resources.json) for images, video, audio, archives and documents |

InfiltratorOS itself is a portable Debian installer. The full selection uses 141 independent `.run` installers. Three storage libraries, four desktop libraries, six applications, 54 calendar and clock modules, 48 filesystem providers and 25 file providers compile locally. BOOT builds and installs its own EFI image and records its release in SBAT.

The full install adds [Expansion](https://github.com/Infiltrator-Projects/Expansion), [Filesystem](https://github.com/Infiltrator-Projects/Filesystem) and [DOS](https://github.com/Infiltrator-Projects/DOS) under `/System/Libraries`. The applications selector accepts `expansion`, `filesystem` and `dos`. Selecting DOS also selects its registry. The worker verifies the registry before proceeding with DOS. The filesystem selector still chooses individual drivers under `/System/Libraries/Filesystems`.

The 48 filesystem modules cover 55 named disk formats. [SysV.so](https://github.com/Infiltrator-Projects/Filesystem-SysV-R4) implements eight related layouts with 32 format selectors. One installation of `filesystem-sysv` covers that family. Swap0 and Swap1 are page stores and cannot hold boot files.

| Format | Selection | Installed module |
|---|---|---|
| Swap0 bitmap | `swap0` | `Swap 0.so` |
| Swap1 header | `swap` | `Swap 1.so` |
| XFS version 4 | `xfs4` | `XFS 4.so` |
| XFS version 5 | `xfs` | `XFS 5.so` |

Existing Swap1 and XFS5 selections retain their package identifiers. For installations with legacy media, include `swap0` and `xfs4` in the selection. All four are included by default.

MINIX1, MINIX2 and MINIX3 have separate packages and modules. The default selection includes all three. The filesystem selection `INFILTRATOROS_SELECTED_FILESYSTEMS=minix1,minix2` requests MINIX1 and MINIX2 together. Each provider advertises its own filesystem capabilities. Installing a module alone cannot establish interoperability with its original operating system.

The worker verifies each downloaded installer, then checks the name, architecture and release of the resulting local package. It preserves existing `+native1` or `+nativepgoN` suffixes and adds `+native1` to plain versions produced locally. This also applies to the VMFS6 runtime. Portable packages in APT keep the plain release number. The worker checks the exact installed version and the required package-owned file. A version marker alone cannot prove which compiler flags were used or which filesystem operations work.

InfiltratorOS keeps only a local component inventory. Each selected worker resolves its repository's current published native RUN directly from GitHub, verifies the published SHA-256, and invokes it. No central release cache, API credentials or hard-coded release versions are used. Matching native versions may be skipped if their amd64 architecture and required package-owned resource match. Failed components are reported independently.

## Current system layout

- `/Programs` is the native location of user-launchable applications.
- [The native layout](docs/FILESYSTEM.md) groups helpers under `/System/Commands/<owner>` and libraries under `/System/Libraries/<family>`. The 127 providers share this structure with the four interface libraries. Package identifiers remain independent of filenames.
- Each kernel version has its own directory under `/System/Kernel`. Firmware is shared. Manuals are grouped by family in `/System/Resources/Manuals`.
- Launch **Image Viewer** from the Graphics menu. The full installation includes the four desktop libraries as independent jobs. Image formats remain independent. Choose **File → Open** and select a file supported by one of your installed providers.
- `/System/Resources/Fonts` contains the 23 MB Corpo/Daimler fonts supplied by the DEB. The installer retrieves 1,233 shared icons from [one GitHub archive](assets/icons/README.md) and groups them by purpose under `/System/Resources/Icons`.
- `/Temporary` is public scratch space. **All local users can read, edit and delete files here.** The upgrade applies sharing to existing regular files and folders and sets default permissions for new entries on filesystems with POSIX ACL support. It skips symlinks, nested mounts, special files and files with multiple hard links.
- The installer moves previous recovery records into private storage under `/System/Installation/Recovery/legacy.*`. It creates the current run under `/System/Installation/Work` so changing public scratch contents cannot change the installer's executable files or recovery instructions.

## How the upgrade runs

The installer uses four temporary programs. The launcher opens one progress window, the dispatcher supervises the installation, and a shared native worker handles the selected components. On a headless machine the dispatcher performs the same checks without opening a window.

1. **Resources** — Before unpacking, the installer verifies and installs the five fonts needed to draw the window. It can roll back those changes if unpacking fails. Debian then unpacks the remaining 18 fonts. The installer registers the fonts and checks the icon inventory. If any icons are missing or damaged, it downloads one archive pinned to a Git revision, verifies it and repairs just those files. A complete verified collection needs no download. The temporary archive is removed.
2. **Boot** — The installer configures Plymouth and updates GRUB where available. It can reuse a successful setup when the tracked configuration, kernel files and generated images still match. After selection, BOOT runs its independent EFI installation or verifies that it is current.
3. **Components** — Each job resolves and verifies its own published RUN. The [native build queue](packaging/native-build-queue.h) admits work using available CPU, memory, storage and I/O capacity. Builds can overlap. Package installations run serially. Changes to shared build dependencies wait for exclusive access. One failed component leaves independent jobs free to finish.
4. **Verification** — The dispatcher waits for every worker and checks each selected job. The window separates ready, running, queued and failed counts. It displays 100% only after the supervisor records success.

**Debian configuration starts the background installation.** Its final result is recorded in `/System/Installation/Records/last-provision.status`. Successful runs archive the logs at `/System/Installation/Logs/last-provision-logs.tar.gz` before removing the temporary build directory. If archiving fails, the original logs remain available. Five recent fully supervised failed runs are retained alongside any unresolved or legacy stages.

The stock Cinnamon Calendar panel applet is changed only through reversible per-user integration, not by removing Cinnamon. Files remains alongside Nemo and does not replace the system default file manager. System Monitor and Calculator have their own post-verification replacement policies.

See the [native filesystem hierarchy](docs/FILESYSTEM.md), [implementation architecture](docs/ARCHITECTURE.md) and [installation qualification](docs/VALIDATION.md) for the precise boundaries.

## Build and verification

On a supported Linux build host, obtain this repository with its pinned first-party Common submodule (`git clone --recurse-submodules`, or `git submodule update --init` after an existing clone). The build uses C and C++17, GTK 3, Pango, Fontconfig, libcurl, JSON-C, OpenSSL and Debian packaging tools. Run the checks and assemble the package with the following commands.

```sh
sh tests/check.sh
sh scripts/build-deb.sh
```

The resulting package is under `dist/`. For local installation without an APT sandbox warning, use:

```sh
sh scripts/install-local-deb.sh "dist/infiltratoros_$(cat VERSION)_amd64.deb"
```

The helper stages a readable package without changing APT sandbox security or hiding real package-manager warnings. Fault-injection tests print a concise pass result; their full diagnostics are printed on failure or when `INFILTRATOROS_TEST_VERBOSE=1` is set.

GitHub Actions builds the DEB once and tests that package before publishing it with its SHA-256 manifest. The disposable live provider test runs separately. See [validation](docs/VALIDATION.md) for the scope of each test.

## Product direction and limits

[Boot](https://github.com/Infiltrator-Projects/Boot) owns OS boot selection; [Filesystems](https://github.com/Infiltrator-Projects/Filesystems) owns shared filesystem capability management; **Setup** is the reserved name for the future graphical OS installer; [InfiltratorFS](https://github.com/Infiltrator-Projects/InfiltratorFS) names a distinct filesystem format.

The [target filesystem execution contract](docs/FILESYSTEM_SO_RUNTIME_CONTRACT.md) is **one trusted format implementation per filesystem**, consumed by BOOT, the kernel and applications through properly qualified generic adapters. The present `.so` packages do not make unmodified Linux kernels or UEFI firmware load those modules directly. Separately qualified `.ko` and `.efi` adapters are transitional; the unified kernel/firmware bridge and bootable-root qualification remain unfinished.

Routine installation, management and recovery are intended to have complete graphical workflows; the current transitional product does not yet meet that final goal.

## Documentation

[Documentation index](docs/README.md) · [Engineering philosophy](docs/PHILOSOPHY.md) · [Product-family contract](docs/PRODUCT-FAMILY.md) · [Architecture](docs/ARCHITECTURE.md) · [Validation](docs/VALIDATION.md) · [Changelog](CHANGELOG.md)

Historical version-specific implementation notes belong in the changelog and immutable Git history, not in this current-state overview.

InfiltratorOS's original source is licensed GPL-3.0-or-later; see [LICENSE](LICENSE). Third-party assets retain their own terms.
