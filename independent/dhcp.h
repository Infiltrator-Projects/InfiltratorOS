// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef INFILTRATOR_DHCP_H
#define INFILTRATOR_DHCP_H
#include <stddef.h>
#include <stdint.h>

// IPv4 values are stored in network byte order, lease duration in seconds.
struct dhcp_lease {
    uint32_t address, mask, router, dns, server, seconds;
};
// Decode a BOOTP reply for our transaction and MAC. Returns the DHCP type
// (2 OFFER, 5 ACK, 6 NAK), or 0 for invalid/unrelated input. No mutation of
// the caller's lease is made on invalid input. Options are length checked.
int dhcp_decode(const unsigned char *packet, size_t size, uint32_t transaction,
                const unsigned char mac[6], struct dhcp_lease *lease);
// Acquire and apply one initial IPv4 lease to an explicitly selected NIC.
// Renewal, rebinding, release and multiple-interface policy are not yet here.
int dhcp_acquire(const char *interface, struct dhcp_lease *lease);
#endif
