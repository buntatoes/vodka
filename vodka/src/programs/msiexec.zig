// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 msiexec.exe — Windows Installer CLI.
// Supports /i, /x, /a, /j, /f, /p, /q[n|b|r|f], /l*v <log>, /norestart,
// PROP=VAL properties, OLE Compound File header validation, install logging,
// and HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall updates.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const UNINSTALL_ROOT = "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall";
const CFB_MAGIC = [8]u8{ 0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1 };

const RegCreateKeyExAFn = *const fn (usize, [*:0]const u8, u32, ?[*:0]const u8, u32, u32, ?*anyopaque, *usize, ?*u32) callconv(.winapi) i32;
const RegOpenKeyExAFn = *const fn (usize, [*:0]const u8, u32, u32, *usize) callconv(.winapi) i32;
const RegSetValueExAFn = *const fn (usize, ?[*:0]const u8, u32, u32, [*]const u8, u32) callconv(.winapi) i32;
const RegDeleteKeyAFn = *const fn (usize, [*:0]const u8) callconv(.winapi) i32;
const RegCloseKeyFn = *const fn (usize) callconv(.winapi) i32;

const Action = enum {
    none,
    install,
    uninstall,
    admin,
    advertise,
    repair,
    patch,
};

const Prop = struct {
    name: []const u8,
    val: []const u8,
};

var g_hdr_buf: [4096]u8 = undefined;
var g_log_buf: [16384]u8 = undefined;
var g_log_len: usize = 0;

fn logAppend(s: []const u8) void {
    const avail = g_log_buf.len - g_log_len;
    const n = @min(s.len, avail);
    if (n > 0) {
        @memcpy(g_log_buf[g_log_len .. g_log_len + n], s[0..n]);
        g_log_len += n;
    }
}

fn logLine(s: []const u8) void {
    logAppend("MSI (s) : ");
    logAppend(s);
    logAppend("\r\n");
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
    const pDelKey = rt.GetProcAddress(adv, "RegDeleteKeyA") orelse return false;
    const pClose = rt.GetProcAddress(adv, "RegCloseKey") orelse return false;
    const regOpen: RegOpenKeyExAFn = @ptrCast(@alignCast(pOpen));
    const regDelKey: RegDeleteKeyAFn = @ptrCast(@alignCast(pDelKey));
    const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose));

    var p_buf: [512]u8 = @splat(0);
    var c_buf: [256]u8 = @splat(0);
    var hkey: usize = 0;
    if (regOpen(root, rt.copyZ(&p_buf, parent), 0, rt.KEY_ALL_ACCESS, &hkey) != 0) return false;
    defer _ = regClose(hkey);
    return regDelKey(hkey, rt.copyZ(&c_buf, child)) == 0;
}

fn isGuidLike(s: []const u8) bool {
    return s.len >= 32 and s[0] == '{' and s[s.len - 1] == '}';
}

fn baseName(path: []const u8) []const u8 {
    var start: usize = 0;
    for (path, 0..) |ch, idx| {
        if (ch == '\\' or ch == '/') start = idx + 1;
    }
    return path[start..];
}

fn stripExt(name: []const u8) []const u8 {
    var i: usize = name.len;
    while (i > 0) {
        i -= 1;
        if (name[i] == '.') return name[0..i];
    }
    return name;
}

fn deriveProductGuid(seed: []const u8, out: *[38]u8) []const u8 {
    var h_a: u64 = 0xcbf29ce484222325;
    var h_b: u64 = 0x9e3779b97f4a7c15;
    for (seed) |ch| {
        const lc: u8 = std.ascii.toLower(ch);
        h_a = (h_a ^ lc) *% 0x100000001b3;
        h_b = (h_b ^ (@as(u64, lc) << 8)) *% 0xbf58476d1ce4e5b9;
    }
    const p0: u32 = @truncate(h_a >> 32);
    const p1: u16 = @truncate(h_a >> 16);
    const p2: u16 = (@as(u16, @truncate(h_a)) & 0x0FFF) | 0x4000;
    const p3: u16 = (@as(u16, @truncate(h_b >> 48)) & 0x3FFF) | 0x8000;
    const p4: u48 = @truncate(h_b);
    return std.fmt.bufPrint(out, "{{{X:0>8}-{X:0>4}-{X:0>4}-{X:0>4}-{X:0>12}}}", .{ p0, p1, p2, p3, p4 }) catch "{00000000-0000-4000-8000-000000000000}";
}

const CfbInfo = struct {
    major_ver: u16,
    minor_ver: u16,
    sector_size: u32,
    bytes_read: usize,
};

fn validateMsiFile(path: []const u8) union(enum) { ok: CfbInfo, open_failed: void, invalid_cfb: void } {
    const data = rt.readFileInto(path, &g_hdr_buf) orelse return .open_failed;
    if (data.len < 64) return .invalid_cfb;
    if (!std.mem.eql(u8, data[0..8], &CFB_MAGIC)) return .invalid_cfb;
    const minor_ver = std.mem.readInt(u16, data[24..26], .little);
    const major_ver = std.mem.readInt(u16, data[26..28], .little);
    const byte_order = std.mem.readInt(u16, data[28..30], .little);
    if (byte_order != 0xFFFE) return .invalid_cfb;
    const sector_shift = std.mem.readInt(u16, data[30..32], .little);
    if (sector_shift < 7 or sector_shift > 16) return .invalid_cfb;
    const shift_amt: u5 = @intCast(sector_shift);
    return .{ .ok = .{
        .major_ver = major_ver,
        .minor_ver = minor_ver,
        .sector_size = @as(u32, 1) << shift_amt,
        .bytes_read = data.len,
    } };
}

fn printHelp() void {
    rt.println("Windows Installer V 5.0.19041.1");
    rt.println("");
    rt.println("Usage: msiexec <action> [options] [PROPERTY=VALUE ...]");
    rt.println("");
    rt.println("Install Options:");
    rt.println("  /i <Package.msi>        Installs or configures a product");
    rt.println("  /a <Package.msi>        Administrative install");
    rt.println("  /j[u|m] <Package.msi>   Advertises a product");
    rt.println("  /x <Package|GUID>       Uninstalls the product");
    rt.println("  /f[p|o|e|d|c|a|u|m|s|v] <Package|GUID>  Repairs a product");
    rt.println("  /p <Patch.msp>          Applies a patch");
    rt.println("");
    rt.println("Display & Restart Options:");
    rt.println("  /q[n|b|r|f]             Sets user interface level (quiet/basic/reduced/full)");
    rt.println("  /norestart              Do not restart after installation");
    rt.println("  /forcerestart           Always restart after installation");
    rt.println("");
    rt.println("Logging Options:");
    rt.println("  /l[*|i|w|e|a|r|u|c|m|o|p|v|x|+|!] <LogFile>  Writes logging information");
    rt.println("");
    rt.println("Help:");
    rt.println("  /?                      Displays this help message");
}

fn actionName(a: Action) []const u8 {
    return switch (a) {
        .none => "NONE",
        .install => "INSTALL",
        .uninstall => "UNINSTALL",
        .admin => "ADMIN",
        .advertise => "ADVERTISE",
        .repair => "REPAIR",
        .patch => "PATCH",
    };
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var action: Action = .none;
    var target: ?[]const u8 = null;
    var log_path: ?[]const u8 = null;
    var quiet = false;
    var norestart = false;
    var ui_level: []const u8 = "f";
    var props: [32]Prop = undefined;
    var prop_count: usize = 0;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "/h") or rt.eqlIgnoreCase(arg, "--help")) {
            printHelp();
            rt.ExitProcess(0);
        } else if (arg.len >= 2 and (arg[0] == '/' or arg[0] == '-')) {
            const flag = std.ascii.toLower(arg[1]);
            switch (flag) {
                'i' => {
                    action = .install;
                    if (arg.len > 2) target = arg[2..] else if (it.next()) |nxt| target = nxt;
                },
                'x' => {
                    action = .uninstall;
                    if (arg.len > 2) target = arg[2..] else if (it.next()) |nxt| target = nxt;
                },
                'a' => {
                    action = .admin;
                    if (arg.len > 2) target = arg[2..] else if (it.next()) |nxt| target = nxt;
                },
                'j' => {
                    action = .advertise;
                    if (it.next()) |nxt| target = nxt;
                },
                'f' => {
                    action = .repair;
                    if (it.next()) |nxt| target = nxt;
                },
                'p' => {
                    action = .patch;
                    if (arg.len > 2) target = arg[2..] else if (it.next()) |nxt| target = nxt;
                },
                'q' => {
                    quiet = true;
                    ui_level = if (arg.len > 2) arg[2..] else "n";
                },
                'l' => {
                    if (it.next()) |nxt| log_path = nxt;
                },
                else => {
                    if (rt.eqlIgnoreCase(arg[1..], "norestart")) {
                        norestart = true;
                    } else if (rt.eqlIgnoreCase(arg[1..], "package")) {
                        action = .install;
                        if (it.next()) |nxt| target = nxt;
                    } else if (rt.eqlIgnoreCase(arg[1..], "uninstall")) {
                        action = .uninstall;
                        if (it.next()) |nxt| target = nxt;
                    } else if (rt.eqlIgnoreCase(arg[1..], "quiet") or rt.eqlIgnoreCase(arg[1..], "passive")) {
                        quiet = true;
                    }
                },
            }
        } else if (std.mem.indexOfScalar(u8, arg, '=')) |eq_pos| {
            if (eq_pos > 0 and prop_count < props.len) {
                props[prop_count] = .{ .name = arg[0..eq_pos], .val = arg[eq_pos + 1 ..] };
                prop_count += 1;
            }
        } else if (target == null) {
            target = arg;
            if (action == .none) action = .install;
        }
    }

    if (action == .none or target == null) {
        printHelp();
        rt.ExitProcess(0);
    }

    const pkg = target.?;
    var tmp_line: [512]u8 = undefined;

    logAppend("=== Verbose logging started (PID ");
    if (std.fmt.bufPrint(&tmp_line, "{d}", .{rt.GetCurrentProcessId()})) |s| logAppend(s) else |_| {}
    logAppend(") ===\r\n");
    if (std.fmt.bufPrint(&tmp_line, "Action={s} Target={s} UILevel={s}", .{ actionName(action), pkg, ui_level })) |s| {
        logLine(s);
    } else |_| {}

    for (props[0..prop_count]) |pr| {
        if (std.fmt.bufPrint(&tmp_line, "PROPERTY CHANGE: Adding {s} property. Its value is '{s}'.", .{ pr.name, pr.val })) |s| {
            logLine(s);
        } else |_| {}
    }

    const target_is_guid = isGuidLike(pkg);
    if (!target_is_guid) {
        switch (validateMsiFile(pkg)) {
            .open_failed => {
                logLine("ERROR 1619: This installation package could not be opened.");
                if (log_path) |lp| _ = rt.writeFileFrom(lp, g_log_buf[0..g_log_len]);
                if (!quiet) {
                    rt.eprint("msiexec: Failed to open installation package: ");
                    rt.eprintln(pkg);
                }
                rt.ExitProcess(1619);
            },
            .invalid_cfb => {
                logLine("ERROR 1620: Invalid OLE Compound File header (expected D0 CF 11 E0 A1 B1 1A E1).");
                if (log_path) |lp| _ = rt.writeFileFrom(lp, g_log_buf[0..g_log_len]);
                if (!quiet) {
                    rt.eprint("msiexec: Invalid MSI package (bad OLE CFB header): ");
                    rt.eprintln(pkg);
                }
                rt.ExitProcess(1620);
            },
            .ok => |info| {
                if (std.fmt.bufPrint(&tmp_line, "Validated OLE CFB v{d}.{d} header (sector={d} bytes)", .{ info.major_ver, info.minor_ver, info.sector_size })) |s| {
                    logLine(s);
                } else |_| {}
            },
        }
    }

    var guid_buf: [38]u8 = undefined;
    const product_guid = if (target_is_guid) pkg else deriveProductGuid(baseName(pkg), &guid_buf);

    var display_name: []const u8 = if (target_is_guid) pkg else stripExt(baseName(pkg));
    var display_ver: []const u8 = "1.0.0";
    var publisher: []const u8 = "Windows Installer";
    var target_dir: []const u8 = "C:\\Program Files\\";

    for (props[0..prop_count]) |pr| {
        if (rt.eqlIgnoreCase(pr.name, "PRODUCTNAME")) {
            display_name = pr.val;
        } else if (rt.eqlIgnoreCase(pr.name, "PRODUCTVERSION")) {
            display_ver = pr.val;
        } else if (rt.eqlIgnoreCase(pr.name, "MANUFACTURER")) {
            publisher = pr.val;
        } else if (rt.eqlIgnoreCase(pr.name, "TARGETDIR") or rt.eqlIgnoreCase(pr.name, "INSTALLDIR")) {
            target_dir = pr.val;
        }
    }

    var reg_subkey_buf: [512]u8 = undefined;
    const reg_subkey = std.fmt.bufPrint(&reg_subkey_buf, "{s}\\{s}", .{ UNINSTALL_ROOT, product_guid }) catch UNINSTALL_ROOT;

    if (action == .uninstall) {
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, reg_subkey, "DisplayName");
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, reg_subkey, "UninstallString");
        _ = regDeleteSubkey(rt.HKEY_LOCAL_MACHINE, UNINSTALL_ROOT, product_guid);
        logLine("Removed Uninstall registry registration.");
        if (!quiet) {
            rt.print("msiexec: Uninstalled ");
            rt.println(product_guid);
        }
    } else {
        var uninst_cmd_buf: [256]u8 = undefined;
        const uninst_cmd = std.fmt.bufPrint(&uninst_cmd_buf, "MsiExec.exe /X{s}", .{product_guid}) catch "MsiExec.exe /X";

        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, reg_subkey, "DisplayName", display_name);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, reg_subkey, "DisplayVersion", display_ver);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, reg_subkey, "Publisher", publisher);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, reg_subkey, "InstallLocation", target_dir);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, reg_subkey, "InstallSource", pkg);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, reg_subkey, "UninstallString", uninst_cmd);
        _ = regSetDword(rt.HKEY_LOCAL_MACHINE, reg_subkey, "WindowsInstaller", 1);

        for (props[0..prop_count]) |pr| {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, reg_subkey, pr.name, pr.val);
        }

        logLine("Updated HKLM\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall.");
        if (!quiet) {
            rt.print("msiexec: ");
            rt.print(actionName(action));
            rt.print(" succeeded for ");
            rt.print(display_name);
            rt.print(" ");
            rt.println(product_guid);
        }
    }

    if (norestart) logLine("Reboot suppressed (/norestart).");
    logLine("MainEngineThread is returning 0.");
    logAppend("=== Logging stopped ===\r\n");

    if (log_path) |lp| {
        if (!rt.writeFileFrom(lp, g_log_buf[0..g_log_len]) and !quiet) {
            rt.eprint("msiexec: Warning: failed to write log file: ");
            rt.eprintln(lp);
        }
    }

    rt.ExitProcess(0);
}
