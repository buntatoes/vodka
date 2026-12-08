// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE shcore.dll (x86_64, i386, aarch64).
// From-scratch Shell Scaling / DPI Awareness, Streams, CommandLineToArgvW,
// AppUserModelID, and SH Registry helpers backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const com_base = common.com_base;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return abi.S_OK;
}

pub export fn GetDpiForMonitor(hmonitor: usize, dpi_type: u32, dpi_x: ?*u32, dpi_y: ?*u32) callconv(win_cc) i32 {
    return core.getDpiForMonitor(hmonitor, dpi_type, dpi_x, dpi_y);
}

pub export fn SetProcessDpiAwareness(value: u32) callconv(win_cc) i32 {
    return core.setProcessDpiAwareness(value);
}

pub export fn GetProcessDpiAwareness(hprocess: usize, out_val: ?*u32) callconv(win_cc) i32 {
    return core.getProcessDpiAwareness(hprocess, out_val);
}

pub export fn GetProcessDpiAwarenessInternal(hprocess: usize, out_val: ?*u32) callconv(win_cc) i32 {
    return if (core.getProcessDpiAwareness(hprocess, out_val) == abi.S_OK) 1 else 0;
}

pub export fn GetScaleFactorForMonitor(hmonitor: usize, p_scale: ?*u32) callconv(win_cc) i32 {
    return core.getScaleFactorForMonitor(hmonitor, p_scale);
}

pub export fn GetScaleFactorForDevice(_: u32) callconv(win_cc) u32 {
    var scale: u32 = 100;
    _ = core.getScaleFactorForMonitor(0, &scale);
    return scale;
}

pub export fn CommandLineToArgvW(cmd_line: ?[*:0]const u16, p_num_args: ?*i32) callconv(win_cc) ?[*]?[*:0]u16 {
    return core.commandLineToArgvW(cmd_line, p_num_args);
}

pub export fn SetCurrentProcessExplicitAppUserModelID(app_id: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.setCurrentProcessExplicitAppUserModelID(app_id);
}

pub export fn GetCurrentProcessExplicitAppUserModelID(out_id: ?*?[*:0]u16) callconv(win_cc) i32 {
    return core.getCurrentProcessExplicitAppUserModelID(out_id);
}

pub export fn SHCreateMemStream(p_init: ?[*]const u8, cb_init: u32) callconv(win_cc) ?*anyopaque {
    return core.shCreateMemStream(p_init, cb_init);
}

pub export fn SHGetValueA(hkey: usize, subkey: ?[*:0]const u8, valname: ?[*:0]const u8, pdw_type: ?*u32, pv_data: ?[*]u8, pcb_data: ?*u32) callconv(win_cc) u32 {
    return core.shGetValueRaw(hkey, core.sliceFromZ(subkey), core.sliceFromZ(valname), pdw_type, pv_data, pcb_data);
}

pub export fn SHGetValueW(hkey: usize, subkey: ?[*:0]const u16, valname: ?[*:0]const u16, pdw_type: ?*u32, pv_data: ?[*]u8, pcb_data: ?*u32) callconv(win_cc) u32 {
    var sk: [128]u8 = undefined;
    var vn: [64]u8 = undefined;
    return core.shGetValueRaw(hkey, core.wToAsciiSlice(core.sliceFromZW(subkey), &sk), core.wToAsciiSlice(core.sliceFromZW(valname), &vn), pdw_type, pv_data, pcb_data);
}

pub export fn SHSetValueA(hkey: usize, subkey: ?[*:0]const u8, valname: ?[*:0]const u8, dw_type: u32, pv_data: ?[*]const u8, cb_data: u32) callconv(win_cc) u32 {
    return core.shSetValueRaw(hkey, core.sliceFromZ(subkey), core.sliceFromZ(valname), dw_type, pv_data, cb_data);
}

pub export fn SHSetValueW(hkey: usize, subkey: ?[*:0]const u16, valname: ?[*:0]const u16, dw_type: u32, pv_data: ?[*]const u8, cb_data: u32) callconv(win_cc) u32 {
    var sk: [128]u8 = undefined;
    var vn: [64]u8 = undefined;
    return core.shSetValueRaw(hkey, core.wToAsciiSlice(core.sliceFromZW(subkey), &sk), core.wToAsciiSlice(core.sliceFromZW(valname), &vn), dw_type, pv_data, cb_data);
}

pub export fn SHDeleteKeyA(hkey: usize, subkey: ?[*:0]const u8) callconv(win_cc) u32 {
    return core.shDeleteKeyRaw(hkey, core.sliceFromZ(subkey));
}

pub export fn SHDeleteKeyW(hkey: usize, subkey: ?[*:0]const u16) callconv(win_cc) u32 {
    var sk: [128]u8 = undefined;
    return core.shDeleteKeyRaw(hkey, core.wToAsciiSlice(core.sliceFromZW(subkey), &sk));
}

pub export fn SHDeleteValueA(hkey: usize, subkey: ?[*:0]const u8, valname: ?[*:0]const u8) callconv(win_cc) u32 {
    return core.shDeleteValueRaw(hkey, core.sliceFromZ(subkey), core.sliceFromZ(valname));
}

pub export fn SHDeleteValueW(hkey: usize, subkey: ?[*:0]const u16, valname: ?[*:0]const u16) callconv(win_cc) u32 {
    var sk: [128]u8 = undefined;
    var vn: [64]u8 = undefined;
    return core.shDeleteValueRaw(hkey, core.wToAsciiSlice(core.sliceFromZW(subkey), &sk), core.wToAsciiSlice(core.sliceFromZW(valname), &vn));
}

pub export fn SHAnsiToUnicode(src: ?[*:0]const u8, dst: ?[*]u16, cch_dst: i32) callconv(win_cc) i32 {
    const d = dst orelse return 0;
    if (cch_dst <= 0) return 0;
    return @intCast(core.copyAsciiToW(d, @intCast(cch_dst), core.sliceFromZ(src)) + 1);
}

pub export fn SHUnicodeToAnsi(src: ?[*:0]const u16, dst: ?[*]u8, cch_dst: i32) callconv(win_cc) i32 {
    const d = dst orelse return 0;
    if (cch_dst <= 0) return 0;
    return @intCast(utf16.utf16ToAsciiBuf(core.sliceFromZW(src), d[0..@intCast(cch_dst)]) + 1);
}

pub export fn SHAnsiToAnsi(src: ?[*:0]const u8, dst: ?[*]u8, cch_dst: i32) callconv(win_cc) i32 {
    const d = dst orelse return 0;
    if (cch_dst <= 0) return 0;
    return @intCast(core.copyStrA(d, @intCast(cch_dst), core.sliceFromZ(src)) + 1);
}

pub export fn SHUnicodeToUnicode(src: ?[*:0]const u16, dst: ?[*]u16, cch_dst: i32) callconv(win_cc) i32 {
    const d = dst orelse return 0;
    if (cch_dst <= 0) return 0;
    return @intCast(core.copyStrW(d, @intCast(cch_dst), core.sliceFromZW(src)) + 1);
}

pub export fn IStream_Read(pstm: ?*anyopaque, pv: ?[*]u8, cb: u32) callconv(win_cc) i32 {
    const stm = pstm orelse return abi.E_INVALIDARG;
    const obj: *const com_base.ComObject = @ptrCast(@alignCast(stm));
    const vtbl: *const core.IStreamVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var read: u32 = 0;
    const hr = vtbl.Read(stm, pv, cb, &read);
    return if (hr >= 0 and read == cb) abi.S_OK else abi.E_FAIL;
}

pub export fn IStream_Write(pstm: ?*anyopaque, pv: ?[*]const u8, cb: u32) callconv(win_cc) i32 {
    const stm = pstm orelse return abi.E_INVALIDARG;
    const obj: *const com_base.ComObject = @ptrCast(@alignCast(stm));
    const vtbl: *const core.IStreamVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var written: u32 = 0;
    const hr = vtbl.Write(stm, pv, cb, &written);
    return if (hr >= 0 and written == cb) abi.S_OK else abi.E_FAIL;
}

pub export fn IStream_Reset(pstm: ?*anyopaque) callconv(win_cc) i32 {
    const stm = pstm orelse return abi.E_INVALIDARG;
    const obj: *const com_base.ComObject = @ptrCast(@alignCast(stm));
    const vtbl: *const core.IStreamVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    return vtbl.Seek(stm, 0, 0, null);
}

pub export fn IStream_Size(pstm: ?*anyopaque, pui: ?*u64) callconv(win_cc) i32 {
    const stm = pstm orelse return abi.E_INVALIDARG;
    const out = pui orelse return abi.E_INVALIDARG;
    const obj: *const com_base.ComObject = @ptrCast(@alignCast(stm));
    const vtbl: *const core.IStreamVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var st: core.STATSTG = .{};
    const hr = vtbl.Stat(stm, &st, 1);
    if (hr >= 0) out.* = st.cbSize;
    return hr;
}

pub export fn IUnknown_AtomicRelease(ppunk: ?*?*anyopaque) callconv(win_cc) void {
    const pp = ppunk orelse return;
    if (pp.*) |unk| {
        pp.* = null;
        const obj: *const com_base.ComObject = @ptrCast(@alignCast(unk));
        const vtbl: *const com_base.IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        _ = vtbl.Release(unk);
    }
}

pub export fn IUnknown_Set(ppunk: ?*?*anyopaque, punk: ?*anyopaque) callconv(win_cc) void {
    const pp = ppunk orelse return;
    if (punk) |u| {
        const obj: *const com_base.ComObject = @ptrCast(@alignCast(u));
        const vtbl: *const com_base.IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        _ = vtbl.AddRef(u);
    }
    if (pp.*) |old| {
        const obj: *const com_base.ComObject = @ptrCast(@alignCast(old));
        const vtbl: *const com_base.IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        _ = vtbl.Release(old);
    }
    pp.* = punk;
}

test "Vodka PE shcore DPI awareness and scale factor" {
    try std.testing.expectEqual(abi.S_OK, SetProcessDpiAwareness(2));
    var val: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, GetProcessDpiAwareness(0, &val));
    try std.testing.expectEqual(@as(u32, 2), val);
    var dx: u32 = 0;
    var dy: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, GetDpiForMonitor(1, 0, &dx, &dy));
    try std.testing.expectEqual(@as(u32, 96), dx);
    var scale: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, GetScaleFactorForMonitor(1, &scale));
    try std.testing.expectEqual(@as(u32, 100), scale);
}
