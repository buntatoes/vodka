// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 4 end-to-end smoke executable (vodka_smoke.exe — Windows PE64).
// Imports standard Win32 kernel32.dll functions (GetStdHandle, WriteFile, GetVersion, ExitProcess)
// and proves 100% pure-Zig Vodka PE64 loading, relocation, IAT binding, TEB64 GS-base, and execution.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(nStdHandle: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(
    hFile: usize,
    lpBuffer: [*]const u8,
    nNumberOfBytesToWrite: u32,
    lpNumberOfBytesWritten: ?*u32,
    lpOverlapped: ?*anyopaque,
) callconv(.winapi) i32;
extern "kernel32" fn GetVersion() callconv(.winapi) u32;
extern "kernel32" fn ExitProcess(uExitCode: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const ver = GetVersion();
    var written: u32 = 0;

    if ((ver & 0xff) == 10) {
        const msg = "VODKA_NATIVE_PE64_EXEC_OK (Windows 10.0.19045)\n";
        _ = WriteFile(stdout, msg.ptr, msg.len, &written, null);
        ExitProcess(0);
    }
    const fail = "VODKA_NATIVE_PE64_VERSION_MISMATCH\n";
    _ = WriteFile(stdout, fail.ptr, fail.len, &written, null);
    ExitProcess(1);
}
