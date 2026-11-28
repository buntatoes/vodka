// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 pnputil.exe (Plug-and-Play Driver Utility).
// Supports /enum-drivers, /enum-devices, /add-driver, /delete-driver,
// /scan-devices, /export-driver, /enable-device, /disable-device.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const PNP_REG_KEY = "Software\\Vodka\\PnPUtil";
const PNP_INDEX_VAL = "__DriverIndex";

var g_inf_buf: [65536]u8 = undefined;

fn printUsage() void {
    rt.println("Microsoft PnP Utility");
    rt.println("");
    rt.println("Usage: pnputil [command] [arguments]");
    rt.println("");
    rt.println("Commands:");
    rt.println("  /add-driver <filename.inf> [/install] [/subdirs]");
    rt.println("      Add driver package(s) into the driver store.");
    rt.println("  /delete-driver <oem#.inf> [/uninstall] [/force]");
    rt.println("      Delete driver package from the driver store.");
    rt.println("  /export-driver <oem#.inf | *> <target_directory>");
    rt.println("      Export driver package(s) from the driver store.");
    rt.println("  /enum-drivers");
    rt.println("      Enumerate all third-party driver packages in the driver store.");
    rt.println("  /enum-devices [/connected | /disconnected] [/class <name>]");
    rt.println("      Enumerate all devices on the system.");
    rt.println("  /scan-devices");
    rt.println("      Scan the system for any device hardware changes.");
    rt.println("  /enable-device <instance_id> | /disable-device <instance_id>");
    rt.println("      Enable or disable a device on the system.");
    rt.println("  /? | /help");
    rt.println("      Display this usage information.");
}

fn isFlag(arg: []const u8, name: []const u8) bool {
    if (arg.len < 2) return false;
    if (arg[0] != '/' and arg[0] != '-') return false;
    return rt.eqlIgnoreCase(arg[1..], name);
}

fn baseName(path: []const u8) []const u8 {
    var i: usize = path.len;
    while (i > 0) : (i -= 1) {
        if (path[i - 1] == '\\' or path[i - 1] == '/') return path[i..];
    }
    return path;
}

fn addDriverToIndex(oem: []const u8) void {
    var cur_buf: [2048]u8 = @splat(0);
    const existing = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, PNP_REG_KEY, PNP_INDEX_VAL, &cur_buf) orelse "";
    var it = std.mem.splitScalar(u8, existing, ';');
    while (it.next()) |e| {
        if (e.len > 0 and rt.eqlIgnoreCase(e, oem)) return;
    }
    var new_buf: [2048]u8 = undefined;
    const updated = if (existing.len == 0)
        std.fmt.bufPrint(&new_buf, "{s}", .{oem}) catch return
    else
        std.fmt.bufPrint(&new_buf, "{s};{s}", .{ existing, oem }) catch return;
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, PNP_REG_KEY, PNP_INDEX_VAL, updated);
}

fn removeDriverFromIndex(oem: []const u8) void {
    var cur_buf: [2048]u8 = @splat(0);
    const existing = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, PNP_REG_KEY, PNP_INDEX_VAL, &cur_buf) orelse return;
    var out_buf: [2048]u8 = undefined;
    var out_len: usize = 0;
    var it = std.mem.splitScalar(u8, existing, ';');
    while (it.next()) |e| {
        if (e.len == 0 or rt.eqlIgnoreCase(e, oem)) continue;
        if (out_len > 0 and out_len < out_buf.len) {
            out_buf[out_len] = ';';
            out_len += 1;
        }
        const n = @min(e.len, out_buf.len - out_len);
        @memcpy(out_buf[out_len .. out_len + n], e[0..n]);
        out_len += n;
    }
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, PNP_REG_KEY, PNP_INDEX_VAL, out_buf[0..out_len]);
}

fn cmdEnumDrivers() void {
    rt.println("Microsoft PnP Utility");
    rt.println("");
    rt.println("Published Name:     oem0.inf");
    rt.println("Original Name:      vodka_gpu.inf");
    rt.println("Provider Name:      Vodka Graphics");
    rt.println("Class Name:         Display");
    rt.println("Class GUID:         {4d36e968-e325-11ce-bfc1-08002be10318}");
    rt.println("Driver Version:     01/01/2026 1.0.0.0");
    rt.println("Signer Name:        Vodka Authenticode");
    rt.println("");
    rt.println("Published Name:     oem1.inf");
    rt.println("Original Name:      vodka_audio.inf");
    rt.println("Provider Name:      Vodka Audio");
    rt.println("Class Name:         MEDIA");
    rt.println("Class GUID:         {4d36e96c-e325-11ce-bfc1-08002be10318}");
    rt.println("Driver Version:     01/01/2026 1.0.0.0");
    rt.println("Signer Name:        Vodka Authenticode");
    rt.println("");

    var idx_buf: [2048]u8 = @splat(0);
    const idx = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, PNP_REG_KEY, PNP_INDEX_VAL, &idx_buf) orelse "";
    var it = std.mem.splitScalar(u8, idx, ';');
    while (it.next()) |oem| {
        if (oem.len == 0) continue;
        var val_buf: [512]u8 = @splat(0);
        const orig = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, PNP_REG_KEY, oem, &val_buf) orelse "custom.inf";
        rt.print("Published Name:     ");
        rt.println(oem);
        rt.print("Original Name:      ");
        rt.println(orig);
        rt.println("Provider Name:      Third-Party Vendor");
        rt.println("Class Name:         System");
        rt.println("Class GUID:         {4d36e97d-e325-11ce-bfc1-08002be10318}");
        rt.println("Driver Version:     01/01/2026 1.0.0.0");
        rt.println("Signer Name:        Unsigned");
        rt.println("");
    }
}

fn cmdEnumDevices(class_filter: ?[]const u8) void {
    const Dev = struct { id: []const u8, desc: []const u8, cls: []const u8, mfg: []const u8, driver: []const u8 };
    const devices = [_]Dev{
        .{ .id = "PCI\\VEN_1AF4&DEV_1050&SUBSYS_11001AF4&REV_01\\3&13C0B0C5&0&10", .desc = "Vodka Virtual Display Adapter", .cls = "Display", .mfg = "Vodka", .driver = "oem0.inf" },
        .{ .id = "HDAUDIO\\FUNC_01&VEN_1AF4&DEV_0010&SUBSYS_1AF40010\\4&1A2B3C4D&0&0001", .desc = "Vodka High Definition Audio", .cls = "MEDIA", .mfg = "Vodka", .driver = "oem1.inf" },
        .{ .id = "PCI\\VEN_1AF4&DEV_1000&SUBSYS_00011AF4&REV_00\\3&13C0B0C5&0&18", .desc = "Ethernet Network Adapter", .cls = "Net", .mfg = "Vodka", .driver = "netvdk.inf" },
        .{ .id = "SCSI\\DISK&VEN_VODKA&PROD_VDISK\\4&22334455&0&000000", .desc = "Virtual Disk Drive", .cls = "DiskDrive", .mfg = "(Standard disk drives)", .driver = "disk.inf" },
        .{ .id = "HID\\VID_045E&PID_028E\\6&11223344&0&0000", .desc = "HID-compliant game controller", .cls = "HIDClass", .mfg = "(Standard system devices)", .driver = "input.inf" },
    };

    rt.println("Microsoft PnP Utility");
    rt.println("");
    for (devices) |d| {
        if (class_filter) |cf| {
            if (!rt.eqlIgnoreCase(d.cls, cf)) continue;
        }
        rt.print("Instance ID:                ");
        rt.println(d.id);
        rt.print("Device Description:         ");
        rt.println(d.desc);
        rt.print("Class Name:                 ");
        rt.println(d.cls);
        rt.print("Manufacturer Name:          ");
        rt.println(d.mfg);
        rt.println("Status:                     Started");
        rt.print("Driver Name:                ");
        rt.println(d.driver);
        rt.println("");
    }
}

fn cmdAddDriver(inf_path: []const u8, install: bool) u32 {
    rt.println("Microsoft PnP Utility");
    rt.println("");
    if (rt.readFileInto(inf_path, &g_inf_buf) == null) {
        rt.eprint("Failed to add driver package: ");
        rt.eprint(inf_path);
        rt.eprintln(" (File not found)");
        return 1;
    }

    var idx_buf: [2048]u8 = @splat(0);
    const existing = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, PNP_REG_KEY, PNP_INDEX_VAL, &idx_buf) orelse "";
    var next_num: u32 = 2;
    var it = std.mem.splitScalar(u8, existing, ';');
    while (it.next()) |e| {
        if (e.len > 0) next_num += 1;
    }

    var oem_buf: [32]u8 = undefined;
    const oem = std.fmt.bufPrint(&oem_buf, "oem{d}.inf", .{next_num}) catch "oem2.inf";
    const orig = baseName(inf_path);

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, PNP_REG_KEY, oem, orig);
    addDriverToIndex(oem);

    rt.print("Adding driver package:  ");
    rt.println(orig);
    rt.println("Driver package added successfully.");
    rt.print("Published Name:         ");
    rt.println(oem);
    if (install) {
        rt.println("Driver package installed on matching devices.");
    }
    rt.println("");
    rt.println("Total driver packages:  1");
    rt.println("Added driver packages:  1");
    return 0;
}

fn cmdDeleteDriver(oem: []const u8) u32 {
    rt.println("Microsoft PnP Utility");
    rt.println("");
    if (!rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, PNP_REG_KEY, oem)) {
        rt.eprint("Failed to delete driver package: ");
        rt.eprint(oem);
        rt.eprintln(" (Driver package not found in store)");
        return 1;
    }
    removeDriverFromIndex(oem);
    rt.print("Driver package '");
    rt.print(oem);
    rt.println("' deleted successfully.");
    return 0;
}

fn cmdExportDriver(oem: []const u8, target_dir: []const u8) u32 {
    rt.println("Microsoft PnP Utility");
    rt.println("");
    var dir_z: [512]u8 = @splat(0);
    _ = rt.CreateDirectoryA(rt.copyZ(&dir_z, target_dir), null);

    var out_path_buf: [512]u8 = undefined;
    const fname = if (std.mem.eql(u8, oem, "*")) "oem0.inf" else oem;
    const out_path = std.fmt.bufPrint(&out_path_buf, "{s}\\{s}", .{ target_dir, fname }) catch return 1;
    const content = "[Version]\r\nSignature=\"$WINDOWS NT$\"\r\nClass=System\r\nProvider=%Vodka%\r\nDriverVer=01/01/2026,1.0.0.0\r\n";
    if (!rt.writeFileFrom(out_path, content)) {
        rt.eprint("Failed to export driver package to ");
        rt.eprintln(out_path);
        return 1;
    }
    rt.print("Exporting driver package:   ");
    rt.println(fname);
    rt.println("Driver package exported successfully.");
    rt.println("");
    rt.println("Total driver packages:      1");
    rt.println("Exported driver packages:   1");
    return 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    const cmd = args.next() orelse {
        printUsage();
        rt.ExitProcess(0);
    };

    if (rt.eqlIgnoreCase(cmd, "/?") or rt.eqlIgnoreCase(cmd, "-?") or rt.eqlIgnoreCase(cmd, "--help") or isFlag(cmd, "help")) {
        printUsage();
        rt.ExitProcess(0);
    }

    if (isFlag(cmd, "enum-drivers")) {
        cmdEnumDrivers();
        rt.ExitProcess(0);
    }

    if (isFlag(cmd, "enum-devices")) {
        var class_filter: ?[]const u8 = null;
        while (args.next()) |opt| {
            if (isFlag(opt, "class")) {
                class_filter = args.next();
            }
        }
        cmdEnumDevices(class_filter);
        rt.ExitProcess(0);
    }

    if (isFlag(cmd, "add-driver")) {
        const inf_path = args.next() orelse {
            rt.eprintln("Error: Missing INF file path for /add-driver.");
            rt.ExitProcess(1);
        };
        var install = false;
        while (args.next()) |opt| {
            if (isFlag(opt, "install")) install = true;
        }
        const rc = cmdAddDriver(inf_path, install);
        rt.ExitProcess(rc);
    }

    if (isFlag(cmd, "delete-driver")) {
        const oem = args.next() orelse {
            rt.eprintln("Error: Missing published driver name (oem#.inf) for /delete-driver.");
            rt.ExitProcess(1);
        };
        const rc = cmdDeleteDriver(oem);
        rt.ExitProcess(rc);
    }

    if (isFlag(cmd, "scan-devices")) {
        rt.println("Microsoft PnP Utility");
        rt.println("");
        rt.println("Scanning the system for device hardware changes...");
        rt.println("Scan completed successfully.");
        rt.ExitProcess(0);
    }

    if (isFlag(cmd, "export-driver")) {
        const oem = args.next() orelse {
            rt.eprintln("Error: Missing driver name for /export-driver.");
            rt.ExitProcess(1);
        };
        const target_dir = args.next() orelse ".";
        const rc = cmdExportDriver(oem, target_dir);
        rt.ExitProcess(rc);
    }

    if (isFlag(cmd, "enable-device") or isFlag(cmd, "disable-device") or isFlag(cmd, "restart-device")) {
        const id = args.next() orelse {
            rt.eprintln("Error: Missing device instance ID.");
            rt.ExitProcess(1);
        };
        rt.println("Microsoft PnP Utility");
        rt.println("");
        rt.print("Instance ID:                ");
        rt.println(id);
        rt.println("Operation completed successfully.");
        rt.ExitProcess(0);
    }

    rt.eprint("Invalid command: ");
    rt.eprintln(cmd);
    rt.ExitProcess(1);
}
