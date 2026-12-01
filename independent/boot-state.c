// SPDX-License-Identifier: GPL-3.0-or-later
// Supervised boot-state service. Commit state durably before reporting success.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(void)
{
    const char *dir = "/System/State";
    const char *state = "/System/State/boot-count";
    const char *pending = "/System/State/.boot-count.new";
    int count = 0;
    FILE *previous = fopen(state, "r");
    if (previous) {
        char value[16];
        int valid = fgets(value, sizeof value, previous) != NULL &&
                    strcmp(value, "1\n") == 0 && fgetc(previous) == EOF &&
                    !ferror(previous);
        if (fclose(previous) != 0 || !valid) return 1;
        count = 1;
    } else if (errno != ENOENT) return 1;

    int directory = open(dir, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (directory < 0) return 1;
    int fd = open(pending, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0644);
    if (fd < 0) { close(directory); return 1; }
    const char *next = count ? "2\n" : "1\n";
    int ok = write(fd, next, 2) == 2 && fsync(fd) == 0;
    if (close(fd) != 0) ok = 0;
    if (!ok || rename(pending, state) != 0 || fsync(directory) != 0) {
        close(directory);
        return 1;
    }
    if (close(directory) != 0) return 1;
    puts(count ? "INDEPENDENT_ROOT_PERSISTENCE_PASS" : "INDEPENDENT_ROOT_FIRST_WRITE_PASS");
    return 0;
}
