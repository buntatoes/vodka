// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 servicemodelreg.exe — WCF ServiceModel
// Registration Tool. Supports -i, -ir, -r, -u, -ua, -l, -vi, registering and
// querying WCF v4.0 ServiceModel keys in the Windows Registry.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const SM_V4_KEY = "Software\\Microsoft\\ServiceModel\\4.0.0.0";
const SM_VI_KEY = "Software\\Microsoft\\ServiceModel\\VersionIndependent";
const SM_SVC_KEY = "SYSTEM\\CurrentControlSet\\Services\\ServiceModelService 4.0.0.0";
const SM_VERSION = "4.0.0.0";
const SM_INSTALL_DIR = "C:\\Windows\\Microsoft.NET\\Framework64\\v4.0.30319";

fn printHelp() void {
    rt.println("Microsoft (R) Windows Communication Foundation Registration Tool (servicemodelreg.exe)");
    rt.println("Usage: servicemodelreg [options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  -i    Install WCF ServiceModel v4.0 and update scriptmaps at IIS root");
    rt.println("  -ir   Install WCF ServiceModel v4.0 without updating scriptmaps");
    rt.println("  -r    Reinstall WCF ServiceModel v4.0 and update scriptmaps recursively");
    rt.println("  -u    Uninstall this version of WCF ServiceModel");
    rt.println("  -ua   Uninstall all versions of WCF ServiceModel");
    rt.println("  -l    List registered WCF ServiceModel components and status");
    rt.println("  -vi   Install/verify version-independent WCF ServiceModel components");
    rt.println("  -?    Display this help message");
}

fn registerV4(update_scriptmaps: bool, recursive: bool) void {
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "Version", SM_VERSION);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "InstallStatus", "Installed");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "InstallPath", SM_INSTALL_DIR);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "HttpHandler", "System.ServiceModel.Activation.HttpHandler");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "HttpModule", "System.ServiceModel.Activation.HttpModule");
    if (update_scriptmaps) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "ScriptMaps", ".svc,.xoml,.rules");
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "ScriptMapScope", if (recursive) "Recursive" else "Root");
    }
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_SVC_KEY, "DisplayName", "ServiceModelService 4.0.0.0");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_SVC_KEY, "ImagePath", SM_INSTALL_DIR);
}

fn registerVersionIndependent() void {
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_VI_KEY, "ActiveVersion", SM_VERSION);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_VI_KEY, "NonHttpActivation", "Installed");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SM_VI_KEY, "HttpActivation", "Installed");
}

fn doInstall(update_scriptmaps: bool, recursive: bool) void {
    rt.println("Microsoft (R) WCF ServiceModel Registration Tool 4.0.0.0");
    if (recursive) {
        rt.println("Reinstalling WCF ServiceModel (4.0.0.0) and updating scriptmaps recursively...");
    } else if (update_scriptmaps) {
        rt.println("Installing WCF ServiceModel (4.0.0.0) and updating scriptmaps...");
    } else {
        rt.println("Installing WCF ServiceModel (4.0.0.0)...");
    }
    registerV4(update_scriptmaps, recursive);
    registerVersionIndependent();
    rt.println("[Info] Installed Machine.config sections for WCF 4.0.0.0.");
    if (update_scriptmaps) {
        rt.println("[Info] Registered .svc, .xoml, and .rules scriptmaps.");
    }
    rt.println("Finished installing WCF ServiceModel (4.0.0.0).");
}

fn doUninstall(all_versions: bool) void {
    rt.println("Microsoft (R) WCF ServiceModel Registration Tool 4.0.0.0");
    rt.println(if (all_versions) "Uninstalling all versions of WCF ServiceModel..." else "Uninstalling WCF ServiceModel (4.0.0.0)...");
    _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "InstallStatus");
    _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "ScriptMaps");
    _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "HttpHandler");
    _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "HttpModule");
    if (all_versions) {
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, SM_VI_KEY, "ActiveVersion");
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, SM_VI_KEY, "HttpActivation");
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, SM_VI_KEY, "NonHttpActivation");
    }
    rt.println("Finished uninstalling WCF ServiceModel (4.0.0.0).");
}

fn doList() void {
    var st_buf: [64]u8 = undefined;
    var sm_buf: [128]u8 = undefined;
    var vi_buf: [64]u8 = undefined;

    const status = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "InstallStatus", &st_buf) orelse "Not Registered";
    const smaps = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, SM_V4_KEY, "ScriptMaps", &sm_buf) orelse "(none)";
    const vi_ver = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, SM_VI_KEY, "ActiveVersion", &vi_buf) orelse "(none)";

    rt.println("WCF ServiceModel Registered Components:");
    rt.print("  ServiceModel 4.0.0.0        : ");
    rt.println(status);
    rt.print("  Install Path                : ");
    rt.println(SM_INSTALL_DIR);
    rt.print("  ScriptMaps                  : ");
    rt.println(smaps);
    rt.print("  Version-Independent Active  : ");
    rt.println(vi_ver);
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
        doInstall(true, false);
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-ir") or rt.eqlIgnoreCase(first, "/ir")) {
        doInstall(false, false);
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-r") or rt.eqlIgnoreCase(first, "/r")) {
        doInstall(true, true);
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-u") or rt.eqlIgnoreCase(first, "/u")) {
        doUninstall(false);
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-ua") or rt.eqlIgnoreCase(first, "/ua")) {
        doUninstall(true);
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-l") or rt.eqlIgnoreCase(first, "/l")) {
        doList();
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(first, "-vi") or rt.eqlIgnoreCase(first, "/vi")) {
        registerVersionIndependent();
        rt.println("Installed version-independent WCF ServiceModel components (4.0.0.0).");
        rt.ExitProcess(0);
    } else {
        rt.eprint("servicemodelreg: Unrecognized option: ");
        rt.eprintln(first);
        printHelp();
        rt.ExitProcess(1);
    }
}
