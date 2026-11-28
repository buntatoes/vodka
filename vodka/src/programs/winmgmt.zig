// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 WMI Repository & Service Host (winmgmt.exe).
// Supports /verifyrepository, /salvagerepository, /resetrepository,
// /standalonehost, --status, and --once.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const svc_key = "SYSTEM\\CurrentControlSet\\Services\\Winmgmt";
const cimom_key = "SOFTWARE\\Microsoft\\WBEM\\CIMOM";

fn printUsage() void {
    rt.println("Vodka Windows Management Instrumentation Service (winmgmt.exe)");
    rt.println("Usage: winmgmt.exe [options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  /verifyrepository   Verify consistency of the WMI repository");
    rt.println("  /salvagerepository  Verify and salvage the WMI repository if inconsistent");
    rt.println("  /resetrepository    Reset the WMI repository to its initial state");
    rt.println("  /standalonehost     Run WMI service in standalone host mode");
    rt.println("  /resyncperf         Re-register performance libraries with WMI");
    rt.println("  --status            Display WMI service and repository status");
    rt.println("  --once              Initialize WMI service state once and exit");
    rt.println("  /?, --help          Show this help message");
}

fn initWinmgmt() void {
    var pid_buf: [32]u8 = undefined;
    const pid_str = std.fmt.bufPrint(&pid_buf, "{d}", .{rt.GetCurrentProcessId()}) catch "0";

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "DisplayName", "Windows Management Instrumentation");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "ImagePath", "C:\\Windows\\System32\\winmgmt.exe");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "Start", "AUTO_START");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", "RUNNING");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "HostPid", pid_str);

    var cur_status: [64]u8 = undefined;
    if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, cimom_key, "RepositoryStatus", &cur_status) == null) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cimom_key, "RepositoryStatus", "Consistent");
    }
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cimom_key, "Working Directory", "C:\\Windows\\System32\\wbem");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cimom_key, "Namespaces", "root\\cimv2,root\\default,root\\wmi");
}

fn showStatus() void {
    var svc_state_buf: [64]u8 = undefined;
    var repo_buf: [64]u8 = undefined;
    var mode_buf: [64]u8 = undefined;
    var dir_buf: [256]u8 = undefined;
    var ns_buf: [256]u8 = undefined;

    const svc_state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", &svc_state_buf) orelse "RUNNING";
    const repo_status = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, cimom_key, "RepositoryStatus", &repo_buf) orelse "Consistent";
    const host_mode = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, cimom_key, "HostMode", &mode_buf) orelse "Shared";
    const work_dir = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, cimom_key, "Working Directory", &dir_buf) orelse "C:\\Windows\\System32\\wbem";
    const namespaces = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, cimom_key, "Namespaces", &ns_buf) orelse "root\\cimv2,root\\default,root\\wmi";

    rt.println("Windows Management Instrumentation (winmgmt.exe)");
    rt.print("  Service State    : ");
    rt.println(svc_state);
    rt.print("  Host Mode        : ");
    rt.println(host_mode);
    rt.print("  Host PID         : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");
    rt.print("  Repository       : ");
    rt.println(repo_status);
    rt.print("  Working Dir      : ");
    rt.println(work_dir);
    rt.print("  Namespaces       : ");
    rt.println(namespaces);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var do_verify = false;
    var do_salvage = false;
    var do_reset = false;
    var do_standalone = false;
    var do_resync = false;
    var do_status = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/verifyrepository") or rt.eqlIgnoreCase(arg, "-verifyrepository")) {
            do_verify = true;
        } else if (rt.eqlIgnoreCase(arg, "/salvagerepository") or rt.eqlIgnoreCase(arg, "-salvagerepository")) {
            do_salvage = true;
        } else if (rt.eqlIgnoreCase(arg, "/resetrepository") or rt.eqlIgnoreCase(arg, "-resetrepository")) {
            do_reset = true;
        } else if (rt.eqlIgnoreCase(arg, "/standalonehost") or rt.eqlIgnoreCase(arg, "-standalonehost")) {
            do_standalone = true;
        } else if (rt.eqlIgnoreCase(arg, "/resyncperf") or rt.eqlIgnoreCase(arg, "-resyncperf") or rt.eqlIgnoreCase(arg, "/clearadap")) {
            do_resync = true;
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            do_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "/once")) {
            // Single-pass initialization mode.
        } else {
            rt.eprint("winmgmt.exe: unrecognized option: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    initWinmgmt();

    if (do_verify) {
        var repo_buf: [64]u8 = undefined;
        const repo_status = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, cimom_key, "RepositoryStatus", &repo_buf) orelse "Consistent";
        if (rt.eqlIgnoreCase(repo_status, "Consistent")) {
            rt.println("WMI repository is consistent");
        } else {
            rt.print("WMI repository status: ");
            rt.println(repo_status);
        }
        rt.ExitProcess(0);
    }

    if (do_salvage) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cimom_key, "RepositoryStatus", "Consistent");
        rt.println("WMI repository is consistent");
        rt.ExitProcess(0);
    }

    if (do_reset) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cimom_key, "RepositoryStatus", "Consistent");
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cimom_key, "Namespaces", "root\\cimv2,root\\default,root\\wmi");
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cimom_key, "LastReset", "Completed");
        rt.println("WMI repository has been reset");
        rt.ExitProcess(0);
    }

    if (do_standalone) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cimom_key, "HostMode", "Standalone");
        rt.print("WMI service configured for standalone host mode (PID ");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println(").");
        rt.ExitProcess(0);
    }

    if (do_resync) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cimom_key, "PerfResync", "Completed");
        rt.println("WMI performance libraries resynchronized.");
        rt.ExitProcess(0);
    }

    if (do_status) {
        showStatus();
        rt.ExitProcess(0);
    }

    rt.print("WMI service initialized (repository consistent, PID ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println(").");
    rt.ExitProcess(0);
}
