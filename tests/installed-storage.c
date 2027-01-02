/* SPDX-License-Identifier: GPL-3.0-or-later
 * Check the installed libraries as a normal desktop user, without opening disks.
 * Only use the public registry's opaque handle and the pinned Common V2 ABI.
 */
#include <infiltratr/filesystem_module_v2.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef struct IfsFilesystem IfsFilesystem;
int ifs_filesystem_open(IfsFilesystem **out);
void ifs_filesystem_release(IfsFilesystem *registry);
size_t ifs_filesystem_count(const IfsFilesystem *registry);
const IfsFsModuleApiV2 *ifs_filesystem_api(const IfsFilesystem *registry, size_t index);

int main(int argc, char **argv)
{
    if (geteuid() == 0 || argc != 49) return 2;
    IfsFilesystem *registry = NULL;
    int rc = ifs_filesystem_open(&registry);
    if (rc != IFS_FS_OK) {
        fprintf(stderr, "Cannot open the installed registry (%d)\n", rc);
        return 1;
    }
    const size_t count = ifs_filesystem_count(registry);
    int failed = count != 48;
    for (int i = 1; i < argc; ++i) {
        int matches = 0;
        for (size_t j = 0; j < count; ++j) {
            const IfsFsModuleApiV2 *api = ifs_filesystem_api(registry, j);
            if (api && strcmp(api->format_id, argv[i]) == 0) ++matches;
        }
        if (matches != 1) {
            fprintf(stderr, "Expected exactly one %s handler, found %d\n", argv[i], matches);
            failed = 1;
        }
    }
    ifs_filesystem_release(registry);
    if (!failed) puts("Loaded Expansion, DOS and Filesystem with all 48 installed handlers");
    return failed;
}
