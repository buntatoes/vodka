// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE updspapi.dll (Update SetupAPI).
// From-scratch UpdSp* INF, file queue, and dynamic string wrappers backed by shell_core.zig.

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

pub export fn UpdSpOpenInfFileA(filename: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, err_line: ?*u32) callconv(win_cc) usize {
    if (err_line) |e| e.* = 0;
    return core.setupOpenInfFileSlice(core.sliceFromZ(filename));
}

pub export fn UpdSpOpenInfFileW(filename: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, err_line: ?*u32) callconv(win_cc) usize {
    if (err_line) |e| e.* = 0;
    var abuf: [260]u8 = undefined;
    return core.setupOpenInfFileSlice(core.wToAsciiSlice(core.sliceFromZW(filename), &abuf));
}

pub export fn UpdSpCloseInfFile(hinf: usize) callconv(win_cc) void {
    core.setupCloseInfFile(hinf);
}

pub export fn UpdSpFindFirstLineA(hinf: usize, sec: ?[*:0]const u8, key: ?[*:0]const u8, ctx: ?*core.INFCONTEXT) callconv(win_cc) i32 {
    const k: ?[]const u8 = if (key != null) core.sliceFromZ(key) else null;
    return core.setupFindFirstLineSlice(hinf, core.sliceFromZ(sec), k, ctx);
}

pub export fn UpdSpFindFirstLineW(hinf: usize, sec: ?[*:0]const u16, key: ?[*:0]const u16, ctx: ?*core.INFCONTEXT) callconv(win_cc) i32 {
    var sbuf: [64]u8 = undefined;
    var kbuf: [64]u8 = undefined;
    const k: ?[]const u8 = if (key != null) core.wToAsciiSlice(core.sliceFromZW(key), &kbuf) else null;
    return core.setupFindFirstLineSlice(hinf, core.wToAsciiSlice(core.sliceFromZW(sec), &sbuf), k, ctx);
}

pub export fn UpdSpFindNextLine(in_ctx: ?*const core.INFCONTEXT, out_ctx: ?*core.INFCONTEXT) callconv(win_cc) i32 {
    return core.setupFindNextLine(in_ctx, out_ctx);
}

pub export fn UpdSpGetStringFieldA(ctx: ?*const core.INFCONTEXT, idx: u32, buf: ?[*]u8, sz: u32, req: ?*u32) callconv(win_cc) i32 {
    var tmp: [260]u8 = undefined;
    const n = core.setupGetStringFieldSlice(ctx, idx, &tmp) orelse return 0;
    if (req) |r| r.* = @intCast(n + 1);
    if (buf) |b| {
        if (sz < n + 1) return 0;
        _ = core.copyStrA(b, sz, tmp[0..n]);
    }
    return 1;
}

pub export fn UpdSpGetStringFieldW(ctx: ?*const core.INFCONTEXT, idx: u32, buf: ?[*]u16, sz: u32, req: ?*u32) callconv(win_cc) i32 {
    var tmp: [260]u8 = undefined;
    const n = core.setupGetStringFieldSlice(ctx, idx, &tmp) orelse return 0;
    if (req) |r| r.* = @intCast(n + 1);
    if (buf) |b| {
        if (sz < n + 1) return 0;
        _ = core.copyAsciiToW(b, sz, tmp[0..n]);
    }
    return 1;
}

pub export fn UpdSpGetIntField(ctx: ?*const core.INFCONTEXT, idx: u32, out: ?*i32) callconv(win_cc) i32 {
    return core.setupGetIntField(ctx, idx, out);
}

pub export fn UpdSpGetLineCountA(hinf: usize, sec: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.setupGetLineCountSlice(hinf, core.sliceFromZ(sec));
}

pub export fn UpdSpGetLineCountW(hinf: usize, sec: ?[*:0]const u16) callconv(win_cc) i32 {
    var abuf: [64]u8 = undefined;
    return core.setupGetLineCountSlice(hinf, core.wToAsciiSlice(core.sliceFromZW(sec), &abuf));
}

pub export fn UpdSpOpenFileQueue() callconv(win_cc) usize {
    return 0x5F01;
}

pub export fn UpdSpCloseFileQueue(h: usize) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn UpdSpCommitFileQueueA(_: usize, h: usize, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn UpdSpCommitFileQueueW(_: usize, h: usize, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (h != 0) 1 else 0;
}

pub export fn UpdSpSetDynamicStringA(_: ?*anyopaque, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return 1;
}

pub export fn UpdSpInitDefaultQueueCallback(_: usize) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x5F10);
}

pub export fn UpdSpTermDefaultQueueCallback(_: ?*anyopaque) callconv(win_cc) void {}

test "Vodka PE updspapi INF wrapper" {
    const h = UpdSpOpenInfFileA("update.inf", null, 2, null);
    try std.testing.expect(UpdSpGetLineCountA(h, "Version") >= 1);
    UpdSpCloseInfFile(h);
}
