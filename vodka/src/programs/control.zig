// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 control.exe
// Control Panel Applet Launcher supporting standard .cpl applets,
// --list enumeration, applet inspection summary, and GUI window presentation.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const Applet = struct {
    cpl: []const u8,
    alias: []const u8,
    canonical: []const u8,
    title: []const u8,
    category: []const u8,
    summary: []const u8,
};

const applets = [_]Applet{
    .{
        .cpl = "desk.cpl",
        .alias = "display",
        .canonical = "Microsoft.Display",
        .title = "Display Settings",
        .category = "Appearance and Personalization",
        .summary = "Resolution, refresh rate, DPI scaling, and Wayland display surface configuration.",
    },
    .{
        .cpl = "appwiz.cpl",
        .alias = "programs",
        .canonical = "Microsoft.ProgramsAndFeatures",
        .title = "Programs and Features",
        .category = "Programs",
        .summary = "Installed Windows applications, uninstallers, and runtime components.",
    },
    .{
        .cpl = "ncpa.cpl",
        .alias = "netconnections",
        .canonical = "Microsoft.NetworkAndSharingCenter",
        .title = "Network Connections",
        .category = "Network and Internet",
        .summary = "Network adapters, IPv4/IPv6 configuration, DNS, and socket status.",
    },
    .{
        .cpl = "mmsys.cpl",
        .alias = "sound",
        .canonical = "Microsoft.Sound",
        .title = "Sound",
        .category = "Hardware and Sound",
        .summary = "Audio playback, capture endpoints, volume mixer, and system sounds.",
    },
    .{
        .cpl = "sysdm.cpl",
        .alias = "system",
        .canonical = "Microsoft.System",
        .title = "System Properties",
        .category = "System and Security",
        .summary = "Computer name, OS version (Windows 10.0 Build 19045), hardware profile, and environment variables.",
    },
    .{
        .cpl = "timedate.cpl",
        .alias = "date/time",
        .canonical = "Microsoft.DateAndTime",
        .title = "Date and Time",
        .category = "Clock and Region",
        .summary = "System clock, time zone offset, and time synchronization settings.",
    },
    .{
        .cpl = "intl.cpl",
        .alias = "international",
        .canonical = "Microsoft.RegionAndLanguage",
        .title = "Region and Language",
        .category = "Clock and Region",
        .summary = "Locale formats, keyboard layouts, code pages, and language preferences.",
    },
    .{
        .cpl = "joy.cpl",
        .alias = "game",
        .canonical = "Microsoft.GameControllers",
        .title = "Game Controllers",
        .category = "Hardware and Sound",
        .summary = "XInput / DirectInput gamepads, axis calibration, and controller mappings.",
    },
    .{
        .cpl = "inetcpl.cpl",
        .alias = "internet",
        .canonical = "Microsoft.InternetOptions",
        .title = "Internet Properties",
        .category = "Network and Internet",
        .summary = "HTTP proxy configuration, TLS security zones, and connection profiles.",
    },
};

fn printUsage() void {
    rt.println("Vodka Control Panel Launcher");
    rt.println("Usage: control.exe [--list] [<applet.cpl>[,<page>]] [/name <CanonicalName>]");
}

fn listApplets() void {
    rt.println("Control Panel Applets:");
    rt.println("------------------------------------------------------------------------");
    for (applets) |ap| {
        var line_buf: [160]u8 = undefined;
        const line = std.fmt.bufPrint(&line_buf, "  {s:<14}  {s:<24}  [{s}]", .{
            ap.cpl,
            ap.title,
            ap.category,
        }) catch ap.cpl;
        rt.println(line);
    }
}

fn findApplet(query: []const u8) ?Applet {
    const base = if (std.mem.indexOfScalar(u8, query, ',')) |idx| query[0..idx] else query;
    const leaf = blk: {
        var i: usize = base.len;
        while (i > 0) {
            i -= 1;
            if (base[i] == '\\' or base[i] == '/') break :blk base[i + 1 ..];
        }
        break :blk base;
    };

    for (applets) |ap| {
        if (rt.eqlIgnoreCase(leaf, ap.cpl) or
            rt.eqlIgnoreCase(leaf, ap.alias) or
            rt.eqlIgnoreCase(leaf, ap.canonical) or
            rt.eqlIgnoreCase(leaf, ap.title))
        {
            return ap;
        }
    }
    return null;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var list_only = false;
    var query: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--list") or rt.eqlIgnoreCase(arg, "/list") or rt.eqlIgnoreCase(arg, "-l")) {
            list_only = true;
        } else if (rt.eqlIgnoreCase(arg, "/name")) {
            query = it.next();
        } else if (rt.eqlIgnoreCase(arg, "/page")) {
            _ = it.next();
        } else if (query == null) {
            query = arg;
        }
    }

    if (list_only) {
        listApplets();
        rt.ExitProcess(0);
    }

    if (query) |q| {
        if (findApplet(q)) |ap| {
            rt.print("Control Panel Applet: ");
            rt.println(ap.title);
            rt.print("  Module   : ");
            rt.println(ap.cpl);
            rt.print("  Canonical: ");
            rt.println(ap.canonical);
            rt.print("  Category : ");
            rt.println(ap.category);
            rt.print("  Summary  : ");
            rt.println(ap.summary);

            var title_buf: [128]u8 = undefined;
            const title = std.fmt.bufPrint(&title_buf, "Control Panel - {s}", .{ap.title}) catch "Control Panel";
            _ = rt.presentGuiWindow(title, 720, 520);
            rt.ExitProcess(0);
        }

        const cpl_path = if (std.mem.indexOfScalar(u8, q, ',')) |idx| q[0..idx] else q;
        if (rt.fileExists(cpl_path)) {
            rt.print("Control Panel External Applet: ");
            rt.println(cpl_path);
            var title_buf: [128]u8 = undefined;
            const title = std.fmt.bufPrint(&title_buf, "Control Panel - {s}", .{cpl_path}) catch "Control Panel";
            _ = rt.presentGuiWindow(title, 720, 520);
            rt.ExitProcess(0);
        }

        rt.eprint("control: unknown applet: ");
        rt.eprintln(q);
        rt.ExitProcess(1);
    }

    rt.println("Vodka Control Panel");
    listApplets();
    _ = rt.presentGuiWindow("Control Panel", 820, 580);
    rt.ExitProcess(0);
}
