// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wsdapi.dll (x86_64, i386, aarch64).
// From-scratch Web Services for Devices (WSDAPI) linked memory, XML & discovery helpers.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn WSDAllocateLinkedMemory(parent: ?*anyopaque, cb: usize) callconv(win_cc) ?*anyopaque {
    return ec.heapAlloc(cb, parent);
}

pub export fn WSDAttachLinkedMemory(parent: ?*anyopaque, child: ?*anyopaque) callconv(win_cc) void {
    _ = ec.heapAttach(parent, child);
}

pub export fn WSDDetachLinkedMemory(child: ?*anyopaque) callconv(win_cc) void {
    _ = ec.heapDetach(child);
}

pub export fn WSDFreeLinkedMemory(ptr: ?*anyopaque) callconv(win_cc) void {
    _ = ec.heapFree(ptr);
}

pub export fn WSDCreateUdpAddress(pp_addr: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_addr orelse return ec.E_POINTER;
    out.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn WSDCreateUdpMessageParameters(pp_params: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_params orelse return ec.E_POINTER;
    out.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn WSDCreateDiscoveryProvider(_: ?*anyopaque, pp_prov: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_prov orelse return ec.E_POINTER;
    out.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn WSDCreateDiscoveryPublisher(_: ?*anyopaque, pp_pub: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_pub orelse return ec.E_POINTER;
    out.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn WSDXMLCreateContext(pp_ctx: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_ctx orelse return ec.E_POINTER;
    out.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn WSDXMLAddChild(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn WSDXMLAddSibling(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn WSDXMLBuildAnyForSingleElement(_: ?*anyopaque, _: ?[*:0]const u16, pp_any: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_any) |p| p.* = null;
    return ec.S_OK;
}

pub export fn WSDXMLCleanupElement(_: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}

pub export fn WSDXMLGetValueFromAny(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, pp_val: ?*?[*:0]const u16) callconv(win_cc) i32 {
    if (pp_val) |p| p.* = null;
    return ec.E_FAIL;
}

test "wsdapi linked memory tree and factory helpers" {
    const p = WSDAllocateLinkedMemory(null, 64) orelse return error.TestUnexpectedResult;
    const c = WSDAllocateLinkedMemory(p, 32) orelse return error.TestUnexpectedResult;
    WSDDetachLinkedMemory(c);
    WSDAttachLinkedMemory(p, c);
    WSDFreeLinkedMemory(p);

    var addr: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, WSDCreateUdpAddress(&addr));
    try std.testing.expect(addr != null);
}
