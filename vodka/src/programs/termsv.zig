// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 Remote Desktop / Terminal Services Host (termsv.exe).
// Initializes HKLM\SYSTEM\CurrentControlSet\Services\TermService and reports
// Session 1 console state.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const svc_key = "SYSTEM\\CurrentControlSet\\Services\\TermService";
const ts_key = "SYSTEM\\CurrentControlSet\\Control\\Terminal Server";

fn printUsage() void {
    rt.println("Vodka Terminal Services Host (termsv.exe)");
    rt.println("Usage: termsv.exe [options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --status    Display Terminal Services status and Session 1 console state");
    rt.println("  --sessions  List active terminal sessions");
    rt.println("  --once      Initialize Terminal Services state once and exit");
    rt.println("  /?, --help  Show this help message");
}

fn getCurrentUser(buf: []u8) []const u8 {
    const n = rt.GetEnvironmentVariableA("USERNAME", buf.ptr, @intCast(buf.len));
    if (n > 0 and n < buf.len) return buf[0..n];
    return "Administrator";
}

fn getHostName(buf: []u8) []const u8 {
    var sz: u32 = @intCast(buf.len);
    if (rt.GetComputerNameA(buf.ptr, &sz) != 0 and sz > 0) {
        return buf[0..sz];
    }
    return "VODKA-PC";
}

fn initTermService() void {
    var pid_buf: [32]u8 = undefined;
    const pid_str = std.fmt.bufPrint(&pid_buf, "{d}", .{rt.GetCurrentProcessId()}) catch "0";

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "DisplayName", "Remote Desktop Services");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "ImagePath", "C:\\Windows\\System32\\termsv.exe");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "Start", "DEMAND_START");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", "RUNNING");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "HostPid", pid_str);

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ts_key, "ActiveConsoleSessionId", "1");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ts_key, "SessionState", "Active");
    var deny_buf: [32]u8 = undefined;
    if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, ts_key, "fDenyTSConnections", &deny_buf) == null) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ts_key, "fDenyTSConnections", "1");
    }
}

fn printSessions() void {
    var user_buf: [128]u8 = @splat(0);
    const user = getCurrentUser(&user_buf);
    rt.println(" SESSIONNAME       USERNAME                 ID  STATE   TYPE");
    rt.println(" services                                    0  Disc");
    rt.print(">console           ");
    rt.print(user);
    if (user.len < 24) {
        var pad: usize = 24 - user.len;
        while (pad > 0) : (pad -= 1) rt.print(" ");
    } else {
        rt.print(" ");
    }
    rt.println("  1  Active  wdcon");
}

fn showStatus() void {
    var state_buf: [64]u8 = undefined;
    var sess_buf: [32]u8 = undefined;
    var host_buf: [128]u8 = @splat(0);
    var user_buf: [128]u8 = @splat(0);

    const state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", &state_buf) orelse "RUNNING";
    const sess_id = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, ts_key, "ActiveConsoleSessionId", &sess_buf) orelse "1";
    const host = getHostName(&host_buf);
    const user = getCurrentUser(&user_buf);

    rt.println("Remote Desktop / Terminal Services (termsv.exe)");
    rt.print("  State            : ");
    rt.println(state);
    rt.print("  Host PID         : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");
    rt.print("  Computer         : ");
    rt.println(host);
    rt.print("  Console Session  : Session ");
    rt.print(sess_id);
    rt.print(" (Active, user=");
    rt.print(user);
    rt.println(")");
    rt.println("");
    printSessions();
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var mode_status = false;
    var mode_sessions = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            mode_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--sessions") or rt.eqlIgnoreCase(arg, "/sessions")) {
            mode_sessions = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "/once")) {
            // Single-pass initialization mode.
        } else {
            rt.eprint("termsv.exe: unrecognized option: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    initTermService();
    if (mode_sessions) {
        printSessions();
    } else if (mode_status) {
        showStatus();
    } else {
        rt.print("Terminal Services ready (Session 1 console active, PID ");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println(").");
    }
    rt.ExitProcess(0);
}
