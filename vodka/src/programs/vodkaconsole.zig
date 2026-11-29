// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkaconsole.exe — From-scratch Vodka Console Host.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn printUsage() void {
    rt.println("Vodka Console Host (vodkaconsole)");
    rt.println("Usage: vodkaconsole.exe [--backend=curses|user] [--title <title>] [--] [command [args...]]");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var backend: []const u8 = "user";
    var title: []const u8 = "Vodka Console";
    var cmd_buf: [1024]u8 = @splat(0);
    var cmd_len: usize = 0;

    while (args.next()) |arg| {
        if (cmd_len == 0) {
            if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
                printUsage();
                rt.ExitProcess(0);
            } else if (rt.startsWithIgnoreCase(arg, "--backend=")) {
                const val = arg[10..];
                if (rt.eqlIgnoreCase(val, "curses")) {
                    backend = "curses";
                } else if (rt.eqlIgnoreCase(val, "user")) {
                    backend = "user";
                } else {
                    rt.eprint("vodkaconsole: invalid backend: ");
                    rt.eprintln(val);
                    rt.ExitProcess(1);
                }
                continue;
            } else if (rt.eqlIgnoreCase(arg, "--backend")) {
                const val = args.next() orelse {
                    rt.eprintln("vodkaconsole: --backend requires curses or user");
                    rt.ExitProcess(1);
                };
                if (rt.eqlIgnoreCase(val, "curses")) {
                    backend = "curses";
                } else if (rt.eqlIgnoreCase(val, "user")) {
                    backend = "user";
                } else {
                    rt.eprint("vodkaconsole: invalid backend: ");
                    rt.eprintln(val);
                    rt.ExitProcess(1);
                }
                continue;
            } else if (rt.eqlIgnoreCase(arg, "--curses")) {
                backend = "curses";
                continue;
            } else if (rt.eqlIgnoreCase(arg, "--user")) {
                backend = "user";
                continue;
            } else if (rt.eqlIgnoreCase(arg, "--title") or rt.eqlIgnoreCase(arg, "-t")) {
                title = args.next() orelse "Vodka Console";
                continue;
            } else if (std.mem.eql(u8, arg, "--")) {
                const rest = args.rest();
                if (rest.len > 0) {
                    const n = @min(rest.len, cmd_buf.len - 1);
                    @memcpy(cmd_buf[0..n], rest[0..n]);
                    cmd_len = n;
                }
                break;
            }
        }

        if (cmd_len > 0 and cmd_len + 1 < cmd_buf.len) {
            cmd_buf[cmd_len] = ' ';
            cmd_len += 1;
        }
        const needs_quote = std.mem.indexOfScalar(u8, arg, ' ') != null;
        if (needs_quote and cmd_len + 1 < cmd_buf.len) {
            cmd_buf[cmd_len] = '"';
            cmd_len += 1;
        }
        const n = @min(arg.len, cmd_buf.len - 1 - cmd_len);
        @memcpy(cmd_buf[cmd_len .. cmd_len + n], arg[0..n]);
        cmd_len += n;
        if (needs_quote and cmd_len + 1 < cmd_buf.len) {
            cmd_buf[cmd_len] = '"';
            cmd_len += 1;
        }
    }

    if (cmd_len > 0) {
        const child_cmd = cmd_buf[0..cmd_len];
        const code = rt.runChildProcess(child_cmd);
        rt.ExitProcess(code);
    }

    var cwd_buf: [512]u8 = @splat(0);
    const cwd_len = rt.GetCurrentDirectoryA(cwd_buf.len, &cwd_buf);
    const pid = rt.GetCurrentProcessId();

    rt.println("Vodka Console Host");
    rt.print("  Title:   ");
    rt.println(title);
    rt.print("  Backend: ");
    rt.println(backend);
    rt.print("  PID:     ");
    rt.printU64(pid);
    rt.println("");
    rt.print("  CWD:     ");
    rt.println(cwd_buf[0..@min(@as(usize, cwd_len), cwd_buf.len)]);

    if (std.mem.eql(u8, backend, "user")) {
        _ = rt.presentGuiWindow(title, 800, 500);
    }
    rt.ExitProcess(0);
}
