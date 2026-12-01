// SPDX-License-Identifier: GPL-3.0-or-later
#define _POSIX_C_SOURCE 200809L
#include "system-state.h"
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static int previous_count(int dir, unsigned long long *count)
{
    int fd = openat(dir, "boot-count", O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) {
        if (errno == ENOENT) { *count = 0; return 0; }
        return -1;
    }
    struct stat st;
    char bytes[32];
    size_t size = 0;
    int failure = 0;
    if (fstat(fd, &st)) failure = errno;
    else if (!S_ISREG(st.st_mode)) failure = EINVAL;
    while (!failure && size < sizeof bytes) {
        ssize_t n = read(fd, bytes + size, sizeof bytes - size);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) { failure = errno; break; }
        if (!n) break;
        size += (size_t)n;
    }
    if (close(fd) && !failure) failure = errno;
    if (failure) { errno = failure; return -1; }
    if (size < 2 || size == sizeof bytes || bytes[size-1] != '\n' ||
        (size > 2 && bytes[0] == '0')) { errno = EINVAL; return -1; }
    unsigned long long value = 0;
    for (size_t i = 0; i + 1 < size; ++i) {
        if (bytes[i] < '0' || bytes[i] > '9') { errno = EINVAL; return -1; }
        unsigned digit = (unsigned)(bytes[i] - '0');
        if (value > (ULLONG_MAX - digit) / 10) { errno = EOVERFLOW; return -1; }
        value = value * 10 + digit;
    }
    *count = value;
    return 0;
}

int boot_count_update(const char *directory, unsigned long long *count)
{
    if (!directory || !count) { errno = EINVAL; return -1; }
    int dir = open(directory, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    if (dir < 0) return -1;
    unsigned long long value = 0;
    int failure = 0, pending = 0;
    if (previous_count(dir, &value)) { failure = errno; goto done; }
    if (value == ULLONG_MAX) { failure = EOVERFLOW; goto done; }
    ++value;
    // An interrupted pre-rename update is not committed. The state directory
    // has a single writer, so discard only the reserved pending filename.
    if (unlinkat(dir, ".boot-count.pending", 0) && errno != ENOENT) {
        failure = errno; goto done;
    }
    int fd = openat(dir, ".boot-count.pending", O_WRONLY | O_CREAT | O_EXCL |
                    O_CLOEXEC | O_NOFOLLOW, 0644);
    if (fd < 0) { failure = errno; goto done; }
    pending = 1;
    char text[32];
    int length = snprintf(text, sizeof text, "%llu\n", value);
    size_t written = 0;
    if (length < 0 || (size_t)length >= sizeof text) failure = EOVERFLOW;
    while (!failure && written < (size_t)length) {
        ssize_t n = write(fd, text+written, (size_t)length-written);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { failure = n < 0 ? errno : EIO; break; }
        written += (size_t)n;
    }
    if (!failure && fsync(fd)) failure = errno;
    if (close(fd) && !failure) failure = errno;
    if (failure) goto done;
    if (renameat(dir, ".boot-count.pending", dir, "boot-count")) {
        failure = errno; goto done;
    }
    pending = 0;
    if (fsync(dir)) failure = errno;
done:
    if (pending) (void)unlinkat(dir, ".boot-count.pending", 0);
    if (close(dir) && !failure) failure = errno;
    if (failure) { errno = failure; return -1; }
    *count = value;
    return 0;
}
