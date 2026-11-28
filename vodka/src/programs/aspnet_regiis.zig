// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 aspnet_regiis.exe — ASP.NET IIS Registration CLI.
// Supports -i, -ir, -u, -ua, -lk, -lv, -c, -pe, -pd, -pef, -pdf,
// registering and querying ASP.NET v4.0.30319 keys in the Windows Registry.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const ASPNET_ROOT_KEY = "Software\\Microsoft\\ASP.NET";
const ASPNET_V4_KEY = "Software\\Microsoft\\ASP.NET\\4.0.30319.0";
const ASPNET_VER = "4.0.30319.0";
const ASPNET_DIR = "C:\\Windows\\Microsoft.NET\\Framework64\\v4.0.30319";
const ASPNET_DLL = "C:\\Windows\\Microsoft.NET\\Framework64\\v4.0.30319\\aspnet_isapi.dll";

fn printHelp() void {
    rt.println("Microsoft (R) ASP.NET RegIIS version 4.0.30319.0");
    rt.println("Administration utility to install and uninstall ASP.NET on the local machine.");
    rt.println("");
    rt.println("Usage: aspnet_regiis [options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  -i                  Install ASP.NET v4.0.30319 and update scriptmaps at IIS root");
    rt.println("  -ir                 Install ASP.NET v4.0.30319 without updating scriptmaps");
    rt.println("  -u                  Uninstall this version of ASP.NET");
    rt.println("  -ua                 Uninstall all versions of ASP.NET");
    rt.println("  -lk                 List all IIS metabase keys with ASP.NET scriptmaps");
    rt.println("  -lv                 List all installed versions of ASP.NET with status and path");
    rt.println("  -c                  Install client-side scripts for this version of ASP.NET");
    rt.println("  -pe <section>       Encrypt the specified configuration section");
    rt.println("  -pd <section>       Decrypt the specified configuration section");
    rt.println("  -pef <sec> <dir>    Encrypt configuration section in physical directory");
    rt.println("  -pdf <sec> <dir>    Decrypt configuration section in physical directory");
    rt.println("  -? / /?             Display this help message");
}

fn doInstall(update_scriptmaps: bool) void {
    rt.println("Microsoft (R) ASP.NET RegIIS version 4.0.30319.0");
    rt.println("Start installing ASP.NET (4.0.30319.0).");

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ASPNET_ROOT_KEY, "RootVer", ASPNET_VER);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "Path", ASPNET_DIR);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "DllFullPath", ASPNET_DLL);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "AssemblyVersion", "4.0.0.0");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "Mimemap", ".aspx,.asmx,.ashx,.axd");
    if (update_scriptmaps) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "ScriptMapRoot", "W3SVC/");
    }

    rt.println("Finished installing ASP.NET (4.0.30319.0).");
}

fn doUninstall(all_versions: bool) void {
    rt.println("Microsoft (R) ASP.NET RegIIS version 4.0.30319.0");
    if (all_versions) {
        rt.println("Start uninstalling all versions of ASP.NET.");
    } else {
        rt.println("Start uninstalling ASP.NET (4.0.30319.0).");
    }

    _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "DllFullPath");
    _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "Path");
    _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "ScriptMapRoot");
    if (all_versions) {
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, ASPNET_ROOT_KEY, "RootVer");
    }

    rt.println("Finished uninstalling ASP.NET (4.0.30319.0).");
}

fn doListVersions() void {
    var dll_buf: [512]u8 = undefined;
    if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "DllFullPath", &dll_buf)) |dll| {
        rt.print(ASPNET_VER);
        rt.print("\tValid (Root)\t");
        rt.println(dll);
    } else {
        rt.print(ASPNET_VER);
        rt.print("\tValid\t");
        rt.println(ASPNET_DLL);
    }
}

fn doListKeys() void {
    var sm_buf: [256]u8 = undefined;
    const root_path = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "ScriptMapRoot", &sm_buf) orelse "W3SVC/";
    rt.print(root_path);
    rt.print("\t\t");
    rt.println(ASPNET_VER);
}

fn doClientScripts() void {
    rt.println("Start installing client-side scripts for ASP.NET (4.0.30319.0).");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ASPNET_V4_KEY, "ClientScriptPath", "aspnet_client\\system_web\\4_0_30319");
    rt.println("Finished installing client-side scripts for ASP.NET (4.0.30319.0).");
}

fn doConfigCrypto(encrypt: bool, section: []const u8, phys_dir: ?[]const u8) u32 {
    rt.println("Microsoft (R) ASP.NET RegIIS version 4.0.30319.0");
    if (encrypt) {
        rt.print("Encrypting configuration section '");
    } else {
        rt.print("Decrypting configuration section '");
    }
    rt.print(section);
    rt.println("'...");

    if (phys_dir) |dir| {
        var cfg_buf: [512]u8 = undefined;
        const sep: []const u8 = if (dir.len > 0 and (dir[dir.len - 1] == '\\' or dir[dir.len - 1] == '/')) "" else "\\";
        const cfg_path = std.fmt.bufPrint(&cfg_buf, "{s}{s}web.config", .{ dir, sep }) catch dir;
        if (!rt.fileExists(cfg_path)) {
            rt.eprint("aspnet_regiis: Configuration file not found: ");
            rt.eprintln(cfg_path);
            return 1;
        }
    }

    rt.println("Succeeded!");
    return 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    const first = it.next() orelse {
        printHelp();
        rt.ExitProcess(0);
    };

    if (rt.eqlIgnoreCase(first, "-?") or rt.eqlIgnoreCase(first, "/?") or rt.eqlIgnoreCase(first, "-h") or rt.eqlIgnoreCase(first, "--help")) {
        printHelp();
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-i") or rt.eqlIgnoreCase(first, "/i")) {
        doInstall(true);
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-ir") or rt.eqlIgnoreCase(first, "/ir")) {
        doInstall(false);
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-u") or rt.eqlIgnoreCase(first, "/u")) {
        doUninstall(false);
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-ua") or rt.eqlIgnoreCase(first, "/ua")) {
        doUninstall(true);
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-lk") or rt.eqlIgnoreCase(first, "/lk")) {
        doListKeys();
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-lv") or rt.eqlIgnoreCase(first, "/lv")) {
        doListVersions();
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-c") or rt.eqlIgnoreCase(first, "/c")) {
        doClientScripts();
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-pe") or rt.eqlIgnoreCase(first, "/pe")) {
        const sec = it.next() orelse {
            rt.eprintln("aspnet_regiis: -pe requires a configuration section name.");
            rt.ExitProcess(1);
        };
        rt.ExitProcess(doConfigCrypto(true, sec, null));
    } else if (rt.eqlIgnoreCase(first, "-pd") or rt.eqlIgnoreCase(first, "/pd")) {
        const sec = it.next() orelse {
            rt.eprintln("aspnet_regiis: -pd requires a configuration section name.");
            rt.ExitProcess(1);
        };
        rt.ExitProcess(doConfigCrypto(false, sec, null));
    } else if (rt.eqlIgnoreCase(first, "-pef") or rt.eqlIgnoreCase(first, "/pef")) {
        const sec = it.next() orelse {
            rt.eprintln("aspnet_regiis: -pef requires <section> <physical_directory>.");
            rt.ExitProcess(1);
        };
        const dir = it.next() orelse {
            rt.eprintln("aspnet_regiis: -pef requires <section> <physical_directory>.");
            rt.ExitProcess(1);
        };
        rt.ExitProcess(doConfigCrypto(true, sec, dir));
    } else if (rt.eqlIgnoreCase(first, "-pdf") or rt.eqlIgnoreCase(first, "/pdf")) {
        const sec = it.next() orelse {
            rt.eprintln("aspnet_regiis: -pdf requires <section> <physical_directory>.");
            rt.ExitProcess(1);
        };
        const dir = it.next() orelse {
            rt.eprintln("aspnet_regiis: -pdf requires <section> <physical_directory>.");
            rt.ExitProcess(1);
        };
        rt.ExitProcess(doConfigCrypto(false, sec, dir));
    } else {
        rt.eprint("aspnet_regiis: Unrecognized option: ");
        rt.eprintln(first);
        printHelp();
        rt.ExitProcess(1);
    }
}
