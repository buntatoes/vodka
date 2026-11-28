// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 dpnsvr.exe — DirectPlay8 Enumerating Server.
// Initializes HKLM\Software\Microsoft\DirectPlay8 and service provider keys,
// supporting --status and --once modes.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const DP8_ROOT = "Software\\Microsoft\\DirectPlay8";

const Dp8Provider = struct {
    subkey: []const u8,
    name: []const u8,
    guid: []const u8,
};

const DP8_PROVIDERS = [_]Dp8Provider{
    .{
        .subkey = "Software\\Microsoft\\DirectPlay8\\Service Providers\\DirectPlay8 TCP/IP Service Provider",
        .name = "DirectPlay8 TCP/IP Service Provider",
        .guid = "{EBFE7BA0-628D-11D2-AE0F-006097B01411}",
    },
    .{
        .subkey = "Software\\Microsoft\\DirectPlay8\\Service Providers\\DirectPlay8 IPX Service Provider",
        .name = "DirectPlay8 IPX Service Provider",
        .guid = "{53934290-628D-11D2-AE0F-006097B01411}",
    },
    .{
        .subkey = "Software\\Microsoft\\DirectPlay8\\Service Providers\\DirectPlay8 Serial Service Provider",
        .name = "DirectPlay8 Serial Service Provider",
        .guid = "{743B5D60-628D-11D2-AE0F-006097B01411}",
    },
    .{
        .subkey = "Software\\Microsoft\\DirectPlay8\\Service Providers\\DirectPlay8 Modem Service Provider",
        .name = "DirectPlay8 Modem Service Provider",
        .guid = "{6D4A3650-628D-11D2-AE0F-006097B01411}",
    },
};

fn initDirectPlay8Registry() u32 {
    var ok_count: u32 = 0;
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, DP8_ROOT, "Version", "8.0");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, DP8_ROOT, "ServerStatus", "Ready");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, DP8_ROOT, "EnumPort", "6073");

    for (DP8_PROVIDERS) |sp| {
        const a = rt.regSetString(rt.HKEY_LOCAL_MACHINE, sp.subkey, "Guid", sp.guid);
        const b = rt.regSetString(rt.HKEY_LOCAL_MACHINE, sp.subkey, "Friendly Name", sp.name);
        if (a and b) ok_count += 1;
    }
    return ok_count;
}

fn printStatus() void {
    rt.println("DirectPlay8 Enumerating Server (dpnsvr.exe)");
    rt.print("  Process ID     : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");

    var st_buf: [64]u8 = @splat(0);
    const status = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, DP8_ROOT, "ServerStatus", &st_buf) orelse "Uninitialized";
    var port_buf: [32]u8 = @splat(0);
    const port = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, DP8_ROOT, "EnumPort", &port_buf) orelse "6073";

    rt.print("  Registry State : ");
    rt.println(status);
    rt.print("  UDP Enum Port  : ");
    rt.println(port);
    rt.println("  Service Providers (HKLM\\Software\\Microsoft\\DirectPlay8):");

    for (DP8_PROVIDERS) |sp| {
        var gbuf: [64]u8 = @splat(0);
        const guid = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, sp.subkey, "Guid", &gbuf);
        rt.print("    - ");
        rt.print(sp.name);
        rt.print(" : ");
        if (guid) |g| {
            rt.println(g);
        } else {
            rt.println("(not registered)");
        }
    }
}

fn printUsage() void {
    rt.println("DirectPlay8 Enumerating Server (dpnsvr.exe)");
    rt.println("Usage: dpnsvr [--status] [--once] [/?]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --status   Display DirectPlay8 server and provider registration status");
    rt.println("  --once     Initialize HKLM\\Software\\Microsoft\\DirectPlay8 and exit cleanly");
    rt.println("  /?         Display this help message");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();
    var show_status = false;
    var once_mode = false;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "-status") or rt.eqlIgnoreCase(arg, "/status")) {
            show_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "-once") or rt.eqlIgnoreCase(arg, "/once")) {
            once_mode = true;
        }
    }

    if (show_status) {
        printStatus();
        rt.ExitProcess(0);
    }

    const registered = initDirectPlay8Registry();
    if (once_mode) {
        rt.print("dpnsvr: initialized ");
        rt.printU64(registered);
        rt.println(" DirectPlay8 service providers (UDP port 6073).");
    }
    rt.ExitProcess(0);
}
