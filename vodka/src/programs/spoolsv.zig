// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 Print Spooler Service (spoolsv.exe).
// Initializes HKLM\SYSTEM\CurrentControlSet\Services\Spooler and registers
// default Vodka virtual XPS/PDF printers in the Registry.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const svc_key = "SYSTEM\\CurrentControlSet\\Services\\Spooler";
const printers_root = "SYSTEM\\CurrentControlSet\\Control\\Print\\Printers";
const win_cur_key = "Software\\Microsoft\\Windows NT\\CurrentVersion\\Windows";

const VirtualPrinter = struct {
    name: []const u8,
    driver: []const u8,
    port: []const u8,
    processor: []const u8,
    location: []const u8,
};

const default_printers = [_]VirtualPrinter{
    .{
        .name = "Vodka Print to PDF",
        .driver = "Vodka PDF Virtual Driver",
        .port = "PORTPROMPT:",
        .processor = "winprint",
        .location = "Local Virtual PDF Output",
    },
    .{
        .name = "Vodka XPS Document Writer",
        .driver = "Vodka XPS Virtual Driver",
        .port = "PORTPROMPT:",
        .processor = "winprint",
        .location = "Local Virtual XPS Output",
    },
};

const RegOpenKeyExAFn = *const fn (usize, [*:0]const u8, u32, u32, *usize) callconv(.winapi) i32;
const RegEnumKeyExAFn = *const fn (usize, u32, [*]u8, *u32, ?*u32, ?[*]u8, ?*u32, ?*anyopaque) callconv(.winapi) i32;
const RegCloseKeyFn = *const fn (usize) callconv(.winapi) i32;

fn printUsage() void {
    rt.println("Vodka Print Spooler Service (spoolsv.exe)");
    rt.println("Usage: spoolsv.exe [options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --status         Display Print Spooler service status");
    rt.println("  --list-printers  List installed local and virtual printers");
    rt.println("  --once           Initialize spooler and virtual printers once and exit");
    rt.println("  /?, --help       Show this help message");
}

fn initSpooler() void {
    var pid_buf: [32]u8 = undefined;
    const pid_str = std.fmt.bufPrint(&pid_buf, "{d}", .{rt.GetCurrentProcessId()}) catch "0";

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "DisplayName", "Print Spooler");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "ImagePath", "C:\\Windows\\System32\\spoolsv.exe");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "Start", "AUTO_START");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", "RUNNING");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "HostPid", pid_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "SpoolDirectory", "C:\\Windows\\System32\\spool\\PRINTERS");

    for (default_printers) |p| {
        var key_buf: [256]u8 = undefined;
        const pkey = std.fmt.bufPrint(&key_buf, "{s}\\{s}", .{ printers_root, p.name }) catch continue;
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "Name", p.name);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "Printer Driver", p.driver);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "Port", p.port);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "Print Processor", p.processor);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "Location", p.location);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "Status", "Ready");
    }

    var cur_dev: [256]u8 = undefined;
    if (rt.regQueryString(rt.HKEY_CURRENT_USER, win_cur_key, "Device", &cur_dev) == null) {
        _ = rt.regSetString(rt.HKEY_CURRENT_USER, win_cur_key, "Device", "Vodka Print to PDF,winspool,PORTPROMPT:");
    }
}

fn isDefaultPrinter(name: []const u8) bool {
    for (default_printers) |p| {
        if (rt.eqlIgnoreCase(p.name, name)) return true;
    }
    return false;
}

fn printPrinterLine(name: []const u8, driver: []const u8, port: []const u8, status: []const u8) void {
    rt.print("  * ");
    rt.println(name);
    rt.print("      Driver : ");
    rt.println(driver);
    rt.print("      Port   : ");
    rt.print(port);
    rt.print("  |  Status: ");
    rt.println(status);
}

fn listPrinters() void {
    rt.println("Installed Printers:");
    var count: usize = 0;

    for (default_printers) |p| {
        var key_buf: [256]u8 = undefined;
        const pkey = std.fmt.bufPrint(&key_buf, "{s}\\{s}", .{ printers_root, p.name }) catch continue;
        var st_buf: [64]u8 = undefined;
        const status = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, pkey, "Status", &st_buf) orelse "Ready";
        printPrinterLine(p.name, p.driver, p.port, status);
        count += 1;
    }

    const adv = rt.LoadLibraryA("advapi32.dll");
    if (adv != 0) {
        const pOpen = rt.GetProcAddress(adv, "RegOpenKeyExA");
        const pEnum = rt.GetProcAddress(adv, "RegEnumKeyExA");
        const pClose = rt.GetProcAddress(adv, "RegCloseKey");
        if (pOpen != null and pEnum != null and pClose != null) {
            const regOpen: RegOpenKeyExAFn = @ptrCast(@alignCast(pOpen.?));
            const regEnum: RegEnumKeyExAFn = @ptrCast(@alignCast(pEnum.?));
            const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose.?));
            var hroot: usize = 0;
            if (regOpen(rt.HKEY_LOCAL_MACHINE, printers_root, 0, rt.KEY_READ, &hroot) == 0) {
                defer _ = regClose(hroot);
                var idx: u32 = 0;
                while (idx < 64) : (idx += 1) {
                    var nbuf: [128]u8 = @splat(0);
                    var nlen: u32 = nbuf.len - 1;
                    if (regEnum(hroot, idx, &nbuf, &nlen, null, null, null, null) != 0) break;
                    const pname = nbuf[0..nlen];
                    if (pname.len == 0 or isDefaultPrinter(pname)) continue;
                    var key_buf: [256]u8 = undefined;
                    const pkey = std.fmt.bufPrint(&key_buf, "{s}\\{s}", .{ printers_root, pname }) catch continue;
                    var drv_buf: [128]u8 = undefined;
                    var port_buf: [64]u8 = undefined;
                    var st_buf: [64]u8 = undefined;
                    const drv = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, pkey, "Printer Driver", &drv_buf) orelse "Generic";
                    const port = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, pkey, "Port", &port_buf) orelse "LPT1:";
                    const status = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, pkey, "Status", &st_buf) orelse "Ready";
                    printPrinterLine(pname, drv, port, status);
                    count += 1;
                }
            }
        }
    }

    rt.print("\r\nTotal printers: ");
    rt.printU64(count);
    rt.println("");
}

fn showStatus() void {
    var st_buf: [64]u8 = undefined;
    var dir_buf: [256]u8 = undefined;
    var dev_buf: [256]u8 = undefined;
    const state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", &st_buf) orelse "RUNNING";
    const spool_dir = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, svc_key, "SpoolDirectory", &dir_buf) orelse "C:\\Windows\\System32\\spool\\PRINTERS";
    const def_dev = rt.regQueryString(rt.HKEY_CURRENT_USER, win_cur_key, "Device", &dev_buf) orelse "Vodka Print to PDF,winspool,PORTPROMPT:";

    rt.println("Print Spooler Service (spoolsv.exe)");
    rt.print("  State           : ");
    rt.println(state);
    rt.print("  Host PID        : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");
    rt.print("  Spool Directory : ");
    rt.println(spool_dir);
    rt.print("  Default Printer : ");
    rt.println(def_dev);
    rt.print("  Virtual Queues  : ");
    rt.printU64(default_printers.len);
    rt.println(" registered");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var mode_status = false;
    var mode_list = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            mode_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--list-printers") or rt.eqlIgnoreCase(arg, "/list-printers")) {
            mode_list = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "/once")) {
            // Single-pass initialization mode.
        } else {
            rt.eprint("spoolsv.exe: unrecognized option: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    initSpooler();
    if (mode_list) {
        listPrinters();
    } else if (mode_status) {
        showStatus();
    } else {
        rt.print("Print Spooler initialized (");
        rt.printU64(default_printers.len);
        rt.print(" virtual printers registered, PID ");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println(").");
    }
    rt.ExitProcess(0);
}
