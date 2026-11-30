/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Metal on the graphics card, steps G1 and G3 (freemac 1.NEXT):
 * compute kernels and draws run through this system's Vulkan.
 *
 * Metal here otherwise draws and computes on the processor (MTLRaster.c).
 * With FERRY_METAL_GPU=1, a dispatch or a draw first comes here: its
 * functions are translated once by ferry-gpuc (Metal -> GLSL -> SPIR-V),
 * and run on the best Vulkan device this system has (a discrete card first,
 * then one built into the processor; Mesa's software Vulkan only when asked
 * for with FERRY_METAL_GPU=any, as the tests do). The buffers stay where
 * Metal keeps them: their memory is lent to the card
 * (VK_EXT_external_memory_host), or copied there and back where a driver
 * can't do that. A dispatch runs to its end before the next command, as on
 * the processor; draws are gathered into a rendering pass that runs before
 * the next command that isn't a draw (below). Anything the translator
 * refuses, or anything here that fails, answers 0 and the processor runs it
 * as before.
 *
 * Written from the Vulkan 1.3 specification. Built without ARC. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "MTLInternal.h"
#include "MTLVk.h"

void *ferry_vk_symbol(const char *name);

/* ---- the calls --------------------------------------------------------------------- */
#define VKFN(ret, name, args) static ret(*name) args;
VKFN(VkResult, vkCreateInstance, (const VkInstanceCreateInfo *, const void *, VkInstance *))
VKFN(void *, vkGetInstanceProcAddr, (VkInstance, const char *))
VKFN(VkResult, vkEnumeratePhysicalDevices, (VkInstance, uint32_t *, VkPhysicalDevice *))
VKFN(void, vkGetPhysicalDeviceProperties, (VkPhysicalDevice, void *))
VKFN(void, vkGetPhysicalDeviceProperties2, (VkPhysicalDevice, void *))
VKFN(void, vkGetPhysicalDeviceFeatures, (VkPhysicalDevice, VkBool32 *))
VKFN(void, vkGetPhysicalDeviceQueueFamilyProperties, (VkPhysicalDevice, uint32_t *, VkQueueFamilyProperties *))
VKFN(void, vkGetPhysicalDeviceMemoryProperties, (VkPhysicalDevice, VkPhysicalDeviceMemoryProperties *))
VKFN(VkResult, vkEnumerateDeviceExtensionProperties, (VkPhysicalDevice, const char *, uint32_t *,
                                                       VkExtensionProperties *))
VKFN(VkResult, vkCreateDevice, (VkPhysicalDevice, const VkDeviceCreateInfo *, const void *, VkDevice *))
VKFN(void *, vkGetDeviceProcAddr, (VkDevice, const char *))
VKFN(void, vkGetDeviceQueue, (VkDevice, uint32_t, uint32_t, VkQueue *))
VKFN(VkResult, vkCreateShaderModule, (VkDevice, const VkShaderModuleCreateInfo *, const void *, VkShaderModule *))
VKFN(VkResult, vkCreateDescriptorSetLayout, (VkDevice, const VkDescriptorSetLayoutCreateInfo *, const void *,
                                              VkDescriptorSetLayout *))
VKFN(VkResult, vkCreatePipelineLayout, (VkDevice, const VkPipelineLayoutCreateInfo *, const void *,
                                         VkPipelineLayout *))
VKFN(VkResult, vkCreateComputePipelines, (VkDevice, uint64_t, uint32_t, const VkComputePipelineCreateInfo *,
                                           const void *, VkPipeline *))
VKFN(void, vkDestroyPipeline, (VkDevice, VkPipeline, const void *))
VKFN(VkResult, vkCreateDescriptorPool, (VkDevice, const VkDescriptorPoolCreateInfo *, const void *,
                                         VkDescriptorPool *))
VKFN(VkResult, vkResetDescriptorPool, (VkDevice, VkDescriptorPool, VkFlags))
VKFN(VkResult, vkAllocateDescriptorSets, (VkDevice, const VkDescriptorSetAllocateInfo *, VkDescriptorSet *))
VKFN(void, vkUpdateDescriptorSets, (VkDevice, uint32_t, const VkWriteDescriptorSet *, uint32_t, const void *))
VKFN(VkResult, vkCreateCommandPool, (VkDevice, const VkCommandPoolCreateInfo *, const void *, VkCommandPool *))
VKFN(VkResult, vkAllocateCommandBuffers, (VkDevice, const VkCommandBufferAllocateInfo *, VkCommandBuffer *))
VKFN(VkResult, vkResetCommandBuffer, (VkCommandBuffer, VkFlags))
VKFN(VkResult, vkBeginCommandBuffer, (VkCommandBuffer, const VkCommandBufferBeginInfo *))
VKFN(VkResult, vkEndCommandBuffer, (VkCommandBuffer))
VKFN(void, vkCmdBindPipeline, (VkCommandBuffer, int, VkPipeline))
VKFN(void, vkCmdBindDescriptorSets, (VkCommandBuffer, int, VkPipelineLayout, uint32_t, uint32_t,
                                      const VkDescriptorSet *, uint32_t, const uint32_t *))
VKFN(void, vkCmdPushConstants, (VkCommandBuffer, VkPipelineLayout, VkFlags, uint32_t, uint32_t, const void *))
VKFN(void, vkCmdDispatch, (VkCommandBuffer, uint32_t, uint32_t, uint32_t))
VKFN(void, vkCmdPipelineBarrier, (VkCommandBuffer, VkFlags, VkFlags, VkFlags, uint32_t, const VkMemoryBarrier *,
                                   uint32_t, const void *, uint32_t, const void *))
VKFN(VkResult, vkQueueSubmit, (VkQueue, uint32_t, const VkSubmitInfo *, VkFence))
VKFN(VkResult, vkCreateFence, (VkDevice, const VkFenceCreateInfo *, const void *, VkFence *))
VKFN(VkResult, vkWaitForFences, (VkDevice, uint32_t, const VkFence *, VkBool32, uint64_t))
VKFN(VkResult, vkResetFences, (VkDevice, uint32_t, const VkFence *))
VKFN(VkResult, vkCreateBuffer, (VkDevice, const VkBufferCreateInfo *, const void *, VkBuffer *))
VKFN(void, vkDestroyBuffer, (VkDevice, VkBuffer, const void *))
VKFN(void, vkGetBufferMemoryRequirements, (VkDevice, VkBuffer, VkMemoryRequirements *))
VKFN(VkResult, vkAllocateMemory, (VkDevice, const VkMemoryAllocateInfo *, const void *, VkDeviceMemory *))
VKFN(void, vkFreeMemory, (VkDevice, VkDeviceMemory, const void *))
VKFN(VkResult, vkBindBufferMemory, (VkDevice, VkBuffer, VkDeviceMemory, VkDeviceSize))
VKFN(VkResult, vkMapMemory, (VkDevice, VkDeviceMemory, VkDeviceSize, VkDeviceSize, VkFlags, void **))
VKFN(VkResult, vkGetMemoryHostPointerPropertiesEXT, (VkDevice, VkFlags, const void *,
                                                      VkMemoryHostPointerPropertiesEXT *))
/* drawing */
VKFN(VkResult, vkCreateImage, (VkDevice, const VkImageCreateInfo *, const void *, VkImage *))
VKFN(void, vkDestroyImage, (VkDevice, VkImage, const void *))
VKFN(void, vkGetImageMemoryRequirements, (VkDevice, VkImage, VkMemoryRequirements *))
VKFN(VkResult, vkBindImageMemory, (VkDevice, VkImage, VkDeviceMemory, VkDeviceSize))
VKFN(VkResult, vkCreateImageView, (VkDevice, const VkImageViewCreateInfo *, const void *, VkImageView *))
VKFN(void, vkDestroyImageView, (VkDevice, VkImageView, const void *))
VKFN(void, vkCmdCopyBufferToImage, (VkCommandBuffer, VkBuffer, VkImage, int, uint32_t, const VkBufferImageCopy *))
VKFN(void, vkCmdCopyImageToBuffer, (VkCommandBuffer, VkImage, int, VkBuffer, uint32_t, const VkBufferImageCopy *))
VKFN(VkResult, vkCreateGraphicsPipelines, (VkDevice, uint64_t, uint32_t, const VkGraphicsPipelineCreateInfo *,
                                            const void *, VkPipeline *))
VKFN(void, vkCmdBeginRendering, (VkCommandBuffer, const VkRenderingInfo *))
VKFN(void, vkCmdEndRendering, (VkCommandBuffer))
VKFN(void, vkCmdSetViewport, (VkCommandBuffer, uint32_t, uint32_t, const VkViewport *))
VKFN(void, vkCmdSetScissor, (VkCommandBuffer, uint32_t, uint32_t, const VkRect2D *))
VKFN(void, vkCmdSetBlendConstants, (VkCommandBuffer, const float *))
VKFN(void, vkCmdSetStencilReference, (VkCommandBuffer, VkFlags, uint32_t))
VKFN(void, vkCmdSetDepthBias, (VkCommandBuffer, float, float, float))
VKFN(void, vkCmdDraw, (VkCommandBuffer, uint32_t, uint32_t, uint32_t, uint32_t))
VKFN(void, vkCmdDrawIndexed, (VkCommandBuffer, uint32_t, uint32_t, uint32_t, int32_t, uint32_t))
VKFN(void, vkCmdBindIndexBuffer, (VkCommandBuffer, VkBuffer, VkDeviceSize, int))

/* ---- the device ---------------------------------------------------------------------- */
static pthread_mutex_t gpu_lock = PTHREAD_MUTEX_INITIALIZER;
static int gpu_state;            /* 0 not tried, 1 ready, -1 none */
static VkInstance inst;
static VkPhysicalDevice phys;
static VkDevice dev;
static VkQueue queue;
static uint32_t qfamily;
static int has_int64, has_host_import, has_draw, has_fill_lines, has_depth_clamp, has_quad;
static VkPhysicalDeviceMemoryProperties memprops;
static VkCommandPool cmdpool;
static VkCommandBuffer cmd, ucmd;   /* ucmd: a pass's uploads, run before it */
static VkFence fence;
static VkDescriptorPool dpool;
static char device_name[256];
static int device_type = -1;
#define HOST_PAGE 4096
#define POOL_SETS 1024

static int gpu_wanted(int *any)
{
    const char *e = getenv("FERRY_METAL_GPU");
    *any = e && !strcmp(e, "any");
    return e && (!strcmp(e, "1") || *any);
}

#define LOAD_I(n) (*(void **)&n = vkGetInstanceProcAddr(inst, #n))
#define LOAD_D(n) (*(void **)&n = vkGetDeviceProcAddr(dev, #n))

static int has_extension(VkPhysicalDevice p, const char *name)
{
    uint32_t n = 0;
    if (vkEnumerateDeviceExtensionProperties(p, NULL, &n, NULL) != VK_SUCCESS || !n) return 0;
    VkExtensionProperties *e = calloc(n, sizeof *e);
    int found = 0;
    if (e && vkEnumerateDeviceExtensionProperties(p, NULL, &n, e) == VK_SUCCESS)
        for (uint32_t i = 0; i < n && !found; i++) found = !strcmp(e[i].extensionName, name);
    free(e);
    return found;
}

static int open_device(void)
{
    int any;
    if (!gpu_wanted(&any)) return 0;
    *(void **)&vkGetInstanceProcAddr = ferry_vk_symbol("vkGetInstanceProcAddr");
    *(void **)&vkCreateInstance = ferry_vk_symbol("vkCreateInstance");
    if (!vkGetInstanceProcAddr || !vkCreateInstance) {
        mtl_log("FERRY_METAL_GPU: this system has no Vulkan (libvulkan.so.1); Metal stays on the processor");
        return 0;
    }
    VkApplicationInfo app = {VK_STRUCTURE_TYPE_APPLICATION_INFO, NULL, "Ferry Metal", 1, "Ferry", 1,
                             VK_MAKE_API_VERSION(0, 1, 3, 0)};
    VkInstanceCreateInfo ici = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, NULL, 0, &app, 0, NULL, 0, NULL};
    if (vkCreateInstance(&ici, NULL, &inst) != VK_SUCCESS) {
        mtl_log("FERRY_METAL_GPU: Vulkan didn't start; Metal stays on the processor");
        return 0;
    }
    LOAD_I(vkEnumeratePhysicalDevices);
    LOAD_I(vkGetPhysicalDeviceProperties);
    LOAD_I(vkGetPhysicalDeviceProperties2);
    LOAD_I(vkGetPhysicalDeviceFeatures);
    LOAD_I(vkGetPhysicalDeviceQueueFamilyProperties);
    LOAD_I(vkGetPhysicalDeviceMemoryProperties);
    LOAD_I(vkEnumerateDeviceExtensionProperties);
    LOAD_I(vkCreateDevice);
    LOAD_I(vkGetDeviceProcAddr);
    if (!vkEnumeratePhysicalDevices || !vkGetPhysicalDeviceProperties || !vkCreateDevice || !vkGetDeviceProcAddr)
        return 0;
    uint32_t n = 0;
    vkEnumeratePhysicalDevices(inst, &n, NULL);
    if (!n) {
        mtl_log("FERRY_METAL_GPU: Vulkan found no device; Metal stays on the processor");
        return 0;
    }
    VkPhysicalDevice *pds = calloc(n, sizeof *pds);
    if (!pds) return 0;
    vkEnumeratePhysicalDevices(inst, &n, pds);
    /* a discrete card, then one built in, then a virtual one; a device that
     * is the processor itself only when asked for */
    static const int rank[5] = {1, 3, 4, 2, 0};
    int best = -1, best_rank = 0;
    char *props = malloc(FERRY_VK_PROPERTIES_SIZE);
    if (!props) { free(pds); return 0; }
    for (uint32_t i = 0; i < n; i++) {
        memset(props, 0, FERRY_VK_PROPERTIES_SIZE);
        vkGetPhysicalDeviceProperties(pds[i], props);
        const VkPhysicalDevicePropertiesHead *h = (const void *)props;
        int t = h->deviceType >= 0 && h->deviceType <= 4 ? h->deviceType : 0;
        int r = t == VK_PHYSICAL_DEVICE_TYPE_CPU ? (any ? 1 : 0) : rank[t] + 1;
        if (r > best_rank) {
            best_rank = r;
            best = (int)i;
            snprintf(device_name, sizeof device_name, "%s", h->deviceName);
            device_type = t;
        }
    }
    free(props);
    if (best < 0) {
        mtl_log("FERRY_METAL_GPU: Vulkan has only a software device here; Metal stays on the processor "
                "(FERRY_METAL_GPU=any uses it)");
        free(pds);
        return 0;
    }
    phys = pds[best];
    free(pds);
    VkBool32 feats[FERRY_VK_FEATURES], want[FERRY_VK_FEATURES];
    memset(feats, 0, sizeof feats);
    memset(want, 0, sizeof want);
    if (vkGetPhysicalDeviceFeatures) vkGetPhysicalDeviceFeatures(phys, feats);
    has_int64 = feats[FERRY_VK_FEATURE_SHADER_INT64] != 0;
    want[FERRY_VK_FEATURE_SHADER_INT64] = has_int64;
    has_fill_lines = want[13] = feats[13] != 0;   /* fillModeNonSolid */
    has_depth_clamp = want[11] = feats[11] != 0;  /* depthClamp */
    uint32_t api = 0;
    {
        char *pp = calloc(1, FERRY_VK_PROPERTIES_SIZE);
        if (pp) {
            vkGetPhysicalDeviceProperties(phys, pp);
            api = ((VkPhysicalDevicePropertiesHead *)(void *)pp)->apiVersion;
            free(pp);
        }
    }
    /* derivatives in fragment functions need quad operations (Vulkan 1.1) */
    if (vkGetPhysicalDeviceProperties2 && api >= VK_MAKE_API_VERSION(0, 1, 1, 0)) {
        char *pp = calloc(1, FERRY_VK_PROPERTIES2_OFFSET + FERRY_VK_PROPERTIES_SIZE);
        if (pp) {
            VkPhysicalDeviceSubgroupProperties sg = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SUBGROUP_PROPERTIES, NULL, 0, 0, 0,
                                                     0};
            *(int *)pp = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2;
            *(void **)(pp + 8) = &sg;
            vkGetPhysicalDeviceProperties2(phys, pp);
            has_quad = (sg.supportedOperations & VK_SUBGROUP_FEATURE_QUAD_BIT) &&
                       (sg.supportedStages & VK_SHADER_STAGE_FRAGMENT_BIT);
            free(pp);
        }
    }
    /* drawing needs dynamic rendering: Vulkan 1.3, or 1.2 with its extension */
    int dyn_khr = 0;
    has_draw = api >= VK_MAKE_API_VERSION(0, 1, 3, 0);
    if (!has_draw && has_extension(phys, "VK_KHR_dynamic_rendering")) has_draw = dyn_khr = 1;
    uint32_t nq = 0;
    vkGetPhysicalDeviceQueueFamilyProperties(phys, &nq, NULL);
    VkQueueFamilyProperties qf[32];
    if (nq > 32) nq = 32;
    vkGetPhysicalDeviceQueueFamilyProperties(phys, &nq, qf);
    qfamily = UINT32_MAX;
    for (uint32_t i = 0; i < nq; i++)
        if (qf[i].queueFlags & VK_QUEUE_COMPUTE_BIT) { qfamily = i; break; }
    if (qfamily == UINT32_MAX) return 0;
    has_host_import = has_extension(phys, "VK_EXT_external_memory_host") &&
                      !getenv("FERRY_METAL_GPU_COPY");
    const char *exts[4];
    uint32_t next = 0;
    if (dyn_khr) {
        exts[next++] = "VK_KHR_depth_stencil_resolve";
        exts[next++] = "VK_KHR_dynamic_rendering";
    }
    if (has_host_import) {
        exts[next++] = "VK_KHR_external_memory";
        exts[next++] = "VK_EXT_external_memory_host";
    }
    float prio = 1.0f;
    VkDeviceQueueCreateInfo qci = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, NULL, 0, qfamily, 1, &prio};
    VkPhysicalDeviceDynamicRenderingFeatures dyn = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DYNAMIC_RENDERING_FEATURES, NULL,
                                                    1};
    VkDeviceCreateInfo dci = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, has_draw ? &dyn : NULL, 0, 1, &qci, 0, NULL,
                              next, exts, want};
    if (vkCreateDevice(phys, &dci, NULL, &dev) != VK_SUCCESS) {
        mtl_log("FERRY_METAL_GPU: %s didn't open; Metal stays on the processor", device_name);
        return 0;
    }
    LOAD_D(vkGetDeviceQueue); LOAD_D(vkCreateShaderModule); LOAD_D(vkCreateDescriptorSetLayout);
    LOAD_D(vkCreatePipelineLayout); LOAD_D(vkCreateComputePipelines); LOAD_D(vkDestroyPipeline);
    LOAD_D(vkCreateDescriptorPool); LOAD_D(vkResetDescriptorPool); LOAD_D(vkAllocateDescriptorSets);
    LOAD_D(vkUpdateDescriptorSets); LOAD_D(vkCreateCommandPool); LOAD_D(vkAllocateCommandBuffers);
    LOAD_D(vkResetCommandBuffer); LOAD_D(vkBeginCommandBuffer); LOAD_D(vkEndCommandBuffer);
    LOAD_D(vkCmdBindPipeline); LOAD_D(vkCmdBindDescriptorSets); LOAD_D(vkCmdPushConstants); LOAD_D(vkCmdDispatch);
    LOAD_D(vkCmdPipelineBarrier); LOAD_D(vkQueueSubmit); LOAD_D(vkCreateFence); LOAD_D(vkWaitForFences);
    LOAD_D(vkResetFences); LOAD_D(vkCreateBuffer); LOAD_D(vkDestroyBuffer); LOAD_D(vkGetBufferMemoryRequirements);
    LOAD_D(vkAllocateMemory); LOAD_D(vkFreeMemory); LOAD_D(vkBindBufferMemory); LOAD_D(vkMapMemory);
    if (has_host_import) LOAD_D(vkGetMemoryHostPointerPropertiesEXT);
    LOAD_D(vkCreateImage); LOAD_D(vkDestroyImage); LOAD_D(vkGetImageMemoryRequirements); LOAD_D(vkBindImageMemory);
    LOAD_D(vkCreateImageView); LOAD_D(vkDestroyImageView); LOAD_D(vkCmdCopyBufferToImage);
    LOAD_D(vkCmdCopyImageToBuffer); LOAD_D(vkCreateGraphicsPipelines); LOAD_D(vkCmdSetViewport);
    LOAD_D(vkCmdSetScissor); LOAD_D(vkCmdSetBlendConstants); LOAD_D(vkCmdSetStencilReference);
    LOAD_D(vkCmdSetDepthBias); LOAD_D(vkCmdDraw); LOAD_D(vkCmdDrawIndexed); LOAD_D(vkCmdBindIndexBuffer);
    if (dyn_khr) {
        *(void **)&vkCmdBeginRendering = vkGetDeviceProcAddr(dev, "vkCmdBeginRenderingKHR");
        *(void **)&vkCmdEndRendering = vkGetDeviceProcAddr(dev, "vkCmdEndRenderingKHR");
    } else {
        LOAD_D(vkCmdBeginRendering);
        LOAD_D(vkCmdEndRendering);
    }
    if (!vkCmdBeginRendering || !vkCmdEndRendering || !vkCreateGraphicsPipelines || !vkCreateImage) has_draw = 0;
    if (!vkGetMemoryHostPointerPropertiesEXT) has_host_import = 0;
    if (!vkGetDeviceQueue || !vkCreateComputePipelines || !vkQueueSubmit || !vkMapMemory || !vkCmdDispatch)
        return 0;
    vkGetDeviceQueue(dev, qfamily, 0, &queue);
    vkGetPhysicalDeviceMemoryProperties(phys, &memprops);
    VkCommandPoolCreateInfo cpi = {VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, NULL,
                                   VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT, qfamily};
    VkCommandBufferAllocateInfo cai = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, NULL, 0,
                                       VK_COMMAND_BUFFER_LEVEL_PRIMARY, 2};
    VkFenceCreateInfo fci = {VK_STRUCTURE_TYPE_FENCE_CREATE_INFO, NULL, 0};
    VkDescriptorPoolSize ps[2] = {{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 64 * POOL_SETS},
                                  {VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, 16 * POOL_SETS}};
    VkDescriptorPoolCreateInfo dpi = {VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, NULL, 0, POOL_SETS, 2, ps};
    if (vkCreateCommandPool(dev, &cpi, NULL, &cmdpool) != VK_SUCCESS) return 0;
    cai.commandPool = cmdpool;
    VkCommandBuffer two[2];
    if (vkAllocateCommandBuffers(dev, &cai, two) != VK_SUCCESS) return 0;
    cmd = two[0];
    ucmd = two[1];
    if (vkCreateFence(dev, &fci, NULL, &fence) != VK_SUCCESS) return 0;
    if (vkCreateDescriptorPool(dev, &dpi, NULL, &dpool) != VK_SUCCESS) return 0;
    mtl_log("Metal runs %s on %s (%s)", has_draw ? "compute kernels and draws" : "compute kernels", device_name,
            device_type == VK_PHYSICAL_DEVICE_TYPE_CPU ? "Vulkan in software" : "Vulkan");
    return 1;
}

static int gpu_ready(void)
{
    if (gpu_state == 0) gpu_state = open_device() ? 1 : -1;
    return gpu_state > 0;
}

static __thread int own_batch;   /* this thread holds gpu_lock for draws it batches (below) */

const char *mtl_gpu_device_name(void)
{
    if (own_batch) return device_name;
    pthread_mutex_lock(&gpu_lock);
    int ok = gpu_ready();
    pthread_mutex_unlock(&gpu_lock);
    return ok ? device_name : NULL;
}

/* ---- kernels --------------------------------------------------------------------------- */
#define MAX_PIPES 8
struct gpu_pipe {
    unsigned tpg[3];
    uint32_t tgwords[16];
    VkPipeline pipe;
    unsigned last_use;
};
struct gpu_kernel {
    int ok, told;
    VkShaderModule module;
    VkDescriptorSetLayout dsl;
    VkPipelineLayout layout;
    int nbuf, buf[FERRY_MAX_BUFFERS];
    uint32_t written;        /* buffers it stores into */
    int tgm[16], ntgm;
    int barrier;
    struct gpu_pipe pipes[MAX_PIPES];
    unsigned uses;
};

/* the numbers after "key": [ ... ] in ferry-gpuc's small JSON */
static int json_list(const char *js, const char *key, int *out, int max)
{
    char pat[64];
    snprintf(pat, sizeof pat, "\"%s\": [", key);
    const char *p = strstr(js, pat);
    if (!p) return -1;
    p += strlen(pat);
    int n = 0;
    while (*p && *p != ']') {
        char *e;
        long v = strtol(p, &e, 10);
        if (e == p) { p++; continue; }
        if (n < max) out[n++] = (int)v;
        p = e;
    }
    return n;
}

static void *read_file(const char *path, size_t *len)
{
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *p = n > 0 ? malloc((size_t)n + 1) : NULL;
    if (p && fread(p, 1, (size_t)n, f) != (size_t)n) { free(p); p = NULL; }
    fclose(f);
    if (p) { p[n] = 0; *len = (size_t)n; }
    return p;
}

static uint32_t written_mask(const char *js)
{
    int w[FERRY_MAX_BUFFERS];
    int n = json_list(js, "written", w, FERRY_MAX_BUFFERS);
    if (n < 0) return 0xffffffffu;
    uint32_t m = 0;
    for (int i = 0; i < n; i++)
        if (w[i] >= 0 && w[i] < 32) m |= 1u << w[i];
    return m;
}

static struct gpu_kernel *load_kernel(const struct mtl_fn *fn)
{
    struct gpu_kernel *k = calloc(1, sizeof *k);
    if (!k) return NULL;
    char *spv = mtl_gpu_compile(fn, NULL, 0);
    if (!spv) return k;
    char json[4200];
    snprintf(json, sizeof json, "%s.json", spv);
    size_t clen = 0, jlen = 0;
    uint32_t *code = read_file(spv, &clen);
    char *js = read_file(json, &jlen);
    free(spv);
    if (!code || !js || clen % 4) goto out;
    k->nbuf = json_list(js, "buffers", k->buf, FERRY_MAX_BUFFERS);
    k->ntgm = json_list(js, "tgmem", k->tgm, 16);
    k->written = written_mask(js);
    k->barrier = strstr(js, "\"barrier\": true") != NULL;
    if (k->nbuf < 0 || k->ntgm < 0) goto out;
    if (strstr(js, "\"int64\": true") && !has_int64) {
        if (mtl_verbose) mtl_log("%s: this card can't do 64-bit integers; it runs on the processor", device_name);
        goto out;
    }
    VkShaderModuleCreateInfo smi = {VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, NULL, 0, clen, code};
    if (vkCreateShaderModule(dev, &smi, NULL, &k->module) != VK_SUCCESS) goto out;
    VkDescriptorSetLayoutBinding b[FERRY_MAX_BUFFERS];
    for (int i = 0; i < k->nbuf; i++) {
        b[i].binding = (uint32_t)k->buf[i];
        b[i].descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
        b[i].descriptorCount = 1;
        b[i].stageFlags = VK_SHADER_STAGE_COMPUTE_BIT;
        b[i].pImmutableSamplers = NULL;
    }
    VkDescriptorSetLayoutCreateInfo dli = {VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, NULL, 0,
                                           (uint32_t)k->nbuf, b};
    if (vkCreateDescriptorSetLayout(dev, &dli, NULL, &k->dsl) != VK_SUCCESS) goto out;
    VkPushConstantRange pr = {VK_SHADER_STAGE_COMPUTE_BIT, 0, 16 + 4 * (uint32_t)(k->nbuf ? k->nbuf : 1)};
    VkPipelineLayoutCreateInfo pli = {VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, NULL, 0, 1, &k->dsl, 1, &pr};
    if (vkCreatePipelineLayout(dev, &pli, NULL, &k->layout) != VK_SUCCESS) goto out;
    k->ok = 1;
out:
    free(code);
    free(js);
    return k;
}

static VkPipeline pipeline_for(struct gpu_kernel *k, const struct mtl_dispatch *d)
{
    uint32_t words[16] = {0};
    for (int i = 0; i < k->ntgm; i++) {
        int n = k->tgm[i];
        if (n < 0 || n >= 16) return 0;
        words[n] = (uint32_t)((d->tglen[n] + 3) / 4);
        if (!words[n]) words[n] = 1;
    }
    k->uses++;
    struct gpu_pipe *slot = &k->pipes[0];
    for (int i = 0; i < MAX_PIPES; i++) {
        struct gpu_pipe *p = &k->pipes[i];
        if (p->pipe && !memcmp(p->tpg, d->tpg, sizeof p->tpg) && !memcmp(p->tgwords, words, sizeof words)) {
            p->last_use = k->uses;
            return p->pipe;
        }
        if (!p->pipe || p->last_use < slot->last_use) slot = p;
    }
    if (slot->pipe) vkDestroyPipeline(dev, slot->pipe, NULL);
    slot->pipe = 0;
    /* the threadgroup's size, then each threadgroup memory's words */
    uint32_t data[3 + 16];
    VkSpecializationMapEntry me[3 + 16];
    uint32_t ne = 0;
    for (int i = 0; i < 3; i++) {
        data[ne] = d->tpg[i];
        me[ne] = (VkSpecializationMapEntry){(uint32_t)i, 4 * ne, 4};
        ne++;
    }
    for (int i = 0; i < k->ntgm; i++) {
        data[ne] = words[k->tgm[i]];
        me[ne] = (VkSpecializationMapEntry){3 + (uint32_t)k->tgm[i], 4 * ne, 4};
        ne++;
    }
    VkSpecializationInfo si = {ne, me, 4 * ne, data};
    VkComputePipelineCreateInfo ci = {VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO, NULL, 0,
                                      {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, NULL, 0,
                                       VK_SHADER_STAGE_COMPUTE_BIT, k->module, "main", &si},
                                      k->layout, 0, -1};
    if (vkCreateComputePipelines(dev, 0, 1, &ci, NULL, &slot->pipe) != VK_SUCCESS) {
        slot->pipe = 0;
        return 0;
    }
    memcpy(slot->tpg, d->tpg, sizeof slot->tpg);
    memcpy(slot->tgwords, words, sizeof words);
    slot->last_use = k->uses;
    return slot->pipe;
}

/* ---- memory lent to the card for one dispatch -------------------------------------------- */
struct lent {
    VkBuffer buf;
    VkDeviceMemory mem;
    char *host;              /* the start of what the card sees */
    size_t len;
    void *copy;              /* where a copy was made, to copy back */
    size_t skew;             /* Metal's memory begins this far into the copy */
    int write;               /* the shader may store into it: a copy goes back */
};

#define LENT_USAGE (VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_INDEX_BUFFER_BIT)

static int find_type(uint32_t bits, VkFlags want)
{
    for (uint32_t i = 0; i < memprops.memoryTypeCount; i++)
        if ((bits & (1u << i)) && (memprops.memoryTypes[i].propertyFlags & want) == want) return (int)i;
    return -1;
}

static int lend(struct lent *l, const void *base, size_t len)
{
    memset(l, 0, sizeof *l);
    if (!len) len = 4;
    VkExternalMemoryBufferCreateInfo ext = {VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_BUFFER_CREATE_INFO, NULL,
                                            VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT};
    if (has_host_import) {
        uintptr_t a = (uintptr_t)base & ~(uintptr_t)(HOST_PAGE - 1);
        uintptr_t e = ((uintptr_t)base + len + HOST_PAGE - 1) & ~(uintptr_t)(HOST_PAGE - 1);
        VkMemoryHostPointerPropertiesEXT hp = {VK_STRUCTURE_TYPE_MEMORY_HOST_POINTER_PROPERTIES_EXT, NULL, 0};
        VkBufferCreateInfo bi = {VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, &ext, 0, e - a,
                                 LENT_USAGE, VK_SHARING_MODE_EXCLUSIVE, 0, NULL};
        if (vkGetMemoryHostPointerPropertiesEXT(dev, VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT,
                                                (void *)a, &hp) == VK_SUCCESS &&
            vkCreateBuffer(dev, &bi, NULL, &l->buf) == VK_SUCCESS) {
            VkMemoryRequirements req;
            vkGetBufferMemoryRequirements(dev, l->buf, &req);
            int t = find_type(req.memoryTypeBits & hp.memoryTypeBits, 0);
            VkImportMemoryHostPointerInfoEXT imp = {VK_STRUCTURE_TYPE_IMPORT_MEMORY_HOST_POINTER_INFO_EXT, NULL,
                                                    VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT,
                                                    (void *)a};
            VkMemoryAllocateInfo ai = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, &imp, e - a, (uint32_t)t};
            if (t >= 0 && vkAllocateMemory(dev, &ai, NULL, &l->mem) == VK_SUCCESS &&
                vkBindBufferMemory(dev, l->buf, l->mem, 0) == VK_SUCCESS) {
                l->host = (char *)a;
                l->len = e - a;
                return 1;
            }
            if (l->mem) vkFreeMemory(dev, l->mem, NULL);
            vkDestroyBuffer(dev, l->buf, NULL);
            l->mem = 0;
            l->buf = 0;
        }
    }
    /* a copy in memory the card can see, copied back afterwards */
    size_t n = (len + 255) & ~(size_t)255;
    VkBufferCreateInfo bi = {VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, NULL, 0, n + 256,
                             LENT_USAGE, VK_SHARING_MODE_EXCLUSIVE, 0, NULL};
    if (vkCreateBuffer(dev, &bi, NULL, &l->buf) != VK_SUCCESS) return 0;
    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(dev, l->buf, &req);
    int t = find_type(req.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    VkMemoryAllocateInfo ai = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, NULL, req.size, (uint32_t)t};
    void *map = NULL;
    if (t < 0 || vkAllocateMemory(dev, &ai, NULL, &l->mem) != VK_SUCCESS ||
        vkBindBufferMemory(dev, l->buf, l->mem, 0) != VK_SUCCESS ||
        vkMapMemory(dev, l->mem, 0, VK_WHOLE_SIZE, 0, &map) != VK_SUCCESS) {
        if (l->mem) vkFreeMemory(dev, l->mem, NULL);
        vkDestroyBuffer(dev, l->buf, NULL);
        memset(l, 0, sizeof *l);
        return 0;
    }
    /* keep the data at the same place within 256 bytes as in Metal's memory */
    size_t skew = (uintptr_t)base & 255;
    memcpy((char *)map + skew, base, len);
    l->copy = map;
    l->skew = skew;
    l->host = (char *)base - skew;
    l->len = len + skew;
    return 1;
}

static void give_back(struct lent *l, int copy_back)
{
    if (l->copy && copy_back && l->write)
        memcpy(l->host + l->skew, (char *)l->copy + l->skew, l->len - l->skew);
    if (l->mem) vkFreeMemory(dev, l->mem, NULL);
    if (l->buf) vkDestroyBuffer(dev, l->buf, NULL);
}

/* ---- a dispatch ---------------------------------------------------------------------------- */
int mtl_gpu_dispatch(const struct mtl_dispatch *d)
{
    int any;
    if (!gpu_wanted(&any) || !d->fn || d->fn->stage != 3) return 0;
    mtl_gpu_flush();
    pthread_mutex_lock(&gpu_lock);
    int done = 0;
    struct lent lent[FERRY_MAX_BUFFERS];
    int nlent = 0;
    if (!gpu_ready()) goto out;
    struct mtl_fn *fn = (struct mtl_fn *)d->fn;
    if (!fn->gpu) fn->gpu = load_kernel(fn);
    struct gpu_kernel *k = fn->gpu;
    if (!k || !k->ok) goto out;
    /* threads past the end of a grid that isn't whole threadgroups would
     * have to stop before a barrier: those stay on the processor for now */
    if (d->nonuniform && k->barrier) {
        for (int i = 0; i < 3; i++)
            if (d->grid[i] % d->tpg[i]) goto out;
    }
    VkPipeline pipe = pipeline_for(k, d);
    if (!pipe) goto out;
    uint32_t push[4 + FERRY_MAX_BUFFERS];
    memset(push, 0, sizeof push);
    for (int i = 0; i < 3; i++) push[i] = d->nonuniform ? d->grid[i] : d->groups[i] * d->tpg[i];
    VkDescriptorBufferInfo bi[FERRY_MAX_BUFFERS];
    VkWriteDescriptorSet wr[FERRY_MAX_BUFFERS];
    for (int i = 0; i < k->nbuf; i++) {
        int b = k->buf[i];
        const char *p = d->b.buffers[b];
        const char *base = d->bbase[b];
        size_t len = d->blen[b];
        if (!p || !base || p < base || p > base + len) goto out;
        if (!lend(&lent[nlent], base, len)) goto out;
        struct lent *l = &lent[nlent++];
        l->write = (k->written >> b) & 1;
        size_t off = (size_t)(p - l->host);
        size_t aligned = off & ~(size_t)255;
        push[4 + i] = (uint32_t)(off - aligned);
        bi[i] = (VkDescriptorBufferInfo){l->buf, aligned, VK_WHOLE_SIZE};
        wr[i] = (VkWriteDescriptorSet){VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, NULL, 0, (uint32_t)b, 0, 1,
                                       VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, NULL, &bi[i], NULL};
    }
    vkResetDescriptorPool(dev, dpool, 0);
    VkDescriptorSet set = 0;
    VkDescriptorSetAllocateInfo dai = {VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, NULL, dpool, 1, &k->dsl};
    if (vkAllocateDescriptorSets(dev, &dai, &set) != VK_SUCCESS) goto out;
    for (int i = 0; i < k->nbuf; i++) wr[i].dstSet = set;
    if (k->nbuf) vkUpdateDescriptorSets(dev, (uint32_t)k->nbuf, wr, 0, NULL);
    vkResetCommandBuffer(cmd, 0);
    VkCommandBufferBeginInfo cbi = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, NULL,
                                    VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT, NULL};
    if (vkBeginCommandBuffer(cmd, &cbi) != VK_SUCCESS) goto out;
    VkMemoryBarrier in = {VK_STRUCTURE_TYPE_MEMORY_BARRIER, NULL, VK_ACCESS_HOST_WRITE_BIT,
                          VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT};
    VkMemoryBarrier back = {VK_STRUCTURE_TYPE_MEMORY_BARRIER, NULL, VK_ACCESS_SHADER_WRITE_BIT,
                            VK_ACCESS_HOST_READ_BIT};
    vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_HOST_BIT, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0, 1, &in, 0, NULL,
                         0, NULL);
    vkCmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_COMPUTE, pipe);
    vkCmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_COMPUTE, k->layout, 0, 1, &set, 0, NULL);
    vkCmdPushConstants(cmd, k->layout, VK_SHADER_STAGE_COMPUTE_BIT, 0, 16 + 4 * (uint32_t)(k->nbuf ? k->nbuf : 1),
                       push);
    vkCmdDispatch(cmd, d->groups[0], d->groups[1], d->groups[2]);
    vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, VK_PIPELINE_STAGE_HOST_BIT, 0, 1, &back, 0,
                         NULL, 0, NULL);
    if (vkEndCommandBuffer(cmd) != VK_SUCCESS) goto out;
    VkSubmitInfo sub = {VK_STRUCTURE_TYPE_SUBMIT_INFO, NULL, 0, NULL, NULL, 1, &cmd, 0, NULL};
    vkResetFences(dev, 1, &fence);
    if (vkQueueSubmit(queue, 1, &sub, fence) != VK_SUCCESS) goto out;
    if (vkWaitForFences(dev, 1, &fence, 1, UINT64_MAX) != VK_SUCCESS) {
        mtl_log("FERRY_METAL_GPU: a kernel didn't finish on %s; Metal goes back to the processor", device_name);
        gpu_state = -1;
        goto out;
    }
    done = 1;
    if (!k->told && getenv("FERRY_METAL_GPU_VERBOSE")) {
        k->told = 1;
        mtl_log("%s ran on %s", fn->gpu_sym ? fn->gpu_sym : "a kernel", device_name);
    }
out:
    for (int i = 0; i < nlent; i++) give_back(&lent[i], done);
    pthread_mutex_unlock(&gpu_lock);
    return done;
}

/* ---- drawing (step G3) ------------------------------------------------------------------------
 * A render pipeline's vertex and fragment functions are translated once
 * (ferry-gpuc, with what the pipeline says about the vertex layout, the
 * varyings and the colors). Draws that go to the same attachments are
 * recorded into one Vulkan rendering pass: the first uploads the
 * attachments from the textures' memory, and mtl_gpu_flush (called before
 * any other command, and at the end of a command buffer) runs the pass and
 * copies the pixels back, so the textures' memory stays the one true copy
 * outside a pass. The thread that opens a pass holds gpu_lock until it
 * flushes. Anything this doesn't do yet (textures in shaders, stencil,
 * multisampling, several viewports, clip distances...) answers 0 and the
 * processor draws it, after what the card drew so far is back. */
#define MAX_GPIPES 8
#define MAX_LENT 128
#define DC_SLOT 2048         /* bytes of draw constants for one draw (binding 63) */
#define DC_VS 0              /* the vertex function's words in it (ferry-gpuc's layout) */
#define DC_FS 256            /* the fragment function's */
#define DC_SMP 80            /* sampler j's 20 bytes at DC_SMP + 5j, in each */
#define MAX_TEX 64           /* textures one pass reads */

struct gpu_gkey {
    unsigned char prim, restart, cull, winding, fill, clamp, bias, dtest, dfunc, dwrite;
};
struct gpu_gpipe {
    struct gpu_gkey key;
    VkPipeline pipe;
    unsigned last_use;
};
/* what a translated function uses (OUT.spv.json) */
struct gpu_stage {
    int nbuf, buf[FERRY_MAX_BUFFERS];
    uint32_t written;               /* buffers it stores into */
    int ntex, tex[32], texkind[32]; /* textures: 0 float, 1 int, 2 uint */
    int nsmp, smp[FERRY_MAX_SAMPLERS];
};
struct gpu_rpipe {
    int ok, told;
    VkShaderModule vsm, fsm;
    VkDescriptorSetLayout dsl;
    VkPipelineLayout layout;
    struct gpu_stage v, f;
    int ncolor;                     /* color attachments, up to the last with a format */
    int cfmt[8], dfmt;              /* their Vulkan formats */
    struct gpu_gpipe pipes[MAX_GPIPES];
    unsigned uses;
};

static int vk_format(unsigned mtl)
{
    switch (mtl) {
    case 10: return VK_FORMAT_R8_UNORM;
    case 30: return VK_FORMAT_R8G8_UNORM;
    case 70: return VK_FORMAT_R8G8B8A8_UNORM;
    case 71: return VK_FORMAT_R8G8B8A8_SRGB;
    case 80: return VK_FORMAT_B8G8R8A8_UNORM;
    case 81: return VK_FORMAT_B8G8R8A8_SRGB;
    case 25: return VK_FORMAT_R16_SFLOAT;
    case 65: return VK_FORMAT_R16G16_SFLOAT;
    case 115: return VK_FORMAT_R16G16B16A16_SFLOAT;
    case 55: return VK_FORMAT_R32_SFLOAT;
    case 105: return VK_FORMAT_R32G32_SFLOAT;
    case 125: return VK_FORMAT_R32G32B32A32_SFLOAT;
    case 53: return VK_FORMAT_R32_UINT;
    case 54: return VK_FORMAT_R32_SINT;
    case 110: return VK_FORMAT_R16G16B16A16_UNORM;
    case 90: return VK_FORMAT_A2B10G10R10_UNORM_PACK32;
    case 252: return VK_FORMAT_D32_SFLOAT;
    case 1: return VK_FORMAT_R8_UNORM;                  /* A8Unorm: its one value is alpha (the view says so) */
    case 13: return VK_FORMAT_R8_UINT;
    case 72: return VK_FORMAT_R8G8B8A8_SNORM;
    case 73: return VK_FORMAT_R8G8B8A8_UINT;
    case 20: return VK_FORMAT_R16_UNORM;
    case 23: return VK_FORMAT_R16_UINT;
    case 60: return VK_FORMAT_R16G16_UNORM;
    case 103: return VK_FORMAT_R32G32_UINT;
    case 123: return VK_FORMAT_R32G32B32A32_UINT;
    case 124: return VK_FORMAT_R32G32B32A32_SINT;
    default: return VK_FORMAT_UNDEFINED;
    }
}
static int is_int_format(unsigned mtl)
{
    return mtl == 53 || mtl == 54 || mtl == 13 || mtl == 23 || mtl == 73 || mtl == 103 || mtl == 123 || mtl == 124;
}

/* MTLBlendFactor -> VkBlendFactor; -1 for the second source's, which need a feature */
static int vk_blend_factor(unsigned f)
{
    static const signed char map[19] = {0, 1, 2, 3, 6, 7, 4, 5, 8, 9, 14, 10, 11, 12, 13, -1, -1, -1, -1};
    return f < 19 ? map[f] : -1;
}

/* a vertex or fragment function translated for this pipeline */
static VkShaderModule load_stage(const struct mtl_fn *fn, const char *const *args, int nargs, struct gpu_stage *st)
{
    char *spv = mtl_gpu_compile(fn, args, nargs);
    if (!spv) return 0;
    char json[4200];
    snprintf(json, sizeof json, "%s.json", spv);
    size_t clen = 0, jlen = 0;
    uint32_t *code = read_file(spv, &clen);
    char *js = read_file(json, &jlen);
    free(spv);
    VkShaderModule m = 0;
    if (code && js && clen % 4 == 0 && (st->nbuf = json_list(js, "buffers", st->buf, FERRY_MAX_BUFFERS)) >= 0 &&
        (st->ntex = json_list(js, "textures", st->tex, 32)) >= 0 &&
        json_list(js, "texkinds", st->texkind, 32) == st->ntex &&
        (st->nsmp = json_list(js, "samplers", st->smp, FERRY_MAX_SAMPLERS)) >= 0 &&
        !(strstr(js, "\"int64\": true") && !has_int64) && !(strstr(js, "\"quad\": true") && !has_quad)) {
        st->written = written_mask(js);
        VkShaderModuleCreateInfo smi = {VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, NULL, 0, clen, code};
        if (vkCreateShaderModule(dev, &smi, NULL, &m) != VK_SUCCESS) m = 0;
    }
    free(code);
    free(js);
    return m;
}

static const char *rpipe_refusal(const struct mtl_rpipe *p)
{
    if (!has_draw) return "this Vulkan can't draw without render passes (needs 1.3 or VK_KHR_dynamic_rendering)";
    if (!p->raster_enabled) return "rasterization is off";
    if (p->writes_mask || p->writes_stencil) return "the fragment function writes a sample mask or stencil";
    if (p->nclip) return "clip distances";
    if (p->writes_layer || p->writes_viewport) return "the vertex function picks a layer or viewport";
    if (p->alpha_to_coverage) return "alpha to coverage";
    if (p->stencil_format) return "a stencil attachment";
    if (p->depth_format && vk_format(p->depth_format) != VK_FORMAT_D32_SFLOAT) return "this depth format";
    for (int i = 0; i < 8; i++) {
        if (!p->color_formats[i]) continue;
        if (!vk_format(p->color_formats[i])) return "a color format the card path doesn't have yet";
        const struct mtl_blend *b = &p->blend[i];
        if (b->enabled && (vk_blend_factor(b->src_rgb) < 0 || vk_blend_factor(b->dst_rgb) < 0 ||
                           vk_blend_factor(b->src_a) < 0 || vk_blend_factor(b->dst_a) < 0 || b->op_rgb > 4 ||
                           b->op_a > 4))
            return "dual-source blending";
    }
    return NULL;
}

static struct gpu_rpipe *load_rpipe(const struct mtl_rpipe *p)
{
    struct gpu_rpipe *g = calloc(1, sizeof *g);
    if (!g) return NULL;
    const char *why = rpipe_refusal(p);
    if (why) {
        if (getenv("FERRY_METAL_GPU_VERBOSE")) mtl_log("a render pipeline draws on the processor: %s", why);
        return g;
    }
    /* the varyings' interpolation, as both functions lay them out */
    char interp[260];
    int nv = p->nvary < 256 ? (p->nvary > 0 ? p->nvary : 0) : 256;
    for (int i = 0; i < nv; i++)
        interp[i] = p->interp[i] == FERRY_I_FLAT ? 'f' : p->interp[i] == FERRY_I_NO_PERSPECTIVE ? 'n' : 'p';
    interp[nv] = 0;
    const char *args[72];
    char abuf[64][24];
    int na = 0, nb = 0;
    args[na++] = "--interp";
    args[na++] = interp;
    uint32_t layouts = 0;
    for (int a = 0; a < 31; a++) {
        if (!(p->vd.nattr_used & (1u << a))) continue;
        const struct mtl_vattr *at = &p->vd.attr[a];
        if (at->buffer >= 31 || nb >= 62) return g;
        snprintf(abuf[nb], sizeof abuf[nb], "%d:%u:%u:%u", a, at->format, at->offset, at->buffer);
        args[na++] = "--vattr";
        args[na++] = abuf[nb++];
        layouts |= 1u << at->buffer;
    }
    for (int b = 0; b < 31; b++) {
        if (!(layouts & (1u << b))) continue;
        if (nb >= 62 || na > 68) return g;
        snprintf(abuf[nb], sizeof abuf[nb], "%d:%u:%u", b, p->vd.layout[b].step, p->vd.layout[b].rate);
        args[na++] = "--vlayout";
        args[na++] = abuf[nb++];
    }
    g->vsm = load_stage(p->vs, args, na, &g->v);
    if (!g->vsm) return g;
    if (p->fs) {
        char map[64 * 12], colors[64];
        int m = 0, c = 0;
        map[0] = colors[0] = 0;
        for (int i = 0; i < 64; i++) m += snprintf(map + m, sizeof map - (size_t)m, "%s%d", i ? "," : "", p->stage_in_map[i]);
        for (int i = 0; i < 8; i++)
            c += snprintf(colors + c, sizeof colors - (size_t)c, "%s%d", i ? "," : "",
                          p->color_formats[i] ? p->color_kind[i] : -1);
        const char *fargs[8] = {"--interp", interp, "--map", map, "--colors", colors, "--depth"};
        g->fsm = load_stage(p->fs, fargs, p->writes_depth ? 7 : 6, &g->f);
        if (!g->fsm) return g;
    }
    if (g->v.ntex + g->f.ntex > 16) return g;   /* the pool's share for one draw */
    VkDescriptorSetLayoutBinding b[2 * FERRY_MAX_BUFFERS + 2 * 32 + 1];
    uint32_t n = 0;
    for (int i = 0; i < g->v.nbuf; i++)
        b[n++] = (VkDescriptorSetLayoutBinding){(uint32_t)g->v.buf[i], VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1,
                                                VK_SHADER_STAGE_VERTEX_BIT, NULL};
    for (int i = 0; i < g->f.nbuf; i++)
        b[n++] = (VkDescriptorSetLayoutBinding){32 + (uint32_t)g->f.buf[i], VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1,
                                                VK_SHADER_STAGE_FRAGMENT_BIT, NULL};
    for (int i = 0; i < g->v.ntex; i++)
        b[n++] = (VkDescriptorSetLayoutBinding){64 + (uint32_t)g->v.tex[i], VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, 1,
                                                VK_SHADER_STAGE_VERTEX_BIT, NULL};
    for (int i = 0; i < g->f.ntex; i++)
        b[n++] = (VkDescriptorSetLayoutBinding){96 + (uint32_t)g->f.tex[i], VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, 1,
                                                VK_SHADER_STAGE_FRAGMENT_BIT, NULL};
    b[n++] = (VkDescriptorSetLayoutBinding){63, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1,
                                            VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT, NULL};
    VkDescriptorSetLayoutCreateInfo dli = {VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, NULL, 0, n, b};
    if (vkCreateDescriptorSetLayout(dev, &dli, NULL, &g->dsl) != VK_SUCCESS) return g;
    VkPipelineLayoutCreateInfo pli = {VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, NULL, 0, 1, &g->dsl, 0, NULL};
    if (vkCreatePipelineLayout(dev, &pli, NULL, &g->layout) != VK_SUCCESS) return g;
    for (int i = 0; i < 8; i++) {
        g->cfmt[i] = vk_format(p->color_formats[i]);
        if (p->color_formats[i]) g->ncolor = i + 1;
    }
    g->dfmt = p->depth_format ? VK_FORMAT_D32_SFLOAT : VK_FORMAT_UNDEFINED;
    g->ok = 1;
    return g;
}

static VkPipeline gpipeline_for(struct gpu_rpipe *g, const struct mtl_rpipe *p, const struct gpu_gkey *key)
{
    g->uses++;
    struct gpu_gpipe *slot = &g->pipes[0];
    for (int i = 0; i < MAX_GPIPES; i++) {
        struct gpu_gpipe *q = &g->pipes[i];
        if (q->pipe && !memcmp(&q->key, key, sizeof *key)) {
            q->last_use = g->uses;
            return q->pipe;
        }
        if (!q->pipe || q->last_use < slot->last_use) slot = q;
    }
    if (slot->pipe) vkDestroyPipeline(dev, slot->pipe, NULL);
    slot->pipe = 0;
    VkPipelineShaderStageCreateInfo stages[2] = {
        {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, NULL, 0, VK_SHADER_STAGE_VERTEX_BIT, g->vsm, "main",
         NULL},
        {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, NULL, 0, VK_SHADER_STAGE_FRAGMENT_BIT, g->fsm, "main",
         NULL}};
    VkPipelineVertexInputStateCreateInfo vi = {VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO, NULL, 0, 0,
                                               NULL, 0, NULL};
    VkPipelineInputAssemblyStateCreateInfo ia = {VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO, NULL, 0,
                                                 key->prim, key->restart};
    VkPipelineViewportStateCreateInfo vp = {VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO, NULL, 0, 1, NULL, 1,
                                            NULL};
    /* Metal's clockwise is clockwise on the screen, as Vulkan's is once
     * the vertex function's y is turned over (ferry-gpuc does that) */
    VkPipelineRasterizationStateCreateInfo rs = {
        VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO, NULL, 0, key->clamp, 0,
        key->fill ? VK_POLYGON_MODE_LINE : VK_POLYGON_MODE_FILL, key->cull,
        key->winding ? VK_FRONT_FACE_COUNTER_CLOCKWISE : VK_FRONT_FACE_CLOCKWISE, key->bias, 0, 0, 0, 1.0f};
    VkPipelineMultisampleStateCreateInfo ms = {VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO, NULL, 0,
                                               VK_SAMPLE_COUNT_1_BIT, 0, 0, NULL, 0, 0};
    VkPipelineDepthStencilStateCreateInfo ds;
    memset(&ds, 0, sizeof ds);
    ds.sType = VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO;
    ds.depthTestEnable = key->dtest;
    ds.depthWriteEnable = key->dwrite;
    ds.depthCompareOp = key->dfunc;
    ds.maxDepthBounds = 1;
    VkPipelineColorBlendAttachmentState cb[8];
    memset(cb, 0, sizeof cb);
    for (int i = 0; i < g->ncolor; i++) {
        const struct mtl_blend *b = &p->blend[i];
        unsigned m = b->write_mask;
        /* Metal's mask is red 8, green 4, blue 2, alpha 1; Vulkan's the other way round */
        cb[i].colorWriteMask = ((m & 8) ? 1 : 0) | ((m & 4) ? 2 : 0) | ((m & 2) ? 4 : 0) | ((m & 1) ? 8 : 0);
        if (b->enabled && p->color_formats[i] && !is_int_format(p->color_formats[i])) {
            cb[i].blendEnable = 1;
            cb[i].srcColorBlendFactor = vk_blend_factor(b->src_rgb);
            cb[i].dstColorBlendFactor = vk_blend_factor(b->dst_rgb);
            cb[i].colorBlendOp = b->op_rgb;
            cb[i].srcAlphaBlendFactor = vk_blend_factor(b->src_a);
            cb[i].dstAlphaBlendFactor = vk_blend_factor(b->dst_a);
            cb[i].alphaBlendOp = b->op_a;
        }
    }
    VkPipelineColorBlendStateCreateInfo cbs = {VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO, NULL, 0, 0, 0,
                                               (uint32_t)g->ncolor, cb, {0, 0, 0, 0}};
    static const int dyn[4] = {VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR, VK_DYNAMIC_STATE_DEPTH_BIAS,
                               VK_DYNAMIC_STATE_BLEND_CONSTANTS};
    VkPipelineDynamicStateCreateInfo dys = {VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO, NULL, 0, 4, dyn};
    VkPipelineRenderingCreateInfo ri = {VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO, NULL, 0,
                                        (uint32_t)g->ncolor, g->cfmt, g->dfmt, VK_FORMAT_UNDEFINED};
    VkGraphicsPipelineCreateInfo ci = {VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
                                       &ri, 0, g->fsm ? 2 : 1, stages, &vi, &ia, NULL, &vp, &rs, &ms, &ds, &cbs, &dys,
                                       g->layout, 0, 0, 0, -1};
    if (vkCreateGraphicsPipelines(dev, 0, 1, &ci, NULL, &slot->pipe) != VK_SUCCESS) {
        slot->pipe = 0;
        return 0;
    }
    slot->key = *key;
    slot->last_use = g->uses;
    return slot->pipe;
}

/* one attachment of the pass: an image on the card and a buffer to load and store it through */
struct gpu_att {
    struct __ferry_tex *tex;
    unsigned level, slice;
    VkImage img;
    VkDeviceMemory imem;
    VkImageView view;
    VkBuffer sbuf;
    VkDeviceMemory smem;
    char *smap;
    int aspect;
};
/* a texture a pass's draws read: its pixels on the card for the pass */
struct gpu_tex {
    const struct __ferry_tex *t;
    VkImage img;
    VkDeviceMemory imem;
    VkImageView view;
    VkBuffer sbuf;
    VkDeviceMemory smem;
};
static struct {
    int open;
    struct mtl_target rt;
    unsigned w, h;
    struct gpu_att att[9];          /* colors, then depth */
    int ncolor, has_depth;
    struct gpu_tex tex[MAX_TEX];
    int ntex;
    struct lent lent[MAX_LENT];
    int nlent;
    int ndraws;
} B;
static VkBuffer dcbuf;
static VkDeviceMemory dcmem;
static uint32_t *dcmap;

static int host_buffer(size_t size, VkFlags usage, VkBuffer *buf, VkDeviceMemory *mem, void **map)
{
    VkBufferCreateInfo bi = {VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, NULL, 0, size, usage, VK_SHARING_MODE_EXCLUSIVE, 0,
                             NULL};
    *buf = 0;
    *mem = 0;
    if (vkCreateBuffer(dev, &bi, NULL, buf) != VK_SUCCESS) return 0;
    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(dev, *buf, &req);
    int t = find_type(req.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    VkMemoryAllocateInfo ai = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, NULL, req.size, (uint32_t)t};
    if (t >= 0 && vkAllocateMemory(dev, &ai, NULL, mem) == VK_SUCCESS &&
        vkBindBufferMemory(dev, *buf, *mem, 0) == VK_SUCCESS && vkMapMemory(dev, *mem, 0, VK_WHOLE_SIZE, 0, map) == VK_SUCCESS)
        return 1;
    if (*mem) vkFreeMemory(dev, *mem, NULL);
    vkDestroyBuffer(dev, *buf, NULL);
    *buf = 0;
    *mem = 0;
    return 0;
}

static void free_att(struct gpu_att *a)
{
    if (a->view) vkDestroyImageView(dev, a->view, NULL);
    if (a->img) vkDestroyImage(dev, a->img, NULL);
    if (a->imem) vkFreeMemory(dev, a->imem, NULL);
    if (a->sbuf) vkDestroyBuffer(dev, a->sbuf, NULL);
    if (a->smem) vkFreeMemory(dev, a->smem, NULL);
    memset(a, 0, sizeof *a);
}

/* can the card draw into this attachment? */
static int att_ok(const struct mtl_attachment *a, unsigned w, unsigned h, int depth)
{
    const struct __ferry_tex *t = a->tex;
    if (!t || !t->f || t->samples > 1 || a->level >= t->levels || a->plane) return 0;
    if (t->type != 2 && t->type != 3 && t->type != 5 && t->type != 6) return 0;   /* 2D, 2D array, cube (array) */
    if (t->lw[a->level] < w || t->lh[a->level] < h) return 0;
    int f = vk_format(t->f->fmt);
    return f && (f == VK_FORMAT_D32_SFLOAT) == depth;
}

static int make_att(struct gpu_att *a, const struct mtl_attachment *src, unsigned w, unsigned h, int depth)
{
    memset(a, 0, sizeof *a);
    a->tex = src->tex;
    a->level = src->level;
    a->slice = src->slice;
    a->aspect = depth ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT;
    int fmt = vk_format(a->tex->f->fmt);
    VkImageCreateInfo ii = {VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, NULL, 0, VK_IMAGE_TYPE_2D, fmt, {w, h, 1}, 1, 1,
                            VK_SAMPLE_COUNT_1_BIT, VK_IMAGE_TILING_OPTIMAL,
                            (depth ? VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT : VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) |
                                VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
                            VK_SHARING_MODE_EXCLUSIVE, 0, NULL, VK_IMAGE_LAYOUT_UNDEFINED};
    if (vkCreateImage(dev, &ii, NULL, &a->img) != VK_SUCCESS) { a->img = 0; return 0; }
    VkMemoryRequirements req;
    vkGetImageMemoryRequirements(dev, a->img, &req);
    int t = find_type(req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    if (t < 0) t = find_type(req.memoryTypeBits, 0);
    VkMemoryAllocateInfo ai = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, NULL, req.size, (uint32_t)t};
    if (t < 0 || vkAllocateMemory(dev, &ai, NULL, &a->imem) != VK_SUCCESS) { a->imem = 0; return 0; }
    if (vkBindImageMemory(dev, a->img, a->imem, 0) != VK_SUCCESS) return 0;
    VkImageViewCreateInfo vi = {VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, NULL, 0, a->img, VK_IMAGE_VIEW_TYPE_2D, fmt,
                                {0, 0, 0, 0}, {(VkFlags)a->aspect, 0, 1, 0, 1}};
    if (vkCreateImageView(dev, &vi, NULL, &a->view) != VK_SUCCESS) { a->view = 0; return 0; }
    size_t bpp = a->tex->f->bpp, row = (size_t)w * bpp;
    void *map = NULL;
    if (!host_buffer(row * h, VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT, &a->sbuf, &a->smem,
                     &map))
        return 0;
    a->smap = map;
    const struct __ferry_tex *tx = a->tex;
    for (unsigned y = 0; y < h; y++) memcpy(a->smap + y * row, mtl_texel(tx, 0, y, 0, a->slice, a->level), row);
    return 1;
}

static void image_barrier(const struct gpu_att *a, VkFlags src, VkFlags dst, int from, int to)
{
    VkImageMemoryBarrier b = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER, NULL, src, dst, from, to, UINT32_MAX, UINT32_MAX,
                              a->img, {(VkFlags)a->aspect, 0, 1, 0, 1}};
    vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, NULL, 0,
                         NULL, 1, &b);
}

static void all_barrier(VkFlags src, VkFlags dst)
{
    VkMemoryBarrier m = {VK_STRUCTURE_TYPE_MEMORY_BARRIER, NULL, src, dst};
    vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT | VK_PIPELINE_STAGE_HOST_BIT,
                         VK_PIPELINE_STAGE_ALL_COMMANDS_BIT | VK_PIPELINE_STAGE_HOST_BIT, 0, 1, &m, 0, NULL, 0, NULL);
}

static void close_batch(int run);

static int open_batch(const struct mtl_target *rt)
{
    memset(&B, 0, sizeof B);
    B.rt = *rt;
    B.w = rt->width;
    B.h = rt->height;
    if (!B.w || !B.h || rt->stencil.tex) return 0;
    for (int i = 0; i < 8; i++)
        if (rt->color[i].tex) {
            if (!att_ok(&rt->color[i], B.w, B.h, 0)) return 0;
            B.ncolor = i + 1;
        }
    if (rt->depth.tex && !att_ok(&rt->depth, B.w, B.h, 1)) return 0;
    if (!dcbuf) {
        void *map = NULL;
        if (!host_buffer((size_t)DC_SLOT * POOL_SETS, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT, &dcbuf, &dcmem, &map))
            return 0;
        dcmap = map;
    }
    vkResetDescriptorPool(dev, dpool, 0);
    vkResetCommandBuffer(cmd, 0);
    VkCommandBufferBeginInfo cbi = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, NULL,
                                    VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT, NULL};
    vkResetCommandBuffer(ucmd, 0);
    if (vkBeginCommandBuffer(cmd, &cbi) != VK_SUCCESS) return 0;
    if (vkBeginCommandBuffer(ucmd, &cbi) != VK_SUCCESS) {
        vkEndCommandBuffer(cmd);
        return 0;
    }
    B.open = 1;     /* from here on close_batch cleans up */
    for (int i = 0; i < 9; i++) {
        const struct mtl_attachment *src = i < 8 ? &rt->color[i] : &rt->depth;
        if (!src->tex) continue;
        if (!make_att(&B.att[i], src, B.w, B.h, i == 8)) {
            close_batch(0);
            return 0;
        }
        if (i == 8) B.has_depth = 1;
        image_barrier(&B.att[i], 0, VK_ACCESS_MEMORY_WRITE_BIT, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_GENERAL);
        VkBufferImageCopy c = {0, 0, 0, {(VkFlags)B.att[i].aspect, 0, 0, 1}, {0, 0, 0}, {B.w, B.h, 1}};
        vkCmdCopyBufferToImage(cmd, B.att[i].sbuf, B.att[i].img, VK_IMAGE_LAYOUT_GENERAL, 1, &c);
    }
    all_barrier(VK_ACCESS_HOST_WRITE_BIT | VK_ACCESS_MEMORY_WRITE_BIT,
                VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT);
    VkRenderingAttachmentInfo ca[8], da;
    memset(ca, 0, sizeof ca);
    memset(&da, 0, sizeof da);
    for (int i = 0; i < B.ncolor; i++) {
        ca[i].sType = VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO;
        ca[i].imageView = B.att[i].view;
        ca[i].imageLayout = VK_IMAGE_LAYOUT_GENERAL;
        ca[i].loadOp = VK_ATTACHMENT_LOAD_OP_LOAD;
        ca[i].storeOp = VK_ATTACHMENT_STORE_OP_STORE;
    }
    if (B.has_depth) {
        da = ca[0];
        da.sType = VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO;
        da.imageView = B.att[8].view;
        da.imageLayout = VK_IMAGE_LAYOUT_GENERAL;
        da.loadOp = VK_ATTACHMENT_LOAD_OP_LOAD;
        da.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
    }
    VkRenderingInfo ri = {VK_STRUCTURE_TYPE_RENDERING_INFO, NULL, 0, {{0, 0}, {B.w, B.h}}, 1, 0, (uint32_t)B.ncolor,
                          ca, B.has_depth ? &da : NULL, NULL};
    vkCmdBeginRendering(cmd, &ri);
    return 1;
}

/* run the pass (run) and put its pixels and the buffers it wrote back */
static void close_batch(int run)
{
    if (!B.open) return;
    int done = 0;
    if (run) {
        vkCmdEndRendering(cmd);
        all_barrier(VK_ACCESS_MEMORY_WRITE_BIT, VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT);
        for (int i = 0; i < 9; i++) {
            if (!B.att[i].img) continue;
            VkBufferImageCopy c = {0, 0, 0, {(VkFlags)B.att[i].aspect, 0, 0, 1}, {0, 0, 0}, {B.w, B.h, 1}};
            vkCmdCopyImageToBuffer(cmd, B.att[i].img, VK_IMAGE_LAYOUT_GENERAL, B.att[i].sbuf, 1, &c);
        }
        all_barrier(VK_ACCESS_MEMORY_WRITE_BIT, VK_ACCESS_HOST_READ_BIT);
        /* the textures' uploads, then the pass: the barrier ends the uploads
         * before anything after them in the queue */
        VkMemoryBarrier up = {VK_STRUCTURE_TYPE_MEMORY_BARRIER, NULL, VK_ACCESS_MEMORY_WRITE_BIT,
                              VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT};
        vkCmdPipelineBarrier(ucmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 1, &up, 0,
                             NULL, 0, NULL);
        VkCommandBuffer both[2] = {ucmd, cmd};
        VkSubmitInfo sub = {VK_STRUCTURE_TYPE_SUBMIT_INFO, NULL, 0, NULL, NULL, 2, both, 0, NULL};
        vkResetFences(dev, 1, &fence);
        if (vkEndCommandBuffer(ucmd) == VK_SUCCESS && vkEndCommandBuffer(cmd) == VK_SUCCESS &&
            vkQueueSubmit(queue, 1, &sub, fence) == VK_SUCCESS &&
            vkWaitForFences(dev, 1, &fence, 1, UINT64_MAX) == VK_SUCCESS)
            done = 1;
        else {
            mtl_log("FERRY_METAL_GPU: %d draws didn't finish on %s; Metal goes back to the processor", B.ndraws,
                    device_name);
            gpu_state = -1;
        }
    } else {
        vkEndCommandBuffer(ucmd);
        vkEndCommandBuffer(cmd);
    }
    for (int i = 0; i < B.ntex; i++) {
        struct gpu_tex *t = &B.tex[i];
        if (t->view) vkDestroyImageView(dev, t->view, NULL);
        if (t->img) vkDestroyImage(dev, t->img, NULL);
        if (t->imem) vkFreeMemory(dev, t->imem, NULL);
        if (t->sbuf) vkDestroyBuffer(dev, t->sbuf, NULL);
        if (t->smem) vkFreeMemory(dev, t->smem, NULL);
    }
    B.ntex = 0;
    for (int i = 0; i < 9; i++) {
        struct gpu_att *a = &B.att[i];
        if (done && a->smap) {
            size_t row = (size_t)B.w * a->tex->f->bpp;
            for (unsigned y = 0; y < B.h; y++) memcpy(mtl_texel(a->tex, 0, y, 0, a->slice, a->level), a->smap + y * row, row);
        }
        free_att(a);
    }
    for (int i = 0; i < B.nlent; i++) give_back(&B.lent[i], done);
    if (done && B.ndraws && getenv("FERRY_METAL_GPU_VERBOSE") && mtl_verbose)
        mtl_log("%d draws ran on %s", B.ndraws, device_name);
    B.open = 0;
    B.nlent = 0;
    B.ndraws = 0;
}

void mtl_gpu_flush(void)
{
    if (!own_batch) return;
    close_batch(1);
    own_batch = 0;
    pthread_mutex_unlock(&gpu_lock);
}

/* memory lent to the card for the rest of the pass: one loan for each buffer */
static struct lent *lend_in_batch(const char *base, size_t len)
{
    for (int i = 0; i < B.nlent; i++) {
        struct lent *l = &B.lent[i];
        if (base >= l->host + l->skew && base + len <= l->host + l->len) return l;
    }
    if (B.nlent >= MAX_LENT || !lend(&B.lent[B.nlent], base, len)) return NULL;
    return &B.lent[B.nlent++];
}

/* the buffers of one stage: descriptors and the bias of each in the draw constants */
static int bind_stage(const struct mtl_bindings *b, const int *used, int n, uint32_t written, uint32_t binding0,
                      uint32_t *dc,
                      VkDescriptorBufferInfo *bi, VkWriteDescriptorSet *wr, uint32_t *nw)
{
    for (int i = 0; i < n; i++) {
        int k = used[i];
        const char *p = b->buffers[k], *base = b->base[k];
        size_t len = b->len[k];
        if (!p || !base || p < base || p > base + len) return 0;
        struct lent *l = lend_in_batch(base, len);
        if (!l) return 0;
        if ((written >> k) & 1) l->write = 1;
        size_t off = (size_t)(p - l->host), aligned = off & ~(size_t)255;
        dc[4 + k] = (uint32_t)(off - aligned);
        bi[*nw] = (VkDescriptorBufferInfo){l->buf, aligned, VK_WHOLE_SIZE};
        wr[*nw] = (VkWriteDescriptorSet){VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, NULL, 0, binding0 + (uint32_t)k, 0, 1,
                                         VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, NULL, &bi[*nw], NULL};
        (*nw)++;
    }
    return 1;
}

/* MTLTextureSwizzle (zero, one, red...) to Vulkan's, over what the format holds */
static int vk_swizzle(const struct __ferry_tex *t, int i)
{
    static const int plain[4] = {VK_COMPONENT_SWIZZLE_R, VK_COMPONENT_SWIZZLE_R + 1, VK_COMPONENT_SWIZZLE_R + 2,
                                 VK_COMPONENT_SWIZZLE_A};
    static const int alpha[4] = {VK_COMPONENT_SWIZZLE_ZERO, VK_COMPONENT_SWIZZLE_ZERO, VK_COMPONENT_SWIZZLE_ZERO,
                                 VK_COMPONENT_SWIZZLE_R};
    const int *base = t->f->fmt == 1 ? alpha : plain;
    unsigned s = t->identity_swz ? (unsigned)i + 2 : t->swz[i];
    return s == 0 ? VK_COMPONENT_SWIZZLE_ZERO : s == 1 ? VK_COMPONENT_SWIZZLE_ONE : base[(s - 2) & 3];
}

/* a texture the pass's draws read, uploaded once for the pass (on ucmd) */
static VkImageView texture_view(const struct __ferry_tex *t, int kind, const char **why)
{
    for (int i = 0; i < B.ntex; i++)
        if (B.tex[i].t == t) return B.tex[i].view;
    *why = "a texture of a kind the card path doesn't read yet";
    if (!t || !t->f || (t->type != 2 && t->type != 3) || t->samples > 1 || !t->levels || !t->layers) return 0;
    int fmt = vk_format(t->f->fmt);
    if (!fmt || fmt == VK_FORMAT_D32_SFLOAT || (kind != 0) != is_int_format(t->f->fmt)) return 0;
    *why = "a texture that is also drawn into";
    for (int i = 0; i < 9; i++)
        if (B.att[i].tex == t) return 0;
    *why = "too many textures in one pass";
    if (B.ntex >= MAX_TEX) return 0;
    *why = "Vulkan didn't make a texture";
    struct gpu_tex *g = &B.tex[B.ntex++];
    memset(g, 0, sizeof *g);
    g->t = t;
    VkImageCreateInfo ii = {VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, NULL, 0, VK_IMAGE_TYPE_2D, fmt, {t->w, t->h, 1},
                            t->levels, t->layers, VK_SAMPLE_COUNT_1_BIT, VK_IMAGE_TILING_OPTIMAL,
                            VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT, VK_SHARING_MODE_EXCLUSIVE, 0,
                            NULL, VK_IMAGE_LAYOUT_UNDEFINED};
    if (vkCreateImage(dev, &ii, NULL, &g->img) != VK_SUCCESS) { g->img = 0; return 0; }
    VkMemoryRequirements req;
    vkGetImageMemoryRequirements(dev, g->img, &req);
    int mt = find_type(req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    if (mt < 0) mt = find_type(req.memoryTypeBits, 0);
    VkMemoryAllocateInfo ai = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, NULL, req.size, (uint32_t)mt};
    if (mt < 0 || vkAllocateMemory(dev, &ai, NULL, &g->imem) != VK_SUCCESS) { g->imem = 0; return 0; }
    if (vkBindImageMemory(dev, g->img, g->imem, 0) != VK_SUCCESS) return 0;
    VkImageViewCreateInfo vi = {VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, NULL, 0, g->img, VK_IMAGE_VIEW_TYPE_2D_ARRAY,
                                fmt, {vk_swizzle(t, 0), vk_swizzle(t, 1), vk_swizzle(t, 2), vk_swizzle(t, 3)},
                                {VK_IMAGE_ASPECT_COLOR_BIT, 0, t->levels, 0, t->layers}};
    if (vkCreateImageView(dev, &vi, NULL, &g->view) != VK_SUCCESS) { g->view = 0; return 0; }
    /* every level's layers, packed, through one buffer */
    size_t bpp = t->f->bpp, total = 0;
    for (unsigned l = 0; l < t->levels; l++) total += (size_t)t->lw[l] * t->lh[l] * bpp * t->layers;
    void *map = NULL;
    if (!host_buffer(total, VK_BUFFER_USAGE_TRANSFER_SRC_BIT, &g->sbuf, &g->smem, &map)) return 0;
    VkBufferImageCopy c[MTL_MAX_LEVELS];
    size_t at = 0;
    for (unsigned l = 0; l < t->levels; l++) {
        size_t row = (size_t)t->lw[l] * bpp;
        c[l] = (VkBufferImageCopy){at, 0, 0, {VK_IMAGE_ASPECT_COLOR_BIT, l, 0, t->layers}, {0, 0, 0},
                                   {t->lw[l], t->lh[l], 1}};
        for (unsigned layer = 0; layer < t->layers; layer++)
            for (unsigned y = 0; y < t->lh[l]; y++, at += row) memcpy((char *)map + at, mtl_texel(t, 0, y, 0, layer, l), row);
    }
    VkImageMemoryBarrier b = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER, NULL, 0, VK_ACCESS_MEMORY_WRITE_BIT,
                              VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_GENERAL, UINT32_MAX, UINT32_MAX, g->img,
                              {VK_IMAGE_ASPECT_COLOR_BIT, 0, t->levels, 0, t->layers}};
    vkCmdPipelineBarrier(ucmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, NULL, 0,
                         NULL, 1, &b);
    vkCmdCopyBufferToImage(ucmd, g->sbuf, g->img, VK_IMAGE_LAYOUT_GENERAL, t->levels, c);
    return g->view;
}

/* a stage's textures and samplers for one draw */
static int bind_textures(const struct mtl_bindings *b, const struct gpu_stage *s, uint32_t binding0, uint32_t *dc,
                         VkDescriptorImageInfo *ii, VkWriteDescriptorSet *wr, uint32_t *nw, const char **why)
{
    static const struct ferry_sampler dflt = {1, 0, 0, 0, 0, 0, 0, FERRY_CMP_NONE, 0, 1, {0, 0}, 0.0f, 1000.0f};
    for (int i = 0; i < s->ntex; i++) {
        const struct __ferry_tex *t = b->textures[s->tex[i]];
        VkImageView v = texture_view(t, s->texkind[i], why);
        if (!v) return 0;
        ii[*nw] = (VkDescriptorImageInfo){0, v, VK_IMAGE_LAYOUT_GENERAL};
        wr[*nw] = (VkWriteDescriptorSet){VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, NULL, 0,
                                         binding0 + (uint32_t)s->tex[i], 0, 1, VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE,
                                         &ii[*nw], NULL, NULL};
        (*nw)++;
    }
    for (int i = 0; i < s->nsmp; i++) {
        int j = s->smp[i];
        const struct ferry_sampler *sm = j < FERRY_MAX_SAMPLERS && b->samplers[j] ? b->samplers[j] : &dflt;
        memcpy(dc + DC_SMP + 5 * j, sm, 20);
    }
    return 1;
}

static int refuse_draw(const char *why)
{
    static int told;
    if (why && !told && getenv("FERRY_METAL_GPU_VERBOSE")) {
        told = 1;
        mtl_log("a draw ran on the processor: %s", why);
    }
    mtl_gpu_flush();
    return 0;
}

int mtl_gpu_draw(const struct mtl_target *rt, const struct mtl_draw_state *st, const struct mtl_draw *d)
{
    int any;
    if (!gpu_wanted(&any)) return 0;
    if (!own_batch) {
        pthread_mutex_lock(&gpu_lock);
        own_batch = 1;
    }
    if (!gpu_ready() || !has_draw) return refuse_draw(NULL);
    struct mtl_rpipe *p = (struct mtl_rpipe *)st->p;
    if (!p->gpu) p->gpu = load_rpipe(p);
    struct gpu_rpipe *g = p->gpu;
    if (!g || !g->ok) return refuse_draw(NULL);
    if (st->nvp > 1) return refuse_draw("several viewports");
    if (st->vis_mode) return refuse_draw("a visibility result");
    if (st->fill == 1 && !has_fill_lines) return refuse_draw("lines for triangles");
    if (st->clip_mode == 1 && !has_depth_clamp) return refuse_draw("depth clamping");
    if (d->prim > 4) return refuse_draw("this primitive type");
    /* the pipeline's formats must be the attachments' */
    for (int i = 0; i < 8; i++) {
        unsigned have = rt->color[i].tex && rt->color[i].tex->f ? rt->color[i].tex->f->fmt : 0;
        if (have != p->color_formats[i]) return refuse_draw("attachments that differ from the pipeline's");
    }
    if ((rt->depth.tex ? 1 : 0) != (p->depth_format ? 1 : 0)) return refuse_draw("a depth attachment the pipeline doesn't have");
    double vpw = st->vp[2], vph = st->vp[3];
    if (!(vpw > 0) || !(vph > 0)) return refuse_draw("an empty viewport");
    /* what's left of the scissor rectangle on the target */
    int sx0 = st->scissor[0], sy0 = st->scissor[1], sx1 = sx0 + st->scissor[2], sy1 = sy0 + st->scissor[3];
    if (sx0 < 0) sx0 = 0;
    if (sy0 < 0) sy0 = 0;
    if (sx1 > (int)rt->width) sx1 = (int)rt->width;
    if (sy1 > (int)rt->height) sy1 = (int)rt->height;
    if (B.open && (memcmp(&B.rt, rt, sizeof *rt) || B.ndraws >= POOL_SETS || B.nlent > MAX_LENT - 2 * FERRY_MAX_BUFFERS - 1 ||
                   B.ntex > MAX_TEX - 32))
        close_batch(1);
    if (gpu_state < 0) return refuse_draw(NULL);
    if (!B.open && !open_batch(rt)) return refuse_draw("attachments the card path can't draw into yet");
    if (sx1 <= sx0 || sy1 <= sy0) return 1;   /* nothing to draw */

    struct gpu_gkey key;
    memset(&key, 0, sizeof key);
    key.prim = (unsigned char)d->prim;
    key.restart = d->indices && (d->prim == 2 || d->prim == 4);
    key.cull = (unsigned char)(st->cull <= 2 ? st->cull : 0);
    key.winding = st->winding != 0;
    key.fill = st->fill == 1 && d->prim >= 3;
    key.clamp = st->clip_mode == 1;
    key.bias = st->depth_bias != 0 || st->slope != 0;
    key.dtest = B.has_depth;
    key.dfunc = st->ds ? st->ds->depth_func : 7;
    key.dwrite = B.has_depth && st->ds && st->ds->depth_write;
    VkPipeline pipe = gpipeline_for(g, p, &key);
    if (!pipe) return refuse_draw("Vulkan didn't make the pipeline");

    /* the draw's constants and buffers */
    uint32_t *dc = dcmap + (size_t)B.ndraws * (DC_SLOT / 4);
    memset(dc, 0, DC_SLOT);
    dc[DC_VS + 0] = d->indices ? (uint32_t)d->base_vertex : 0;
    dc[DC_VS + 1] = d->base_instance;
    for (int b = 0; b < 31; b++)
        dc[DC_VS + 40 + b] = (st->vstride_set & (1u << b)) ? st->vstride[b] : p->vd.layout[b].stride;
    VkDescriptorBufferInfo bi[2 * FERRY_MAX_BUFFERS + 2 * 32 + 1];
    VkWriteDescriptorSet wr[2 * FERRY_MAX_BUFFERS + 2 * 32 + 1];
    uint32_t nw = 0;
    if (!bind_stage(&st->vb, g->v.buf, g->v.nbuf, g->v.written, 0, dc + DC_VS, bi, wr, &nw) ||
        !bind_stage(&st->fb, g->f.buf, g->f.nbuf, g->f.written, 32, dc + DC_FS, bi, wr, &nw)) {
        return refuse_draw("a buffer the card can't be lent");
    }
    struct lent *il = NULL;
    VkDeviceSize ioff = 0;
    if (d->indices) {
        const char *ip = (const char *)d->indices + (size_t)d->first * d->index_size;
        il = lend_in_batch(ip, (size_t)d->count * d->index_size);
        if (!il) return refuse_draw("an index buffer the card can't be lent");
        ioff = (VkDeviceSize)(ip - il->host);
        if (ioff % d->index_size) return refuse_draw("indices that aren't aligned");
    }
    VkDescriptorImageInfo ii[2 * FERRY_MAX_BUFFERS + 2 * 32 + 1];
    const char *why = NULL;
    if (!bind_textures(&st->vb, &g->v, 64, dc + DC_VS, ii, wr, &nw, &why) ||
        !bind_textures(&st->fb, &g->f, 96, dc + DC_FS, ii, wr, &nw, &why))
        return refuse_draw(why);
    bi[nw] = (VkDescriptorBufferInfo){dcbuf, (VkDeviceSize)B.ndraws * DC_SLOT, DC_SLOT};
    wr[nw] = (VkWriteDescriptorSet){VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, NULL, 0, 63, 0, 1,
                                    VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, NULL, &bi[nw], NULL};
    nw++;
    VkDescriptorSet set = 0;
    VkDescriptorSetAllocateInfo dai = {VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, NULL, dpool, 1, &g->dsl};
    if (vkAllocateDescriptorSets(dev, &dai, &set) != VK_SUCCESS) return refuse_draw("out of descriptor sets");
    for (uint32_t i = 0; i < nw; i++) wr[i].dstSet = set;
    vkUpdateDescriptorSets(dev, nw, wr, 0, NULL);

    vkCmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, pipe);
    vkCmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, g->layout, 0, 1, &set, 0, NULL);
    double zn = st->vp[4], zf = st->vp[5];
    VkViewport v = {(float)st->vp[0], (float)st->vp[1], (float)vpw, (float)vph,
                    (float)(zn < 0 ? 0 : zn > 1 ? 1 : zn), (float)(zf < 0 ? 0 : zf > 1 ? 1 : zf)};
    vkCmdSetViewport(cmd, 0, 1, &v);
    VkRect2D sc = {{sx0, sy0}, {(uint32_t)(sx1 - sx0), (uint32_t)(sy1 - sy0)}};
    vkCmdSetScissor(cmd, 0, 1, &sc);
    vkCmdSetBlendConstants(cmd, st->blend_color);
    vkCmdSetDepthBias(cmd, st->depth_bias, st->bias_clamp, st->slope);
    if (il) {
        vkCmdBindIndexBuffer(cmd, il->buf, ioff, d->index_size == 2 ? VK_INDEX_TYPE_UINT16 : VK_INDEX_TYPE_UINT32);
        vkCmdDrawIndexed(cmd, d->count, d->instances, 0, d->base_vertex, d->base_instance);
    } else {
        vkCmdDraw(cmd, d->count, d->instances, d->first, d->base_instance);
    }
    B.ndraws++;
    if (!g->told && getenv("FERRY_METAL_GPU_VERBOSE")) {
        g->told = 1;
        mtl_log("%s and %s drew on %s", p->vs->gpu_sym, p->fs ? p->fs->gpu_sym : "no fragment function", device_name);
    }
    return 1;
}
