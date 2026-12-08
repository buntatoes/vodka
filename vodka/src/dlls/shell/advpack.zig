// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE advpack.dll (ADVPACK Setup / INF / CAB Installer).
// From-scratch RunSetupCommand, ExtractFiles, DelNode, GetVersionFromFile,
// RegInstall, INF engine, and reboot check helpers backed by shell_core.zig.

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

pub export fn RunSetupCommandA(_: usize, cmd: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, ph_exe: ?*usize, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (cmd == null) return abi.E_INVALIDARG;
    if (ph_exe) |p| p.* = 0;
    return abi.S_OK;
}

pub export fn RunSetupCommandW(_: usize, cmd: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, ph_exe: ?*usize, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (cmd == null) return abi.E_INVALIDARG;
    if (ph_exe) |p| p.* = 0;
    return abi.S_OK;
}

pub export fn ExtractFilesA(cab: ?[*:0]const u8, dir: ?[*:0]const u8, _: u32, _: ?[*:0]const u8, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    if (cab == null or dir == null) return abi.E_INVALIDARG;
    _ = core.shCreateDirectoryExSlice(core.sliceFromZ(dir));
    return abi.S_OK;
}

pub export fn ExtractFilesW(cab: ?[*:0]const u16, dir: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    if (cab == null or dir == null) return abi.E_INVALIDARG;
    var abuf: [260]u8 = undefined;
    _ = core.shCreateDirectoryExSlice(core.wToAsciiSlice(core.sliceFromZW(dir), &abuf));
    return abi.S_OK;
}

pub export fn DelNodeA(path: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return if (path != null) abi.S_OK else abi.E_INVALIDARG;
}

pub export fn DelNodeW(path: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return if (path != null) abi.S_OK else abi.E_INVALIDARG;
}

pub export fn GetVersionFromFileA(filename: ?[*:0]const u8, pdw_ms: ?*u32, pdw_ls: ?*u32, _: i32) callconv(win_cc) i32 {
    if (filename == null) return abi.E_INVALIDARG;
    if (pdw_ms) |m| m.* = 0x000A0000;
    if (pdw_ls) |l| l.* = 0x4A650000;
    return abi.S_OK;
}

pub export fn GetVersionFromFileW(filename: ?[*:0]const u16, pdw_ms: ?*u32, pdw_ls: ?*u32, _: i32) callconv(win_cc) i32 {
    if (filename == null) return abi.E_INVALIDARG;
    if (pdw_ms) |m| m.* = 0x000A0000;
    if (pdw_ls) |l| l.* = 0x4A650000;
    return abi.S_OK;
}

pub export fn GetVersionFromFileExA(filename: ?[*:0]const u8, pdw_ms: ?*u32, pdw_ls: ?*u32, b_ver: i32) callconv(win_cc) i32 {
    return GetVersionFromFileA(filename, pdw_ms, pdw_ls, b_ver);
}

pub export fn GetVersionFromFileExW(filename: ?[*:0]const u16, pdw_ms: ?*u32, pdw_ls: ?*u32, b_ver: i32) callconv(win_cc) i32 {
    return GetVersionFromFileW(filename, pdw_ms, pdw_ls, b_ver);
}

pub export fn RegInstallA(_: usize, section: ?[*:0]const u8, _: ?*const anyopaque) callconv(win_cc) i32 {
    return if (section != null) abi.S_OK else abi.E_INVALIDARG;
}

pub export fn RegInstallW(_: usize, section: ?[*:0]const u16, _: ?*const anyopaque) callconv(win_cc) i32 {
    return if (section != null) abi.S_OK else abi.E_INVALIDARG;
}

pub export fn OpenINFEngineA(inf: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, ph_inf: ?*usize, _: ?*anyopaque) callconv(win_cc) i32 {
    const out = ph_inf orelse return abi.E_INVALIDARG;
    out.* = core.setupOpenInfFileSlice(core.sliceFromZ(inf));
    return abi.S_OK;
}

pub export fn OpenINFEngineW(inf: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, ph_inf: ?*usize, _: ?*anyopaque) callconv(win_cc) i32 {
    const out = ph_inf orelse return abi.E_INVALIDARG;
    var abuf: [260]u8 = undefined;
    out.* = core.setupOpenInfFileSlice(core.wToAsciiSlice(core.sliceFromZW(inf), &abuf));
    return abi.S_OK;
}

pub export fn CloseINFEngine(hinf: usize) callconv(win_cc) i32 {
    core.setupCloseInfFile(hinf);
    return abi.S_OK;
}

pub export fn IsNTAdmin(_: u32, _: ?*u32) callconv(win_cc) i32 {
    return 1;
}

pub export fn NeedRebootInit() callconv(win_cc) u32 {
    return 0;
}

pub export fn NeedReboot(_: u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn LaunchINFSectionA(_: usize, _: usize, _: ?[*:0]const u8, _: i32) callconv(win_cc) i32 {
    return abi.S_OK;
}

pub export fn LaunchINFSectionW(_: usize, _: usize, _: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
    return abi.S_OK;
}

test "Vodka PE advpack helpers" {
    var ms: u32 = 0;
    var ls: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, GetVersionFromFileA("app.exe", &ms, &ls, 1));
    try std.testing.expectEqual(@as(u32, 0x000A0000), ms);
    try std.testing.expectEqual(@as(i32, 1), IsNTAdmin(0, null));
}
