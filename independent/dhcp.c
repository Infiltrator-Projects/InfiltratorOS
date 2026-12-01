// SPDX-License-Identifier: GPL-3.0-or-later
// Native DHCPv4 initial lease acquisition. No external DHCP executable,
// shell command or distribution network-manager is used.
#define _GNU_SOURCE
#include "dhcp.h"
#include <arpa/inet.h>
#include <errno.h>
#include <net/if_arp.h>
#include <net/if.h>
#include <net/route.h>
#include <poll.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define BOOTP_FIXED 240
#define PACKET_SIZE 576
#define DHCP_OFFER 2
#define DHCP_ACK 5
#define DHCP_NAK 6

static uint32_t wire32(const unsigned char *p)
{
    uint32_t value;
    memcpy(&value, p, sizeof value);
    return value;
}

static int unicast(uint32_t address)
{
    uint32_t value = ntohl(address);
    unsigned first = value >> 24;
    return first && first != 127 && first < 224;
}

int dhcp_decode(const unsigned char *packet, size_t size, uint32_t transaction,
                const unsigned char mac[6], struct dhcp_lease *lease)
{
    if (!packet || !mac || !lease || size < BOOTP_FIXED || packet[0] != 2 ||
        packet[1] != 1 || packet[2] != 6 || wire32(packet + 4) != transaction ||
        memcmp(packet + 28, mac, 6) || ntohl(wire32(packet + 236)) != 0x63825363U)
        return 0;
    struct dhcp_lease result = { .address = wire32(packet + 16) };
    unsigned seen = 0, type = 0;
    int ended = 0;
    for (size_t i = BOOTP_FIXED; i < size;) {
        unsigned code = packet[i++];
        if (code == 0) continue;
        if (code == 255) { ended = 1; break; }
        if (i == size) return 0;
        size_t len = packet[i++];
        if (len > size - i) return 0;
        unsigned bit = 0;
        switch (code) {
        case 1: bit = 1; if (len != 4) return 0; result.mask = wire32(packet+i); break;
        case 3: bit = 2; if (!len || len % 4) return 0; result.router = wire32(packet+i); break;
        case 6: bit = 4; if (!len || len % 4) return 0; result.dns = wire32(packet+i); break;
        case 51: bit = 8; if (len != 4) return 0; result.seconds = ntohl(wire32(packet+i)); break;
        case 53: bit = 16; if (len != 1) return 0; type = packet[i]; break;
        case 54: bit = 32; if (len != 4) return 0; result.server = wire32(packet+i); break;
        case 52: return 0; // overloaded options need their own bounded parser
        default: break;
        }
        if (seen & bit) return 0;
        seen |= bit;
        i += len;
    }
    if (!ended || !(seen & 16) || !(seen & 32) || !unicast(result.server)) return 0;
    if (type == DHCP_NAK) { *lease = result; return (int)type; }
    if ((type != DHCP_OFFER && type != DHCP_ACK) || !unicast(result.address)) return 0;
    if (type == DHCP_ACK) {
        uint32_t mask = ntohl(result.mask), inverted = ~mask;
        // Router and DNS are optional DHCP options. An isolated subnet can
        // legitimately supply neither; do not invent routes or resolvers.
        if ((seen & 57) != 57 || !mask || (inverted & (inverted + 1U)) ||
            !result.seconds ||
            ((seen & 2) && (!unicast(result.router) ||
                (result.address & result.mask) != (result.router & result.mask) ||
                result.address == result.router)) ||
            ((seen & 4) && !unicast(result.dns)) ||
            (inverted && ((ntohl(result.address) & inverted) == 0 ||
                          (ntohl(result.address) & inverted) == inverted))) return 0;
    }
    *lease = result;
    return (int)type;
}

static size_t make_request(unsigned char packet[PACKET_SIZE], uint32_t transaction,
                           const unsigned char mac[6], unsigned type,
                           const struct dhcp_lease *offer)
{
    memset(packet, 0, PACKET_SIZE);
    packet[0] = 1; packet[1] = 1; packet[2] = 6;
    memcpy(packet + 4, &transaction, 4);
    packet[10] = 0x80; // Request a broadcast before the address is configured.
    memcpy(packet + 28, mac, 6);
    const unsigned char cookie[] = {99, 130, 83, 99};
    memcpy(packet + 236, cookie, sizeof cookie);
    size_t i = BOOTP_FIXED;
    packet[i++] = 53; packet[i++] = 1; packet[i++] = (unsigned char)type;
    packet[i++] = 61; packet[i++] = 7; packet[i++] = 1;
    memcpy(packet + i, mac, 6); i += 6;
    if (offer) {
        packet[i++] = 50; packet[i++] = 4;
        memcpy(packet+i, &offer->address, 4); i += 4;
        packet[i++] = 54; packet[i++] = 4;
        memcpy(packet+i, &offer->server, 4); i += 4;
    }
    const unsigned char parameters[] = {55, 5, 1, 3, 6, 51, 54, 255};
    memcpy(packet+i, parameters, sizeof parameters); i += sizeof parameters;
    return i < 300 ? 300 : i;
}

static int64_t monotonic_ms(void)
{
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) return -1;
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static int exchange(int fd, uint32_t transaction, const unsigned char mac[6],
                    unsigned request, const struct dhcp_lease *offer,
                    struct dhcp_lease *result)
{
    unsigned char packet[PACKET_SIZE];
    struct sockaddr_in broadcast = { .sin_family = AF_INET, .sin_port = htons(67),
        .sin_addr.s_addr = htonl(INADDR_BROADCAST) };
    for (unsigned attempt = 0; attempt < 4; ++attempt) {
        size_t size = make_request(packet, transaction, mac, request, offer);
        if (sendto(fd, packet, size, 0, (struct sockaddr *)&broadcast,
                   sizeof broadcast) != (ssize_t)size) return -1;
        int64_t now = monotonic_ms();
        if (now < 0) return -1;
        int64_t deadline = now + 2000;
        for (;;) {
            now = monotonic_ms();
            if (now < 0) return -1;
            if (now >= deadline) break;
            struct pollfd p = { .fd = fd, .events = POLLIN };
            int ready = poll(&p, 1, (int)(deadline-now));
            if (ready < 0 && errno == EINTR) continue;
            if (ready < 0) return -1;
            if (!ready) break;
            struct sockaddr_in from = {0};
            socklen_t length = sizeof from;
            ssize_t count = recvfrom(fd, packet, sizeof packet, MSG_DONTWAIT | MSG_TRUNC,
                                     (struct sockaddr *)&from, &length);
            if (count < 0 && (errno == EAGAIN || errno == EINTR)) continue;
            if (count < 0) return -1;
            if ((size_t)count > sizeof packet || length != sizeof from ||
                from.sin_family != AF_INET || from.sin_port != htons(67)) continue;
            struct dhcp_lease lease;
            int type = dhcp_decode(packet, (size_t)count, transaction, mac, &lease);
            if (request == 1 && type == DHCP_OFFER) { *result = lease; return 0; }
            if (request == 3 && offer && (type == DHCP_NAK || type == DHCP_ACK) &&
                lease.server == offer->server) {
                if (type == DHCP_NAK) { errno = EADDRNOTAVAIL; return -1; }
                if (lease.address == offer->address) { *result = lease; return 0; }
            }
        }
    }
    errno = ETIMEDOUT;
    return -1;
}

static int address_ioctl(int fd, const char *interface, unsigned long request,
                         uint32_t address)
{
    struct ifreq ifr = {0};
    memcpy(ifr.ifr_name, interface, strlen(interface)+1);
    struct sockaddr_in value = { .sin_family = AF_INET, .sin_addr.s_addr = address };
    memcpy(&ifr.ifr_addr, &value, sizeof value);
    return ioctl(fd, request, &ifr);
}

static int install_lease(int fd, const char *interface, const struct dhcp_lease *lease)
{
    if (address_ioctl(fd, interface, SIOCSIFADDR, lease->address) ||
        address_ioctl(fd, interface, SIOCSIFNETMASK, lease->mask)) return -1;
    // An address-only lease must not install a default route.
    if (!lease->router) return 0;
    struct rtentry route = {0};
    struct sockaddr_in any = { .sin_family = AF_INET };
    struct sockaddr_in gateway = { .sin_family = AF_INET, .sin_addr.s_addr = lease->router };
    memcpy(&route.rt_dst, &any, sizeof any);
    memcpy(&route.rt_genmask, &any, sizeof any);
    memcpy(&route.rt_gateway, &gateway, sizeof gateway);
    route.rt_flags = RTF_UP | RTF_GATEWAY;
    route.rt_dev = (char *)interface;
    return ioctl(fd, SIOCADDRT, &route);
}

int dhcp_acquire(const char *interface, struct dhcp_lease *lease)
{
    if (!interface || !lease || !*interface || strlen(interface) >= IFNAMSIZ) {
        errno = EINVAL; return -1;
    }
    int fd = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, IPPROTO_UDP);
    if (fd < 0) return -1;
    int one = 1, result = -1;
    struct ifreq ifr = {0};
    memcpy(ifr.ifr_name, interface, strlen(interface)+1);
    unsigned char mac[6];
    uint32_t transaction;
    if (ioctl(fd, SIOCGIFHWADDR, &ifr) || ifr.ifr_hwaddr.sa_family != ARPHRD_ETHER) goto done;
    memcpy(mac, ifr.ifr_hwaddr.sa_data, sizeof mac);
    if (ioctl(fd, SIOCGIFFLAGS, &ifr)) goto done;
    ifr.ifr_flags |= IFF_UP;
    if (ioctl(fd, SIOCSIFFLAGS, &ifr) ||
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &one, sizeof one) ||
        setsockopt(fd, SOL_SOCKET, SO_BINDTODEVICE, interface, strlen(interface)+1)) goto done;
    struct sockaddr_in local = { .sin_family = AF_INET, .sin_port = htons(68) };
    if (bind(fd, (struct sockaddr *)&local, sizeof local) ||
        getrandom(&transaction, sizeof transaction, 0) != sizeof transaction) goto done;
    struct dhcp_lease offer, accepted;
    if (exchange(fd, transaction, mac, 1, NULL, &offer) ||
        exchange(fd, transaction, mac, 3, &offer, &accepted) ||
        install_lease(fd, interface, &accepted)) goto done;
    *lease = accepted;
    result = 0;
done: {
    int saved = errno;
    if (close(fd) && result == 0) return -1;
    errno = saved;
    return result;
}
}
