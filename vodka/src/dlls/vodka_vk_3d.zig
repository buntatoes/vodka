// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 live PE64 Vulkan 3D Depth-Buffered Indexed Mesh GPU Render binary (vodka_vk_3d.exe).
// Compiles real SPIR-V vertex + fragment shaders with push-constant MVP matrix and per-vertex
// position/color attributes, creates a 64x64 RGBA8 color attachment + D32_SFLOAT depth buffer,
// renders two overlapping indexed quads (near emerald quad drawn FIRST, far magenta quad drawn
// SECOND), copies the color target back to host memory, and verifies hardware depth-test rejection.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

const VERT_SPIRV = [_]u32{
    0x07230203, 0x00010000, 0x0008000b, 0x00000027, 0x00000000, 0x00020011, 0x00000001, 0x0006000b,
    0x00000001, 0x4c534c47, 0x6474732e, 0x3035342e, 0x00000000, 0x0003000e, 0x00000000, 0x00000001,
    0x0009000f, 0x00000000, 0x00000004, 0x6e69616d, 0x00000000, 0x0000000d, 0x00000019, 0x00000024,
    0x00000025, 0x00030003, 0x00000002, 0x000001c2, 0x00040005, 0x00000004, 0x6e69616d, 0x00000000,
    0x00060005, 0x0000000b, 0x505f6c67, 0x65567265, 0x78657472, 0x00000000, 0x00060006, 0x0000000b,
    0x00000000, 0x505f6c67, 0x7469736f, 0x006e6f69, 0x00070006, 0x0000000b, 0x00000001, 0x505f6c67,
    0x746e696f, 0x657a6953, 0x00000000, 0x00070006, 0x0000000b, 0x00000002, 0x435f6c67, 0x4470696c,
    0x61747369, 0x0065636e, 0x00070006, 0x0000000b, 0x00000003, 0x435f6c67, 0x446c6c75, 0x61747369,
    0x0065636e, 0x00030005, 0x0000000d, 0x00000000, 0x00060005, 0x00000011, 0x68737550, 0x736e6f43,
    0x746e6174, 0x00000073, 0x00040006, 0x00000011, 0x00000000, 0x0070766d, 0x00030005, 0x00000013,
    0x00006370, 0x00040005, 0x00000019, 0x6f506e69, 0x00000073, 0x00050005, 0x00000024, 0x67617266,
    0x6f6c6f43, 0x00000072, 0x00040005, 0x00000025, 0x6f436e69, 0x00726f6c, 0x00030047, 0x0000000b,
    0x00000002, 0x00050048, 0x0000000b, 0x00000000, 0x0000000b, 0x00000000, 0x00050048, 0x0000000b,
    0x00000001, 0x0000000b, 0x00000001, 0x00050048, 0x0000000b, 0x00000002, 0x0000000b, 0x00000003,
    0x00050048, 0x0000000b, 0x00000003, 0x0000000b, 0x00000004, 0x00030047, 0x00000011, 0x00000002,
    0x00040048, 0x00000011, 0x00000000, 0x00000005, 0x00050048, 0x00000011, 0x00000000, 0x00000007,
    0x00000010, 0x00050048, 0x00000011, 0x00000000, 0x00000023, 0x00000000, 0x00040047, 0x00000019,
    0x0000001e, 0x00000000, 0x00040047, 0x00000024, 0x0000001e, 0x00000000, 0x00040047, 0x00000025,
    0x0000001e, 0x00000001, 0x00020013, 0x00000002, 0x00030021, 0x00000003, 0x00000002, 0x00030016,
    0x00000006, 0x00000020, 0x00040017, 0x00000007, 0x00000006, 0x00000004, 0x00040015, 0x00000008,
    0x00000020, 0x00000000, 0x0004002b, 0x00000008, 0x00000009, 0x00000001, 0x0004001c, 0x0000000a,
    0x00000006, 0x00000009, 0x0006001e, 0x0000000b, 0x00000007, 0x00000006, 0x0000000a, 0x0000000a,
    0x00040020, 0x0000000c, 0x00000003, 0x0000000b, 0x0004003b, 0x0000000c, 0x0000000d, 0x00000003,
    0x00040015, 0x0000000e, 0x00000020, 0x00000001, 0x0004002b, 0x0000000e, 0x0000000f, 0x00000000,
    0x00040018, 0x00000010, 0x00000007, 0x00000004, 0x0003001e, 0x00000011, 0x00000010, 0x00040020,
    0x00000012, 0x00000009, 0x00000011, 0x0004003b, 0x00000012, 0x00000013, 0x00000009, 0x00040020,
    0x00000014, 0x00000009, 0x00000010, 0x00040017, 0x00000017, 0x00000006, 0x00000003, 0x00040020,
    0x00000018, 0x00000001, 0x00000017, 0x0004003b, 0x00000018, 0x00000019, 0x00000001, 0x0004002b,
    0x00000006, 0x0000001b, 0x3f800000, 0x00040020, 0x00000021, 0x00000003, 0x00000007, 0x00040020,
    0x00000023, 0x00000003, 0x00000017, 0x0004003b, 0x00000023, 0x00000024, 0x00000003, 0x0004003b,
    0x00000018, 0x00000025, 0x00000001, 0x00050036, 0x00000002, 0x00000004, 0x00000000, 0x00000003,
    0x000200f8, 0x00000005, 0x00050041, 0x00000014, 0x00000015, 0x00000013, 0x0000000f, 0x0004003d,
    0x00000010, 0x00000016, 0x00000015, 0x0004003d, 0x00000017, 0x0000001a, 0x00000019, 0x00050051,
    0x00000006, 0x0000001c, 0x0000001a, 0x00000000, 0x00050051, 0x00000006, 0x0000001d, 0x0000001a,
    0x00000001, 0x00050051, 0x00000006, 0x0000001e, 0x0000001a, 0x00000002, 0x00070050, 0x00000007,
    0x0000001f, 0x0000001c, 0x0000001d, 0x0000001e, 0x0000001b, 0x00050091, 0x00000007, 0x00000020,
    0x00000016, 0x0000001f, 0x00050041, 0x00000021, 0x00000022, 0x0000000d, 0x0000000f, 0x0003003e,
    0x00000022, 0x00000020, 0x0004003d, 0x00000017, 0x00000026, 0x00000025, 0x0003003e, 0x00000024,
    0x00000026, 0x000100fd, 0x00010038,
};

const FRAG_SPIRV = [_]u32{
    0x07230203, 0x00010000, 0x0008000b, 0x00000013, 0x00000000, 0x00020011, 0x00000001, 0x0006000b,
    0x00000001, 0x4c534c47, 0x6474732e, 0x3035342e, 0x00000000, 0x0003000e, 0x00000000, 0x00000001,
    0x0007000f, 0x00000004, 0x00000004, 0x6e69616d, 0x00000000, 0x00000009, 0x0000000c, 0x00030010,
    0x00000004, 0x00000007, 0x00030003, 0x00000002, 0x000001c2, 0x00040005, 0x00000004, 0x6e69616d,
    0x00000000, 0x00050005, 0x00000009, 0x4374756f, 0x726f6c6f, 0x00000000, 0x00050005, 0x0000000c,
    0x67617266, 0x6f6c6f43, 0x00000072, 0x00040047, 0x00000009, 0x0000001e, 0x00000000, 0x00040047,
    0x0000000c, 0x0000001e, 0x00000000, 0x00020013, 0x00000002, 0x00030021, 0x00000003, 0x00000002,
    0x00030016, 0x00000006, 0x00000020, 0x00040017, 0x00000007, 0x00000006, 0x00000004, 0x00040020,
    0x00000008, 0x00000003, 0x00000007, 0x0004003b, 0x00000008, 0x00000009, 0x00000003, 0x00040017,
    0x0000000a, 0x00000006, 0x00000003, 0x00040020, 0x0000000b, 0x00000001, 0x0000000a, 0x0004003b,
    0x0000000b, 0x0000000c, 0x00000001, 0x0004002b, 0x00000006, 0x0000000e, 0x3f800000, 0x00050036,
    0x00000002, 0x00000004, 0x00000000, 0x00000003, 0x000200f8, 0x00000005, 0x0004003d, 0x0000000a,
    0x0000000d, 0x0000000c, 0x00050051, 0x00000006, 0x0000000f, 0x0000000d, 0x00000000, 0x00050051,
    0x00000006, 0x00000010, 0x0000000d, 0x00000001, 0x00050051, 0x00000006, 0x00000011, 0x0000000d,
    0x00000002, 0x00070050, 0x00000007, 0x00000012, 0x0000000f, 0x00000010, 0x00000011, 0x0000000e,
    0x0003003e, 0x00000009, 0x00000012, 0x000100fd, 0x00010038,
};

const Vertex = extern struct {
    x: f32,
    y: f32,
    z: f32,
    r: f32,
    g: f32,
    b: f32,
};

const VERTICES = [_]Vertex{
    // Quad 1 (drawn FIRST): smaller center quad [-0.35, 0.35], NEAR at z = 0.25, emerald green (0.0, 1.0, 0.5)
    .{ .x = -0.35, .y = -0.35, .z = 0.25, .r = 0.0, .g = 1.0, .b = 0.5 },
    .{ .x = 0.35, .y = -0.35, .z = 0.25, .r = 0.0, .g = 1.0, .b = 0.5 },
    .{ .x = 0.35, .y = 0.35, .z = 0.25, .r = 0.0, .g = 1.0, .b = 0.5 },
    .{ .x = -0.35, .y = 0.35, .z = 0.25, .r = 0.0, .g = 1.0, .b = 0.5 },
    // Quad 2 (drawn SECOND): larger outer quad [-0.75, 0.75], FAR at z = 0.75, magenta (1.0, 0.0, 1.0)
    .{ .x = -0.75, .y = -0.75, .z = 0.75, .r = 1.0, .g = 0.0, .b = 1.0 },
    .{ .x = 0.75, .y = -0.75, .z = 0.75, .r = 1.0, .g = 0.0, .b = 1.0 },
    .{ .x = 0.75, .y = 0.75, .z = 0.75, .r = 1.0, .g = 0.0, .b = 1.0 },
    .{ .x = -0.75, .y = 0.75, .z = 0.75, .r = 1.0, .g = 0.0, .b = 1.0 },
};

const INDICES = [_]u16{
    0, 1, 2, 0, 2, 3, // Quad 1 (near emerald)
    4, 5, 6, 4, 6, 7, // Quad 2 (far magenta)
};

const IDENTITY_MVP = [16]f32{
    1.0, 0.0, 0.0, 0.0,
    0.0, 1.0, 0.0, 0.0,
    0.0, 0.0, 1.0, 0.0,
    0.0, 0.0, 0.0, 1.0,
};

const VkInstanceCreateInfo = extern struct { sType: u32 = 1, pNext: ?*const anyopaque = null, flags: u32 = 0, pApp: ?*const anyopaque = null, lcnt: u32 = 0, lnames: ?*const anyopaque = null, ecnt: u32 = 0, enames: ?*const anyopaque = null };
const VkDeviceQueueCreateInfo = extern struct { sType: u32 = 2, pNext: ?*const anyopaque = null, flags: u32 = 0, qfam: u32 = 0, qcnt: u32 = 1, prio: *const f32 };
const VkDeviceCreateInfo = extern struct { sType: u32 = 3, pNext: ?*const anyopaque = null, flags: u32 = 0, qcnt: u32 = 1, qcis: *const VkDeviceQueueCreateInfo, lcnt: u32 = 0, lnames: ?*const anyopaque = null, ecnt: u32 = 0, enames: ?*const anyopaque = null, feats: ?*const anyopaque = null };
const VkMemoryType = extern struct { propertyFlags: u32, heapIndex: u32 };
const VkMemoryHeap = extern struct { size: u64, flags: u32, _pad: u32 = 0 };
const VkPhysicalDeviceMemoryProperties = extern struct { memoryTypeCount: u32, memoryTypes: [32]VkMemoryType, memoryHeapCount: u32, memoryHeaps: [16]VkMemoryHeap };
const VkPhysicalDeviceProperties = extern struct { apiVersion: u32, driverVersion: u32, vendorID: u32, deviceID: u32, deviceType: u32, deviceName: [256]u8, uuid: [16]u8, _rest: [1024]u8 };
const VkExtent3D = extern struct { w: u32, h: u32, d: u32 };
const VkImageCreateInfo = extern struct { sType: u32 = 14, pNext: ?*const anyopaque = null, flags: u32 = 0, imageType: u32 = 1, format: u32 = 37, extent: VkExtent3D = .{ .w = 64, .h = 64, .d = 1 }, mipLevels: u32 = 1, arrayLayers: u32 = 1, samples: u32 = 1, tiling: u32 = 0, usage: u32 = 0x11, sharingMode: u32 = 0, qcnt: u32 = 0, qidx: ?*const u32 = null, initialLayout: u32 = 0 };
const VkImageSubresourceRange = extern struct { aspectMask: u32 = 1, baseMipLevel: u32 = 0, levelCount: u32 = 1, baseArrayLayer: u32 = 0, layerCount: u32 = 1 };
const VkImageViewCreateInfo = extern struct { sType: u32 = 15, pNext: ?*const anyopaque = null, flags: u32 = 0, image: u64, viewType: u32 = 1, format: u32 = 37, c0: u32 = 0, c1: u32 = 0, c2: u32 = 0, c3: u32 = 0, subresourceRange: VkImageSubresourceRange = .{} };
const VkBufferCreateInfo = extern struct { sType: u32 = 12, pNext: ?*const anyopaque = null, flags: u32 = 0, size: u64, usage: u32, sharingMode: u32 = 0, qcnt: u32 = 0, qidx: ?*const u32 = null };
const VkMemoryRequirements = extern struct { size: u64, alignment: u64, memoryTypeBits: u32 };
const VkMemoryAllocateInfo = extern struct { sType: u32 = 5, pNext: ?*const anyopaque = null, allocationSize: u64, memoryTypeIndex: u32 };
const VkAttachmentDescription = extern struct { flags: u32 = 0, format: u32, samples: u32 = 1, loadOp: u32 = 1, storeOp: u32 = 0, stencilLoadOp: u32 = 2, stencilStoreOp: u32 = 1, initialLayout: u32 = 0, finalLayout: u32 };
const VkAttachmentReference = extern struct { attachment: u32, layout: u32 };
const VkSubpassDescription = extern struct { flags: u32 = 0, bindPoint: u32 = 0, inCnt: u32 = 0, pIn: ?*const anyopaque = null, colorCnt: u32 = 1, pColor: *const VkAttachmentReference, pResolve: ?*const anyopaque = null, pDepth: ?*const VkAttachmentReference = null, presCnt: u32 = 0, pPres: ?*const u32 = null };
const VkRenderPassCreateInfo = extern struct { sType: u32 = 38, pNext: ?*const anyopaque = null, flags: u32 = 0, attCnt: u32 = 2, pAtts: [*]const VkAttachmentDescription, subCnt: u32 = 1, pSubs: *const VkSubpassDescription, depCnt: u32 = 0, pDeps: ?*const anyopaque = null };
const VkFramebufferCreateInfo = extern struct { sType: u32 = 37, pNext: ?*const anyopaque = null, flags: u32 = 0, renderPass: u64, attCnt: u32 = 2, pAtts: [*]const u64, width: u32 = 64, height: u32 = 64, layers: u32 = 1 };
const VkShaderModuleCreateInfo = extern struct { sType: u32 = 16, pNext: ?*const anyopaque = null, flags: u32 = 0, codeSize: usize, pCode: [*]const u32 };
const VkPushConstantRange = extern struct { stageFlags: u32 = 1, offset: u32 = 0, size: u32 = 64 };
const VkPipelineLayoutCreateInfo = extern struct { sType: u32 = 30, pNext: ?*const anyopaque = null, flags: u32 = 0, setCnt: u32 = 0, pSets: ?*const u64 = null, pcCnt: u32 = 1, pPCs: *const VkPushConstantRange };
const VkPipelineShaderStageCreateInfo = extern struct { sType: u32 = 18, pNext: ?*const anyopaque = null, flags: u32 = 0, stage: u32, module: u64, pName: [*:0]const u8 = "main", pSpec: ?*const anyopaque = null };
const VkVertexInputBindingDescription = extern struct { binding: u32 = 0, stride: u32 = @sizeOf(Vertex), inputRate: u32 = 0 };
const VkVertexInputAttributeDescription = extern struct { location: u32, binding: u32 = 0, format: u32 = 106, offset: u32 };
const VkPipelineVertexInputStateCreateInfo = extern struct { sType: u32 = 19, pNext: ?*const anyopaque = null, flags: u32 = 0, bCnt: u32 = 1, pB: *const VkVertexInputBindingDescription, aCnt: u32 = 2, pA: [*]const VkVertexInputAttributeDescription };
const VkPipelineInputAssemblyStateCreateInfo = extern struct { sType: u32 = 20, pNext: ?*const anyopaque = null, flags: u32 = 0, topology: u32 = 3, restart: u32 = 0 };
const VkViewport = extern struct { x: f32 = 0, y: f32 = 0, w: f32 = 64, h: f32 = 64, minDepth: f32 = 0, maxDepth: f32 = 1 };
const VkRect2D = extern struct { x: i32 = 0, y: i32 = 0, w: u32 = 64, h: u32 = 64 };
const VkPipelineViewportStateCreateInfo = extern struct { sType: u32 = 22, pNext: ?*const anyopaque = null, flags: u32 = 0, vpCnt: u32 = 1, pVp: *const VkViewport, scCnt: u32 = 1, pSc: *const VkRect2D };
const VkPipelineRasterizationStateCreateInfo = extern struct { sType: u32 = 23, pNext: ?*const anyopaque = null, flags: u32 = 0, clamp: u32 = 0, discard: u32 = 0, polyMode: u32 = 0, cullMode: u32 = 0, frontFace: u32 = 0, bias: u32 = 0, biasConst: f32 = 0, biasClamp: f32 = 0, biasSlope: f32 = 0, lineWidth: f32 = 1.0 };
const VkPipelineMultisampleStateCreateInfo = extern struct { sType: u32 = 24, pNext: ?*const anyopaque = null, flags: u32 = 0, samples: u32 = 1, shading: u32 = 0, minShading: f32 = 1.0, pMask: ?*const u32 = null, a2c: u32 = 0, a2o: u32 = 0 };
const VkStencilOpState = extern struct { failOp: u32 = 0, passOp: u32 = 0, depthFailOp: u32 = 0, compareOp: u32 = 0, compareMask: u32 = 0, writeMask: u32 = 0, reference: u32 = 0 };
const VkPipelineDepthStencilStateCreateInfo = extern struct { sType: u32 = 25, pNext: ?*const anyopaque = null, flags: u32 = 0, depthTestEnable: u32 = 1, depthWriteEnable: u32 = 1, depthCompareOp: u32 = 1, depthBoundsTestEnable: u32 = 0, stencilTestEnable: u32 = 0, front: VkStencilOpState = .{}, back: VkStencilOpState = .{}, minDepthBounds: f32 = 0.0, maxDepthBounds: f32 = 1.0 };
const VkPipelineColorBlendAttachmentState = extern struct { blendEnable: u32 = 0, s0: u32 = 0, s1: u32 = 0, s2: u32 = 0, s3: u32 = 0, s4: u32 = 0, s5: u32 = 0, colorWriteMask: u32 = 0xF };
const VkPipelineColorBlendStateCreateInfo = extern struct { sType: u32 = 26, pNext: ?*const anyopaque = null, flags: u32 = 0, logicOpEnable: u32 = 0, logicOp: u32 = 0, attCnt: u32 = 1, pAtts: *const VkPipelineColorBlendAttachmentState, constants: [4]f32 = .{ 0, 0, 0, 0 } };
const VkGraphicsPipelineCreateInfo = extern struct { sType: u32 = 28, pNext: ?*const anyopaque = null, flags: u32 = 0, stageCount: u32 = 2, pStages: [*]const VkPipelineShaderStageCreateInfo, pVertexInputState: *const VkPipelineVertexInputStateCreateInfo, pInputAssemblyState: *const VkPipelineInputAssemblyStateCreateInfo, pTess: ?*const anyopaque = null, pViewportState: *const VkPipelineViewportStateCreateInfo, pRasterizationState: *const VkPipelineRasterizationStateCreateInfo, pMultisampleState: *const VkPipelineMultisampleStateCreateInfo, pDepth: *const VkPipelineDepthStencilStateCreateInfo, pColorBlendState: *const VkPipelineColorBlendStateCreateInfo, pDynamic: ?*const anyopaque = null, layout: u64, renderPass: u64, subpass: u32 = 0, basePipe: u64 = 0, baseIdx: i32 = -1 };
const VkClearDepthStencilValue = extern struct { depth: f32 = 1.0, stencil: u32 = 0, _pad0: u32 = 0, _pad1: u32 = 0 };
const VkClearValue = extern union { color: [4]f32, depthStencil: VkClearDepthStencilValue };
const VkRenderPassBeginInfo = extern struct { sType: u32 = 43, pNext: ?*const anyopaque = null, renderPass: u64, framebuffer: u64, renderArea: VkRect2D = .{}, clearCnt: u32 = 2, pClear: [*]const VkClearValue };
const VkImageSubresourceLayers = extern struct { aspectMask: u32 = 1, mipLevel: u32 = 0, baseArrayLayer: u32 = 0, layerCount: u32 = 1 };
const VkBufferImageCopy = extern struct { bufferOffset: u64 = 0, bufferRowLength: u32 = 0, bufferImageHeight: u32 = 0, imageSubresource: VkImageSubresourceLayers = .{}, offX: i32 = 0, offY: i32 = 0, offZ: i32 = 0, extent: VkExtent3D = .{ .w = 64, .h = 64, .d = 1 } };
const VkCommandPoolCreateInfo = extern struct { sType: u32 = 39, pNext: ?*const anyopaque = null, flags: u32 = 0, queueFamilyIndex: u32 = 0 };
const VkCommandBufferAllocateInfo = extern struct { sType: u32 = 40, pNext: ?*const anyopaque = null, commandPool: u64, level: u32 = 0, commandBufferCount: u32 = 1 };
const VkCommandBufferBeginInfo = extern struct { sType: u32 = 42, pNext: ?*const anyopaque = null, flags: u32 = 1, pInheritanceInfo: ?*const anyopaque = null };
const VkFenceCreateInfo = extern struct { sType: u32 = 8, pNext: ?*const anyopaque = null, flags: u32 = 0 };
const VkSubmitInfo = extern struct { sType: u32 = 4, pNext: ?*const anyopaque = null, waitCnt: u32 = 0, waitSems: ?*const u64 = null, waitMask: ?*const u32 = null, cbCnt: u32 = 1, pCBs: *const ?*anyopaque, sigCnt: u32 = 0, sigSems: ?*const u64 = null };

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn load(mod: usize, comptime T: type, name: [*:0]const u8) T {
    return @ptrCast(@alignCast(GetProcAddress(mod, name) orelse ExitProcess(40)));
}

fn findMem(mp: *const VkPhysicalDeviceMemoryProperties, bits: u32, flags: u32) u32 {
    for (0..mp.memoryTypeCount) |i| {
        if ((bits & (@as(u32, 1) << @intCast(i))) != 0 and (mp.memoryTypes[i].propertyFlags & flags) == flags) return @intCast(i);
    }
    ExitProcess(41);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var written: u32 = 0;

    const vk = LoadLibraryA("vulkan-1.dll");
    if (vk == 0) ExitProcess(39);

    const vkCreateInst = load(vk, *const fn (*const VkInstanceCreateInfo, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32, "vkCreateInstance");
    const vkDestroyInst = load(vk, *const fn (?*anyopaque, ?*const anyopaque) callconv(.winapi) void, "vkDestroyInstance");
    const vkEnumDevs = load(vk, *const fn (?*anyopaque, *u32, ?[*]?*anyopaque) callconv(.winapi) i32, "vkEnumeratePhysicalDevices");
    const vkGetProps = load(vk, *const fn (?*anyopaque, *VkPhysicalDeviceProperties) callconv(.winapi) void, "vkGetPhysicalDeviceProperties");
    const vkGetMemProps = load(vk, *const fn (?*anyopaque, *VkPhysicalDeviceMemoryProperties) callconv(.winapi) void, "vkGetPhysicalDeviceMemoryProperties");
    const vkCreateDev = load(vk, *const fn (?*anyopaque, *const VkDeviceCreateInfo, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32, "vkCreateDevice");
    const vkDestroyDev = load(vk, *const fn (?*anyopaque, ?*const anyopaque) callconv(.winapi) void, "vkDestroyDevice");
    const vkGetQueue = load(vk, *const fn (?*anyopaque, u32, u32, *?*anyopaque) callconv(.winapi) void, "vkGetDeviceQueue");
    const vkCreateImg = load(vk, *const fn (?*anyopaque, *const VkImageCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateImage");
    const vkDestroyImg = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyImage");
    const vkGetImgReqs = load(vk, *const fn (?*anyopaque, u64, *VkMemoryRequirements) callconv(.winapi) void, "vkGetImageMemoryRequirements");
    const vkBindImg = load(vk, *const fn (?*anyopaque, u64, u64, u64) callconv(.winapi) i32, "vkBindImageMemory");
    const vkCreateIV = load(vk, *const fn (?*anyopaque, *const VkImageViewCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateImageView");
    const vkDestroyIV = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyImageView");
    const vkCreateBuf = load(vk, *const fn (?*anyopaque, *const VkBufferCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateBuffer");
    const vkDestroyBuf = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyBuffer");
    const vkGetBufReqs = load(vk, *const fn (?*anyopaque, u64, *VkMemoryRequirements) callconv(.winapi) void, "vkGetBufferMemoryRequirements");
    const vkBindBuf = load(vk, *const fn (?*anyopaque, u64, u64, u64) callconv(.winapi) i32, "vkBindBufferMemory");
    const vkAllocMem = load(vk, *const fn (?*anyopaque, *const VkMemoryAllocateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkAllocateMemory");
    const vkFreeMem = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkFreeMemory");
    const vkMapMem = load(vk, *const fn (?*anyopaque, u64, u64, u64, u32, *?[*]u8) callconv(.winapi) i32, "vkMapMemory");
    const vkUnmapMem = load(vk, *const fn (?*anyopaque, u64) callconv(.winapi) void, "vkUnmapMemory");
    const vkCreateRP = load(vk, *const fn (?*anyopaque, *const VkRenderPassCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateRenderPass");
    const vkDestroyRP = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyRenderPass");
    const vkCreateFB = load(vk, *const fn (?*anyopaque, *const VkFramebufferCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateFramebuffer");
    const vkDestroyFB = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyFramebuffer");
    const vkCreateSM = load(vk, *const fn (?*anyopaque, *const VkShaderModuleCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateShaderModule");
    const vkDestroySM = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyShaderModule");
    const vkCreatePL = load(vk, *const fn (?*anyopaque, *const VkPipelineLayoutCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreatePipelineLayout");
    const vkDestroyPL = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyPipelineLayout");
    const vkCreateGP = load(vk, *const fn (?*anyopaque, u64, u32, *const VkGraphicsPipelineCreateInfo, ?*const anyopaque, [*]u64) callconv(.winapi) i32, "vkCreateGraphicsPipelines");
    const vkDestroyP = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyPipeline");
    const vkCreatePool = load(vk, *const fn (?*anyopaque, *const VkCommandPoolCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateCommandPool");
    const vkDestroyPool = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyCommandPool");
    const vkAllocCB = load(vk, *const fn (?*anyopaque, *const VkCommandBufferAllocateInfo, [*]?*anyopaque) callconv(.winapi) i32, "vkAllocateCommandBuffers");
    const vkBeginCB = load(vk, *const fn (?*anyopaque, *const VkCommandBufferBeginInfo) callconv(.winapi) i32, "vkBeginCommandBuffer");
    const vkEndCB = load(vk, *const fn (?*anyopaque) callconv(.winapi) i32, "vkEndCommandBuffer");
    const vkBeginRP = load(vk, *const fn (?*anyopaque, *const VkRenderPassBeginInfo, u32) callconv(.winapi) void, "vkCmdBeginRenderPass");
    const vkEndRP = load(vk, *const fn (?*anyopaque) callconv(.winapi) void, "vkCmdEndRenderPass");
    const vkBindPipe = load(vk, *const fn (?*anyopaque, u32, u64) callconv(.winapi) void, "vkCmdBindPipeline");
    const vkPushConst = load(vk, *const fn (?*anyopaque, u64, u32, u32, u32, *const anyopaque) callconv(.winapi) void, "vkCmdPushConstants");
    const vkBindVB = load(vk, *const fn (?*anyopaque, u32, u32, [*]const u64, [*]const u64) callconv(.winapi) void, "vkCmdBindVertexBuffers");
    const vkBindIB = load(vk, *const fn (?*anyopaque, u64, u64, u32) callconv(.winapi) void, "vkCmdBindIndexBuffer");
    const vkDrawIdx = load(vk, *const fn (?*anyopaque, u32, u32, u32, i32, u32) callconv(.winapi) void, "vkCmdDrawIndexed");
    const vkCopyImgBuf = load(vk, *const fn (?*anyopaque, u64, u32, u64, u32, *const VkBufferImageCopy) callconv(.winapi) void, "vkCmdCopyImageToBuffer");
    const vkCreateFence = load(vk, *const fn (?*anyopaque, *const VkFenceCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateFence");
    const vkDestroyFence = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyFence");
    const vkWaitFences = load(vk, *const fn (?*anyopaque, u32, [*]const u64, u32, u64) callconv(.winapi) i32, "vkWaitForFences");
    const vkSubmit = load(vk, *const fn (?*anyopaque, u32, *const VkSubmitInfo, u64) callconv(.winapi) i32, "vkQueueSubmit");

    const ici = VkInstanceCreateInfo{};
    var inst: ?*anyopaque = null;
    if (vkCreateInst(&ici, null, &inst) != 0) ExitProcess(42);

    var n_devs: u32 = 1;
    var devs: [1]?*anyopaque = .{null};
    _ = vkEnumDevs(inst, &n_devs, &devs);
    if (n_devs == 0 or devs[0] == null) ExitProcess(43);

    var props: VkPhysicalDeviceProperties = undefined;
    vkGetProps(devs[0], &props);
    var mprops: VkPhysicalDeviceMemoryProperties = undefined;
    vkGetMemProps(devs[0], &mprops);

    const prio: f32 = 1.0;
    const qci = VkDeviceQueueCreateInfo{ .prio = &prio };
    const dci = VkDeviceCreateInfo{ .qcis = &qci };
    var dev: ?*anyopaque = null;
    if (vkCreateDev(devs[0], &dci, null, &dev) != 0) ExitProcess(44);
    var queue: ?*anyopaque = null;
    vkGetQueue(dev, 0, 0, &queue);

    // 1. Create 64x64 RGBA8 color attachment image + backing memory + view
    var color_img: u64 = 0;
    const cimg_ci = VkImageCreateInfo{ .format = 37, .usage = 0x11 }; // COLOR_ATTACHMENT | TRANSFER_SRC
    if (vkCreateImg(dev, &cimg_ci, null, &color_img) != 0) ExitProcess(45);
    var cimg_reqs: VkMemoryRequirements = undefined;
    vkGetImgReqs(dev, color_img, &cimg_reqs);
    var cimg_mem: u64 = 0;
    const cimg_mai = VkMemoryAllocateInfo{ .allocationSize = cimg_reqs.size, .memoryTypeIndex = findMem(&mprops, cimg_reqs.memoryTypeBits, 1) };
    if (vkAllocMem(dev, &cimg_mai, null, &cimg_mem) != 0) ExitProcess(46);
    if (vkBindImg(dev, color_img, cimg_mem, 0) != 0) ExitProcess(47);
    var color_iv: u64 = 0;
    const civ_ci = VkImageViewCreateInfo{ .image = color_img, .format = 37, .subresourceRange = .{ .aspectMask = 1 } };
    if (vkCreateIV(dev, &civ_ci, null, &color_iv) != 0) ExitProcess(48);

    // 2. Create 64x64 D32_SFLOAT depth attachment image + backing memory + view
    var depth_img: u64 = 0;
    const dimg_ci = VkImageCreateInfo{ .format = 126, .usage = 0x20 }; // DEPTH_STENCIL_ATTACHMENT_BIT
    if (vkCreateImg(dev, &dimg_ci, null, &depth_img) != 0) ExitProcess(49);
    var dimg_reqs: VkMemoryRequirements = undefined;
    vkGetImgReqs(dev, depth_img, &dimg_reqs);
    var dimg_mem: u64 = 0;
    const dimg_mai = VkMemoryAllocateInfo{ .allocationSize = dimg_reqs.size, .memoryTypeIndex = findMem(&mprops, dimg_reqs.memoryTypeBits, 1) };
    if (vkAllocMem(dev, &dimg_mai, null, &dimg_mem) != 0) ExitProcess(50);
    if (vkBindImg(dev, depth_img, dimg_mem, 0) != 0) ExitProcess(51);
    var depth_iv: u64 = 0;
    const div_ci = VkImageViewCreateInfo{ .image = depth_img, .format = 126, .subresourceRange = .{ .aspectMask = 2 } }; // ASPECT_DEPTH_BIT
    if (vkCreateIV(dev, &div_ci, null, &depth_iv) != 0) ExitProcess(52);

    // 3. Vertex buffer (host-visible + coherent)
    const vb_bytes: u64 = @sizeOf(@TypeOf(VERTICES));
    var vbuf: u64 = 0;
    const vb_ci = VkBufferCreateInfo{ .size = vb_bytes, .usage = 0x80 }; // VERTEX_BUFFER_BIT
    if (vkCreateBuf(dev, &vb_ci, null, &vbuf) != 0) ExitProcess(53);
    var vb_reqs: VkMemoryRequirements = undefined;
    vkGetBufReqs(dev, vbuf, &vb_reqs);
    var vb_mem: u64 = 0;
    const vb_mai = VkMemoryAllocateInfo{ .allocationSize = vb_reqs.size, .memoryTypeIndex = findMem(&mprops, vb_reqs.memoryTypeBits, 0x06) };
    if (vkAllocMem(dev, &vb_mai, null, &vb_mem) != 0) ExitProcess(54);
    if (vkBindBuf(dev, vbuf, vb_mem, 0) != 0) ExitProcess(55);
    var vb_ptr: ?[*]u8 = null;
    if (vkMapMem(dev, vb_mem, 0, vb_bytes, 0, &vb_ptr) != 0 or vb_ptr == null) ExitProcess(56);
    const v_src = std.mem.asBytes(&VERTICES);
    @memcpy(vb_ptr.?[0..v_src.len], v_src);
    vkUnmapMem(dev, vb_mem);

    // 4. Index buffer (u16, host-visible + coherent)
    const ib_bytes: u64 = @sizeOf(@TypeOf(INDICES));
    var ibuf: u64 = 0;
    const ib_ci = VkBufferCreateInfo{ .size = ib_bytes, .usage = 0x40 }; // INDEX_BUFFER_BIT
    if (vkCreateBuf(dev, &ib_ci, null, &ibuf) != 0) ExitProcess(57);
    var ib_reqs: VkMemoryRequirements = undefined;
    vkGetBufReqs(dev, ibuf, &ib_reqs);
    var ib_mem: u64 = 0;
    const ib_mai = VkMemoryAllocateInfo{ .allocationSize = ib_reqs.size, .memoryTypeIndex = findMem(&mprops, ib_reqs.memoryTypeBits, 0x06) };
    if (vkAllocMem(dev, &ib_mai, null, &ib_mem) != 0) ExitProcess(58);
    if (vkBindBuf(dev, ibuf, ib_mem, 0) != 0) ExitProcess(59);
    var ib_ptr: ?[*]u8 = null;
    if (vkMapMem(dev, ib_mem, 0, ib_bytes, 0, &ib_ptr) != 0 or ib_ptr == null) ExitProcess(60);
    const i_src = std.mem.asBytes(&INDICES);
    @memcpy(ib_ptr.?[0..i_src.len], i_src);
    vkUnmapMem(dev, ib_mem);

    // 5. Readback staging buffer (64x64 RGBA8)
    var read_buf: u64 = 0;
    const rb_ci = VkBufferCreateInfo{ .size = 64 * 64 * 4, .usage = 2 }; // TRANSFER_DST_BIT
    if (vkCreateBuf(dev, &rb_ci, null, &read_buf) != 0) ExitProcess(61);
    var rb_reqs: VkMemoryRequirements = undefined;
    vkGetBufReqs(dev, read_buf, &rb_reqs);
    var rb_mem: u64 = 0;
    const rb_mai = VkMemoryAllocateInfo{ .allocationSize = rb_reqs.size, .memoryTypeIndex = findMem(&mprops, rb_reqs.memoryTypeBits, 0x06) };
    if (vkAllocMem(dev, &rb_mai, null, &rb_mem) != 0) ExitProcess(62);
    if (vkBindBuf(dev, read_buf, rb_mem, 0) != 0) ExitProcess(63);

    // 6. RenderPass (color + depth) & Framebuffer
    const atts = [2]VkAttachmentDescription{
        .{ .format = 37, .storeOp = 0, .finalLayout = 6 }, // COLOR -> TRANSFER_SRC_OPTIMAL
        .{ .format = 126, .storeOp = 1, .finalLayout = 3 }, // DEPTH -> DEPTH_STENCIL_ATTACHMENT_OPTIMAL
    };
    const color_ref = VkAttachmentReference{ .attachment = 0, .layout = 2 }; // COLOR_ATTACHMENT_OPTIMAL
    const depth_ref = VkAttachmentReference{ .attachment = 1, .layout = 3 }; // DEPTH_STENCIL_ATTACHMENT_OPTIMAL
    const sub = VkSubpassDescription{ .pColor = &color_ref, .pDepth = &depth_ref };
    const rp_ci = VkRenderPassCreateInfo{ .pAtts = &atts, .pSubs = &sub };
    var rp: u64 = 0;
    if (vkCreateRP(dev, &rp_ci, null, &rp) != 0) ExitProcess(64);

    const fb_atts = [2]u64{ color_iv, depth_iv };
    const fb_ci = VkFramebufferCreateInfo{ .renderPass = rp, .pAtts = &fb_atts };
    var fb: u64 = 0;
    if (vkCreateFB(dev, &fb_ci, null, &fb) != 0) ExitProcess(65);

    // 7. SPIR-V Shader Modules, Push Constant Pipeline Layout, Depth-Tested Graphics Pipeline
    var vsm: u64 = 0;
    var fsm: u64 = 0;
    const vsm_ci = VkShaderModuleCreateInfo{ .codeSize = VERT_SPIRV.len * 4, .pCode = &VERT_SPIRV };
    const fsm_ci = VkShaderModuleCreateInfo{ .codeSize = FRAG_SPIRV.len * 4, .pCode = &FRAG_SPIRV };
    if (vkCreateSM(dev, &vsm_ci, null, &vsm) != 0) ExitProcess(66);
    if (vkCreateSM(dev, &fsm_ci, null, &fsm) != 0) ExitProcess(67);

    const pc_range = VkPushConstantRange{};
    var pl: u64 = 0;
    const pl_ci = VkPipelineLayoutCreateInfo{ .pPCs = &pc_range };
    if (vkCreatePL(dev, &pl_ci, null, &pl) != 0) ExitProcess(68);

    const stages = [2]VkPipelineShaderStageCreateInfo{
        .{ .stage = 1, .module = vsm },
        .{ .stage = 0x10, .module = fsm },
    };
    const vbind = VkVertexInputBindingDescription{};
    const vattrs = [2]VkVertexInputAttributeDescription{
        .{ .location = 0, .offset = 0 },
        .{ .location = 1, .offset = 12 },
    };
    const vi = VkPipelineVertexInputStateCreateInfo{ .pB = &vbind, .pA = &vattrs };
    const ia = VkPipelineInputAssemblyStateCreateInfo{};
    const vp = VkViewport{};
    const sc = VkRect2D{};
    const vps = VkPipelineViewportStateCreateInfo{ .pVp = &vp, .pSc = &sc };
    const rs = VkPipelineRasterizationStateCreateInfo{};
    const ms = VkPipelineMultisampleStateCreateInfo{};
    const ds = VkPipelineDepthStencilStateCreateInfo{ .depthTestEnable = 1, .depthWriteEnable = 1, .depthCompareOp = 1 };
    const cba = VkPipelineColorBlendAttachmentState{};
    const cb_st = VkPipelineColorBlendStateCreateInfo{ .pAtts = &cba };
    const gp_ci = VkGraphicsPipelineCreateInfo{
        .pStages = &stages,
        .pVertexInputState = &vi,
        .pInputAssemblyState = &ia,
        .pViewportState = &vps,
        .pRasterizationState = &rs,
        .pMultisampleState = &ms,
        .pDepth = &ds,
        .pColorBlendState = &cb_st,
        .layout = pl,
        .renderPass = rp,
    };
    var pipe: [1]u64 = .{0};
    if (vkCreateGP(dev, 0, 1, &gp_ci, null, &pipe) != 0) ExitProcess(69);

    // 8. Record RenderPass -> PushConstants -> BindVertex/Index -> DrawIndexed(12) -> CopyImageToBuffer
    var pool: u64 = 0;
    const pool_ci = VkCommandPoolCreateInfo{};
    if (vkCreatePool(dev, &pool_ci, null, &pool) != 0) ExitProcess(70);
    var cb: [1]?*anyopaque = .{null};
    const cb_ai = VkCommandBufferAllocateInfo{ .commandPool = pool };
    if (vkAllocCB(dev, &cb_ai, &cb) != 0) ExitProcess(71);
    const cb_bi = VkCommandBufferBeginInfo{};
    if (vkBeginCB(cb[0], &cb_bi) != 0) ExitProcess(72);

    const clears = [2]VkClearValue{
        .{ .color = .{ 0.05, 0.05, 0.15, 1.0 } },
        .{ .depthStencil = .{ .depth = 1.0, .stencil = 0 } },
    };
    const rp_bi = VkRenderPassBeginInfo{ .renderPass = rp, .framebuffer = fb, .pClear = &clears };
    vkBeginRP(cb[0], &rp_bi, 0);
    vkBindPipe(cb[0], 0, pipe[0]);
    vkPushConst(cb[0], pl, 1, 0, 64, &IDENTITY_MVP);
    const vbufs = [1]u64{vbuf};
    const voffs = [1]u64{0};
    vkBindVB(cb[0], 0, 1, &vbufs, &voffs);
    vkBindIB(cb[0], ibuf, 0, 0); // VK_INDEX_TYPE_UINT16
    vkDrawIdx(cb[0], 12, 1, 0, 0, 0);
    vkEndRP(cb[0]);

    const copy_reg = VkBufferImageCopy{};
    vkCopyImgBuf(cb[0], color_img, 6, read_buf, 1, &copy_reg);
    if (vkEndCB(cb[0]) != 0) ExitProcess(73);

    var fence: u64 = 0;
    const f_ci = VkFenceCreateInfo{};
    if (vkCreateFence(dev, &f_ci, null, &fence) != 0) ExitProcess(74);
    const si = VkSubmitInfo{ .pCBs = &cb[0] };
    if (vkSubmit(queue, 1, &si, fence) != 0) ExitProcess(75);
    const fences = [1]u64{fence};
    if (vkWaitFences(dev, 1, &fences, 1, 5_000_000_000) != 0) ExitProcess(76);

    // 9. Verify pixels:
    //    Corner (2,2)   -> dark clear blue (r < 30, g < 30, b > 25)
    //    Center (32,32) -> near emerald green (r < 20, g > 230, b > 100), proving depth test rejected far magenta quad!
    //    Outer (12,32)  -> far magenta (r > 230, g < 20, b > 230), proving far quad rendered where unobscured!
    var px: ?[*]u8 = null;
    if (vkMapMem(dev, rb_mem, 0, 64 * 64 * 4, 0, &px) != 0 or px == null) ExitProcess(77);
    const corner_off: usize = (2 * 64 + 2) * 4;
    const corner_r = px.?[corner_off + 0];
    const corner_g = px.?[corner_off + 1];
    const corner_b = px.?[corner_off + 2];

    const center_off: usize = (32 * 64 + 32) * 4;
    const center_r = px.?[center_off + 0];
    const center_g = px.?[center_off + 1];
    const center_b = px.?[center_off + 2];

    const outer_off: usize = (32 * 64 + 12) * 4;
    const outer_r = px.?[outer_off + 0];
    const outer_g = px.?[outer_off + 1];
    const outer_b = px.?[outer_off + 2];
    vkUnmapMem(dev, rb_mem);

    if (corner_r >= 30 or corner_g >= 30 or corner_b <= 25) ExitProcess(78);
    if (center_r >= 20 or center_g <= 230 or center_b <= 100) ExitProcess(79);
    if (outer_r <= 230 or outer_g >= 20 or outer_b <= 230) ExitProcess(80);

    var msg: [384]u8 = @splat(0);
    var pos: usize = 0;
    const prefix = "VODKA_VULKAN_3D_DEPTH_RENDER_OK (64x64 RGBA8+D32F indexed mesh+depth+push_constants verified on ";
    for (prefix) |c| {
        msg[pos] = c;
        pos += 1;
    }
    var gi: usize = 0;
    while (gi < props.deviceName.len and props.deviceName[gi] != 0 and pos + 4 < msg.len) : (gi += 1) {
        msg[pos] = props.deviceName[gi];
        pos += 1;
    }
    msg[pos] = ')';
    pos += 1;
    msg[pos] = '\n';
    pos += 1;
    _ = WriteFile(stdout, &msg, @intCast(pos), &written, null);

    vkDestroyFence(dev, fence, null);
    vkDestroyPool(dev, pool, null);
    vkDestroyP(dev, pipe[0], null);
    vkDestroyPL(dev, pl, null);
    vkDestroySM(dev, fsm, null);
    vkDestroySM(dev, vsm, null);
    vkDestroyFB(dev, fb, null);
    vkDestroyRP(dev, rp, null);
    vkDestroyBuf(dev, read_buf, null);
    vkFreeMem(dev, rb_mem, null);
    vkDestroyBuf(dev, ibuf, null);
    vkFreeMem(dev, ib_mem, null);
    vkDestroyBuf(dev, vbuf, null);
    vkFreeMem(dev, vb_mem, null);
    vkDestroyIV(dev, depth_iv, null);
    vkDestroyImg(dev, depth_img, null);
    vkFreeMem(dev, dimg_mem, null);
    vkDestroyIV(dev, color_iv, null);
    vkDestroyImg(dev, color_img, null);
    vkFreeMem(dev, cimg_mem, null);
    vkDestroyDev(dev, null);
    vkDestroyInst(inst, null);
    ExitProcess(0);
}
