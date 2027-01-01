# Testing the actual modules

These checks are separate from package discovery, installation, the boot VM and the
source repositories’ larger media suites. Run as an ordinary user in a disposable
Linux environment with a C11 compiler, C++17 compiler, Git and Python 3. Use only
trusted, authenticated binaries. Loading an arbitrary library runs its code.

From the InfiltratorOS checkout, use a sibling directory named packages with a
separate extracted Debian root for each installer repository. For example, the
BFS module is ../packages/Filesystem-BFS/System/Libraries/Filesystems/BFS.so. Use a sibling
Libraries checkout containing the current Common V2 header. The qualification run
used d46f5104c3fb6db685cd779d65eaccab7e17ea9b. Place the calendar and clock
checkouts under ../sources and initialise their exact common gitlinks.

```sh
python3 tests/functional-filesystem.py ../packages ../Libraries --sources ../sources > filesystem.jsonl
python3 tests/functional-temporal.py ../sources ../packages > temporal.jsonl
```

Each runner accepts a repeatable --only option with a full repository name.
A second extracted tree can hold the locally compiled modules, using the same
resource paths. Compare the separate JSON records by repository and binary digest.
Keep the identities of both input revisions and the test data with the results.

## Installed filesystem operations on GitHub

The provider operations workflow installs the 48 native builds. It compares
their identities and minimum release versions with the pinned Defragmenter
manifest, then loads the installed modules as a standard user. The test checks
each default and the additional System V, Amiga, VMFS, swap, MINIX, HFS+,
CP/M and QNX6 selectors. It checks six QNX6 geometries that cannot be written
on 4096-byte logical sectors for rejection before any write. The JSON records
distinguish those checks from compatible geometries. Swap areas have no
file namespace. The two installed and portable builds have separate digests.

## Extracted filesystem packages

With the sources option, check out each filesystem under its repository name
in the sources directory with its pinned Libraries headers. Install genisoimage
for the independent UDF fixture. The harness compiles the provider test
programs with assertions enabled. The harness selects populated-media suites for the 16 providers listed in
`MEDIA_DRIVERS`. These suites use the selected package binary. Both
sector sizes are exercised in the same invocation. A failed suite, missing
source or missing tool fails the run. For VMFS6 the hosted suite also
exercises a fragmented overwrite and injected failures. The synthetic image
does not establish ESXi compatibility.

The other 32 providers each have two records, one for each sector size.
A full run with `--sources` therefore expects 80 JSON records for 48 distinct
repositories. When a second package tree
is supplied, each reader must process the fixtures on its own. The formatting
suites check cross-build interchange where possible.

Without the sources option all providers use the generic exercise and any
missing default format is reported as status 3.

Each generic process loads one module, queries its Common V2 identity and probes blank
media on a private sparse temporary file. I/O callbacks enforce logical alignment,
transfer limits and volume bounds. A format profile enables formatting, identifying
the resulting variant, mounting when supported, and reopening read-only. Writable
namespaces must preserve a binary payload, including zero bytes, across unmount.
A rename and volume check run if available. CP/M uses a numbered user area.
Each provider is tested with both 512 and 4096 byte host sectors.

| Result | Meaning |
| --- | --- |
| 0 | All operations listed in the record succeeded. Only a compare token proves a file round trip. |
| 1 | An operation, data comparison or host invariant failed. |
| 2 | The driver, selected module, ABI or supplied geometry was invalid. |
| 3 | No default formatter is available. Use an existing media image with the provider's own suite. |
| 124 | The child exceeded its time limit. |
| Negative | A signal ended the child. |
| Error field | The required binary is absent or the manifest contains documentation only. |

The Python process exits nonzero for errors and for incomplete coverage,
including status 3. Blank rejection cannot establish a positive read. A format
and probe alone cannot establish that a filesystem has a working namespace.
Test read-only modules on populated media, corrupted copies, fragmented payloads
and independent original-system captures. Recheck written media on the original OS.

## Interchange between builds

Pass --readback ../packages when testing locally built modules to unload the
writer and probe its volume using a second extracted release. The second host
has no write or flush callback. A peer-compare token proves independent reopening
and byte comparison through the other binary. The two versions may still share
the same algorithms. This cannot establish original OS compatibility.

## Calendars and clocks

The test driver is compiled from the exact common revision in each project.
It runs the project's reference, accuracy and available authority vectors through
the supplied shared object. A zero exit requires all requested vectors to pass.
Compare a second build using independently verified data where a fixture changed.
The Umm al-Qura project includes a separate full historical range audit. Future
projections outside that range still require future observations.

## Limits

Run each application suite separately. Check the complete installed system
with the actual deployment keys and media before making a Secure Boot release
claim. These scripts do not install packages, mount system disks or modify the
installer registry.
