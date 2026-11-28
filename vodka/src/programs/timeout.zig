// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 6: Vodka native Windows PE64 timeout.exe (replaces programs/timeout/).

const std = @import("std");
pub const panic = std.debug.no_panic;

extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn Sleep(ms: u32) callconv(.winapi) void;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn parseSeconds(cmdline: [*:0]const u8) u32 {
    var i: usize = 0;
    while (cmdline[i] != 0 and cmdline[i] != ' ' and cmdline[i] != '\t') : (i += 1) {}
    var secs: u32 = 0;
    var found = false;
    while (cmdline[i] != 0) : (i += 1) {
        if (cmdline[i] >= '0' and cmdline[i] <= '9') {
            secs = secs * 10 + (cmdline[i] - '0');
            found = true;
        } else if (found) {
            break;
        }
    }
    return secs;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const secs = parseSeconds(GetCommandLineA());
    if (secs > 0) Sleep(secs * 1000);
    ExitProcess(0);
}
