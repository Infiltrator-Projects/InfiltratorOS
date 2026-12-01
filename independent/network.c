// SPDX-License-Identifier: GPL-3.0-or-later
// Isolated QEMU network qualification service; not a general network manager.
#define _DEFAULT_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <net/if.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>

static int address(int fd, unsigned long request, const char *ip)
{
    struct ifreq interface = {0};
    struct sockaddr_in value = { .sin_family = AF_INET };
    memcpy(interface.ifr_name, "eth0", sizeof "eth0");
    if (inet_pton(AF_INET, ip, &value.sin_addr) != 1) return -1;
    memcpy(&interface.ifr_addr, &value, sizeof value);
    return ioctl(fd, request, &interface);
}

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

int main(void)
{
    // The qualification VM has one emulated Ethernet NIC and no udev renaming.
    // Addresses are QEMU's isolated user-network defaults, not host settings.
    alarm(25);
    int fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return 1;
    struct ifreq interface = {0};
    memcpy(interface.ifr_name, "eth0", sizeof "eth0");
    if (address(fd, SIOCSIFADDR, "10.0.2.15") ||
        address(fd, SIOCSIFNETMASK, "255.255.255.0") ||
        ioctl(fd, SIOCGIFFLAGS, &interface)) {
        perror("configure qualification NIC"); return 1;
    }
    interface.ifr_flags |= IFF_UP;
    if (ioctl(fd, SIOCSIFFLAGS, &interface)) {
        perror("enable qualification NIC"); return 1;
    }
    struct sockaddr_in peer = { .sin_family = AF_INET, .sin_port = htons(45783) };
    if (inet_pton(AF_INET, "10.0.2.2", &peer.sin_addr) != 1) return 1;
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
