// SPDX-License-Identifier: GPL-3.0-or-later
#define _GNU_SOURCE
#include "../independent/service-manager.h"
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static void shutdown_worker(int number) { (void)number; _exit(0); }

static int worker(const char *mode, const char *marker)
{
    // A leaked caller-owned descriptor must not be visible after exec.
    if (fcntl(9, F_GETFD) != -1 || errno != EBADF) return 125;
    if (!strcmp(mode, "fail")) return 23;
    if (!strcmp(mode, "restart")) {
        int fd = open(marker, O_WRONLY | O_CREAT | O_EXCL, 0600);
        if (fd >= 0) return close(fd) ? 125 : 23;
        if (errno != EEXIST) return 125;
    }
    struct sigaction stop = { .sa_handler = shutdown_worker };
    if (sigemptyset(&stop.sa_mask) || sigaction(SIGTERM, &stop, NULL)) return 125;
    if (!strcmp(mode, "orphan")) {
        pid_t child = fork();
        if (child < 0) return 125;
        if (child == 0) _exit(37);
        // The worker remains alive; the manager's separate orphan test below
        // uses an exiting parent, rather than counting a still-owned child.
        int status;
        if (waitpid(child, &status, 0) != child || !WIFEXITED(status) ||
            WEXITSTATUS(status) != 37) return 125;
    }
    for (;;) pause();
}

int main(int argc, char **argv)
{
    if (argc == 3) return worker(argv[1], argv[2]);
    char directory[] = "/tmp/infiltrator-manager-XXXXXX";
    if (!mkdtemp(directory)) return 1;
    char marker[256];
    if (snprintf(marker, sizeof marker, "%s/restart", directory) >= (int)sizeof marker)
        return 1;
    int fd = open("/dev/null", O_RDONLY);
    if (fd < 0 || dup2(fd, 9) != 9) return 1;
    if (fd != 9) close(fd);
    char *restart[] = {"worker", "restart", marker, NULL};
    char *steady[] = {"worker", "steady", marker, NULL};
    char *fail[] = {"worker", "fail", marker, NULL};
    struct managed_service specs[] = {
        { "/proc/self/exe", restart, 1 },
        { "/proc/self/exe", steady, 0 }
    };
    struct managed_report reports[2];
    struct manager_report summary;
    int ok = manager_run(specs, 2, 1500, reports, &summary) == 0 &&
        reports[0].starts == 2 && reports[0].abnormal_exits == 1 &&
        reports[1].starts == 1 && reports[1].abnormal_exits == 0 &&
        !reports[0].forced_stops && !reports[1].forced_stops &&
        WIFEXITED(reports[0].last_status) && !WEXITSTATUS(reports[0].last_status) &&
        WIFEXITED(reports[1].last_status) && !WEXITSTATUS(reports[1].last_status);
    specs[0].arguments = fail;
    specs[0].restart_budget = 1;
    ok = ok && manager_run(specs, 2, 2000, reports, &summary) == -1 &&
        reports[0].starts == 2 && reports[0].abnormal_exits == 2 &&
        reports[1].starts == 1;
    int status;
    errno = 0;
    ok = ok && waitpid(-1, &status, WNOHANG) == -1 && errno == ECHILD;
    close(9);
    if (unlink(marker) || rmdir(directory)) ok = 0;
    if (!ok) { fputs("Concurrent manager qualification failed\n", stderr); return 1; }
    puts("INDEPENDENT_ROOT_CONCURRENT_SERVICES_PASS");
    return 0;
}
