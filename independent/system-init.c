// SPDX-License-Identifier: GPL-3.0-or-later
// Development PID 1. No qualification oracle or distribution init is required.
#define _GNU_SOURCE
#include "service-supervisor.h"
#include "system-state.h"
#include <errno.h>
#include <fcntl.h>
#include <linux/magic.h>
#include <signal.h>
#include <stdio.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static volatile sig_atomic_t stop_requested;
static void request_stop(int number) { (void)number; stop_requested = 1; }

static void power_off(int success)
{
    sync();
    if (mount(NULL, "/", NULL, MS_REMOUNT | MS_RDONLY, NULL)) {
        perror("root read-only remount"); success = 0;
    }
    puts(success ? "INFILTRATOR_SYSTEM_SHUTDOWN" : "INFILTRATOR_SYSTEM_FAILURE");
    if (reboot(RB_POWER_OFF)) perror("poweroff");
    for (;;) pause();
}

static int prepare(void)
{
    int console = open("/dev/ttyS0", O_RDWR | O_NOCTTY);
    if (console < 0) return -1;
    for (int fd = 0; fd < 3; ++fd) if (dup2(console, fd) < 0) return -1;
    if (console > 2) close(console);
    setvbuf(stdout, NULL, _IONBF, 0);
    umask(022);
    if (chdir("/") ||
        mount("proc", "/proc", "proc", MS_NOSUID|MS_NODEV|MS_NOEXEC, NULL) ||
        mount("sysfs", "/sys", "sysfs", MS_NOSUID|MS_NODEV|MS_NOEXEC, NULL) ||
        mount("tmpfs", "/run", "tmpfs", MS_NOSUID|MS_NODEV, "mode=0755")) return -1;
    struct statfs root;
    struct stat efi;
    if (statfs("/", &root) || root.f_type != EXT4_SUPER_MAGIC ||
        stat("/sys/firmware/efi", &efi) || !S_ISDIR(efi.st_mode)) { errno = EINVAL; return -1; }
    struct sigaction action = { .sa_handler = request_stop };
    if (sigemptyset(&action.sa_mask) || sigaction(SIGTERM, &action, NULL) ||
        sigaction(SIGINT, &action, NULL)) return -1;
    return 0;
}

static int session(void)
{
    struct service_process child = {0};
    char *args[] = {"console", NULL};
    if (stop_requested) return 0;
    if (service_start_as(&child, "/System/Commands/Console/console", args, -1, 65534, 65534)) return -1;
    // Transfer ownership from the direct-child handle to PID 1's exclusive
    // reaper. Adopted children cannot be confused with the console session.
    pid_t console_pid = child.pid;
    child.pid = 0;
    int status, clean = 0;
    while (console_pid && !stop_requested) {
        pid_t pid = waitpid(-1, &status, WNOHANG);
        if (pid == console_pid) {
            console_pid = 0;
            clean = WIFEXITED(status) && WEXITSTATUS(status) == 0;
        } else if (pid > 0) {
            printf("Reaped adopted child %ld\n", (long)pid);
        } else if (pid < 0 && errno != EINTR) {
            if (errno == ECHILD) console_pid = 0;
            break;
        } else {
            struct timespec delay = { .tv_nsec = 50000000L };
            (void)nanosleep(&delay, NULL);
        }
    }
    if (console_pid) {
        child.pid = console_pid;
        clean = service_stop(&child, 1000, &status) == 1 && stop_requested;
    }
    // No other service is allowed to remain running on this first image.
    for (;;) {
        pid_t pid = waitpid(-1, &status, WNOHANG);
        if (pid > 0) continue;
        if (pid < 0 && errno == EINTR) continue;
        if (pid < 0 && errno == ECHILD) break;
        clean = 0; break;
    }
    return clean ? 0 : -1;
}

int main(void)
{
    if (getpid() != 1) { fputs("This executable is only for development PID 1\n", stderr); return 1; }
    if (prepare()) { perror("prepare system"); power_off(0); }
    struct utsname kernel;
    unsigned long long count;
    if (uname(&kernel) || boot_count_update("/System/State", &count)) {
        perror("initialise system state"); power_off(0);
    }
    printf("INFILTRATOR_SYSTEM_READY kernel=%s boot=%llu\n", kernel.release, count);
    char *network[] = {"network", "--configure", NULL};
    unsigned attempts;
    if (!stop_requested && service_run("/System/Commands/Network/network", network, 60000, 0, &attempts))
        puts("INFILTRATOR_NETWORK_OFFLINE");
    if (session()) { fputs("Development console ended abnormally\n", stderr); power_off(0); }
    power_off(1);
    return 1;
}
