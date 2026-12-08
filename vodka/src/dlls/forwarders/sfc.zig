// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE sfc.dll — Windows File Protection (WFP) & System Restore hooks.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const ProtectedFileData = extern struct {
    file_name: [260]u16,
    file_number: u32,
};

pub const RestorePointInfoA = extern struct {
    dw_event_type: u32,
    dw_restore_pt_type: u32,
    ll_sequence_number: i64,
    sz_description: [64]u8,
};

pub const RestorePointInfoW = extern struct {
    dw_event_type: u32,
    dw_restore_pt_type: u32,
    ll_sequence_number: i64,
    sz_description: [256]u16,
};

pub const StateMgrStatus = extern struct {
    n_status: u32,
    ll_sequence_number: i64,
};

const g_protected_files = [_][]const u8{
    "C:\\Windows\\System32\\ntdll.dll",
    "C:\\Windows\\System32\\kernel32.dll",
    "C:\\Windows\\System32\\kernelbase.dll",
    "C:\\Windows\\System32\\user32.dll",
    "C:\\Windows\\System32\\gdi32.dll",
    "C:\\Windows\\System32\\advapi32.dll",
    "C:\\Windows\\System32\\shell32.dll",
    "C:\\Windows\\System32\\ws2_32.dll",
};

const g_protected_keys = [_][]const u8{
    "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion",
    "SYSTEM\\CurrentControlSet\\Control\\Session Manager",
    "SYSTEM\\CurrentControlSet\\Services\\Tcpip",
};

var g_excepted_mask: u32 = 0;
var g_next_seq: i64 = 1;

fn findProtectedFileIndex(path_w: []const u16) ?usize {
    for (g_protected_files, 0..) |pf, idx| {
        if (utf16.eqlUtf16IgnoreCaseAscii(path_w, pf)) return idx;
    }
    return null;
}

pub export fn SfcIsFileProtected(_: usize, prot_file_name: ?[*:0]const u16) callconv(abi.win_cc) abi.DllBool {
    const p = prot_file_name orelse return abi.dllFalse();
    const slice = p[0..utf16.lenW(p)];
    if (findProtectedFileIndex(slice)) |idx| {
        if ((g_excepted_mask & (@as(u32, 1) << @intCast(idx))) != 0) return abi.dllFalse();
        return abi.dllTrue();
    }
    return abi.dllFalse();
}

pub export fn SfcIsKeyProtected(
    key_handle: usize,
    sub_key_name: ?[*:0]const u16,
    _: u32,
) callconv(abi.win_cc) abi.DllBool {
    if (key_handle == 0) return abi.dllFalse();
    const sub = sub_key_name orelse return abi.dllFalse();
    const slice = sub[0..utf16.lenW(sub)];
    for (g_protected_keys) |pk| {
        if (utf16.eqlUtf16IgnoreCaseAscii(slice, pk)) return abi.dllTrue();
    }
    return abi.dllFalse();
}

pub export fn SfcGetNextProtectedFile(
    _: usize,
    prot_file_data: ?*ProtectedFileData,
) callconv(abi.win_cc) abi.DllBool {
    const out = prot_file_data orelse return abi.dllFalse();
    const idx: usize = out.file_number;
    if (idx >= g_protected_files.len) return abi.dllFalse();
    const path = g_protected_files[idx];
    for (path, 0..) |c, i| out.file_name[i] = c;
    out.file_name[path.len] = 0;
    out.file_number = @intCast(idx + 1);
    return abi.dllTrue();
}

pub export fn SfcFileException(
    _: usize,
    file_name: ?[*:0]const u16,
    expected_change_type: u32,
) callconv(abi.win_cc) u32 {
    const p = file_name orelse return abi.ERROR_INVALID_PARAMETER;
    if (expected_change_type == 0) return abi.ERROR_INVALID_PARAMETER;
    const slice = p[0..utf16.lenW(p)];
    if (findProtectedFileIndex(slice)) |idx| {
        g_excepted_mask |= (@as(u32, 1) << @intCast(idx));
        return abi.ERROR_SUCCESS;
    }
    return abi.ERROR_FILE_NOT_FOUND;
}

pub export fn SRSetRestorePointA(
    p_restore_pt_spec: ?*const RestorePointInfoA,
    p_smgr_status: ?*StateMgrStatus,
) callconv(abi.win_cc) abi.DllBool {
    const spec = p_restore_pt_spec orelse return abi.dllFalse();
    const st = p_smgr_status orelse return abi.dllFalse();
    const seq = if (spec.ll_sequence_number != 0) spec.ll_sequence_number else blk: {
        const next = g_next_seq;
        g_next_seq += 1;
        break :blk next;
    };
    st.* = .{ .n_status = abi.ERROR_SUCCESS, .ll_sequence_number = seq };
    return abi.dllTrue();
}

pub export fn SRSetRestorePointW(
    p_restore_pt_spec: ?*const RestorePointInfoW,
    p_smgr_status: ?*StateMgrStatus,
) callconv(abi.win_cc) abi.DllBool {
    const spec = p_restore_pt_spec orelse return abi.dllFalse();
    const st = p_smgr_status orelse return abi.dllFalse();
    const seq = if (spec.ll_sequence_number != 0) spec.ll_sequence_number else blk: {
        const next = g_next_seq;
        g_next_seq += 1;
        break :blk next;
    };
    st.* = .{ .n_status = abi.ERROR_SUCCESS, .ll_sequence_number = seq };
    return abi.dllTrue();
}

test "sfc protected file detection, enumeration, exception, and restore point" {
    g_excepted_mask = 0;

    var wpath: [64]u16 = @splat(0);
    _ = utf16.asciiToUtf16Buf("C:\\Windows\\System32\\kernel32.dll", &wpath);
    try std.testing.expectEqual(abi.dllTrue(), SfcIsFileProtected(0, @ptrCast(&wpath)));

    try std.testing.expectEqual(abi.ERROR_SUCCESS, SfcFileException(0, @ptrCast(&wpath), 1));
    try std.testing.expectEqual(abi.dllFalse(), SfcIsFileProtected(0, @ptrCast(&wpath)));
    g_excepted_mask = 0;

    var wkey: [64]u16 = @splat(0);
    _ = utf16.asciiToUtf16Buf("SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion", &wkey);
    try std.testing.expectEqual(abi.dllTrue(), SfcIsKeyProtected(0x80000002, @ptrCast(&wkey), 0));

    var pfd = std.mem.zeroes(ProtectedFileData);
    var count: u32 = 0;
    while (SfcGetNextProtectedFile(0, &pfd) == abi.dllTrue()) {
        count += 1;
    }
    try std.testing.expectEqual(@as(u32, g_protected_files.len), count);

    var rpi = std.mem.zeroes(RestorePointInfoA);
    rpi.dw_event_type = 100;
    var st = std.mem.zeroes(StateMgrStatus);
    try std.testing.expectEqual(abi.dllTrue(), SRSetRestorePointA(&rpi, &st));
    try std.testing.expect(st.ll_sequence_number > 0);
}
