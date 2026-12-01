// SPDX-License-Identifier: GPL-3.0-or-later
#define _GNU_SOURCE
#include "service-manager.h"
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define MAX_SERVICES 32
#define RESTART_DELAY_MS 100
#define SHUTDOWN_GRACE_MS 1000
#define FORCED_GRACE_MS 5000

struct slot { pid_t pid; int64_t restart_at; };

static int64_t now_ms(void)
{
    struct timespec value;
    if (clock_gettime(CLOCK_MONOTONIC, &value)) return -1;
    return (int64_t)value.tv_sec * 1000 + value.tv_nsec / 1000000;
}

// A caught disposition also allows a Linux namespace PID 1 to receive
// explicitly directed termination signals. Delivery is synchronous in the
// blocked-signal loop; the handler is not used to change manager state.
static void notice(int number) { (void)number; }

static pid_t launch(const struct managed_service *service, const sigset_t *mask)
{
    pid_t pid = fork();
    if (pid != 0) return pid;
    struct sigaction normal = { .sa_handler = SIG_DFL };
    if (sigemptyset(&normal.sa_mask) ||
        sigaction(SIGCHLD, &normal, NULL) || sigaction(SIGINT, &normal, NULL) ||
        sigaction(SIGTERM, &normal, NULL) || sigprocmask(SIG_SETMASK, mask, NULL))
        _exit(126);
    // No manager-private descriptor may escape into a service. Only standard
    // console streams are inherited by this initial Linux-derived manager.
    if (close_range(3, ~0U, 0)) _exit(126);
    execv(service->path, service->arguments);
    _exit(127);
}

static unsigned alive(const struct slot *slots, size_t count)
{
    unsigned result = 0;
    for (size_t i = 0; i < count; ++i) if (slots[i].pid > 0) ++result;
    return result;
}

static int signal_owned(struct slot *slots, size_t count, int signal_number,
                        struct managed_report *reports)
{
    int failure = 0;
    for (size_t i = 0; i < count; ++i) {
        if (slots[i].pid <= 0) continue;
        if (signal_number == SIGKILL) ++reports[i].forced_stops;
        if (kill(slots[i].pid, signal_number) && errno != ESRCH) failure = 1;
    }
    return failure ? -1 : 0;
}

int manager_run(const struct managed_service *services, size_t count,
                unsigned duration_ms, struct managed_report *reports,
                struct manager_report *manager)
{
    if (!services || !reports || !manager || !count || count > MAX_SERVICES) {
        errno = EINVAL; return -1;
    }
    for (size_t i = 0; i < count; ++i) {
        if (!services[i].path || services[i].path[0] != '/' ||
            !services[i].arguments || services[i].restart_budget > 16) {
            errno = EINVAL; return -1;
        }
    }
    memset(reports, 0, count * sizeof *reports);
    memset(manager, 0, sizeof *manager);
    struct slot slots[MAX_SERVICES] = {0};
    sigset_t signals, original, child_mask;
    const int watched[] = { SIGCHLD, SIGTERM, SIGINT };
    struct sigaction previous[3], action = { .sa_handler = notice };
    if (sigemptyset(&signals) || sigemptyset(&action.sa_mask)) return -1;
    for (size_t i = 0; i < 3; ++i)
        if (sigaddset(&signals, watched[i])) return -1;
    if (sigprocmask(SIG_BLOCK, &signals, &original)) return -1;
    child_mask = original;
    for (size_t i = 0; i < 3; ++i) (void)sigdelset(&child_mask, watched[i]);
    size_t installed = 0;
    int failure = 0;
    for (; installed < 3; ++installed) {
        if (sigaction(watched[installed], &action, &previous[installed])) {
            failure = errno; goto restore;
        }
    }
    int64_t start = now_ms();
    if (start < 0) { failure = errno; goto restore; }
    int64_t end = duration_ms ? start + duration_ms : INT64_MAX;
    int64_t stop_at = 0;
    int stopping = 0, forced = 0;
    for (;;) {
        int64_t now = now_ms();
        if (now < 0) { failure = errno; break; }
        // Drain every observed child before assigning any restart. A PID is
        // never signalled after waitpid has relinquished its ownership.
        for (;;) {
            int status;
            pid_t pid = waitpid(-1, &status, WNOHANG);
            if (pid == 0) break;
            if (pid < 0) {
                if (errno == EINTR) continue;
                if (errno != ECHILD || alive(slots, count)) failure = ECHILD;
                break;
            }
            size_t i = 0;
            while (i < count && slots[i].pid != pid) ++i;
            if (i == count) { ++manager->adopted_children; continue; }
            slots[i].pid = 0;
            reports[i].last_status = status;
            if (stopping) {
                if (!WIFEXITED(status) || WEXITSTATUS(status)) failure = EIO;
                continue;
            }
            int retryable = WIFSIGNALED(status) ||
                (WIFEXITED(status) && WEXITSTATUS(status) > 0 &&
                 WEXITSTATUS(status) < 126);
            ++reports[i].abnormal_exits;
            if (!retryable || reports[i].starts > services[i].restart_budget)
                failure = EIO;
            else slots[i].restart_at = now + RESTART_DELAY_MS;
        }
        if (!stopping && (failure || now >= end)) {
            stopping = 1;
            stop_at = now + SHUTDOWN_GRACE_MS;
            if (signal_owned(slots, count, SIGTERM, reports)) failure = EIO;
        }
        if (stopping) {
            if (!alive(slots, count)) break;
            if (now >= stop_at) {
                if (forced) { failure = ETIMEDOUT; break; }
                forced = 1;
                failure = EIO;
                (void)signal_owned(slots, count, SIGKILL, reports);
                stop_at = now + FORCED_GRACE_MS;
            }
        } else {
            for (size_t i = 0; i < count; ++i) {
                if (slots[i].pid || slots[i].restart_at > now) continue;
                pid_t pid = launch(&services[i], &child_mask);
                if (pid < 0) { failure = errno; break; }
                slots[i].pid = pid;
                ++reports[i].starts;
            }
            if (failure) continue;
        }
        // SIGCHLD wakes immediately; a finite maximum wait also bounds
        // restart backoff and the monotonic shutdown deadlines.
        struct timespec pause = { .tv_nsec = 100000000L };
        int event = sigtimedwait(&signals, NULL, &pause);
        if (event == SIGTERM || event == SIGINT) {
            if (!stopping) {
                stopping = 1;
                stop_at = now_ms() + SHUTDOWN_GRACE_MS;
                if (signal_owned(slots, count, SIGTERM, reports)) failure = EIO;
            }
        } else if (event < 0 && errno != EAGAIN && errno != EINTR) {
            failure = errno;
        }
    }
    // Failure paths cannot return an owned live direct child to the caller
    // without at least attempting final termination and reaping.
    if (alive(slots, count)) {
        (void)signal_owned(slots, count, SIGKILL, reports);
        for (size_t i = 0; i < count; ++i) {
            if (!slots[i].pid) continue;
            int status;
            pid_t result;
            do { result = waitpid(slots[i].pid, &status, 0); }
            while (result < 0 && errno == EINTR);
            if (result == slots[i].pid) reports[i].last_status = status;
        }
        if (!failure) failure = EIO;
    }
restore:
    while (installed) {
        --installed;
        if (sigaction(watched[installed], &previous[installed], NULL) && !failure)
            failure = errno;
    }
    if (sigprocmask(SIG_SETMASK, &original, NULL) && !failure) failure = errno;
    if (failure) { errno = failure; return -1; }
    return 0;
}
