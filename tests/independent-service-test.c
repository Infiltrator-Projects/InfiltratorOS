// SPDX-License-Identifier: GPL-3.0-or-later
// Executed on the runner and in both independent-root boots. The fixture
// is a separate exec'd process; status comes from the kernel's waitpid oracle.
#define _POSIX_C_SOURCE 200809L
#include "../independent/service-supervisor.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include <time.h>

static void stop_handler(int signal_number)
{
    (void)signal_number;
    _exit(0);
}

static int fixture(const char *mode)
{
    if (!strcmp(mode, "crash")) return 23;
    if (!strcmp(mode, "descriptor-isolation")) {
        // The parent deliberately leaves fd 99 open without CLOEXEC.
        // The child must have lost it, not merely lost path permission.
        errno = 0;
        return fcntl(99, F_GETFD) == -1 && errno == EBADF ? 0 : 124;
    }
    if (!strcmp(mode, "restart-once")) {
        // /run is fresh tmpfs on each guest boot. First invocation fails
        // after creating the marker; second succeeds only if it exists.
        int fd = open("/run/infiltrator-qualification-restart",
                      O_WRONLY | O_CREAT | O_EXCL, 0600);
        if (fd >= 0) return close(fd) == 0 ? 23 : 125;
        return errno == EEXIST ? 0 : 125;
    }
    if (!strcmp(mode, "orphan")) {
        if (getppid() != 1) return 125;
        pid_t child = fork();
        if (child < 0) return 125;
        if (child > 0) return 0;
        for (unsigned tick = 0; tick < 400; ++tick) {
            if (getppid() == 1) _exit(37);
            struct timespec delay = { .tv_nsec = 10000000L };
            (void)nanosleep(&delay, NULL);
        }
        _exit(125);
    }
    struct sigaction action = {0};
    action.sa_handler = !strcmp(mode, "ignore") ? SIG_IGN : stop_handler;
    if (sigemptyset(&action.sa_mask) || sigaction(SIGTERM, &action, NULL)) return 1;
    if (write(STDOUT_FILENO, "R", 1) != 1) return 1;
    for (;;) pause();
}

static int start_ready(struct service_process *child, const char *mode)
{
    int channel[2];
    if (pipe(channel)) return -1;
    // Do not leak the parent-side read descriptor into the executable.
    if (fcntl(channel[0], F_SETFD, FD_CLOEXEC) < 0) {
        close(channel[0]); close(channel[1]); return -1;
    }
    char *args[] = {"service-test", (char *)mode, NULL};
    int result = service_start(child, "/proc/self/exe", args, channel[1]);
    close(channel[1]);
    if (!result) {
        struct pollfd ready = { .fd = channel[0], .events = POLLIN };
        char byte = 0;
        if (poll(&ready, 1, 5000) != 1 || read(channel[0], &byte, 1) != 1 ||
            byte != 'R') result = -1;
    }
    close(channel[0]);
    return result;
}

int main(int argc, char **argv)
{
    if (argc == 2) return fixture(argv[1]);
    struct service_process child = {0};
    int status;
    char *crash[] = {"service-test", "crash", NULL};
    if (service_start(&child, "/proc/self/exe", crash, -1) ||
        service_wait(&child, 5000, &status) != 1 ||
        !WIFEXITED(status) || WEXITSTATUS(status) != 23 || child.pid)
        goto fail;
    // Restart after an observed abnormal exit, then verify the process stays
    // alive across a wait deadline and acknowledges graceful termination.
    if (start_ready(&child, "graceful") ||
        service_wait(&child, 50, &status) != 0 ||
        service_stop(&child, 1000, &status) != 1 ||
        !WIFEXITED(status) || WEXITSTATUS(status) != 0 || child.pid)
        goto fail;
    // A noncooperative process must be killed and reaped, not reported as
    // a graceful shutdown. Readiness removes the signal-handler setup race.
    if (start_ready(&child, "ignore") ||
        service_stop(&child, 100, &status) != 1 ||
        !WIFSIGNALED(status) || WTERMSIG(status) != SIGKILL || child.pid)
        goto fail;
    // Test the real exec boundary with an intentionally inherited fd.
    // Preserve any pre-existing descriptor rather than clobbering it.
    errno = 0;
    if (fcntl(99, F_GETFD) != -1 || errno != EBADF) goto fail;
    int private_fd = open("/dev/null", O_RDONLY);
    if (private_fd < 0) goto fail;
    if (dup2(private_fd, 99) != 99 || fcntl(99, F_SETFD, 0)) {
        close(private_fd); goto fail;
    }
    if (private_fd != 99) close(private_fd);
    char *isolation[] = {"service-test", "descriptor-isolation", NULL};
    int isolation_start = service_start(&child, "/proc/self/exe", isolation, -1);
    if (close(99) || isolation_start ||
        service_wait(&child, 5000, &status) != 1 ||
        !WIFEXITED(status) || WEXITSTATUS(status) || child.pid) goto fail;
    // Exec failure is observed through the child exit status.
    char *missing[] = {"missing", NULL};
    if (service_start(&child, "/System/Commands/Qualification/nonexistent-test-service",
                      missing, -1) ||
        service_wait(&child, 5000, &status) != 1 ||
        !WIFEXITED(status) || WEXITSTATUS(status) != 127 || child.pid)
        goto fail;
    unsigned attempts;
    if (service_run("/proc/self/exe", crash, 5000, 2, &attempts) != -1 ||
        attempts != 3 ||
        service_run("/System/Commands/Qualification/nonexistent-test-service",
                    missing, 5000, 2, &attempts) != -1 || attempts != 1)
        goto fail;
    char *hang[] = {"service-test", "ignore", NULL};
    // An uncooperative fixture writes a readiness byte; the timeout must
    // not trigger a second execution even with an explicit retry budget.
    if (service_run("/proc/self/exe", hang, 100, 2, &attempts) != -1 ||
        attempts != 1 || errno != ETIMEDOUT) goto fail;
    errno = 0;
    if (waitpid(-1, &status, WNOHANG) != -1 || errno != ECHILD) goto fail;
    puts("\nINDEPENDENT_ROOT_SERVICE_LIFECYCLE_PASS");
    return 0;
fail:
    if (child.pid > 0) {
        (void)kill(child.pid, SIGKILL);
        (void)service_wait(&child, 5000, &status);
    }
    fputs("Service lifecycle qualification failed\n", stderr);
    return 1;
}
