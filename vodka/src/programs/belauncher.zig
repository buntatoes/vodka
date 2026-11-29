// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 belauncher.exe — Game/Anti-Cheat Launcher Wrapper.
// Parses -exe <target>, -be, and pass-through arguments, then launches the target
// executable directly via CreateProcessA (rt.runChildProcess).

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn appendStr(buf: []u8, len: *usize, s: []const u8) void {
    const avail = buf.len - len.*;
    const n = @min(s.len, avail);
    @memcpy(buf[len.* .. len.* + n], s[0..n]);
    len.* += n;
}

fn appendQuotedIfNeeded(buf: []u8, len: *usize, arg: []const u8) void {
    var needs_quote = false;
    for (arg) |c| {
        if (c == ' ' or c == '\t') {
            needs_quote = true;
            break;
        }
    }
    if (needs_quote) appendStr(buf, len, "\"");
    appendStr(buf, len, arg);
    if (needs_quote) appendStr(buf, len, "\"");
}

fn printUsage() void {
    rt.println("Vodka Game Launcher Wrapper (belauncher.exe)");
    rt.println("Usage: belauncher [-be] -exe <target.exe> [pass-through arguments...]");
    rt.println("");
    rt.println("Options:");
    rt.println("  -exe <path>      Target game executable to launch");
    rt.println("  -be              Anti-cheat wrapper mode (handled cleanly in compat layer)");
    rt.println("  -beopt <opt>     Optional anti-cheat parameter (consumed cleanly)");
    rt.println("  --dry-run        Print resolved child command line without executing");
    rt.println("  --status         Display launcher wrapper status");
    rt.println("  /?               Display this help message");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();
    var target_exe: ?[]const u8 = null;
    var be_mode = false;
    var dry_run = false;
    var show_status = false;

    var pass_buf: [768]u8 = @splat(0);
    var pass_len: usize = 0;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--status")) {
            show_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--dry-run")) {
            dry_run = true;
        } else if (rt.eqlIgnoreCase(arg, "-exe") or rt.eqlIgnoreCase(arg, "--exe") or rt.eqlIgnoreCase(arg, "/exe")) {
            target_exe = it.next();
        } else if (rt.eqlIgnoreCase(arg, "-be") or rt.eqlIgnoreCase(arg, "-belaunch") or rt.eqlIgnoreCase(arg, "-nobelaunch")) {
            be_mode = true;
        } else if (rt.eqlIgnoreCase(arg, "-beopt") or rt.eqlIgnoreCase(arg, "-beaddr") or rt.eqlIgnoreCase(arg, "-beport")) {
            _ = it.next(); // consume option argument
            be_mode = true;
        } else if (rt.eqlIgnoreCase(arg, "--")) {
            const tail = it.rest();
            if (tail.len > 0) {
                if (pass_len > 0) appendStr(&pass_buf, &pass_len, " ");
                appendStr(&pass_buf, &pass_len, tail);
            }
            break;
        } else if (target_exe == null and arg.len > 0 and arg[0] != '-') {
            target_exe = arg;
        } else {
            if (pass_len > 0) appendStr(&pass_buf, &pass_len, " ");
            appendQuotedIfNeeded(&pass_buf, &pass_len, arg);
        }
    }

    if (show_status) {
        rt.println("Vodka Game Launcher Wrapper (belauncher.exe)");
        rt.print("  Wrapper Mode : ");
        rt.println(if (be_mode) "Compat Anti-Cheat Pass-Through (-be)" else "Direct Pass-Through");
        rt.print("  Launcher PID : ");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println("");
        rt.ExitProcess(0);
    }

    const exe = target_exe orelse {
        printUsage();
        rt.ExitProcess(1);
    };

    var cmd_buf: [1024]u8 = @splat(0);
    var cmd_len: usize = 0;
    appendQuotedIfNeeded(&cmd_buf, &cmd_len, exe);
    if (pass_len > 0) {
        appendStr(&cmd_buf, &cmd_len, " ");
        appendStr(&cmd_buf, &cmd_len, pass_buf[0..pass_len]);
    }
    const cmdline = cmd_buf[0..cmd_len];

    if (dry_run) {
        rt.print("Target  : ");
        rt.println(exe);
        rt.print("BE Mode : ");
        rt.println(if (be_mode) "requested (no anti-cheat bridge configured; launch refused)" else "disabled");
        rt.print("CmdLine : ");
        rt.println(cmdline);
        rt.ExitProcess(if (be_mode) 1 else 0);
    }

    if (be_mode) {
        rt.println("belauncher: anti-cheat runtime bridge is not configured; refusing to launch protected executable unprotected.");
        rt.ExitProcess(1);
    }

    const code = rt.runChildProcess(cmdline);
    rt.ExitProcess(code);
}
