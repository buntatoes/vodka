// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkadevice.exe — From-scratch Kernel Device Driver Host.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const SERVICES_ROOT = "SYSTEM\\CurrentControlSet\\Services\\";

const BUILTIN_SERVICES = [_][]const u8{
    "MountMgr",
    "Null",
    "Beep",
    "Afd",
    "Tcpip",
    "HidUsb",
    "XInput",
    "VodkaBus",
};

fn printUsage() void {
    rt.println("Vodka Kernel Device Driver Host (vodkadevice)");
    rt.println("Usage: vodkadevice.exe [--status] [--list] [<driver_service>]");
}

fn showStatus() void {
    const pid = rt.GetCurrentProcessId();
    const ver = rt.GetVersion();
    const major = ver & 0xFF;
    const minor = (ver >> 8) & 0xFF;
    const build = (ver >> 16) & 0xFFFF;
    rt.println("Vodka Kernel Device Driver Host");
    rt.print("  State:   ready\r\n");
    rt.print("  HostPID: ");
    rt.printU64(pid);
    rt.println("");
    rt.print("  NTVer:   ");
    rt.printU64(major);
    rt.print(".");
    rt.printU64(minor);
    rt.print(" (Build ");
    rt.printU64(build);
    rt.println(")");
}

fn queryDriverService(svc_name: []const u8) bool {
    var key_buf: [384]u8 = @splat(0);
    const subkey = std.fmt.bufPrint(&key_buf, "{s}{s}", .{ SERVICES_ROOT, svc_name }) catch return false;

    var disp_buf: [256]u8 = @splat(0);
    var img_buf: [256]u8 = @splat(0);
    var grp_buf: [128]u8 = @splat(0);
    var start_buf: [64]u8 = @splat(0);
    var type_buf: [64]u8 = @splat(0);

    const disp = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "DisplayName", &disp_buf);
    const img = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "ImagePath", &img_buf);
    const grp = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "Group", &grp_buf);
    const start = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "Start", &start_buf);
    const svc_type = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "Type", &type_buf);

    rt.print("Service: HKLM\\");
    rt.println(subkey);
    if (disp == null and img == null and grp == null and start == null and svc_type == null) {
        rt.println("  Status: not registered in Registry");
        return false;
    }
    rt.println("  Status: registered");
    if (disp) |v| {
        rt.print("  DisplayName: ");
        rt.println(v);
    }
    if (img) |v| {
        rt.print("  ImagePath:   ");
        rt.println(v);
    }
    if (grp) |v| {
        rt.print("  Group:       ");
        rt.println(v);
    }
    if (start) |v| {
        rt.print("  Start:       ");
        rt.println(v);
    }
    if (svc_type) |v| {
        rt.print("  Type:        ");
        rt.println(v);
    }
    return true;
}

fn listServices() void {
    rt.println("=== Kernel Device Services ===");
    for (BUILTIN_SERVICES) |svc| {
        var key_buf: [384]u8 = @splat(0);
        const subkey = std.fmt.bufPrint(&key_buf, "{s}{s}", .{ SERVICES_ROOT, svc }) catch continue;
        var img_buf: [256]u8 = @splat(0);
        const img = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, subkey, "ImagePath", &img_buf);
        rt.print("  ");
        rt.print(svc);
        if (img) |path| {
            rt.print("  [registered] ");
            rt.println(path);
        } else {
            rt.println("  [built-in]");
        }
    }
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var did_action = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--status")) {
            did_action = true;
            showStatus();
        } else if (rt.eqlIgnoreCase(arg, "--list")) {
            did_action = true;
            listServices();
        } else {
            did_action = true;
            _ = queryDriverService(arg);
        }
    }

    if (!did_action) {
        showStatus();
    }
    rt.ExitProcess(0);
}
