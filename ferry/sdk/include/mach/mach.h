/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * The Mach calls programs make for memory and processor figures, from the
 * Mach reference pages (host_statistics, host_info, host_page_size,
 * task_info). Only these are served. */
#ifndef _FERRY_MACH_H_
#define _FERRY_MACH_H_
#include <_ferry.h>
#include <mach/mach_time.h>
#include <mach/boolean.h>
#include <mach/machine.h>
#include <mach/message.h>
__FERRY_BEGIN
typedef int kern_return_t;
typedef uint32_t natural_t;
typedef int32_t integer_t;
typedef natural_t mach_port_t;
#define MACH_PORT_NULL ((mach_port_t)0) /* freemac 1.232 (VLC) */
typedef mach_port_t host_t;
typedef mach_port_t task_t;
typedef mach_port_t ipc_space_t;
typedef mach_port_t mach_port_name_t;
typedef mach_port_t host_name_port_t;
typedef uintptr_t vm_size_t;
typedef uint64_t mach_vm_size_t;
typedef int host_flavor_t;
typedef int task_flavor_t;
typedef integer_t *host_info_t;
typedef integer_t *host_info64_t;
typedef integer_t *task_info_t;
typedef natural_t mach_msg_type_number_t;
typedef integer_t cpu_type_t, cpu_subtype_t, cpu_threadtype_t;

#define KERN_SUCCESS 0
#define KERN_INVALID_ARGUMENT 4
#define KERN_FAILURE 5
#define KERN_NO_SPACE 3
#define KERN_RESOURCE_SHORTAGE 6
#define KERN_ABORTED 14
#define KERN_OPERATION_TIMED_OUT 49

extern mach_port_t mach_task_self_;
#define mach_task_self() mach_task_self_
#define current_task() mach_task_self()
mach_port_t mach_host_self(void);
mach_port_t mach_thread_self(void);
kern_return_t pid_for_task(mach_port_name_t task, int *pid);
kern_return_t mach_port_deallocate(ipc_space_t task, mach_port_name_t name);
kern_return_t host_page_size(host_t host, vm_size_t *size);

#define HOST_BASIC_INFO 1
#define HOST_VM_INFO 2
#define HOST_CPU_LOAD_INFO 3
#define HOST_VM_INFO64 4

#define CPU_STATE_USER 0
#define CPU_STATE_SYSTEM 1
#define CPU_STATE_IDLE 2
#define CPU_STATE_NICE 3
#define CPU_STATE_MAX 4

struct host_basic_info {
    integer_t max_cpus;
    integer_t avail_cpus;
    natural_t memory_size;
    cpu_type_t cpu_type;
    cpu_subtype_t cpu_subtype;
    cpu_threadtype_t cpu_threadtype;
    integer_t physical_cpu;
    integer_t physical_cpu_max;
    integer_t logical_cpu;
    integer_t logical_cpu_max;
    uint64_t max_mem;
} __attribute__((packed, aligned(4)));
typedef struct host_basic_info host_basic_info_data_t;
#define HOST_BASIC_INFO_COUNT ((mach_msg_type_number_t)(sizeof(host_basic_info_data_t) / sizeof(integer_t)))

struct host_cpu_load_info { natural_t cpu_ticks[CPU_STATE_MAX]; };
typedef struct host_cpu_load_info host_cpu_load_info_data_t;
#define HOST_CPU_LOAD_INFO_COUNT ((mach_msg_type_number_t)(sizeof(host_cpu_load_info_data_t) / sizeof(integer_t)))

struct vm_statistics {
    natural_t free_count, active_count, inactive_count, wire_count, zero_fill_count, reactivations, pageins,
        pageouts, faults, cow_faults, lookups, hits, purgeable_count, purges, speculative_count;
};
typedef struct vm_statistics vm_statistics_data_t;
typedef struct vm_statistics *vm_statistics_t;
#define HOST_VM_INFO_COUNT ((mach_msg_type_number_t)(sizeof(vm_statistics_data_t) / sizeof(integer_t)))

struct vm_statistics64 {
    natural_t free_count, active_count, inactive_count, wire_count;
    uint64_t zero_fill_count, reactivations, pageins, pageouts, faults, cow_faults, lookups, hits, purges;
    natural_t purgeable_count, speculative_count;
    uint64_t decompressions, compressions, swapins, swapouts;
    natural_t compressor_page_count, throttled_count, external_page_count, internal_page_count;
    uint64_t total_uncompressed_pages_in_compressor;
} __attribute__((aligned(8)));
typedef struct vm_statistics64 vm_statistics64_data_t;
typedef struct vm_statistics64 *vm_statistics64_t;
#define HOST_VM_INFO64_COUNT ((mach_msg_type_number_t)(sizeof(vm_statistics64_data_t) / sizeof(integer_t)))

kern_return_t host_info(host_t host, host_flavor_t flavor, host_info_t info, mach_msg_type_number_t *count);
kern_return_t host_statistics(host_t host, host_flavor_t flavor, host_info_t info, mach_msg_type_number_t *count);
kern_return_t host_statistics64(host_t host, host_flavor_t flavor, host_info64_t info,
                                mach_msg_type_number_t *count);

typedef struct { integer_t seconds, microseconds; } time_value_t;
#define MACH_TASK_BASIC_INFO 20
struct mach_task_basic_info {
    mach_vm_size_t virtual_size;
    mach_vm_size_t resident_size;
    mach_vm_size_t resident_size_max;
    time_value_t user_time;
    time_value_t system_time;
    integer_t policy;
    integer_t suspend_count;
} __attribute__((packed, aligned(4)));
typedef struct mach_task_basic_info mach_task_basic_info_data_t;
#define MACH_TASK_BASIC_INFO_COUNT ((mach_msg_type_number_t)(sizeof(mach_task_basic_info_data_t) / sizeof(natural_t)))
/* The older flavors (freemac OBS work): the task's size and the processor
 * time of its threads that have ended (TASK_BASIC_INFO_64, which is
 * TASK_BASIC_INFO in a 64-bit program), and that of its running threads
 * (TASK_THREAD_TIMES_INFO). OBS adds the two up for its CPU meter. */
#define TASK_THREAD_TIMES_INFO 3
#define TASK_BASIC_INFO_64 5
#define TASK_BASIC_INFO TASK_BASIC_INFO_64
typedef integer_t policy_t;
struct task_basic_info_64 {
    integer_t suspend_count;
    mach_vm_size_t virtual_size;
    mach_vm_size_t resident_size;
    time_value_t user_time;
    time_value_t system_time;
    policy_t policy;
} __attribute__((packed, aligned(4)));
typedef struct task_basic_info_64 task_basic_info_64_data_t;
typedef struct task_basic_info_64 *task_basic_info_64_t;
typedef struct task_basic_info_64 task_basic_info_data_t;
typedef struct task_basic_info_64 *task_basic_info_t;
#define TASK_BASIC_INFO_64_COUNT ((mach_msg_type_number_t)(sizeof(task_basic_info_64_data_t) / sizeof(natural_t)))
#define TASK_BASIC_INFO_COUNT TASK_BASIC_INFO_64_COUNT
struct task_thread_times_info {
    time_value_t user_time;
    time_value_t system_time;
};
typedef struct task_thread_times_info task_thread_times_info_data_t;
typedef struct task_thread_times_info *task_thread_times_info_t;
#define TASK_THREAD_TIMES_INFO_COUNT                                                                              \
    ((mach_msg_type_number_t)(sizeof(task_thread_times_info_data_t) / sizeof(natural_t)))
/* where dyld's record of the process's images is (freemac 1.NEXT) */
#define TASK_DYLD_INFO 17
#define TASK_DYLD_ALL_IMAGE_INFO_64 1
struct task_dyld_info {
    uint64_t all_image_info_addr;
    uint64_t all_image_info_size;
    integer_t all_image_info_format;
} __attribute__((packed, aligned(4)));
typedef struct task_dyld_info task_dyld_info_data_t;
#define TASK_DYLD_INFO_COUNT ((mach_msg_type_number_t)(sizeof(task_dyld_info_data_t) / sizeof(natural_t)))
kern_return_t task_info(task_t task, task_flavor_t flavor, task_info_t info, mach_msg_type_number_t *count);
/* the size of a page of memory, 4096 bytes on an Intel Mac (freemac OBS work) */
extern vm_size_t vm_page_size;
extern vm_size_t vm_page_mask;
extern int vm_page_shift;
__FERRY_END
#include <mach/semaphore.h>
#include <mach/vm_map.h>
#include <mach/mach_vm.h>
#include <mach/port.h>
#include <mach/thread_act.h>
#endif
