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
| Applications | Five independent installers: [System Monitor](https://github.com/Infiltrator-Projects/System-Monitor), [Calculator](https://github.com/Infiltrator-Projects/Calculator), [Calendar](https://github.com/Infiltrator-Projects/Calendar), [Files](https://github.com/Infiltrator-Projects/Files) and [Defragmenter](https://github.com/Infiltrator-Projects/Defragmenter) |
| Time capabilities | 31 independently released calendars and 23 clocks, specified by [the temporal catalogue](packaging/temporal-resources.json) |
| Filesystems | Five established providers (FAT12, FAT16, FAT32, OFS and exFAT) plus 37 additional runtime providers and 2 documentation-only components, specified by [the filesystem catalogues](packaging/filesystem-resources.json) and [additional catalogue](packaging/filesystem-additional.json) |

The established installation jobs consist of five applications, 54 temporal providers, five filesystem providers and BOOT. The 39 additional filesystem-project installers include 2 documentation-only components. Each uses its own published native RUN; documentation-only packages install their reference PDF and no shared object. The full selection contains 104 components, including 42 filesystem runtime providers. Unsupported operations are determined by the installed Common V2 implementation, not by the number of documentation packages. BOOT is invoked as its own native installer; InfiltratorOS does not stage Common V2 `.so` files into the EFI System Partition or add a second firmware-registration step. BOOT's stable-release designation does not establish physical hardware boot qualification.

InfiltratorOS verifies each downloaded native installer before execution. The worker checks the built DEB package identity and architecture, and checks the installed package against the exact built version and required package-owned resource. Native filesystem provider packages own the hosted `.so` and illustrated PDF. Separate transitional kernel or firmware adapters are not installed by the OS filesystem package pathway. Current installed releases may be reused; this is not independent proof of native compilation, source revision, module integrity or Common V2 functionality. Installation success is not evidence of filesystem operation or physical firmware qualification.

InfiltratorOS keeps only a local component inventory. Each selected worker resolves its repository's current published native RUN directly from GitHub, verifies the published SHA-256, and invokes it. No central release cache, API credentials or hard-coded release versions are used. Current installed versions may be skipped if their amd64 architecture and required package-owned resource match. Failed components are reported independently.

## Current system layout

- `/Programs` is the native location of user-launchable applications.
- `/System/Commands` contains operating-system command helpers; `/System/Filesystems` is the canonical location for separately installed filesystem `.so` modules.
- InfiltratorOS does not create a filesystem-specific kernel-module directory. Older independent provider packages may still create `/System/Kernel/Filesystems` until they are updated. See the [filesystem build outputs](docs/FILESYSTEM.md#filesystem-build-outputs).
- `/System/Resources/Calendars` and `/System/Resources/Clocks` contain independent temporal providers.
- `/System/Resources/Fonts` contains 23 verified MB Corpo/Daimler fonts; `/System/Resources/Icons` contains 1,233 verified named icons. InfiltratorOS owns these shared files, which are placed directly in the native directories without permanent `Seed` folders or duplicate installed archives.
- `/Temporary` is public scratch space. **All local users can read, edit and delete files here.** The upgrade applies sharing to existing regular files and folders and sets default permissions for new entries on filesystems with POSIX ACL support. It skips symlinks, nested mounts, special files and files with multiple hard links.
- The installer moves previous recovery records into private storage under `/System/Installation/legacy.*`. It creates the current run under `/System/Installation` so changing public scratch contents cannot change the installer's executable files or recovery instructions.

## How the upgrade runs

The installer uses four temporary programs. The launcher opens one progress window, the dispatcher supervises the installation, and a shared native worker handles the selected components. On a headless machine the dispatcher performs the same checks without opening a window.

1. **Resources** — Before unpacking, the installer verifies and installs the five fonts needed to draw the window. It can roll back those changes if unpacking fails. Debian then unpacks the remaining 18 fonts and 1,233 icons. The installer registers the fonts, verifies the icon files and preserves modified legacy icons.
2. **Boot** — The installer configures Plymouth and updates GRUB where available. It can reuse a successful setup when the tracked configuration, kernel files and generated images still match. After selection, BOOT runs its independent EFI installation or verifies that it is current.
3. **Components** — Each job resolves and verifies its own published RUN. The [native build queue](packaging/native-build-queue.h) admits work using available CPU, memory, storage and I/O capacity. Builds can overlap. Package installations run serially. Changes to shared build dependencies wait for exclusive access. One failed component leaves independent jobs free to finish.
4. **Verification** — The dispatcher waits for every worker and checks each selected job. The window separates ready, running, queued and failed counts. It displays 100% only after the supervisor records success.

**Debian configuration starts the background installation.** Its final result is recorded in `/System/Installation/last-provision.status`. Successful runs archive the logs at `/System/Installation/Logs/last-provision-logs.tar.gz` before removing the temporary build directory. If archiving fails, the original logs remain available. Five recent fully supervised failed runs are retained alongside any unresolved or legacy stages.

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
