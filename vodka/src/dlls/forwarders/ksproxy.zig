// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE ksproxy.ax / ksproxy.dll (Kernel Streaming DirectShow Proxy).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_Proxy = abi.Guid{
    .data1 = 0x17CCA71B,
    .data2 = 0xECD7,
    .data3 = 0x11D0,
    .data4 = .{ 0xB9, 0x08, 0x00, 0xA0, 0xC9, 0x22, 0x31, 0x96 },
};

pub const KSCATEGORY_AUDIO = abi.Guid{
    .data1 = 0x6994AD04,
    .data2 = 0x93EF,
    .data3 = 0x11D0,
    .data4 = .{ 0xA3, 0xCC, 0x00, 0xA0, 0xC9, 0x22, 0x31, 0x96 },
};

pub const KSCATEGORY_RENDER = abi.Guid{
    .data1 = 0x65E8773E,
    .data2 = 0x8F56,
    .data3 = 0x11D0,
    .data4 = .{ 0xA3, 0xB9, 0x00, 0xA0, 0xC9, 0x22, 0x31, 0x96 },
};

pub const IOCTL_KS_PROPERTY: u32 = 0x002F0003;

const HRESULT_FROM_FILE_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80070002));

const ProxyDeviceSlot = struct {
    active: bool = false,
    category: abi.Guid = abi.IID_IUnknown,
    access: u32 = 0,
    ioctls: u32 = 0,
};

const MAX_DEVS = 16;
var g_devs: [MAX_DEVS]ProxyDeviceSlot = @splat(.{});

fn devHandle(idx: usize) ?*anyopaque {
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4B53_5058_0100 else 0x4B50_0100;
    return @ptrFromInt(base + idx * 4);
}

fn devIndex(h: ?*anyopaque) ?usize {
    const p = h orelse return null;
    const base: usize = if (@sizeOf(usize) == 8) 0x0000_4B53_5058_0100 else 0x4B50_0100;
    const v = @intFromPtr(p);
    if (v < base) return null;
    const d = v - base;
    if (d % 4 != 0) return null;
    const idx = d / 4;
    if (idx >= MAX_DEVS or !g_devs[idx].active) return null;
    return idx;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn KsOpenDefaultDevice(
    category: ?*const abi.Guid,
    access: u32,
    device_handle: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const out = device_handle orelse return abi.E_POINTER;
    out.* = null;
    const cat = category orelse return abi.E_INVALIDARG;

    if (!cat.eql(KSCATEGORY_AUDIO) and !cat.eql(KSCATEGORY_RENDER)) {
        return HRESULT_FROM_FILE_NOT_FOUND;
    }

    for (&g_devs, 0..) |*slot, i| {
        if (!slot.active) {
            slot.* = .{ .active = true, .category = cat.*, .access = access, .ioctls = 0 };
            out.* = devHandle(i);
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

pub export fn KsSynchronousDeviceControl(
    handle: ?*anyopaque,
    io_control: u32,
    in_buffer: ?*const anyopaque,
    in_length: u32,
    out_buffer: ?*anyopaque,
    out_length: u32,
    bytes_returned: ?*u32,
) callconv(abi.win_cc) i32 {
    _ = in_buffer;
    _ = in_length;
    const idx = devIndex(handle) orelse return abi.E_HANDLE;
    g_devs[idx].ioctls +%= 1;

    if (io_control == IOCTL_KS_PROPERTY) {
        if (out_buffer) |ob| {
            if (out_length > 0) {
                const bytes: [*]u8 = @ptrCast(ob);
                @memset(bytes[0..out_length], 0);
            }
        }
        if (bytes_returned) |br| br.* = out_length;
        return abi.S_OK;
    }
    if (bytes_returned) |br| br.* = 0;
    return abi.E_NOTIMPL;
}

pub export fn DllGetClassObject(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    const servers = [_]com.SimpleComServer{.{
        .clsid = CLSID_Proxy,
        .iid = abi.IID_IUnknown,
        .instance = &com.g_empty_factory,
    }};
    return com.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return fwd.canUnloadNow();
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "ksproxy default audio device open, IOCTL_KS_PROPERTY, and COM class object" {
    var h: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, KsOpenDefaultDevice(&KSCATEGORY_AUDIO, 0xC0000000, &h));
    try std.testing.expect(h != null);

    var out_buf: [16]u8 = @splat(0xAA);
    var ret_bytes: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, KsSynchronousDeviceControl(h, IOCTL_KS_PROPERTY, null, 0, &out_buf, out_buf.len, &ret_bytes));
    try std.testing.expectEqual(@as(u32, 16), ret_bytes);
    try std.testing.expectEqual(@as(u8, 0), out_buf[0]);

    try std.testing.expectEqual(abi.E_HANDLE, KsSynchronousDeviceControl(null, IOCTL_KS_PROPERTY, null, 0, &out_buf, 16, &ret_bytes));
    try std.testing.expectEqual(HRESULT_FROM_FILE_NOT_FOUND, KsOpenDefaultDevice(&abi.IID_IDispatch, 0, &h));

    var factory: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_Proxy, &abi.IID_IClassFactory, &factory));
    try std.testing.expect(factory != null);
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
}
