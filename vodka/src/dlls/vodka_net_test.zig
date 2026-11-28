// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 6 live PE64 verification binary (vodka_net_test.exe).
// Exercises ws2_32.dll (WSAStartup, htons, socket, closesocket), winmm.dll (timeBeginPeriod,
// timeGetTime, timeGetDevCaps), xinput1_4.dll (XInputGetState), CreatePipe, and FindFirstFileA.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);

const WsaData = extern struct {
    wVersion: u16,
    wHighVersion: u16,
    iMaxSockets: u16,
    iMaxUdpDg: u16,
    lpVendorInfo: ?[*]u8,
    szDescription: [257]u8,
    szSystemStatus: [129]u8,
};

const TimeCaps = extern struct {
    wPeriodMin: u32,
    wPeriodMax: u32,
};

const XInputState = extern struct {
    dwPacketNumber: u32,
    wButtons: u16,
    bLeftTrigger: u8,
    bRightTrigger: u8,
    sThumbLX: i16,
    sThumbLY: i16,
    sThumbRX: i16,
    sThumbRY: i16,
};

const Win32FindDataA = extern struct {
    dwFileAttributes: u32,
    ftCreationTime: [2]u32,
    ftLastAccessTime: [2]u32,
    ftLastWriteTime: [2]u32,
    nFileSizeHigh: u32,
    nFileSizeLow: u32,
    dwReserved0: u32,
    dwReserved1: u32,
    cFileName: [260]u8,
    cAlternateFileName: [14]u8,
};

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ReadFile(h: usize, buf: [*]u8, len: u32, read_n: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CreatePipe(rh: *usize, wh: *usize, sa: ?*anyopaque, sz: u32) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
extern "kernel32" fn FindFirstFileA(pat: [*:0]const u8, data: *Win32FindDataA) callconv(.winapi) usize;
extern "kernel32" fn FindClose(h: usize) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

extern "ws2_32" fn WSAStartup(ver: u16, data: *WsaData) callconv(.winapi) i32;
extern "ws2_32" fn WSACleanup() callconv(.winapi) i32;
extern "ws2_32" fn htons(v: u16) callconv(.winapi) u16;
extern "ws2_32" fn socket(af: i32, stype: i32, proto: i32) callconv(.winapi) usize;
extern "ws2_32" fn closesocket(s: usize) callconv(.winapi) i32;

extern "winmm" fn timeBeginPeriod(ms: u32) callconv(.winapi) u32;
extern "winmm" fn timeEndPeriod(ms: u32) callconv(.winapi) u32;
extern "winmm" fn timeGetTime() callconv(.winapi) u32;
extern "winmm" fn timeGetDevCaps(caps: *TimeCaps, sz: u32) callconv(.winapi) u32;

extern "xinput1_4" fn XInputGetState(idx: u32, st: *XInputState) callconv(.winapi) u32;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var written: u32 = 0;

    // 1. WinSock2
    var wd: WsaData = undefined;
    if (WSAStartup(0x0202, &wd) != 0) ExitProcess(50);
    if (htons(80) != 0x5000) ExitProcess(51);
    const sock = socket(2, 1, 0); // AF_INET, SOCK_STREAM
    if (sock == std.math.maxInt(usize)) ExitProcess(52);
    _ = closesocket(sock);
    _ = WSACleanup();

    // 2. WinMM
    var caps: TimeCaps = undefined;
    if (timeGetDevCaps(&caps, @sizeOf(TimeCaps)) != 0 or caps.wPeriodMin != 1) ExitProcess(53);
    if (timeBeginPeriod(1) != 0) ExitProcess(54);
    _ = timeGetTime();
    _ = timeEndPeriod(1);

    // 3. XInput
    var xst: XInputState = std.mem.zeroes(XInputState);
    const xrc = XInputGetState(0, &xst);
    if (xrc != 0 and xrc != 1167) ExitProcess(55);

    // 4. CreatePipe round-trip
    var rh: usize = 0;
    var wh: usize = 0;
    if (CreatePipe(&rh, &wh, null, 0) == 0) ExitProcess(56);
    const ping = "PIPE_OK";
    _ = WriteFile(wh, ping.ptr, ping.len, &written, null);
    var pbuf: [16]u8 = @splat(0);
    var pread: u32 = 0;
    _ = ReadFile(rh, &pbuf, 16, &pread, null);
    _ = CloseHandle(rh);
    _ = CloseHandle(wh);
    if (pread != 7 or pbuf[0] != 'P' or pbuf[6] != 'K') ExitProcess(57);

    // 5. FindFirstFileA
    var fd: Win32FindDataA = undefined;
    const fh = FindFirstFileA("zig-out\\lib\\vodka\\x86_64-windows\\*.dll", &fd);
    if (fh == INVALID_HANDLE_VALUE) ExitProcess(58);
    _ = FindClose(fh);

    const ok = "VODKA_WAVE6_NET_MM_XINPUT_PIPE_OK (ws2_32 + winmm + xinput1_4 + pipe + dir)\n";
    _ = WriteFile(stdout, ok.ptr, ok.len, &written, null);
    ExitProcess(0);
}
