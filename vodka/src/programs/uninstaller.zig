// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 uninstaller.exe — Add/Remove Programs CLI.
// Supports --list, --remove <guid|name>, --info <guid|name>, querying and
// updating HKLM/HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const UNINSTALL_KEY = "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall";

const RegOpenKeyExAFn = *const fn (usize, [*:0]const u8, u32, u32, *usize) callconv(.winapi) i32;
const RegEnumKeyExAFn = *const fn (usize, u32, [*]u8, *u32, ?*u32, ?[*]u8, ?*u32, ?*anyopaque) callconv(.winapi) i32;
const RegDeleteKeyAFn = *const fn (usize, [*:0]const u8) callconv(.winapi) i32;
const RegCloseKeyFn = *const fn (usize) callconv(.winapi) i32;

fn printHelp() void {
    rt.println("Add/Remove Programs CLI (uninstaller.exe)");
    rt.println("Usage: uninstaller [--list] [--remove <guid|name>] [--info <guid|name>]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --list, -l              List installed applications from Uninstall registry");
    rt.println("  --remove <guid|name>    Remove an installed application entry");
    rt.println("  --info <guid|name>      Display details for an installed application");
    rt.println("  /?, -h, --help          Display this help message");
}

fn listHive(root: usize, hive_label: []const u8) u32 {
    const adv = rt.LoadLibraryA("advapi32.dll");
    if (adv == 0) return 0;
    const pOpen = rt.GetProcAddress(adv, "RegOpenKeyExA") orelse return 0;
    const pEnum = rt.GetProcAddress(adv, "RegEnumKeyExA") orelse return 0;
    const pClose = rt.GetProcAddress(adv, "RegCloseKey") orelse return 0;
    const regOpen: RegOpenKeyExAFn = @ptrCast(@alignCast(pOpen));
    const regEnum: RegEnumKeyExAFn = @ptrCast(@alignCast(pEnum));
    const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose));

    var sk_z: [256]u8 = @splat(0);
    var hkey: usize = 0;
    if (regOpen(root, rt.copyZ(&sk_z, UNINSTALL_KEY), 0, rt.KEY_READ, &hkey) != 0) return 0;
    defer _ = regClose(hkey);

    var count: u32 = 0;
    var index: u32 = 0;
    while (index < 1024) : (index += 1) {
        var name_buf: [256]u8 = @splat(0);
        var name_len: u32 = @intCast(name_buf.len);
        if (regEnum(hkey, index, &name_buf, &name_len, null, null, null, null) != 0) break;
        const sub_name = name_buf[0..@min(@as(usize, name_len), name_buf.len)];

        var full_buf: [512]u8 = undefined;
        const full_key = std.fmt.bufPrint(&full_buf, "{s}\\{s}", .{ UNINSTALL_KEY, sub_name }) catch continue;

        var dn_buf: [256]u8 = undefined;
        var dv_buf: [128]u8 = undefined;
        const disp_name = rt.regQueryString(root, full_key, "DisplayName", &dn_buf) orelse sub_name;
        const disp_ver = rt.regQueryString(root, full_key, "DisplayVersion", &dv_buf) orelse "";

        rt.print("[");
        rt.print(hive_label);
        rt.print("] ");
        rt.print(sub_name);
        rt.print(" ||| ");
        rt.print(disp_name);
        if (disp_ver.len > 0) {
            rt.print(" (");
            rt.print(disp_ver);
            rt.print(")");
        }
        rt.println("");
        count += 1;
    }
    return count;
}

fn findAndShowInfo(root: usize, hive_label: []const u8, needle: []const u8) bool {
    var full_buf: [512]u8 = undefined;
    const direct_key = std.fmt.bufPrint(&full_buf, "{s}\\{s}", .{ UNINSTALL_KEY, needle }) catch return false;
    var val_buf: [256]u8 = undefined;

    if (rt.regQueryString(root, direct_key, "DisplayName", &val_buf)) |dn| {
        rt.print("Hive: ");
        rt.println(hive_label);
        rt.print("Key: ");
        rt.println(needle);
        rt.print("DisplayName: ");
        rt.println(dn);
        if (rt.regQueryString(root, direct_key, "DisplayVersion", &val_buf)) |v| {
            rt.print("DisplayVersion: ");
            rt.println(v);
        }
        if (rt.regQueryString(root, direct_key, "Publisher", &val_buf)) |v| {
            rt.print("Publisher: ");
            rt.println(v);
        }
        if (rt.regQueryString(root, direct_key, "UninstallString", &val_buf)) |v| {
            rt.print("UninstallString: ");
            rt.println(v);
        }
        return true;
    }
    return false;
}

fn removeFromHive(root: usize, needle: []const u8) bool {
    const adv = rt.LoadLibraryA("advapi32.dll");
    if (adv == 0) return false;
    const pOpen = rt.GetProcAddress(adv, "RegOpenKeyExA") orelse return false;
    const pEnum = rt.GetProcAddress(adv, "RegEnumKeyExA") orelse return false;
    const pDelKey = rt.GetProcAddress(adv, "RegDeleteKeyA") orelse return false;
    const pClose = rt.GetProcAddress(adv, "RegCloseKey") orelse return false;
    const regOpen: RegOpenKeyExAFn = @ptrCast(@alignCast(pOpen));
    const regEnum: RegEnumKeyExAFn = @ptrCast(@alignCast(pEnum));
    const regDelKey: RegDeleteKeyAFn = @ptrCast(@alignCast(pDelKey));
    const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose));

    var matched_key_buf: [256]u8 = @splat(0);
    var matched_len: usize = 0;

    // First try direct key name match
    var full_buf: [512]u8 = undefined;
    const direct_key = std.fmt.bufPrint(&full_buf, "{s}\\{s}", .{ UNINSTALL_KEY, needle }) catch return false;
    var tmp_val: [256]u8 = undefined;
    if (rt.regQueryString(root, direct_key, "DisplayName", &tmp_val) != null or
        rt.regQueryString(root, direct_key, "UninstallString", &tmp_val) != null)
    {
        const n = @min(needle.len, matched_key_buf.len - 1);
        @memcpy(matched_key_buf[0..n], needle[0..n]);
        matched_len = n;
    } else {
        // Scan subkeys for matching DisplayName or case-insensitive key name
        var sk_z: [256]u8 = @splat(0);
        var hkey: usize = 0;
        if (regOpen(root, rt.copyZ(&sk_z, UNINSTALL_KEY), 0, rt.KEY_READ, &hkey) == 0) {
            defer _ = regClose(hkey);
            var index: u32 = 0;
            while (index < 1024) : (index += 1) {
                var name_buf: [256]u8 = @splat(0);
                var name_len: u32 = @intCast(name_buf.len);
                if (regEnum(hkey, index, &name_buf, &name_len, null, null, null, null) != 0) break;
                const sub_name = name_buf[0..@min(@as(usize, name_len), name_buf.len)];
                const sub_full = std.fmt.bufPrint(&full_buf, "{s}\\{s}", .{ UNINSTALL_KEY, sub_name }) catch continue;
                const dn = rt.regQueryString(root, sub_full, "DisplayName", &tmp_val) orelse "";
                if (rt.eqlIgnoreCase(sub_name, needle) or rt.eqlIgnoreCase(dn, needle)) {
                    const n = @min(sub_name.len, matched_key_buf.len - 1);
                    @memcpy(matched_key_buf[0..n], sub_name[0..n]);
                    matched_len = n;
                    break;
                }
            }
        }
    }

    if (matched_len == 0) return false;
    const target_sub = matched_key_buf[0..matched_len];
    const target_full = std.fmt.bufPrint(&full_buf, "{s}\\{s}", .{ UNINSTALL_KEY, target_sub }) catch return false;

    _ = rt.regDeleteValue(root, target_full, "DisplayName");
    _ = rt.regDeleteValue(root, target_full, "DisplayVersion");
    _ = rt.regDeleteValue(root, target_full, "UninstallString");
    _ = rt.regDeleteValue(root, target_full, "Publisher");

    var root_z: [256]u8 = @splat(0);
    var child_z: [256]u8 = @splat(0);
    var hparent: usize = 0;
    if (regOpen(root, rt.copyZ(&root_z, UNINSTALL_KEY), 0, rt.KEY_ALL_ACCESS, &hparent) == 0) {
        defer _ = regClose(hparent);
        _ = regDelKey(hparent, rt.copyZ(&child_z, target_sub));
    }

    rt.print("Removed uninstall registration: ");
    rt.println(target_sub);
    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var do_list = false;
    var remove_target: ?[]const u8 = null;
    var info_target: ?[]const u8 = null;
    var saw_arg = false;

    while (it.next()) |arg| {
        saw_arg = true;
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printHelp();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--list") or rt.eqlIgnoreCase(arg, "-l")) {
            do_list = true;
        } else if (rt.eqlIgnoreCase(arg, "--remove") or rt.eqlIgnoreCase(arg, "-r")) {
            remove_target = it.next();
        } else if (rt.eqlIgnoreCase(arg, "--info") or rt.eqlIgnoreCase(arg, "-i")) {
            info_target = it.next();
        } else if (rt.startsWithIgnoreCase(arg, "--remove=")) {
            remove_target = arg[9..];
        } else if (rt.startsWithIgnoreCase(arg, "--info=")) {
            info_target = arg[7..];
        }
    }

    if (!saw_arg or do_list) {
        const c_lm = listHive(rt.HKEY_LOCAL_MACHINE, "HKLM");
        const c_cu = listHive(rt.HKEY_CURRENT_USER, "HKCU");
        if (c_lm + c_cu == 0) {
            rt.println("No installed applications registered in Uninstall keys.");
        }
        rt.ExitProcess(0);
    }

    if (info_target) |needle| {
        const found = findAndShowInfo(rt.HKEY_LOCAL_MACHINE, "HKLM", needle) or
            findAndShowInfo(rt.HKEY_CURRENT_USER, "HKCU", needle);
        if (!found) {
            rt.eprint("uninstaller: Entry not found: ");
            rt.eprintln(needle);
            rt.ExitProcess(1);
        }
        rt.ExitProcess(0);
    }

    if (remove_target) |needle| {
        const removed = removeFromHive(rt.HKEY_LOCAL_MACHINE, needle) or
            removeFromHive(rt.HKEY_CURRENT_USER, needle);
        if (!removed) {
            rt.eprint("uninstaller: Application not found in Uninstall registry: ");
            rt.eprintln(needle);
            rt.ExitProcess(1);
        }
        rt.ExitProcess(0);
    }

    printHelp();
    rt.ExitProcess(1);
}
