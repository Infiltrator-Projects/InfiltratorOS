// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef INFILTRATOR_SERVICE_SUPERVISOR_H
#define INFILTRATOR_SERVICE_SUPERVISOR_H
#include <sys/types.h>

// A handle owns exactly one direct child. Zero means no unreaped child.
// Callers must not independently waitpid() the owned child.
struct service_process { pid_t pid; };

// Launch an absolute executable path. output_fd is redirected to stdout when
// nonnegative; the caller retains ownership of the descriptor.
int service_start(struct service_process *service, const char *path,
                  char *const arguments[], int output_fd);
// Launch under an explicitly unprivileged numeric identity. Supplementary
// groups are removed, all real/effective/saved IDs changed, and Linux
// no_new_privs enforced before exec. Setup failure exits 126. As with
// service_start, callers own the security of inherited descriptors.
int service_start_as(struct service_process *service, const char *path,
                     char *const arguments[], int output_fd, uid_t uid, gid_t gid);
// 1 = reaped (raw wait status returned), 0 = deadline, -1 = system error.
// The handle becomes empty only after the child has been reaped.
int service_wait(struct service_process *service, unsigned timeout_ms, int *status);
// Request SIGTERM, then escalate to SIGKILL after the grace period. The raw
// wait status distinguishes a cooperative shutdown from forced termination.
int service_stop(struct service_process *service, unsigned grace_ms, int *status);
// Execute a finite service with a bounded, explicitly opted-in retry budget.
// Only normal nonzero exits other than launcher failures (126/127) qualify
// for retry. Timeouts and signals fail, and a timed-out child is terminated.
// Return 0 only for a successful exit, -1 for every other outcome.
int service_run(const char *path, char *const arguments[], unsigned timeout_ms,
                unsigned retries, unsigned *attempts);
#endif
