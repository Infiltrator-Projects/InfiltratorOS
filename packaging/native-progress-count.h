/* SPDX-License-Identifier: GPL-3.0-or-later
 * Count the exact providers launched for one native installation run.
 * Returns -1 until the selected-job manifest is available and well-formed.
 */
#ifndef INFILTRATOR_NATIVE_PROGRESS_COUNT_H
#define INFILTRATOR_NATIVE_PROGRESS_COUNT_H
enum { NATIVE_PROGRESS_SLUG_MAX = 128 };

typedef struct {
    int count;
    char (*slugs)[NATIVE_PROGRESS_SLUG_MAX];
} NativeProgressJobs;

/* Monotonic bootstrap phases, published by the process that owns each task.
 * UNKNOWN is not evidence that an earlier task has succeeded. */
typedef enum {
    NATIVE_PHASE_UNKNOWN, NATIVE_PHASE_UNPACKING, NATIVE_PHASE_FONTS, NATIVE_PHASE_ICONS,
    NATIVE_PHASE_BOOT, NATIVE_PHASE_COMPONENTS, NATIVE_PHASE_VERIFYING
} NativeProgressPhase;

/* Both the headless verifier and GTK read exactly the same validated jobs. */
typedef struct {
    int total, complete, queued, running, failed, boot_failed;
    double fraction;
    char active[NATIVE_PROGRESS_SLUG_MAX], activity[256];
    char first_failure[NATIVE_PROGRESS_SLUG_MAX];
} NativeProgressSummary;

#ifdef __cplusplus
extern "C" {
#endif
int native_progress_summary(const char *status_directory, NativeProgressSummary *summary);
NativeProgressPhase native_progress_phase(const char *status_directory);
int native_progress_load_jobs(const char *status_directory, NativeProgressJobs *jobs);
void native_progress_free_jobs(NativeProgressJobs *jobs);
int native_progress_total_jobs(const char *status_directory);
const char *native_progress_run_status(const char *status_directory);
#ifdef __cplusplus
}
#endif
#endif
