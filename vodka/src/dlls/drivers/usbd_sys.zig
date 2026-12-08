// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows USB Class Driver (usbd.sys).
// Implements binary USB 2.0/3.0 configuration, interface, and endpoint descriptor
// parsing, structural validation, bandwidth calculation, and URB configuration builder.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// USBD ABI Structures & Constants
// ---------------------------------------------------------------------------
pub const USB_CONFIGURATION_DESCRIPTOR_TYPE: u8 = 0x02;
pub const USB_INTERFACE_DESCRIPTOR_TYPE: u8 = 0x04;
pub const USB_ENDPOINT_DESCRIPTOR_TYPE: u8 = 0x05;

pub const USBD_VERSION_INFORMATION = extern struct {
    usbdi_version: u32 = 0x00000600, // USBDI_VERSION 0x600
    supported_usb_version: u32 = 0x0200, // USB 2.0
};

pub const USBD_INTERFACE_LIST_ENTRY = extern struct {
    interface_descriptor: ?*const drv.USB_INTERFACE_DESCRIPTOR = null,
    interface_info: ?*anyopaque = null,
};

pub const USBD_PIPE_INFORMATION = extern struct {
    maximum_packet_size: u16 = 0,
    endpoint_address: u8 = 0,
    interval: u8 = 0,
    pipe_type: u32 = 0,
    pipe_handle: ?*anyopaque = null,
    maximum_transfer_size: u32 = 4096,
    pipe_flags: u32 = 0,
};

pub const USBD_INTERFACE_INFORMATION = extern struct {
    length: u16 = 0,
    interface_number: u8 = 0,
    alternate_setting: u8 = 0,
    class: u8 = 0,
    sub_class: u8 = 0,
    protocol: u8 = 0,
    reserved: u8 = 0,
    interface_handle: ?*anyopaque = null,
    number_of_pipes: u32 = 0,
};

pub const URB_SELECT_CONFIGURATION = extern struct {
    length: u16 = @sizeOf(URB_SELECT_CONFIGURATION),
    function: u16 = 0x0000, // URB_FUNCTION_SELECT_CONFIGURATION
    status: i32 = 0,
    usbd_device_handle: ?*anyopaque = null,
    usbd_flags: u32 = 0,
    configuration_descriptor: ?*const drv.USB_CONFIGURATION_DESCRIPTOR = null,
    configuration_handle: ?*anyopaque = null,
    interface_info: USBD_INTERFACE_INFORMATION = .{},
};

var g_heap: drv.FixedPool(4096, 32) = .{};
var g_bus_frame: std.atomic.Value(u32) = std.atomic.Value(u32).init(1024);

// ---------------------------------------------------------------------------
// Exported USBD API (17 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllInitialize(_: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn DllUnload() callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn USBD_GetUSBDIVersion(version_info: ?*USBD_VERSION_INFORMATION) callconv(win_cc) void {
    if (version_info) |vi| {
        vi.usbdi_version = 0x00000600;
        vi.supported_usb_version = 0x0200;
    }
}

pub export fn USBD_ParseDescriptors(
    descriptor_buffer: ?*const anyopaque,
    total_length: u32,
    start_position: ?*const anyopaque,
    descriptor_type: i32,
) callconv(win_cc) ?*const drv.USB_COMMON_DESCRIPTOR {
    const base_ptr = descriptor_buffer orelse return null;
    const start_ptr = start_position orelse base_ptr;
    const base_addr = @intFromPtr(base_ptr);
    const start_addr = @intFromPtr(start_ptr);
    const end_addr = base_addr + @as(usize, total_length);
    if (start_addr < base_addr or start_addr >= end_addr) return null;

    var cur: usize = start_addr;
    while (cur + 2 <= end_addr) {
        const desc: *const drv.USB_COMMON_DESCRIPTOR = @ptrFromInt(cur);
        if (desc.bLength < 2) return null;
        if (cur + @as(usize, desc.bLength) > end_addr) return null;
        if (desc.bDescriptorType == @as(u8, @intCast(descriptor_type & 0xFF))) {
            return desc;
        }
        cur += desc.bLength;
    }
    return null;
}

pub export fn USBD_ParseConfigurationDescriptorEx(
    configuration_descriptor: ?*const drv.USB_CONFIGURATION_DESCRIPTOR,
    start_position: ?*const anyopaque,
    interface_number: i32,
    alternate_setting: i32,
    interface_class: i32,
    interface_subclass: i32,
    interface_protocol: i32,
) callconv(win_cc) ?*const drv.USB_INTERFACE_DESCRIPTOR {
    const cfg = configuration_descriptor orelse return null;
    const total_len: usize = cfg.wTotalLength;
    if (total_len < @sizeOf(drv.USB_CONFIGURATION_DESCRIPTOR)) return null;

    const base_addr = @intFromPtr(cfg);
    const end_addr = base_addr + total_len;
    var cur: usize = if (start_position) |sp| @intFromPtr(sp) else base_addr;
    if (cur < base_addr or cur >= end_addr) return null;

    while (cur + 2 <= end_addr) {
        const common: *const drv.USB_COMMON_DESCRIPTOR = @ptrFromInt(cur);
        if (common.bLength < 2 or cur + common.bLength > end_addr) return null;
        if (common.bDescriptorType == USB_INTERFACE_DESCRIPTOR_TYPE and common.bLength >= @sizeOf(drv.USB_INTERFACE_DESCRIPTOR)) {
            const iface: *const drv.USB_INTERFACE_DESCRIPTOR = @ptrFromInt(cur);
            const match_num = (interface_number == -1) or (iface.bInterfaceNumber == @as(u8, @intCast(interface_number & 0xFF)));
            const match_alt = (alternate_setting == -1) or (iface.bAlternateSetting == @as(u8, @intCast(alternate_setting & 0xFF)));
            const match_cls = (interface_class == -1) or (iface.bInterfaceClass == @as(u8, @intCast(interface_class & 0xFF)));
            const match_sub = (interface_subclass == -1) or (iface.bInterfaceSubClass == @as(u8, @intCast(interface_subclass & 0xFF)));
            const match_pro = (interface_protocol == -1) or (iface.bInterfaceProtocol == @as(u8, @intCast(interface_protocol & 0xFF)));
            if (match_num and match_alt and match_cls and match_sub and match_pro) {
                return iface;
            }
        }
        cur += common.bLength;
    }
    return null;
}

pub export fn USBD_ParseConfigurationDescriptor(
    configuration_descriptor: ?*const drv.USB_CONFIGURATION_DESCRIPTOR,
    interface_number: u8,
    alternate_setting: u8,
) callconv(win_cc) ?*const drv.USB_INTERFACE_DESCRIPTOR {
    return USBD_ParseConfigurationDescriptorEx(
        configuration_descriptor,
        configuration_descriptor,
        interface_number,
        alternate_setting,
        -1,
        -1,
        -1,
    );
}

pub export fn USBD_CreateConfigurationRequestEx(
    configuration_descriptor: ?*const drv.USB_CONFIGURATION_DESCRIPTOR,
    interface_list: ?[*]USBD_INTERFACE_LIST_ENTRY,
) callconv(win_cc) ?*URB_SELECT_CONFIGURATION {
    const cfg = configuration_descriptor orelse return null;
    const raw = g_heap.alloc(@sizeOf(URB_SELECT_CONFIGURATION), 0x44425355) orelse return null;
    const urb: *URB_SELECT_CONFIGURATION = @ptrCast(@alignCast(raw));
    urb.* = .{
        .length = @sizeOf(URB_SELECT_CONFIGURATION),
        .function = 0x0000,
        .status = 0,
        .configuration_descriptor = cfg,
        .configuration_handle = @ptrFromInt(0x55534201),
    };
    if (interface_list) |list| {
        if (list[0].interface_descriptor) |idesc| {
            urb.interface_info = .{
                .length = @sizeOf(USBD_INTERFACE_INFORMATION),
                .interface_number = idesc.bInterfaceNumber,
                .alternate_setting = idesc.bAlternateSetting,
                .class = idesc.bInterfaceClass,
                .sub_class = idesc.bInterfaceSubClass,
                .protocol = idesc.bInterfaceProtocol,
                .interface_handle = @ptrFromInt(0x55534210),
                .number_of_pipes = idesc.bNumEndpoints,
            };
            list[0].interface_info = @ptrCast(&urb.interface_info);
        }
    }
    return urb;
}

pub export fn USBD_CreateConfigurationRequest(
    configuration_descriptor: ?*const drv.USB_CONFIGURATION_DESCRIPTOR,
    size_out: ?*u16,
) callconv(win_cc) ?*URB_SELECT_CONFIGURATION {
    const cfg = configuration_descriptor orelse return null;
    var list: [2]USBD_INTERFACE_LIST_ENTRY = .{
        .{ .interface_descriptor = USBD_ParseConfigurationDescriptorEx(cfg, cfg, -1, -1, -1, -1, -1) },
        .{ .interface_descriptor = null },
    };
    if (size_out) |s| s.* = @sizeOf(URB_SELECT_CONFIGURATION);
    return USBD_CreateConfigurationRequestEx(cfg, &list);
}

pub export fn USBD_ValidateConfigurationDescriptor(
    config_desc: ?*const drv.USB_CONFIGURATION_DESCRIPTOR,
    buffer_length: u32,
    level: u16,
    offset: ?*?*const u8,
    _: u32,
) callconv(win_cc) i32 {
    _ = level;
    const cfg = config_desc orelse return drv.STATUS_INVALID_PARAMETER;
    if (buffer_length < @sizeOf(drv.USB_CONFIGURATION_DESCRIPTOR)) return drv.STATUS_INVALID_PARAMETER;
    if (cfg.bLength < @sizeOf(drv.USB_CONFIGURATION_DESCRIPTOR) or cfg.bDescriptorType != USB_CONFIGURATION_DESCRIPTOR_TYPE) {
        if (offset) |o| o.* = @ptrCast(cfg);
        return drv.STATUS_DATA_ERROR;
    }
    if (cfg.wTotalLength > buffer_length or cfg.wTotalLength < cfg.bLength) {
        if (offset) |o| o.* = @ptrCast(cfg);
        return drv.STATUS_DATA_ERROR;
    }

    const bytes: [*]const u8 = @ptrCast(cfg);
    var pos: usize = cfg.bLength;
    const total: usize = cfg.wTotalLength;
    var iface_seen: u32 = 0;

    while (pos < total) {
        if (pos + 2 > total) {
            if (offset) |o| o.* = &bytes[pos];
            return drv.STATUS_DATA_ERROR;
        }
        const dlen: usize = bytes[pos];
        const dtype: u8 = bytes[pos + 1];
        if (dlen < 2 or pos + dlen > total) {
            if (offset) |o| o.* = &bytes[pos];
            return drv.STATUS_DATA_ERROR;
        }
        if (dtype == USB_INTERFACE_DESCRIPTOR_TYPE) {
            if (dlen < @sizeOf(drv.USB_INTERFACE_DESCRIPTOR)) {
                if (offset) |o| o.* = &bytes[pos];
                return drv.STATUS_DATA_ERROR;
            }
            iface_seen += 1;
        } else if (dtype == USB_ENDPOINT_DESCRIPTOR_TYPE) {
            if (dlen < @sizeOf(drv.USB_ENDPOINT_DESCRIPTOR)) {
                if (offset) |o| o.* = &bytes[pos];
                return drv.STATUS_DATA_ERROR;
            }
        }
        pos += dlen;
    }
    if (iface_seen < cfg.bNumInterfaces) return drv.STATUS_DATA_ERROR;
    if (offset) |o| o.* = null;
    return drv.STATUS_SUCCESS;
}

pub export fn USBD_QueryBusTime(_: ?*anyopaque, current_frame: ?*u32) callconv(win_cc) i32 {
    const out = current_frame orelse return drv.STATUS_INVALID_PARAMETER;
    out.* = g_bus_frame.fetchAdd(1, .acq_rel);
    return drv.STATUS_SUCCESS;
}

pub export fn USBD_CalculateUsbBandwidth(
    max_packet_size: u32,
    endpoint_type: u32,
    low_speed: u8,
) callconv(win_cc) u32 {
    // Control (0) and Bulk (2) do not reserve periodic bus bandwidth.
    if (endpoint_type == 0 or endpoint_type == 2) return 0;
    // Isochronous (1) / Interrupt (3): overhead + bit-stuffing approximation (bits/ms)
    const overhead: u32 = if (endpoint_type == 1) 9 else 13;
    const raw_bits: u32 = (max_packet_size + overhead) * 8 * 7 / 6;
    return if (low_speed != 0) raw_bits * 8 else raw_bits;
}

pub export fn USBD_CompleteRequest(irp: ?*drv.IRP, _: i8) callconv(win_cc) void {
    if (irp) |req| {
        req.io_status.u.status = drv.STATUS_SUCCESS;
    }
}

pub export fn USBD_Debug_GetHeap(_: u32, _: u32, number_of_bytes: u32, tag: u32) callconv(win_cc) ?*anyopaque {
    return @ptrCast(g_heap.alloc(number_of_bytes, tag) orelse return null);
}

pub export fn USBD_Debug_RetHeap(ptr: ?*anyopaque, _: u32, _: u32) callconv(win_cc) void {
    _ = g_heap.free(ptr);
}

pub export fn USBD_AllocateDeviceName(device_name_out: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    const out = device_name_out orelse return drv.STATUS_INVALID_PARAMETER;
    const raw = g_heap.alloc(128, 0x4E445355) orelse return drv.STATUS_INSUFFICIENT_RESOURCES;
    const wbuf: [*]u16 = @ptrCast(@alignCast(raw));
    const n = utf16.asciiToUtf16Buf("\\Device\\USBPDO-0", wbuf[0..64]);
    out.* = .{
        .length = @intCast(n * 2),
        .maximum_length = 128,
        .buffer = wbuf,
    };
    return drv.STATUS_SUCCESS;
}

pub export fn USBD_FreeDeviceName(device_name: ?*drv.UNICODE_STRING) callconv(win_cc) void {
    const name = device_name orelse return;
    if (name.buffer) |b| {
        _ = g_heap.free(@ptrCast(b));
        name.buffer = null;
        name.length = 0;
        name.maximum_length = 0;
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "usbd descriptor parsing, validation, bandwidth, and configuration URB" {
    // 9-byte config + 9-byte HID interface + 7-byte interrupt IN endpoint = 25 bytes
    const raw_cfg = [_]u8{
        // Configuration Descriptor
        9, 0x02, 25, 0, 1, 1, 0, 0x80, 50,
        // Interface Descriptor (HID class=3, subclass=1, proto=2)
        9, 0x04, 0, 0, 1, 0x03, 0x01, 0x02, 0,
        // Endpoint Descriptor (0x81 Interrupt IN, max packet 64, interval 4)
        7, 0x05, 0x81, 0x03, 64, 0, 4,
    };
    const cfg: *const drv.USB_CONFIGURATION_DESCRIPTOR = @ptrCast(&raw_cfg[0]);

    var err_off: ?*const u8 = null;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, USBD_ValidateConfigurationDescriptor(cfg, raw_cfg.len, 3, &err_off, 0));

    const iface = USBD_ParseConfigurationDescriptorEx(cfg, cfg, -1, -1, 0x03, -1, -1) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u8, 0x03), iface.bInterfaceClass);
    try std.testing.expectEqual(@as(u8, 1), iface.bNumEndpoints);

    const ep_common = USBD_ParseDescriptors(cfg, raw_cfg.len, iface, USB_ENDPOINT_DESCRIPTOR_TYPE) orelse return error.TestUnexpectedResult;
    const ep: *const drv.USB_ENDPOINT_DESCRIPTOR = @ptrCast(ep_common);
    try std.testing.expectEqual(@as(u8, 0x81), ep.bEndpointAddress);
    try std.testing.expectEqual(@as(u16, 64), ep.wMaxPacketSize);

    var sz: u16 = 0;
    const urb = USBD_CreateConfigurationRequest(cfg, &sz) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u32, 1), urb.interface_info.number_of_pipes);
    USBD_Debug_RetHeap(urb, 0, 0);

    try std.testing.expectEqual(@as(u32, 0), USBD_CalculateUsbBandwidth(512, 2, 0));
    try std.testing.expect(USBD_CalculateUsbBandwidth(64, 3, 0) > 0);

    var dev_name: drv.UNICODE_STRING = .{};
    try std.testing.expectEqual(drv.STATUS_SUCCESS, USBD_AllocateDeviceName(&dev_name));
    try std.testing.expect(dev_name.eqlAsciiIgnoreCase("\\Device\\USBPDO-0"));
    USBD_FreeDeviceName(&dev_name);
}
