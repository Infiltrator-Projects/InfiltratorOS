// SPDX-License-Identifier: GPL-3.0-or-later
// Native direct-child lifecycle primitives for the independent Linux-derived
// root. Policy (restart budgets, dependencies, privileges and process groups)
// belongs to the eventual service manager, not these mechanism-level calls.
#define _POSIX_C_SOURCE 200809L
#include "service-supervisor.h"
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

int service_start(struct service_process *service, const char *path,
                  char *const arguments[], int output_fd)
{
    if (!service || service->pid || !path || path[0] != '/' || !arguments) {
        errno = EINVAL; return -1;
    }
    pid_t child = fork();
    if (child < 0) return -1;
    if (!child) {
        if (output_fd >= 0 && output_fd != STDOUT_FILENO) {
            if (dup2(output_fd, STDOUT_FILENO) < 0) _exit(126);
            close(output_fd);
        }
        execv(path, arguments);
        _exit(127);
    }
    service->pid = child;
    return 0;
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
