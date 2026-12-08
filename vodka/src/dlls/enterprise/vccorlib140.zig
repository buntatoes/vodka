// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vccorlib140.dll (x86_64, i386, aarch64).
// From-scratch Visual C++ C++/CX WinRT Platform runtime helpers.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

var g_vccorlib_init = std.atomic.Value(u32).init(0);
var g_event_token_seq = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub fn InitializeData(_: i32) callconv(.c) i32 {
    _ = g_vccorlib_init.fetchAdd(1, .acq_rel);
    return ec.S_OK;
}

pub fn UninitializeData(_: i32) callconv(.c) void {
    if (g_vccorlib_init.load(.acquire) > 0) {
        _ = g_vccorlib_init.fetchSub(1, .acq_rel);
    }
}

pub fn Allocate(size: usize) callconv(.c) ?*anyopaque {
    return ec.heapAlloc(size, null);
}

pub fn AllocateWithWeakRef(size: usize, _: usize) callconv(.c) ?*anyopaque {
    return ec.heapAlloc(size, null);
}

pub fn AllocateException(size: usize) callconv(.c) ?*anyopaque {
    return ec.heapAlloc(size, null);
}

pub fn Free(ptr: ?*anyopaque) callconv(.c) void {
    _ = ec.heapFree(ptr);
}

pub fn FreeException(ptr: ?*anyopaque) callconv(.c) void {
    _ = ec.heapFree(ptr);
}

pub fn EventSourceInitialize(targets: ?*?*anyopaque) callconv(win_cc) void {
    if (targets) |t| t.* = null;
}

pub fn EventSourceUninitialize(targets: ?*?*anyopaque) callconv(win_cc) void {
    if (targets) |t| {
        if (t.*) |p| _ = ec.heapFree(p);
        t.* = null;
    }
}

pub fn EventSourceAdd(_: ?*?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i64 {
    return @intCast(g_event_token_seq.fetchAdd(1, .acq_rel));
}

pub fn EventSourceRemove(_: ?*?*anyopaque, _: ?*anyopaque, _: i64) callconv(win_cc) void {}

pub fn EventSourceGetTargetArray(targets: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return targets;
}

pub fn EventSourceGetTargetArraySize(_: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub fn EventSourceGetTargetArrayEvent(_: ?*anyopaque, _: u32, _: ?*const anyopaque, _: ?*i64) callconv(win_cc) ?*anyopaque {
    return null;
}

pub fn GetWeakReference(obj: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return obj;
}

pub fn ResolveWeakReference(_: ?*const ec.Guid, weak: ?*?*anyopaque) callconv(win_cc) ?*anyopaque {
    return if (weak) |w| w.* else null;
}

pub fn GetActivationFactoryByPCWSTR(_: ?[*:0]const u16, _: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return ec.CLASS_E_CLASSNOTAVAILABLE;
}

pub fn GetIidsFn(_: i32, count: ?*u32, _: ?*const ec.Guid, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (count) |c| c.* = 0;
    if (out) |o| o.* = null;
    return ec.S_OK;
}

pub fn CreateException(_: i32) callconv(.c) ?*anyopaque {
    return &ec.g_generic_dispatch_obj;
}

pub fn CreateExceptionWithMessage(_: i32, _: ?*anyopaque) callconv(.c) ?*anyopaque {
    return &ec.g_generic_dispatch_obj;
}

pub fn __abi_translateCurrentException(_: i32) callconv(win_cc) i32 {
    return ec.E_FAIL;
}

// Export MSVC C++/CX mangled symbols matching target pointer width / arch
comptime {
    @export(&InitializeData, .{ .name = "?InitializeData@Details@Platform@@YAJH@Z" });
    @export(&UninitializeData, .{ .name = "?UninitializeData@Details@Platform@@YAXH@Z" });

    if (builtin.cpu.arch == .x86) {
        @export(&Allocate, .{ .name = "?Allocate@Heap@Details@Platform@@SAPAXI@Z" });
        @export(&AllocateWithWeakRef, .{ .name = "?Allocate@Heap@Details@Platform@@SAPAXII@Z" });
        @export(&AllocateException, .{ .name = "?AllocateException@Heap@Details@Platform@@SAPAXI@Z" });
        @export(&Free, .{ .name = "?Free@Heap@Details@Platform@@SAXPAX@Z" });
        @export(&FreeException, .{ .name = "?FreeException@Heap@Details@Platform@@SAXPAX@Z" });
        @export(&EventSourceInitialize, .{ .name = "?EventSourceInitialize@Details@Platform@@YGXPAPAX@Z" });
        @export(&EventSourceUninitialize, .{ .name = "?EventSourceUninitialize@Details@Platform@@YGXPAPAX@Z" });
        @export(&EventSourceAdd, .{ .name = "?EventSourceAdd@Details@Platform@@YG?AVEventRegistrationToken@Foundation@Windows@@PAPAXPAUEventLock@12@P$AAVDelegate@2@@Z" });
        @export(&EventSourceRemove, .{ .name = "?EventSourceRemove@Details@Platform@@YGXPAPAXPAUEventLock@12@VEventRegistrationToken@Foundation@Windows@@@Z" });
        @export(&EventSourceGetTargetArray, .{ .name = "?EventSourceGetTargetArray@Details@Platform@@YGPAXPAXPAUEventLock@12@@Z" });
        @export(&EventSourceGetTargetArraySize, .{ .name = "?EventSourceGetTargetArraySize@Details@Platform@@YGIPAX@Z" });
        @export(&EventSourceGetTargetArrayEvent, .{ .name = "?EventSourceGetTargetArrayEvent@Details@Platform@@YGPAXPAXIPBXPA_J@Z" });
        @export(&GetWeakReference, .{ .name = "?GetWeakReference@Details@Platform@@YGPAU__abi_IUnknown@@Q$ADVObject@2@@Z" });
        @export(&ResolveWeakReference, .{ .name = "?ResolveWeakReference@Details@Platform@@YGP$AAVObject@2@ABU_GUID@@PAPAU__abi_IUnknown@@@Z" });
        @export(&GetActivationFactoryByPCWSTR, .{ .name = "?GetActivationFactoryByPCWSTR@@YGJPAXAAVGuid@Platform@@PAPAX@Z" });
        @export(&GetIidsFn, .{ .name = "?GetIidsFn@@YGJHPAKPBU__s_GUID@@PAPAVGuid@Platform@@@Z" });
        @export(&CreateException, .{ .name = "?CreateException@Exception@Platform@@SAP$AAV12@H@Z" });
        @export(&CreateExceptionWithMessage, .{ .name = "?CreateException@Exception@Platform@@SAP$AAV12@HP$AAVString@2@@Z" });
        @export(&__abi_translateCurrentException, .{ .name = "?__abi_translateCurrentException@@YGJ_N@Z" });
    } else {
        @export(&Allocate, .{ .name = "?Allocate@Heap@Details@Platform@@SAPEAX_K@Z" });
        @export(&AllocateWithWeakRef, .{ .name = "?Allocate@Heap@Details@Platform@@SAPEAX_K0@Z" });
        @export(&AllocateException, .{ .name = "?AllocateException@Heap@Details@Platform@@SAPEAX_K@Z" });
        @export(&Free, .{ .name = "?Free@Heap@Details@Platform@@SAXPEAX@Z" });
        @export(&FreeException, .{ .name = "?FreeException@Heap@Details@Platform@@SAXPEAX@Z" });
        @export(&EventSourceInitialize, .{ .name = "?EventSourceInitialize@Details@Platform@@YAXPEAPEAX@Z" });
        @export(&EventSourceUninitialize, .{ .name = "?EventSourceUninitialize@Details@Platform@@YAXPEAPEAX@Z" });
        @export(&EventSourceAdd, .{ .name = "?EventSourceAdd@Details@Platform@@YA?AVEventRegistrationToken@Foundation@Windows@@PEAPEAXPEAUEventLock@12@PE$AAVDelegate@2@@Z" });
        @export(&EventSourceRemove, .{ .name = "?EventSourceRemove@Details@Platform@@YAXPEAPEAXPEAUEventLock@12@VEventRegistrationToken@Foundation@Windows@@@Z" });
        @export(&EventSourceGetTargetArray, .{ .name = "?EventSourceGetTargetArray@Details@Platform@@YAPEAXPEAXPEAUEventLock@12@@Z" });
        @export(&EventSourceGetTargetArraySize, .{ .name = "?EventSourceGetTargetArraySize@Details@Platform@@YAIPEAX@Z" });
        @export(&EventSourceGetTargetArrayEvent, .{ .name = "?EventSourceGetTargetArrayEvent@Details@Platform@@YAPEAXPEAXIPEBXPEA_J@Z" });
        @export(&GetWeakReference, .{ .name = "?GetWeakReference@Details@Platform@@YAPEAU__abi_IUnknown@@QE$ADVObject@2@@Z" });
        @export(&ResolveWeakReference, .{ .name = "?ResolveWeakReference@Details@Platform@@YAPE$AAVObject@2@AEBU_GUID@@PEAPEAU__abi_IUnknown@@@Z" });
        @export(&GetActivationFactoryByPCWSTR, .{ .name = "?GetActivationFactoryByPCWSTR@@YAJPEAXAEAVGuid@Platform@@PEAPEAX@Z" });
        @export(&GetIidsFn, .{ .name = "?GetIidsFn@@YAJHPEAKPEBU__s_GUID@@PEAPEAVGuid@Platform@@@Z" });
        @export(&CreateException, .{ .name = "?CreateException@Exception@Platform@@SAPE$AAV12@H@Z" });
        @export(&CreateExceptionWithMessage, .{ .name = "?CreateException@Exception@Platform@@SAPE$AAV12@HPE$AAVString@2@@Z" });
        @export(&__abi_translateCurrentException, .{ .name = "?__abi_translateCurrentException@@YAJ_N@Z" });
    }
}

test "vccorlib140 Platform init, heap and event tokens" {
    try std.testing.expectEqual(ec.S_OK, InitializeData(0));
    const p = Allocate(48) orelse return error.TestUnexpectedResult;
    Free(p);
    const t1 = EventSourceAdd(null, null, null);
    const t2 = EventSourceAdd(null, null, null);
    try std.testing.expect(t2 > t1);
    UninitializeData(0);
}
