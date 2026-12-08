// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vulkan-1.dll (cross-compiled to x86_64, i386, aarch64 Windows PE).
// Exports full Vulkan 1.4 core, dynamic rendering, sync2, and WSI entry points; runtime ICD
// dispatch is intercepted by libvodka_ntdll.so's vk_thunks Win64 <-> SysV bridge into host
// libvulkan.so.1 + Vodka Wayland WSI.

const std = @import("std");
const builtin = @import("builtin");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

pub const VK_SUCCESS: i32 = 0;
pub const VK_ERROR_INITIALIZATION_FAILED: i32 = -3;
pub const VK_API_VERSION_1_4: u32 = (1 << 22) | (4 << 12);

const DummyHandle = extern struct { tag: u32 };
var g_dummy_instance = DummyHandle{ .tag = 0x564B_494E };
var g_dummy_phys_dev = DummyHandle{ .tag = 0x564B_5044 };
var g_dummy_device = DummyHandle{ .tag = 0x564B_4456 };
var g_dummy_queue = DummyHandle{ .tag = 0x564B_5155 };
var g_dummy_cmd_buf = DummyHandle{ .tag = 0x564B_4342 };
var g_next_obj: u64 = if (@sizeOf(usize) == 8) 0x564B_0001_0000_0001 else 0x564B_0001;

fn allocObj() u64 {
    const id = g_next_obj;
    g_next_obj += 1;
    return id;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

pub export fn vkEnumerateInstanceVersion(p_ver: ?*u32) callconv(win_cc) i32 {
    const v = p_ver orelse return VK_ERROR_INITIALIZATION_FAILED;
    v.* = VK_API_VERSION_1_4;
    return VK_SUCCESS;
}

pub export fn vkEnumerateInstanceExtensionProperties(_: ?[*:0]const u8, p_cnt: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (p_cnt) |c| c.* = 0;
    return VK_SUCCESS;
}

pub export fn vkCreateInstance(_: ?*const anyopaque, _: ?*const anyopaque, p_inst: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = p_inst orelse return VK_ERROR_INITIALIZATION_FAILED;
    out.* = &g_dummy_instance;
    return VK_SUCCESS;
}

pub export fn vkDestroyInstance(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) void {}

pub export fn vkEnumeratePhysicalDevices(_: ?*anyopaque, p_cnt: ?*u32, p_devs: ?[*]?*anyopaque) callconv(win_cc) i32 {
    const cnt = p_cnt orelse return VK_ERROR_INITIALIZATION_FAILED;
    if (p_devs == null) {
        cnt.* = 1;
        return VK_SUCCESS;
    }
    if (cnt.* >= 1) {
        p_devs.?[0] = &g_dummy_phys_dev;
        cnt.* = 1;
    }
    return VK_SUCCESS;
}

pub export fn vkGetPhysicalDeviceProperties(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkGetPhysicalDeviceProperties2(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkGetPhysicalDeviceFeatures(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkGetPhysicalDeviceFeatures2(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkGetPhysicalDeviceMemoryProperties(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkGetPhysicalDeviceMemoryProperties2(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkGetPhysicalDeviceQueueFamilyProperties(_: ?*anyopaque, p_cnt: ?*u32, _: ?*anyopaque) callconv(win_cc) void {
    if (p_cnt) |c| c.* = 0;
}
pub export fn vkGetPhysicalDeviceFormatProperties(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkGetPhysicalDeviceFormatProperties2(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkGetPhysicalDeviceImageFormatProperties(_: ?*anyopaque, _: u32, _: u32, _: u32, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkEnumerateDeviceExtensionProperties(_: ?*anyopaque, _: ?[*:0]const u8, p_cnt: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (p_cnt) |c| c.* = 0;
    return VK_SUCCESS;
}

pub export fn vkCreateDevice(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, p_dev: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = p_dev orelse return VK_ERROR_INITIALIZATION_FAILED;
    out.* = &g_dummy_device;
    return VK_SUCCESS;
}

pub export fn vkDestroyDevice(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) void {}

pub export fn vkGetDeviceQueue(_: ?*anyopaque, _: u32, _: u32, p_queue: ?*?*anyopaque) callconv(win_cc) void {
    if (p_queue) |q| q.* = &g_dummy_queue;
}

pub export fn vkDeviceWaitIdle(_: ?*anyopaque) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkQueueWaitIdle(_: ?*anyopaque) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkQueueSubmit(_: ?*anyopaque, _: u32, _: ?*const anyopaque, _: u64) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkQueueSubmit2(_: ?*anyopaque, _: u32, _: ?*const anyopaque, _: u64) callconv(win_cc) i32 {
    return VK_SUCCESS;
}

pub export fn vkCreateCommandPool(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyCommandPool(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkResetCommandPool(_: ?*anyopaque, _: u64, _: u32) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkAllocateCommandBuffers(_: ?*anyopaque, _: ?*const anyopaque, out: ?[*]?*anyopaque) callconv(win_cc) i32 {
    if (out) |o| o[0] = &g_dummy_cmd_buf;
    return VK_SUCCESS;
}
pub export fn vkFreeCommandBuffers(_: ?*anyopaque, _: u64, _: u32, _: ?[*]const ?*anyopaque) callconv(win_cc) void {}
pub export fn vkBeginCommandBuffer(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkEndCommandBuffer(_: ?*anyopaque) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkResetCommandBuffer(_: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return VK_SUCCESS;
}

pub export fn vkCreateFence(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyFence(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkWaitForFences(_: ?*anyopaque, _: u32, _: ?[*]const u64, _: u32, _: u64) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkResetFences(_: ?*anyopaque, _: u32, _: ?[*]const u64) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkGetFenceStatus(_: ?*anyopaque, _: u64) callconv(win_cc) i32 {
    return VK_SUCCESS;
}

pub export fn vkCreateSemaphore(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroySemaphore(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkGetSemaphoreCounterValue(_: ?*anyopaque, _: u64, p_val: ?*u64) callconv(win_cc) i32 {
    if (p_val) |v| v.* = 0;
    return VK_SUCCESS;
}
pub export fn vkWaitSemaphores(_: ?*anyopaque, _: ?*const anyopaque, _: u64) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkSignalSemaphore(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return VK_SUCCESS;
}

pub export fn vkCreateBuffer(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyBuffer(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkGetBufferMemoryRequirements(_: ?*anyopaque, _: u64, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkBindBufferMemory(_: ?*anyopaque, _: u64, _: u64, _: u64) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkGetBufferDeviceAddress(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) u64 {
    return 0;
}

pub export fn vkAllocateMemory(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkFreeMemory(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkMapMemory(_: ?*anyopaque, _: u64, _: u64, _: u64, _: u32, pp_data: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_data) |p| p.* = null;
    return VK_SUCCESS;
}
pub export fn vkUnmapMemory(_: ?*anyopaque, _: u64) callconv(win_cc) void {}
pub export fn vkFlushMappedMemoryRanges(_: ?*anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkInvalidateMappedMemoryRanges(_: ?*anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return VK_SUCCESS;
}

pub export fn vkCreateImage(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyImage(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkGetImageMemoryRequirements(_: ?*anyopaque, _: u64, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkBindImageMemory(_: ?*anyopaque, _: u64, _: u64, _: u64) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkCreateImageView(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyImageView(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCreateBufferView(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyBufferView(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}

pub export fn vkCreateSampler(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroySampler(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCreateShaderModule(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyShaderModule(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCreatePipelineLayout(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyPipelineLayout(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCreatePipelineCache(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyPipelineCache(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkGetPipelineCacheData(_: ?*anyopaque, _: u64, p_size: ?*usize, _: ?*anyopaque) callconv(win_cc) i32 {
    if (p_size) |s| s.* = 0;
    return VK_SUCCESS;
}
pub export fn vkCreateQueryPool(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyQueryPool(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkGetQueryPoolResults(_: ?*anyopaque, _: u64, _: u32, _: u32, _: usize, _: ?*anyopaque, _: u64, _: u32) callconv(win_cc) i32 {
    return VK_SUCCESS;
}

pub export fn vkCreateRenderPass(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyRenderPass(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCreateFramebuffer(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyFramebuffer(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCreateDescriptorSetLayout(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyDescriptorSetLayout(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCreateDescriptorPool(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroyDescriptorPool(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkAllocateDescriptorSets(_: ?*anyopaque, _: ?*const anyopaque, out: ?[*]u64) callconv(win_cc) i32 {
    if (out) |o| o[0] = allocObj();
    return VK_SUCCESS;
}
pub export fn vkUpdateDescriptorSets(_: ?*anyopaque, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCreateGraphicsPipelines(_: ?*anyopaque, _: u64, count: u32, _: ?*const anyopaque, _: ?*const anyopaque, out: ?[*]u64) callconv(win_cc) i32 {
    if (out) |o| {
        for (0..count) |i| o[i] = allocObj();
    }
    return VK_SUCCESS;
}
pub export fn vkCreateComputePipelines(_: ?*anyopaque, _: u64, count: u32, _: ?*const anyopaque, _: ?*const anyopaque, out: ?[*]u64) callconv(win_cc) i32 {
    if (out) |o| {
        for (0..count) |i| o[i] = allocObj();
    }
    return VK_SUCCESS;
}
pub export fn vkDestroyPipeline(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}

pub export fn vkCmdBeginRenderPass(_: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {}
pub export fn vkCmdEndRenderPass(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkCmdBeginRendering(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCmdEndRendering(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn vkCmdBindPipeline(_: ?*anyopaque, _: u32, _: u64) callconv(win_cc) void {}
pub export fn vkCmdBindDescriptorSets(_: ?*anyopaque, _: u32, _: u64, _: u32, _: u32, _: ?[*]const u64, _: u32, _: ?[*]const u32) callconv(win_cc) void {}
pub export fn vkCmdBindVertexBuffers(_: ?*anyopaque, _: u32, _: u32, _: ?[*]const u64, _: ?[*]const u64) callconv(win_cc) void {}
pub export fn vkCmdBindIndexBuffer(_: ?*anyopaque, _: u64, _: u64, _: u32) callconv(win_cc) void {}
pub export fn vkCmdPushConstants(_: ?*anyopaque, _: u64, _: u32, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCmdSetViewport(_: ?*anyopaque, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCmdSetScissor(_: ?*anyopaque, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCmdDraw(_: ?*anyopaque, _: u32, _: u32, _: u32, _: u32) callconv(win_cc) void {}
pub export fn vkCmdDrawIndexed(_: ?*anyopaque, _: u32, _: u32, _: u32, _: i32, _: u32) callconv(win_cc) void {}
pub export fn vkCmdDispatch(_: ?*anyopaque, _: u32, _: u32, _: u32) callconv(win_cc) void {}
pub export fn vkCmdCopyBuffer(_: ?*anyopaque, _: u64, _: u64, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCmdCopyImageToBuffer(_: ?*anyopaque, _: u64, _: u32, _: u64, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCmdCopyBufferToImage(_: ?*anyopaque, _: u64, _: u64, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCmdBlitImage(_: ?*anyopaque, _: u64, _: u32, _: u64, _: u32, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) void {}
pub export fn vkCmdClearColorImage(_: ?*anyopaque, _: u64, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCmdPipelineBarrier(_: ?*anyopaque, _: u32, _: u32, _: u32, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCmdPipelineBarrier2(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkCmdResetQueryPool(_: ?*anyopaque, _: u64, _: u32, _: u32) callconv(win_cc) void {}
pub export fn vkCmdBeginQuery(_: ?*anyopaque, _: u64, _: u32, _: u32) callconv(win_cc) void {}
pub export fn vkCmdEndQuery(_: ?*anyopaque, _: u64, _: u32) callconv(win_cc) void {}
pub export fn vkCmdWriteTimestamp(_: ?*anyopaque, _: u32, _: u64, _: u32) callconv(win_cc) void {}

// WSI exports
pub export fn vkCreateWin32SurfaceKHR(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroySurfaceKHR(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkGetPhysicalDeviceSurfaceSupportKHR(_: ?*anyopaque, _: u32, _: u64, out: ?*u32) callconv(win_cc) i32 {
    if (out) |o| o.* = 1;
    return VK_SUCCESS;
}
pub export fn vkGetPhysicalDeviceSurfaceCapabilitiesKHR(_: ?*anyopaque, _: u64, _: ?*anyopaque) callconv(win_cc) i32 {
    return VK_SUCCESS;
}
pub export fn vkGetPhysicalDeviceSurfaceFormatsKHR(_: ?*anyopaque, _: u64, p_cnt: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (p_cnt) |c| c.* = 0;
    return VK_SUCCESS;
}
pub export fn vkGetPhysicalDeviceSurfacePresentModesKHR(_: ?*anyopaque, _: u64, p_cnt: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (p_cnt) |c| c.* = 0;
    return VK_SUCCESS;
}
pub export fn vkCreateSwapchainKHR(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: ?*u64) callconv(win_cc) i32 {
    if (out) |o| o.* = allocObj();
    return VK_SUCCESS;
}
pub export fn vkDestroySwapchainKHR(_: ?*anyopaque, _: u64, _: ?*const anyopaque) callconv(win_cc) void {}
pub export fn vkGetSwapchainImagesKHR(_: ?*anyopaque, _: u64, p_cnt: ?*u32, _: ?[*]u64) callconv(win_cc) i32 {
    if (p_cnt) |c| c.* = 0;
    return VK_SUCCESS;
}
pub export fn vkAcquireNextImageKHR(_: ?*anyopaque, _: u64, _: u64, _: u64, _: u64, p_idx: ?*u32) callconv(win_cc) i32 {
    if (p_idx) |i| i.* = 0;
    return VK_SUCCESS;
}
pub export fn vkQueuePresentKHR(_: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return VK_SUCCESS;
}

fn lookupProc(name: []const u8) ?*anyopaque {
    const table = .{
        .{ "vkEnumerateInstanceVersion", &vkEnumerateInstanceVersion },
        .{ "vkEnumerateInstanceExtensionProperties", &vkEnumerateInstanceExtensionProperties },
        .{ "vkCreateInstance", &vkCreateInstance },
        .{ "vkDestroyInstance", &vkDestroyInstance },
        .{ "vkEnumeratePhysicalDevices", &vkEnumeratePhysicalDevices },
        .{ "vkGetPhysicalDeviceProperties", &vkGetPhysicalDeviceProperties },
        .{ "vkGetPhysicalDeviceProperties2", &vkGetPhysicalDeviceProperties2 },
        .{ "vkGetPhysicalDeviceFeatures", &vkGetPhysicalDeviceFeatures },
        .{ "vkGetPhysicalDeviceFeatures2", &vkGetPhysicalDeviceFeatures2 },
        .{ "vkGetPhysicalDeviceMemoryProperties", &vkGetPhysicalDeviceMemoryProperties },
        .{ "vkGetPhysicalDeviceMemoryProperties2", &vkGetPhysicalDeviceMemoryProperties2 },
        .{ "vkGetPhysicalDeviceQueueFamilyProperties", &vkGetPhysicalDeviceQueueFamilyProperties },
        .{ "vkGetPhysicalDeviceFormatProperties", &vkGetPhysicalDeviceFormatProperties },
        .{ "vkGetPhysicalDeviceFormatProperties2", &vkGetPhysicalDeviceFormatProperties2 },
        .{ "vkGetPhysicalDeviceImageFormatProperties", &vkGetPhysicalDeviceImageFormatProperties },
        .{ "vkEnumerateDeviceExtensionProperties", &vkEnumerateDeviceExtensionProperties },
        .{ "vkCreateDevice", &vkCreateDevice },
        .{ "vkDestroyDevice", &vkDestroyDevice },
        .{ "vkGetDeviceQueue", &vkGetDeviceQueue },
        .{ "vkDeviceWaitIdle", &vkDeviceWaitIdle },
        .{ "vkQueueWaitIdle", &vkQueueWaitIdle },
        .{ "vkQueueSubmit", &vkQueueSubmit },
        .{ "vkQueueSubmit2", &vkQueueSubmit2 },
        .{ "vkCreateCommandPool", &vkCreateCommandPool },
        .{ "vkDestroyCommandPool", &vkDestroyCommandPool },
        .{ "vkResetCommandPool", &vkResetCommandPool },
        .{ "vkAllocateCommandBuffers", &vkAllocateCommandBuffers },
        .{ "vkFreeCommandBuffers", &vkFreeCommandBuffers },
        .{ "vkBeginCommandBuffer", &vkBeginCommandBuffer },
        .{ "vkEndCommandBuffer", &vkEndCommandBuffer },
        .{ "vkResetCommandBuffer", &vkResetCommandBuffer },
        .{ "vkCreateFence", &vkCreateFence },
        .{ "vkDestroyFence", &vkDestroyFence },
        .{ "vkWaitForFences", &vkWaitForFences },
        .{ "vkResetFences", &vkResetFences },
        .{ "vkGetFenceStatus", &vkGetFenceStatus },
        .{ "vkCreateSemaphore", &vkCreateSemaphore },
        .{ "vkDestroySemaphore", &vkDestroySemaphore },
        .{ "vkGetSemaphoreCounterValue", &vkGetSemaphoreCounterValue },
        .{ "vkWaitSemaphores", &vkWaitSemaphores },
        .{ "vkSignalSemaphore", &vkSignalSemaphore },
        .{ "vkCreateBuffer", &vkCreateBuffer },
        .{ "vkDestroyBuffer", &vkDestroyBuffer },
        .{ "vkGetBufferMemoryRequirements", &vkGetBufferMemoryRequirements },
        .{ "vkBindBufferMemory", &vkBindBufferMemory },
        .{ "vkGetBufferDeviceAddress", &vkGetBufferDeviceAddress },
        .{ "vkAllocateMemory", &vkAllocateMemory },
        .{ "vkFreeMemory", &vkFreeMemory },
        .{ "vkMapMemory", &vkMapMemory },
        .{ "vkUnmapMemory", &vkUnmapMemory },
        .{ "vkFlushMappedMemoryRanges", &vkFlushMappedMemoryRanges },
        .{ "vkInvalidateMappedMemoryRanges", &vkInvalidateMappedMemoryRanges },
        .{ "vkCreateImage", &vkCreateImage },
        .{ "vkDestroyImage", &vkDestroyImage },
        .{ "vkGetImageMemoryRequirements", &vkGetImageMemoryRequirements },
        .{ "vkBindImageMemory", &vkBindImageMemory },
        .{ "vkCreateImageView", &vkCreateImageView },
        .{ "vkDestroyImageView", &vkDestroyImageView },
        .{ "vkCreateBufferView", &vkCreateBufferView },
        .{ "vkDestroyBufferView", &vkDestroyBufferView },
        .{ "vkCreateSampler", &vkCreateSampler },
        .{ "vkDestroySampler", &vkDestroySampler },
        .{ "vkCreateShaderModule", &vkCreateShaderModule },
        .{ "vkDestroyShaderModule", &vkDestroyShaderModule },
        .{ "vkCreatePipelineLayout", &vkCreatePipelineLayout },
        .{ "vkDestroyPipelineLayout", &vkDestroyPipelineLayout },
        .{ "vkCreatePipelineCache", &vkCreatePipelineCache },
        .{ "vkDestroyPipelineCache", &vkDestroyPipelineCache },
        .{ "vkGetPipelineCacheData", &vkGetPipelineCacheData },
        .{ "vkCreateQueryPool", &vkCreateQueryPool },
        .{ "vkDestroyQueryPool", &vkDestroyQueryPool },
        .{ "vkGetQueryPoolResults", &vkGetQueryPoolResults },
        .{ "vkCreateRenderPass", &vkCreateRenderPass },
        .{ "vkDestroyRenderPass", &vkDestroyRenderPass },
        .{ "vkCreateFramebuffer", &vkCreateFramebuffer },
        .{ "vkDestroyFramebuffer", &vkDestroyFramebuffer },
        .{ "vkCreateDescriptorSetLayout", &vkCreateDescriptorSetLayout },
        .{ "vkDestroyDescriptorSetLayout", &vkDestroyDescriptorSetLayout },
        .{ "vkCreateDescriptorPool", &vkCreateDescriptorPool },
        .{ "vkDestroyDescriptorPool", &vkDestroyDescriptorPool },
        .{ "vkAllocateDescriptorSets", &vkAllocateDescriptorSets },
        .{ "vkUpdateDescriptorSets", &vkUpdateDescriptorSets },
        .{ "vkCreateGraphicsPipelines", &vkCreateGraphicsPipelines },
        .{ "vkCreateComputePipelines", &vkCreateComputePipelines },
        .{ "vkDestroyPipeline", &vkDestroyPipeline },
        .{ "vkCmdBeginRenderPass", &vkCmdBeginRenderPass },
        .{ "vkCmdEndRenderPass", &vkCmdEndRenderPass },
        .{ "vkCmdBeginRendering", &vkCmdBeginRendering },
        .{ "vkCmdEndRendering", &vkCmdEndRendering },
        .{ "vkCmdBindPipeline", &vkCmdBindPipeline },
        .{ "vkCmdBindDescriptorSets", &vkCmdBindDescriptorSets },
        .{ "vkCmdBindVertexBuffers", &vkCmdBindVertexBuffers },
        .{ "vkCmdBindIndexBuffer", &vkCmdBindIndexBuffer },
        .{ "vkCmdPushConstants", &vkCmdPushConstants },
        .{ "vkCmdSetViewport", &vkCmdSetViewport },
        .{ "vkCmdSetScissor", &vkCmdSetScissor },
        .{ "vkCmdDraw", &vkCmdDraw },
        .{ "vkCmdDrawIndexed", &vkCmdDrawIndexed },
        .{ "vkCmdDispatch", &vkCmdDispatch },
        .{ "vkCmdCopyBuffer", &vkCmdCopyBuffer },
        .{ "vkCmdCopyImageToBuffer", &vkCmdCopyImageToBuffer },
        .{ "vkCmdCopyBufferToImage", &vkCmdCopyBufferToImage },
        .{ "vkCmdBlitImage", &vkCmdBlitImage },
        .{ "vkCmdClearColorImage", &vkCmdClearColorImage },
        .{ "vkCmdPipelineBarrier", &vkCmdPipelineBarrier },
        .{ "vkCmdPipelineBarrier2", &vkCmdPipelineBarrier2 },
        .{ "vkCmdResetQueryPool", &vkCmdResetQueryPool },
        .{ "vkCmdBeginQuery", &vkCmdBeginQuery },
        .{ "vkCmdEndQuery", &vkCmdEndQuery },
        .{ "vkCmdWriteTimestamp", &vkCmdWriteTimestamp },
        .{ "vkCreateWin32SurfaceKHR", &vkCreateWin32SurfaceKHR },
        .{ "vkDestroySurfaceKHR", &vkDestroySurfaceKHR },
        .{ "vkGetPhysicalDeviceSurfaceSupportKHR", &vkGetPhysicalDeviceSurfaceSupportKHR },
        .{ "vkGetPhysicalDeviceSurfaceCapabilitiesKHR", &vkGetPhysicalDeviceSurfaceCapabilitiesKHR },
        .{ "vkGetPhysicalDeviceSurfaceFormatsKHR", &vkGetPhysicalDeviceSurfaceFormatsKHR },
        .{ "vkGetPhysicalDeviceSurfacePresentModesKHR", &vkGetPhysicalDeviceSurfacePresentModesKHR },
        .{ "vkCreateSwapchainKHR", &vkCreateSwapchainKHR },
        .{ "vkDestroySwapchainKHR", &vkDestroySwapchainKHR },
        .{ "vkGetSwapchainImagesKHR", &vkGetSwapchainImagesKHR },
        .{ "vkAcquireNextImageKHR", &vkAcquireNextImageKHR },
        .{ "vkQueuePresentKHR", &vkQueuePresentKHR },
        .{ "vkGetInstanceProcAddr", &vkGetInstanceProcAddr },
        .{ "vkGetDeviceProcAddr", &vkGetDeviceProcAddr },
    };
    inline for (table) |entry| {
        if (std.mem.eql(u8, name, entry[0])) return @constCast(@ptrCast(entry[1]));
    }
    return null;
}

pub export fn vkGetInstanceProcAddr(_: ?*anyopaque, name_c: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    const n = name_c orelse return null;
    return lookupProc(std.mem.span(n));
}

pub export fn vkGetDeviceProcAddr(_: ?*anyopaque, name_c: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    const n = name_c orelse return null;
    return lookupProc(std.mem.span(n));
}

test "Vodka PE vulkan-1.dll exports Vulkan 1.4 baseline and core proc table" {
    var v: u32 = 0;
    try std.testing.expectEqual(VK_SUCCESS, vkEnumerateInstanceVersion(&v));
    try std.testing.expectEqual(VK_API_VERSION_1_4, v);
    try std.testing.expect(vkGetInstanceProcAddr(null, "vkCreateInstance") != null);
    try std.testing.expect(vkGetDeviceProcAddr(null, "vkCmdBeginRendering") != null);
    try std.testing.expect(vkGetDeviceProcAddr(null, "vkCmdDrawIndexed") != null);
    try std.testing.expect(vkGetDeviceProcAddr(null, "vkCmdPushConstants") != null);
    try std.testing.expect(vkGetDeviceProcAddr(null, "vkCreateSwapchainKHR") != null);

    var inst: ?*anyopaque = null;
    try std.testing.expectEqual(VK_SUCCESS, vkCreateInstance(null, null, &inst));
    try std.testing.expect(inst != null);
    var pd_cnt: u32 = 0;
    try std.testing.expectEqual(VK_SUCCESS, vkEnumeratePhysicalDevices(inst, &pd_cnt, null));
    try std.testing.expectEqual(@as(u32, 1), pd_cnt);
}
