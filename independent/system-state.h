// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef INFILTRATOR_SYSTEM_STATE_H
#define INFILTRATOR_SYSTEM_STATE_H
// The caller is the exclusive writer to a trusted state directory. A failed
// operation never reports a successfully committed new count.
int boot_count_update(const char *directory, unsigned long long *count);
#endif
