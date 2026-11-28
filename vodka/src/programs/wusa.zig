// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 wusa.exe — Windows Update Standalone Installer.
// Supports <update.msu>, /quiet, /norestart, /extract:<dir>, /uninstall,
// /kb:<id>, /log:<file>, MSCF (0x4643534D) cabinet signature validation,
// CAB file table inspection, and CBS package Registry registration.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const MSCF_SIGNATURE: u32 = 0x4643534D; // 'M','S','C','F' little-endian
const CBS_PACKAGES_KEY = "Software\\Microsoft\\Windows\\CurrentVersion\\Component Based Servicing\\Packages";

const RegCreateKeyExAFn = *const fn (usize, [*:0]const u8, u32, ?[*:0]const u8, u32, u32, ?*anyopaque, *usize, ?*u32) callconv(.winapi) i32;
const RegSetValueExAFn = *const fn (usize, ?[*:0]const u8, u32, u32, [*]const u8, u32) callconv(.winapi) i32;
const RegCloseKeyFn = *const fn (usize) callconv(.winapi) i32;

var g_cab_buf: [65536]u8 = undefined;
var g_manifest_buf: [8192]u8 = undefined;

const CabHeader = struct {
    cb_cabinet: u32,
    coff_files: u32,
    ver_minor: u8,
    ver_major: u8,
    c_folders: u16,
    c_files: u16,
    flags: u16,
};

fn printHelp() void {
    rt.println("Windows Update Standalone Installer (wusa.exe)");
    rt.println("Usage: wusa <update.msu> [/quiet] [/norestart] [/extract:<dir>] [/log:<file>]");
    rt.println("       wusa /uninstall [/kb:<id> | <update.msu>] [/quiet] [/norestart]");
    rt.println("");
    rt.println("Options:");
    rt.println("  /quiet, /q          Quiet mode, no user interaction");
    rt.println("  /norestart          Do not restart after update installation");
    rt.println("  /extract:<dir>      Extract package contents to destination directory");
    rt.println("  /uninstall          Uninstall the specified update package");
    rt.println("  /kb:<id>            Knowledge Base article ID to uninstall (e.g. /kb:5001234)");
    rt.println("  /log:<file>         Write execution log to file");
    rt.println("  /?, /h              Display this help message");
}

fn regSetDword(root: usize, subkey: []const u8, name: []const u8, value: u32) bool {
    const adv = rt.LoadLibraryA("advapi32.dll");
    if (adv == 0) return false;
    const pCreate = rt.GetProcAddress(adv, "RegCreateKeyExA") orelse return false;
    const pSet = rt.GetProcAddress(adv, "RegSetValueExA") orelse return false;
    const pClose = rt.GetProcAddress(adv, "RegCloseKey") orelse return false;
    const regCreate: RegCreateKeyExAFn = @ptrCast(@alignCast(pCreate));
    const regSet: RegSetValueExAFn = @ptrCast(@alignCast(pSet));
    const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose));

    var sk_buf: [512]u8 = @splat(0);
    var nm_buf: [256]u8 = @splat(0);
    var hkey: usize = 0;
    if (regCreate(root, rt.copyZ(&sk_buf, subkey), 0, null, 0, rt.KEY_ALL_ACCESS, null, &hkey, null) != 0) return false;
    defer _ = regClose(hkey);
    var raw: [4]u8 = undefined;
    std.mem.writeInt(u32, &raw, value, .little);
    return regSet(hkey, rt.copyZ(&nm_buf, name), 0, rt.REG_DWORD, &raw, 4) == 0;
}

fn parseCabHeader(data: []const u8) ?CabHeader {
    if (data.len < 36) return null;
    const sig = std.mem.readInt(u32, data[0..4], .little);
    if (sig != MSCF_SIGNATURE) return null;
    return .{
        .cb_cabinet = std.mem.readInt(u32, data[8..12], .little),
        .coff_files = std.mem.readInt(u32, data[16..20], .little),
        .ver_minor = data[24],
        .ver_major = data[25],
        .c_folders = std.mem.readInt(u16, data[26..28], .little),
        .c_files = std.mem.readInt(u16, data[28..30], .little),
        .flags = std.mem.readInt(u16, data[30..32], .little),
    };
}

fn deriveKbFromPath(path: []const u8, out: []u8) []const u8 {
    // Look for "KB" followed by digits in path
    var i: usize = 0;
    while (i + 3 <= path.len) : (i += 1) {
        if ((path[i] == 'k' or path[i] == 'K') and (path[i + 1] == 'b' or path[i + 1] == 'B') and std.ascii.isDigit(path[i + 2])) {
            var end = i + 2;
            while (end < path.len and std.ascii.isDigit(path[end])) : (end += 1) {}
            return std.fmt.bufPrint(out, "KB{s}", .{path[i + 2 .. end]}) catch "KB0000000";
        }
    }
    var base_start: usize = 0;
    for (path, 0..) |ch, idx| {
        if (ch == '\\' or ch == '/') base_start = idx + 1;
    }
    const base = path[base_start..];
    return std.fmt.bufPrint(out, "{s}", .{base}) catch "UpdatePackage";
}

fn normalizeKbId(raw: []const u8, out: []u8) []const u8 {
    if (rt.startsWithIgnoreCase(raw, "KB")) {
        return std.fmt.bufPrint(out, "KB{s}", .{raw[2..]}) catch raw;
    }
    return std.fmt.bufPrint(out, "KB{s}", .{raw}) catch raw;
}

fn extractCab(data: []const u8, hdr: CabHeader, dest_dir: []const u8, quiet: bool) bool {
    var dir_z: [512]u8 = @splat(0);
    _ = rt.CreateDirectoryA(rt.copyZ(&dir_z, dest_dir), null);

    var m_len: usize = 0;
    const appendManifest = struct {
        fn push(len_ptr: *usize, s: []const u8) void {
            const avail = g_manifest_buf.len - len_ptr.*;
            const n = @min(s.len, avail);
            if (n > 0) {
                @memcpy(g_manifest_buf[len_ptr.* .. len_ptr.* + n], s[0..n]);
                len_ptr.* += n;
            }
        }
    }.push;

    var line_buf: [256]u8 = undefined;
    if (std.fmt.bufPrint(&line_buf, "MSU Cabinet v{d}.{d} size={d} folders={d} files={d}\r\n", .{
        hdr.ver_major,
        hdr.ver_minor,
        hdr.cb_cabinet,
        hdr.c_folders,
        hdr.c_files,
    })) |s| appendManifest(&m_len, s) else |_| {}

    // Walk CFFILE entries starting at coff_files
    var pos: usize = hdr.coff_files;
    var f_idx: u16 = 0;
    while (f_idx < hdr.c_files and pos + 16 < data.len) : (f_idx += 1) {
        const cb_file = std.mem.readInt(u32, data[pos..][0..4], .little);
        const name_start = pos + 16;
        var name_end = name_start;
        while (name_end < data.len and data[name_end] != 0) : (name_end += 1) {}
        if (name_end >= data.len) break;
        const fname = data[name_start..name_end];
        pos = name_end + 1;

        if (std.fmt.bufPrint(&line_buf, "  {s} ({d} bytes)\r\n", .{ fname, cb_file })) |s| {
            appendManifest(&m_len, s);
            if (!quiet) rt.print(s);
        } else |_| {}
    }

    var man_path_buf: [512]u8 = undefined;
    const sep: []const u8 = if (dest_dir.len > 0 and (dest_dir[dest_dir.len - 1] == '\\' or dest_dir[dest_dir.len - 1] == '/')) "" else "\\";
    const man_path = std.fmt.bufPrint(&man_path_buf, "{s}{s}wusa_manifest.txt", .{ dest_dir, sep }) catch return false;
    return rt.writeFileFrom(man_path, g_manifest_buf[0..m_len]);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var msu_path: ?[]const u8 = null;
    var extract_dir: ?[]const u8 = null;
    var kb_id: ?[]const u8 = null;
    var log_file: ?[]const u8 = null;
    var quiet = false;
    var norestart = false;
    var uninstall = false;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "/h") or rt.eqlIgnoreCase(arg, "--help")) {
            printHelp();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/quiet") or rt.eqlIgnoreCase(arg, "/q") or rt.eqlIgnoreCase(arg, "-q")) {
            quiet = true;
        } else if (rt.eqlIgnoreCase(arg, "/norestart") or rt.eqlIgnoreCase(arg, "-norestart")) {
            norestart = true;
        } else if (rt.eqlIgnoreCase(arg, "/uninstall") or rt.eqlIgnoreCase(arg, "-uninstall")) {
            uninstall = true;
        } else if (rt.startsWithIgnoreCase(arg, "/extract:")) {
            extract_dir = arg[9..];
        } else if (rt.eqlIgnoreCase(arg, "/extract")) {
            extract_dir = it.next();
        } else if (rt.startsWithIgnoreCase(arg, "/kb:")) {
            kb_id = arg[4..];
        } else if (rt.startsWithIgnoreCase(arg, "/log:")) {
            log_file = arg[5..];
        } else if (arg.len > 0 and arg[0] != '/' and arg[0] != '-' and msu_path == null) {
            msu_path = arg;
        }
    }

    if (msu_path == null and !(uninstall and kb_id != null)) {
        printHelp();
        rt.ExitProcess(1);
    }

    var cab_hdr: ?CabHeader = null;
    var file_data: []u8 = &.{};

    if (msu_path) |path| {
        const loaded = rt.readFileInto(path, &g_cab_buf) orelse {
            if (!quiet) {
                rt.eprint("wusa: Failed to open update package: ");
                rt.eprintln(path);
            }
            rt.ExitProcess(2);
        };
        file_data = loaded;
        cab_hdr = parseCabHeader(loaded) orelse {
            if (!quiet) {
                rt.eprint("wusa: Invalid MSU/CAB package (missing MSCF 0x4643534D signature): ");
                rt.eprintln(path);
            }
            rt.ExitProcess(13);
        };
    }

    var kb_buf: [128]u8 = undefined;
    const pkg_kb = if (kb_id) |k|
        normalizeKbId(k, &kb_buf)
    else if (msu_path) |p|
        deriveKbFromPath(p, &kb_buf)
    else
        "KB0000000";

    var status_buf: [512]u8 = undefined;
    var status_msg: []const u8 = "";

    if (extract_dir) |dir| {
        const hdr = cab_hdr orelse {
            if (!quiet) rt.eprintln("wusa: /extract requires an <update.msu> package.");
            rt.ExitProcess(1);
        };
        if (!extractCab(file_data, hdr, dir, quiet)) {
            if (!quiet) rt.eprintln("wusa: Failed to extract cabinet contents.");
            rt.ExitProcess(1);
        }
        status_msg = std.fmt.bufPrint(&status_buf, "Extracted {s} ({d} files) to {s}\r\n", .{ msu_path.?, hdr.c_files, dir }) catch "Extracted\r\n";
        if (!quiet) rt.print(status_msg);
    } else if (uninstall) {
        var sub_buf: [512]u8 = undefined;
        const subkey = std.fmt.bufPrint(&sub_buf, "{s}\\Package_for_{s}", .{ CBS_PACKAGES_KEY, pkg_kb }) catch CBS_PACKAGES_KEY;
        _ = regSetDword(rt.HKEY_LOCAL_MACHINE, subkey, "CurrentState", 0);
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, subkey, "InstallSource");
        status_msg = std.fmt.bufPrint(&status_buf, "Uninstalled Windows Update {s}\r\n", .{pkg_kb}) catch "Uninstalled\r\n";
        if (!quiet) rt.print(status_msg);
    } else {
        const hdr = cab_hdr.?;
        var sub_buf: [512]u8 = undefined;
        const subkey = std.fmt.bufPrint(&sub_buf, "{s}\\Package_for_{s}", .{ CBS_PACKAGES_KEY, pkg_kb }) catch CBS_PACKAGES_KEY;
        _ = regSetDword(rt.HKEY_LOCAL_MACHINE, subkey, "CurrentState", 112);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, subkey, "InstallSource", msu_path.?);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, subkey, "Visibility", "1");
        status_msg = std.fmt.bufPrint(
            &status_buf,
            "Installed Windows Update {s} (MSCF v{d}.{d}, {d} folders, {d} files){s}\r\n",
            .{ pkg_kb, hdr.ver_major, hdr.ver_minor, hdr.c_folders, hdr.c_files, if (norestart) " [norestart]" else "" },
        ) catch "Installed\r\n";
        if (!quiet) rt.print(status_msg);
    }

    if (log_file) |lf| {
        _ = rt.writeFileFrom(lf, status_msg);
    }

    rt.ExitProcess(0);
}
