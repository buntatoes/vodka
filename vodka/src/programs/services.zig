// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 Service Control Manager (services.exe).
// Initializes core HKLM\SYSTEM\CurrentControlSet\Services state and reports
// active services with --status, --list, and --once support.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const CoreService = struct {
    name: []const u8,
    display_name: []const u8,
    image_path: []const u8,
    start_type: []const u8,
    initial_state: []const u8,
};

const core_services = [_]CoreService{
    .{
        .name = "RpcSs",
        .display_name = "Remote Procedure Call (RPC)",
        .image_path = "C:\\Windows\\System32\\rpcss.exe",
        .start_type = "AUTO_START",
        .initial_state = "RUNNING",
    },
    .{
        .name = "PlugPlay",
        .display_name = "Plug and Play",
        .image_path = "C:\\Windows\\System32\\plugplay.exe",
        .start_type = "AUTO_START",
        .initial_state = "RUNNING",
    },
    .{
        .name = "Spooler",
        .display_name = "Print Spooler",
        .image_path = "C:\\Windows\\System32\\spoolsv.exe",
        .start_type = "AUTO_START",
        .initial_state = "RUNNING",
    },
    .{
        .name = "TermService",
        .display_name = "Remote Desktop Services",
        .image_path = "C:\\Windows\\System32\\termsv.exe",
        .start_type = "DEMAND_START",
        .initial_state = "RUNNING",
    },
    .{
        .name = "Winmgmt",
        .display_name = "Windows Management Instrumentation",
        .image_path = "C:\\Windows\\System32\\winmgmt.exe",
        .start_type = "AUTO_START",
        .initial_state = "RUNNING",
    },
    .{
        .name = "wuauserv",
        .display_name = "Windows Update",
        .image_path = "C:\\Windows\\System32\\wuauserv.exe",
        .start_type = "DEMAND_START",
        .initial_state = "RUNNING",
    },
    .{
        .name = "FontCache3.0.0.0",
        .display_name = "Windows Presentation Foundation Font Cache 3.0.0.0",
        .image_path = "C:\\Windows\\System32\\presentationfontcache.exe",
        .start_type = "DEMAND_START",
        .initial_state = "RUNNING",
    },
    .{
        .name = "EventLog",
        .display_name = "Windows Event Log",
        .image_path = "C:\\Windows\\System32\\svchost.exe -k LocalServiceNetworkRestricted",
        .start_type = "AUTO_START",
        .initial_state = "RUNNING",
    },
    .{
        .name = "Dhcp",
        .display_name = "DHCP Client",
        .image_path = "C:\\Windows\\System32\\svchost.exe -k LocalServiceNetworkRestricted",
        .start_type = "AUTO_START",
        .initial_state = "RUNNING",
    },
    .{
        .name = "Dnscache",
        .display_name = "DNS Client",
        .image_path = "C:\\Windows\\System32\\svchost.exe -k NetworkService",
        .start_type = "AUTO_START",
        .initial_state = "RUNNING",
    },
};

const RegOpenKeyExAFn = *const fn (usize, [*:0]const u8, u32, u32, *usize) callconv(.winapi) i32;
const RegEnumKeyExAFn = *const fn (usize, u32, [*]u8, *u32, ?*u32, ?[*]u8, ?*u32, ?*anyopaque) callconv(.winapi) i32;
const RegCloseKeyFn = *const fn (usize) callconv(.winapi) i32;

fn printUsage() void {
    rt.println("Vodka Service Control Manager (services.exe)");
    rt.println("Usage: services.exe [options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --status    Display Service Control Manager status and summary");
    rt.println("  --list      List registered services and their current state");
    rt.println("  --once      Initialize core service database once and exit");
    rt.println("  /?, --help  Show this help message");
}

fn formatSvcKey(buf: []u8, svc_name: []const u8) []const u8 {
    return std.fmt.bufPrint(buf, "SYSTEM\\CurrentControlSet\\Services\\{s}", .{svc_name}) catch "";
}

fn initCoreServices() usize {
    var pid_buf: [32]u8 = undefined;
    const pid_str = std.fmt.bufPrint(&pid_buf, "{d}", .{rt.GetCurrentProcessId()}) catch "0";
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, "SYSTEM\\CurrentControlSet\\Control\\ServiceControlManager", "Status", "RUNNING");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, "SYSTEM\\CurrentControlSet\\Control\\ServiceControlManager", "Database", "ServicesActive");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, "SYSTEM\\CurrentControlSet\\Control\\ServiceControlManager", "Pid", pid_str);

    var initialized: usize = 0;
    for (core_services) |svc| {
        var key_buf: [256]u8 = undefined;
        const subkey = formatSvcKey(&key_buf, svc.name);
        if (subkey.len == 0) continue;

        var existing: [128]u8 = undefined;
        if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "DisplayName", &existing) == null) {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, subkey, "DisplayName", svc.display_name);
        }
        if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "ImagePath", &existing) == null) {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, subkey, "ImagePath", svc.image_path);
        }
        if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "Start", &existing) == null) {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, subkey, "Start", svc.start_type);
        }
        if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "State", &existing) == null) {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, subkey, "State", svc.initial_state);
        }
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, subkey, "ObjectName", "LocalSystem");
        initialized += 1;
    }
    return initialized;
}

fn isCoreService(name: []const u8) bool {
    for (core_services) |svc| {
        if (rt.eqlIgnoreCase(svc.name, name)) return true;
    }
    return false;
}

fn printServiceRow(name: []const u8, state: []const u8, display: []const u8) void {
    rt.print("  ");
    rt.print(name);
    if (name.len < 20) {
        var pad: usize = 20 - name.len;
        while (pad > 0) : (pad -= 1) rt.print(" ");
    } else {
        rt.print(" ");
    }
    rt.print(state);
    if (state.len < 10) {
        var pad: usize = 10 - state.len;
        while (pad > 0) : (pad -= 1) rt.print(" ");
    } else {
        rt.print(" ");
    }
    rt.println(display);
}

fn listServices() void {
    rt.println("Vodka Service Control Manager - Registered Services:");
    rt.println("  SERVICE_NAME        STATE     DISPLAY_NAME");
    rt.println("  ------------------- --------- -----------------------------------------------");

    var total: usize = 0;
    var running: usize = 0;

    for (core_services) |svc| {
        var key_buf: [256]u8 = undefined;
        const subkey = formatSvcKey(&key_buf, svc.name);
        var state_buf: [64]u8 = undefined;
        var disp_buf: [192]u8 = undefined;
        const state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "State", &state_buf) orelse svc.initial_state;
        const disp = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "DisplayName", &disp_buf) orelse svc.display_name;
        printServiceRow(svc.name, state, disp);
        total += 1;
        if (rt.eqlIgnoreCase(state, "RUNNING")) running += 1;
    }

    // Enumerate any additional services registered under HKLM\SYSTEM\CurrentControlSet\Services.
    const adv = rt.LoadLibraryA("advapi32.dll");
    if (adv != 0) {
        const pOpen = rt.GetProcAddress(adv, "RegOpenKeyExA");
        const pEnum = rt.GetProcAddress(adv, "RegEnumKeyExA");
        const pClose = rt.GetProcAddress(adv, "RegCloseKey");
        if (pOpen != null and pEnum != null and pClose != null) {
            const regOpen: RegOpenKeyExAFn = @ptrCast(@alignCast(pOpen.?));
            const regEnum: RegEnumKeyExAFn = @ptrCast(@alignCast(pEnum.?));
            const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose.?));
            var root_key: usize = 0;
            if (regOpen(rt.HKEY_LOCAL_MACHINE, "SYSTEM\\CurrentControlSet\\Services", 0, rt.KEY_READ, &root_key) == 0) {
                defer _ = regClose(root_key);
                var idx: u32 = 0;
                while (idx < 256) : (idx += 1) {
                    var name_buf: [128]u8 = @splat(0);
                    var name_len: u32 = name_buf.len - 1;
                    if (regEnum(root_key, idx, &name_buf, &name_len, null, null, null, null) != 0) break;
                    const svc_name = name_buf[0..name_len];
                    if (svc_name.len == 0 or isCoreService(svc_name)) continue;

                    var key_buf: [256]u8 = undefined;
                    const subkey = formatSvcKey(&key_buf, svc_name);
                    var state_buf: [64]u8 = undefined;
                    var disp_buf: [192]u8 = undefined;
                    const state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "State", &state_buf) orelse "STOPPED";
                    const disp = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "DisplayName", &disp_buf) orelse svc_name;
                    printServiceRow(svc_name, state, disp);
                    total += 1;
                    if (rt.eqlIgnoreCase(state, "RUNNING")) running += 1;
                }
            }
        }
    }

    rt.print("\r\nTotal services: ");
    rt.printU64(total);
    rt.print(" (Running: ");
    rt.printU64(running);
    rt.println(")");
}

fn showStatus() void {
    var status_buf: [64]u8 = undefined;
    var db_buf: [64]u8 = undefined;
    const status = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, "SYSTEM\\CurrentControlSet\\Control\\ServiceControlManager", "Status", &status_buf) orelse "RUNNING";
    const db = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, "SYSTEM\\CurrentControlSet\\Control\\ServiceControlManager", "Database", &db_buf) orelse "ServicesActive";

    var running: usize = 0;
    for (core_services) |svc| {
        var key_buf: [256]u8 = undefined;
        const subkey = formatSvcKey(&key_buf, svc.name);
        var state_buf: [64]u8 = undefined;
        const state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "State", &state_buf) orelse svc.initial_state;
        if (rt.eqlIgnoreCase(state, "RUNNING")) running += 1;
    }

    rt.println("Service Control Manager (services.exe)");
    rt.print("  State          : ");
    rt.println(status);
    rt.print("  Database       : ");
    rt.println(db);
    rt.print("  Host PID       : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");
    rt.print("  Core Services  : ");
    rt.printU64(running);
    rt.print(" / ");
    rt.printU64(core_services.len);
    rt.println(" running");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var mode_list = false;
    var mode_status = false;
    var mode_once = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--list") or rt.eqlIgnoreCase(arg, "/list")) {
            mode_list = true;
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            mode_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "/once")) {
            mode_once = true;
        } else {
            rt.eprint("services.exe: unrecognized option: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    const count = initCoreServices();
    if (mode_list) {
        listServices();
    } else if (mode_status) {
        showStatus();
    } else {
        rt.print("Service Control Manager initialized (");
        rt.printU64(count);
        rt.print(" core services active, PID ");
        rt.printU64(rt.GetCurrentProcessId());
        if (mode_once) {
            rt.println(", one-shot mode).");
        } else {
            rt.println(").");
        }
    }
    rt.ExitProcess(0);
}
