// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 COM+ Surrogate Process Host (dllhost.exe).
// Handles /Processid:{CLSID}, queries HKCR\CLSID\<id>\InprocServer32,
// and loads the surrogate DLL when present.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn printUsage() void {
    rt.println("Vodka COM+ Surrogate Host (dllhost.exe)");
    rt.println("Usage: dllhost.exe /Processid:{CLSID} [--status] [--once]");
    rt.println("");
    rt.println("Options:");
    rt.println("  /Processid:<CLSID>  COM AppID/CLSID to host in a surrogate process");
    rt.println("  --status            Display COM+ surrogate host status");
    rt.println("  --once              Initialize surrogate once and exit");
    rt.println("  /?, --help          Show this help message");
}

fn loadSurrogate(clsid: []const u8) u32 {
    if (clsid.len == 0) {
        rt.eprintln("dllhost.exe: empty CLSID provided to /Processid.");
        return 1;
    }

    var pid_buf: [32]u8 = undefined;
    const pid_str = std.fmt.bufPrint(&pid_buf, "{d}", .{rt.GetCurrentProcessId()}) catch "0";
    var surr_key_buf: [256]u8 = undefined;
    const surr_key = std.fmt.bufPrint(&surr_key_buf, "SYSTEM\\CurrentControlSet\\Control\\COM3\\Surrogates\\{s}", .{clsid}) catch "";
    if (surr_key.len > 0) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, surr_key, "HostPid", pid_str);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, surr_key, "State", "ACTIVE");
    }

    rt.print("dllhost.exe: COM+ surrogate for ");
    rt.println(clsid);

    var inproc_key_buf: [256]u8 = undefined;
    const inproc_key = std.fmt.bufPrint(&inproc_key_buf, "CLSID\\{s}\\InprocServer32", .{clsid}) catch return 1;

    var dll_buf: [512]u8 = undefined;
    var dll_path = rt.regQueryString(rt.HKEY_CLASSES_ROOT, inproc_key, "", &dll_buf);
    if (dll_path == null or dll_path.?.len == 0) {
        dll_path = rt.regQueryString(rt.HKEY_CLASSES_ROOT, inproc_key, "DllPath", &dll_buf);
    }

    if (dll_path == null or dll_path.?.len == 0) {
        // Fallback check under HKCR\AppID\<clsid>
        var appid_key_buf: [256]u8 = undefined;
        const appid_key = std.fmt.bufPrint(&appid_key_buf, "AppID\\{s}", .{clsid}) catch "";
        if (appid_key.len > 0) {
            dll_path = rt.regQueryString(rt.HKEY_CLASSES_ROOT, appid_key, "DllSurrogate", &dll_buf);
        }
    }

    if (dll_path) |path| {
        if (path.len > 0) {
            rt.print("  InprocServer32 : ");
            rt.println(path);
            var zbuf: [512]u8 = @splat(0);
            const mod = rt.LoadLibraryA(rt.copyZ(&zbuf, path));
            if (mod != 0) {
                const has_factory = rt.GetProcAddress(mod, "DllGetClassObject") != null;
                const has_unload = rt.GetProcAddress(mod, "DllCanUnloadNow") != null;
                rt.print("  Surrogate DLL  : LOADED (DllGetClassObject=");
                rt.print(if (has_factory) "yes" else "no");
                rt.print(", DllCanUnloadNow=");
                rt.print(if (has_unload) "yes" else "no");
                rt.println(")");
                if (surr_key.len > 0) {
                    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, surr_key, "Module", path);
                }
            } else {
                rt.println("  Surrogate DLL  : registered (module not loaded in current environment)");
            }
            return 0;
        }
    }

    rt.println("  InprocServer32 : not registered in HKCR\\CLSID");
    return 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var process_id: ?[]const u8 = null;
    var show_status = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.startsWithIgnoreCase(arg, "/Processid:") or rt.startsWithIgnoreCase(arg, "-Processid:")) {
            process_id = arg["/Processid:".len..];
        } else if (rt.eqlIgnoreCase(arg, "/Processid") or rt.eqlIgnoreCase(arg, "-Processid")) {
            process_id = args.next() orelse {
                rt.eprintln("dllhost.exe: /Processid requires a CLSID value.");
                rt.ExitProcess(1);
            };
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            show_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "/once")) {
            // Single-pass exit mode.
        } else {
            rt.eprint("dllhost.exe: unrecognized argument: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    if (process_id) |clsid| {
        rt.ExitProcess(loadSurrogate(clsid));
    }

    if (show_status) {
        rt.println("COM+ Surrogate Host (dllhost.exe)");
        rt.print("  State    : READY\r\n  Host PID : ");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println("");
        rt.ExitProcess(0);
    }

    rt.println("COM+ Surrogate Host (dllhost.exe) ready. Specify /Processid:{CLSID} to host a component.");
    rt.ExitProcess(0);
}
