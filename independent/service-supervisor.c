// SPDX-License-Identifier: GPL-3.0-or-later
// Native direct-child lifecycle primitives for the independent Linux-derived
// root. Policy (dependency scheduling, identity assignment and process groups)
// belongs to the eventual service manager, not these mechanism-level calls.
#define _GNU_SOURCE
#include "service-supervisor.h"
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <sys/prctl.h>
#include <signal.h>
#include <stdint.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static int start_child(struct service_process *service, const char *path,
                       char *const arguments[], int output_fd,
                       int restricted, uid_t uid, gid_t gid)
{
    if (!service || service->pid || !path || path[0] != '/' || !arguments) {
        errno = EINVAL; return -1;
    }
    pid_t child = fork();
    if (child < 0) return -1;
    if (!child) {
        // Redirection must not close stdin or stderr when either is the
        // selected output source. In the same-descriptor case dup2 is a
        // no-op, so explicitly clear close-on-exec on stdout.
        if (output_fd >= 0) {
            if (output_fd != STDOUT_FILENO &&
                dup2(output_fd, STDOUT_FILENO) < 0) _exit(126);
            if (fcntl(STDOUT_FILENO, F_SETFD, 0) < 0) _exit(126);
        }
        // An inherited open descriptor can bypass path permissions even
        // after dropping credentials. Only the three designated standard
        // streams may cross this exec boundary. Fail closed on error.
        if (close_range(3, ~0U, 0)) _exit(126);
        // Clear supplementary groups while privileged, drop all three IDs,
        // then prohibit privilege gain through a later exec (including setuid
        // executables and file capabilities). Never execute after failure.
        if (restricted &&
            (setgroups(0, NULL) || setresgid(gid, gid, gid) ||
             setresuid(uid, uid, uid) ||
             prctl(PR_SET_NO_NEW_PRIVS, 1L, 0L, 0L, 0L)))
            _exit(126);
        execv(path, arguments);
        _exit(127);
    }
    service->pid = child;
    return 0;
}

int service_start(struct service_process *service, const char *path,
                  char *const arguments[], int output_fd)
{
    return start_child(service, path, arguments, output_fd, 0, 0, 0);
}

int service_start_as(struct service_process *service, const char *path,
                     char *const arguments[], int output_fd, uid_t uid, gid_t gid)
{
    // This API is for a privileged manager launching an unprivileged task.
    // Sentinel IDs would leave credentials unchanged and are never accepted.
    if (geteuid() != 0 || !uid || !gid || uid == (uid_t)-1 || gid == (gid_t)-1) {
        errno = EINVAL; return -1;
    }
    return start_child(service, path, arguments, output_fd, 1, uid, gid);
}

static int64_t monotonic_ms(void)
{
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now)) return -1;
    return (int64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

int service_wait(struct service_process *service, unsigned timeout_ms, int *status)
{
    if (!service || service->pid <= 0 || !status) {
        errno = EINVAL; return -1;
    }
    int64_t start = monotonic_ms();
    if (start < 0) return -1;
    for (;;) {
        pid_t result = waitpid(service->pid, status, WNOHANG);
        if (result == service->pid) { service->pid = 0; return 1; }
        if (result < 0 && errno != EINTR) return -1;
        int64_t now = monotonic_ms();
        if (now < 0) return -1;
        int64_t remaining = start + timeout_ms - now;
        if (remaining <= 0) return 0;
        struct timespec delay = { .tv_sec = 0,
            .tv_nsec = (long)(remaining < 10 ? remaining : 10) * 1000000L };
        if (nanosleep(&delay, NULL) < 0 && errno != EINTR) return -1;
    }
}

int service_stop(struct service_process *service, unsigned grace_ms, int *status)
{
    int result = service_wait(service, 0, status);
    if (result != 0) return result;
    if (kill(service->pid, SIGTERM) && errno != ESRCH) return -1;
    result = service_wait(service, grace_ms, status);
    if (result != 0) return result;
    if (kill(service->pid, SIGKILL) && errno != ESRCH) return -1;
    return service_wait(service, 5000, status);
}

int service_run(const char *path, char *const arguments[], unsigned timeout_ms,
                unsigned retries, unsigned *attempts)
{
    if (!attempts || !timeout_ms || retries > 16) {
        errno = EINVAL; return -1;
    }
    *attempts = 0;
    for (;;) {
        struct service_process child = {0};
        int status;
        if (service_start(&child, path, arguments, -1)) return -1;
        ++*attempts;
        int result = service_wait(&child, timeout_ms, &status);
        if (result != 1) {
            int saved = result == 0 ? ETIMEDOUT : errno;
            if (child.pid > 0) (void)service_stop(&child, 1000, &status);
            errno = saved;
            return -1;
        }
        if (WIFEXITED(status) && WEXITSTATUS(status) == 0) return 0;
        if (!WIFEXITED(status) || WEXITSTATUS(status) >= 126 ||
            *attempts > retries) {
            errno = EIO; return -1;
        }
    }
}
