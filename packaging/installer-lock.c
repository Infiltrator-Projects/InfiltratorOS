// SPDX-License-Identifier: GPL-3.0-or-later
// Lock the maintainer script's open file description. Its descriptors
// remain held across the handoff to the native installer.
#define _DEFAULT_SOURCE
#include <errno.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>

int main(int argc, char **argv)
{
    if (argc != 3 || (strcmp(argv[2], "8") && strcmp(argv[2], "9")))
        return 2;
    int fd = argv[2][0] - '0';
    struct stat st;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode))
        return 2;
    int op;
    if (!strcmp(argv[1], "try")) op = LOCK_EX | LOCK_NB;
    else if (!strcmp(argv[1], "wait")) op = LOCK_EX;
    else if (!strcmp(argv[1], "unlock")) op = LOCK_UN;
    else return 2;
    while (flock(fd, op) < 0) {
        if (errno == EINTR) continue;
        if ((op & LOCK_NB) && errno == EWOULDBLOCK) return 1;
        return 2;
    }
    return 0;
}
