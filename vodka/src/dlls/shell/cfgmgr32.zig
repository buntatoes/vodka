// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE cfgmgr32.dll (Configuration Manager API).
// From-scratch PnP DevNode navigation and Device ID list queries backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn CM_Locate_DevNodeA(p_devinst: ?*u32, dev_id: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    return core.cmLocateDevNode(p_devinst, core.sliceFromZ(dev_id));
}

pub export fn CM_Locate_DevNodeW(p_devinst: ?*u32, dev_id: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    var abuf: [260]u8 = undefined;
    return core.cmLocateDevNode(p_devinst, core.wToAsciiSlice(core.sliceFromZW(dev_id), &abuf));
}

pub export fn CM_Locate_DevNode_ExA(p_devinst: ?*u32, dev_id: ?[*:0]const u8, flags: u32, _: usize) callconv(win_cc) u32 {
    return CM_Locate_DevNodeA(p_devinst, dev_id, flags);
}

pub export fn CM_Locate_DevNode_ExW(p_devinst: ?*u32, dev_id: ?[*:0]const u16, flags: u32, _: usize) callconv(win_cc) u32 {
    return CM_Locate_DevNodeW(p_devinst, dev_id, flags);
}

pub export fn CM_Get_Device_ID_List_SizeA(p_len: ?*u32, _: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    return core.cmGetDeviceIdListSize(p_len);
}

pub export fn CM_Get_Device_ID_List_SizeW(p_len: ?*u32, _: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    return core.cmGetDeviceIdListSize(p_len);
}

pub export fn CM_Get_Device_ID_List_Size_ExA(p_len: ?*u32, filter: ?[*:0]const u8, flags: u32, _: usize) callconv(win_cc) u32 {
    return CM_Get_Device_ID_List_SizeA(p_len, filter, flags);
}

pub export fn CM_Get_Device_ID_List_Size_ExW(p_len: ?*u32, filter: ?[*:0]const u16, flags: u32, _: usize) callconv(win_cc) u32 {
    return CM_Get_Device_ID_List_SizeW(p_len, filter, flags);
}

pub export fn CM_Get_Device_ID_ListA(_: ?[*:0]const u8, buf: ?[*]u8, buf_len: u32, _: u32) callconv(win_cc) u32 {
    return core.cmGetDeviceIdListA(buf, buf_len);
}

pub export fn CM_Get_Device_ID_ListW(_: ?[*:0]const u16, buf: ?[*]u16, buf_len: u32, _: u32) callconv(win_cc) u32 {
    return core.cmGetDeviceIdListW(buf, buf_len);
}

pub export fn CM_Get_Device_ID_List_ExA(filter: ?[*:0]const u8, buf: ?[*]u8, buf_len: u32, flags: u32, _: usize) callconv(win_cc) u32 {
    return CM_Get_Device_ID_ListA(filter, buf, buf_len, flags);
}

pub export fn CM_Get_Device_ID_List_ExW(filter: ?[*:0]const u16, buf: ?[*]u16, buf_len: u32, flags: u32, _: usize) callconv(win_cc) u32 {
    return CM_Get_Device_ID_ListW(filter, buf, buf_len, flags);
}

pub export fn CM_Get_Device_ID_Size(p_len: ?*u32, devinst: u32, _: u32) callconv(win_cc) u32 {
    const out = p_len orelse return 3;
    const id = core.cmGetDeviceIdSlice(devinst) orelse return 13;
    out.* = @intCast(id.len);
    return 0;
}

pub export fn CM_Get_Device_IDA(devinst: u32, buf: ?[*]u8, buf_len: u32, _: u32) callconv(win_cc) u32 {
    const dst = buf orelse return 3;
    const id = core.cmGetDeviceIdSlice(devinst) orelse return 13;
    if (buf_len <= id.len) return 26;
    _ = core.copyStrA(dst, buf_len, id);
    return 0;
}

pub export fn CM_Get_Device_IDW(devinst: u32, buf: ?[*]u16, buf_len: u32, _: u32) callconv(win_cc) u32 {
    const dst = buf orelse return 3;
    const id = core.cmGetDeviceIdSlice(devinst) orelse return 13;
    if (buf_len <= id.len) return 26;
    _ = core.copyAsciiToW(dst, buf_len, id);
    return 0;
}

pub export fn CM_Get_Parent(p_parent: ?*u32, devinst: u32, _: u32) callconv(win_cc) u32 {
    return core.cmGetParent(p_parent, devinst);
}

pub export fn CM_Get_Child(p_child: ?*u32, devinst: u32, _: u32) callconv(win_cc) u32 {
    return core.cmGetChild(p_child, devinst);
}

pub export fn CM_Get_Sibling(p_sib: ?*u32, devinst: u32, _: u32) callconv(win_cc) u32 {
    return core.cmGetSibling(p_sib, devinst);
}

pub export fn CM_Get_DevNode_Status(p_status: ?*u32, p_problem: ?*u32, devinst: u32, _: u32) callconv(win_cc) u32 {
    if (core.cmGetDeviceIdSlice(devinst) == null) return 13;
    if (p_status) |s| s.* = 0x0000000A;
    if (p_problem) |p| p.* = 0;
    return 0;
}

test "Vodka PE cfgmgr32 devnode tree traversal" {
    var root: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), CM_Locate_DevNodeA(&root, null, 0));
    var child: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), CM_Get_Child(&child, root, 0));
    var parent: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), CM_Get_Parent(&parent, child, 0));
    try std.testing.expectEqual(root, parent);
    var sib: u32 = 0;
    try std.testing.expectEqual(@as(u32, 0), CM_Get_Sibling(&sib, child, 0));
    try std.testing.expect(sib != child);
}
