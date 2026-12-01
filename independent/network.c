// SPDX-License-Identifier: GPL-3.0-or-later
// Native initial DHCP acquisition and isolated QEMU TCP qualification.
#define _DEFAULT_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include "dhcp.h"
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static int transfer(int fd, char *buf, size_t size, int sending)
{
    while (size) {
        ssize_t n = sending ? write(fd, buf, size) : read(fd, buf, size);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return -1;
        buf += n;
        size -= (size_t)n;
    }
    return 0;
}

int main(int argc, char **argv)
{
    int configure = argc == 2 && !strcmp(argv[1], "--configure");
    if (argc != 1 && !configure) return 2;
    // Obtain an actual lease from QEMU's DHCP server. No static guest IP
    // is applied. The host validates the expected independent lease values.
    alarm(45);
    struct dhcp_lease lease;
    if (dhcp_acquire("eth0", &lease)) {
        perror("acquire DHCP lease"); return 1;
    }
    char ip[INET_ADDRSTRLEN], router[INET_ADDRSTRLEN], dns[INET_ADDRSTRLEN];
    if (!inet_ntop(AF_INET, &lease.address, ip, sizeof ip) ||
        !inet_ntop(AF_INET, &lease.router, router, sizeof router) ||
        !inet_ntop(AF_INET, &lease.dns, dns, sizeof dns)) return 1;
    if (configure) {
        // The runtime directory is a private, newly mounted root-owned tmpfs.
        FILE *file = fopen("/run/network-lease", "wx");
        if (!file) { perror("record network lease"); return 1; }
        int failed = fprintf(file, "address=%s gateway=%s dns=%s\n", ip, router, dns) < 0;
        if (fclose(file)) failed = 1;
        if (failed) { (void)unlink("/run/network-lease"); return 1; }
        printf("INFILTRATOR_NETWORK_READY address=%s gateway=%s dns=%s\n", ip, router, dns);
        return 0;
    }
    printf("INDEPENDENT_ROOT_DHCP_PASS address=%s gateway=%s dns=%s\n", ip, router, dns);
    // This mode specifically tests a routed TCP exchange; an address-only
    // lease is valid in configure mode, but cannot satisfy this test.
    if (!lease.router || !lease.dns) {
        fputs("TCP qualification requires advertised gateway and DNS\n", stderr);
        return 1;
    }
    int fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return 1;
    // The separate loopback oracle is reachable through QEMU's DHCP router.
    struct sockaddr_in peer = { .sin_family = AF_INET, .sin_port = htons(45783),
        .sin_addr.s_addr = lease.router };
    // A newly enabled NIC may take a moment to establish carrier.
    int connected = 0;
    for (int attempt = 0; attempt < 15; ++attempt) {
        if (connect(fd, (struct sockaddr *)&peer, sizeof peer) == 0) {
            connected = 1; break;
        }
        close(fd);
        sleep(1);
        fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
        if (fd < 0) return 1;
    }
    if (!connected) { perror("connect to qualification oracle"); return 1; }
    char request[] = "InfiltratorOS guest network request\n";
    const char expected[] = "Independent host network response\n";
    char response[sizeof expected - 1], extra;
    if (transfer(fd, request, sizeof request - 1, 1) ||
        shutdown(fd, SHUT_WR) ||
        transfer(fd, response, sizeof response, 0) ||
        memcmp(response, expected, sizeof response) ||
        read(fd, &extra, 1) != 0 || close(fd)) {
        fprintf(stderr, "Network oracle exchange failed\n"); return 1;
    }
    puts("INDEPENDENT_ROOT_NETWORK_PASS");
    return 0;
}
