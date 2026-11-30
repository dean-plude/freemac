/* SPDX-License-Identifier: GPL-3.0-or-later
 * Prints the size of each Vulkan structure Ferry declares (metal/fw/MTLVk.h),
 * the place of every field, and the constants. metal/tests/run.sh builds it
 * twice, once with Ferry's declarations and once with this system's
 * <vulkan/vulkan_core.h> (when installed), and the two must print the same. */
#include <stddef.h>
#include <stdio.h>
#ifdef SYSTEM_HEADER
#include <vulkan/vulkan_core.h>
#define PH VkPhysicalDeviceProperties
#else
#include "../fw/MTLVk.h"
#define PH VkPhysicalDevicePropertiesHead
#endif
#define Z(t) printf(#t " %zu\n", sizeof(t))
#define O(t, f) printf(#t "." #f " %zu\n", offsetof(t, f))
#define C(c) printf(#c " %lld\n", (long long)(c))
int main(void)
{
    O(PH, deviceType); O(PH, deviceName); O(PH, pipelineCacheUUID);
    Z(VkApplicationInfo); O(VkApplicationInfo, apiVersion);
    Z(VkInstanceCreateInfo); O(VkInstanceCreateInfo, ppEnabledExtensionNames);
    Z(VkQueueFamilyProperties); Z(VkExtensionProperties); Z(VkPhysicalDeviceMemoryProperties);
    O(VkPhysicalDeviceMemoryProperties, memoryHeaps);
    Z(VkDeviceQueueCreateInfo); O(VkDeviceQueueCreateInfo, pQueuePriorities);
    Z(VkDeviceCreateInfo); O(VkDeviceCreateInfo, pEnabledFeatures); O(VkDeviceCreateInfo, ppEnabledExtensionNames);
    Z(VkBufferCreateInfo); O(VkBufferCreateInfo, size); O(VkBufferCreateInfo, usage); O(VkBufferCreateInfo, sharingMode);
    Z(VkExternalMemoryBufferCreateInfo); Z(VkMemoryRequirements); Z(VkMemoryAllocateInfo);
    O(VkMemoryAllocateInfo, memoryTypeIndex);
    Z(VkImportMemoryHostPointerInfoEXT); O(VkImportMemoryHostPointerInfoEXT, pHostPointer);
    Z(VkMemoryHostPointerPropertiesEXT); Z(VkShaderModuleCreateInfo); O(VkShaderModuleCreateInfo, pCode);
    Z(VkDescriptorSetLayoutBinding); Z(VkDescriptorSetLayoutCreateInfo); Z(VkPushConstantRange);
    Z(VkPipelineLayoutCreateInfo); O(VkPipelineLayoutCreateInfo, pPushConstantRanges);
    Z(VkSpecializationMapEntry); Z(VkSpecializationInfo); Z(VkPipelineShaderStageCreateInfo);
    O(VkPipelineShaderStageCreateInfo, module); O(VkPipelineShaderStageCreateInfo, pSpecializationInfo);
    Z(VkComputePipelineCreateInfo); O(VkComputePipelineCreateInfo, layout); O(VkComputePipelineCreateInfo, basePipelineIndex);
    Z(VkDescriptorPoolSize); Z(VkDescriptorPoolCreateInfo); Z(VkDescriptorSetAllocateInfo);
    Z(VkDescriptorBufferInfo); Z(VkWriteDescriptorSet); O(VkWriteDescriptorSet, descriptorType);
    O(VkWriteDescriptorSet, pBufferInfo);
    Z(VkCommandPoolCreateInfo); Z(VkCommandBufferAllocateInfo); Z(VkCommandBufferBeginInfo); Z(VkMemoryBarrier);
    Z(VkSubmitInfo); O(VkSubmitInfo, pCommandBuffers); Z(VkFenceCreateInfo);
#ifdef SYSTEM_HEADER
    printf("features %zu\n", sizeof(VkPhysicalDeviceFeatures) / sizeof(VkBool32));
    printf("shaderInt64 %zu\n", offsetof(VkPhysicalDeviceFeatures, shaderInt64) / sizeof(VkBool32));
    printf("fits %d\n", sizeof(VkPhysicalDeviceProperties) <= 4096);
#else
    printf("features %d\n", FERRY_VK_FEATURES);
    printf("shaderInt64 %d\n", FERRY_VK_FEATURE_SHADER_INT64);
    printf("fits %d\n", 1);
#endif
    C(VK_STRUCTURE_TYPE_APPLICATION_INFO); C(VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO); C(VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_SUBMIT_INFO); C(VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO); C(VK_STRUCTURE_TYPE_FENCE_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO); C(VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO); C(VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO); C(VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO); C(VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO);
    C(VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET); C(VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO); C(VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO);
    C(VK_STRUCTURE_TYPE_MEMORY_BARRIER); C(VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_BUFFER_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_IMPORT_MEMORY_HOST_POINTER_INFO_EXT); C(VK_STRUCTURE_TYPE_MEMORY_HOST_POINTER_PROPERTIES_EXT);
    C(VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU); C(VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU); C(VK_PHYSICAL_DEVICE_TYPE_CPU);
    C(VK_QUEUE_COMPUTE_BIT); C(VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT); C(VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    C(VK_BUFFER_USAGE_STORAGE_BUFFER_BIT); C(VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT);
    C(VK_DESCRIPTOR_TYPE_STORAGE_BUFFER); C(VK_SHADER_STAGE_COMPUTE_BIT); C(VK_PIPELINE_BIND_POINT_COMPUTE);
    C(VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT); C(VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT);
    C(VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT); C(VK_PIPELINE_STAGE_HOST_BIT); C(VK_ACCESS_SHADER_READ_BIT);
    C(VK_ACCESS_SHADER_WRITE_BIT); C(VK_ACCESS_HOST_READ_BIT); C(VK_ACCESS_HOST_WRITE_BIT);
    C(VK_MAKE_API_VERSION(0, 1, 1, 0));
    return 0;
}
