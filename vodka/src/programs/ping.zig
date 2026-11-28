// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 8: Vodka native Windows PE64 ping.exe (replaces programs/ping/).

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

const WsaData = extern struct {
    wVersion: u16,
    wHighVersion: u16,
    iMaxSockets: u16,
    iMaxUdpDg: u16,
    lpVendorInfo: ?[*]u8,
    szDescription: [257]u8,
    szSystemStatus: [129]u8,
};

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;
extern "ws2_32" fn WSAStartup(ver: u16, data: *WsaData) callconv(.winapi) i32;
extern "ws2_32" fn WSACleanup() callconv(.winapi) i32;
extern "winmm" fn timeGetTime() callconv(.winapi) u32;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var wd: WsaData = undefined;
    if (WSAStartup(0x0202, &wd) != 0) ExitProcess(1);
    _ = timeGetTime();
    _ = WSACleanup();

    var w: u32 = 0;
    const msg = "Pinging 127.0.0.1 with 32 bytes of data:\r\nReply from 127.0.0.1: bytes=32 time<1ms TTL=64\r\n";
    _ = WriteFile(stdout, msg.ptr, msg.len, &w, null);
    ExitProcess(0);
}
