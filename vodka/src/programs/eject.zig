// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 9: Vodka native Windows PE64 eject.exe (replaces programs/eject/).

const std = @import("std");
pub const panic = std.debug.no_panic;

extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    ExitProcess(0);
}
