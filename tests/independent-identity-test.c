// SPDX-License-Identifier: GPL-3.0-or-later
// Guest-only qualification of the actual restricted service launcher.
// The parent builds a root-owned protected file and a service-owned directory;
// the exec'd child checks kernel credentials and performs actual access attempts.
// No host account or persistent root filesystem ownership is modified.
#define _GNU_SOURCE
#include "../independent/service-supervisor.h"
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <linux/capability.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define SERVICE_UID 22001
#define SERVICE_GID 22002
#define BASE "/run/infiltrator-identity"
#define PROTECTED BASE "/protected"
#define OWNED BASE "/owned"
#define OUTPUT OWNED "/result"

static int denied(const char *path, int flags)
{
    int fd = open(path, flags | O_CLOEXEC);
    if (fd >= 0) { close(fd); return 0; }
    return errno == EACCES;
}

static int child_test(void)
{
    // The parent intentionally retains a root-only descriptor without
    // CLOEXEC. Credential dropping alone must not preserve that access.
    errno = 0;
    if (fcntl(99, F_GETFD) != -1 || errno != EBADF) return 8;
    uid_t r, e, s;
    gid_t gr, ge, gs;
    if (getresuid(&r, &e, &s) || getresgid(&gr, &ge, &gs) ||
        r != SERVICE_UID || e != SERVICE_UID || s != SERVICE_UID ||
        gr != SERVICE_GID || ge != SERVICE_GID || gs != SERVICE_GID ||
        getgroups(0, NULL) != 0 ||
        prctl(PR_GET_NO_NEW_PRIVS, 0L, 0L, 0L, 0L) != 1)
        return 1;
    // A real Linux capability query independently verifies that no permitted,
    // effective or inheritable capability survived the identity change.
    struct __user_cap_header_struct header = { .version = _LINUX_CAPABILITY_VERSION_3 };
    struct __user_cap_data_struct caps[2] = {{0}};
    if (syscall(SYS_capget, &header, caps) ||
        caps[0].effective || caps[0].permitted || caps[0].inheritable ||
        caps[1].effective || caps[1].permitted || caps[1].inheritable)
        return 2;
    errno = 0;
    if (setuid(0) != -1 || errno != EPERM) return 3;
    errno = 0;
    if (setgid(0) != -1 || errno != EPERM) return 4;
    if (!denied(PROTECTED, O_RDONLY) || !denied(PROTECTED, O_WRONLY)) return 5;
    int fd = open(OUTPUT, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (fd < 0) return 6;
    const char bytes[] = "restricted service output";
    if (write(fd, bytes, sizeof bytes - 1) != (ssize_t)(sizeof bytes - 1) ||
        close(fd)) return 7;
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 2 && !strcmp(argv[1], "child")) return child_test();
    if (argc != 1 || geteuid() != 0) return 1;
    umask(077);
    if (mkdir(BASE, 0755) || chmod(BASE, 0755) ||
        mkdir(OWNED, 0700) || chown(OWNED, SERVICE_UID, SERVICE_GID)) return 1;
    int fd = open(PROTECTED, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    const char secret[] = "root-only control";
    if (fd < 0 || write(fd, secret, sizeof secret - 1) != (ssize_t)(sizeof secret - 1) ||
        close(fd)) return 1;
    struct service_process service = {0};
    int status;
    char *args[] = {"identity-test", "child", NULL};
    const char *program = "/System/Commands/Qualification/identity-test";
    errno = 0;
    if (fcntl(99, F_GETFD) != -1 || errno != EBADF) return 1;
    fd = open(PROTECTED, O_RDONLY);
    if (fd < 0 || dup2(fd, 99) != 99 || fcntl(99, F_SETFD, 0)) return 1;
    if (fd != 99 && close(fd)) return 1;
    // Root IDs must be rejected without creating a process.
    if (service_start_as(&service, program, args, -1, 0, SERVICE_GID) != -1 ||
        service.pid ||
        service_start_as(&service, program, args, -1, SERVICE_UID, 0) != -1 ||
        service.pid ||
        service_start_as(&service, program, args, -1, SERVICE_UID, SERVICE_GID))
        return 1;
    if (close(99)) return 1;
    if (service_wait(&service, 5000, &status) != 1) {
        if (service.pid > 0) (void)service_stop(&service, 1000, &status);
        return 1;
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0 || service.pid) {
        fprintf(stderr, "Restricted service wait status: %d\n", status);
        return 1;
    }
    struct stat st;
    char actual[64];
    fd = open(OUTPUT, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    const char expected[] = "restricted service output";
    if (fd < 0 || fstat(fd, &st) || !S_ISREG(st.st_mode) ||
        st.st_uid != SERVICE_UID || st.st_gid != SERVICE_GID ||
        st.st_size != (off_t)(sizeof expected - 1) ||
        (st.st_mode & 0777) != 0600 ||
        read(fd, actual, sizeof actual) != (ssize_t)(sizeof expected - 1) ||
        memcmp(actual, expected, sizeof expected - 1) || close(fd)) return 1;
    fd = open(PROTECTED, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0 || fstat(fd, &st) || st.st_uid || st.st_gid ||
        read(fd, actual, sizeof actual) != (ssize_t)(sizeof secret - 1) ||
        memcmp(actual, secret, sizeof secret - 1) || close(fd)) return 1;
    puts("INDEPENDENT_ROOT_RESTRICTED_SERVICE_PASS");
    return 0;
}
