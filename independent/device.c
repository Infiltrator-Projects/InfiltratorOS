// SPDX-License-Identifier: GPL-3.0-or-later
// Resolve a block device through the kernel's sysfs major/minor index.
// No device nodes are created and no block device is opened for writing.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <unistd.h>

int main(void)
{
    struct stat root, node;
    if (stat("/", &root)) return 1;
    char path[128], line[256], name[128] = "";
    int n = snprintf(path, sizeof path, "/sys/dev/block/%u:%u/uevent",
                     major(root.st_dev), minor(root.st_dev));
    if (n < 0 || (size_t)n >= sizeof path) return 1;
    FILE *f = fopen(path, "re");
    if (!f) return 1;
    int partition = 0;
    while (fgets(line, sizeof line, f)) {
        if (!strncmp(line, "DEVNAME=", 8)) {
            size_t len = strcspn(line + 8, "\n");
            if (!len || len >= sizeof name || line[8+len] != '\n') {
                fclose(f); return 1;
            }
            memcpy(name, line+8, len); name[len] = 0;
        }
        if (!strcmp(line, "DEVTYPE=partition\n")) partition = 1;
    }
    if (ferror(f)) { fclose(f); return 1; }
    if (fclose(f) || !partition || !name[0] ||
        strspn(name, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-") != strlen(name))
        return 1;
    n = snprintf(path, sizeof path, "/dev/%s", name);
    if (n < 0 || (size_t)n >= sizeof path) return 1;
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return 1;
    int valid = !fstat(fd, &node) && S_ISBLK(node.st_mode) &&
                node.st_rdev == root.st_dev;
    if (close(fd) || !valid) return 1;
    printf("INDEPENDENT_ROOT_DEVICE %s %u:%u\n", name,
           major(root.st_dev), minor(root.st_dev));
    return 0;
}
