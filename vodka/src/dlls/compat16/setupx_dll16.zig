// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE setupx.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit SetupX Installer Engine: Logical Disk Descriptors (LDD),
// Virtual String Manager (VSM), Virtual Copy (VCP), and INF helpers.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

const MAX_VSM = 32;
const VsmEntry = struct {
    in_use: bool = false,
    id: u16 = 0,
    len: u8 = 0,
    text: [96]u8 = @splat(0),
};

var g_vsm: [MAX_VSM]VsmEntry = @splat(.{});
var g_next_inf = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn IpOpen16(_: ?[*:0]const u8, out_hinf: ?*u16) callconv(win_cc) u16 {
    if (out_hinf) |h| h.* = @truncate(g_next_inf.fetchAdd(1, .monotonic));
    return 0; // OK
}

pub export fn IpClose16(_: u16) callconv(win_cc) u16 {
    return 0;
}

pub export fn CtlSetLdd16(_: ?*const anyopaque) callconv(win_cc) u16 {
    return 0;
}

pub export fn CtlGetLdd16(_: ?*anyopaque) callconv(win_cc) u16 {
    return 0;
}

pub export fn CtlFindLdd16(_: ?*anyopaque) callconv(win_cc) u16 {
    return 0;
}

pub export fn CtlAddLdd16(_: ?*anyopaque) callconv(win_cc) u16 {
    return 0;
}

pub export fn CtlDelLdd16(_: u16) callconv(win_cc) u16 {
    return 0;
}

pub export fn CtlGetLddPath16(ldid: u16, buf: ?[*]u8) callconv(win_cc) u16 {
    const dst = buf orelse return 1;
    const path: []const u8 = switch (ldid) {
        10 => "C:\\WINDOWS", // LDID_WIN
        11 => "C:\\WINDOWS\\SYSTEM", // LDID_SYS
        30 => "C:\\", // LDID_BOOT
        else => "C:\\WINDOWS\\TEMP",
    };
    _ = core.copyCString(dst[0..128], path);
    return 0;
}

pub export fn VcpOpen16(_: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn VcpClose16(_: u16, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return 0;
}

pub export fn VcpQueueCopy16(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u16, _: u16, _: ?*const anyopaque, _: u16, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn VcpQueueDelete16(_: ?[*:0]const u8, _: ?[*:0]const u8, _: u16, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn VcpQueueRename16(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u16, _: u16, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn vcpDefCallbackProc16(_: ?*anyopaque, _: u16, _: u16, _: u32, _: u32) callconv(win_cc) u16 {
    return 0;
}

pub export fn VcpEnumFiles(_: ?*const anyopaque, _: u32) callconv(win_cc) u32 {
    return 0;
}

pub export fn vsmStringAdd16(str: ?[*:0]const u8) callconv(win_cc) u16 {
    const s = core.cStrSlice(str);
    for (&g_vsm, 0..) |*e, i| {
        if (!e.in_use) {
            e.in_use = true;
            e.id = @intCast(i + 1);
            e.len = @intCast(core.copyCString(&e.text, s));
            return e.id;
        }
    }
    return 0;
}

pub export fn vsmStringDelete16(id: u16) callconv(win_cc) u16 {
    if (id == 0 or id > MAX_VSM) return 1;
    g_vsm[id - 1].in_use = false;
    return 0;
}

pub export fn vsmGetStringName16(id: u16, buf: ?[*]u8, max_len: u16) callconv(win_cc) u16 {
    if (id == 0 or id > MAX_VSM or !g_vsm[id - 1].in_use) return 0;
    const dst = buf orelse return 0;
    const e = &g_vsm[id - 1];
    return core.copyCString(dst[0..max_len], e.text[0..e.len]);
}

pub export fn vsmGetStringRawName16(id: u16) callconv(win_cc) u32 {
    if (id == 0 or id > MAX_VSM or !g_vsm[id - 1].in_use) return 0;
    return core.mapLS(&g_vsm[id - 1].text[0]);
}

pub export fn GenInstall16(_: u16, _: ?[*:0]const u8, _: u16) callconv(win_cc) u16 {
    return 0;
}

pub export fn SURegOpenKey(_: u16, _: ?[*:0]const u8, out_hkey: ?*u32) callconv(win_cc) u32 {
    if (out_hkey) |h| h.* = 1;
    return core.ERROR_SUCCESS;
}

pub export fn SURegQueryValueEx(_: u32, _: ?[*:0]const u8, _: ?*u32, _: ?*u32, _: ?[*]u8, _: ?*u32) callconv(win_cc) u32 {
    return core.ERROR_FILE_NOT_FOUND;
}

pub export fn TPWriteProfileString16(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) u16 {
    return 1;
}

pub export fn suErrorToIds16(_: u16, _: u16) callconv(win_cc) u32 {
    return 0;
}

test "setupx_dll16 LDD paths and VSM string table" {
    var path: [64]u8 = undefined;
    try std.testing.expectEqual(@as(u16, 0), CtlGetLddPath16(11, &path));
    try std.testing.expectEqualStrings("C:\\WINDOWS\\SYSTEM", std.mem.sliceTo(&path, 0));

    const id = vsmStringAdd16("VodkaInstaller");
    try std.testing.expect(id != 0);
    var out: [32]u8 = undefined;
    const n = vsmGetStringName16(id, &out, 32);
    try std.testing.expectEqualStrings("VodkaInstaller", out[0..n]);
    try std.testing.expectEqual(@as(u16, 0), vsmStringDelete16(id));
}
