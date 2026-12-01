// SPDX-License-Identifier: GPL-3.0-or-later
#include "../independent/dhcp.h"
#include <arpa/inet.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    unsigned char packet[300] = {2, 1, 6};
    const unsigned char mac[] = {0x52,0x54,0,0x12,0x34,0x56};
    uint32_t xid = htonl(0x12345678);
    memcpy(packet+4, &xid, 4);
    memcpy(packet+28, mac, 6);
    const unsigned char address[] = {10,0,2,15};
    memcpy(packet+16, address, 4);
    const unsigned char options[] = {99,130,83,99,53,1,5,54,4,10,0,2,2,
        1,4,255,255,255,0,3,4,10,0,2,2,6,4,10,0,2,3,
        51,4,0,0,0x0e,0x10,255};
    memcpy(packet+236, options, sizeof options);
    struct dhcp_lease lease = {0};
    assert(dhcp_decode(packet,sizeof packet,xid,mac,&lease)==5);
    assert(lease.address==inet_addr("10.0.2.15") && lease.mask==inet_addr("255.255.255.0") &&
        lease.router==inet_addr("10.0.2.2") && lease.dns==inet_addr("10.0.2.3") && lease.seconds==3600);
    struct dhcp_lease saved=lease;
    assert(!dhcp_decode(packet,sizeof packet,xid+1,mac,&lease));
    assert(!memcmp(&saved,&lease,sizeof lease));
    for(size_t n=0;n<236+sizeof options;n++) assert(!dhcp_decode(packet,n,xid,mac,&lease));
    packet[242]=2; assert(dhcp_decode(packet,sizeof packet,xid,mac,&lease)==2);
    packet[242]=6; assert(dhcp_decode(packet,sizeof packet,xid,mac,&lease)==6);
    packet[242]=5;
    packet[252]=254; assert(!dhcp_decode(packet,sizeof packet,xid,mac,&lease));
    packet[252]=255;
    size_t end=236+sizeof options-1;
    packet[end]=53;packet[end+1]=1;packet[end+2]=5;packet[end+3]=255;
    assert(!dhcp_decode(packet,sizeof packet,xid,mac,&lease));
    // QEMU restricted networking omits both optional parameters. Also
    // exercise each omission separately and reject a present invalid value.
    const unsigned char isolated[] = {99,130,83,99,53,1,5,54,4,10,0,2,2,
        1,4,255,255,255,0,51,4,0,0,0x0e,0x10,255};
    memset(packet+236,0,sizeof packet-236);
    memcpy(packet+236,isolated,sizeof isolated);
    assert(dhcp_decode(packet,sizeof packet,xid,mac,&lease)==5);
    assert(lease.address==inet_addr("10.0.2.15") && !lease.router && !lease.dns);
    const unsigned char router_only[] = {3,4,10,0,2,2,255};
    size_t i=236+sizeof isolated-1;
    memcpy(packet+i,router_only,sizeof router_only);
    assert(dhcp_decode(packet,sizeof packet,xid,mac,&lease)==5);
    assert(lease.router==inet_addr("10.0.2.2") && !lease.dns);
    const unsigned char dns_only[] = {6,4,10,0,2,3,255};
    memcpy(packet+i,dns_only,sizeof dns_only);
    assert(dhcp_decode(packet,sizeof packet,xid,mac,&lease)==5);
    assert(!lease.router && lease.dns==inet_addr("10.0.2.3"));
    memset(packet+i+2,0,4);
    assert(!dhcp_decode(packet,sizeof packet,xid,mac,&lease));
    puts("INDEPENDENT_DHCP_WIRE_PASS");
}
