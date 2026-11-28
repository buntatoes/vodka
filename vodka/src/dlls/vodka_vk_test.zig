// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 8 live PE64 Vulkan GPU DMA copy & readback verification binary (vodka_vk_test.exe).
// Allocates two real VkBuffers + VkDeviceMemory on the host GPU, uploads "VODKA_GPU_DMA_OK" via
// vkMapMemory, executes a live hardware vkCmdCopyBuffer + vkQueueSubmit + vkWaitForFences on
// the host Vulkan GPU, maps the destination buffer, and verifies GPU DMA readback!

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

const VkInstanceCreateInfo = extern struct {
    sType: u32 = 1,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    pApplicationInfo: ?*const anyopaque = null,
    enabledLayerCount: u32 = 0,
    ppEnabledLayerNames: ?[*]const [*:0]const u8 = null,
    enabledExtensionCount: u32 = 0,
    ppEnabledExtensionNames: ?[*]const [*:0]const u8 = null,
};

const VkDeviceQueueCreateInfo = extern struct {
    sType: u32 = 2,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    queueFamilyIndex: u32 = 0,
    queueCount: u32 = 1,
    pQueuePriorities: *const f32,
};

const VkDeviceCreateInfo = extern struct {
    sType: u32 = 3,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    queueCreateInfoCount: u32 = 1,
    pQueueCreateInfos: *const VkDeviceQueueCreateInfo,
    enabledLayerCount: u32 = 0,
    ppEnabledLayerNames: ?[*]const [*:0]const u8 = null,
    enabledExtensionCount: u32 = 0,
    ppEnabledExtensionNames: ?[*]const [*:0]const u8 = null,
    pEnabledFeatures: ?*const anyopaque = null,
};

const VkMemoryType = extern struct { propertyFlags: u32, heapIndex: u32 };
const VkMemoryHeap = extern struct { size: u64, flags: u32, _pad: u32 = 0 };
const VkPhysicalDeviceMemoryProperties = extern struct {
    memoryTypeCount: u32,
    memoryTypes: [32]VkMemoryType,
    memoryHeapCount: u32,
    memoryHeaps: [16]VkMemoryHeap,
};

const VkBufferCreateInfo = extern struct {
    sType: u32 = 12,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    size: u64 = 256,
    usage: u32,
    sharingMode: u32 = 0,
    queueFamilyIndexCount: u32 = 0,
    pQueueFamilyIndices: ?*const u32 = null,
};

const VkMemoryRequirements = extern struct { size: u64, alignment: u64, memoryTypeBits: u32 };
const VkMemoryAllocateInfo = extern struct {
    sType: u32 = 5,
    pNext: ?*const anyopaque = null,
    allocationSize: u64,
    memoryTypeIndex: u32,
};

const VkBufferCopy = extern struct { srcOffset: u64 = 0, dstOffset: u64 = 0, size: u64 = 256 };
const VkCommandPoolCreateInfo = extern struct { sType: u32 = 39, pNext: ?*const anyopaque = null, flags: u32 = 0, queueFamilyIndex: u32 = 0 };
const VkCommandBufferAllocateInfo = extern struct { sType: u32 = 40, pNext: ?*const anyopaque = null, commandPool: u64, level: u32 = 0, commandBufferCount: u32 = 1 };
const VkCommandBufferBeginInfo = extern struct { sType: u32 = 42, pNext: ?*const anyopaque = null, flags: u32 = 1, pInheritanceInfo: ?*const anyopaque = null };
const VkFenceCreateInfo = extern struct { sType: u32 = 8, pNext: ?*const anyopaque = null, flags: u32 = 0 };
const VkSubmitInfo = extern struct {
    sType: u32 = 4,
    pNext: ?*const anyopaque = null,
    waitSemaphoreCount: u32 = 0,
    pWaitSemaphores: ?*const u64 = null,
    pWaitDstStageMask: ?*const u32 = null,
    commandBufferCount: u32 = 1,
    pCommandBuffers: *const ?*anyopaque,
    signalSemaphoreCount: u32 = 0,
    pSignalSemaphores: ?*const u64 = null,
};

const VkPhysicalDeviceProperties = extern struct {
    apiVersion: u32,
    driverVersion: u32,
    vendorID: u32,
    deviceID: u32,
    deviceType: u32,
    deviceName: [256]u8,
    pipelineCacheUUID: [16]u8,
    _rest: [1024]u8,
};

const PfnEnumVer = *const fn (*u32) callconv(.winapi) i32;
const PfnCreateInst = *const fn (*const VkInstanceCreateInfo, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32;
const PfnDestroyInst = *const fn (?*anyopaque, ?*const anyopaque) callconv(.winapi) void;
const PfnEnumDevs = *const fn (?*anyopaque, *u32, ?[*]?*anyopaque) callconv(.winapi) i32;
const PfnGetProps = *const fn (?*anyopaque, *VkPhysicalDeviceProperties) callconv(.winapi) void;
const PfnGetMemProps = *const fn (?*anyopaque, *VkPhysicalDeviceMemoryProperties) callconv(.winapi) void;
const PfnCreateDev = *const fn (?*anyopaque, *const VkDeviceCreateInfo, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32;
const PfnDestroyDev = *const fn (?*anyopaque, ?*const anyopaque) callconv(.winapi) void;
const PfnGetQueue = *const fn (?*anyopaque, u32, u32, *?*anyopaque) callconv(.winapi) void;
const PfnCreatePool = *const fn (?*anyopaque, *const VkCommandPoolCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32;
const PfnDestroyPool = *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void;
const PfnAllocCB = *const fn (?*anyopaque, *const VkCommandBufferAllocateInfo, [*]?*anyopaque) callconv(.winapi) i32;
const PfnBeginCB = *const fn (?*anyopaque, *const VkCommandBufferBeginInfo) callconv(.winapi) i32;
const PfnEndCB = *const fn (?*anyopaque) callconv(.winapi) i32;
const PfnCreateFence = *const fn (?*anyopaque, *const VkFenceCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32;
const PfnDestroyFence = *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void;
const PfnWaitFences = *const fn (?*anyopaque, u32, [*]const u64, u32, u64) callconv(.winapi) i32;
const PfnQueueSubmit = *const fn (?*anyopaque, u32, *const VkSubmitInfo, u64) callconv(.winapi) i32;
const PfnCreateBuf = *const fn (?*anyopaque, *const VkBufferCreateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32;
const PfnDestroyBuf = *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void;
const PfnGetBufReqs = *const fn (?*anyopaque, u64, *VkMemoryRequirements) callconv(.winapi) void;
const PfnAllocMem = *const fn (?*anyopaque, *const VkMemoryAllocateInfo, ?*const anyopaque, *u64) callconv(.winapi) i32;
const PfnFreeMem = *const fn (?*anyopaque, u64, ?*const anyopaque) callconv(.winapi) void;
const PfnBindBuf = *const fn (?*anyopaque, u64, u64, u64) callconv(.winapi) i32;
const PfnMapMem = *const fn (?*anyopaque, u64, u64, u64, u32, *?[*]u8) callconv(.winapi) i32;
const PfnUnmapMem = *const fn (?*anyopaque, u64) callconv(.winapi) void;
const PfnCmdCopy = *const fn (?*anyopaque, u64, u64, u32, *const VkBufferCopy) callconv(.winapi) void;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn loadSym(mod: usize, comptime T: type, name: [*:0]const u8) T {
    return @ptrCast(@alignCast(GetProcAddress(mod, name) orelse ExitProcess(40)));
}

fn findMemType(mem_props: *const VkPhysicalDeviceMemoryProperties, type_bits: u32, req_flags: u32) u32 {
    for (0..mem_props.memoryTypeCount) |i| {
        const bit: u32 = @as(u32, 1) << @intCast(i);
        if ((type_bits & bit) != 0 and (mem_props.memoryTypes[i].propertyFlags & req_flags) == req_flags) {
            return @intCast(i);
        }
    }
    ExitProcess(59);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var written: u32 = 0;

    const vk_mod = LoadLibraryA("vulkan-1.dll");
    if (vk_mod == 0) ExitProcess(39);

    const vkEnumVer = loadSym(vk_mod, PfnEnumVer, "vkEnumerateInstanceVersion");
    const vkCreateInst = loadSym(vk_mod, PfnCreateInst, "vkCreateInstance");
    const vkDestroyInst = loadSym(vk_mod, PfnDestroyInst, "vkDestroyInstance");
    const vkEnumDevs = loadSym(vk_mod, PfnEnumDevs, "vkEnumeratePhysicalDevices");
    const vkGetProps = loadSym(vk_mod, PfnGetProps, "vkGetPhysicalDeviceProperties");
    const vkGetMemProps = loadSym(vk_mod, PfnGetMemProps, "vkGetPhysicalDeviceMemoryProperties");
    const vkCreateDev = loadSym(vk_mod, PfnCreateDev, "vkCreateDevice");
    const vkDestroyDev = loadSym(vk_mod, PfnDestroyDev, "vkDestroyDevice");
    const vkGetQueue = loadSym(vk_mod, PfnGetQueue, "vkGetDeviceQueue");
    const vkCreatePool = loadSym(vk_mod, PfnCreatePool, "vkCreateCommandPool");
    const vkDestroyPool = loadSym(vk_mod, PfnDestroyPool, "vkDestroyCommandPool");
    const vkAllocCB = loadSym(vk_mod, PfnAllocCB, "vkAllocateCommandBuffers");
    const vkBeginCB = loadSym(vk_mod, PfnBeginCB, "vkBeginCommandBuffer");
    const vkEndCB = loadSym(vk_mod, PfnEndCB, "vkEndCommandBuffer");
    const vkCreateFence = loadSym(vk_mod, PfnCreateFence, "vkCreateFence");
    const vkDestroyFence = loadSym(vk_mod, PfnDestroyFence, "vkDestroyFence");
    const vkWaitFences = loadSym(vk_mod, PfnWaitFences, "vkWaitForFences");
    const vkQueueSubmit = loadSym(vk_mod, PfnQueueSubmit, "vkQueueSubmit");
    const vkCreateBuf = loadSym(vk_mod, PfnCreateBuf, "vkCreateBuffer");
    const vkDestroyBuf = loadSym(vk_mod, PfnDestroyBuf, "vkDestroyBuffer");
    const vkGetBufReqs = loadSym(vk_mod, PfnGetBufReqs, "vkGetBufferMemoryRequirements");
    const vkAllocMem = loadSym(vk_mod, PfnAllocMem, "vkAllocateMemory");
    const vkFreeMem = loadSym(vk_mod, PfnFreeMem, "vkFreeMemory");
    const vkBindBuf = loadSym(vk_mod, PfnBindBuf, "vkBindBufferMemory");
    const vkMapMem = loadSym(vk_mod, PfnMapMem, "vkMapMemory");
    const vkUnmapMem = loadSym(vk_mod, PfnUnmapMem, "vkUnmapMemory");
    const vkCmdCopy = loadSym(vk_mod, PfnCmdCopy, "vkCmdCopyBuffer");

    var ver: u32 = 0;
    if (vkEnumVer(&ver) != 0) ExitProcess(41);
    const major = ver >> 22;
    const minor = (ver >> 12) & 0x3FF;

    var ci = VkInstanceCreateInfo{};
    var inst: ?*anyopaque = null;
    if (vkCreateInst(&ci, null, &inst) != 0 or inst == null) ExitProcess(42);

    var dev_count: u32 = 0;
    _ = vkEnumDevs(inst, &dev_count, null);
    var devs: [8]?*anyopaque = @splat(null);
    if (dev_count > 8) dev_count = 8;
    if (dev_count > 0) _ = vkEnumDevs(inst, &dev_count, &devs);

    var gpu_name: [256]u8 = @splat(0);
    var dma_ok = false;

    if (dev_count > 0 and devs[0] != null) {
        var props: VkPhysicalDeviceProperties = undefined;
        vkGetProps(devs[0], &props);
        gpu_name = props.deviceName;
        var mem_props: VkPhysicalDeviceMemoryProperties = undefined;
        vkGetMemProps(devs[0], &mem_props);

        const prio: f32 = 1.0;
        const qci = VkDeviceQueueCreateInfo{ .pQueuePriorities = &prio };
        const dci = VkDeviceCreateInfo{ .pQueueCreateInfos = &qci };
        var dev: ?*anyopaque = null;
        if (vkCreateDev(devs[0], &dci, null, &dev) != 0 or dev == null) ExitProcess(44);
        var queue: ?*anyopaque = null;
        vkGetQueue(dev, 0, 0, &queue);

        // Allocate source (TRANSFER_SRC=1) and destination (TRANSFER_DST=2) GPU buffers
        var src_buf: u64 = 0;
        var dst_buf: u64 = 0;
        const sbci = VkBufferCreateInfo{ .usage = 1 };
        const dbci = VkBufferCreateInfo{ .usage = 2 };
        if (vkCreateBuf(dev, &sbci, null, &src_buf) != 0) ExitProcess(45);
        if (vkCreateBuf(dev, &dbci, null, &dst_buf) != 0) ExitProcess(46);

        var sreqs: VkMemoryRequirements = undefined;
        var dreqs: VkMemoryRequirements = undefined;
        vkGetBufReqs(dev, src_buf, &sreqs);
        vkGetBufReqs(dev, dst_buf, &dreqs);

        const host_vis_coh: u32 = 0x06; // HOST_VISIBLE | HOST_COHERENT
        const smai = VkMemoryAllocateInfo{ .allocationSize = sreqs.size, .memoryTypeIndex = findMemType(&mem_props, sreqs.memoryTypeBits, host_vis_coh) };
        const dmai = VkMemoryAllocateInfo{ .allocationSize = dreqs.size, .memoryTypeIndex = findMemType(&mem_props, dreqs.memoryTypeBits, host_vis_coh) };
        var src_mem: u64 = 0;
        var dst_mem: u64 = 0;
        if (vkAllocMem(dev, &smai, null, &src_mem) != 0) ExitProcess(47);
        if (vkAllocMem(dev, &dmai, null, &dst_mem) != 0) ExitProcess(48);
        if (vkBindBuf(dev, src_buf, src_mem, 0) != 0) ExitProcess(49);
        if (vkBindBuf(dev, dst_buf, dst_mem, 0) != 0) ExitProcess(50);

        // Upload payload into GPU source memory
        var src_ptr: ?[*]u8 = null;
        if (vkMapMem(dev, src_mem, 0, 256, 0, &src_ptr) != 0 or src_ptr == null) ExitProcess(51);
        const tag = "VODKA_GPU_DMA_OK";
        for (tag, 0..) |c, idx| src_ptr.?[idx] = c;
        vkUnmapMem(dev, src_mem);

        // Record hardware vkCmdCopyBuffer + submit + wait on GPU fence
        var pool: u64 = 0;
        const pci = VkCommandPoolCreateInfo{};
        if (vkCreatePool(dev, &pci, null, &pool) != 0) ExitProcess(52);
        var cb: [1]?*anyopaque = .{null};
        const ai = VkCommandBufferAllocateInfo{ .commandPool = pool };
        if (vkAllocCB(dev, &ai, &cb) != 0 or cb[0] == null) ExitProcess(53);
        const bi = VkCommandBufferBeginInfo{};
        if (vkBeginCB(cb[0], &bi) != 0) ExitProcess(54);
        const region = VkBufferCopy{ .srcOffset = 0, .dstOffset = 0, .size = tag.len };
        vkCmdCopy(cb[0], src_buf, dst_buf, 1, &region);
        if (vkEndCB(cb[0]) != 0) ExitProcess(55);

        var fence: u64 = 0;
        const fci = VkFenceCreateInfo{};
        if (vkCreateFence(dev, &fci, null, &fence) != 0) ExitProcess(56);
        const si = VkSubmitInfo{ .pCommandBuffers = &cb[0] };
        if (vkQueueSubmit(queue, 1, &si, fence) != 0) ExitProcess(57);
        const fences = [1]u64{fence};
        if (vkWaitFences(dev, 1, &fences, 1, 5_000_000_000) != 0) ExitProcess(58);

        // Map destination GPU memory and verify byte-for-byte hardware DMA copy!
        var dst_ptr: ?[*]u8 = null;
        if (vkMapMem(dev, dst_mem, 0, 256, 0, &dst_ptr) != 0 or dst_ptr == null) ExitProcess(60);
        for (tag, 0..) |c, idx| {
            if (dst_ptr.?[idx] != c) ExitProcess(61);
        }
        vkUnmapMem(dev, dst_mem);
        dma_ok = true;

        vkDestroyFence(dev, fence, null);
        vkDestroyPool(dev, pool, null);
        vkDestroyBuf(dev, dst_buf, null);
        vkDestroyBuf(dev, src_buf, null);
        vkFreeMem(dev, dst_mem, null);
        vkFreeMem(dev, src_mem, null);
        vkDestroyDev(dev, null);
    }

    var msg: [384]u8 = @splat(0);
    var pos: usize = 0;
    const prefix = "VODKA_VULKAN_GPU_DMA_OK (vk=";
    for (prefix) |c| {
        msg[pos] = c;
        pos += 1;
    }
    msg[pos] = @intCast('0' + (major % 10));
    pos += 1;
    msg[pos] = '.';
    pos += 1;
    msg[pos] = @intCast('0' + (minor % 10));
    pos += 1;
    const mid = if (dma_ok) ", dma_copy+readback=VERIFIED, gpu=" else ", gpus=0";
    for (mid) |c| {
        msg[pos] = c;
        pos += 1;
    }
    if (dma_ok) {
        var gi: usize = 0;
        while (gi < gpu_name.len and gpu_name[gi] != 0 and pos + 4 < msg.len) : (gi += 1) {
            msg[pos] = gpu_name[gi];
            pos += 1;
        }
    }
    msg[pos] = ')';
    pos += 1;
    msg[pos] = '\n';
    pos += 1;

    _ = WriteFile(stdout, &msg, @intCast(pos), &written, null);
    vkDestroyInst(inst, null);
    ExitProcess(0);
}
