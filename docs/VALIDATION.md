# Validation and evidence boundaries

This document distinguishes **implemented automated checks** from **system behaviour still awaiting independent qualification**. The final one-`.so`-for-BOOT/kernel/apps design is specified in [the filesystem runtime contract](FILESYSTEM_SO_RUNTIME_CONTRACT.md); its generic kernel bridge and real UEFI/root integration have not been demonstrated by the OS package.

## Run the local checks

```sh
sh tests/check.sh
sh scripts/build-deb.sh
```

`tests/check.sh` compiles and exercises the production native worker, dispatcher, process and status logic with warnings treated as errors, checks exact worker/package contracts, and runs temporal, filesystem, release, icon and native-progress regression tests. Native release regressions additionally validate the published installer filename/version pairing, exact installed System Monitor/Files package versions, and verification before removing stock System Monitor packages. The exact job inventory rejects duplicate or overlapping entries, incomplete fixed catalogues, oversized optional lists and malformed provider identifiers. Process cases include failed or detached exec, closed standard streams and high-numbered file descriptors. Status cases include malformed records, overflows, duplicate known fields and incomplete writes. The parser tolerates unknown extension fields. The shared final-status test checks that contradictory state fields cannot produce a successful outcome.

## Package and published release

The main GitHub Actions workflow builds the Debian package once and generates its SHA-256 manifest. The package assembly checks approved resource integrity and the sealed worker and bootstrap runtime, and checks each staged maintainer script's shell syntax. Before publication, the hosted job runs the regression suite, verifies the DEB's exact file list, exercises an isolated documentation upgrade, checks build isolation and inspects the packaged GTK window under Xvfb. Only the disposable CI mode enables the privileged package rollback test.

Publication uses the built DEB and checksum manifest, and checks that the workflow commit remains the main head before publishing. Previously published tags and assets are immutable. `VERSION` is the package identity; changes to documentation after a published tag do not retroactively rewrite that release.

## Provider qualification available in the regression suite

- The file provider checks cover all 25 catalogue entries, native installer names, build options, selection and module destinations. The complete progress test exercises 135 job records.
- The installed provider workflow checks all 31 calendars and 23 clocks. It runs each C++20 release's `verify-installed` and `conformance` targets against the package-owned module. Older releases use the JSON vectors and checker from their pinned sources.
- **Established filesystems:** `tests/native-component-test.cpp` checks the five fixed identities, release integrity and Common V2 symbol export, identity and callback-table validation against the released Common ABI, in a bounded privilege-dropped process.
- The native component and progress tests cover the 43 additional filesystem providers, including separate MINIX1, MINIX2 and MINIX3 releases.
- `tests/component-plan.sh` checks all 135 entries, each of the 48 filesystem and 25 file provider selections, empty groups, mixed subsets, invalid selections and BOOT alone.
- `tests/boot-state.sh` checks unchanged configuration reuse and reconfiguration after a failed attempt, a missing initrd or changes to the theme, hooks, bootloader or kernel.
- `tests/packaged-installer.sh` checks the window during unpacking, boot, installation, verification, failure and success. It also checks counts, the failed component name and Close button contrast.
- `tests/native-progress-count-test.c` verifies that the progress display counts all 135 jobs, including FileRequester, Image Viewer, Calendar and BOOT, and rejects missing or malformed manifests.

The native worker tests direct release asset identity, matching GitHub-published SHA-256, and tagged source identity. Debian payload and Common V2 descriptor validation remain independent of release publication.

## Installed-state acceptance rules

After installing a component, the worker checks the exact package version,
amd64 architecture, installed state and ownership of the required resource.
If a replacement fails and the previous package is restored, the worker also
runs `dpkg --verify` on that restored package.

The live integration job separately checks the ELF export and loads each
filesystem descriptor in an isolated, privilege-dropped process. The worker
tests cover a valid export, an obsolete entry point, a data symbol and an
undefined import.

Calendar/clock and filesystem two-file packages have the `.so` and one illustrated PDF as their expected installed provider files, with native source, optimisation and SHA-256 attestations held in Debian metadata. Obsolete persistent `BUILD-INFO` files are not required for these providers. The fast path may skip recompilation when installed status, current release version, amd64 architecture and package-owned resource match; this is not proof of a fresh native build or complete functional qualification. Pre-existing unowned legacy documents are preserved: a familiar filename and missing dpkg ownership cannot prove origin. New packages still own only one illustrated PDF. Removing older files requires independently established provenance.

Calculator likewise requires its one PDF manual, exact package version, executable and desktop integration, but no retired `BUILD-INFO`. Files retains its separate recorded two-pass PGO contract. Defragmenter's OS worker currently claims CPU-native optimisation and LTO, **not** demonstrated two-pass PGO. Fresh calendar/clock installs also require their recorded source revision to match the exact published release commit, not just a correctly formatted SHA; the fresh path re-runs the same package-ownership and immutable-source checks used for cached modules. The live filesystem checks require the Common V2 descriptor for each selected format. The scheduler tests cover plain and suffixed local versions, identical compressed payloads, executable maintainer scripts, rejection of different releases and repeat processing. The disposable CI test upgrades a plain package to the same release with `+native1` and checks rollback after a forced verification failure.

For native-performance claims, record exact source and toolchain, target CPU, measured trained PGO when asserted, build flags, package hashes, functional parity and a repeatable benchmark workload. Flags or a `+native` package suffix alone are not evidence of performance improvement.

## Defragmenter private-helper path verification

The InfiltratorOS worker in `packaging/native-component-worker.cpp` requires `/System/Commands/Defragmenter/Operation Engine`, `defragmenter-mapper` and the generic private engine resources. This is **consistent** with Defragmenter's `defragger/cmake/project.cmake`, `defragger/cmake/ext_metadata_map.cmake` and `defragger/packaging/build-deb.sh`. The package builder actively rejects the historical `/System/Libraries/Filesystems/Defragmenter` private-executable layout. An earlier InfiltratorOS document incorrectly described that old directory; the defect was documentation-only, not a confirmed integration fault. Source/path consistency does not by itself prove that a particular installed host has all required executables.

The OS's Debian package configuration starts the detached native jobs; it does not itself establish their success because builds must wait for APT transactions. The final run outcome is atomically recorded at `/System/Installation/Records/last-provision.status`. The supervised dispatcher records missing terminal statuses and abnormal worker exits as failures. The monitor reports `complete` or `failed` after the dispatcher exits. Recovery from a killed supervisor or an uninterruptible kernel I/O stall remains unqualified.

The GTK installer is built with pinned Common design source. The explicit regression suite runs the production Pango font check against an isolated copy of the unpacked fonts, then verifies that removing the condensed or bold face fails. The aggregate window waits for the monitor's final status before claiming success. An isolated Plymouth test verifies activation ordering, a retry after `update-grub` fails, and successful configuration when the GRUB defaults or updater are absent. Physical font rendering, Day/Night accessibility and boot behaviour still require system testing.

## Evidence still required on real systems

The OS worker validates release asset identity, uses BOOT's embedded SBAT version for the current-release shortcut and delegates fresh deployment to the independent no-argument RUN. It does not independently check EFI driver inventory, firmware order or Secure Boot trust. Those require separate BOOT and hardware qualification. BOOT releases are stable GitHub publications but must not be described as physically hardware-qualified without separate evidence. Hosted package construction and disposable CI installation do **not** run the OS's complete privileged Debian package configuration on a physical user's Mint installation or prove drive safety. Separately test package configuration and removal, GRUB/initramfs/Plymouth at boot and shutdown, graphical and headless operation, concurrent APT/dpkg locks, failed/interrupted downloads, native toolchains and PGO training, retries, package ownership and rollback.

Filesystem claims additionally require independent media read/write/format/defragmentation and crash recovery, identity and ABI tests, relevant kernel/driver qualification, and real BOOT/UEFI and early-root testing where advertised. Record host distribution, CPU, kernel, file/module hashes, exact release, run logs and observed results; do not turn a simulated or CI pass into a physical-hardware completion claim.

Audit regressions exercise bounded subprocess capture and reaping, canonical font rollback and abandoned supervisor status recovery. The release gate does not simulate every dpkg interruption window or prove Secure Boot trust on physical firmware.

On a disposable hosted VM, the build can write its scratch directory and private temporary files. The test checks that writes to the protected installer tree fail and that files created under `/tmp` and `/Temporary` stay inside the build. This isolation limits accidental host changes by trusted installers. It requires Linux mount namespace and recursive mount-attribute support.

A disposable privileged CI test installs a synthetic Debian package, replaces it, deliberately fails post-install verification, then verifies that the actual prior package version and payload were restored. No real product package is altered by this fixture.

The native worker regression suite includes the production implementation and forwards command-line arguments to its entry point. The packaged executable repeats the selection tests independently.

### Real native component integration

The `Real native provider integration` workflow runs on a disposable GitHub-hosted Ubuntu VM. It first installs FileRequester without Image Viewer, checks the library path, package ownership and v1 export, then verifies the native build is reused. It sends FileRequester, Image Viewer, the 25 file providers selected by the default plan, all 48 filesystem providers, the Binary Clock and the Islamic Umm al-Qura Calendar through the production worker. Each file provider must own a module in its ABI directory and export the expected entry point. Each package must install with a native version suffix. A second request must recognise each package as current. The workflow checks package ownership, the Common V2 identity, unresolved imports, shared dependencies and embedded drivers for every installed filesystem module.

An unprivileged display test opens matching JPEG, PNG, SVG, BMP, AVIF, GIF and TIFF files in the installed Image Viewer, checks five areas of each window against expected colours and saves screenshots with the logs. The test inputs and window check come from fixed, checksum-verified revisions of the image projects. The test also opens each format through FileRequester and checks the thumbnails. The seven installed image providers must have no undefined imports or shared-library dependencies.

The filesystem test runs without root privileges. It uses the three installed MINIX modules to format anonymous images with 512-byte and 4096-byte sectors. It writes a binary payload and requires an exact comparison after closing and reopening each image. The workflow retains the package versions and logs. It runs independently of DEB publication and leaves BOOT untouched.
