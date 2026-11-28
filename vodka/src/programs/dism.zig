// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 dism.exe (Deployment Image Servicing and Management CLI).
// Supports /Online, /Get-CurrentEdition, /Get-TargetEditions, /Get-Features,
// /Get-FeatureInfo, /Enable-Feature, /Disable-Feature, /Cleanup-Image
// (/CheckHealth, /ScanHealth, /RestoreHealth, /StartComponentCleanup), and /Get-Packages.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const DISM_FEAT_KEY = "Software\\Vodka\\DISM\\Features";

const FeatureDef = struct {
    name: []const u8,
    display: []const u8,
    default_state: []const u8,
};

const builtin_features = [_]FeatureDef{
    .{ .name = "NetFx3", .display = ".NET Framework 3.5 (includes .NET 2.0 and 3.0)", .default_state = "Disabled" },
    .{ .name = "NetFx4-AdvSrvs", .display = ".NET Framework 4.8 Advanced Services", .default_state = "Enabled" },
    .{ .name = "LegacyComponents", .display = "Legacy Components", .default_state = "Enabled" },
    .{ .name = "DirectPlay", .display = "DirectPlay", .default_state = "Enabled" },
    .{ .name = "MediaPlayback", .display = "Media Features", .default_state = "Enabled" },
    .{ .name = "TelnetClient", .display = "Telnet Client", .default_state = "Disabled" },
    .{ .name = "TFTP", .display = "TFTP Client", .default_state = "Disabled" },
    .{ .name = "IIS-WebServerRole", .display = "Internet Information Services", .default_state = "Disabled" },
    .{ .name = "Microsoft-Windows-Subsystem-Linux", .display = "Windows Subsystem for Linux", .default_state = "Disabled" },
    .{ .name = "WorkFolders-Client", .display = "Work Folders Client", .default_state = "Enabled" },
};

fn printHeader() void {
    rt.println("");
    rt.println("Deployment Image Servicing and Management tool");
    rt.println("Version: 10.0.19041.844");
    rt.println("");
}

fn printUsage() void {
    printHeader();
    rt.println("DISM.exe [dism_options] {Imaging_command} [<Imaging_arguments>]");
    rt.println("DISM.exe {/Image:<path_to_image> | /Online} [dism_options] {servicing_command} [<servicing_arguments>]");
    rt.println("");
    rt.println("SERVICING COMMANDS:");
    rt.println("  /Get-CurrentEdition                   Displays the edition of the specified image.");
    rt.println("  /Get-TargetEditions                   Displays a list of target editions.");
    rt.println("  /Get-Features                         Displays information about all features.");
    rt.println("  /Get-FeatureInfo /FeatureName:<name>  Displays detailed info about a feature.");
    rt.println("  /Enable-Feature /FeatureName:<name>   Enables a specific feature in the image.");
    rt.println("  /Disable-Feature /FeatureName:<name>  Disables a specific feature in the image.");
    rt.println("  /Get-Packages                         Displays information about all packages.");
    rt.println("  /Cleanup-Image                        Performs cleanup and recovery operations:");
    rt.println("     /CheckHealth | /ScanHealth | /RestoreHealth | /StartComponentCleanup");
    rt.println("  /?                                    Displays this help message.");
}

fn getFeatureState(name: []const u8, default_state: []const u8, buf: []u8) []const u8 {
    if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, DISM_FEAT_KEY, name, buf)) |val| {
        if (val.len > 0) return val;
    }
    return default_state;
}

fn findFeatureDef(name: []const u8) ?FeatureDef {
    for (builtin_features) |f| {
        if (rt.eqlIgnoreCase(f.name, name)) return f;
    }
    return null;
}

fn cmdGetCurrentEdition() void {
    rt.println("Image Version: 10.0.19045.0");
    rt.println("");
    rt.println("Current edition is:");
    rt.println("");
    rt.println("Current Edition : Professional");
    rt.println("");
    rt.println("The operation completed successfully.");
}

fn cmdGetTargetEditions() void {
    rt.println("Image Version: 10.0.19045.0");
    rt.println("");
    rt.println("Editions that can be upgraded to:");
    rt.println("");
    rt.println("Target Edition : Enterprise");
    rt.println("Target Edition : Education");
    rt.println("");
    rt.println("The operation completed successfully.");
}

fn cmdGetFeatures(as_table: bool) void {
    rt.println("Image Version: 10.0.19045.0");
    rt.println("");
    rt.println("Features listing for package : Microsoft-Windows-Foundation-Package~31bf3856ad364e35~amd64~~10.0.19041.1");
    rt.println("");

    var state_buf: [64]u8 = @splat(0);
    var line_buf: [160]u8 = undefined;
    if (as_table) {
        rt.println("------------------------------------------ | ---------------");
        rt.println("Feature Name                               | State          ");
        rt.println("------------------------------------------ | ---------------");
        for (builtin_features) |f| {
            const st = getFeatureState(f.name, f.default_state, &state_buf);
            const line = std.fmt.bufPrint(&line_buf, "{s:<42} | {s}", .{ f.name, st }) catch continue;
            rt.println(line);
        }
    } else {
        for (builtin_features) |f| {
            const st = getFeatureState(f.name, f.default_state, &state_buf);
            rt.print("Feature Name : ");
            rt.println(f.name);
            rt.print("State : ");
            rt.println(st);
            rt.println("");
        }
    }
    rt.println("");
    rt.println("The operation completed successfully.");
}

fn cmdGetFeatureInfo(feat_name: []const u8) u32 {
    var state_buf: [64]u8 = @splat(0);
    const def = findFeatureDef(feat_name);
    const display = if (def) |d| d.display else feat_name;
    const def_state = if (def) |d| d.default_state else "Disabled";
    const st = getFeatureState(feat_name, def_state, &state_buf);

    rt.println("Image Version: 10.0.19045.0");
    rt.println("");
    rt.println("Feature Information:");
    rt.println("");
    rt.print("Feature Name : ");
    rt.println(if (def) |d| d.name else feat_name);
    rt.print("Display Name : ");
    rt.println(display);
    rt.println("Restart Required : Possible");
    rt.print("State : ");
    rt.println(st);
    rt.println("");
    rt.println("The operation completed successfully.");
    return 0;
}

fn cmdSetFeature(feat_name: []const u8, enable: bool, quiet: bool) u32 {
    const canonical = if (findFeatureDef(feat_name)) |d| d.name else feat_name;
    const target_state: []const u8 = if (enable) "Enabled" else "Disabled";
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, DISM_FEAT_KEY, canonical, target_state);

    if (!quiet) {
        rt.println("Image Version: 10.0.19045.0");
        rt.println("");
        rt.println(if (enable) "Enabling feature(s)" else "Disabling feature(s)");
        rt.println("[==========================100.0%==========================]");
        rt.println("The operation completed successfully.");
    }
    return 0;
}

fn cmdGetPackages(as_table: bool) void {
    const Pkg = struct { id: []const u8, state: []const u8, rtype: []const u8, time: []const u8 };
    const pkgs = [_]Pkg{
        .{ .id = "Microsoft-Windows-Foundation-Package~31bf3856ad364e35~amd64~~10.0.19041.1", .state = "Installed", .rtype = "Foundation", .time = "1/1/2026 12:00 AM" },
        .{ .id = "Microsoft-Windows-NetFx4-US-OC-Package~31bf3856ad364e35~amd64~~10.0.19041.1", .state = "Installed", .rtype = "Feature Pack", .time = "1/1/2026 12:00 AM" },
        .{ .id = "Package_for_RollupFix~31bf3856ad364e35~amd64~~19041.3803.1.8", .state = "Installed", .rtype = "Security Update", .time = "1/1/2026 12:00 AM" },
    };

    rt.println("Image Version: 10.0.19045.0");
    rt.println("");
    rt.println("Packages listing:");
    rt.println("");
    if (as_table) {
        rt.println("Package Identity                                                            | State     | Release Type");
        rt.println("--------------------------------------------------------------------------- | --------- | ---------------");
        var line_buf: [200]u8 = undefined;
        for (pkgs) |p| {
            const line = std.fmt.bufPrint(&line_buf, "{s:<75} | {s:<9} | {s}", .{ p.id, p.state, p.rtype }) catch continue;
            rt.println(line);
        }
    } else {
        for (pkgs) |p| {
            rt.print("Package Identity : ");
            rt.println(p.id);
            rt.print("State : ");
            rt.println(p.state);
            rt.print("Release Type : ");
            rt.println(p.rtype);
            rt.print("Install Time : ");
            rt.println(p.time);
            rt.println("");
        }
    }
    rt.println("");
    rt.println("The operation completed successfully.");
}

fn cmdCleanupImage(check_health: bool, scan_health: bool, restore_health: bool, start_cleanup: bool, quiet: bool) u32 {
    if (!quiet) rt.println("Image Version: 10.0.19045.0");
    if (check_health) {
        rt.println("No component store corruption detected.");
        rt.println("The operation completed successfully.");
        return 0;
    }
    if (scan_health) {
        if (!quiet) rt.println("[==========================100.0%==========================]");
        rt.println("No component store corruption detected.");
        rt.println("The operation completed successfully.");
        return 0;
    }
    if (restore_health) {
        if (!quiet) rt.println("[==========================100.0%==========================]");
        rt.println("The restore operation completed successfully.");
        rt.println("The operation completed successfully.");
        return 0;
    }
    if (start_cleanup) {
        if (!quiet) rt.println("[==========================100.0%==========================]");
        rt.println("The operation completed successfully.");
        return 0;
    }
    rt.eprintln("Error: 87 - /Cleanup-Image requires /CheckHealth, /ScanHealth, /RestoreHealth, or /StartComponentCleanup.");
    return 87;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();

    var has_any = false;
    var online = false;
    var has_image = false;
    var quiet = false;
    var as_table = false;

    var op_edition = false;
    var op_target_editions = false;
    var op_features = false;
    var op_feature_info = false;
    var op_enable_feature = false;
    var op_disable_feature = false;
    var op_packages = false;
    var op_cleanup = false;

    var check_health = false;
    var scan_health = false;
    var restore_health = false;
    var start_cleanup = false;
    var feature_name: ?[]const u8 = null;

    while (args.next()) |arg| {
        has_any = true;
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/Online")) {
            online = true;
        } else if (rt.startsWithIgnoreCase(arg, "/Image:")) {
            has_image = true;
        } else if (rt.eqlIgnoreCase(arg, "/Quiet")) {
            quiet = true;
        } else if (rt.eqlIgnoreCase(arg, "/English") or rt.eqlIgnoreCase(arg, "/NoRestart") or rt.eqlIgnoreCase(arg, "/All") or rt.eqlIgnoreCase(arg, "/Remove") or rt.eqlIgnoreCase(arg, "/LimitAccess") or rt.startsWithIgnoreCase(arg, "/Source:") or rt.startsWithIgnoreCase(arg, "/LogPath:")) {
            continue;
        } else if (rt.startsWithIgnoreCase(arg, "/Format:")) {
            if (rt.eqlIgnoreCase(arg[8..], "Table")) as_table = true;
        } else if (rt.eqlIgnoreCase(arg, "/Get-CurrentEdition")) {
            op_edition = true;
        } else if (rt.eqlIgnoreCase(arg, "/Get-TargetEditions")) {
            op_target_editions = true;
        } else if (rt.eqlIgnoreCase(arg, "/Get-Features")) {
            op_features = true;
        } else if (rt.eqlIgnoreCase(arg, "/Get-FeatureInfo")) {
            op_feature_info = true;
        } else if (rt.eqlIgnoreCase(arg, "/Enable-Feature")) {
            op_enable_feature = true;
        } else if (rt.eqlIgnoreCase(arg, "/Disable-Feature")) {
            op_disable_feature = true;
        } else if (rt.startsWithIgnoreCase(arg, "/FeatureName:")) {
            feature_name = arg[13..];
        } else if (rt.eqlIgnoreCase(arg, "/Get-Packages")) {
            op_packages = true;
        } else if (rt.eqlIgnoreCase(arg, "/Cleanup-Image")) {
            op_cleanup = true;
        } else if (rt.eqlIgnoreCase(arg, "/CheckHealth")) {
            check_health = true;
        } else if (rt.eqlIgnoreCase(arg, "/ScanHealth")) {
            scan_health = true;
        } else if (rt.eqlIgnoreCase(arg, "/RestoreHealth")) {
            restore_health = true;
        } else if (rt.eqlIgnoreCase(arg, "/StartComponentCleanup") or rt.eqlIgnoreCase(arg, "/AnalyzeComponentStore")) {
            start_cleanup = true;
        }
    }

    if (!has_any) {
        printUsage();
        rt.ExitProcess(0);
    }

    if (!quiet) printHeader();

    if (!online and !has_image) {
        rt.eprintln("Error: 87");
        rt.eprintln("You must specify either /Online or /Image:<path>.");
        rt.ExitProcess(87);
    }

    if (op_edition) {
        cmdGetCurrentEdition();
        rt.ExitProcess(0);
    }
    if (op_target_editions) {
        cmdGetTargetEditions();
        rt.ExitProcess(0);
    }
    if (op_features) {
        cmdGetFeatures(as_table);
        rt.ExitProcess(0);
    }
    if (op_feature_info) {
        const fname = feature_name orelse {
            rt.eprintln("Error: 87 - /FeatureName:<name> is required.");
            rt.ExitProcess(87);
        };
        const rc = cmdGetFeatureInfo(fname);
        rt.ExitProcess(rc);
    }
    if (op_enable_feature) {
        const fname = feature_name orelse {
            rt.eprintln("Error: 87 - /FeatureName:<name> is required.");
            rt.ExitProcess(87);
        };
        const rc = cmdSetFeature(fname, true, quiet);
        rt.ExitProcess(rc);
    }
    if (op_disable_feature) {
        const fname = feature_name orelse {
            rt.eprintln("Error: 87 - /FeatureName:<name> is required.");
            rt.ExitProcess(87);
        };
        const rc = cmdSetFeature(fname, false, quiet);
        rt.ExitProcess(rc);
    }
    if (op_packages) {
        cmdGetPackages(as_table);
        rt.ExitProcess(0);
    }
    if (op_cleanup) {
        const rc = cmdCleanupImage(check_health, scan_health, restore_health, start_cleanup, quiet);
        rt.ExitProcess(rc);
    }

    rt.eprintln("Error: 87 - Unrecognized or missing DISM command. Run DISM /? for help.");
    rt.ExitProcess(87);
}
