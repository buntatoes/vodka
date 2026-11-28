// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 winoldap16.exe — 16-bit Old-App Console Bridge.
// Supports --version, --status, and executing a target command via the native
// Win32 console runtime (rt.runChildProcess).

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn printUsage() void {
    rt.println("Vodka 16-bit Old-App Console Bridge (winoldap16.exe)");
    rt.println("Usage: winoldap16 [--version] [--status] [-c <command> | <command> [args...]]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --version   Display console bridge version information");
    rt.println("  --status    Display 16-bit console bridge runtime status");
    rt.println("  -c <cmd>    Execute command through the console bridge");
    rt.println("  /?          Display this help message");
}

fn printStatus() void {
    var cwd_buf: [260]u8 = @splat(0);
    const cwd_len = rt.GetCurrentDirectoryA(259, &cwd_buf);
    const cwd = if (cwd_len > 0) cwd_buf[0..cwd_len] else ".";

    rt.println("Vodka 16-bit Old-App Console Bridge (winoldap16.exe)");
    rt.print("  Bridge PID   : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");
    rt.print("  Working Dir  : ");
    rt.println(cwd);
    rt.print("  StdOut Handle: ");
    rt.printHex(rt.GetStdHandle(rt.STD_OUTPUT_HANDLE));
    rt.println("");
    rt.println("  Console Mode : Active (Win32 Native Pipe/TTY Pass-Through)");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();
    const first = it.next() orelse {
        printStatus();
        rt.ExitProcess(0);
    };

    if (rt.eqlIgnoreCase(first, "/?") or rt.eqlIgnoreCase(first, "-h") or rt.eqlIgnoreCase(first, "--help")) {
        printUsage();
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(first, "--version") or rt.eqlIgnoreCase(first, "-v") or rt.eqlIgnoreCase(first, "/v")) {
        rt.println("winoldap16.exe 1.0.0 — Vodka 16-bit Old-App Console Bridge");
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(first, "--status") or rt.eqlIgnoreCase(first, "-status") or rt.eqlIgnoreCase(first, "/status")) {
        printStatus();
        rt.ExitProcess(0);
    }

    var cmd_buf: [1024]u8 = @splat(0);
    var cmd_len: usize = 0;

    if (rt.eqlIgnoreCase(first, "-c") or rt.eqlIgnoreCase(first, "/c")) {
        const tail = it.rest();
        if (tail.len == 0) {
            rt.eprintln("winoldap16: missing command after -c");
            rt.ExitProcess(1);
        }
        const n = @min(tail.len, cmd_buf.len - 1);
        @memcpy(cmd_buf[0..n], tail[0..n]);
        cmd_len = n;
    } else {
        // Reconstruct full command line starting from `first`
        var needs_quote = false;
        for (first) |c| {
            if (c == ' ' or c == '\t') {
                needs_quote = true;
                break;
            }
        }
        if (needs_quote and cmd_len < cmd_buf.len - 1) {
            cmd_buf[cmd_len] = '"';
            cmd_len += 1;
        }
        const fn_len = @min(first.len, cmd_buf.len - 1 - cmd_len);
        @memcpy(cmd_buf[cmd_len .. cmd_len + fn_len], first[0..fn_len]);
        cmd_len += fn_len;
        if (needs_quote and cmd_len < cmd_buf.len - 1) {
            cmd_buf[cmd_len] = '"';
            cmd_len += 1;
        }
        const tail = it.rest();
        if (tail.len > 0 and cmd_len + 1 < cmd_buf.len - 1) {
            cmd_buf[cmd_len] = ' ';
            cmd_len += 1;
            const tn = @min(tail.len, cmd_buf.len - 1 - cmd_len);
            @memcpy(cmd_buf[cmd_len .. cmd_len + tn], tail[0..tn]);
            cmd_len += tn;
        }
    }

    const code = rt.runChildProcess(cmd_buf[0..cmd_len]);
    rt.ExitProcess(code);
}
