// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE wdscore.dll (Windows Deployment Services Core).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const MAX_PARTIAL_MSGS = 16;
const MAX_LOG_ENTRIES = 16;

const PartialMsg = struct {
    active: bool = false,
    severity: u32 = 0,
    text: [160]u8 = @splat(0),
};

const LogEntry = struct {
    severity: u32 = 0,
    tag: [32]u8 = @splat(0),
    msg: [160]u8 = @splat(0),
};

var g_partials: [MAX_PARTIAL_MSGS]PartialMsg = @splat(.{});
var g_log_ring: [MAX_LOG_ENTRIES]LogEntry = @splat(.{});
var g_log_count = std.atomic.Value(u32).init(0);

fn findPartial(ptr: ?*anyopaque) ?*PartialMsg {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_partials[0]);
    const end = base + @sizeOf(@TypeOf(g_partials));
    if (addr < base or addr >= end or (addr - base) % @sizeOf(PartialMsg) != 0) return null;
    const pm: *PartialMsg = @ptrCast(@alignCast(p));
    return if (pm.active) pm else null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn CurrentIP() callconv(abi.win_cc) ?*anyopaque {
    return @ptrFromInt(@returnAddress());
}

pub export fn ConstructPartialMsgVA(
    dwSeverity: u32,
    pszFormat: ?[*:0]const u8,
    _: ?*anyopaque,
) callconv(abi.win_cc) ?*anyopaque {
    for (&g_partials) |*pm| {
        if (!pm.active) {
            pm.* = .{ .active = true, .severity = dwSeverity };
            if (pszFormat) |fmt| {
                const len = @min(utf16.lenA(fmt), pm.text.len - 1);
                @memcpy(pm.text[0..len], fmt[0..len]);
                pm.text[len] = 0;
            }
            return pm;
        }
    }
    return null;
}

pub export fn ConstructPartialMsgVW(
    dwSeverity: u32,
    pszFormat: ?[*:0]const u16,
    _: ?*anyopaque,
) callconv(abi.win_cc) ?*anyopaque {
    for (&g_partials) |*pm| {
        if (!pm.active) {
            pm.* = .{ .active = true, .severity = dwSeverity };
            if (pszFormat) |fmt| {
                const wlen = utf16.lenW(fmt);
                _ = utf16.utf16ToAsciiBuf(fmt[0..wlen], &pm.text);
            }
            return pm;
        }
    }
    return null;
}

pub export fn WdsSetupLogMessageA(
    pPartialMsg: ?*anyopaque,
    dwSeverity: u32,
    pszTag: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: u32,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    _: u32,
) callconv(abi.win_cc) u32 {
    const seq = g_log_count.fetchAdd(1, .acq_rel);
    const slot = &g_log_ring[seq % MAX_LOG_ENTRIES];
    slot.* = .{ .severity = dwSeverity };
    if (pszTag) |tag| {
        const tlen = @min(utf16.lenA(tag), slot.tag.len - 1);
        @memcpy(slot.tag[0..tlen], tag[0..tlen]);
        slot.tag[tlen] = 0;
    }
    if (findPartial(pPartialMsg)) |pm| {
        slot.severity = if (dwSeverity != 0) dwSeverity else pm.severity;
        slot.msg = pm.text;
        pm.active = false;
    }
    return 1;
}

pub export fn WdsSetupLogMessageW(
    pPartialMsg: ?*anyopaque,
    dwSeverity: u32,
    pszTag: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: u32,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    _: u32,
) callconv(abi.win_cc) u32 {
    const seq = g_log_count.fetchAdd(1, .acq_rel);
    const slot = &g_log_ring[seq % MAX_LOG_ENTRIES];
    slot.* = .{ .severity = dwSeverity };
    if (pszTag) |tag| {
        const wlen = utf16.lenW(tag);
        _ = utf16.utf16ToAsciiBuf(tag[0..wlen], &slot.tag);
    }
    if (findPartial(pPartialMsg)) |pm| {
        slot.severity = if (dwSeverity != 0) dwSeverity else pm.severity;
        slot.msg = pm.text;
        pm.active = false;
    }
    return 1;
}

test "wdscore constructs partial messages, logs A/W messages, and returns CurrentIP" {
    const ip = CurrentIP();
    try std.testing.expect(ip != null);

    const pm_a = ConstructPartialMsgVA(0x04000000, "Setup step initialized", null);
    try std.testing.expect(pm_a != null);
    const before = g_log_count.load(.acquire);
    try std.testing.expectEqual(@as(u32, 1), WdsSetupLogMessageA(pm_a, 0, "D", null, 0, null, null, ip, 0, null, 0));
    try std.testing.expectEqual(before + 1, g_log_count.load(.acquire));

    const w_msg = [_:0]u16{ 'O', 'K' };
    const w_tag = [_:0]u16{ 'W', 'D', 'S' };
    const pm_w = ConstructPartialMsgVW(0x02000000, &w_msg, null);
    try std.testing.expect(pm_w != null);
    try std.testing.expectEqual(@as(u32, 1), WdsSetupLogMessageW(pm_w, 0, &w_tag, null, 0, null, null, ip, 0, null, 0));
    try std.testing.expectEqual(before + 2, g_log_count.load(.acquire));
}
