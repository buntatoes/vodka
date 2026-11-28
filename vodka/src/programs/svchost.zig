// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 Service Host Launcher (svchost.exe).
// Supports -k <group>, -p, -s <service>, --status, and --once; queries
// HKLM\SYSTEM\CurrentControlSet\Services\<svc>\Parameters\ServiceDll
// and attempts LoadLibraryA when present.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn printUsage() void {
    rt.println("Vodka Service Host Process (svchost.exe)");
    rt.println("Usage: svchost.exe -k <group> [-p] [-s <service>] [--status] [--once]");
    rt.println("");
    rt.println("Options:");
    rt.println("  -k <group>    Service host group name (e.g. netsvcs, LocalService, DcomLaunch)");
    rt.println("  -p            Enable per-service process isolation");
    rt.println("  -s <service>  Host a specific service within the group");
    rt.println("  --status      Report service host status and ServiceDll lookup");
    rt.println("  --once        Run host initialization once and exit");
    rt.println("  /?, --help    Show this help message");
}

fn defaultGroupServices(group: []const u8) []const []const u8 {
    if (rt.eqlIgnoreCase(group, "netsvcs")) {
        return &[_][]const u8{ "wuauserv", "Winmgmt", "TermService" };
    } else if (rt.eqlIgnoreCase(group, "DcomLaunch")) {
        return &[_][]const u8{ "PlugPlay", "DcomLaunch" };
    } else if (rt.eqlIgnoreCase(group, "rpcss")) {
        return &[_][]const u8{"RpcSs"};
    } else if (rt.eqlIgnoreCase(group, "NetworkService")) {
        return &[_][]const u8{"Dnscache"};
    } else if (rt.eqlIgnoreCase(group, "LocalService") or rt.eqlIgnoreCase(group, "LocalServiceNetworkRestricted")) {
        return &[_][]const u8{ "EventLog", "Dhcp" };
    }
    return &[_][]const u8{};
}

fn hostService(svc_name: []const u8, group: []const u8, isolated: bool) void {
    var svc_key_buf: [256]u8 = undefined;
    const svc_key = std.fmt.bufPrint(&svc_key_buf, "SYSTEM\\CurrentControlSet\\Services\\{s}", .{svc_name}) catch return;
    var param_key_buf: [320]u8 = undefined;
    const param_key = std.fmt.bufPrint(&param_key_buf, "SYSTEM\\CurrentControlSet\\Services\\{s}\\Parameters", .{svc_name}) catch return;

    var pid_buf: [32]u8 = undefined;
    const pid_str = std.fmt.bufPrint(&pid_buf, "{d}", .{rt.GetCurrentProcessId()}) catch "0";
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", "RUNNING");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "HostGroup", group);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "HostPid", pid_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "Isolated", if (isolated) "1" else "0");

    rt.print("  Service: ");
    rt.print(svc_name);

    var dll_buf: [512]u8 = undefined;
    if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, param_key, "ServiceDll", &dll_buf)) |dll_path| {
        if (dll_path.len > 0) {
            rt.print(" | ServiceDll=");
            rt.print(dll_path);
            var zbuf: [512]u8 = @splat(0);
            const mod = rt.LoadLibraryA(rt.copyZ(&zbuf, dll_path));
            if (mod != 0) {
                var main_buf: [128]u8 = undefined;
                const entry_name = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, param_key, "ServiceMain", &main_buf) orelse "ServiceMain";
                var entry_z: [128]u8 = @splat(0);
                const proc = rt.GetProcAddress(mod, rt.copyZ(&entry_z, entry_name));
                rt.print(" [LOADED");
                if (proc != null) {
                    rt.print(", ");
                    rt.print(entry_name);
                    rt.print(" resolved]");
                } else {
                    rt.print(", no ServiceMain export]");
                }
                rt.println("");
                return;
            } else {
                rt.println(" [LoadLibraryA unavailable]");
                return;
            }
        }
    }
    rt.println(" | hosted (no ServiceDll configured)");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var group: ?[]const u8 = null;
    var single_service: ?[]const u8 = null;
    var isolated = false;
    var status_only = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-k") or rt.eqlIgnoreCase(arg, "/k")) {
            group = args.next() orelse {
                rt.eprintln("svchost.exe: -k requires a service group name.");
                rt.ExitProcess(1);
            };
        } else if (rt.eqlIgnoreCase(arg, "-s") or rt.eqlIgnoreCase(arg, "/s")) {
            single_service = args.next() orelse {
                rt.eprintln("svchost.exe: -s requires a service name.");
                rt.ExitProcess(1);
            };
        } else if (rt.eqlIgnoreCase(arg, "-p") or rt.eqlIgnoreCase(arg, "/p")) {
            isolated = true;
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            status_only = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "/once")) {
            // Supported no-op flag; host always runs cleanly without blocking indefinitely.
        } else {
            rt.eprint("svchost.exe: unrecognized argument: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    const effective_group = group orelse "default";

    rt.print("svchost.exe [group=");
    rt.print(effective_group);
    rt.print(", pid=");
    rt.printU64(rt.GetCurrentProcessId());
    if (isolated) rt.print(", isolated");
    rt.println("]");

    if (status_only and group == null and single_service == null) {
        rt.println("  State: READY (use -k <group> or -s <service> to host services)");
        rt.ExitProcess(0);
    }

    if (single_service) |svc| {
        hostService(svc, effective_group, isolated);
        rt.ExitProcess(0);
    }

    // Check HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Svchost for group membership.
    var grp_buf: [512]u8 = undefined;
    if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Svchost", effective_group, &grp_buf)) |members| {
        if (members.len > 0) {
            var it = std.mem.tokenizeAny(u8, members, " ,\t\r\n;");
            var count: usize = 0;
            while (it.next()) |svc| {
                hostService(svc, effective_group, isolated);
                count += 1;
            }
            if (count > 0) rt.ExitProcess(0);
        }
    }

    const defaults = defaultGroupServices(effective_group);
    if (defaults.len > 0) {
        for (defaults) |svc| {
            hostService(svc, effective_group, isolated);
        }
    } else {
        rt.print("  No services configured for group '");
        rt.print(effective_group);
        rt.println("'.");
    }

    rt.ExitProcess(0);
}
