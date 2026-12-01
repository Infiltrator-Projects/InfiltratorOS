// SPDX-License-Identifier: GPL-3.0-or-later
// Host-side TCP oracle: listen on the runner's loopback only, verify exact bytes,
// return an independent response, and fail on partial or unexpected exchanges.
#define _POSIX_C_SOURCE 200809L
#include <arpa/inet.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(void)
{
    alarm(190);
    int listener = socket(AF_INET, SOCK_STREAM, 0), one = 1;
    struct sockaddr_in address = {
        .sin_family = AF_INET, .sin_port = htons(45783),
        .sin_addr.s_addr = htonl(INADDR_LOOPBACK)
    };
    if (listener < 0 ||
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one) ||
        bind(listener, (struct sockaddr *)&address, sizeof address) ||
        listen(listener, 1)) { perror("listen"); return 1; }
    puts("ORACLE_READY");
    if (fflush(stdout)) return 1;
    int fd = accept(listener, NULL, NULL);
    if (fd < 0 || close(listener)) return 1;
    const char expected[] = "InfiltratorOS guest network request\n";
    char actual[sizeof expected - 1], extra;
    size_t used = 0;
    while (used < sizeof actual) {
        ssize_t n = read(fd, actual + used, sizeof actual - used);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return 1;
        used += (size_t)n;
    }
    if (memcmp(actual, expected, sizeof actual) || read(fd, &extra, 1) != 0)
        return 1;
    const char response[] = "Independent host network response\n";
    used = 0;
    while (used < sizeof response - 1) {
        ssize_t n = write(fd, response + used, sizeof response - 1 - used);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return 1;
        used += (size_t)n;
    }
    if (shutdown(fd, SHUT_WR) || close(fd)) return 1;
    puts("ORACLE_EXCHANGE_PASS");
    return 0;
}
