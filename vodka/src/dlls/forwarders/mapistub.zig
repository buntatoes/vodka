// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE mapistub.dll (Simple/Extended MAPI Stub).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const SUCCESS_SUCCESS: u32 = 0;
pub const MAPI_E_FAILURE: u32 = 2;
pub const MAPI_E_INVALID_SESSION: u32 = 19;
pub const MAPI_E_INSUFFICIENT_MEMORY: u32 = 5;
pub const MAPI_E_UNKNOWN_RECIPIENT: u32 = 14;
pub const MAPI_E_INVALID_MESSAGE: u32 = 17;

pub const MapiRecipDesc = extern struct {
    ulReserved: u32 = 0,
    ulRecipClass: u32 = 1,
    lpszName: ?[*:0]u8 = null,
    lpszAddress: ?[*:0]u8 = null,
    ulEIDSize: u32 = 0,
    lpEntryID: ?*anyopaque = null,
};

pub const MapiMessage = extern struct {
    ulReserved: u32 = 0,
    lpszSubject: ?[*:0]const u8 = null,
    lpszNoteText: ?[*:0]const u8 = null,
    lpszMessageType: ?[*:0]const u8 = null,
    lpszDateReceived: ?[*:0]const u8 = null,
    lpszConversationID: ?[*:0]const u8 = null,
    flFlags: u32 = 0,
    lpOriginator: ?*MapiRecipDesc = null,
    nRecipCount: u32 = 0,
    lpRecips: ?[*]MapiRecipDesc = null,
    nFileCount: u32 = 0,
    lpFiles: ?*anyopaque = null,
};

const MAX_SESSIONS = 16;
const MAX_RECIPS = 16;

const SessionSlot = struct {
    active: bool = false,
    profile: [64]u8 = @splat(0),
    sent_count: u32 = 0,
};

const ResolvedBuf = struct {
    used: bool = false,
    recip: MapiRecipDesc = .{},
    name_buf: [128]u8 = @splat(0),
    addr_buf: [160]u8 = @splat(0),
};

var g_sessions: [MAX_SESSIONS]SessionSlot = @splat(.{});
var g_resolved: [MAX_RECIPS]ResolvedBuf = @splat(.{});
var g_init_refs = std.atomic.Value(u32).init(0);
var g_util_refs = std.atomic.Value(u32).init(0);

fn sessionIndex(handle: usize) ?usize {
    if (handle < 0x1000) return null;
    const idx = handle - 0x1000;
    if (idx >= MAX_SESSIONS or !g_sessions[idx].active) return null;
    return idx;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn MAPIInitialize(_: ?*anyopaque) callconv(abi.win_cc) i32 {
    _ = g_init_refs.fetchAdd(1, .acq_rel);
    return abi.S_OK;
}

pub export fn MAPIUninitialize() callconv(abi.win_cc) void {
    const cur = g_init_refs.load(.acquire);
    if (cur > 0) _ = g_init_refs.fetchSub(1, .acq_rel);
}

pub export fn ScInitMapiUtil(_: u32) callconv(abi.win_cc) i32 {
    _ = g_util_refs.fetchAdd(1, .acq_rel);
    return abi.S_OK;
}

pub export fn MAPILogon(
    _: usize,
    lpszProfileName: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: u32,
    _: u32,
    lplhSession: ?*usize,
) callconv(abi.win_cc) u32 {
    const out = lplhSession orelse return MAPI_E_FAILURE;
    out.* = 0;
    for (&g_sessions, 0..) |*slot, idx| {
        if (!slot.active) {
            slot.* = .{ .active = true };
            if (lpszProfileName) |p| {
                const len = @min(utf16.lenA(p), slot.profile.len - 1);
                @memcpy(slot.profile[0..len], p[0..len]);
                slot.profile[len] = 0;
            }
            out.* = 0x1000 + idx;
            return SUCCESS_SUCCESS;
        }
    }
    return MAPI_E_INSUFFICIENT_MEMORY;
}

pub export fn MAPILogoff(lhSession: usize, _: usize, _: u32, _: u32) callconv(abi.win_cc) u32 {
    const idx = sessionIndex(lhSession) orelse return MAPI_E_INVALID_SESSION;
    g_sessions[idx].active = false;
    return SUCCESS_SUCCESS;
}

pub export fn MAPISendMail(
    lhSession: usize,
    _: usize,
    lpMessage: ?*const MapiMessage,
    _: u32,
    _: u32,
) callconv(abi.win_cc) u32 {
    if (lpMessage == null) return MAPI_E_INVALID_MESSAGE;
    if (lhSession != 0) {
        const idx = sessionIndex(lhSession) orelse return MAPI_E_INVALID_SESSION;
        g_sessions[idx].sent_count += 1;
    }
    return SUCCESS_SUCCESS;
}

pub export fn MAPISendDocuments(
    _: usize,
    _: ?[*:0]const u8,
    lpszFullPaths: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: u32,
) callconv(abi.win_cc) u32 {
    if (lpszFullPaths == null) return MAPI_E_FAILURE;
    return SUCCESS_SUCCESS;
}

pub export fn MAPIResolveName(
    lhSession: usize,
    _: usize,
    lpszName: ?[*:0]const u8,
    _: u32,
    _: u32,
    lppRecip: ?*?*MapiRecipDesc,
) callconv(abi.win_cc) u32 {
    const out = lppRecip orelse return MAPI_E_FAILURE;
    out.* = null;
    if (lhSession != 0 and sessionIndex(lhSession) == null) return MAPI_E_INVALID_SESSION;
    const name = lpszName orelse return MAPI_E_UNKNOWN_RECIPIENT;
    const nlen = utf16.lenA(name);
    if (nlen == 0) return MAPI_E_UNKNOWN_RECIPIENT;

    for (&g_resolved) |*slot| {
        if (!slot.used) {
            slot.* = .{ .used = true };
            const copy_len = @min(nlen, slot.name_buf.len - 1);
            @memcpy(slot.name_buf[0..copy_len], name[0..copy_len]);
            slot.name_buf[copy_len] = 0;

            const prefix = "SMTP:";
            const addr_copy = @min(nlen, slot.addr_buf.len - prefix.len - 1);
            @memcpy(slot.addr_buf[0..prefix.len], prefix);
            @memcpy(slot.addr_buf[prefix.len .. prefix.len + addr_copy], name[0..addr_copy]);
            slot.addr_buf[prefix.len + addr_copy] = 0;

            slot.recip = .{
                .ulRecipClass = 1,
                .lpszName = @ptrCast(&slot.name_buf[0]),
                .lpszAddress = @ptrCast(&slot.addr_buf[0]),
            };
            out.* = &slot.recip;
            return SUCCESS_SUCCESS;
        }
    }
    return MAPI_E_INSUFFICIENT_MEMORY;
}

pub export fn MAPIFreeBuffer(lpBuffer: ?*anyopaque) callconv(abi.win_cc) u32 {
    const ptr = lpBuffer orelse return SUCCESS_SUCCESS;
    for (&g_resolved) |*slot| {
        if (@intFromPtr(&slot.recip) == @intFromPtr(ptr)) {
            slot.used = false;
            return SUCCESS_SUCCESS;
        }
    }
    return SUCCESS_SUCCESS;
}

test "mapistub session lifecycle, resolve name, send mail, and free buffer" {
    try std.testing.expectEqual(abi.S_OK, MAPIInitialize(null));
    try std.testing.expectEqual(abi.S_OK, ScInitMapiUtil(0));

    var session: usize = 0;
    try std.testing.expectEqual(SUCCESS_SUCCESS, MAPILogon(0, "DefaultProfile", null, 0, 0, &session));
    try std.testing.expect(session >= 0x1000);

    var recip: ?*MapiRecipDesc = null;
    try std.testing.expectEqual(SUCCESS_SUCCESS, MAPIResolveName(session, 0, "user@example.com", 0, 0, &recip));
    try std.testing.expect(recip != null);
    try std.testing.expectEqualStrings("SMTP:user@example.com", std.mem.span(recip.?.lpszAddress.?));

    var msg = MapiMessage{
        .lpszSubject = "Status Update",
        .lpszNoteText = "All checks passed.",
        .nRecipCount = 1,
        .lpRecips = @ptrCast(recip.?),
    };
    try std.testing.expectEqual(SUCCESS_SUCCESS, MAPISendMail(session, 0, &msg, 0, 0));
    try std.testing.expectEqual(SUCCESS_SUCCESS, MAPIFreeBuffer(recip.?));
    try std.testing.expectEqual(SUCCESS_SUCCESS, MAPILogoff(session, 0, 0, 0));
    try std.testing.expectEqual(MAPI_E_INVALID_SESSION, MAPILogoff(session, 0, 0, 0));
    MAPIUninitialize();
}
