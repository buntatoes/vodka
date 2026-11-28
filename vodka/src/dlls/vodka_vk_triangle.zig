// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 10 live PE64 Vulkan SPIR-V Graphics Triangle Render binary (vodka_vk_triangle.exe).
// Compiles real SPIR-V vertex + fragment shaders, creates a 64x64 RGBA8 VkImage + VkImageView +
// VkRenderPass + VkFramebuffer + VkGraphicsPipeline, clears to dark blue (0, 0, 128, 255),
// draws a coral-red triangle (255, 64, 32, 255) on the live host Vulkan GPU,
// copies the rendered framebuffer back to host memory, and verifies exact pixel colors!

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

const VERT_SPIRV = [_]u32{
    0x07230203, 0x00010000, 0x0008000b, 0x00000028, 0x00000000, 0x00020011, 0x00000001, 0x0006000b,
    0x00000001, 0x4c534c47, 0x6474732e, 0x3035342e, 0x00000000, 0x0003000e, 0x00000000, 0x00000001,
    0x0007000f, 0x00000000, 0x00000004, 0x6e69616d, 0x00000000, 0x0000000d, 0x0000001b, 0x00030003,
    0x00000002, 0x000001c2, 0x00040005, 0x00000004, 0x6e69616d, 0x00000000, 0x00060005, 0x0000000b,
    0x505f6c67, 0x65567265, 0x78657472, 0x00000000, 0x00060006, 0x0000000b, 0x00000000, 0x505f6c67,
    0x7469736f, 0x006e6f69, 0x00070006, 0x0000000b, 0x00000001, 0x505f6c67, 0x746e696f, 0x657a6953,
    0x00000000, 0x00070006, 0x0000000b, 0x00000002, 0x435f6c67, 0x4470696c, 0x61747369, 0x0065636e,
    0x00070006, 0x0000000b, 0x00000003, 0x435f6c67, 0x446c6c75, 0x61747369, 0x0065636e, 0x00030005,
    0x0000000d, 0x00000000, 0x00060005, 0x0000001b, 0x565f6c67, 0x65747265, 0x646e4978, 0x00007865,
    0x00050005, 0x0000001e, 0x65646e69, 0x6c626178, 0x00000065, 0x00030047, 0x0000000b, 0x00000002,
    0x00050048, 0x0000000b, 0x00000000, 0x0000000b, 0x00000000, 0x00050048, 0x0000000b, 0x00000001,
    0x0000000b, 0x00000001, 0x00050048, 0x0000000b, 0x00000002, 0x0000000b, 0x00000003, 0x00050048,
    0x0000000b, 0x00000003, 0x0000000b, 0x00000004, 0x00040047, 0x0000001b, 0x0000000b, 0x0000002a,
    0x00020013, 0x00000002, 0x00030021, 0x00000003, 0x00000002, 0x00030016, 0x00000006, 0x00000020,
    0x00040017, 0x00000007, 0x00000006, 0x00000004, 0x00040015, 0x00000008, 0x00000020, 0x00000000,
    0x0004002b, 0x00000008, 0x00000009, 0x00000001, 0x0004001c, 0x0000000a, 0x00000006, 0x00000009,
    0x0006001e, 0x0000000b, 0x00000007, 0x00000006, 0x0000000a, 0x0000000a, 0x00040020, 0x0000000c,
    0x00000003, 0x0000000b, 0x0004003b, 0x0000000c, 0x0000000d, 0x00000003, 0x00040015, 0x0000000e,
    0x00000020, 0x00000001, 0x0004002b, 0x0000000e, 0x0000000f, 0x00000000, 0x00040017, 0x00000010,
    0x00000006, 0x00000002, 0x0004002b, 0x00000008, 0x00000011, 0x00000003, 0x0004001c, 0x00000012,
    0x00000010, 0x00000011, 0x0004002b, 0x00000006, 0x00000013, 0x00000000, 0x0004002b, 0x00000006,
    0x00000014, 0xbf400000, 0x0005002c, 0x00000010, 0x00000015, 0x00000013, 0x00000014, 0x0004002b,
    0x00000006, 0x00000016, 0x3f400000, 0x0005002c, 0x00000010, 0x00000017, 0x00000016, 0x00000016,
    0x0005002c, 0x00000010, 0x00000018, 0x00000014, 0x00000016, 0x0006002c, 0x00000012, 0x00000019,
    0x00000015, 0x00000017, 0x00000018, 0x00040020, 0x0000001a, 0x00000001, 0x0000000e, 0x0004003b,
    0x0000001a, 0x0000001b, 0x00000001, 0x00040020, 0x0000001d, 0x00000007, 0x00000012, 0x00040020,
    0x0000001f, 0x00000007, 0x00000010, 0x0004002b, 0x00000006, 0x00000022, 0x3f800000, 0x00040020,
    0x00000026, 0x00000003, 0x00000007, 0x00050036, 0x00000002, 0x00000004, 0x00000000, 0x00000003,
    0x000200f8, 0x00000005, 0x0004003b, 0x0000001d, 0x0000001e, 0x00000007, 0x0004003d, 0x0000000e,
    0x0000001c, 0x0000001b, 0x0003003e, 0x0000001e, 0x00000019, 0x00050041, 0x0000001f, 0x00000020,
    0x0000001e, 0x0000001c, 0x0004003d, 0x00000010, 0x00000021, 0x00000020, 0x00050051, 0x00000006,
    0x00000023, 0x00000021, 0x00000000, 0x00050051, 0x00000006, 0x00000024, 0x00000021, 0x00000001,
    0x00070050, 0x00000007, 0x00000025, 0x00000023, 0x00000024, 0x00000013, 0x00000022, 0x00050041,
    0x00000026, 0x00000027, 0x0000000d, 0x0000000f, 0x0003003e, 0x00000027, 0x00000025, 0x000100fd,
    0x00010038,
};

const FRAG_SPIRV = [_]u32{
    0x07230203, 0x00010000, 0x0008000b, 0x0000000e, 0x00000000, 0x00020011, 0x00000001, 0x0006000b,
    0x00000001, 0x4c534c47, 0x6474732e, 0x3035342e, 0x00000000, 0x0003000e, 0x00000000, 0x00000001,
    0x0006000f, 0x00000004, 0x00000004, 0x6e69616d, 0x00000000, 0x00000009, 0x00030010, 0x00000004,
    0x00000007, 0x00030003, 0x00000002, 0x000001c2, 0x00040005, 0x00000004, 0x6e69616d, 0x00000000,
    0x00050005, 0x00000009, 0x4374756f, 0x726f6c6f, 0x00000000, 0x00040047, 0x00000009, 0x0000001e,
    0x00000000, 0x00020013, 0x00000002, 0x00030021, 0x00000003, 0x00000002, 0x00030016, 0x00000006,
    0x00000020, 0x00040017, 0x00000007, 0x00000006, 0x00000004, 0x00040020, 0x00000008, 0x00000003,
    0x00000007, 0x0004003b, 0x00000008, 0x00000009, 0x00000003, 0x0004002b, 0x00000006, 0x0000000a,
    0x3f800000, 0x0004002b, 0x00000006, 0x0000000b, 0x3e800000, 0x0004002b, 0x00000006, 0x0000000c,
    0x3e000000, 0x0007002c, 0x00000007, 0x0000000d, 0x0000000a, 0x0000000b, 0x0000000c, 0x0000000a,
    0x00050036, 0x00000002, 0x00000004, 0x00000000, 0x00000003, 0x000200f8, 0x00000005, 0x0003003e,
    0x00000009, 0x0000000d, 0x000100fd, 0x00010038,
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
const VkBufferCreateInfo = extern struct { sType: u32 = 12, pNext: ?*const anyopaque = null, flags: u32 = 0, size: u64 = 64 * 64 * 4, usage: u32 = 2, sharingMode: u32 = 0, qcnt: u32 = 0, qidx: ?*const u32 = null };
const VkMemoryRequirements = extern struct { size: u64, alignment: u64, memoryTypeBits: u32 };
const VkMemoryAllocateInfo = extern struct { sType: u32 = 5, pNext: ?*const anyopaque = null, allocationSize: u64, memoryTypeIndex: u32 };
const VkAttachmentDescription = extern struct { flags: u32 = 0, format: u32 = 37, samples: u32 = 1, loadOp: u32 = 1, storeOp: u32 = 0, stencilLoadOp: u32 = 2, stencilStoreOp: u32 = 1, initialLayout: u32 = 0, finalLayout: u32 = 6 };
const VkAttachmentReference = extern struct { attachment: u32 = 0, layout: u32 = 2 };
const VkSubpassDescription = extern struct { flags: u32 = 0, bindPoint: u32 = 0, inCnt: u32 = 0, pIn: ?*const anyopaque = null, colorCnt: u32 = 1, pColor: *const VkAttachmentReference, pResolve: ?*const anyopaque = null, pDepth: ?*const anyopaque = null, presCnt: u32 = 0, pPres: ?*const u32 = null };
const VkRenderPassCreateInfo = extern struct { sType: u32 = 38, pNext: ?*const anyopaque = null, flags: u32 = 0, attCnt: u32 = 1, pAtts: *const VkAttachmentDescription, subCnt: u32 = 1, pSubs: *const VkSubpassDescription, depCnt: u32 = 0, pDeps: ?*const anyopaque = null };
const VkFramebufferCreateInfo = extern struct { sType: u32 = 37, pNext: ?*const anyopaque = null, flags: u32 = 0, renderPass: u64, attCnt: u32 = 1, pAtts: *const u64, width: u32 = 64, height: u32 = 64, layers: u32 = 1 };
const VkShaderModuleCreateInfo = extern struct { sType: u32 = 16, pNext: ?*const anyopaque = null, flags: u32 = 0, codeSize: usize, pCode: [*]const u32 };
const VkPipelineLayoutCreateInfo = extern struct { sType: u32 = 30, pNext: ?*const anyopaque = null, flags: u32 = 0, setCnt: u32 = 0, pSets: ?*const u64 = null, pcCnt: u32 = 0, pPCs: ?*const anyopaque = null };
const VkPipelineShaderStageCreateInfo = extern struct { sType: u32 = 18, pNext: ?*const anyopaque = null, flags: u32 = 0, stage: u32, module: u64, pName: [*:0]const u8 = "main", pSpec: ?*const anyopaque = null };
const VkPipelineVertexInputStateCreateInfo = extern struct { sType: u32 = 19, pNext: ?*const anyopaque = null, flags: u32 = 0, bCnt: u32 = 0, pB: ?*const anyopaque = null, aCnt: u32 = 0, pA: ?*const anyopaque = null };
const VkPipelineInputAssemblyStateCreateInfo = extern struct { sType: u32 = 20, pNext: ?*const anyopaque = null, flags: u32 = 0, topology: u32 = 3, restart: u32 = 0 };
const VkViewport = extern struct { x: f32 = 0, y: f32 = 0, w: f32 = 64, h: f32 = 64, minDepth: f32 = 0, maxDepth: f32 = 1 };
const VkRect2D = extern struct { x: i32 = 0, y: i32 = 0, w: u32 = 64, h: u32 = 64 };
const VkPipelineViewportStateCreateInfo = extern struct { sType: u32 = 22, pNext: ?*const anyopaque = null, flags: u32 = 0, vpCnt: u32 = 1, pVp: *const VkViewport, scCnt: u32 = 1, pSc: *const VkRect2D };
const VkPipelineRasterizationStateCreateInfo = extern struct { sType: u32 = 23, pNext: ?*const anyopaque = null, flags: u32 = 0, clamp: u32 = 0, discard: u32 = 0, polyMode: u32 = 0, cullMode: u32 = 0, frontFace: u32 = 0, bias: u32 = 0, biasConst: f32 = 0, biasClamp: f32 = 0, biasSlope: f32 = 0, lineWidth: f32 = 1.0 };
const VkPipelineMultisampleStateCreateInfo = extern struct { sType: u32 = 24, pNext: ?*const anyopaque = null, flags: u32 = 0, samples: u32 = 1, shading: u32 = 0, minShading: f32 = 1.0, pMask: ?*const u32 = null, a2c: u32 = 0, a2o: u32 = 0 };
const VkPipelineColorBlendAttachmentState = extern struct { blendEnable: u32 = 0, s0: u32 = 0, s1: u32 = 0, s2: u32 = 0, s3: u32 = 0, s4: u32 = 0, s5: u32 = 0, colorWriteMask: u32 = 0xF };
const VkPipelineColorBlendStateCreateInfo = extern struct { sType: u32 = 26, pNext: ?*const anyopaque = null, flags: u32 = 0, logicOpEnable: u32 = 0, logicOp: u32 = 0, attCnt: u32 = 1, pAtts: *const VkPipelineColorBlendAttachmentState, constants: [4]f32 = .{ 0, 0, 0, 0 } };
const VkGraphicsPipelineCreateInfo = extern struct { sType: u32 = 28, pNext: ?*const anyopaque = null, flags: u32 = 0, stageCount: u32 = 2, pStages: [*]const VkPipelineShaderStageCreateInfo, pVertexInputState: *const VkPipelineVertexInputStateCreateInfo, pInputAssemblyState: *const VkPipelineInputAssemblyStateCreateInfo, pTess: ?*const anyopaque = null, pViewportState: *const VkPipelineViewportStateCreateInfo, pRasterizationState: *const VkPipelineRasterizationStateCreateInfo, pMultisampleState: *const VkPipelineMultisampleStateCreateInfo, pDepth: ?*const anyopaque = null, pColorBlendState: *const VkPipelineColorBlendStateCreateInfo, pDynamic: ?*const anyopaque = null, layout: u64, renderPass: u64, subpass: u32 = 0, basePipe: u64 = 0, baseIdx: i32 = -1 };
const VkClearColorValue = extern struct { r: f32 = 0.0, g: f32 = 0.0, b: f32 = 0.5, a: f32 = 1.0 };
const VkRenderPassBeginInfo = extern struct { sType: u32 = 43, pNext: ?*const anyopaque = null, renderPass: u64, framebuffer: u64, renderArea: VkRect2D = .{}, clearCnt: u32 = 1, pClear: *const VkClearColorValue };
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
    const vkDraw = load(vk, *const fn (?*anyopaque, u32, u32, u32, u32) callconv(.winapi) void, "vkCmdDraw");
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

    // 1. Create 64x64 RGBA8 GPU color target image + backing memory + view
    var img: u64 = 0;
    const img_ci = VkImageCreateInfo{};
    if (vkCreateImg(dev, &img_ci, null, &img) != 0) ExitProcess(45);
    var img_reqs: VkMemoryRequirements = undefined;
    vkGetImgReqs(dev, img, &img_reqs);
    var img_mem: u64 = 0;
    const img_mai = VkMemoryAllocateInfo{ .allocationSize = img_reqs.size, .memoryTypeIndex = findMem(&mprops, img_reqs.memoryTypeBits, 1) };
    if (vkAllocMem(dev, &img_mai, null, &img_mem) != 0) ExitProcess(46);
    if (vkBindImg(dev, img, img_mem, 0) != 0) ExitProcess(47);

    var iv: u64 = 0;
    const iv_ci = VkImageViewCreateInfo{ .image = img };
    if (vkCreateIV(dev, &iv_ci, null, &iv) != 0) ExitProcess(48);

    // 2. Host-visible readback staging buffer
    var read_buf: u64 = 0;
    const rb_ci = VkBufferCreateInfo{};
    if (vkCreateBuf(dev, &rb_ci, null, &read_buf) != 0) ExitProcess(49);
    var rb_reqs: VkMemoryRequirements = undefined;
    vkGetBufReqs(dev, read_buf, &rb_reqs);
    var rb_mem: u64 = 0;
    const rb_mai = VkMemoryAllocateInfo{ .allocationSize = rb_reqs.size, .memoryTypeIndex = findMem(&mprops, rb_reqs.memoryTypeBits, 0x06) };
    if (vkAllocMem(dev, &rb_mai, null, &rb_mem) != 0) ExitProcess(50);
    if (vkBindBuf(dev, read_buf, rb_mem, 0) != 0) ExitProcess(51);

    // 3. RenderPass + Framebuffer
    const att = VkAttachmentDescription{};
    const att_ref = VkAttachmentReference{};
    const sub = VkSubpassDescription{ .pColor = &att_ref };
    const rp_ci = VkRenderPassCreateInfo{ .pAtts = &att, .pSubs = &sub };
    var rp: u64 = 0;
    if (vkCreateRP(dev, &rp_ci, null, &rp) != 0) ExitProcess(52);

    const fb_ci = VkFramebufferCreateInfo{ .renderPass = rp, .pAtts = &iv };
    var fb: u64 = 0;
    if (vkCreateFB(dev, &fb_ci, null, &fb) != 0) ExitProcess(53);

    // 4. Compile SPIR-V Vertex + Fragment shaders + Graphics Pipeline
    var vsm: u64 = 0;
    var fsm: u64 = 0;
    const vsm_ci = VkShaderModuleCreateInfo{ .codeSize = VERT_SPIRV.len * 4, .pCode = &VERT_SPIRV };
    const fsm_ci = VkShaderModuleCreateInfo{ .codeSize = FRAG_SPIRV.len * 4, .pCode = &FRAG_SPIRV };
    if (vkCreateSM(dev, &vsm_ci, null, &vsm) != 0) ExitProcess(54);
    if (vkCreateSM(dev, &fsm_ci, null, &fsm) != 0) ExitProcess(55);

    var pl: u64 = 0;
    const pl_ci = VkPipelineLayoutCreateInfo{};
    if (vkCreatePL(dev, &pl_ci, null, &pl) != 0) ExitProcess(56);

    const stages = [2]VkPipelineShaderStageCreateInfo{
        .{ .stage = 1, .module = vsm }, // VERTEX_BIT
        .{ .stage = 0x10, .module = fsm }, // FRAGMENT_BIT
    };
    const vi = VkPipelineVertexInputStateCreateInfo{};
    const ia = VkPipelineInputAssemblyStateCreateInfo{};
    const vp = VkViewport{};
    const sc = VkRect2D{};
    const vps = VkPipelineViewportStateCreateInfo{ .pVp = &vp, .pSc = &sc };
    const rs = VkPipelineRasterizationStateCreateInfo{};
    const ms = VkPipelineMultisampleStateCreateInfo{};
    const cba = VkPipelineColorBlendAttachmentState{};
    const cb_st = VkPipelineColorBlendStateCreateInfo{ .pAtts = &cba };
    const gp_ci = VkGraphicsPipelineCreateInfo{
        .pStages = &stages,
        .pVertexInputState = &vi,
        .pInputAssemblyState = &ia,
        .pViewportState = &vps,
        .pRasterizationState = &rs,
        .pMultisampleState = &ms,
        .pColorBlendState = &cb_st,
        .layout = pl,
        .renderPass = rp,
    };
    var pipe: [1]u64 = .{0};
    if (vkCreateGP(dev, 0, 1, &gp_ci, null, &pipe) != 0) ExitProcess(57);

    // 5. Record RenderPass -> vkCmdDraw(3) -> CopyImageToBuffer -> Submit -> Fence Wait
    var pool: u64 = 0;
    const pool_ci = VkCommandPoolCreateInfo{};
    if (vkCreatePool(dev, &pool_ci, null, &pool) != 0) ExitProcess(58);
    var cb: [1]?*anyopaque = .{null};
    const cb_ai = VkCommandBufferAllocateInfo{ .commandPool = pool };
    if (vkAllocCB(dev, &cb_ai, &cb) != 0) ExitProcess(59);
    const cb_bi = VkCommandBufferBeginInfo{};
    if (vkBeginCB(cb[0], &cb_bi) != 0) ExitProcess(60);

    const clear = VkClearColorValue{};
    const rp_bi = VkRenderPassBeginInfo{ .renderPass = rp, .framebuffer = fb, .pClear = &clear };
    vkBeginRP(cb[0], &rp_bi, 0);
    vkBindPipe(cb[0], 0, pipe[0]); // VK_PIPELINE_BIND_POINT_GRAPHICS = 0
    vkDraw(cb[0], 3, 1, 0, 0);
    vkEndRP(cb[0]);

    const copy_reg = VkBufferImageCopy{};
    vkCopyImgBuf(cb[0], img, 6, read_buf, 1, &copy_reg); // TRANSFER_SRC_OPTIMAL = 6
    if (vkEndCB(cb[0]) != 0) ExitProcess(61);

    var fence: u64 = 0;
    const f_ci = VkFenceCreateInfo{};
    if (vkCreateFence(dev, &f_ci, null, &fence) != 0) ExitProcess(62);
    const si = VkSubmitInfo{ .pCBs = &cb[0] };
    if (vkSubmit(queue, 1, &si, fence) != 0) ExitProcess(63);
    const fences = [1]u64{fence};
    if (vkWaitFences(dev, 1, &fences, 1, 5_000_000_000) != 0) ExitProcess(64);

    // 6. Verify rendered pixels! Corner (0,0) = clear blue (0,0,128,255); Center (32,32) = coral triangle (255,64,32,255)
    var px: ?[*]u8 = null;
    if (vkMapMem(dev, rb_mem, 0, 64 * 64 * 4, 0, &px) != 0 or px == null) ExitProcess(65);
    const corner_r = px.?[0];
    const corner_g = px.?[1];
    const corner_b = px.?[2];
    const c_off: usize = (32 * 64 + 32) * 4;
    const center_r = px.?[c_off + 0];
    const center_g = px.?[c_off + 1];
    const center_b = px.?[c_off + 2];
    vkUnmapMem(dev, rb_mem);

    if (corner_r != 0 or corner_g != 0 or corner_b < 120 or corner_b > 136) ExitProcess(66);
    if (center_r < 250 or center_g < 58 or center_g > 70 or center_b < 26 or center_b > 38) ExitProcess(67);

    var msg: [384]u8 = @splat(0);
    var pos: usize = 0;
    const prefix = "VODKA_VULKAN_TRIANGLE_RENDER_OK (64x64 RGBA8: corner=blue, center=coral-triangle on ";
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
    vkDestroyIV(dev, iv, null);
    vkDestroyImg(dev, img, null);
    vkFreeMem(dev, img_mem, null);
    vkDestroyDev(dev, null);
    vkDestroyInst(inst, null);
    ExitProcess(0);
}
