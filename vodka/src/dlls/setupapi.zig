// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE setupapi.dll (x86_64, i386, aarch64).
// From-scratch Device Installation, PnP Enumeration, INF Parser, File Queues,
// String Tables, and CfgMgr32 device tree primitives backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell/shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// Device Info Lists & PnP Enumeration
// ============================================================================

pub export fn SetupDiCreateDeviceInfoList(class_guid: ?*const abi.Guid, _: usize) callconv(win_cc) usize {
    return core.setupDiCreateDeviceInfoList(class_guid);
}

pub export fn SetupDiCreateDeviceInfoListExA(class_guid: ?*const abi.Guid, _: usize, _: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) usize {
    return core.setupDiCreateDeviceInfoList(class_guid);
}

pub export fn SetupDiCreateDeviceInfoListExW(class_guid: ?*const abi.Guid, _: usize, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) usize {
    return core.setupDiCreateDeviceInfoList(class_guid);
}

pub export fn SetupDiGetClassDevsA(class_guid: ?*const abi.Guid, _: ?[*:0]const u8, _: usize, flags: u32) callconv(win_cc) usize {
    const cg = if ((flags & 0x04) != 0) null else class_guid; // DIGCF_ALLCLASSES
    return core.setupDiCreateDeviceInfoList(cg);
}

pub export fn SetupDiGetClassDevsW(class_guid: ?*const abi.Guid, _: ?[*:0]const u16, _: usize, flags: u32) callconv(win_cc) usize {
    const cg = if ((flags & 0x04) != 0) null else class_guid;
    return core.setupDiCreateDeviceInfoList(cg);
}

pub export fn SetupDiGetClassDevsExA(class_guid: ?*const abi.Guid, _: ?[*:0]const u8, _: usize, flags: u32, _: usize, _: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) usize {
    const cg = if ((flags & 0x04) != 0) null else class_guid;
    return core.setupDiCreateDeviceInfoList(cg);
}

pub export fn SetupDiGetClassDevsExW(class_guid: ?*const abi.Guid, _: ?[*:0]const u16, _: usize, flags: u32, _: usize, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) usize {
    const cg = if ((flags & 0x04) != 0) null else class_guid;
    return core.setupDiCreateDeviceInfoList(cg);
}

pub export fn SetupDiDestroyDeviceInfoList(h: usize) callconv(win_cc) i32 {
    return core.setupDiDestroyDeviceInfoList(h);
}

pub export fn SetupDiEnumDeviceInfo(h: usize, member_idx: u32, info: ?*core.SP_DEVINFO_DATA) callconv(win_cc) i32 {
    return core.setupDiEnumDeviceInfo(h, member_idx, info);
}

pub export fn SetupDiEnumDeviceInterfaces(h: usize, dev_info: ?*const core.SP_DEVINFO_DATA, iface_guid: ?*const abi.Guid, member_idx: u32, data: ?*core.SP_DEVICE_INTERFACE_DATA) callconv(win_cc) i32 {
    return core.setupDiEnumDeviceInterfaces(h, dev_info, iface_guid, member_idx, data);
}

pub export fn SetupDiGetDeviceInterfaceDetailA(_: usize, iface_data: ?*const core.SP_DEVICE_INTERFACE_DATA, detail_data: ?[*]u8, detail_size: u32, req_size: ?*u32, dev_info: ?*core.SP_DEVINFO_DATA) callconv(win_cc) i32 {
    return core.setupDiGetDeviceInterfaceDetail(iface_data, false, detail_data, detail_size, req_size, dev_info);
}

pub export fn SetupDiGetDeviceInterfaceDetailW(_: usize, iface_data: ?*const core.SP_DEVICE_INTERFACE_DATA, detail_data: ?[*]u8, detail_size: u32, req_size: ?*u32, dev_info: ?*core.SP_DEVINFO_DATA) callconv(win_cc) i32 {
    return core.setupDiGetDeviceInterfaceDetail(iface_data, true, detail_data, detail_size, req_size, dev_info);
}

pub export fn SetupDiGetDeviceRegistryPropertyA(_: usize, dev_info: ?*const core.SP_DEVINFO_DATA, prop: u32, reg_type: ?*u32, buf: ?[*]u8, buf_size: u32, req_size: ?*u32) callconv(win_cc) i32 {
    return core.setupDiGetDeviceRegistryProperty(dev_info, prop, false, reg_type, buf, buf_size, req_size);
}

pub export fn SetupDiGetDeviceRegistryPropertyW(_: usize, dev_info: ?*const core.SP_DEVINFO_DATA, prop: u32, reg_type: ?*u32, buf: ?[*]u8, buf_size: u32, req_size: ?*u32) callconv(win_cc) i32 {
    return core.setupDiGetDeviceRegistryProperty(dev_info, prop, true, reg_type, buf, buf_size, req_size);
}

// ============================================================================
// INF File Parser API
// ============================================================================

pub export fn SetupOpenInfFileA(filename: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, err_line: ?*u32) callconv(win_cc) usize {
    if (err_line) |e| e.* = 0;
    return core.setupOpenInfFileSlice(core.sliceFromZ(filename));
}

pub export fn SetupOpenInfFileW(filename: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, err_line: ?*u32) callconv(win_cc) usize {
    if (err_line) |e| e.* = 0;
    var abuf: [260]u8 = undefined;
    return core.setupOpenInfFileSlice(core.wToAsciiSlice(core.sliceFromZW(filename), &abuf));
}

pub export fn SetupCloseInfFile(hinf: usize) callconv(win_cc) void {
    core.setupCloseInfFile(hinf);
}

pub export fn SetupGetLineCountA(hinf: usize, section: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.setupGetLineCountSlice(hinf, core.sliceFromZ(section));
}

pub export fn SetupGetLineCountW(hinf: usize, section: ?[*:0]const u16) callconv(win_cc) i32 {
    var abuf: [64]u8 = undefined;
    return core.setupGetLineCountSlice(hinf, core.wToAsciiSlice(core.sliceFromZW(section), &abuf));
}

pub export fn SetupFindFirstLineA(hinf: usize, section: ?[*:0]const u8, key: ?[*:0]const u8, ctx: ?*core.INFCONTEXT) callconv(win_cc) i32 {
    const k: ?[]const u8 = if (key != null) core.sliceFromZ(key) else null;
    return core.setupFindFirstLineSlice(hinf, core.sliceFromZ(section), k, ctx);
}

pub export fn SetupFindFirstLineW(hinf: usize, section: ?[*:0]const u16, key: ?[*:0]const u16, ctx: ?*core.INFCONTEXT) callconv(win_cc) i32 {
    var sbuf: [64]u8 = undefined;
    var kbuf: [64]u8 = undefined;
    const k: ?[]const u8 = if (key != null) core.wToAsciiSlice(core.sliceFromZW(key), &kbuf) else null;
    return core.setupFindFirstLineSlice(hinf, core.wToAsciiSlice(core.sliceFromZW(section), &sbuf), k, ctx);
}

pub export fn SetupFindNextLine(in_ctx: ?*const core.INFCONTEXT, out_ctx: ?*core.INFCONTEXT) callconv(win_cc) i32 {
    return core.setupFindNextLine(in_ctx, out_ctx);
}

pub export fn SetupGetStringFieldA(ctx: ?*const core.INFCONTEXT, field_idx: u32, buf: ?[*]u8, buf_size: u32, req_size: ?*u32) callconv(win_cc) i32 {
    var tmp: [260]u8 = undefined;
    const n = core.setupGetStringFieldSlice(ctx, field_idx, &tmp) orelse return 0;
    if (req_size) |rs| rs.* = @intCast(n + 1);
    if (buf) |b| {
        if (buf_size < n + 1) return 0;
        _ = core.copyStrA(b, buf_size, tmp[0..n]);
    }
    return 1;
}

pub export fn SetupGetStringFieldW(ctx: ?*const core.INFCONTEXT, field_idx: u32, buf: ?[*]u16, buf_size: u32, req_size: ?*u32) callconv(win_cc) i32 {
    var tmp: [260]u8 = undefined;
    const n = core.setupGetStringFieldSlice(ctx, field_idx, &tmp) orelse return 0;
    if (req_size) |rs| rs.* = @intCast(n + 1);
    if (buf) |b| {
        if (buf_size < n + 1) return 0;
        _ = core.copyAsciiToW(b, buf_size, tmp[0..n]);
    }
    return 1;
}

pub export fn SetupGetIntField(ctx: ?*const core.INFCONTEXT, field_idx: u32, out_val: ?*i32) callconv(win_cc) i32 {
    return core.setupGetIntField(ctx, field_idx, out_val);
}

pub export fn SetupCopyOEMInfA(src: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: u32, dst_name: ?[*]u8, dst_size: u32, req_size: ?*u32, _: ?*?[*:0]u8) callconv(win_cc) i32 {
    if (src == null) return 0;
    const oem = "C:\\Windows\\inf\\oem0.inf";
    if (req_size) |rs| rs.* = @intCast(oem.len + 1);
    if (dst_name) |d| {
        if (dst_size < oem.len + 1) return 0;
        _ = core.copyStrA(d, dst_size, oem);
    }
    return 1;
}

pub export fn SetupCopyOEMInfW(src: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: u32, dst_name: ?[*]u16, dst_size: u32, req_size: ?*u32, _: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (src == null) return 0;
    const oem = "C:\\Windows\\inf\\oem0.inf";
    if (req_size) |rs| rs.* = @intCast(oem.len + 1);
    if (dst_name) |d| {
        if (dst_size < oem.len + 1) return 0;
        _ = core.copyAsciiToW(d, dst_size, oem);
    }
    return 1;
}

// File Queues & String Tables
pub export fn SetupOpenFileQueue() callconv(win_cc) usize {
    return 0x5F01;
}

pub export fn SetupCloseFileQueue(h: usize) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn SetupQueueCopyA(h: usize, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn SetupQueueCopyW(h: usize, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn SetupCommitFileQueueA(_: usize, h: usize, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn SetupCommitFileQueueW(_: usize, h: usize, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn SetupInitDefaultQueueCallback(_: usize) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x5F10);
}

pub export fn SetupTermDefaultQueueCallback(_: ?*anyopaque) callconv(win_cc) void {}

// CfgMgr32 exports also hosted in setupapi.dll
pub export fn CM_Locate_DevNodeA(p_devinst: ?*u32, dev_id: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    return core.cmLocateDevNode(p_devinst, core.sliceFromZ(dev_id));
}

pub export fn CM_Locate_DevNodeW(p_devinst: ?*u32, dev_id: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    var abuf: [260]u8 = undefined;
    return core.cmLocateDevNode(p_devinst, core.wToAsciiSlice(core.sliceFromZW(dev_id), &abuf));
}

pub export fn CM_Get_Device_ID_List_SizeA(p_len: ?*u32, _: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    return core.cmGetDeviceIdListSize(p_len);
}

pub export fn CM_Get_Device_ID_List_SizeW(p_len: ?*u32, _: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    return core.cmGetDeviceIdListSize(p_len);
}

pub export fn CM_Get_Device_ID_ListA(_: ?[*:0]const u8, buf: ?[*]u8, buf_len: u32, _: u32) callconv(win_cc) u32 {
    return core.cmGetDeviceIdListA(buf, buf_len);
}

pub export fn CM_Get_Device_ID_ListW(_: ?[*:0]const u16, buf: ?[*]u16, buf_len: u32, _: u32) callconv(win_cc) u32 {
    return core.cmGetDeviceIdListW(buf, buf_len);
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
    if (p_status) |s| s.* = 0x0000000A; // DN_DRIVER_LOADED | DN_STARTED
    if (p_problem) |p| p.* = 0;
    return 0;
}

test "Vodka PE setupapi device enumeration, properties, INF, and CM_ tree" {
    const h = SetupDiGetClassDevsA(null, null, 0, 0x04);
    try std.testing.expect(h != 0);
    var di = core.SP_DEVINFO_DATA{ .cbSize = @sizeOf(core.SP_DEVINFO_DATA), .ClassGuid = undefined, .DevInst = 0, .Reserved = 0 };
    try std.testing.expectEqual(@as(i32, 1), SetupDiEnumDeviceInfo(h, 1, &di));
    var desc: [128]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 1), SetupDiGetDeviceRegistryPropertyA(h, &di, 0, null, &desc, 128, null));
    try std.testing.expectEqualStrings("Vodka Virtual Display Adapter", std.mem.sliceTo(&desc, 0));
    try std.testing.expectEqual(@as(i32, 1), SetupDiDestroyDeviceInfoList(h));

    const hinf = SetupOpenInfFileA("vodka.inf", null, 2, null);
    var ctx: core.INFCONTEXT = undefined;
    try std.testing.expectEqual(@as(i32, 1), SetupFindFirstLineA(hinf, "Version", "Class", &ctx));
    var val: [64]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 1), SetupGetStringFieldA(&ctx, 1, &val, 64, null));
    try std.testing.expectEqualStrings("System", std.mem.sliceTo(&val, 0));
    SetupCloseInfFile(hinf);
}
