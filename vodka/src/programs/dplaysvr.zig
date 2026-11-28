// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 dplaysvr.exe — DirectPlay Lobby & Session Helper.
// Initializes HKLM\Software\Microsoft\DirectPlay\Service Providers registry keys
// and supports --status and --once operational modes.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const DP_BASE = "Software\\Microsoft\\DirectPlay";
const DP_SP_ROOT = "Software\\Microsoft\\DirectPlay\\Service Providers";

const ServiceProvider = struct {
    subkey: []const u8,
    guid: []const u8,
    dll_path: []const u8,
    description: []const u8,
};

const PROVIDERS = [_]ServiceProvider{
    .{
        .subkey = "Software\\Microsoft\\DirectPlay\\Service Providers\\Internet TCP/IP Connection For DirectPlay",
        .guid = "{36E95EE0-8577-11cf-960C-0080C7534E82}",
        .dll_path = "dpwsockx.dll",
        .description = "Internet TCP/IP Connection For DirectPlay",
    },
    .{
        .subkey = "Software\\Microsoft\\DirectPlay\\Service Providers\\IPX Connection For DirectPlay",
        .guid = "{685BC400-9D2C-11cf-A9CD-00AA006886E3}",
        .dll_path = "dpwsockx.dll",
        .description = "IPX Connection For DirectPlay",
    },
    .{
        .subkey = "Software\\Microsoft\\DirectPlay\\Service Providers\\Serial Connection For DirectPlay",
        .guid = "{0F1D6860-88D9-11cf-9C4E-00A0C905425E}",
        .dll_path = "dpmodemx.dll",
        .description = "Serial Connection For DirectPlay",
    },
    .{
        .subkey = "Software\\Microsoft\\DirectPlay\\Service Providers\\Modem Connection For DirectPlay",
        .guid = "{44EAA760-CB68-11cf-9C4E-00A0C905425E}",
        .dll_path = "dpmodemx.dll",
        .description = "Modem Connection For DirectPlay",
    },
};

fn initDirectPlayRegistry() u32 {
    var ok_count: u32 = 0;
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, DP_BASE, "HelperStatus", "Ready");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, DP_SP_ROOT, "DefaultProvider", "Internet TCP/IP Connection For DirectPlay");
    for (PROVIDERS) |sp| {
        const a = rt.regSetString(rt.HKEY_LOCAL_MACHINE, sp.subkey, "Guid", sp.guid);
        const b = rt.regSetString(rt.HKEY_LOCAL_MACHINE, sp.subkey, "Path", sp.dll_path);
        const c = rt.regSetString(rt.HKEY_LOCAL_MACHINE, sp.subkey, "DescriptionA", sp.description);
        if (a and b and c) ok_count += 1;
    }
    return ok_count;
}

fn printStatus() void {
    rt.println("DirectPlay Lobby & Session Helper (dplaysvr.exe)");
    rt.print("  Process ID     : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");

    var st_buf: [64]u8 = @splat(0);
    const status = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, DP_BASE, "HelperStatus", &st_buf) orelse "Uninitialized";
    rt.print("  Registry State : ");
    rt.println(status);
    rt.println("  Service Providers (HKLM\\Software\\Microsoft\\DirectPlay\\Service Providers):");

    for (PROVIDERS) |sp| {
        var gbuf: [64]u8 = @splat(0);
        const guid = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, sp.subkey, "Guid", &gbuf);
        rt.print("    - ");
        rt.print(sp.description);
        rt.print(" : ");
        if (guid) |g| {
            rt.println(g);
        } else {
            rt.println("(not registered)");
        }
    }
}

fn printUsage() void {
    rt.println("DirectPlay Lobby & Session Helper (dplaysvr.exe)");
    rt.println("Usage: dplaysvr [--status] [--once] [/?]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --status   Display DirectPlay service provider registration status");
    rt.println("  --once     Initialize DirectPlay registry providers and exit cleanly");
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

    const registered = initDirectPlayRegistry();
    if (once_mode) {
        rt.print("dplaysvr: initialized ");
        rt.printU64(registered);
        rt.println(" DirectPlay service providers.");
    }
    rt.ExitProcess(0);
}
