// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Live 32-bit x86 (i386-windows) PE32 WoW64 verification executable (vodka_wow64_smoke.exe).
// Cross-compiled to i386-windows and executed natively in hardware CS=0x23 compatibility mode
// by 64-bit Vodka, verifying 32->64 WoW64 stdcall thunk calls (GetStdHandle, WriteFile,
// GetCurrentProcessId, HeapAlloc/HeapFree, ExitProcess).

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) u32;
extern "kernel32" fn WriteFile(h: u32, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn GetCurrentProcessId() callconv(.winapi) u32;
extern "kernel32" fn GetProcessHeap() callconv(.winapi) u32;
extern "kernel32" fn HeapAlloc(heap: u32, flags: u32, bytes: u32) callconv(.winapi) ?[*]u8;
extern "kernel32" fn HeapFree(heap: u32, flags: u32, ptr: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const pid = GetCurrentProcessId();
    if (pid == 0) ExitProcess(10);

    const heap = GetProcessHeap();
    const buf = HeapAlloc(heap, 0, 64) orelse ExitProcess(11);
    buf[0] = 'W';
    buf[1] = 'O';
    buf[2] = 'W';
    if (buf[0] != 'W' or buf[2] != 'W') ExitProcess(12);
    _ = HeapFree(heap, 0, buf);

    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var written: u32 = 0;
    const msg = "VODKA_WOW64_PE32_OK\n";
    _ = WriteFile(stdout, msg.ptr, msg.len, &written, null);
    if (written != msg.len) ExitProcess(13);
    ExitProcess(0);
}
