// SPDX-License-Identifier: GPL-3.0-or-later
// Minimal disk-root qualification PID 1. This is not the production init.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/magic.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <unistd.h>
#include <string.h>
#include <time.h>
#include "service-supervisor.h"

static void halt_failure(const char *message)
{
    fprintf(stderr, "INDEPENDENT_ROOT_FAIL: %s\n", message);
    sync();
    (void)reboot(RB_POWER_OFF);
    for (;;) pause();
}

static void require_mount(const char *source, const char *target, const char *type)
{
    if (mount(source, target, type, MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL) != 0)
        halt_failure(target);
}

static void run_service(const char *program, char *const arguments[])
{
    unsigned attempts;
    // Existing one-shot boot tasks are not safe to retry blindly: each has
    // one execution budget, including persistent disk-state mutation.
    if (service_run(program, arguments, 60000, 0, &attempts) || attempts != 1)
        halt_failure(program);
}

// Only call at a quiescent boundary, when no direct service handle is owned.
// A deliberately orphaned grandchild must have been adopted by this PID 1,
// exit with its independently specified status, and leave no zombies.
static void verify_adopted_child(void)
{
    int status, seen = 0;
    for (unsigned tick = 0; tick < 500; ++tick) {
        pid_t pid = waitpid(-1, &status, WNOHANG);
        if (pid > 0) {
            if (seen || !WIFEXITED(status) || WEXITSTATUS(status) != 37)
                halt_failure("unexpected adopted child exit");
            seen = 1;
            continue;
        }
        if (pid < 0) {
            if (errno == EINTR) continue;
            if (errno == ECHILD && seen) {
                puts("INDEPENDENT_ROOT_PID1_ORPHAN_PASS");
                return;
            }
            halt_failure("missing adopted child");
        }
        struct timespec delay = { .tv_nsec = 10000000L };
        (void)nanosleep(&delay, NULL);
    }
    halt_failure("adopted child timeout");
}

int main(void)
{
    int console = open("/dev/ttyS0", O_RDWR);
    if (console < 0) halt_failure("serial console");
    for (int fd = 0; fd < 3; ++fd)
        if (dup2(console, fd) < 0) halt_failure("dup2");
    if (console > 2) close(console);
    setvbuf(stdout, NULL, _IONBF, 0);
    if (getpid() != 1 || chdir("/") != 0) halt_failure("not disk-root PID 1");
    require_mount("proc", "/proc", "proc");
    require_mount("sysfs", "/sys", "sysfs");
    require_mount("tmpfs", "/run", "tmpfs");
    struct statfs filesystem;
    struct stat firmware;
    struct utsname identity;
    if (statfs("/", &filesystem) != 0 || filesystem.f_type != EXT4_SUPER_MAGIC ||
        stat("/sys/firmware/efi", &firmware) != 0 || !S_ISDIR(firmware.st_mode) ||
        uname(&identity) != 0 || strcmp(identity.release, "0.1.9") != 0)
        halt_failure("expected EXT4 disk root, UEFI and pinned Kernel ABI");
    printf("INDEPENDENT_ROOT_PID1_PASS kernel=%s\n", identity.release);
    char *verify[] = {"busybox", "sha256sum", "-c",
        "/System/Resources/qualification.sha256", NULL};
    run_service("/System/Commands/Qualification/busybox", verify);
    puts("INDEPENDENT_ROOT_RESOURCES_PASS");
    char *device[] = {"device", NULL};
    run_service("/System/Commands/Qualification/device", device);
    char *network[] = {"network", NULL};
    run_service("/System/Commands/Qualification/network", network);
    char *lifecycle[] = {"service-test", NULL};
    run_service("/System/Commands/Qualification/service-test", lifecycle);
    char *restart[] = {"service-test", "restart-once", NULL};
    unsigned attempts;
    if (service_run("/System/Commands/Qualification/service-test", restart,
                    5000, 1, &attempts) || attempts != 2)
        halt_failure("bounded PID 1 restart");
    puts("INDEPENDENT_ROOT_PID1_RESTART_PASS");
    char *orphan[] = {"service-test", "orphan", NULL};
    run_service("/System/Commands/Qualification/service-test", orphan);
    verify_adopted_child();
    char *restricted[] = {"identity-test", NULL};
    run_service("/System/Commands/Qualification/identity-test", restricted);
    char *concurrent[] = {"manager-test", NULL};
    run_service("/System/Commands/Qualification/manager-test", concurrent);
    char *service[] = {"boot-state", NULL};
    run_service("/System/Commands/Qualification/boot-state", service);
    // The qualification console is deliberately unprivileged and has no
    // credential prompt or root shell. The firmware test driver must send
    // real commands and explicitly exit before PID 1 can shut down.
    struct service_process session = {0};
    char *console_args[] = {"console", "--qualification", NULL};
    int session_status;
    if (service_start_as(&session, "/System/Commands/Console/console",
                         console_args, -1, 65534, 65534) ||
        service_wait(&session, 60000, &session_status) != 1 ||
        !WIFEXITED(session_status) || WEXITSTATUS(session_status)) {
        if (session.pid) (void)service_stop(&session, 1000, &session_status);
        halt_failure("restricted interactive console session");
    }
    sync();
    if (mount(NULL, "/", NULL, MS_REMOUNT | MS_RDONLY, NULL) != 0)
        halt_failure("clean root remount");
    puts("INDEPENDENT_ROOT_CLEAN_SHUTDOWN_PASS");
    (void)reboot(RB_POWER_OFF);
    halt_failure("poweroff returned");
    return 1;
}
