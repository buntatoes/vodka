// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wtsapi32.dll (x86_64, i386, aarch64).
// From-scratch Remote Desktop / Terminal Services (WTS) API engine.

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSGetActiveConsoleSessionId() callconv(win_cc) u32 {
    return 1;
}

pub export fn WTSOpenServerA(_: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x57530001);
}

pub export fn WTSOpenServerW(_: ?[*:0]const u16) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x57530001);
}

pub export fn WTSOpenServerExA(_: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x57530001);
}

pub export fn WTSOpenServerExW(_: ?[*:0]const u16) callconv(win_cc) ?*anyopaque {
    return @ptrFromInt(0x57530001);
}

pub export fn WTSCloseServer(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn WTSFreeMemory(ptr: ?*anyopaque) callconv(win_cc) void {
    sc.wtsFreeMem(ptr);
}

pub export fn WTSFreeMemoryExA(_: u32, ptr: ?*anyopaque, _: u32) callconv(win_cc) DllBool {
    sc.wtsFreeMem(ptr);
    return sc.dllTrue();
}

pub export fn WTSFreeMemoryExW(_: u32, ptr: ?*anyopaque, _: u32) callconv(win_cc) DllBool {
    sc.wtsFreeMem(ptr);
    return sc.dllTrue();
}

pub export fn WTSEnumerateSessionsA(_: ?*anyopaque, _: u32, version: u32, out_info: ?*?*sc.WTS_SESSION_INFOA, out_count: ?*u32) callconv(win_cc) DllBool {
    if (version != 1) return sc.dllFalse();
    return if (sc.wtsEnumerateSessionsA(out_info, out_count)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSEnumerateSessionsW(_: ?*anyopaque, _: u32, version: u32, out_info: ?*?*sc.WTS_SESSION_INFOW, out_count: ?*u32) callconv(win_cc) DllBool {
    if (version != 1) return sc.dllFalse();
    return if (sc.wtsEnumerateSessionsW(out_info, out_count)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSEnumerateSessionsExA(_: ?*anyopaque, _: ?*u32, _: u32, out_info: ?*?*sc.WTS_SESSION_INFOA, out_count: ?*u32) callconv(win_cc) DllBool {
    return if (sc.wtsEnumerateSessionsA(out_info, out_count)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSEnumerateSessionsExW(_: ?*anyopaque, _: ?*u32, _: u32, out_info: ?*?*sc.WTS_SESSION_INFOW, out_count: ?*u32) callconv(win_cc) DllBool {
    return if (sc.wtsEnumerateSessionsW(out_info, out_count)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSEnumerateProcessesA(_: ?*anyopaque, _: u32, version: u32, out_info: ?*?*sc.WTS_PROCESS_INFOA, out_count: ?*u32) callconv(win_cc) DllBool {
    if (version != 1) return sc.dllFalse();
    return if (sc.wtsEnumerateProcessesA(out_info, out_count)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSEnumerateProcessesW(_: ?*anyopaque, _: u32, version: u32, out_info: ?*?*sc.WTS_PROCESS_INFOW, out_count: ?*u32) callconv(win_cc) DllBool {
    if (version != 1) return sc.dllFalse();
    return if (sc.wtsEnumerateProcessesW(out_info, out_count)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSEnumerateProcessesExA(_: ?*anyopaque, _: ?*u32, _: u32, out_info: ?*?*sc.WTS_PROCESS_INFOA, out_count: ?*u32) callconv(win_cc) DllBool {
    return if (sc.wtsEnumerateProcessesA(out_info, out_count)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSEnumerateProcessesExW(_: ?*anyopaque, _: ?*u32, _: u32, out_info: ?*?*sc.WTS_PROCESS_INFOW, out_count: ?*u32) callconv(win_cc) DllBool {
    return if (sc.wtsEnumerateProcessesW(out_info, out_count)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSEnumerateServersA(_: ?[*:0]const u8, _: u32, _: u32, out_info: ?*?*anyopaque, out_count: ?*u32) callconv(win_cc) DllBool {
    if (out_info) |p| p.* = null;
    if (out_count) |c| c.* = 0;
    return sc.dllTrue();
}

pub export fn WTSEnumerateServersW(_: ?[*:0]const u16, _: u32, _: u32, out_info: ?*?*anyopaque, out_count: ?*u32) callconv(win_cc) DllBool {
    if (out_info) |p| p.* = null;
    if (out_count) |c| c.* = 0;
    return sc.dllTrue();
}

pub export fn WTSQuerySessionInformationA(_: ?*anyopaque, _: u32, info_class: u32, out_buf: ?*?*u8, out_bytes: ?*u32) callconv(win_cc) DllBool {
    return if (sc.wtsQuerySessionInfoA(info_class, out_buf, out_bytes)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSQuerySessionInformationW(_: ?*anyopaque, _: u32, info_class: u32, out_buf: ?*?*u16, out_bytes: ?*u32) callconv(win_cc) DllBool {
    return if (sc.wtsQuerySessionInfoW(info_class, out_buf, out_bytes)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSSetSessionInformationA(_: ?*anyopaque, _: u32, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSSetSessionInformationW(_: ?*anyopaque, _: u32, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSQueryUserConfigA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, out_buf: ?*?*u8, out_bytes: ?*u32) callconv(win_cc) DllBool {
    return if (sc.wtsQuerySessionInfoA(0, out_buf, out_bytes)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSQueryUserConfigW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, out_buf: ?*?*u16, out_bytes: ?*u32) callconv(win_cc) DllBool {
    return if (sc.wtsQuerySessionInfoW(0, out_buf, out_bytes)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSSetUserConfigA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: ?[*:0]const u8, _: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSSetUserConfigW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSQueryUserToken(_: u32, out_token: ?*?*anyopaque) callconv(win_cc) DllBool {
    const out = out_token orelse return sc.dllFalse();
    out.* = @ptrFromInt(0x57545401);
    return sc.dllTrue();
}

pub export fn WTSRegisterSessionNotification(hwnd: usize, flags: u32) callconv(win_cc) DllBool {
    return if (sc.wtsRegisterNotification(hwnd, flags)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSRegisterSessionNotificationEx(_: ?*anyopaque, hwnd: usize, flags: u32) callconv(win_cc) DllBool {
    return if (sc.wtsRegisterNotification(hwnd, flags)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSUnRegisterSessionNotification(hwnd: usize) callconv(win_cc) DllBool {
    return if (sc.wtsUnregisterNotification(hwnd)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSUnRegisterSessionNotificationEx(_: ?*anyopaque, hwnd: usize) callconv(win_cc) DllBool {
    return if (sc.wtsUnregisterNotification(hwnd)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSConnectSessionA(_: u32, _: u32, _: ?[*:0]const u8, _: i32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSConnectSessionW(_: u32, _: u32, _: ?[*:0]const u16, _: i32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSDisconnectSession(_: ?*anyopaque, _: u32, _: i32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSLogoffSession(_: ?*anyopaque, _: u32, _: i32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSEnableChildSessions(enable: i32) callconv(win_cc) DllBool {
    return if (sc.wtsEnableChildSessions(enable)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSSendMessageA(_: ?*anyopaque, _: u32, _: ?[*:0]const u8, _: u32, _: ?[*:0]const u8, _: u32, _: u32, _: u32, out_resp: ?*u32, _: i32) callconv(win_cc) DllBool {
    if (out_resp) |r| r.* = 1; // IDOK
    return sc.dllTrue();
}

pub export fn WTSSendMessageW(_: ?*anyopaque, _: u32, _: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: u32, _: u32, _: u32, out_resp: ?*u32, _: i32) callconv(win_cc) DllBool {
    if (out_resp) |r| r.* = 1; // IDOK
    return sc.dllTrue();
}

pub export fn WTSShutdownSystem(_: ?*anyopaque, _: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSStartRemoteControlSessionA(_: ?[*:0]const u8, _: u32, _: u8, _: u16) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSStartRemoteControlSessionW(_: ?[*:0]const u16, _: u32, _: u8, _: u16) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSStopRemoteControlSession(_: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSTerminateProcess(_: ?*anyopaque, _: u32, _: u32) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn WTSVirtualChannelOpen(_: ?*anyopaque, _: u32, name: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    return sc.wtsChannelOpen(name);
}

pub export fn WTSVirtualChannelOpenEx(_: u32, name: ?[*:0]const u8, _: u32) callconv(win_cc) ?*anyopaque {
    return sc.wtsChannelOpen(name);
}

pub export fn WTSVirtualChannelClose(handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.wtsChannelClose(handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSVirtualChannelRead(handle: ?*anyopaque, _: u32, buf: ?[*]u8, len: u32, read_out: ?*u32) callconv(win_cc) DllBool {
    return if (sc.wtsChannelRead(handle, buf, len, read_out)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSVirtualChannelWrite(handle: ?*anyopaque, buf: ?[*]const u8, len: u32, written_out: ?*u32) callconv(win_cc) DllBool {
    return if (sc.wtsChannelWrite(handle, buf, len, written_out)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSVirtualChannelPurgeInput(handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.wtsChannelPurge(handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSVirtualChannelPurgeOutput(handle: ?*anyopaque) callconv(win_cc) DllBool {
    return if (sc.wtsChannelPurge(handle)) sc.dllTrue() else sc.dllFalse();
}

pub export fn WTSVirtualChannelQuery(_: ?*anyopaque, _: u32, out_buf: ?*?*anyopaque, out_bytes: ?*u32) callconv(win_cc) DllBool {
    const mem = sc.wtsAllocMem() orelse return sc.dllFalse();
    if (out_buf) |p| p.* = &mem[0];
    if (out_bytes) |b| b.* = 4;
    return sc.dllTrue();
}

pub export fn WTSWaitSystemEvent(_: ?*anyopaque, _: u32, out_flags: ?*u32) callconv(win_cc) DllBool {
    if (out_flags) |f| f.* = 0;
    return sc.dllTrue();
}

test "wtsapi32 sessions, query info, notifications & virtual channels" {
    try std.testing.expectEqual(@as(u32, 1), WTSGetActiveConsoleSessionId());

    var sess: ?*sc.WTS_SESSION_INFOW = null;
    var count: u32 = 0;
    try std.testing.expectEqual(sc.dllTrue(), WTSEnumerateSessionsW(null, 0, 1, &sess, &count));
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expectEqual(@as(u32, 1), sess.?.SessionId);
    WTSFreeMemory(sess);

    var user_a: ?*u8 = null;
    var bytes: u32 = 0;
    try std.testing.expectEqual(sc.dllTrue(), WTSQuerySessionInformationA(null, 1, 5, &user_a, &bytes));
    const user_ptr: [*:0]const u8 = @ptrCast(user_a.?);
    try std.testing.expectEqualStrings("Vodka", user_ptr[0..utf16.lenA(user_ptr)]);
    WTSFreeMemory(user_a);

    try std.testing.expectEqual(sc.dllTrue(), WTSRegisterSessionNotification(0x1234, 0));
    try std.testing.expectEqual(sc.dllTrue(), WTSUnRegisterSessionNotification(0x1234));

    const ch = WTSVirtualChannelOpen(null, 1, "VODKACH").?;
    var written: u32 = 0;
    try std.testing.expectEqual(sc.dllTrue(), WTSVirtualChannelWrite(ch, "HELLO", 5, &written));
    try std.testing.expectEqual(@as(u32, 5), written);
    var rbuf: [8]u8 = @splat(0);
    var read_n: u32 = 0;
    try std.testing.expectEqual(sc.dllTrue(), WTSVirtualChannelRead(ch, 0, &rbuf, 8, &read_n));
    try std.testing.expectEqual(@as(u32, 5), read_n);
    try std.testing.expectEqualStrings("HELLO", rbuf[0..5]);
    try std.testing.expectEqual(sc.dllTrue(), WTSVirtualChannelClose(ch));
}
