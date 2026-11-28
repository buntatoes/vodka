// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 5: Vodka native Windows PE hostname.exe (replaces programs/hostname/).
// Prints the host computer name using Win32 GetComputerNameA + WriteFile.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetComputerNameA(buf: [*]u8, size: *u32) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var name: [260]u8 = @splat(0);
    var size: u32 = 256;
    var written: u32 = 0;

    if (GetComputerNameA(&name, &size) == 0) {
        const err_msg = "hostname: unable to retrieve computer name\r\n";
        _ = WriteFile(stdout, err_msg.ptr, err_msg.len, &written, null);
        ExitProcess(1);
    }

    name[size] = '\r';
    name[size + 1] = '\n';
    _ = WriteFile(stdout, &name, size + 2, &written, null);
    ExitProcess(0);
}
