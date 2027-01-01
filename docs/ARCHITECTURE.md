# InfiltratorOS architecture

This document describes **current implementation and ownership boundaries**. The [filesystem runtime contract](FILESYSTEM_SO_RUNTIME_CONTRACT.md) describes the separate, unfinished target of using one canonical filesystem engine from BOOT, the kernel and applications.

## Package and resource ownership

`VERSION` supplies package identity. `scripts/build-deb.sh` validates the target host, approved artwork and package membership, and builds a deterministic amd64 Debian package. The approved Plymouth theme is installed and selected through the package's maintainer scripts. Both Ubuntu-derived and Debian systems use Plymouth's `default.plymouth` registration and selection through `update-alternatives`. Configuration requires successful theme selection and an initramfs rebuild. GRUB is a host integration and runs only if both its defaults file and updater are present. On those hosts regeneration runs on retry even if a previous attempt already saved the settings. Native BOOT owns boot selection independently.

The InfiltratorOS package creates the native [filesystem skeleton](FILESYSTEM.md), installs 23 verified TTFs in `/System/Resources/Fonts` and places two checksum inventories in `/System/Installation/Checksums`. The DEB supplies an empty `/System/Resources/Icons` directory. During configuration, `Ensure Native Icons` reuses a complete verified catalogue or downloads one compressed archive from a fixed Git commit. It checks the archive digest before extraction, checks all 1,233 files in a private staging directory and replaces only missing or damaged entries. Setup removes its staging directory on success or failure. Removing InfiltratorOS cleans up only unchanged catalogue files.

Independent application, calendar, clock and filesystem Debian packages own their own executables or modules. Uninstalling one consumer must not delete shared system resources.

## Provisioning and release acquisition

The root `debian/preinst` embeds a separately SHA-256-sealed early GTK bootstrap containing its launcher, progress executable and exactly five required font sources. Preinst installs the five faces atomically into the canonical `/System/Resources/Fonts` directory, verifies their bytes, removes the extracted sources and starts the GUI from that same directory. A root-private rollback journal protects changed or newly created fonts until dpkg successfully unpacks the full package-owned payload. The unprivileged desktop GUI acknowledges its first drawn frame before Debian unpacks the remaining fonts and setup checks the icon catalogue. The bounded handshake cannot block a headless installation indefinitely. The same stage is adopted by postinst; aborted unpack is reported by postrm. The root `debian/postinst` embeds a SHA-256-sealed, installation-only runtime. It unpacks that runtime under `/System/Installation/Work/native-worker.*` and verifies four temporary executables.

| Program | Responsibility |
| --- | --- |
| `start-native-install` | Launch the unprivileged desktop window and wait for its first frame during early startup. |
| `native-install-progress` | Show resources, boot, component installation and verification in one window. |
| `orchestrate-native-install` | Publish the selection atomically, supervise BOOT and the build queue, and verify terminal records. |
| `native-component-worker` | Resolve the inventory, install a single component or run the shared queue. |

The worker combines the application registry with `temporal-resources.json`, `filesystem-resources.json`, `filesystem-additional.json` and `datatype-resources.json`. The offline `--catalogue` command enumerates the entire inventory. The offline `--plan` command applies the following comma-separated selections. An unset selection includes that group. An empty value omits the group. Unknown names stop dispatch before installation.

| Selection | Identity |
| --- | --- |
| `INFILTRATOROS_SELECTED_APPLICATIONS` | Application or library name such as `files`, `file-requester` or `image-viewer` |
| `INFILTRATOROS_SELECTED_TEMPORAL` | Provider name such as `clock-binary` |
| `INFILTRATOROS_SELECTED_FILESYSTEMS` | Filesystem ID such as `ofs` |
| `INFILTRATOROS_SELECTED_DATATYPES` | Full provider name such as `image-jpeg` or `archive-zip` |

BOOT remains mandatory. The dispatcher writes one `selected.list`, invokes `--component boot` and runs `--queue` for the remaining selection. An ordinary `--component` invocation uses the same build, installation, verification and recovery code as a queued job.

Each admitted job resolves the native RUN directly from its own GitHub repository's latest stable release. The official asset digest is verified before execution; source tags are resolved to their commits for provider build verification. The local inventory lists components, not release versions. No external catalogue or common release preflight exists. Release discovery begins only when the scheduler admits that individual job; lookup, download and compilation occupy the same reservation. The worker batches each job's package checks in one dpkg-query request. Ambiguous multiarch results use individual lookups. Dependency transactions require exclusive access to protect active builds.

The default selection runs 135 jobs across six applications, FileRequester, BOOT, 54 temporal providers, 48 filesystem providers and 25 file providers. The worker selects MINIX1, MINIX2 and MINIX3 independently. The early GTK window starts during preinst using five verified fonts before the complete resource payload is unpacked. The window and final monitor share the same manifest and status parsers. Jobs keep separate statuses and logs in the run stage. Headless installations still run the same workers.

A provision lock prevents concurrent OS batches. After the synchronous Debian bootstrap returns, the background dispatcher supervises and reaps each worker, records missing terminal states or abnormal exits, and runs BOOT's clean independent EFI deployment after component selection but before starting the component queue. The smart queue admits builds across FileRequester, six applications and qualified providers without a fixed job-count ceiling, using CPU affinity, cgroup memory/CPU budgets, available memory and I/O pressure. It reassesses admission after each launch and completion; a resource-starved host waits for recovery and fails explicitly if resources remain unavailable. Native DEB transactions use APT lock waiting and prohibit removals. The dispatcher verifies that the manifest still matches the selected jobs and checks their terminal records. The monitor publishes `complete` or `failed` atomically after dispatcher exit. An unexpected exit preserves the entire stage. This design does not claim recovery from an uninterruptible kernel I/O stall or the supervisor itself being killed.

After successful host boot configuration, the installer records a digest under `/System/Installation/boot-config.sha256`. It checks the selected theme, configuration, GRUB inputs and output when present, initramfs hooks, and metadata for installed kernels and their generated images. Missing evidence, a changed input or a failed prior attempt triggers the full configuration path. This shortcut never skips the independent BOOT check.

## Native component and filesystem verification

The source-first requirement is specified in [Engineering philosophy](PHILOSOPHY.md#source-first-hardware-native-execution). Each independent component repository owns its compilation, PGO training where supported, ABI and package layout. Build-only RUNs execute in a private Linux mount namespace with read-only host mounts, writable per-job scratch and private temporary paths including `/Temporary`, `/tmp` and `/var/tmp`. The `/System/Installation` tree stays read-only apart from the job’s own scratch directory. A failure to establish isolation stops the build. The OS verifies staged payload identity and native provider metadata before APT, then installed-state contracts; it does not duplicate a component's compiler implementation. Generic package installation and verified locally compiled installation are different states.

Calendar and clock modules must have their expected `.so`, single illustrated PDF and Debian package metadata attesting to source revision, build profile, LTO/PGO, module hash and exact identity. A provider package installs one PDF. Pre-existing unowned documents are preserved because their names and dpkg ownership alone cannot establish that an obsolete installer created them; destructive cleanup requires independently verified provenance.

Filesystem providers install independent `.so` modules under `/System/Libraries/Filesystems` and the illustrated PDF under `/System/Resources/Manuals/Filesystems/<provider>.pdf`. Fresh filesystem packages follow the worker's staged verification and exact installed package identity checks. Every runtime filesystem shared object must define the Common V2 entry point in its dynamic symbol table. InfiltratorOS downloads and validates BOOT's native `.run`, then delegates both EFI file installation and firmware registration to BOOT. The OS worker uses BOOT's embedded SBAT version for the current-release shortcut and trusts the independent RUN's exit status for a fresh deployment; it does not independently qualify EFI inventory, NVRAM order or Secure Boot trust. It never stages filesystem `.so` files through an independent OS-owned EFI installer. Application operation capabilities and Linux root-filesystem support require their own qualification.

An installed current package may be reused when its release/version, amd64 architecture and expected package-owned resource match. This fast path is not fresh source, optimisation, integrity or operational qualification. Missing or nonmatching packages take the checksum-checked native build path. Current provider verification relies on Debian source/build metadata and does not require obsolete persistent `BUILD-INFO` documents for calendar, clock and filesystem two-file packages. Other products retain their own independent build-record rules.

## Application policy

System Monitor, Calculator, Calendar, Files, Defragmenter and Image Viewer are installed using independently published product-owned native installers. Calendar installs its `+nativepgo` Debian build through its local-folder installer. The worker verifies its applet, native library, typelib, PDF and PGO build record. The per-user Cinnamon login hook can migrate the panel after Calendar is installed. Only verified replacements may remove competing distribution applications where that product permits it. System Monitor and Calculator verify the exact installed native Debian release before removing competing distribution packages. A plain installed version triggers the project's own RUN. For a locally built DEB with that same plain release, the worker adds `+native1` in the control archive and reuses the original compressed data archive. It preserves existing `+native1` and `+nativepgoN` versions. Unexpected versions fail before installation. The portable InfiltratorOS package and BOOT's separate EFI transaction are outside this step. Files verifies its exact selected native package version without replacing Nemo. **Files is additive**: it must not purge Nemo or change the system's default file manager. Calculator's worker checks its exact Debian version, `/Programs/Calculator`, one PDF manual, menu/icon/AppStream integration, PATH bridge and verified shared fonts rather than an obsolete persistent `BUILD-INFO` file. Files still requires its product-specific native PGO build evidence.

Image Viewer adds `file-requester` to the plan once, including on a direct component install. Selecting the library alone leaves the viewer unselected. Neither selection requests any image formats. It resolves `file-requester-<version>-native-installer.run` from the FileRequester release, verifies its SHA-256, builds with the assigned CPU slots and installs `infiltrator-file-requester`. The package must own a readable, nonempty regular file at `/System/Libraries/FileRequester.so`.

Image Viewer runs from `/Programs/Image Viewer`. The worker checks that the native package owns the executable and its desktop entry before skipping an existing installation. The viewer discovers Image v1 modules in `/System/Libraries/Images`. Application and provider selections remain independent.

Defragmenter's CMake install rules and native Debian package builder place its private operation engine, mapper and privileged helper under `/System/Commands/Defragmenter`. InfiltratorOS verifies those same paths, plus the two user launchables `/Programs/Defragmenter` and `/Programs/Defragmenter Test Media`. The Defragmenter package deliberately rejects `/System/Libraries/Filesystems/Defragmenter` because private executables are not separately distributed format `.so` drivers. Its source build is not yet asserted to have trained two-pass PGO.

The GTK progress UI consumes Libraries/Common's host-following Day/Night semantic palette, typography identity and metrics through a pinned first-party source gitlink. Package assembly verifies its full 23-font manifest. Configuration fails if Fontconfig cannot register the fonts. The UI uses Pango to check the actual file selected for each required role and weight, including the condensed family alias.

## Native namespace and desktop integration

`/Programs` is the single native executable namespace for user applications. `/System` holds operating-system capabilities, `/System/Commands` holds command helpers, and the login path prioritises `/System/Commands:/Programs` without creating duplicate `/usr/bin` application wrappers.

Cinnamon login integration may assign native executable icons in the user's GVfs metadata and migrate the Calendar applet reversibly. It must preserve users' explicit icon choices, existing panel location and default file-manager policy. The source of truth for directories is [FILESYSTEM.md](FILESYSTEM.md), not historical package-version notes.

## Release and failure boundaries

The publication workflow builds once, runs the native tests, checks the packaged files and GTK window, and publishes the DEB and checksum manifest for the current main commit. Existing published releases are retained. The live provider test runs separately. Physical-machine, filesystem crash-recovery, native BOOT and Linux kernel VFS qualification require separate testing.

The current system remains an integration layer on Debian/Linux Mint. `/System/Kernel/Filesystems` may remain on older installations; the current OS provider path does not populate it. Linux's active module, firmware and initramfs paths remain distribution-owned. See [VALIDATION.md](VALIDATION.md) for explicit remaining evidence gates.

Recovery: an abandoned early font journal is recovered before another preinst mutates canonical fonts. A new provision-lock owner can mark a previously running supervisor stage failed without deleting its logs or claiming that arbitrary escaped processes were terminated. The GUI can detect a free provision lock after supervisor launch. Selection precedes publication verification. Unavailable selected releases fail only their own job. Firmware DB/DBX/MOK trust, deployed boot order and physical boot require separate BOOT and hardware qualification; OS provisioning success is not proof of those properties.

Before an existing native Debian package is replaced, the installer creates and verifies a temporary recovery DEB using `dpkg-repack`. If the replacement transaction or installed-state verification fails, it attempts to reinstall and verify the previous package, retaining the recovery archive if restoration fails. It never claims a whole-system rollback, reverses BOOT, or deletes unrelated packages. External package-manager changes and arbitrary maintainer-script side effects remain outside this recovery guarantee.

### Native worker boundaries



The native worker is one structured C++ source file, `packaging/native-component-worker.cpp`, with ordered sections for release verification, Common V2 validation, firmware checks, package transactions, resource admission, dependency preparation and installation dispatch. Standalone and batch installation use the same lifecycle. BOOT alone performs a direct independent RUN handoff. Staged and installed provider verification share the same metadata and resource contracts. No filesystem implementation is embedded in the worker.
