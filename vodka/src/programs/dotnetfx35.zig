// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 dotnetfx35.exe — .NET Framework 3.5 Setup &
// Feature Verifier. Supports /q, /norestart, /x (uninstall), --status, and
// populates HKLM\Software\Microsoft\NET Framework Setup\NDP\v3.5 (Install=1).

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const NDP_V35_KEY = "Software\\Microsoft\\NET Framework Setup\\NDP\\v3.5";
const NDP_V30_SETUP_KEY = "Software\\Microsoft\\NET Framework Setup\\NDP\\v3.0\\Setup";
const NDP_V20_KEY = "Software\\Microsoft\\NET Framework Setup\\NDP\\v2.0.50727";

const RegCreateKeyExAFn = *const fn (usize, [*:0]const u8, u32, ?[*:0]const u8, u32, u32, ?*anyopaque, *usize, ?*u32) callconv(.winapi) i32;
const RegOpenKeyExAFn = *const fn (usize, [*:0]const u8, u32, u32, *usize) callconv(.winapi) i32;
const RegSetValueExAFn = *const fn (usize, ?[*:0]const u8, u32, u32, [*]const u8, u32) callconv(.winapi) i32;
const RegQueryValueExAFn = *const fn (usize, ?[*:0]const u8, ?*u32, ?*u32, ?[*]u8, ?*u32) callconv(.winapi) i32;
const RegCloseKeyFn = *const fn (usize) callconv(.winapi) i32;

fn printHelp() void {
    rt.println("Microsoft .NET Framework 3.5 Setup & Feature Verifier (dotnetfx35.exe)");
    rt.println("Usage: dotnetfx35 [/q] [/norestart] [/x] [--status]");
    rt.println("");
    rt.println("Options:");
    rt.println("  /q, /quiet      Unattended quiet installation");
    rt.println("  /qb, /passive   Basic progress mode without prompts");
    rt.println("  /norestart      Suppress system restart after setup");
    rt.println("  /x, /uninstall  Mark .NET Framework 3.5 feature as uninstalled");
    rt.println("  --status        Query and display .NET Framework 3.5 Registry status");
    rt.println("  /?, -h          Display this help message");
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

fn regQueryDword(root: usize, subkey: []const u8, name: []const u8) ?u32 {
    const adv = rt.LoadLibraryA("advapi32.dll");
    if (adv == 0) return null;
    const pOpen = rt.GetProcAddress(adv, "RegOpenKeyExA") orelse return null;
    const pQuery = rt.GetProcAddress(adv, "RegQueryValueExA") orelse return null;
    const pClose = rt.GetProcAddress(adv, "RegCloseKey") orelse return null;
    const regOpen: RegOpenKeyExAFn = @ptrCast(@alignCast(pOpen));
    const regQuery: RegQueryValueExAFn = @ptrCast(@alignCast(pQuery));
    const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose));

    var sk_buf: [512]u8 = @splat(0);
    var nm_buf: [256]u8 = @splat(0);
    var hkey: usize = 0;
    if (regOpen(root, rt.copyZ(&sk_buf, subkey), 0, rt.KEY_READ, &hkey) != 0) return null;
    defer _ = regClose(hkey);
    var raw: [4]u8 = @splat(0);
    var sz: u32 = 4;
    var rtype: u32 = 0;
    if (regQuery(hkey, rt.copyZ(&nm_buf, name), null, &rtype, &raw, &sz) != 0) return null;
    if (sz < 4) return null;
    return std.mem.readInt(u32, &raw, .little);
}

fn showStatus() u32 {
    const install_val = regQueryDword(rt.HKEY_LOCAL_MACHINE, NDP_V35_KEY, "Install") orelse 0;
    const sp_val = regQueryDword(rt.HKEY_LOCAL_MACHINE, NDP_V35_KEY, "SP") orelse 0;
    var ver_buf: [128]u8 = undefined;
    const ver = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, NDP_V35_KEY, "Version", &ver_buf) orelse "(not set)";

    rt.print(".NET Framework 3.5 Status: ");
    if (install_val == 1) {
        rt.println("Installed");
    } else {
        rt.println("Not Installed");
    }
    rt.print("  Install: ");
    rt.printU64(install_val);
    rt.println("");
    rt.print("  SP:      ");
    rt.printU64(sp_val);
    rt.println("");
    rt.print("  Version: ");
    rt.println(ver);

    return if (install_val == 1) 0 else 1;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var quiet = false;
    var norestart = false;
    var check_status = false;
    var uninstall = false;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printHelp();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/q") or rt.eqlIgnoreCase(arg, "/quiet") or rt.eqlIgnoreCase(arg, "/qb") or rt.eqlIgnoreCase(arg, "/passive") or rt.eqlIgnoreCase(arg, "-q")) {
            quiet = true;
        } else if (rt.eqlIgnoreCase(arg, "/norestart") or rt.eqlIgnoreCase(arg, "-norestart")) {
            norestart = true;
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            check_status = true;
        } else if (rt.eqlIgnoreCase(arg, "/x") or rt.eqlIgnoreCase(arg, "/uninstall")) {
            uninstall = true;
        }
    }

    if (check_status) {
        rt.ExitProcess(showStatus());
    }

    if (uninstall) {
        _ = regSetDword(rt.HKEY_LOCAL_MACHINE, NDP_V35_KEY, "Install", 0);
        if (!quiet) {
            rt.println("Microsoft .NET Framework 3.5 feature disabled (Install=0).");
        }
        rt.ExitProcess(0);
    }

    // Populate .NET Framework 3.5 (+ prerequisite 2.0/3.0) Registry keys
    _ = regSetDword(rt.HKEY_LOCAL_MACHINE, NDP_V35_KEY, "Install", 1);
    _ = regSetDword(rt.HKEY_LOCAL_MACHINE, NDP_V35_KEY, "SP", 1);
    _ = regSetDword(rt.HKEY_LOCAL_MACHINE, NDP_V35_KEY, "CBS", 1);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NDP_V35_KEY, "Version", "3.5.30729.4926");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NDP_V35_KEY, "InstallPath", "C:\\Windows\\Microsoft.NET\\Framework64\\v3.5\\");

    _ = regSetDword(rt.HKEY_LOCAL_MACHINE, NDP_V20_KEY, "Install", 1);
    _ = regSetDword(rt.HKEY_LOCAL_MACHINE, NDP_V20_KEY, "SP", 2);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NDP_V20_KEY, "Version", "2.0.50727.4927");

    _ = regSetDword(rt.HKEY_LOCAL_MACHINE, NDP_V30_SETUP_KEY, "InstallSuccess", 1);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NDP_V30_SETUP_KEY, "Version", "3.0.30729.4926");

    if (!quiet) {
        rt.print("Microsoft .NET Framework 3.5 SP1 installation succeeded");
        if (norestart) rt.print(" (restart suppressed)");
        rt.println(".");
    }

    rt.ExitProcess(0);
}
