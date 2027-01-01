# Mercedes-Benz icon resources

This catalogue was extracted from six supplied Mercedes Android APK/APKM archives
(Adapter, Connect, Logbook, Finance, Remote Parking and Eco Coach).
The source audit found 13,779 images and 6,105 compiled Android XML drawables.
This catalogue contains **1,233 named raster icons**, reduced to **816
unique bytewise image binaries**. Repeated assets remain addressable under each
source application's namespace through archive hard links.

Only icon-oriented, portable PNG and WebP images were selected. For each
application and normal/night variant, the best available resource density was
chosen; filenames identify the original app resource. The archive contains
`SHA256SUMS` and `SOURCES.csv` to preserve exact image identities and
original APK paths. These checksums validate original bytes, not similarity.

Android binary XML vectors, animation data, nine-patch backgrounds, photos,
full-screen onboarding art and the 168 SVG parking movement diagrams are not
simple standalone desktop icons and were not converted into this set.

The repository stores `mercedes-icons-v1.tar.xz` as one file. The DEB
contains the flat checksum inventory `InfiltratorOS-icons.sha256` under
`/System/Resources/Documentation/`. It contains no catalogue artwork.

During installation, `ensure-native-icons` checks the installed files first.
When icons are missing or damaged, it downloads the archive from a fixed
Git revision and verifies its SHA-256 before extraction.
The expected digest is
`8d55ccbe5f1eefe3800ab12578a641524742b9482410d95757317434523b342c`.

The installer verifies all 1,233 files before replacing any icons. Names
such as `adapter-default-arrow_link_icon.png` preserve the application
and day/night variant directly in `/System/Resources/Icons/`. Each file
is independent. No archive, `Seed` directory or application subdirectory
is retained. Migration removes only unchanged legacy copies from the old
`mercedes` tree. Removing InfiltratorOS leaves locally changed and extra
files in place.

**Rights:** these are extracted manufacturer artworks. The APK files are not
evidence of permission to redistribute the artwork publicly or relicense it.
Usage must respect the relevant copyright, trademarks and app licences.
