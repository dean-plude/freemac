/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK) */
/* vmnet, as Apple's public vmnet reference describes it (freemac 1.319,
 * src/vmnet.c): a virtual machine's network interface on a shared,
 * host-only or bridged network, made by freemac's network service for
 * virtual machines (freemac-vmnet). Link with -framework vmnet. */
#ifndef _VMNET_VMNET_H_
#define _VMNET_VMNET_H_
#include <dispatch/dispatch.h>
#include <stdint.h>
#include <sys/uio.h>
#include <xpc/xpc.h>
#include <_ferry.h>
__FERRY_BEGIN

typedef enum vmnet_return_t {
    VMNET_SUCCESS = 1000,
    VMNET_FAILURE = 1001,
    VMNET_MEM_FAILURE = 1002,
    VMNET_INVALID_ARGUMENT = 1003,
    VMNET_SETUP_INCOMPLETE = 1004,
    VMNET_INVALID_ACCESS = 1005,
    VMNET_PACKET_TOO_BIG = 1006,
    VMNET_BUFFER_EXHAUSTED = 1007,
    VMNET_TOO_MANY_PACKETS = 1008,
    VMNET_SHARING_SERVICE_BUSY = 1009,
    VMNET_NOT_AUTHORIZED = 1010,
} vmnet_return_t;

typedef enum operating_modes_t {
    VMNET_HOST_MODE = 1000,
    VMNET_SHARED_MODE = 1001,
    VMNET_BRIDGED_MODE = 1002,
} operating_modes_t;

typedef uint32_t interface_event_t;
enum { VMNET_INTERFACE_PACKETS_AVAILABLE = 1 << 0 };

typedef struct vmnet_interface *interface_ref;

struct vmpktdesc {
    size_t vm_pkt_size;
    struct iovec *vm_pkt_iov;
    uint32_t vm_pkt_iovcnt;
    uint32_t vm_flags;
};

extern const char *const vmnet_operation_mode_key;
extern const char *const vmnet_shared_interface_name_key;
extern const char *const vmnet_network_identifier_key;
extern const char *const vmnet_host_ip_address_key;
extern const char *const vmnet_host_subnet_mask_key;
extern const char *const vmnet_host_ipv6_address_key;
extern const char *const vmnet_allocate_mac_address_key;
extern const char *const vmnet_mac_address_key;
extern const char *const vmnet_mtu_key;
extern const char *const vmnet_max_packet_size_key;
extern const char *const vmnet_start_address_key;
extern const char *const vmnet_end_address_key;
extern const char *const vmnet_subnet_mask_key;
extern const char *const vmnet_enable_isolation_key;
extern const char *const vmnet_nat66_prefix_key;
extern const char *const vmnet_interface_id_key;
extern const char *const vmnet_estimated_packets_available_key;
extern const char *const vmnet_read_max_packets_key;
extern const char *const vmnet_write_max_packets_key;
extern const char *const vmnet_enable_checksum_offload_key;
extern const char *const vmnet_enable_tso_key;
extern const char *const vmnet_enable_virtio_header_key;

#ifdef __BLOCKS__
interface_ref vmnet_start_interface(xpc_object_t interface_desc, dispatch_queue_t queue,
                                    void (^handler)(vmnet_return_t status, xpc_object_t interface_param));
vmnet_return_t vmnet_interface_set_event_callback(interface_ref interface, interface_event_t event_mask,
                                                  dispatch_queue_t queue,
                                                  void (^callback)(interface_event_t event, xpc_object_t event_param));
vmnet_return_t vmnet_stop_interface(interface_ref interface, dispatch_queue_t queue,
                                    void (^handler)(vmnet_return_t status));
#endif
vmnet_return_t vmnet_read(interface_ref interface, struct vmpktdesc *packets, int *pktcnt);
vmnet_return_t vmnet_write(interface_ref interface, struct vmpktdesc *packets, int *pktcnt);
xpc_object_t vmnet_copy_shared_interface_list(void);

__FERRY_END
#endif
