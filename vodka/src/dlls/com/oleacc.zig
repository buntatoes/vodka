// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE oleacc.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch MSAA Active Accessibility runtime backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export const IID_IAccessible: core.Guid = core.IID_IAccessible;
pub export const IID_IAccessibleHandler: core.Guid = core.IID_IAccessibleHandler;
pub export const LIBID_Accessibility: core.Guid = core.LIBID_Accessibility;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn AccessibleObjectFromWindow(hwnd: usize, dw_id: u32, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createStdAccessibleObject(hwnd, @bitCast(dw_id), riid, ppv);
}

pub export fn AccessibleObjectFromPoint(_: u64, ppacc: ?*?*anyopaque, pvar_child: ?*core.VARIANT) callconv(win_cc) i32 {
    if (pvar_child) |v| {
        v.* = .{ .vt = core.VT_I4, .data = .{ .lVal = 0 } };
    }
    return core.createStdAccessibleObject(0, 0, &core.IID_IAccessible, ppacc);
}

pub export fn AccessibleObjectFromEvent(
    hwnd: usize,
    dw_id: u32,
    dw_child_id: u32,
    ppacc: ?*?*anyopaque,
    pvar_child: ?*core.VARIANT,
) callconv(win_cc) i32 {
    if (pvar_child) |v| {
        v.* = .{ .vt = core.VT_I4, .data = .{ .lVal = @bitCast(dw_child_id) } };
    }
    return core.createStdAccessibleObject(hwnd, @bitCast(dw_id), &core.IID_IAccessible, ppacc);
}

pub export fn CreateStdAccessibleObject(hwnd: usize, id_object: i32, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createStdAccessibleObject(hwnd, id_object, riid, ppv);
}

pub export fn CreateStdAccessibleProxyA(hwnd: usize, _: ?[*:0]const u8, id_object: i32, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createStdAccessibleObject(hwnd, id_object, riid, ppv);
}

pub export fn CreateStdAccessibleProxyW(hwnd: usize, _: ?[*:0]const u16, id_object: i32, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createStdAccessibleObject(hwnd, id_object, riid, ppv);
}

pub export fn AccessibleChildren(_: ?*anyopaque, _: i32, _: i32, _: ?*core.VARIANT, pc_obtained: ?*i32) callconv(win_cc) i32 {
    if (pc_obtained) |p| p.* = 0;
    return core.S_OK;
}

pub export fn LresultFromObject(riid: ?*const core.Guid, wparam: usize, punk: ?*anyopaque) callconv(win_cc) isize {
    return core.lresultFromObject(riid, wparam, punk);
}

pub export fn ObjectFromLresult(lresult: isize, riid: ?*const core.Guid, wparam: usize, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.objectFromLresult(lresult, riid, wparam, ppv);
}

pub export fn WindowFromAccessibleObject(pacc: ?*anyopaque, phwnd: ?*usize) callconv(win_cc) i32 {
    return core.windowFromAccessibleObject(pacc, phwnd);
}

pub export fn GetRoleTextA(role: u32, buf: ?[*]u8, max_chars: u32) callconv(win_cc) u32 {
    return core.getRoleTextA(role, buf, max_chars);
}

pub export fn GetRoleTextW(role: u32, buf: ?[*]u16, max_chars: u32) callconv(win_cc) u32 {
    return core.getRoleTextW(role, buf, max_chars);
}

pub export fn GetStateTextA(state_bit: u32, buf: ?[*]u8, max_chars: u32) callconv(win_cc) u32 {
    return core.getStateTextA(state_bit, buf, max_chars);
}

pub export fn GetStateTextW(state_bit: u32, buf: ?[*]u16, max_chars: u32) callconv(win_cc) u32 {
    return core.getStateTextW(state_bit, buf, max_chars);
}

pub export fn GetOleaccVersionInfo(pdw_ver: ?*u32, pdw_build: ?*u32) callconv(win_cc) void {
    if (pdw_ver) |v| v.* = 0x00070002;
    if (pdw_build) |b| b.* = 0x00004A61;
}

pub export fn GetProcessHandleFromHwnd(_: usize) callconv(win_cc) usize {
    return 0;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

test "Vodka PE oleacc AccessibleObject and LresultFromObject" {
    var acc: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, AccessibleObjectFromWindow(0x1001, 0, &IID_IAccessible, &acc));
    var hwnd: usize = 0;
    try std.testing.expectEqual(core.S_OK, WindowFromAccessibleObject(acc, &hwnd));
    try std.testing.expectEqual(@as(usize, 0x1001), hwnd);

    const lr = LresultFromObject(&IID_IAccessible, 0, acc);
    try std.testing.expect(lr > 0);
    var acc2: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, ObjectFromLresult(lr, &IID_IAccessible, 0, &acc2));
    try std.testing.expect(acc2 != null);
    _ = core.unkRelease(acc2);
    _ = core.unkRelease(acc);
}
