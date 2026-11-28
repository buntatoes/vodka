// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 9: Vodka native Windows PE64 start.exe (replaces programs/start/).

const std = @import("std");
pub const panic = std.debug.no_panic;

const ProcessInformation = extern struct { hProcess: usize, hThread: usize, dwProcessId: u32, dwThreadId: u32 };

extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn CreateProcessA(app: ?[*:0]const u8, cmd: ?[*:0]const u8, pa: ?*anyopaque, ta: ?*anyopaque, inh: i32, flags: u32, env: ?*anyopaque, dir: ?[*:0]const u8, si: ?*anyopaque, pi: *ProcessInformation) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const cmd = GetCommandLineA();
    var i: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}
    if (cmd[i] == 0) ExitProcess(0);

    var pi: ProcessInformation = std.mem.zeroes(ProcessInformation);
    const ok = CreateProcessA(@ptrCast(cmd + i), null, null, null, 0, 0, null, null, null, &pi);
    ExitProcess(if (ok != 0) 0 else 1);
}
