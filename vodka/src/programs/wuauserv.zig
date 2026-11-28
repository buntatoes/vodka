// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 Windows Update Service Host (wuauserv.exe).
// Initializes HKLM\SYSTEM\CurrentControlSet\Services\wuauserv and reports
// update agent readiness.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const svc_key = "SYSTEM\\CurrentControlSet\\Services\\wuauserv";
const wu_key = "SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\WindowsUpdate\\Auto Update";

fn printUsage() void {
    rt.println("Vodka Windows Update Service Host (wuauserv.exe)");
    rt.println("Usage: wuauserv.exe [options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --status    Display Windows Update service and agent readiness");
    rt.println("  --check     Check local update agent status");
    rt.println("  --once      Initialize Windows Update service state once and exit");
    rt.println("  /?, --help  Show this help message");
}

fn initWuService() void {
    var pid_buf: [32]u8 = undefined;
    const pid_str = std.fmt.bufPrint(&pid_buf, "{d}", .{rt.GetCurrentProcessId()}) catch "0";

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "DisplayName", "Windows Update");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "ImagePath", "C:\\Windows\\System32\\wuauserv.exe");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "Start", "DEMAND_START");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", "RUNNING");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "HostPid", pid_str);

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, wu_key, "AgentState", "Ready");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, wu_key, "AgentVersion", "10.0.19041.1");
    var opt_buf: [32]u8 = undefined;
    if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, wu_key, "AUOptions", &opt_buf) == null) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, wu_key, "AUOptions", "2");
    }
}

fn showStatus() void {
    var st_buf: [64]u8 = undefined;
    var ag_buf: [64]u8 = undefined;
    var ver_buf: [64]u8 = undefined;
    var opt_buf: [32]u8 = undefined;

    const state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", &st_buf) orelse "RUNNING";
    const agent = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, wu_key, "AgentState", &ag_buf) orelse "Ready";
    const ver = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, wu_key, "AgentVersion", &ver_buf) orelse "10.0.19041.1";
    const au_opt = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, wu_key, "AUOptions", &opt_buf) orelse "2";

    rt.println("Windows Update Service (wuauserv.exe)");
    rt.print("  Service State  : ");
    rt.println(state);
    rt.print("  Host PID       : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");
    rt.print("  Update Agent   : ");
    rt.print(agent);
    rt.print(" (version ");
    rt.print(ver);
    rt.println(")");
    rt.print("  AU Policy      : ");
    rt.print(au_opt);
    rt.println(" (Notify before download)");
    rt.println("  Pending Reboot : No");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var mode_status = false;
    var mode_check = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            mode_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--check") or rt.eqlIgnoreCase(arg, "/check")) {
            mode_check = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "/once")) {
            // Single-pass initialization mode.
        } else {
            rt.eprint("wuauserv.exe: unrecognized option: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    initWuService();
    if (mode_status) {
        showStatus();
    } else if (mode_check) {
        rt.println("Windows Update Agent: Ready (0 pending updates).");
    } else {
        rt.print("Windows Update Service initialized (update agent ready, PID ");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println(").");
    }
    rt.ExitProcess(0);
}
