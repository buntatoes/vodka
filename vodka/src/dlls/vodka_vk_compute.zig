// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 9 live PE64 Vulkan SPIR-V GPU Compute Shader execution binary (vodka_vk_compute.exe).
// Compiles a validated SPIR-V 1.0 compute shader (`data[i] = data[i] * 2 + 7`) on the host
// Vulkan ICD, binds a 16-element uint32 GPU storage buffer, dispatches a live hardware compute
// workgroup on AMD Radeon RX 7900 XT (RADV), and verifies all 16 GPU-computed outputs!

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

// spirv-val validated SPIR-V 1.0 compute shader:
//   layout(local_size_x = 16) in;
//   layout(set = 0, binding = 0) buffer Buf { uint data[]; };
//   void main() { uint i = gl_GlobalInvocationID.x; data[i] = data[i] * 2u + 7u; }
const COMPUTE_SPIRV = [_]u32{
    0x07230203, 0x00010000, 0x0008000b, 0x00000023, 0x00000000, 0x00020011, 0x00000001, 0x0006000b,
    0x00000001, 0x4c534c47, 0x6474732e, 0x3035342e, 0x00000000, 0x0003000e, 0x00000000, 0x00000001,
    0x0006000f, 0x00000005, 0x00000004, 0x6e69616d, 0x00000000, 0x0000000b, 0x00060010, 0x00000004,
    0x00000011, 0x00000010, 0x00000001, 0x00000001, 0x00030003, 0x00000002, 0x000001c2, 0x00040005,
    0x00000004, 0x6e69616d, 0x00000000, 0x00030005, 0x00000008, 0x00000069, 0x00080005, 0x0000000b,
    0x475f6c67, 0x61626f6c, 0x766e496c, 0x7461636f, 0x496e6f69, 0x00000044, 0x00030005, 0x00000011,
    0x00667542, 0x00050006, 0x00000011, 0x00000000, 0x61746164, 0x00000000, 0x00030005, 0x00000013,
    0x00000000, 0x00040047, 0x0000000b, 0x0000000b, 0x0000001c, 0x00040047, 0x00000010, 0x00000006,
    0x00000004, 0x00030047, 0x00000011, 0x00000003, 0x00050048, 0x00000011, 0x00000000, 0x00000023,
    0x00000000, 0x00040047, 0x00000013, 0x00000021, 0x00000000, 0x00040047, 0x00000013, 0x00000022,
    0x00000000, 0x00040047, 0x00000022, 0x0000000b, 0x00000019, 0x00020013, 0x00000002, 0x00030021,
    0x00000003, 0x00000002, 0x00040015, 0x00000006, 0x00000020, 0x00000000, 0x00040020, 0x00000007,
    0x00000007, 0x00000006, 0x00040017, 0x00000009, 0x00000006, 0x00000003, 0x00040020, 0x0000000a,
    0x00000001, 0x00000009, 0x0004003b, 0x0000000a, 0x0000000b, 0x00000001, 0x0004002b, 0x00000006,
    0x0000000c, 0x00000000, 0x00040020, 0x0000000d, 0x00000001, 0x00000006, 0x0003001d, 0x00000010,
    0x00000006, 0x0003001e, 0x00000011, 0x00000010, 0x00040020, 0x00000012, 0x00000002, 0x00000011,
    0x0004003b, 0x00000012, 0x00000013, 0x00000002, 0x00040015, 0x00000014, 0x00000020, 0x00000001,
    0x0004002b, 0x00000014, 0x00000015, 0x00000000, 0x00040020, 0x00000018, 0x00000002, 0x00000006,
    0x0004002b, 0x00000006, 0x0000001b, 0x00000002, 0x0004002b, 0x00000006, 0x0000001d, 0x00000007,
    0x0004002b, 0x00000006, 0x00000020, 0x00000010, 0x0004002b, 0x00000006, 0x00000021, 0x00000001,
    0x0006002c, 0x00000009, 0x00000022, 0x00000020, 0x00000021, 0x00000021, 0x00050036, 0x00000002,
    0x00000004, 0x00000000, 0x00000003, 0x000200f8, 0x00000005, 0x0004003b, 0x00000007, 0x00000008,
    0x00000007, 0x00050041, 0x0000000d, 0x0000000e, 0x0000000b, 0x0000000c, 0x0004003d, 0x00000006,
    0x0000000f, 0x0000000e, 0x0003003e, 0x00000008, 0x0000000f, 0x0004003d, 0x00000006, 0x00000016,
    0x00000008, 0x0004003d, 0x00000006, 0x00000017, 0x00000008, 0x00060041, 0x00000018, 0x00000019,
    0x00000013, 0x00000015, 0x00000017, 0x0004003d, 0x00000006, 0x0000001a, 0x00000019, 0x00050084,
    0x00000006, 0x0000001c, 0x0000001a, 0x0000001b, 0x00050080, 0x00000006, 0x0000001e, 0x0000001c,
    0x0000001d, 0x00060041, 0x00000018, 0x0000001f, 0x00000013, 0x00000015, 0x00000016, 0x0003003e,
    0x0000001f, 0x0000001e, 0x000100fd, 0x00010038,
};

const VkInstanceCreateInfo = extern struct { sType: u32 = 1, pNext: ?*const anyopaque = null, flags: u32 = 0, pApp: ?*const anyopaque = null, lcnt: u32 = 0, lnames: ?*const anyopaque = null, ecnt: u32 = 0, enames: ?*const anyopaque = null };
const VkDeviceQueueCreateInfo = extern struct { sType: u32 = 2, pNext: ?*const anyopaque = null, flags: u32 = 0, qfam: u32 = 0, qcnt: u32 = 1, prio: *const f32 };
const VkDeviceCreateInfo = extern struct { sType: u32 = 3, pNext: ?*const anyopaque = null, flags: u32 = 0, qcnt: u32 = 1, qcis: *const VkDeviceQueueCreateInfo, lcnt: u32 = 0, lnames: ?*const anyopaque = null, ecnt: u32 = 0, enames: ?*const anyopaque = null, feats: ?*const anyopaque = null };
const VkMemoryType = extern struct { propertyFlags: u32, heapIndex: u32 };
const VkMemoryHeap = extern struct { size: u64, flags: u32, _pad: u32 = 0 };
const VkPhysicalDeviceMemoryProperties = extern struct { memoryTypeCount: u32, memoryTypes: [32]VkMemoryType, memoryHeapCount: u32, memoryHeaps: [16]VkMemoryHeap };
const VkPhysicalDeviceProperties = extern struct { apiVersion: u32, driverVersion: u32, vendorID: u32, deviceID: u32, deviceType: u32, deviceName: [256]u8, uuid: [16]u8, _rest: [1024]u8 };
const VkBufferCreateInfo = extern struct { sType: u32 = 12, pNext: ?*const anyopaque = null, flags: u32 = 0, size: u64 = 64, usage: u32 = 0x20, sharingMode: u32 = 0, qcnt: u32 = 0, qidx: ?*const u32 = null };
const VkMemoryRequirements = extern struct { size: u64, alignment: u64, memoryTypeBits: u32 };
const VkMemoryAllocateInfo = extern struct { sType: u32 = 5, pNext: ?*const anyopaque = null, allocationSize: u64, memoryTypeIndex: u32 };
const VkShaderModuleCreateInfo = extern struct { sType: u32 = 16, pNext: ?*const anyopaque = null, flags: u32 = 0, codeSize: usize, pCode: [*]const u32 };
const VkDescriptorSetLayoutBinding = extern struct { binding: u32 = 0, descriptorType: u32 = 7, descriptorCount: u32 = 1, stageFlags: u32 = 0x20, pImmutableSamplers: ?*const anyopaque = null };
const VkDescriptorSetLayoutCreateInfo = extern struct { sType: u32 = 32, pNext: ?*const anyopaque = null, flags: u32 = 0, bindingCount: u32 = 1, pBindings: *const VkDescriptorSetLayoutBinding };
const VkPipelineLayoutCreateInfo = extern struct { sType: u32 = 30, pNext: ?*const anyopaque = null, flags: u32 = 0, setLayoutCount: u32 = 1, pSetLayouts: *const u64, pushConstantRangeCount: u32 = 0, pPushConstantRanges: ?*const anyopaque = null };
const VkPipelineShaderStageCreateInfo = extern struct { sType: u32 = 18, pNext: ?*const anyopaque = null, flags: u32 = 0, stage: u32 = 0x20, module: u64, pName: [*:0]const u8 = "main", pSpecializationInfo: ?*const anyopaque = null };
const VkComputePipelineCreateInfo = extern struct { sType: u32 = 29, pNext: ?*const anyopaque = null, flags: u32 = 0, stage: VkPipelineShaderStageCreateInfo, layout: u64, basePipelineHandle: u64 = 0, basePipelineIndex: i32 = -1 };
const VkDescriptorPoolSize = extern struct { typ: u32 = 7, descriptorCount: u32 = 1 };
const VkDescriptorPoolCreateInfo = extern struct { sType: u32 = 33, pNext: ?*const anyopaque = null, flags: u32 = 0, maxSets: u32 = 1, poolSizeCount: u32 = 1, pPoolSizes: *const VkDescriptorPoolSize };
const VkDescriptorSetAllocateInfo = extern struct { sType: u32 = 34, pNext: ?*const anyopaque = null, descriptorPool: u64, descriptorSetCount: u32 = 1, pSetLayouts: *const u64 };
const VkDescriptorBufferInfo = extern struct { buffer: u64, offset: u64 = 0, range: u64 = 64 };
const VkWriteDescriptorSet = extern struct { sType: u32 = 35, pNext: ?*const anyopaque = null, dstSet: u64, dstBinding: u32 = 0, dstArrayElement: u32 = 0, descriptorCount: u32 = 1, descriptorType: u32 = 7, pImageInfo: ?*const anyopaque = null, pBufferInfo: *const VkDescriptorBufferInfo, pTexelBufferView: ?*const anyopaque = null };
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
    const vkCreateBuf = load(vk, *const fn (?*anyopaque, *const VkBufferCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateBuffer");
    const vkDestroyBuf = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyBuffer");
    const vkGetBufReqs = load(vk, *const fn (?*anyopaque, u64, *VkMemoryRequirements) callconv(.winapi) void, "vkGetBufferMemoryRequirements");
    const vkAllocMem = load(vk, *const fn (?*anyopaque, *const VkMemoryAllocateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkAllocateMemory");
    const vkFreeMem = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkFreeMemory");
    const vkBindBuf = load(vk, *const fn (?*anyopaque, u64, u64, u64) callconv(.winapi) i32, "vkBindBufferMemory");
    const vkMapMem = load(vk, *const fn (?*anyopaque, u64, u64, u64, u32, *?[*]u32) callconv(.winapi) i32, "vkMapMemory");
    const vkUnmapMem = load(vk, *const fn (?*anyopaque, u64) callconv(.winapi) void, "vkUnmapMemory");
    const vkCreateSM = load(vk, *const fn (?*anyopaque, *const VkShaderModuleCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateShaderModule");
    const vkDestroySM = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyShaderModule");
    const vkCreateDSL = load(vk, *const fn (?*anyopaque, *const VkDescriptorSetLayoutCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateDescriptorSetLayout");
    const vkDestroyDSL = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyDescriptorSetLayout");
    const vkCreatePL = load(vk, *const fn (?*anyopaque, *const VkPipelineLayoutCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreatePipelineLayout");
    const vkDestroyPL = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyPipelineLayout");
    const vkCreateCP = load(vk, *const fn (?*anyopaque, u64, u32, *const VkComputePipelineCreateInfo, ?*const anyopaque, [*]u64) callconv(.winapi) i32, "vkCreateComputePipelines");
    const vkDestroyP = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyPipeline");
    const vkCreateDP = load(vk, *const fn (?*anyopaque, *const VkDescriptorPoolCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateDescriptorPool");
    const vkDestroyDP = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyDescriptorPool");
    const vkAllocDS = load(vk, *const fn (?*anyopaque, *const VkDescriptorSetAllocateInfo, [*]u64) callconv(.winapi) i32, "vkAllocateDescriptorSets");
    const vkUpdateDS = load(vk, *const fn (?*anyopaque, u32, *const VkWriteDescriptorSet, u32, ?*const anyopaque) callconv(.winapi) void, "vkUpdateDescriptorSets");
    const vkCreatePool = load(vk, *const fn (?*anyopaque, *const VkCommandPoolCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32, "vkCreateCommandPool");
    const vkDestroyPool = load(vk, *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void, "vkDestroyCommandPool");
    const vkAllocCB = load(vk, *const fn (?*anyopaque, *const VkCommandBufferAllocateInfo, [*]?*anyopaque) callconv(.winapi) i32, "vkAllocateCommandBuffers");
    const vkBeginCB = load(vk, *const fn (?*anyopaque, *const VkCommandBufferBeginInfo) callconv(.winapi) i32, "vkBeginCommandBuffer");
    const vkEndCB = load(vk, *const fn (?*anyopaque) callconv(.winapi) i32, "vkEndCommandBuffer");
    const vkBindPipe = load(vk, *const fn (?*anyopaque, u32, u64) callconv(.winapi) void, "vkCmdBindPipeline");
    const vkBindDS = load(vk, *const fn (?*anyopaque, u32, u64, u32, u32, [*]const u64, u32, ?[*]const u32) callconv(.winapi) void, "vkCmdBindDescriptorSets");
    const vkDispatch = load(vk, *const fn (?*anyopaque, u32, u32, u32) callconv(.winapi) void, "vkCmdDispatch");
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

    var buf: u64 = 0;
    const bci = VkBufferCreateInfo{};
    if (vkCreateBuf(dev, &bci, null, &buf) != 0) ExitProcess(45);
    var reqs: VkMemoryRequirements = undefined;
    vkGetBufReqs(dev, buf, &reqs);
    var mem: u64 = 0;
    const mai = VkMemoryAllocateInfo{ .allocationSize = reqs.size, .memoryTypeIndex = findMem(&mprops, reqs.memoryTypeBits, 0x06) };
    if (vkAllocMem(dev, &mai, null, &mem) != 0) ExitProcess(46);
    if (vkBindBuf(dev, buf, mem, 0) != 0) ExitProcess(47);

    // Initialize input array [0, 1, 2, ..., 15]
    var ptr: ?[*]u32 = null;
    if (vkMapMem(dev, mem, 0, 64, 0, &ptr) != 0 or ptr == null) ExitProcess(48);
    for (0..16) |i| ptr.?[i] = @intCast(i);
    vkUnmapMem(dev, mem);

    // Compile SPIR-V shader module + compute pipeline
    var sm: u64 = 0;
    const smci = VkShaderModuleCreateInfo{ .codeSize = COMPUTE_SPIRV.len * 4, .pCode = &COMPUTE_SPIRV };
    if (vkCreateSM(dev, &smci, null, &sm) != 0) ExitProcess(49);

    const bind0 = VkDescriptorSetLayoutBinding{};
    const dslci = VkDescriptorSetLayoutCreateInfo{ .pBindings = &bind0 };
    var dsl: u64 = 0;
    if (vkCreateDSL(dev, &dslci, null, &dsl) != 0) ExitProcess(50);

    const plci = VkPipelineLayoutCreateInfo{ .pSetLayouts = &dsl };
    var pl: u64 = 0;
    if (vkCreatePL(dev, &plci, null, &pl) != 0) ExitProcess(51);

    const cpci = VkComputePipelineCreateInfo{ .stage = .{ .module = sm }, .layout = pl };
    var pipe: [1]u64 = .{0};
    if (vkCreateCP(dev, 0, 1, &cpci, null, &pipe) != 0) ExitProcess(52);

    const dpsize = VkDescriptorPoolSize{};
    const dpci = VkDescriptorPoolCreateInfo{ .pPoolSizes = &dpsize };
    var dp: u64 = 0;
    if (vkCreateDP(dev, &dpci, null, &dp) != 0) ExitProcess(53);

    const dsai = VkDescriptorSetAllocateInfo{ .descriptorPool = dp, .pSetLayouts = &dsl };
    var dset: [1]u64 = .{0};
    if (vkAllocDS(dev, &dsai, &dset) != 0) ExitProcess(54);

    const dbi = VkDescriptorBufferInfo{ .buffer = buf };
    const wds = VkWriteDescriptorSet{ .dstSet = dset[0], .pBufferInfo = &dbi };
    vkUpdateDS(dev, 1, &wds, 0, null);

    // Record & dispatch compute shader on live GPU
    var pool: u64 = 0;
    const cpool_ci = VkCommandPoolCreateInfo{};
    if (vkCreatePool(dev, &cpool_ci, null, &pool) != 0) ExitProcess(55);
    var cb: [1]?*anyopaque = .{null};
    const cbai = VkCommandBufferAllocateInfo{ .commandPool = pool };
    if (vkAllocCB(dev, &cbai, &cb) != 0) ExitProcess(56);
    const bi = VkCommandBufferBeginInfo{};
    if (vkBeginCB(cb[0], &bi) != 0) ExitProcess(57);
    vkBindPipe(cb[0], 1, pipe[0]); // VK_PIPELINE_BIND_POINT_COMPUTE = 1
    vkBindDS(cb[0], 1, pl, 0, 1, &dset, 0, null);
    vkDispatch(cb[0], 1, 1, 1);
    if (vkEndCB(cb[0]) != 0) ExitProcess(58);

    var fence: u64 = 0;
    const fci = VkFenceCreateInfo{};
    if (vkCreateFence(dev, &fci, null, &fence) != 0) ExitProcess(59);
    const si = VkSubmitInfo{ .pCBs = &cb[0] };
    if (vkSubmit(queue, 1, &si, fence) != 0) ExitProcess(60);
    const fences = [1]u64{fence};
    if (vkWaitFences(dev, 1, &fences, 1, 5_000_000_000) != 0) ExitProcess(61);

    // Verify all 16 elements computed by hardware SPIR-V shader: data[i] == i * 2 + 7!
    if (vkMapMem(dev, mem, 0, 64, 0, &ptr) != 0 or ptr == null) ExitProcess(62);
    for (0..16) |i| {
        const expected: u32 = @intCast(i * 2 + 7);
        if (ptr.?[i] != expected) ExitProcess(63);
    }
    vkUnmapMem(dev, mem);

    var msg: [384]u8 = @splat(0);
    var pos: usize = 0;
    const prefix = "VODKA_SPIRV_COMPUTE_SHADER_OK (16/16 elements: x*2+7 verified on ";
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
    vkDestroyDP(dev, dp, null);
    vkDestroyP(dev, pipe[0], null);
    vkDestroyPL(dev, pl, null);
    vkDestroyDSL(dev, dsl, null);
    vkDestroySM(dev, sm, null);
    vkDestroyBuf(dev, buf, null);
    vkFreeMem(dev, mem, null);
    vkDestroyDev(dev, null);
    vkDestroyInst(inst, null);
    ExitProcess(0);
}
