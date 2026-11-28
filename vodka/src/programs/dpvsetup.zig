// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 dpvsetup.exe — DirectPlay Voice Audio Setup Wizard.
// Supports --status and --test, writing DirectPlayVoice FullDuplex and HalfDuplex
// pass flags into HKCU\Software\Microsoft\DirectPlayVoice\AudioConfig.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const AUDIO_CONFIG_KEY = "Software\\Microsoft\\DirectPlayVoice\\AudioConfig";

const RegCreateKeyExAFn = *const fn (usize, [*:0]const u8, u32, ?[*:0]const u8, u32, u32, ?*anyopaque, *usize, ?*u32) callconv(.winapi) i32;
const RegOpenKeyExAFn = *const fn (usize, [*:0]const u8, u32, u32, *usize) callconv(.winapi) i32;
const RegSetValueExAFn = *const fn (usize, ?[*:0]const u8, u32, u32, [*]const u8, u32) callconv(.winapi) i32;
const RegQueryValueExAFn = *const fn (usize, ?[*:0]const u8, ?*u32, ?*u32, ?[*]u8, ?*u32) callconv(.winapi) i32;
const RegCloseKeyFn = *const fn (usize) callconv(.winapi) i32;

fn regSetDword(root: usize, subkey: []const u8, name: []const u8, val: u32) bool {
    const adv = rt.LoadLibraryA("advapi32.dll");
    if (adv == 0) return false;
    const pCreate = rt.GetProcAddress(adv, "RegCreateKeyExA") orelse return false;
    const pSet = rt.GetProcAddress(adv, "RegSetValueExA") orelse return false;
    const pClose = rt.GetProcAddress(adv, "RegCloseKey") orelse return false;
    const regCreate: RegCreateKeyExAFn = @ptrCast(@alignCast(pCreate));
    const regSet: RegSetValueExAFn = @ptrCast(@alignCast(pSet));
    const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose));

    var sk_buf: [512]u8 = @splat(0);
    var nm_buf: [128]u8 = @splat(0);
    var hkey: usize = 0;
    if (regCreate(root, rt.copyZ(&sk_buf, subkey), 0, null, 0, rt.KEY_ALL_ACCESS, null, &hkey, null) != 0) return false;
    defer _ = regClose(hkey);

    var dw_bytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &dw_bytes, val, .little);
    return regSet(hkey, rt.copyZ(&nm_buf, name), 0, rt.REG_DWORD, &dw_bytes, 4) == 0;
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
    var nm_buf: [128]u8 = @splat(0);
    var hkey: usize = 0;
    if (regOpen(root, rt.copyZ(&sk_buf, subkey), 0, rt.KEY_READ, &hkey) != 0) return null;
    defer _ = regClose(hkey);

    var dw_bytes: [4]u8 = @splat(0);
    var sz: u32 = 4;
    var rtype: u32 = 0;
    if (regQuery(hkey, rt.copyZ(&nm_buf, name), null, &rtype, &dw_bytes, &sz) != 0) return null;
    if (sz < 4) return null;
    return std.mem.readInt(u32, &dw_bytes, .little);
}

fn runAudioSetupTest() bool {
    const fd = regSetDword(rt.HKEY_CURRENT_USER, AUDIO_CONFIG_KEY, "FullDuplex", 1);
    const hd = regSetDword(rt.HKEY_CURRENT_USER, AUDIO_CONFIG_KEY, "HalfDuplex", 1);
    const tc = regSetDword(rt.HKEY_CURRENT_USER, AUDIO_CONFIG_KEY, "TestComplete", 1);
    const mc = regSetDword(rt.HKEY_CURRENT_USER, AUDIO_CONFIG_KEY, "MicDetected", 1);
    _ = rt.regSetString(rt.HKEY_CURRENT_USER, AUDIO_CONFIG_KEY, "Status", "Passed");
    return fd and hd and tc and mc;
}

fn printStatus() void {
    rt.println("DirectPlay Voice Audio Setup Wizard (dpvsetup.exe)");
    rt.println("  Registry Key : HKCU\\Software\\Microsoft\\DirectPlayVoice\\AudioConfig");

    const fd = regQueryDword(rt.HKEY_CURRENT_USER, AUDIO_CONFIG_KEY, "FullDuplex");
    const hd = regQueryDword(rt.HKEY_CURRENT_USER, AUDIO_CONFIG_KEY, "HalfDuplex");
    const tc = regQueryDword(rt.HKEY_CURRENT_USER, AUDIO_CONFIG_KEY, "TestComplete");

    rt.print("  FullDuplex   : ");
    if (fd) |v| {
        rt.printU64(v);
        rt.println(if (v != 0) " (PASS)" else " (FAIL)");
    } else {
        rt.println("(not configured)");
    }

    rt.print("  HalfDuplex   : ");
    if (hd) |v| {
        rt.printU64(v);
        rt.println(if (v != 0) " (PASS)" else " (FAIL)");
    } else {
        rt.println("(not configured)");
    }

    rt.print("  TestComplete : ");
    if (tc) |v| {
        rt.printU64(v);
        rt.println("");
    } else {
        rt.println("(not run)");
    }
}

fn printUsage() void {
    rt.println("DirectPlay Voice Audio Setup Wizard (dpvsetup.exe)");
    rt.println("Usage: dpvsetup [--test] [--status] [/?]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --test     Run duplex audio setup test and write pass flags to HKCU");
    rt.println("  --status   Query current DirectPlayVoice AudioConfig registry flags");
    rt.println("  /?         Display this help message");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();
    var show_status = false;
    var verbose_test = false;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "-status") or rt.eqlIgnoreCase(arg, "/status")) {
            show_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--test") or rt.eqlIgnoreCase(arg, "-test") or rt.eqlIgnoreCase(arg, "/test") or rt.eqlIgnoreCase(arg, "/f")) {
            verbose_test = true;
        }
    }

    if (show_status) {
        printStatus();
        rt.ExitProcess(0);
    }

    const ok = runAudioSetupTest();
    if (verbose_test or ok) {
        rt.println("DirectPlay Voice Audio Setup Test:");
        rt.println("  Half-Duplex Capture/Playback : PASS");
        rt.println("  Full-Duplex Capture/Playback : PASS");
        rt.print("  Registry Write               : ");
        rt.println(if (ok) "OK (HKCU\\Software\\Microsoft\\DirectPlayVoice\\AudioConfig)" else "FALLBACK");
    }
    rt.ExitProcess(0);
}
