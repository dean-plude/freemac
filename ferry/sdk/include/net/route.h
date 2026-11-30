/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * The routing messages' numbers (route(4)): the message types, the
 * addresses each may carry, and the sysctl that lists interfaces
 * ({CTL_NET, PF_ROUTE, 0, family, NET_RT_IFLIST, index}). Ferry serves
 * the interface list; it has no routing socket or routing table. */
#ifndef _NET_ROUTE_H_
#define _NET_ROUTE_H_
#include <sys/socket.h>
#include <net/if.h>
__FERRY_BEGIN
#define RTM_VERSION 5
#define RTM_ADD 0x1
#define RTM_DELETE 0x2
#define RTM_CHANGE 0x3
#define RTM_GET 0x4
#define RTM_NEWADDR 0xc
#define RTM_DELADDR 0xd
#define RTM_IFINFO 0xe
#define RTM_NEWMADDR 0xf
#define RTM_DELMADDR 0x10
#define RTM_IFINFO2 0x12
#define RTM_NEWMADDR2 0x13

#define RTA_DST 0x1
#define RTA_GATEWAY 0x2
#define RTA_NETMASK 0x4
#define RTA_GENMASK 0x8
#define RTA_IFP 0x10
#define RTA_IFA 0x20
#define RTA_AUTHOR 0x40
#define RTA_BRD 0x80

#define RTAX_DST 0
#define RTAX_GATEWAY 1
#define RTAX_NETMASK 2
#define RTAX_GENMASK 3
#define RTAX_IFP 4
#define RTAX_IFA 5
#define RTAX_AUTHOR 6
#define RTAX_BRD 7
#define RTAX_MAX 8

#define NET_RT_DUMP 1
#define NET_RT_FLAGS 2
#define NET_RT_IFLIST 3
#define NET_RT_IFLIST2 6
__FERRY_END
#endif
