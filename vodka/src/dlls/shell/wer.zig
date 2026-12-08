// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wer.dll (Windows Error Reporting).
// From-scratch WerReportCreate/AddFile/AddDump/SetParameter/SetUIOption/Submit/CloseHandle,
// WerRegisterRuntimeExceptionModule, WerRegisterMemoryBlock, and exclusion APIs
// backed by shell_core.zig.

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

pub export fn WerReportCreate(event_type: ?[*:0]const u16, _: u32, _: ?*const anyopaque, ph_report: ?*usize) callconv(win_cc) i32 {
    return core.werReportCreate(event_type, ph_report);
}

pub export fn WerReportAddFile(h_report: usize, path: ?[*:0]const u16, _: u32, _: u32) callconv(win_cc) i32 {
    return core.werReportAddFile(h_report, path);
}

pub export fn WerReportAddDump(h_report: usize, _: usize, _: usize, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return if (h_report != 0) abi.S_OK else abi.E_HANDLE;
}

pub export fn WerReportSetParameter(h_report: usize, _: u32, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return if (h_report != 0) abi.S_OK else abi.E_HANDLE;
}

pub export fn WerReportSetUIOption(h_report: usize, _: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return if (h_report != 0) abi.S_OK else abi.E_HANDLE;
}

pub export fn WerReportSubmit(h_report: usize, _: u32, _: u32, p_submit_result: ?*u32) callconv(win_cc) i32 {
    return core.werReportSubmit(h_report, p_submit_result);
}

pub export fn WerReportCloseHandle(h_report: usize) callconv(win_cc) i32 {
    return core.werReportCloseHandle(h_report);
}

pub export fn WerRegisterRuntimeExceptionModule(module_path: ?[*:0]const u16, _: ?*const anyopaque) callconv(win_cc) i32 {
    return if (module_path != null) abi.S_OK else abi.E_INVALIDARG;
}

pub export fn WerUnregisterRuntimeExceptionModule(module_path: ?[*:0]const u16, _: ?*const anyopaque) callconv(win_cc) i32 {
    return if (module_path != null) abi.S_OK else abi.E_INVALIDARG;
}

pub export fn WerRegisterMemoryBlock(addr: ?*const anyopaque, size: u32) callconv(win_cc) i32 {
    return core.werRegisterMemoryBlock(addr, size);
}

pub export fn WerUnregisterMemoryBlock(addr: ?*const anyopaque) callconv(win_cc) i32 {
    return core.werUnregisterMemoryBlock(addr);
}

pub export fn WerAddExcludedApplication(exe_name: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
    return if (exe_name != null) abi.S_OK else abi.E_INVALIDARG;
}

pub export fn WerRemoveExcludedApplication(exe_name: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
    return if (exe_name != null) abi.S_OK else abi.E_INVALIDARG;
}

test "Vodka PE wer report lifecycle and memory block registration" {
    var h: usize = 0;
    const et = std.unicode.utf8ToUtf16LeStringLiteral("AppCrash");
    try std.testing.expectEqual(abi.S_OK, WerReportCreate(et, 1, null, &h));
    try std.testing.expectEqual(abi.S_OK, WerReportAddFile(h, et, 1, 0));
    var res: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, WerReportSubmit(h, 4, 0, &res));
    try std.testing.expectEqual(abi.S_OK, WerReportCloseHandle(h));
    var block: [16]u8 = @splat(0);
    try std.testing.expectEqual(abi.S_OK, WerRegisterMemoryBlock(&block, 16));
    try std.testing.expectEqual(abi.S_OK, WerUnregisterMemoryBlock(&block));
}
