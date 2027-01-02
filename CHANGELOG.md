## 1.0.193 — Storage libraries

- Install Expansion.so, Filesystem.so and DOS.so in /System/Libraries alongside the 48 independently packaged filesystem providers in Filesystems/.
- Include the registry when DOS is selected and verify it before starting DOS. Keep unrelated builds running if the registry fails.
- Verify all 141 entries in the default plan, including BOOT.

## 1.0.192 — Native filesystem layout

- Discover all 127 providers and four interface libraries under /System/Libraries, grouped by purpose.
- Use the desktop names for launchers and group command helpers by owner.
- Group 23 font faces by family and 1,233 icons by purpose. Keep verified inventories in /System/Installation/Checksums.
- Separate active installation work, records, locks, logs and recovery data. Locate the module loader for each running kernel version.

## 1.0.190 — File provider package names

- Match the package name to the module name for all 25 image, video, audio, archive and document providers. For example, package `image-jpeg` owns `Images/image-jpeg.so`.
- Keep the existing directories and installation choices. Check each provider against its package name, file path and native exports.

## 1.0.189 — File provider names

- Use the same names as all 25 provider projects. For example, the JPEG module is `Images/image-jpeg.so` and the H.264 module is `Video/video-h264.so` under `/System/Resources/DataTypes`.
- Check that each package owns its renamed module. The seven image providers support real pictures. The other 18 providers still accept test records only.

## 1.0.188 — Download shared icons during installation

- Fetch the 1,233 shared icons from a single versioned GitHub archive during setup. The DEB carries the checksum inventory and leaves the icon directory empty.
- Verify the archive and every image before installation. Reuse valid icons on later runs, restore missing or damaged files, and discard the temporary download.
- Preserve custom artwork on removal and keep the existing font installation sequence.

## 1.0.186 — Graphics

- Install graphics.so from the Graphics project as an independent desktop library in /System/Libraries. The full plan contains 138 entries.

## 1.0.185 — ASL repository

- Build asl.so from the independent ASL project in the standard system installation.

## 1.0.184 — Independent desktop libraries

- Install intuition.so, gadtools.so and asl.so under /System/Libraries from their own native installers.
- Build Image Viewer separately. Its installer does not select or download other components.
- The full plan now includes 137 independent jobs.

## 1.0.183 — Include GIF and TIFF in the default installation

- Add GIF and TIFF to the existing Images directory through their own native installers. The default plan has 25 file providers and 135 jobs.
- Keep Image Viewer and individual formats independently selectable.
- Verify the seven installed image modules, pictures and FileRequester thumbnails in the native integration test.

## 1.0.182 — Install BMP and AVIF with the default image providers

- Build BMP and AVIF through their own verified native `.run` installers. The default plan now includes 23 file providers and 133 jobs in total.
- Keep both formats independently selectable. Choosing Image Viewer alone still selects FileRequester without choosing any image formats.
- Check the installed BMP and AVIF modules, displayed images and FileRequester thumbnails in the native integration test.

## 1.0.181 — Include FileRequester in custom Image Viewer installations

- Selecting only Image Viewer also schedules FileRequester through its own verified native installer. A full installation still runs each selected job once.
- Keep image formats independent. Selecting an image format leaves Image Viewer and FileRequester out of a provider-only installation.

## 1.0.180 — Build FileRequester independently

- Include FileRequester in the default selection using its own verified native `.run` installer. The full plan now has 131 jobs.
- Check that `infiltrator-file-requester` owns `/System/Libraries/FileRequester.so`. A portable copy is rebuilt locally and a current native copy is reused.
- Test selection, installation without Image Viewer, the shared entry point and a repeat run with both components selected.

## 1.0.179 — Install Image Viewer by default

- Build Image Viewer from its latest stable native installer. Verify the executable at `/Programs/image-viewer` and its applications menu entry on installation and upgrade.
- Keep all 21 file providers in the default selection. Use **Open** in Image Viewer to view a JPEG, PNG or supported static SVG through the installed image modules.
- Check the displayed pixels in all three formats and verify that repeat installations skip current packages.

## 1.0.178 — Install all 21 file providers by default

- Download each provider’s latest stable native installer, verify the published digest and build its package locally.
- Install the package through the existing queue and confirm ownership of the module under `/System/Resources/DataTypes`.
- Include the file providers in progress reporting and skip current native packages whose modules are already present. These samples recognise synthetic test records only.

## 1.0.177 — Create the five file provider directories

- Create Images, Video, Audio, Archives and Documents under `/System/Resources/DataTypes` on installation and upgrade.
- Check the exact directory list, ownership and permissions in the built package. The independent providers supply their own modules.

## 1.0.175 — Keep GTK development dependencies out of Calendar builds

- Build the native Calendar About window with Cinnamon's GTK 3 runtime. This avoids pulling ICU development tools through the GTK development package.
- Keep Node and GJS test runners out of native Calendar builds.
- Exercise the current installer worker for Calendar, calendar modules and clocks. Check the installed binaries and dependency declarations.

## 1.0.174 — Remove the remaining ICU checks from native installation

- Stop requesting ICU development files when building the Calendar application and the 23 clocks.
- Check the installer’s build requirements for Calendar and all 54 calendar and clock providers.

## 1.0.173 — Build calendar modules without ICU

- Remove the installer’s blanket ICU development package and compiler checks for all 31 calendar modules.
- Keep the separate desktop application and clock build requirements independent of calendar module selection.

## 1.0.172 — Remove the direct util-linux requirement

- Use a private native helper to lock the same installer descriptors during setup, deferred upgrades and removal.
- Read the active mount table to identify separate boot volumes and EFI partitions.
- Stop requesting util-linux when preparing Defragmenter and the three MINIX builds.

## 1.0.171 — Select all 48 filesystem providers

- Add the Swap0 bitmap and classic XFS4 packages. Retain the deployed package names for Swap1 and XFS5.
- Select 108 components for a complete installation. Keep the eight System V family layouts under one provider.
- Check the four package identities, mixed selections, progress totals and installed modules on 512-byte and 4096-byte hosts.

## 1.0.170 — Install all 46 filesystem providers

- Add separate MINIX1 and MINIX2 native installers alongside MINIX3. The full installation now selects 106 components.
- Check the packaged selection and progress counts, individual filesystem choices and mixed MINIX selections.
- Install all 46 filesystem providers on a disposable GitHub runner. Check package ownership, Common V2 identities, standalone linkage and repeat installation.
- Check binary file contents after remounting MINIX1, MINIX2 and MINIX3 images with 512-byte and 4096-byte sectors.

## 1.0.169 — Check standalone filesystem installations

- Remove the obsolete host NTFS shared library check. The NTFS provider builds its helpers from pinned source.
- Install and retry NTFS and Btrfs through the live worker alongside OFS, EFS and VMFS6. Check all five installed drivers for unresolved imports, shared dependencies and embedded drivers.

## 1.0.168 — Build standalone Btrfs on the upgrade path

- Use the native Btrfs provider with built-in zlib, LZO and Zstandard support. Request only the build tools needed by its source installer.
- Exercise Btrfs through the real queue, check the installed shared object for imports and embedded drivers, and verify repeat installation skips the current package.

## 1.0.167 — Use checked provider metadata

- Remove the JSON command and PDF generator from automatic calendar and clock build prerequisites. Use the provider releases with validated build metadata and prebuilt guides.
- Check the planned prerequisites for all 98 filesystem, calendar and clock providers. Existing system packages are left in place.

## 1.0.166 — Require the VMFS6 provider

- Require the VMFS6 shared object and native compiler dependencies for the 44th filesystem. A PDF alone cannot satisfy the installation check.
- Preserve the separate portable and native release identifiers. Test file operations and temporal results against packaged binaries.

## 1.0.165 — Distinguish local builds from portable packages

- Run each selected project's verified native installer when the same release is installed with a plain version. Reuse matching native packages that still own their required files.
- Add `+native1` to plain versions produced by local installers. Preserve existing native and PGO versions, the compressed payload and the separate BOOT installation.
- Require the Bcachefs recognition module. VMFS6 currently ships its manual only.

## 1.0.164 — Handle first installs and separate boot partitions

- Treat a Debian package name referenced only by another package as a first install. Continue to check existing packages and preserve rollback archives.
- On systems with a separate `/boot` partition, give BOOT the root filesystem UUID next to the kernel. Preserve existing administrator options and the current root subvolume setting.
- Add regression tests using a real Debian package database and separate boot directory fixtures.

## 1.0.163 — Separate shared temporary files from installer state

- **All local users can read, modify and delete data under `/Temporary`.** Setup opens existing directories, ordinary files and executable files, and enables inherited sharing on filesystems with POSIX ACL support. Keep private data elsewhere.
- Preserve older installer recovery data separately under `/System/Installation/legacy.*`. Skip symbolic links, multiply linked files, special entries and nested mounts during permission changes.
- Keep running workers, locks, status and package recovery outside the public tree. Clean up executable files after the supervisor finishes. The result is in `/System/Installation/last-provision.status`.
- Test upgrades with a user-owned temporary directory and verify shared access from a second local account.

## 1.0.162 — Preserve user-owned installation directories on upgrade

- When a desktop user owns `/Temporary/InfiltratorOS`, move the directory intact into a private holding directory and create a clean, root-owned installation directory. Print the saved location in the package log.
- Refuse to move an active installation or a mount point. Continue to reject symlinks and writable-by-others privileged state. Never run recovery instructions from the user-owned directory.
- Exercise the UID 1000 upgrade case, existing locks, preserved files and repeated configuration on the disposable build machine.

## 1.0.161 — Simplify the native installer

- Replace 25 temporary executables with four. One inventory covers all 104 components, including all 44 filesystem selections. BOOT still runs before parallel builds and serial package installation.
- Show resources, boot, components and verification in one window. Keep failures separate from ready jobs and show 100% only after verified success. Headless installations use the same checks.
- Batch dependency queries per component and reuse unchanged host boot configuration. Missing images, changed settings and interrupted configuration trigger a fresh boot setup.
- Give each native build a private `/Temporary` so installers such as OFS can create scratch files while the host and other jobs remain protected.
- Check for missing, unsafe and corrupt packaged icons on fresh installations. Exercise font registration, recovery, Debian rollback, package layout and GTK progress before publication.
- Run OFS and Binary Clock integration on a disposable hosted VM and verify that a second invocation recognises installed versions.

## 1.0.159 — Allow users to clear completed installation logs

- Keep completed diagnostic archives in `/Temporary/InfiltratorOS/Logs`, with shared deletion permissions; migrate the previous archive without discarding it.
- Preserve protected active installation state and coordination locks. Publish archives atomically from the protected workspace without trusting user-writable files.

## 1.0.158 — Dispose of completed installation workspaces safely

- Keep temporary files in the individual installation workspace and archive only logs and status records before deleting completed work.
- Preserve diagnostic data if archiving fails; retain failed or unresolved recovery workspaces and stable coordination locks.
- No new test harnesses or provider changes.

## 1.0.157 — Restore shared native temporary storage permissions

- Ship `/Temporary` as root:root mode `1777` and correct legacy `0755` permissions on install and upgrade.
- Preserve existing protected installation files and reject symbolic links, foreign ownership and writable privileged staging directories.
- No recursive permission changes, additional test harnesses or filesystem provider changes.

## 1.0.156 — Decouple release discovery from compiler admission

- Resolve installed and published versions in a bounded independent discovery lane, even while host I/O pressure prevents compilation. Already-current packages require no CPU, RAM or storage reservation for a compiler.
- Keep the independent native build and serial package installation pipeline, including existing resource safeguards and BOOT ownership.
- Report blocked admission and fail the build-required backlog after one bounded resource wait, rather than waiting a minute for each component.
- Update scheduler regression assertions and verify the current-version shortcut never samples compiler resources. Existing package version identity policy is unchanged.

## 1.0.155 — Repair renamed filesystem catalogue enumeration

- Preserve the stable local job, package and native RUN identities for the renamed XFS5, Swap1, FOS and System V Release 4 repositories while retaining their canonical GitHub release paths.
- Retain strict provider identity validation, add precise catalogue-entry failure diagnostics and negative regression cases.
- Execute all three catalogue enumeration commands using the actual embedded workers during package assembly so a broken inventory cannot be published. No network or component installation is involved in this check.
- No changes to the component selection, scheduler, BOOT deployment or host kernel policy.

## 1.0.154 — Restore upgrader-only scope

- Remove the independent disk-root experiment, its development image builder, dedicated tests and QEMU qualification workflow.
- Retain the existing Linux Mint/Debian upgrader implementation, component inventory, release pipeline and separate BOOT/kernel project ownership unchanged.
- Clarify the current repository scope; preserve the long-term roadmap without the deleted trial reference.

## 1.0.153 — Reconcile renamed filesystem release identities

- Use canonical repository paths for XFS5, Swap1, FOS, System V Release 4 and MINIX3. The strict latest-release redirect and asset checks cannot resolve old repository paths reliably.
- Preserve the published XFS, Swap, FOSFAT and SYSV package/module identities. Select the separately released MINIX3 identity and preserve its build prerequisites; do not delete the previously installed combined MINIX package automatically.
- Add native release-path and package/module identity regressions using the observed release names. Keep the 104-job selection and existing publication policy; new variant projects require separate integration evidence.

## 1.0.152 — Harden current-package identity and resume independent OS integration

- Require amd64 architecture for the current-package shortcut, retaining the existing version and package-owned resource checks; cover wrong and missing architecture in regression cases.
- Check shell syntax independently for every staged maintainer script and each script in the explicit regression harness.
- Reconcile package metadata and architecture/validation documentation with the actual 104-job catalogue, delegated BOOT deployment and build-once publication workflow.
- Add the independent OS integration roadmap. No changes to scheduler, filesystem modules, BOOT, kernel or release prerequisites.

## 1.0.151 — Verify native package installation identity

- Require the installed package to match the exact built DEB version and amd64 architecture before reporting success; require its registered runtime or documentation resource to exist and be package-owned.
- Retain current-version skips only when the expected package-owned resource is present. Existing package recovery applies to post-install verification failures.
- Add exact identity regression cases; no changes to BOOT, scheduling, filesystem implementations or release prerequisites.

## 1.0.150 — Integrate published NILFS2 runtime

- Promote independently qualified NILFS2 v0.1.0 to a native provider, retaining its PDF manual and bounded clean-checkpoint read-only capabilities.
- 44 filesystem projects: 42 runtime providers and 2 PDF-only packages; 104 total components. Bcachefs and VMFS6 remain unqualified for runtime publication. InfiltratorFS remains excluded.
- No scheduler, BOOT or Common changes.

## 1.0.149 — Integrate published OCFS2 and VMFS runtimes

- Register independent OCFS2 and VMFS v0.1.0 runtime releases with their existing bounded read-only qualifications. VMFS5 is recognition-only and VMFS6 is not promoted.
- 44 filesystem projects: 41 runtime providers and 3 documentation-only packages; 104 total components. InfiltratorFS remains excluded.
- No changes to the scheduler, BOOT or Common ABI.

## 1.0.148 — Integrate published JFS and F2FS runtimes

- Register the published v0.1.0 read-only JFS and F2FS native packages; qualification limits remain those of their independent providers.
- 44 filesystem projects: 39 runtime providers and 5 documentation-only packages; 104 total components. InfiltratorFS remains excluded.
- No scheduler, BOOT or Common changes.

## 1.0.147 — Integrate published CPM and GFS2 runtimes

- Promote independently published CPM and GFS2 v0.1.0 from PDF-only components to native shared-object providers, retaining their documentation and limited read-only capability boundaries.
- 44 filesystem projects: 37 runtime providers and 7 PDF-only packages; 104 total components. Other developing providers remain documentation-only until qualified runtime publication.
- No scheduler, BOOT or Common changes.

## 1.0.146 — Integrate qualified QNX4 release

- Register the independently published QNX4 v0.1.12 native provider, with successful exact-source native, production-consumer and release qualification.
- All 44 filesystem projects now appear in the catalogue: 35 runtime providers and 9 PDF-only packages. Total selection: 104 components. InfiltratorFS remains excluded.
- No scheduler, BOOT or Common changes.

## 1.0.145 — Integrate published filesystem runtimes and documentation packages

- Register ADFS, BeFS, Fosfat, HPFS, OMFS, QNX6, ReiserFS, SysV, UDF as independent runtime providers and Bcachefs, CPM, F2FS, GFS2, JFS, NILFS2, OCFS2, VMFS, VMFS6 as PDF-only components, using their verified published native RUNs.
- 43 filesystem-project components (34 runtime, 9 documentation-only); 103 total jobs. QNX4 remains outside the selection until its native runtime release is published. InfiltratorFS is excluded.
- Documentation packaging requires no compiler; UDF independent-media testing uses genisoimage only as a build-time oracle. No change to scheduling or BOOT.

## 1.0.144 — Add independently released BFS and EFS providers

- Register BFS and EFS in the existing additional filesystem inventory. Both use the ordinary native build-only RUN and Common V2 package layout; no filesystem-specific orchestration is added.
- Update inventory and selected-progress fixtures for 25 filesystems and 85 total components. Unpublished providers and InfiltratorFS remain outside the installer.

## 1.0.143 — Install independent completed components during compilation

- The serial installation lane no longer waits for every active compiler when APT will change only the completed component. Use APT's transaction plan to distinguish component-only installs from exceptional shared-dependency changes. Preserve exclusive prerequisite transactions and the already-current shortcut.

## 1.0.142 — Skip already-current components before download and compilation

- Compare each repository's live release with its installed Debian version, including native and PGO build suffixes, or BOOT's own embedded SBAT release. A match completes the job immediately without fetching installer assets, downloading, compiling or installing. No central version catalogue, cached proof or additional qualification is required. Preserve the serial installation lane for changed components.

## 1.0.141 — Install completed components without a global build barrier

- Feed completed builds directly into a single serial Debian installation lane. Release CPU reservations as builds finish, keep discovery and downloads concurrent, and mark components complete after installation. Coordinate host package transactions with active compilation using the existing shared host lock; prevent new builds from starving a waiting transaction. Remove the separate all-builds-first installation loop.

## 1.0.140 — Correct parallel installer progress

- Report compiled packages awaiting the serial Debian installation stage as queued, rather than running. Preserve their completed build progress in the aggregate display; only successfully installed components are complete. No change to installer discovery, resource scheduling or package transactions.

## 1.0.139 — Schedule complete independent build lifecycles

- Remove sequential remote installer preparation. Each resource-admitted job resolves, downloads and compiles its own latest RUN before freeing its slot for the next component.
- Keep missing dependency transactions exclusive with respect to active compilation; retain serial Debian package installation.
- Make libcurl safe for concurrent lookups and update the scheduler fixture to check that admission precedes lookup. Remove obsolete tests of retired duplicated version and BOOT verification functions.

## 1.0.138 — Correct child diagnostic writes

- Handle interrupted, partial and failed diagnostic writes in the fork child while preserving strict fortified compiler checks.

## 1.0.137 — Correct concurrent native installer execution

- Prevent writable installer descriptors leaking into concurrent subprocesses, including atomic close-on-exec downloads and explicit child descriptor cleanup.
- Report installer execution errors and worker exit codes instead of empty build logs; retry only transient ETXTBSY.
- Add regression coverage for child descriptor inheritance and failed-exec diagnostics.

## 1.0.136 — Simplify build and installation checks

- Remove fixed resource and bundle counts, repeated staging checks, duplicate release downloads and separately uploaded source archives. Retain required bundle members, archive and executable download integrity, icon collision checks and package-manager coordination.
- Delegate component-specific payload, version, source identity, optimisation, filesystem descriptor and firmware verification to independent installers. Preserve the existing parallel build-only and serial Debian transaction contracts.
- Accept existing installation directory ownership on removal, and run legacy icon cleanup only when needed.

## 1.0.135 — Correct installer bundle verification

- Account for removal of the release resolver in the embedded runtime file count. Report bundle mismatches and package assembly failure stages explicitly.

## 1.0.134 — Remove obsolete dispatcher helpers

- Remove the unused release-log reader and obsolete BOOT refresh environment switch left behind by independent installer dispatch. Keep strict compiler warnings enabled.

## 1.0.133 — Remove central release management

- Remove the central release catalogue client, shared release preflight, cached release metadata, component version thresholds and already-installed version comparisons.
- Resolve the latest independent native installer directly from GitHub without REST quota or credentials; verify its published SHA-256 and tagged source identity where required.
- Preserve the shared resource-aware scheduler, independent BOOT initialization, serial Debian installation and per-component validation.

## 1.0.132 — Independent release discovery

- Resolve changed or missing cached release metadata directly from each component's GitHub release, without waiting for central publication. Report unavailable components individually and continue installing independent components. Existing asset digest checks remain unchanged.

## 1.0.131 — Reuse unchanged compilation units

- Compile common installer objects once per package instead of once per product. Cache unchanged C/C++ compilation units across GitHub builds with standard ccache; link and assemble the versioned package normally. No installer or runtime changes.

## 1.0.130 — Direct automatic package publication

- Build the Debian package once and automatically publish it from main. Remove separate regression, GUI, simulated-upgrade and duplicate-build jobs from the release path. Existing test sources remain available for explicit execution.

## 1.0.129 — Accept existing installation directory ownership

- Use the existing /Temporary/InfiltratorOS directory without requiring root ownership, renaming it, or changing permissions. Remove the automatic migration introduced in 1.0.128.
- Verify that preparation preserves the original directory inode, ownership, mode and existing status data.

## 1.0.128 — Automatic legacy installation directory migration

- Replace the silent root-ownership failure in preinst and postinst with automatic migration of legacy user-owned or writable status directories; retain old diagnostics in a protected sibling directory rather than trusting legacy state as root.
- Preserve existing valid status directories and lock handling; reject unsafe symlinks with explicit diagnostics. Exercise both ordinary and root-owned migration fixtures in CI.

## 1.0.127 — Initialise BOOT before the component queue

- Perform one clean independent BOOT deployment after release preflight and before the shared component queue, rather than clearing its directory after providers run.
- Refresh BOOT during OS orchestration while retaining standalone verified-install reuse. Preserve BOOT-owned Secure Boot and ESP checks.
- Keep filesystem modules hosted-only until exact BOOT firmware compatibility is qualified; exercise the real dispatch order and child environment in the supervisor regression.

## 1.0.126 — Independent OS and BOOT release contracts

- Remove live external product release checks from OS publication; retain local worker, snapshot, package and integrity regression tests.
- Keep cross-repository native installation stress tests available for manual dispatch only.
- Remove the filesystem-worker success gate on BOOT installation and exclude independently installed shared objects from BOOT EFI attestation. The selected-release preflight still validates requested installers before dispatch.

## 1.0.125 — Native installer descriptor and checksum corrections

- Preserve checksum subprocess output with closed standard descriptors and verify filenames containing backslashes without GNU filename escaping.
- Retry interrupted checksum child reaping; close inherited descriptors across the complete Linux descriptor table and create the notification pipe atomically with close-on-exec.
- Extend regression coverage for closed standard descriptors, unusual filenames and reduced descriptor limits. Retain the existing release qualification gates.

## 1.0.124 — Consolidate native worker and verification contracts

- Replace the 23-file worker implementation with one structured C++ source while retaining the unified scheduler, isolation and recovery.
- Share staged and installed provider metadata, manual and descriptor checks, and Debian file verification.
- Restrict hosted CI package sources to signed Ubuntu feeds without relaxing release freshness checks.

## 1.0.123 — Live independent native component qualification

- Add an independent, disposable hosted-runner integration workflow that uses the actual verified OFS and Binary Clock release installers, the production resource scheduler, Common V2 descriptor validation, Debian installation and a second idempotent verification pass.
- Capture real timing and status evidence without executing BOOT or installing the OS integration package. Keep physical-machine qualification distinct from hosted-runner qualification.

## 1.0.122 — Single application registry and bounded status records

- Define application package identities and queue eligibility once, consumed by the release verifier, dispatcher and worker.
- Bound written status diagnostics to parser capacities, and initialise and clean up curl explicitly.
- Correct test include dependencies exposed by separate compilation; add registry and status-bound regressions.

## 1.0.121 — One installation lifecycle and unfiltered inventory

- Remove duplicate standalone compilation and installation paths: every non-BOOT job uses the same resource-admitted isolated build and verified package transaction.
- Separate dependency preparation from scheduling, and installation coordination from package transactions; make lock and temporary-directory ownership non-copyable.
- Enumerate the complete packaged inventory independently of environment selection, then apply selection once; exercise reduced selections in CI.

## 1.0.120 — Native worker responsibility boundaries

- Split the monolithic worker into separately compiled runtime, release, filesystem descriptor, BOOT, verification, package transaction, isolation, build and dispatch units with narrow headers.
- Keep the installed command entry point minimal and link the same modules in production and regression tests.
- Preserve independent component contracts, status semantics and release qualification.

## 1.0.119 — Recover failed Debian package replacements

- Repack and verify the existing installed package before replacement; restore it on failed APT or installed-state verification, retaining recovery bytes on failed restoration.
- Test real Debian installation, injected verification failure and restoration on a disposable CI host. No whole-system or BOOT rollback claim.
- Keep XDG runtime and GUI-session environment private during builds.

## 1.0.118 — Protect host mounts during native builds

- Execute actual build-only RUNs inside a private mount namespace with read-only host mounts and writable private scratch/temp paths. Drop mount capability before starting the RUN and refuse an unrestricted fallback.
- Validate the first authenticated GitHub release redirect directly instead of fetching unnecessary release HTML; retain exact repository/tag checks and test rejected redirects.
- Exercise root mount isolation and private temporary files on disposable CI hosts.

## 1.0.117 — Canonical Common V2 descriptor validation

- Pin released Libraries 1.19.89; the shared design implementation is unchanged.
- Validate actual module ABI, format identity, advertised groups and callback tables using the canonical Common V2 validator.
- Load a sealed module copy only in a re-executed, privilege-dropped and resource-bounded child; reject crashes, timeouts and malformed descriptors before APT.
- Test valid, wrong-format, incomplete-group and symbol-only fixtures.

## 1.0.116 — Verify staged packages and BOOT partition identity

- Verify staged provider SHA-256, source/PGO metadata, Common V2 exports, PDF and application payloads before APT.
- Correlate BOOT firmware registration with the mounted ESP partition UUID; test GPT/MBR identity.
- Remove the obsolete EXT-specific Defragmenter helper requirement; preserve generic engines and manual.
- Preserve selected order and admit fitting smaller jobs; isolate build HOME, TMPDIR and Calculator font staging, and deny PATH-resolved APT during build-only execution.

## 1.0.115 — Selection-first release verification and bounded downloads

- Resolve selection before release discovery, verifying only selected releases while retaining the sealed inventory authority.
- Remove runtime catalogue cardinalities; keep packaged inventories authoritative.
- Fetch native RUNs after resource admission; bound aggregate peak reservations by initial available memory.
- Test reduced selection with unrelated unavailable releases.

## 1.0.114 — Dynamic progress and terminal-state integrity

- Allocate progress inventory dynamically; reject empty manifests, malformed statuses and nonterminal completion percentages.
- Use the same full status parser for the BOOT prerequisite and supervisor checks.
- Refuse package removal while active or deferred provisioning owns its lock, without blocking inside dpkg.
- Exercise 160-job manifests and malformed BOOT prerequisite status records.

## 1.0.113 — Resource admission hardening

- Measure interval CPU utilisation and allocate spare cores to remaining builds.
- Separate live available memory from estimated aggregate peak reservations; check temporary storage capacity and I/O pressure.
- Remove resource-starved and serial prerequisite fallback paths; all selected non-BOOT jobs use the scheduler.
- Add CPU load, storage exhaustion and strict memory admission tests.

## 1.0.112 — Resource-determined build concurrency

- Remove the fixed 16-build ceiling; admission is bounded by pending jobs, CPU affinity and quotas, memory reservations and storage I/O pressure.
- Dynamically size the Linux CPU-affinity mask for high-core-count hosts.
- Test 64 simultaneous reservations, a 24-job RAM limit, quota and I/O constraints, and release of resources after completion. Keep serial package installation and the existing BOOT dependency gate.

## 1.0.111 — Unified queue execution qualification

- Prepare declared build dependencies for selected applications and independent modules before parallel compilation, instead of unnecessarily deferring missing provider prerequisites to serial builds.
- Exercise all five actual scheduler subprocess paths with real disposable DEB metadata, reject stale package versions, and qualify an application-led mixed queue through the production supervisor.

## 1.0.110 — Forward-compatible release catalogue and application preflight

- Validate the OS-owned provider subset of an expanded central catalogue, without admitting or staging unselected filesystem releases.
- Reject missing required entries, duplicate identities and unsafe extra repository names; retain live latest-release validation for every authorized published entry.
- Correct Calendar dependency probing outside a source checkout and preserve the C++ dispatcher boundary while allowing component-owned build dependencies.

## 1.0.109 — Complete application admission to the native parallel queue

- Admit all five applications and independent modules; preserve BOOT's final no-argument handoff.
- Use each application's released build-only argument and Debian version contract, prepare missing application prerequisites serially, and preserve Calendar's version transition.
- Bind legacy getconf-based builders to their assigned CPU count and retain serial package transactions and the 16-build cap.

## 1.0.106 — Source licensing and installer audit finalisation

- Add the verbatim GPL version 3 licence and consistent SPDX identifiers to installer sources and public helper headers.
- Document the lifecycle contract and enable the required POSIX/GNU file flags for the GTK recovery implementation.

## 1.0.105 — Graphical startup and interrupted installation recovery

- Prefer active graphical sessions and distinguish a drawn early GTK frame from a failed or headless launch; retry failed launches during postinst.
- Publish the early font recovery pointer before replacing permanent faces, and restore abandoned journals on the next install.
- Detect abandoned supervisor stages under the installation lock, preserve logs and mark the old run failed. Add recovery regression coverage.

## 1.0.104 — InfiltratorOS audit corrections

- Reject incomplete requested filesystem discovery before starting native builds; preserve BOOT.
- Reap child processes after interrupted or oversized output capture; qualify filesystem build prerequisites more carefully.
- Require readable Secure Boot state and parseable loader signatures when enabled; firmware trust still requires separate qualification.

## 1.0.103 — Install interface fonts in their final location before GTK

- Install or verify the five required interface faces directly in `/System/Resources/Fonts` before launching GTK. Remove temporary source copies; never use a second runtime font directory.
- Preserve normal Debian ownership of all 23 fonts and 1,233 icons. Unpack the remaining resources after the first GUI frame, then verify and register the complete collection.
- Journal early font changes for aborted installation recovery, preserve unrelated resources and test fresh installation, upgrade rollback and symlink rejection. Exercise the packaged early window using only the five canonical font faces.

## 1.0.102 — Show the installer before unpacking system resources

- Start the real GTK interface from a separately verified, temporary preinst bootstrap using exactly its five font faces, before dpkg unpacks the full package-owned resource payload.
- Wait for the first drawn GUI frame on desktop systems with a bounded acknowledgement. Keep headless and overlapping upgrade paths functional.
- Adopt the same run in postinst, verify the full fonts and icons, and report aborted unpack through postrm. No persistent bootstrap resources or additional component jobs.
- Qualify the early bootstrap and unpacking state under the packaged Day/Night GTK tests.

## 1.0.101 — Refine the native GTK installation window

- Implement the approved progress-card design using Common Day/Night colours and canonical typography, explicit inner padding, refined statistics and progress bar, and a current-activity section.
- Publish real font, icon, host boot preparation, release discovery and component-installation phases. Phase indicators derive from atomic run-scoped records; no simulated progress or unverified completion claims.
- Show actual queued component activity and validate phase parsing and the packaged Day/Night GTK indicators with regression tests.

## 1.0.100 — Clean local test and installation output

- Capture expected fault-injection diagnostics and report concise successful test results; retain full output and exit codes on genuine regression failures, with optional verbose diagnostics.
- Provide a local Debian package installation helper that stages readable bytes for APT without disabling its sandbox or suppressing real warnings.

## 1.0.99 — Test worker supervision and retain final GUI counts

- Exercise actual worker success, premature exit, forced termination, smart-queue failure propagation and BOOT prerequisite decisions without touching the host package manager or ESP.
- Publish the selected component total with successful run summaries so the aggregate GTK window can show the correct completed count after staging cleanup.
- Strengthen hashing error propagation and add missing SPDX headers to core launcher, status, progress and maintainer sources.

## 1.0.98 — Verify EFI driver deployment and reconcile installation documentation

- Validate and attest deployed BOOT EFI executable and driver inventory without treating mutable configuration as executable integrity evidence.
- Retain recent supervised failed-run diagnostics and leave unresolved and legacy stages untouched.
- Document actual 83-job scheduling, Secure Boot, worker supervision, and the unfinished Common V2 firmware/kernel transition. Check additional BTRFS/NTFS build prerequisites before parallel admission.

## 1.0.97 — Expand scheduling and verify source identity

- Admit selected filesystem, temporal and Files packages to the smart queue, with a hard 16-build limit and I/O pressure-aware admission.
- Verify provider source revision and installed module SHA-256 against the selected release and package metadata.
- Provision missing temporal build dependencies using the lock-aware package transaction before serial build-only installation.

## 1.0.96 — Supervise native installation and enforce BOOT prerequisites

- Run the dispatcher outside the Debian transaction, reap each worker, and convert abnormal exits or missing terminal records into explicit failures.
- Install BOOT only after all selected filesystem providers have passed; preserve the existing EFI installation if a prerequisite fails.
- Apply lock-aware APT package transactions to independent temporal providers as well as filesystems. Check application dpkg verification output, and make worker cleanup non-throwing.
- Report actual component identities instead of labelling every filesystem as FAT.

## 1.0.95 — Read Secure Boot variables without seeking

- Read the efivarfs attributes and Secure Boot byte sequentially; firmware variable files do not implement seek operations.
- Exercise enabled, disabled and truncated non-seekable variables, legacy data and the actual Hyper-V Shim entry format.

## 1.0.94 — Wait for Debian package-manager locks

- Install already-built native DEBs through APT with indefinite lock waiting and no package removals. Preserve same-version repair and local source compilation.
- Apply the same transaction to serial filesystem providers, retaining their built DEB while APT waits instead of restarting compilation.
- Record individual package transaction logs and retain package identity checks. BOOT remains an independent native RUN in the aggregate installation.

## 1.0.93 — Recognise the Secure Boot firmware entry

- Release the corrected BOOT verifier: recognise the fixed-directory Shim entry when Secure Boot is enabled and the corresponding Shim file is present, while retaining uniqueness, active-entry and first-priority checks.
- Preserve the existing native BOOT installation and release attestation contract; BOOT remains one mandatory orchestrated component.
- Include Secure Boot firmware-entry regression fixtures in the package qualification suite.

## 1.0.89 (unreleased) — Qualify the real BOOT installation contract

- Refuse staging-only BOOT preview assets as firmware-ready installers. Require a stable independent native source RUN, its generic Debian package and existing Common V2/native-deployment evidence.
- Preserve the installed BOOT, GRUB and firmware entries when the required native BOOT release does not exist, and report the exact missing qualification rather than silently treating a staged EFI file as installed.
- Make the UEFI integration test resolve the production minimum BOOT version and verify a stable release's exact SHA-256 digest and size. Remove the obsolete, hardcoded BOOT test version.
- Fail the OS release dependency gate immediately with an actionable error rather than occupying GitHub Actions runners for nearly two hours waiting for external promotions. Keep independent Kernel qualification mandatory.

## 1.0.86 — Require BOOT's Common V2 filesystem loader

- Accept BOOT 0.1.46 or newer for the mandatory firmware component.

## 1.0.85 — Preserve BOOT deployments that need an EFI filesystem driver

- Keep the active EFI executable and firmware entries when the BOOT helper reports an incompatible existing deployment.

## 1.0.83 — Verify the Common V2 filesystem export

- Require a defined Common V2 function in installed filesystem shared objects before accepting the provider.
- Remove obsolete filesystem ABI fields from the installer catalogue.

## 1.0.82 — Deploy Common V2 BOOT with its installed filesystem modules

- Wait for the selected filesystem workers before configuring BOOT.
- Pass verified firmware-compatible filesystem shared objects to the independent BOOT deployment helper and refresh their EFI copies on provider upgrades.

## 1.0.81 — Upgrade existing firmware-registered BOOT installations

- Update a previous BOOT installation that predates the upgrader's ownership marker when its active firmware entry identifies the same EFI partition and loader.

## 1.0.80 — Compile BOOT locally during the upgrade

- Resolve BOOT through its independent verified source installer and compile it for the local processor after APT releases its package lock.
- Deploy the compiled BOOT payload alongside GRUB on eligible UEFI systems.

## 1.0.79 — Add BOOT automatically alongside GRUB

- Install the independent BOOT package through APT. On eligible UEFI systems, deploy it to its own EFI directory and append it to the firmware boot order. Keep the original default and any one-time boot selection.
- Refresh upgrader-managed BOOT copies on later upgrades and preserve their configuration and independent drivers.

## 1.0.78 — Refresh the upgrader window and migrate the legacy Calendar pin

- Group progress, the current component and job counts in a compact GTK panel. Give Close its own high-contrast label and button colours.
- Migrate the recognised legacy Calendar priority-1001 file to the current APT policy so a repository refresh preserves an installed native build.

## 1.0.77 — Identify the upgrader in its progress window

- Show the Debian package version in the GTK window title and describe InfiltratorOS as an upgrader for Debian-based systems.

## 1.0.76 — Adapt native build concurrency to the machine

- Admit as many of the 16 aggressive native builds as available CPU slots and RAM permit, including cgroup limits. Reserve more RAM for Files and exFAT and check resources again before starting each build. Install the resulting packages serially.

## 1.0.75 — Add eight repositories to the native build queue

- Add Files, Clock-Chinese-Ke, Calendar-Byzantine, Clock-Babylonian-Hours, Calendar-Indian, Calendar-Swedish-Historical, Calendar-Gregorian and Calendar-Islamic-Umalqura to the two-slot queue. Retain serial package installation and component-owned fallback for missing build prerequisites.

## 1.0.74 — Stop creating the filesystem kernel-module directory

- Keep `/System/Filesystems` for filesystem libraries without creating `/System/Kernel/Filesystems` in the InfiltratorOS package.

## 1.0.73 — Provision Calendar through its native installer

- Remove Calendar from the InfiltratorOS package dependencies. Run its verified hardware-native installer as a selectable application job and report its result in aggregate progress.
- Require Calendar 1.0.131 or newer for native provisioning to avoid releases that run the Python scanner.
- Keep the Cinnamon panel migration at login, once the applet is available.

## 1.0.72 — Retain provisioning lock until all native workers finish

- Keep the run-wide installation lock until every selected component reports a terminal state; crossing the 24-hour diagnostic threshold never unlocks unfinished work.
- Record a long-running installation diagnostic without publishing a false terminal result or discarding worker logs.
- Qualify mixed failed/running worker status, and correct FAT12 test fixtures to enforce the existing 0.1.24 minimum rather than weakening the forbidden-FUSE safeguard.

## 1.0.71 — Eight-provider resource-aware native compilation queue

- Add OFS, NTFS, FFS and HFS to the existing FAT12/FAT16/FAT32/exFAT queue without changing independent filesystem ownership.
- Share one queue catalogue between the orchestrator and worker to prevent mismatched candidate sets; preserve optional-release admission.
- Refill build slots when individual compilations finish, with resource-aware 1–2 build capacity, serialized Debian installations and existing per-provider fallback and verification.
- Extend native C++ regression coverage for queue membership.

## 1.0.69 — Native C/C++ installer and Python source removal

- Install applications, calendars, clocks and selected filesystem providers using compiled C++ workers, preserving independent repository ownership and installer handoff.
- Use native C++ orchestration and release snapshot verification and a C Cinnamon calendar integration helper; the packaged installer no longer requires Python.
- Remove the retired Python installation code and its superseded Python-only tests. Replace package file allowlist validation with a strict C++17 test and retain native C/C++ installer and resource tests.
- Keep provider build qualification outside the InfiltratorOS release gate. Kernel, Boot and InfiltratorFS are not built or installed by this package.

## 1.0.67 — Verified native installer download recovery

- Recover transient GitHub release CDN failures through the GitHub asset API, resolving the exact same published RUN and requiring matching release identity, SHA-256 digest and byte length before execution.
- Preserve each independent calendar, clock and filesystem repository and its individually owned native package, module and PDF.
- Exclude unused 9P filesystem code from the isolated InfiltratorFS installed-root VM kernel qualification build; keep the real native PID1 two-boot check as an independent release-readiness test.
- The Debian/Linux Mint integration package is not represented as a fully qualified standalone operating system.

## 1.0.66 — Native boot readiness and independent module compatibility

- Preserve the 0.1.0-4 native Kernel integration source changes and the single-source filesystem repository boundaries.
- Admit exactly one independently published, versioned Linux kernel adapter per additional filesystem release, including the native 0.1.1 ABI, without confusing a stored driver with a loadable host module. Continue to reject unexpected files and require exact GitHub SHA-256 asset metadata.
- Add automated exact-commit Boot / Kernel / InfiltratorFS / InfiltratorOS release-readiness evidence, regression tests and an optional strict manual gate. A green evidence-report workflow does not certify a standalone operating system.
- Historical boot-to-desktop experiments were recorded here; those independent Boot, Kernel and InfiltratorFS qualifications are not part of the InfiltratorOS installer release gate.
- This release remains a **Debian/Linux Mint integration package**, not a standalone bootable ISO or a completed Setup installer.

## 1.0.65 — Bounded four-provider native build queue

- Add FAT32 and exFAT to the FAT12/FAT16 pilot, with up to two simultaneous builds instead of unrestricted parallel compilation.
- Use serial compilation on constrained hosts and serialize every dpkg transaction; fall back individually if build prerequisites are missing.
- Preserve four-provider per-component timing and build logs; archive successful installation diagnostics before temporary cleanup.
- Retain the original opt-out and add INFILTRATOROS_SMART_BUILD_PILOT=0.

## 1.0.64 — FAT12/FAT16 parallel native build pilot

- Launch two source-bearing filesystem RUNs with --build-only --output concurrently, capped at two builds.
- Keep the existing global native lock across both builds and their serial Debian package installations.
- Preserve individual FAT12 and FAT16 status records and post-install ownership, native SO and PDF checks.
- Use original serial component installers when the build prerequisites are unavailable, or set INFILTRATOROS_PARALLEL_FAT_PILOT=0 to opt out.
- All remaining applications, calendars, clocks and filesystem installers retain the previous path.

# Changelog

This is a concise record of **published changes**, not an alternative copy of the current architecture or a replay of every development commit. The [README](README.md) and [technical documentation](docs/README.md) describe current behaviour. [Immutable release tags](https://github.com/Infiltrator-Projects/InfiltratorOS/releases) and [Git commits](https://github.com/Infiltrator-Projects/InfiltratorOS/commits/main/) preserve detailed historical provenance; the full older changelog is retained at [v1.0.52](https://github.com/Infiltrator-Projects/InfiltratorOS/blob/v1.0.52/CHANGELOG.md).

## 1.0.63 — Native dispatcher consolidation and no-op reinstalls

- Replace four application-specific C installers with a single checksum-verified launcher that invokes each component's own published RUN.
- Skip current native application, calendar, clock and filesystem installations only after checking Debian version, installed files, integrity and native-build evidence.
- Retain separate component status records, release identities and independent installer ownership.

## 1.0.62 — Independent native installation dispatch

- Delegate calendar, clock and filesystem source compilation, package building and documentation to independently published, checksum-verified native RUN installers.
- Track exactly the selected installation jobs, rather than reporting unlaunched components as pending for 24 hours.
- Align integration coverage with the component-owned system-package mode, which installs the native SO and PDF without automatically staging optional kernel modules.
- Preserve real end-to-end package, ownership and documentation qualification before publication.

## 1.0.61 — Support flat documentation upgrades

- Install the OS font and icon checksum manifests directly in the documentation directory. An upgrade removes the old OS-owned directory when empty.
- Accept both current nested manuals and the new flat provider manuals during the transition, while retaining package ownership checks and independent filesystem PDF repair.
- Preserve unverified legacy files; each independently released provider or application must be upgraded before its own old package-owned folder is removed.

## 1.0.60 — Flat filesystem kernel storage and independent repairs

- Store each qualified filesystem kernel module directly under `/System/Kernel/Filesystems/<provider-id>.ko`, alongside the independently installed `.so` and provider PDF. Keep kernel modules inactive and retain one stored version.
- Compile the `.so` only when it is missing or older than the selected release; repair a missing or damaged PDF or stored kernel module independently.
- Preserve a verified manually compiled kernel module even when the `.so` is missing. Keep the kernel checksum, kernel version and ownership in the installed three-file Debian package, including after a repair or native rebuild.
- Cover missing-SO preservation, kernel-only repair, repeated verification and Debian package ownership with regression tests and isolated real-dpkg qualification.

## 1.0.59 — Repair installer bootstrap and verification

- Verify and register the packaged fonts and icons, then open the aggregate progress window before Plymouth and release discovery. Check the exact font files selected by Pango, including the MB Corpo condensed alias and bold title face.
- Require the exact source commit in the managed catalogue before launching provider jobs. Keep additional filesystems with unpinned releases pending and qualify the managed catalogue handoff in CI.
- Use the same manifest and status parsers for the GUI and final monitor. Preserve the pending filesystem list even if an eligible job fails.
- Keep GRUB integration conditional on the Debian/Mint host having both its defaults file and updater. Retry regeneration after a failed attempt, even if the settings were already saved.

## 1.0.58 — Repair Ubuntu Plymouth configuration

- Fix a physical-host installation failure: Ubuntu does not ship the Debian-only Plymouth theme selector. Use the supported `update-alternatives` interface on both Ubuntu-derived and Debian systems.
- Continue to require successful theme registration/selection, GRUB modification when necessary and initramfs rebuild; report actual command exit codes and execution errors.
- Add an isolated host-safe integration test for the Ubuntu command set, correct activation ordering, and failure propagation without mutating boot files.

## 1.0.57 — Clean single-main qualified release

- Archive and remove the four superseded development branches, preserving all reviewed branch-tip commits in immutable archive tags.
- Close superseded pull request #21 after its relevant native ABI and verification changes were integrated in main.
- Remove the one-shot branch reconciliation workflow. Product code retains all qualified 1.0.56 native installer, Common visual, filesystem ABI, package version and fault-handling fixes.
- Rebuild and publish exact 1.0.57 source/DEB bytes from the single main branch; previous release tags remain immutable.

## 1.0.56 — Reconcile native contracts and stale branches

- Correct System Monitor's installed native Debian identity to its actual unsuffixed release version; keep Files' `+native1` policy.
- Require all established FAT Boot/Defragmenter entry points, FAT16 V5 and exFAT Defragmenter ABI; retain EXT2's dual-ABI requirement.
- Requalify freshly installed calendar/clock modules for package ownership, safe installed paths and the selected source revision; add failure regressions.
- Verify actual Fontconfig matches for all required UI families, not just the visible Pango family list.
- Preserve removable Debian package cleanup when Plymouth has already gone, while retaining strict configuration failure reporting.
- Integrate reviewed work from stale branches into main, archive historical branch tips and close superseded PRs before pruning branches.

## 1.0.55 — Native verification and Common installer integration

- Verify System Monitor and Files against the exact selected native package version; remove stock System Monitor tools only after replacement qualification.
- Require fresh temporal provider installs to match their published source commit.
- Show aggregate installation success only after the authoritative run summary, and bound detached native workers ahead of the 24-hour watchdog.
- Fail visibly on Plymouth, GRUB and initramfs command errors and failed font-cache registration.
- Build the graphical installer against pinned Libraries/Common semantic colours, typography identity and metrics, with an explicit missing-font failure; release source archives include pinned Common files.
- Add regressions for native installer version parsing and verification ordering. Physical-machine, boot, recovery and UI accessibility qualification remain separate.

## 1.0.54 — Bootstrap failure safety and historical-document preservation

- Publish a fresh run status before fallible installation bootstrap, so failures in fonts, icons, sealed worker verification and release preparation cannot leave an earlier success record visible.
- Preserve the failed run stage and diagnostics; only the detached monitor owns terminal status after worker launch.
- Retain pre-existing unowned documents unless their actual source can be independently proven; a clean module package still provides one illustrated PDF.
- Add pre-launch failure-injection tests and update filesystem/calendar/clock preservation tests. Real filesystem and performance qualification remain independent acceptance gates.

## 1.0.53 — Native provisioning integrity

- Reject duplicated, incomplete or overlapping native job manifests and ignore unexpected status files when reporting aggregate installation progress.
- Record terminal failures for failed worker launches, retain a separate final run outcome after Debian package configuration, and display success/failure/timeout after staging cleanup.
- Require exact published source commit identity and exported ELF ABI symbols for filesystem packages.
- Correct Debian package descriptions and strengthen regression tests.

## 1.0.52 — Actual native-job progress totals

- Compute aggregate GUI progress from the current run's provider manifests instead of hard-coded additional filesystem counts.
- Regress-test the 81-job case and refuse malformed or incomplete job manifests. This resolves the incorrect 79-job denominator when all 23 filesystem providers are present.

## 1.0.51 — EXT2 dual-ABI qualification

- Require both EXT2's standard format interface and the Test Media ABI before qualifying its native installation.
- Add verification regression coverage for the two exports.

## 1.0.50 — Twenty-three filesystem providers

- Extend independent filesystem catalogue and installer qualification from 21 to 23 providers, including SFS2 and UFS1.
- Verify distinct per-format Debian ownership and the complete sealed bundle installation flow.

## 1.0.49 — Exact filesystem PDF and native package identity

- Match released module/PDF names, case and versions for the independently packaged filesystems.
- Requalify actual native `.so` and illustrated-PDF installations on disposable CI hosts.

## 1.0.48 — Independent native filesystem coverage

- Extend the OS to 21 independently selected filesystem providers with per-format published `.run`, portable `.deb`, native `.so` and PDF verification.
- Add release qualification, dynamic progress and real sealed-worker installation tests.

## 1.0.47 — Fifth established filesystem

- Add aggressive source-native exFAT provisioning alongside FAT12, FAT16, FAT32 and OFS, retaining the 63-component central snapshot.
- Check module/PDF identity, ABI, Debian ownership, LTO/PGO metadata and separate kernel asset boundaries.

## 1.0.46–1.0.45 — Two-file provider documentation contracts

- Move filesystem and 54 calendar/clock provider provenance to Debian metadata and require an illustrated PDF with the native `.so`.
- Remove only known unowned legacy engineering documents after verification; preserve unrelated or package-owned files.

## 1.0.44–1.0.41 — Native-install verification repairs

- Repair OFS worker dispatch and clock optimisation flag parsing; introduce OFS as the fourth established filesystem in 1.0.43.
- Accept calendar two-file documentation and fix Calculator installation checks for its one PDF manual instead of an obsolete persistent build report.

## Earlier development milestones

- **1.0.38–1.0.34:** central authenticated-HTTPS release catalogue, independent FAT modules, single aggregate progress window, native-build reuse and separately released temporal providers.
- **1.0.33–1.0.28:** native Cinnamon icon integration, verified direct font/icon layout, `/Temporary` installer staging, fail-closed embedded bundle and removal of permanent provisioning executables.
- **1.0.26–1.0.20:** Defragmenter provisioning and audited direct MB/Daimler font/icon collections.
- **1.0.19–1.0.5:** Files and Calculator installation integration, native directory hierarchy, canonical naming, verified release bytes, graphical progress and defensive launcher/status contracts.

For exact fixes, transitional arrangements and abandoned layouts in these older releases, inspect their [immutable tags](https://github.com/Infiltrator-Projects/InfiltratorOS/tags) or the [complete v1.0.52 historical changelog](https://github.com/Infiltrator-Projects/InfiltratorOS/blob/v1.0.52/CHANGELOG.md). Historical installation paths and job counts do not define current behaviour.
