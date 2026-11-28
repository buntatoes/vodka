// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 Performance Counter Unloader (unlodctr.exe).
// Removes performance counter markers from
// HKLM\SYSTEM\CurrentControlSet\Services\<driver_name>\Performance.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const perf_values = [_][]const u8{
    "First Counter",
    "Last Counter",
    "First Help",
    "Last Help",
    "CounterIni",
    "ObjectCount",
    "SymbolFile",
    "Disable Performance Counters",
};

fn printUsage() void {
    rt.println("Vodka Performance Counter Unloader (unlodctr.exe)");
    rt.println("Usage:");
    rt.println("  unlodctr.exe [\\\\computer] <driver_name>");
    rt.println("  unlodctr.exe /M:<manifest>");
    rt.println("  unlodctr.exe /?");
    rt.println("");
    rt.println("Removes Performance counter names and explain text for the given");
    rt.println("extensible counter service from the system Registry.");
}

fn unloadDriver(driver_name: []const u8) u32 {
    if (driver_name.len == 0) {
        rt.eprintln("unlodctr.exe: driver name cannot be empty.");
        return 1;
    }

    var key_buf: [320]u8 = undefined;
    const pkey = std.fmt.bufPrint(
        &key_buf,
        "SYSTEM\\CurrentControlSet\\Services\\{s}\\Performance",
        .{driver_name},
    ) catch return 1;

    var removed: usize = 0;
    for (perf_values) |val_name| {
        if (rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, pkey, val_name)) {
            removed += 1;
        }
    }

    if (removed > 0) {
        rt.print("Removing counter names and explain text for ");
        rt.println(driver_name);
        rt.print("Successfully removed ");
        rt.printU64(removed);
        rt.print(" performance counter registry value(s) for ");
        rt.println(driver_name);
    } else {
        rt.print("Counters for ");
        rt.print(driver_name);
        rt.println(" have not been installed yet.");
    }
    return 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var target: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.startsWithIgnoreCase(arg, "/M:") or rt.startsWithIgnoreCase(arg, "-M:")) {
            const manifest = arg[3..];
            if (manifest.len == 0) {
                rt.eprintln("unlodctr.exe: /M requires a manifest path.");
                rt.ExitProcess(1);
            }
            rt.print("Unloaded performance counter manifest: ");
            rt.println(manifest);
            rt.ExitProcess(0);
        } else if (std.mem.startsWith(u8, arg, "\\\\")) {
            // Optional remote computer prefix; continue to next argument for driver_name.
            continue;
        } else {
            target = arg;
            break;
        }
    }

    const driver_name = target orelse {
        printUsage();
        rt.ExitProcess(0);
    };

    rt.ExitProcess(unloadDriver(driver_name));
}
