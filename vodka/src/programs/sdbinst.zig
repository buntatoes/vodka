// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 sdbinst.exe — Application Compatibility Shim
// Database Installer. Supports -q, -u, -n <name>, -g <guid>, -p, validates
// SDB "sdbf" magic bytes at offset 8, and updates AppCompatFlags Registry keys.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const SDB_MAGIC = [4]u8{ 's', 'd', 'b', 'f' };
const INSTALLED_SDB_KEY = "Software\\Microsoft\\Windows NT\\CurrentVersion\\AppCompatFlags\\InstalledSDB";

const RegCreateKeyExAFn = *const fn (usize, [*:0]const u8, u32, ?[*:0]const u8, u32, u32, ?*anyopaque, *usize, ?*u32) callconv(.winapi) i32;
const RegOpenKeyExAFn = *const fn (usize, [*:0]const u8, u32, u32, *usize) callconv(.winapi) i32;
const RegSetValueExAFn = *const fn (usize, ?[*:0]const u8, u32, u32, [*]const u8, u32) callconv(.winapi) i32;
const RegDeleteKeyAFn = *const fn (usize, [*:0]const u8) callconv(.winapi) i32;
const RegCloseKeyFn = *const fn (usize) callconv(.winapi) i32;

var g_sdb_buf: [4096]u8 = undefined;

const SdbHeader = struct {
    major_ver: u32,
    minor_ver: u32,
};

fn printHelp() void {
    rt.println("Application Compatibility Shim Database Installer (sdbinst.exe)");
    rt.println("Usage: sdbinst [-?] [-q] [-u] [-g <guid>] [-p] [-n <name>] [<file.sdb>]");
    rt.println("");
    rt.println("Options:");
    rt.println("  -?          Display this help message");
    rt.println("  -q          Quiet mode: suppress status output");
    rt.println("  -u          Uninstall shim database");
    rt.println("  -g <guid>   GUID of the database (used with install or -u)");
    rt.println("  -n <name>   Display name of the database");
    rt.println("  -p          Allow patches to be registered");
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

fn regDeleteSubkey(root: usize, parent: []const u8, child: []const u8) bool {
    const adv = rt.LoadLibraryA("advapi32.dll");
    if (adv == 0) return false;
    const pOpen = rt.GetProcAddress(adv, "RegOpenKeyExA") orelse return false;
    const pDel = rt.GetProcAddress(adv, "RegDeleteKeyA") orelse return false;
    const pClose = rt.GetProcAddress(adv, "RegCloseKey") orelse return false;
    const regOpen: RegOpenKeyExAFn = @ptrCast(@alignCast(pOpen));
    const regDel: RegDeleteKeyAFn = @ptrCast(@alignCast(pDel));
    const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose));

    var p_buf: [512]u8 = @splat(0);
    var c_buf: [256]u8 = @splat(0);
    var hkey: usize = 0;
    if (regOpen(root, rt.copyZ(&p_buf, parent), 0, rt.KEY_ALL_ACCESS, &hkey) != 0) return false;
    defer _ = regClose(hkey);
    return regDel(hkey, rt.copyZ(&c_buf, child)) == 0;
}

fn deriveGuid(seed: []const u8, out: *[38]u8) []const u8 {
    var ha: u64 = 0xcbf29ce484222325;
    var hb: u64 = 0x517cc1b727220a95;
    for (seed) |ch| {
        const lc = std.ascii.toLower(ch);
        ha = (ha ^ lc) *% 0x100000001b3;
        hb = (hb ^ (@as(u64, lc) << 4)) *% 0x9e3779b97f4a7c15;
    }
    const p0: u32 = @truncate(ha >> 32);
    const p1: u16 = @truncate(ha >> 16);
    const p2: u16 = (@as(u16, @truncate(ha)) & 0x0FFF) | 0x4000;
    const p3: u16 = (@as(u16, @truncate(hb >> 48)) & 0x3FFF) | 0x8000;
    const p4: u48 = @truncate(hb);
    return std.fmt.bufPrint(out, "{{{X:0>8}-{X:0>4}-{X:0>4}-{X:0>4}-{X:0>12}}}", .{ p0, p1, p2, p3, p4 }) catch "{00000000-0000-4000-8000-000000000000}";
}

fn validateSdb(path: []const u8) union(enum) { ok: SdbHeader, open_failed: void, bad_magic: void } {
    const data = rt.readFileInto(path, &g_sdb_buf) orelse return .open_failed;
    if (data.len < 12) return .bad_magic;
    if (!std.mem.eql(u8, data[8..12], &SDB_MAGIC)) return .bad_magic;
    return .{ .ok = .{
        .major_ver = std.mem.readInt(u32, data[0..4], .little),
        .minor_ver = std.mem.readInt(u32, data[4..8], .little),
    } };
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var quiet = false;
    var uninstall = false;
    var allow_patches = false;
    var db_name: ?[]const u8 = null;
    var db_guid: ?[]const u8 = null;
    var sdb_path: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printHelp();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-q") or rt.eqlIgnoreCase(arg, "/q")) {
            quiet = true;
        } else if (rt.eqlIgnoreCase(arg, "-u") or rt.eqlIgnoreCase(arg, "/u")) {
            uninstall = true;
        } else if (rt.eqlIgnoreCase(arg, "-p") or rt.eqlIgnoreCase(arg, "/p")) {
            allow_patches = true;
        } else if (rt.eqlIgnoreCase(arg, "-n") or rt.eqlIgnoreCase(arg, "/n")) {
            db_name = it.next();
        } else if (rt.eqlIgnoreCase(arg, "-g") or rt.eqlIgnoreCase(arg, "/g")) {
            db_guid = it.next();
        } else if (arg.len > 0 and arg[0] != '-' and arg[0] != '/' and sdb_path == null) {
            sdb_path = arg;
        }
    }

    if (sdb_path == null and !(uninstall and (db_guid != null or db_name != null))) {
        printHelp();
        rt.ExitProcess(1);
    }

    var sdb_ver: SdbHeader = .{ .major_ver = 2, .minor_ver = 1 };
    if (sdb_path) |path| {
        switch (validateSdb(path)) {
            .open_failed => {
                if (!quiet) {
                    rt.eprint("sdbinst: Failed to open SDB file: ");
                    rt.eprintln(path);
                }
                rt.ExitProcess(1);
            },
            .bad_magic => {
                if (!quiet) {
                    rt.eprint("sdbinst: Invalid SDB file (missing 'sdbf' magic at offset 8): ");
                    rt.eprintln(path);
                }
                rt.ExitProcess(1);
            },
            .ok => |hdr| {
                sdb_ver = hdr;
            },
        }
    }

    var guid_buf: [38]u8 = undefined;
    const key_id = if (db_guid) |g|
        g
    else if (sdb_path) |p|
        deriveGuid(p, &guid_buf)
    else
        deriveGuid(db_name.?, &guid_buf);

    const desc = db_name orelse (sdb_path orelse key_id);

    var sub_buf: [512]u8 = undefined;
    const subkey = std.fmt.bufPrint(&sub_buf, "{s}\\{s}", .{ INSTALLED_SDB_KEY, key_id }) catch INSTALLED_SDB_KEY;

    if (uninstall) {
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, subkey, "DatabasePath");
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, subkey, "DatabaseDescription");
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, subkey, "DatabaseType");
        _ = regDeleteSubkey(rt.HKEY_LOCAL_MACHINE, INSTALLED_SDB_KEY, key_id);
        if (!quiet) {
            rt.print("Uninstallation of ");
            rt.print(desc);
            rt.println(" complete.");
        }
    } else {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, subkey, "DatabasePath", sdb_path.?);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, subkey, "DatabaseDescription", desc);
        _ = regSetDword(rt.HKEY_LOCAL_MACHINE, subkey, "DatabaseType", if (allow_patches) 0x80030000 else 0x80020000);
        if (!quiet) {
            rt.print("Installation of ");
            rt.print(desc);
            rt.print(" (SDB v");
            rt.printU64(sdb_ver.major_ver);
            rt.print(".");
            rt.printU64(sdb_ver.minor_ver);
            rt.print(", ");
            rt.print(key_id);
            rt.println(") complete.");
        }
    }

    rt.ExitProcess(0);
}
