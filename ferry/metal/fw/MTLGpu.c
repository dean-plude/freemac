/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Metal on the graphics card, step G1 (freemac 1.NEXT): compute
 * kernels run through this system's Vulkan.
 *
 * Metal here otherwise draws and computes on the processor (MTLRaster.c).
 * With FERRY_METAL_GPU=1, a dispatch first comes here: the kernel is
 * translated once by ferry-gpuc (Metal kernel -> GLSL -> SPIR-V), and run
 * on the best Vulkan device this system has (a discrete card first, then
 * one built into the processor; Mesa's software Vulkan only when asked for
 * with FERRY_METAL_GPU=any, as the tests do). The buffers stay where Metal
 * keeps them: their memory is lent to the card for the dispatch
 * (VK_EXT_external_memory_host), or copied there and back where a driver
 * can't do that. A dispatch runs to its end before the next command, as on
 * the processor. A kernel the translator refuses, or anything here that
 * fails, answers 0 and the processor runs it as before.
 *
 * Written from the Vulkan 1.1 specification. Built without ARC. */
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

/* ---- the device ---------------------------------------------------------------------- */
static pthread_mutex_t gpu_lock = PTHREAD_MUTEX_INITIALIZER;
static int gpu_state;            /* 0 not tried, 1 ready, -1 none */
static VkInstance inst;
static VkPhysicalDevice phys;
static VkDevice dev;
static VkQueue queue;
static uint32_t qfamily;
static int has_int64, has_host_import;
static VkPhysicalDeviceMemoryProperties memprops;
static VkCommandPool cmdpool;
static VkCommandBuffer cmd;
static VkFence fence;
static VkDescriptorPool dpool;
static char device_name[256];
static int device_type = -1;
#define HOST_PAGE 4096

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
                             VK_MAKE_API_VERSION(0, 1, 1, 0)};
    VkInstanceCreateInfo ici = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, NULL, 0, &app, 0, NULL, 0, NULL};
    if (vkCreateInstance(&ici, NULL, &inst) != VK_SUCCESS) {
        mtl_log("FERRY_METAL_GPU: Vulkan didn't start; Metal stays on the processor");
        return 0;
    }
    LOAD_I(vkEnumeratePhysicalDevices);
    LOAD_I(vkGetPhysicalDeviceProperties);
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
    const char *exts[2];
    uint32_t next = 0;
    if (has_host_import) {
        exts[next++] = "VK_KHR_external_memory";
        exts[next++] = "VK_EXT_external_memory_host";
    }
    float prio = 1.0f;
    VkDeviceQueueCreateInfo qci = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, NULL, 0, qfamily, 1, &prio};
    VkDeviceCreateInfo dci = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, NULL, 0, 1, &qci, 0, NULL, next, exts, want};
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
    if (!vkGetMemoryHostPointerPropertiesEXT) has_host_import = 0;
    if (!vkGetDeviceQueue || !vkCreateComputePipelines || !vkQueueSubmit || !vkMapMemory || !vkCmdDispatch)
        return 0;
    vkGetDeviceQueue(dev, qfamily, 0, &queue);
    vkGetPhysicalDeviceMemoryProperties(phys, &memprops);
    VkCommandPoolCreateInfo cpi = {VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, NULL,
                                   VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT, qfamily};
    VkCommandBufferAllocateInfo cai = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, NULL, 0,
                                       VK_COMMAND_BUFFER_LEVEL_PRIMARY, 1};
    VkFenceCreateInfo fci = {VK_STRUCTURE_TYPE_FENCE_CREATE_INFO, NULL, 0};
    VkDescriptorPoolSize ps = {VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, FERRY_MAX_BUFFERS};
    VkDescriptorPoolCreateInfo dpi = {VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, NULL, 0, 1, 1, &ps};
    if (vkCreateCommandPool(dev, &cpi, NULL, &cmdpool) != VK_SUCCESS) return 0;
    cai.commandPool = cmdpool;
    if (vkAllocateCommandBuffers(dev, &cai, &cmd) != VK_SUCCESS) return 0;
    if (vkCreateFence(dev, &fci, NULL, &fence) != VK_SUCCESS) return 0;
    if (vkCreateDescriptorPool(dev, &dpi, NULL, &dpool) != VK_SUCCESS) return 0;
    mtl_log("Metal runs compute kernels on %s (%s)", device_name,
            device_type == VK_PHYSICAL_DEVICE_TYPE_CPU ? "Vulkan in software" : "Vulkan");
    return 1;
}

static int gpu_ready(void)
{
    if (gpu_state == 0) gpu_state = open_device() ? 1 : -1;
    return gpu_state > 0;
}

const char *mtl_gpu_device_name(void)
{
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

static struct gpu_kernel *load_kernel(const struct mtl_fn *fn)
{
    struct gpu_kernel *k = calloc(1, sizeof *k);
    if (!k) return NULL;
    char *spv = mtl_gpu_compile(fn);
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
};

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
                                 VK_BUFFER_USAGE_STORAGE_BUFFER_BIT, VK_SHARING_MODE_EXCLUSIVE, 0, NULL};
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
                             VK_BUFFER_USAGE_STORAGE_BUFFER_BIT, VK_SHARING_MODE_EXCLUSIVE, 0, NULL};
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
    if (l->copy && copy_back)
        memcpy(l->host + l->skew, (char *)l->copy + l->skew, l->len - l->skew);
    if (l->mem) vkFreeMemory(dev, l->mem, NULL);
    if (l->buf) vkDestroyBuffer(dev, l->buf, NULL);
}

/* ---- a dispatch ---------------------------------------------------------------------------- */
int mtl_gpu_dispatch(const struct mtl_dispatch *d)
{
    int any;
    if (!gpu_wanted(&any) || !d->fn || d->fn->stage != 3) return 0;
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
