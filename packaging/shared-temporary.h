/* SPDX-License-Identifier: GPL-3.0-or-later
 * Public scratch is never a source of privileged instructions. Operate on
 * opened objects, with no traversal of links or other mounted filesystems.
 */
#ifndef INFILTRATOROS_SHARED_TEMPORARY_H
#define INFILTRATOROS_SHARED_TEMPORARY_H
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/openat2.h>
#include <linux/posix_acl.h>
#include <linux/posix_acl_xattr.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/xattr.h>
#include <unistd.h>

static int scratch_entry(int parent, const char *name, int flags)
{
    const struct open_how how = {
        .flags = O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | flags,
        .resolve = RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS | RESOLVE_NO_XDEV
    };
    return (int)syscall(SYS_openat2, parent, name, &how, sizeof(how));
}

/* This amd64 package uses the Linux little-endian POSIX ACL format. New
 * ordinary files and directories inherit sharing even with umask 022. */
static int scratch_mode(int fd, mode_t mode, bool directory)
{
    if (fremovexattr(fd, "system.posix_acl_access") < 0 &&
        errno != ENODATA && errno != EOPNOTSUPP) return -1;
    if (fchmod(fd, mode) < 0) return -1;
    if (!directory) return 0;
    const struct {
        struct posix_acl_xattr_header header;
        struct posix_acl_xattr_entry entries[3];
    } acl = {{POSIX_ACL_XATTR_VERSION}, {
        {ACL_USER_OBJ, 7, ACL_UNDEFINED_ID},
        {ACL_GROUP_OBJ, 7, ACL_UNDEFINED_ID},
        {ACL_OTHER, 7, ACL_UNDEFINED_ID}
    }};
    if (fsetxattr(fd, "system.posix_acl_default", &acl, sizeof(acl), 0) < 0) {
        if (errno != EOPNOTSUPP) return -1;
        fprintf(stderr, "InfiltratorOS: /Temporary does not support inherited permissions.\n");
    }
    return 0;
}

enum scratch_scope { SCRATCH_TOP, OLD_INSTALLER, NORMAL_FOLDER };
static bool recovery_entry(enum scratch_scope scope, const char *name)
{
    if (scope == SCRATCH_TOP)
        return strncmp(name, ".infiltratoros-preserved.", sizeof(".infiltratoros-preserved.") - 1) == 0;
    if (scope != OLD_INSTALLER) return false;
    return strncmp(name, "native-worker.", 14) == 0 || strncmp(name, "preinstall-", 11) == 0 ||
           strncmp(name, "rollback-", 9) == 0 || !strcmp(name, "font-rollback") ||
           !strcmp(name, "boot-config.sha256") || !strcmp(name, "last-provision.status");
}

/* Walk depth first so unshared recovery files are moved before widening
 * access to their parents. Never import a legacy pointer into live state. */
static int share_tree(int fd, enum scratch_scope scope, const char *saved, unsigned depth)
{
    DIR *dir = fdopendir(fd);
    if (!dir) { close(fd); return -1; }
    int result = 0;
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(dir);
        if (!entry) { if (errno) result = -1; break; }
        const char *name = entry->d_name;
        if (!strcmp(name, ".") || !strcmp(name, "..")) continue;
        if (recovery_entry(scope, name)) {
            char dest[4096];
            if (snprintf(dest, sizeof(dest), "%s/%s", saved, name) >= (int)sizeof(dest) ||
                renameat(fd, name, AT_FDCWD, dest) != 0) {
                if (errno == ENOENT) continue;
                fprintf(stderr, "InfiltratorOS: cannot preserve %s: %s\n", name, strerror(errno));
                result = -1;
                break;
            }
            fprintf(stderr, "InfiltratorOS: preserved previous installation data at %s\n", dest);
            continue;
        }
        struct stat before, current;
        if (fstatat(fd, name, &before, AT_SYMLINK_NOFOLLOW) < 0) {
            if (errno == ENOENT) continue;
            result = -1;
            break;
        }
        bool folder = S_ISDIR(before.st_mode);
        if (!folder && !S_ISREG(before.st_mode)) continue;
        if (depth >= 256) { errno = ELOOP; result = -1; break; }
        int child = scratch_entry(fd, name, O_RDONLY | (folder ? O_DIRECTORY : 0));
        if (child < 0) {
            if (errno == ENOENT || errno == ELOOP || errno == EXDEV) continue;
            result = -1;
            break;
        }
        if (fstat(child, &current) < 0 || current.st_dev != before.st_dev ||
            current.st_ino != before.st_ino) {
            close(child);
            continue;
        }
        if (folder) {
            enum scratch_scope next = scope == SCRATCH_TOP && !strcmp(name, "InfiltratorOS")
                                      ? OLD_INSTALLER : NORMAL_FOLDER;
            result = share_tree(child, next, saved, depth + 1);
        } else {
            /* A second hard link may name the same inode outside the tree. */
            if (current.st_nlink == 1)
                result = scratch_mode(child, (current.st_mode & 0111) ? 0777 : 0666, false);
            close(child);
        }
        if (result < 0) break;
    }
    if (result == 0) result = scratch_mode(fd, 0777, true);
    int failure = errno;
    closedir(dir);
    errno = failure;
    return result;
}

static int prepare_shared_temporary(const char *path, const char *state)
{
    char saved[4096];
    if (snprintf(saved, sizeof(saved), "%s/legacy.XXXXXXXX", state) >= (int)sizeof(saved))
        return -1;
    if (mkdir(path, 0777) < 0 && errno != EEXIST) return -1;
    int fd = open(path, O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_RDONLY);
    if (fd < 0) return -1;
    struct stat info;
    if (fstat(fd, &info) < 0 || info.st_uid != geteuid() || !mkdtemp(saved)) {
        close(fd);
        return -1;
    }
    int rc = share_tree(fd, SCRATCH_TOP, saved, 0);
    if (rc < 0) perror("InfiltratorOS: preparing shared temporary storage");
    (void)rmdir(saved); /* Removes empty holding directories only. */
    return rc;
}
#endif
