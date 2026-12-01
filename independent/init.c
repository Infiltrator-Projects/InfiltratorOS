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
    pid_t child = fork();
    if (child < 0) halt_failure("fork");
    if (child == 0) {
        execv(program, arguments);
        _exit(127);
    }
    int status;
    pid_t result;
    do { result = waitpid(child, &status, 0); } while (result < 0 && errno == EINTR);
    if (result != child || !WIFEXITED(status) || WEXITSTATUS(status) != 0)
        halt_failure(program);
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
    char *network[] = {"network", NULL};
    run_service("/System/Commands/Qualification/network", network);
    char *lifecycle[] = {"service-test", NULL};
    run_service("/System/Commands/Qualification/service-test", lifecycle);
    char *service[] = {"boot-state", NULL};
    run_service("/System/Commands/Qualification/boot-state", service);
    sync();
    if (mount(NULL, "/", NULL, MS_REMOUNT | MS_RDONLY, NULL) != 0)
        halt_failure("clean root remount");
    puts("INDEPENDENT_ROOT_CLEAN_SHUTDOWN_PASS");
    (void)reboot(RB_POWER_OFF);
    halt_failure("poweroff returned");
    return 1;
}
