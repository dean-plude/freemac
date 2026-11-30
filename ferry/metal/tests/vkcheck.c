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
    Z(VkImageCreateInfo); O(VkImageCreateInfo, extent); O(VkImageCreateInfo, usage); O(VkImageCreateInfo, initialLayout);
    Z(VkImageViewCreateInfo); O(VkImageViewCreateInfo, subresourceRange); Z(VkBufferImageCopy);
    O(VkBufferImageCopy, imageSubresource); O(VkBufferImageCopy, imageExtent);
    Z(VkImageMemoryBarrier); O(VkImageMemoryBarrier, image); O(VkImageMemoryBarrier, subresourceRange);
    Z(VkClearValue); Z(VkRenderingAttachmentInfo); O(VkRenderingAttachmentInfo, loadOp);
    O(VkRenderingAttachmentInfo, clearValue); Z(VkRenderingInfo); O(VkRenderingInfo, renderArea);
    O(VkRenderingInfo, pColorAttachments); O(VkRenderingInfo, pStencilAttachment);
    Z(VkPipelineRenderingCreateInfo); O(VkPipelineRenderingCreateInfo, depthAttachmentFormat);
    Z(VkPhysicalDeviceDynamicRenderingFeatures); Z(VkPipelineVertexInputStateCreateInfo);
    Z(VkPipelineInputAssemblyStateCreateInfo); Z(VkViewport); Z(VkPipelineViewportStateCreateInfo);
    Z(VkPipelineRasterizationStateCreateInfo); O(VkPipelineRasterizationStateCreateInfo, lineWidth);
    Z(VkPipelineMultisampleStateCreateInfo); O(VkPipelineMultisampleStateCreateInfo, pSampleMask);
    Z(VkStencilOpState); Z(VkPipelineDepthStencilStateCreateInfo); O(VkPipelineDepthStencilStateCreateInfo, back);
    O(VkPipelineDepthStencilStateCreateInfo, maxDepthBounds); Z(VkPipelineColorBlendAttachmentState);
    Z(VkPipelineColorBlendStateCreateInfo); O(VkPipelineColorBlendStateCreateInfo, blendConstants);
    Z(VkPipelineDynamicStateCreateInfo); Z(VkGraphicsPipelineCreateInfo); O(VkGraphicsPipelineCreateInfo, layout);
    O(VkGraphicsPipelineCreateInfo, basePipelineIndex); Z(VkRect2D); Z(VkDescriptorImageInfo);
    O(VkDescriptorImageInfo, imageLayout);
    Z(VkPhysicalDeviceSubgroupProperties); O(VkPhysicalDeviceSubgroupProperties, quadOperationsInAllStages);
    C(VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2); C(VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SUBGROUP_PROPERTIES);
    C(VK_SUBGROUP_FEATURE_QUAD_BIT);
#ifdef SYSTEM_HEADER
    printf("properties2 %zu\n", offsetof(VkPhysicalDeviceProperties2, properties));
#else
    printf("properties2 %d\n", FERRY_VK_PROPERTIES2_OFFSET);
#endif
    C(VK_FORMAT_R8_UINT); C(VK_FORMAT_R8G8B8A8_SNORM); C(VK_FORMAT_R8G8B8A8_UINT); C(VK_FORMAT_R16_UNORM);
    C(VK_FORMAT_R16_UINT); C(VK_FORMAT_R16G16_UNORM); C(VK_FORMAT_R32G32_UINT); C(VK_FORMAT_R32G32B32A32_UINT);
    C(VK_FORMAT_R32G32B32A32_SINT); C(VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE); C(VK_IMAGE_VIEW_TYPE_2D_ARRAY);
    C(VK_COMPONENT_SWIZZLE_IDENTITY); C(VK_COMPONENT_SWIZZLE_ZERO); C(VK_COMPONENT_SWIZZLE_ONE);
    C(VK_COMPONENT_SWIZZLE_R); C(VK_COMPONENT_SWIZZLE_A);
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
    C(VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO); C(VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO); C(VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO); C(VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO); C(VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO); C(VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO);
    C(VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO); C(VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER);
    C(VK_STRUCTURE_TYPE_RENDERING_INFO); C(VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO);
    C(VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO); C(VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DYNAMIC_RENDERING_FEATURES);
    C(VK_ACCESS_MEMORY_READ_BIT); C(VK_ACCESS_MEMORY_WRITE_BIT); C(VK_PIPELINE_STAGE_ALL_COMMANDS_BIT);
    C(VK_BUFFER_USAGE_TRANSFER_SRC_BIT); C(VK_BUFFER_USAGE_TRANSFER_DST_BIT); C(VK_BUFFER_USAGE_INDEX_BUFFER_BIT);
    C(VK_IMAGE_USAGE_TRANSFER_SRC_BIT); C(VK_IMAGE_USAGE_TRANSFER_DST_BIT); C(VK_IMAGE_USAGE_SAMPLED_BIT);
    C(VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT); C(VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT);
    C(VK_IMAGE_ASPECT_COLOR_BIT); C(VK_IMAGE_ASPECT_DEPTH_BIT); C(VK_IMAGE_ASPECT_STENCIL_BIT);
    C(VK_IMAGE_TYPE_2D); C(VK_IMAGE_VIEW_TYPE_2D); C(VK_IMAGE_TILING_OPTIMAL); C(VK_SAMPLE_COUNT_1_BIT);
    C(VK_IMAGE_LAYOUT_UNDEFINED); C(VK_IMAGE_LAYOUT_GENERAL); C(VK_ATTACHMENT_LOAD_OP_LOAD);
    C(VK_ATTACHMENT_STORE_OP_STORE); C(VK_SHADER_STAGE_VERTEX_BIT); C(VK_SHADER_STAGE_FRAGMENT_BIT);
    C(VK_PIPELINE_BIND_POINT_GRAPHICS); C(VK_POLYGON_MODE_FILL); C(VK_POLYGON_MODE_LINE);
    C(VK_FRONT_FACE_COUNTER_CLOCKWISE); C(VK_FRONT_FACE_CLOCKWISE); C(VK_DYNAMIC_STATE_VIEWPORT);
    C(VK_DYNAMIC_STATE_SCISSOR); C(VK_DYNAMIC_STATE_DEPTH_BIAS); C(VK_DYNAMIC_STATE_BLEND_CONSTANTS);
    C(VK_DYNAMIC_STATE_STENCIL_REFERENCE); C(VK_INDEX_TYPE_UINT16); C(VK_INDEX_TYPE_UINT32);
    C(VK_FORMAT_R8_UNORM); C(VK_FORMAT_R8G8_UNORM); C(VK_FORMAT_R8G8B8A8_UNORM); C(VK_FORMAT_R8G8B8A8_SRGB);
    C(VK_FORMAT_B8G8R8A8_UNORM); C(VK_FORMAT_B8G8R8A8_SRGB); C(VK_FORMAT_A2B10G10R10_UNORM_PACK32);
    C(VK_FORMAT_R16_SFLOAT); C(VK_FORMAT_R16G16_SFLOAT); C(VK_FORMAT_R16G16B16A16_UNORM);
    C(VK_FORMAT_R16G16B16A16_SFLOAT); C(VK_FORMAT_R32_UINT); C(VK_FORMAT_R32_SINT); C(VK_FORMAT_R32_SFLOAT);
    C(VK_FORMAT_R32G32_SFLOAT); C(VK_FORMAT_R32G32B32A32_SFLOAT); C(VK_FORMAT_D32_SFLOAT);
    return 0;
}
