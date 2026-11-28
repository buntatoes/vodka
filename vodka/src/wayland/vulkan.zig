// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Vulkan Wayland WSI bridge (VK_KHR_win32_surface <-> VK_KHR_wayland_surface
// and Win32 external memory/semaphore/fence <-> Linux FD extension mapping).

const std = @import("std");

pub const VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR: u32 = 1000006000;
pub const VK_SUCCESS: i32 = 0;
pub const VK_ERROR_OUT_OF_HOST_MEMORY: i32 = -1;

pub const VkWaylandSurfaceCreateInfoKHR = extern struct {
    sType: u32 = VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    display: ?*anyopaque = null,
    surface: ?*anyopaque = null,
};

pub const InstanceExtensions = struct {
    has_win32_surface: bool = false,
    has_wayland_surface: bool = false,
};

pub const DeviceExtensions = struct {
    has_external_memory_win32: bool = false,
    has_external_memory_fd: bool = false,
    has_external_semaphore_win32: bool = false,
    has_external_semaphore_fd: bool = false,
    has_external_fence_win32: bool = false,
    has_external_fence_fd: bool = false,
};

pub fn mapInstanceExtensions(ext: *InstanceExtensions) void {
    if (ext.has_win32_surface) ext.has_wayland_surface = true;
    if (ext.has_wayland_surface) ext.has_win32_surface = true;
}

pub fn mapDeviceExtensions(ext: *DeviceExtensions) void {
    if (ext.has_external_memory_win32) ext.has_external_memory_fd = true;
    if (ext.has_external_memory_fd) ext.has_external_memory_win32 = true;
    if (ext.has_external_semaphore_win32) ext.has_external_semaphore_fd = true;
    if (ext.has_external_semaphore_fd) ext.has_external_semaphore_win32 = true;
    if (ext.has_external_fence_win32) ext.has_external_fence_fd = true;
    if (ext.has_external_fence_fd) ext.has_external_fence_win32 = true;
}

pub fn makeSurfaceCreateInfo(wl_display: ?*anyopaque, wl_surface: ?*anyopaque) VkWaylandSurfaceCreateInfoKHR {
    return .{
        .display = wl_display,
        .surface = wl_surface,
    };
}

test "Vulkan Wayland WSI extension mapping and create info layout" {
    var inst = InstanceExtensions{ .has_win32_surface = true };
    mapInstanceExtensions(&inst);
    try std.testing.expect(inst.has_wayland_surface);

    var dev = DeviceExtensions{
        .has_external_memory_fd = true,
        .has_external_semaphore_win32 = true,
        .has_external_fence_fd = true,
    };
    mapDeviceExtensions(&dev);
    try std.testing.expect(dev.has_external_memory_win32);
    try std.testing.expect(dev.has_external_semaphore_fd);
    try std.testing.expect(dev.has_external_fence_win32);

    const ci = makeSurfaceCreateInfo(null, null);
    try std.testing.expectEqual(VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR, ci.sType);
}
