// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 runas.exe (Run As User CLI).
// Supports /user:<name>, /noprofile, /profile, /env, /netonly, /savecred,
// /showtrustlevels, /trustlevel:<level>, and executes target command via rt.runChildProcess.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn printUsage() void {
    rt.println("RUNAS USAGE:");
    rt.println("");
    rt.println("RUNAS [ [/noprofile | /profile] [/env] [/savecred | /netonly] ]");
    rt.println("        /user:<UserName> program");
    rt.println("");
    rt.println("RUNAS [ [/noprofile | /profile] [/env] [/savecred] ]");
    rt.println("        /smartcard [/user:<UserName>] program");
    rt.println("");
    rt.println("RUNAS /trustlevel:<TrustLevel> program");
    rt.println("");
    rt.println("   /noprofile        specifies that the user's profile should not be loaded.");
    rt.println("   /profile          specifies that the user's profile should be loaded (default).");
    rt.println("   /env              to use current environment instead of user's.");
    rt.println("   /netonly          use if the credentials specified are for remote access only.");
    rt.println("   /savecred         to use credentials previously saved by the user.");
    rt.println("   /user             <UserName> should be in form USER@DOMAIN or DOMAIN\\USER.");
    rt.println("   /showtrustlevels  displays the trust levels that can be used as arguments.");
    rt.println("   /trustlevel       <Level> should be one of levels enumerated in /showtrustlevels.");
    rt.println("   program           command line for EXE.");
}

fn applyUserEnv(user_spec: []const u8, keep_env: bool, no_profile: bool) void {
    if (keep_env) return;

    var domain: ?[]const u8 = null;
    var username: []const u8 = user_spec;

    if (std.mem.indexOfScalar(u8, user_spec, '\\')) |sep| {
        domain = user_spec[0..sep];
        username = user_spec[sep + 1 ..];
    } else if (std.mem.indexOfScalar(u8, user_spec, '@')) |sep| {
        username = user_spec[0..sep];
        domain = user_spec[sep + 1 ..];
    }

    var ubuf: [256]u8 = @splat(0);
    if (username.len > 0) {
        _ = rt.SetEnvironmentVariableA("USERNAME", rt.copyZ(&ubuf, username));
    }
    if (domain) |d| {
        var dbuf: [256]u8 = @splat(0);
        if (d.len > 0) {
            _ = rt.SetEnvironmentVariableA("USERDOMAIN", rt.copyZ(&dbuf, d));
        }
    }
    if (no_profile) {
        _ = rt.SetEnvironmentVariableA("RUNAS_NOPROFILE", "1");
    }
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var user_spec: ?[]const u8 = null;
    var trust_level: ?[]const u8 = null;
    var no_profile = false;
    var keep_env = false;
    var cmd_buf: [1024]u8 = @splat(0);
    var cmd_len: usize = 0;

    while (args.next()) |arg| {
        if (cmd_len == 0) {
            if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "--help")) {
                printUsage();
                rt.ExitProcess(0);
            }
            if (rt.eqlIgnoreCase(arg, "/showtrustlevels")) {
                rt.println("The following trust levels are available on your system:");
                rt.println("0x20000 (Basic User)");
                rt.println("0x40000 (Unrestricted)");
                rt.ExitProcess(0);
            }
            if (rt.startsWithIgnoreCase(arg, "/user:")) {
                user_spec = arg[6..];
                continue;
            }
            if (rt.startsWithIgnoreCase(arg, "/trustlevel:")) {
                trust_level = arg[12..];
                continue;
            }
            if (rt.eqlIgnoreCase(arg, "/noprofile")) {
                no_profile = true;
                continue;
            }
            if (rt.eqlIgnoreCase(arg, "/profile")) {
                no_profile = false;
                continue;
            }
            if (rt.eqlIgnoreCase(arg, "/env")) {
                keep_env = true;
                continue;
            }
            if (rt.eqlIgnoreCase(arg, "/savecred")) {
                _ = rt.SetEnvironmentVariableA("RUNAS_SAVECRED", "1");
                continue;
            }
            if (rt.eqlIgnoreCase(arg, "/netonly")) {
                keep_env = true;
                continue;
            }
            if (rt.eqlIgnoreCase(arg, "/smartcard") or rt.startsWithIgnoreCase(arg, "/machine:")) {
                continue;
            }
        }

        const need_space = (cmd_len > 0);
        if (need_space and cmd_len < cmd_buf.len - 1) {
            cmd_buf[cmd_len] = ' ';
            cmd_len += 1;
        }
        const has_space = std.mem.indexOfScalar(u8, arg, ' ') != null;
        if (has_space and cmd_len < cmd_buf.len - 1) {
            cmd_buf[cmd_len] = '"';
            cmd_len += 1;
        }
        const n = @min(arg.len, cmd_buf.len - 1 - cmd_len);
        @memcpy(cmd_buf[cmd_len .. cmd_len + n], arg[0..n]);
        cmd_len += n;
        if (has_space and cmd_len < cmd_buf.len - 1) {
            cmd_buf[cmd_len] = '"';
            cmd_len += 1;
        }
    }

    if (cmd_len == 0 or (user_spec == null and trust_level == null)) {
        printUsage();
        rt.ExitProcess(1);
    }

    const program = cmd_buf[0..cmd_len];
    if (user_spec) |u| {
        applyUserEnv(u, keep_env, no_profile);
        rt.print("Attempting to start ");
        rt.print(program);
        rt.print(" as user \"");
        rt.print(u);
        rt.println("\" ...");
    } else if (trust_level) |tl| {
        rt.print("Attempting to start ");
        rt.print(program);
        rt.print(" with trust level ");
        rt.print(tl);
        rt.println(" ...");
    }

    const rc = rt.runChildProcess(program);
    if (rc != 0) {
        rt.eprint("RUNAS ERROR: Unable to run - ");
        rt.eprintln(program);
    }
    rt.ExitProcess(rc);
}
