// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 WPF Font Cache Service (presentationfontcache.exe).
// Registers font cache status in the Registry and scans C:\Windows\Fonts on
// startup or --rebuild.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const svc_key = "SYSTEM\\CurrentControlSet\\Services\\FontCache3.0.0.0";
const cache_key = "SOFTWARE\\Microsoft\\Avalon.Graphics\\FontCache";
const cache_file_path = "C:\\Windows\\ServiceProfiles\\LocalService\\AppData\\Local\\FontCache3.0.0.0.dat";

fn printUsage() void {
    rt.println("Vodka WPF Font Cache Service (presentationfontcache.exe)");
    rt.println("Usage: presentationfontcache.exe [options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --status    Display WPF Font Cache service and index status");
    rt.println("  --rebuild   Rescan system fonts directory and refresh cache registry state");
    rt.println("  --once      Initialize font cache state once and exit");
    rt.println("  /?, --help  Show this help message");
}

fn isFontExtension(name: []const u8) bool {
    const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse return false;
    const ext = name[dot..];
    return rt.eqlIgnoreCase(ext, ".ttf") or
        rt.eqlIgnoreCase(ext, ".otf") or
        rt.eqlIgnoreCase(ext, ".ttc") or
        rt.eqlIgnoreCase(ext, ".fon");
}

fn scanFontsCount() usize {
    var fdata: rt.Win32FindDataA = std.mem.zeroes(rt.Win32FindDataA);
    const handle = rt.FindFirstFileA("C:\\Windows\\Fonts\\*", &fdata);
    if (handle == rt.INVALID_HANDLE_VALUE) return 0;
    defer _ = rt.FindClose(handle);

    var count: usize = 0;
    while (true) {
        if ((fdata.dwFileAttributes & rt.FILE_ATTRIBUTE_DIRECTORY) == 0) {
            const name = std.mem.sliceTo(&fdata.cFileName, 0);
            if (isFontExtension(name)) count += 1;
        }
        if (rt.FindNextFileA(handle, &fdata) == 0) break;
    }
    return count;
}

fn initFontCache(rebuild: bool) usize {
    var pid_buf: [32]u8 = undefined;
    const pid_str = std.fmt.bufPrint(&pid_buf, "{d}", .{rt.GetCurrentProcessId()}) catch "0";

    const font_count = scanFontsCount();
    var cnt_buf: [32]u8 = undefined;
    const cnt_str = std.fmt.bufPrint(&cnt_buf, "{d}", .{font_count}) catch "0";

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "DisplayName", "Windows Presentation Foundation Font Cache 3.0.0.0");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "ImagePath", "C:\\Windows\\System32\\presentationfontcache.exe");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "Start", "DEMAND_START");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", "RUNNING");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "HostPid", pid_str);

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cache_key, "CachePath", cache_file_path);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cache_key, "IndexedFonts", cnt_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, cache_key, "CacheState", if (rebuild) "Rebuilt" else "Ready");
    return font_count;
}

fn showStatus() void {
    var st_buf: [64]u8 = undefined;
    var cs_buf: [64]u8 = undefined;
    var path_buf: [256]u8 = undefined;
    var cnt_buf: [32]u8 = undefined;

    const svc_state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", &st_buf) orelse "RUNNING";
    const cache_state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, cache_key, "CacheState", &cs_buf) orelse "Ready";
    const cache_path = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, cache_key, "CachePath", &path_buf) orelse cache_file_path;
    const indexed = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, cache_key, "IndexedFonts", &cnt_buf) orelse "0";

    rt.println("WPF Font Cache Service (presentationfontcache.exe)");
    rt.print("  Service State  : ");
    rt.println(svc_state);
    rt.print("  Host PID       : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");
    rt.print("  Cache State    : ");
    rt.println(cache_state);
    rt.print("  Indexed Fonts  : ");
    rt.println(indexed);
    rt.print("  Cache Path     : ");
    rt.println(cache_path);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var mode_status = false;
    var mode_rebuild = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            mode_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--rebuild") or rt.eqlIgnoreCase(arg, "/rebuild")) {
            mode_rebuild = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "/once")) {
            // Single-pass initialization mode.
        } else {
            rt.eprint("presentationfontcache.exe: unrecognized option: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    const fonts = initFontCache(mode_rebuild);
    if (mode_status) {
        showStatus();
    } else if (mode_rebuild) {
        rt.print("WPF Font Cache rebuilt (");
        rt.printU64(fonts);
        rt.println(" fonts indexed).");
    } else {
        rt.print("WPF Font Cache Service initialized (");
        rt.printU64(fonts);
        rt.print(" fonts indexed, PID ");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println(").");
    }
    rt.ExitProcess(0);
}
