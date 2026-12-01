// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef INFILTRATOR_SERVICE_MANAGER_H
#define INFILTRATOR_SERVICE_MANAGER_H
#include <stddef.h>

// The caller is the exclusive child reaper during this event loop. Service
// paths and argument arrays remain valid until the loop returns. This manages
// direct children; arbitrary daemonised descendant trees are not yet managed.
struct managed_service {
    const char *path;
    char *const *arguments;
    unsigned restart_budget;
};
struct managed_report {
    unsigned starts;
    unsigned abnormal_exits;
    unsigned forced_stops;
    int last_status;
};
struct manager_report {
    unsigned adopted_children;
};

// Run concurrent services until SIGTERM/SIGINT or the optional monotonic
// qualification deadline (zero means no deadline). A service is expected
// to remain alive; only abnormal exits with budget remaining are restarted.
// All owned direct children are signalled and reaped before successful return.
// Return -1 on unexpected exit, setup failure or unsuccessful shutdown.
int manager_run(const struct managed_service *services, size_t count,
                unsigned duration_ms, struct managed_report *reports,
                struct manager_report *manager);
#endif
