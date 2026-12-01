# InfiltratorOS independent operating system roadmap

This is the integration sequence, not a declaration of completion. The Debian/Linux Mint package remains the usable transitional delivery and recovery environment. Independent filesystem and application development continues in the owning repositories; the OS must not wait for every historical filesystem to be complete.

## 1. Establish the hosted baseline

The existing catalogue selects five applications, BOOT, 54 temporal providers and 44 filesystem-project components (42 runtime, two documentation-only as of 1.0.151). Qualify the exact current package and provisioning outcome. Preserve independent native RUN acquisition, per-component failures, concurrent compilation, serial package transactions and package ownership. Do not reinstate a central release catalogue, mandatory remote preflight or fixed concurrency limit.

Evidence: package installation and removal in a disposable Debian/Mint environment, native provisioning terminal state and logs, application launch and capability tests, failed/interrupted transaction recovery. The package build alone does not establish this result. A truly offline installation path must be demonstrated separately: current selected workers contact GitHub for release discovery, including the current-version shortcut.

## 2. Native kernel and boot chain

Keep the independently maintained InfiltratorOS kernel and BOOT repositories authoritative for their own products. Qualify a bootable kernel, initramfs, matching modules, firmware and command line on a disposable UEFI virtual machine before physical deployment. First prove an independent root using a supported existing filesystem; keep the distribution kernel and GRUB as independent recovery options on the development machine. Never write to the host's EFI/Microsoft or fallback EFI paths through InfiltratorOS.

Evidence: actual OVMF/UEFI boot to a functioning userspace and recovery boot; exact kernel and image hashes, logs and boot configuration. Physical UEFI/Secure Boot remains separately qualified.

## 3. Common V2 filesystem execution

Preserve the one-canonical-engine-per-format rule in [the runtime contract](FILESYSTEM_SO_RUNTIME_CONTRACT.md). Common V2 only for new filesystem integration. No V1 adapters, per-format duplicate format engines, or kernel/FUSE fallback masquerading as native application implementation. Preserve original operating system media compatibility; modern code and algorithms must not silently change format semantics. Distinguish hosted ABI, firmware execution and early kernel/root execution. Ordinary hosted ELF shared libraries do not become privileged kernel or EFI code simply by copying them.

Evidence: compatible media exchanged with the original implementation, explicit capability tests, a qualified generic execution bridge and exact module identity. Unsupported operations must fail truthfully. Existing transitional Linux drivers remain available for recovery until the replacement is independently proven.

## 4. Independent root and system services

Build a reproducible isolated root image from explicitly owned packages and native directory layout. Define boot-time mounts, device management, init, users/groups, service supervision, logging, networking, graphics/session startup and recovery. Establish independent operation without relying on the Mint installation. InfiltratorFS is a distinct format and may become the native root only after its required operations and early-root bootstrap are qualified; it is not a prerequisite for the first independent boot using an existing supported format.

Evidence: isolated boot without the host root, functional services, clean shutdown/reboot and repeatable image construction.

The first executable disk-root development trial is documented in [independent root qualification](../independent/README.md). Its GitHub-hosted QEMU/OVMF evidence is separate from package publication and must pass before the milestone can be marked qualified.

## 5. Desktop, Setup and release

Integrate native applications and resources into the independent graphical session. Setup owns interactive OS installation and recovery. Qualify an installable image on blank virtual disks before physical deployment, including explicit destination selection, failure recovery and preservation of unrelated disks. Do not label a package or release an independent OS until the boot, root and service evidence exists.

## Evidence and ownership

Maintain separate status for source implementation, published asset, installed component, functional qualification and physical-machine qualification. No numerical completion claims without defined criteria. Preserve the existing publication policy; qualification exercises remain distinct from automatic package publication unless the project owner changes that policy. Record exact revisions and outcomes rather than merely repeating historical successful tests.
