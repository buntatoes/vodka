// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkacfg.exe — From-scratch Vodka Prefix Configurator.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const NT_VER_KEY = "Software\\Microsoft\\Windows NT\\CurrentVersion";
const VODKA_CFG_KEY = "Software\\Vodka\\Config";
const DESKTOP_KEY = "Control Panel\\Desktop";

fn printUsage() void {
    rt.println("Vodka Prefix Configurator (vodkacfg)");
    rt.println("Usage: vodkacfg.exe [options]");
    rt.println("  --version                         Show configurator and active Windows version");
    rt.println("  --show                            Display live Registry configuration");
    rt.println("  --set-winver <win11|win10|win81|win7>  Configure reported Windows version");
    rt.println("  --set-dpi <dpi>                   Configure display DPI (72-480)");
    rt.println("  --drives                          List active mapped drive letters");
    rt.println("  --audio                           Display audio subsystem configuration");
    rt.println("  --graphics                        Display graphics subsystem configuration");
}

fn showConfig() void {
    var b1: [128]u8 = @splat(0);
    var b2: [64]u8 = @splat(0);
    var b3: [64]u8 = @splat(0);
    var b4: [64]u8 = @splat(0);
    var b5: [64]u8 = @splat(0);
    var b6: [64]u8 = @splat(0);

    const product = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "ProductName", &b1) orelse "Windows 10 Pro";
    const cur_ver = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "CurrentVersion", &b2) orelse "6.3";
    const build = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "CurrentBuildNumber", &b3) orelse "19045";
    const profile = rt.regQueryString(rt.HKEY_CURRENT_USER, VODKA_CFG_KEY, "WindowsVersion", &b4) orelse "win10";
    const dpi = rt.regQueryString(rt.HKEY_CURRENT_USER, VODKA_CFG_KEY, "DPI", &b5) orelse "96";
    const audio = rt.regQueryString(rt.HKEY_CURRENT_USER, VODKA_CFG_KEY, "AudioDriver", &b6) orelse "auto";

    rt.println("=== Vodka Prefix Configuration ===");
    rt.print("Product Name:    ");
    rt.println(product);
    rt.print("CurrentVersion:  ");
    rt.println(cur_ver);
    rt.print("Build Number:    ");
    rt.println(build);
    rt.print("Vodka Profile:   ");
    rt.println(profile);
    rt.print("Display DPI:     ");
    rt.println(dpi);
    rt.print("Audio Backend:   ");
    rt.println(audio);
}

fn setWinVer(ver: []const u8) bool {
    var product: []const u8 = undefined;
    var cur_ver: []const u8 = undefined;
    var build: []const u8 = undefined;
    var major: []const u8 = undefined;
    var minor: []const u8 = undefined;
    var csd: []const u8 = "";

    if (rt.eqlIgnoreCase(ver, "win11")) {
        product = "Windows 11 Pro";
        cur_ver = "6.3";
        build = "22631";
        major = "10";
        minor = "0";
    } else if (rt.eqlIgnoreCase(ver, "win10")) {
        product = "Windows 10 Pro";
        cur_ver = "6.3";
        build = "19045";
        major = "10";
        minor = "0";
    } else if (rt.eqlIgnoreCase(ver, "win81")) {
        product = "Windows 8.1 Pro";
        cur_ver = "6.3";
        build = "9600";
        major = "6";
        minor = "3";
    } else if (rt.eqlIgnoreCase(ver, "win7")) {
        product = "Windows 7 Professional";
        cur_ver = "6.1";
        build = "7601";
        major = "6";
        minor = "1";
        csd = "Service Pack 1";
    } else {
        rt.eprint("vodkacfg: unsupported Windows version profile: ");
        rt.eprintln(ver);
        rt.eprintln("Valid profiles: win11, win10, win81, win7");
        return false;
    }

    const ok1 = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "ProductName", product);
    const ok2 = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "CurrentVersion", cur_ver);
    const ok3 = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "CurrentBuild", build);
    const ok4 = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "CurrentBuildNumber", build);
    const ok5 = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "CurrentMajorVersionNumber", major);
    const ok6 = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "CurrentMinorVersionNumber", minor);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "CSDVersion", csd);
    const ok7 = rt.regSetString(rt.HKEY_CURRENT_USER, VODKA_CFG_KEY, "WindowsVersion", ver);

    rt.print("Configured Windows version: ");
    rt.print(product);
    rt.print(" (Build ");
    rt.print(build);
    rt.print(") [registry=");
    rt.print(if (ok1 and ok2 and ok3 and ok4 and ok5 and ok6 and ok7) "saved" else "partial");
    rt.println("]");
    return true;
}

fn setDpi(dpi_str: []const u8) bool {
    const dpi_val = rt.parseU64(dpi_str) orelse {
        rt.eprintln("vodkacfg: invalid DPI number");
        return false;
    };
    if (dpi_val < 72 or dpi_val > 480) {
        rt.eprintln("vodkacfg: DPI must be between 72 and 480");
        return false;
    }
    var fmt_buf: [16]u8 = undefined;
    const norm = std.fmt.bufPrint(&fmt_buf, "{d}", .{dpi_val}) catch return false;
    const ok1 = rt.regSetString(rt.HKEY_CURRENT_USER, VODKA_CFG_KEY, "DPI", norm);
    const ok2 = rt.regSetString(rt.HKEY_CURRENT_USER, DESKTOP_KEY, "LogPixels", norm);
    rt.print("Configured display DPI: ");
    rt.print(norm);
    rt.print(" [registry=");
    rt.print(if (ok1 and ok2) "saved" else "partial");
    rt.println("]");
    return true;
}

fn showDrives() void {
    rt.println("=== Active Drives ===");
    var found: usize = 0;
    var letter: u8 = 'A';
    while (letter <= 'Z') : (letter += 1) {
        var path = [4:0]u8{ letter, ':', '\\', 0 };
        const attrs = rt.GetFileAttributesA(&path);
        if (attrs != rt.INVALID_FILE_ATTRIBUTES) {
            rt.print("  ");
            rt.print(path[0..3]);
            rt.println("  [ready]");
            found += 1;
        }
    }
    if (found == 0) rt.println("  (no mapped drives detected)");
}

fn showAudio() void {
    var b1: [64]u8 = @splat(0);
    const drv = rt.regQueryString(rt.HKEY_CURRENT_USER, VODKA_CFG_KEY, "AudioDriver", &b1) orelse "auto (PipeWire/WASAPI)";
    rt.println("=== Audio Configuration ===");
    rt.print("Driver:   ");
    rt.println(drv);
    const mm = rt.LoadLibraryA("winmm.dll");
    rt.print("winmm:    ");
    rt.println(if (mm != 0) "available" else "not loaded");
}

fn showGraphics() void {
    var b1: [64]u8 = @splat(0);
    var b2: [64]u8 = @splat(0);
    const renderer = rt.regQueryString(rt.HKEY_CURRENT_USER, VODKA_CFG_KEY, "Renderer", &b1) orelse "vulkan";
    const dpi = rt.regQueryString(rt.HKEY_CURRENT_USER, VODKA_CFG_KEY, "DPI", &b2) orelse "96";
    const dxgi = rt.LoadLibraryA("dxgi.dll");
    const d3d11 = rt.LoadLibraryA("d3d11.dll");
    rt.println("=== Graphics Configuration ===");
    rt.print("Renderer: ");
    rt.println(renderer);
    rt.print("DPI:      ");
    rt.println(dpi);
    rt.print("DXGI:     ");
    rt.println(if (dxgi != 0) "available" else "unavailable");
    rt.print("D3D11:    ");
    rt.println(if (d3d11 != 0) "available" else "unavailable");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var handled_action = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--version") or rt.eqlIgnoreCase(arg, "-v")) {
            handled_action = true;
            var b1: [128]u8 = @splat(0);
            const prod = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, NT_VER_KEY, "ProductName", &b1) orelse "Windows 10 Pro";
            rt.print("vodkacfg 1.0 — Active Windows Profile: ");
            rt.println(prod);
        } else if (rt.eqlIgnoreCase(arg, "--show")) {
            handled_action = true;
            showConfig();
        } else if (rt.eqlIgnoreCase(arg, "--set-winver")) {
            handled_action = true;
            const val = args.next() orelse {
                rt.eprintln("vodkacfg: --set-winver requires <win11|win10|win81|win7>");
                rt.ExitProcess(1);
            };
            if (!setWinVer(val)) rt.ExitProcess(1);
        } else if (rt.eqlIgnoreCase(arg, "--set-dpi")) {
            handled_action = true;
            const val = args.next() orelse {
                rt.eprintln("vodkacfg: --set-dpi requires a DPI value");
                rt.ExitProcess(1);
            };
            if (!setDpi(val)) rt.ExitProcess(1);
        } else if (rt.eqlIgnoreCase(arg, "--drives")) {
            handled_action = true;
            showDrives();
        } else if (rt.eqlIgnoreCase(arg, "--audio")) {
            handled_action = true;
            showAudio();
        } else if (rt.eqlIgnoreCase(arg, "--graphics")) {
            handled_action = true;
            showGraphics();
        } else {
            rt.eprint("vodkacfg: unknown option: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    if (!handled_action) {
        showConfig();
        _ = rt.presentGuiWindow("Vodka Configuration", 640, 480);
    }

    rt.ExitProcess(0);
}
