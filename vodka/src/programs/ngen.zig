// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 ngen.exe — .NET Native Image Generator CLI.
// Supports install <asm>, uninstall <asm>, update, display [asm],
// executeQueuedItems / eqi, and queue <status|pause|continue>, with optional
// PE assembly verification and NativeImages Registry tracking.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const NGEN_ROOT_KEY = "Software\\Microsoft\\NET Framework Setup\\NDP\\v4\\Full\\NGen";
const NGEN_IMAGES_KEY = "Software\\Microsoft\\NET Framework Setup\\NDP\\v4\\Full\\NGen\\Images";

const RegOpenKeyExAFn = *const fn (usize, [*:0]const u8, u32, u32, *usize) callconv(.winapi) i32;
const RegEnumValueAFn = *const fn (usize, u32, [*]u8, *u32, ?*u32, ?*u32, ?[*]u8, ?*u32) callconv(.winapi) i32;
const RegCloseKeyFn = *const fn (usize) callconv(.winapi) i32;

var g_pe_buf: [4096]u8 = undefined;

fn printBanner(nologo: bool, silent: bool) void {
    if (nologo or silent) return;
    rt.println("Microsoft (R) CLR Native Image Generator - Version 4.8.4084.0");
    rt.println("All rights reserved.");
    rt.println("");
}

fn printHelp() void {
    rt.println("Microsoft (R) CLR Native Image Generator (ngen.exe)");
    rt.println("Usage: ngen <action> [arguments] [options]");
    rt.println("");
    rt.println("Actions:");
    rt.println("  install <assembly>      Generate and install native image for assembly");
    rt.println("  uninstall <assembly>    Remove native image for assembly");
    rt.println("  update                  Update all out-of-date native images");
    rt.println("  display [assembly]      Display installed native images");
    rt.println("  executeQueuedItems      Execute all queued compilation jobs (alias: eqi)");
    rt.println("  queue <pause|continue|status>  Control or query NGen service queue");
    rt.println("");
    rt.println("Options:");
    rt.println("  /nologo                 Suppress banner");
    rt.println("  /silent                 Suppress status output");
    rt.println("  /verbose                Verbose output");
    rt.println("  /queue[:1|2|3]          Queue compilation instead of running synchronously");
    rt.println("  /? / -h                 Display this help message");
}

fn baseName(path: []const u8) []const u8 {
    var start: usize = 0;
    for (path, 0..) |ch, idx| {
        if (ch == '\\' or ch == '/') start = idx + 1;
    }
    return path[start..];
}

fn looksLikeFilePath(s: []const u8) bool {
    for (s) |ch| {
        if (ch == '\\' or ch == '/' or ch == ':') return true;
    }
    return rt.containsIgnoreCase(s, ".dll") or rt.containsIgnoreCase(s, ".exe");
}

fn verifyPeIfPresent(path: []const u8) enum { valid_pe, not_pe, not_on_disk } {
    const data = rt.readFileInto(path, &g_pe_buf) orelse return .not_on_disk;
    if (data.len < 64 or data[0] != 'M' or data[1] != 'Z') return .not_pe;
    const pe_off = std.mem.readInt(u32, data[0x3C..0x40], .little);
    if (pe_off + 24 > data.len) return .not_pe;
    if (!std.mem.eql(u8, data[pe_off .. pe_off + 4], "PE\x00\x00")) return .not_pe;
    return .valid_pe;
}

fn doDisplay(filter: ?[]const u8, silent: bool) void {
    if (silent) return;
    rt.println("Roots:");
    const adv = rt.LoadLibraryA("advapi32.dll");
    var listed: u32 = 0;
    if (adv != 0) {
        const pOpen = rt.GetProcAddress(adv, "RegOpenKeyExA");
        const pEnum = rt.GetProcAddress(adv, "RegEnumValueA");
        const pClose = rt.GetProcAddress(adv, "RegCloseKey");
        if (pOpen != null and pEnum != null and pClose != null) {
            const regOpen: RegOpenKeyExAFn = @ptrCast(@alignCast(pOpen.?));
            const regEnum: RegEnumValueAFn = @ptrCast(@alignCast(pEnum.?));
            const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose.?));

            var sk_z: [256]u8 = @splat(0);
            var hkey: usize = 0;
            if (regOpen(rt.HKEY_LOCAL_MACHINE, rt.copyZ(&sk_z, NGEN_IMAGES_KEY), 0, rt.KEY_READ, &hkey) == 0) {
                defer _ = regClose(hkey);
                var idx: u32 = 0;
                while (idx < 512) : (idx += 1) {
                    var nm_buf: [256]u8 = @splat(0);
                    var nm_len: u32 = @intCast(nm_buf.len);
                    var val_buf: [512]u8 = @splat(0);
                    var val_len: u32 = @intCast(val_buf.len);
                    var rtype: u32 = 0;
                    if (regEnum(hkey, idx, &nm_buf, &nm_len, null, &rtype, &val_buf, &val_len) != 0) break;
                    const nm = nm_buf[0..@min(@as(usize, nm_len), nm_buf.len)];
                    var vl: usize = @min(@as(usize, val_len), val_buf.len);
                    while (vl > 0 and val_buf[vl - 1] == 0) vl -= 1;
                    const val = val_buf[0..vl];

                    if (filter) |f| {
                        if (!rt.containsIgnoreCase(nm, f) and !rt.containsIgnoreCase(val, f)) continue;
                    }
                    rt.print("  ");
                    rt.print(nm);
                    rt.print(" -> ");
                    rt.println(val);
                    listed += 1;
                }
            }
        }
    }
    if (listed == 0) {
        rt.println("  mscorlib, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089");
    }
    rt.println("");
    rt.println("Native Images:");
    rt.println("  mscorlib, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var nologo = false;
    var silent = false;
    var verbose = false;
    var queued = false;
    var pos_args: [16][]const u8 = undefined;
    var pos_count: usize = 0;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printHelp();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/nologo") or rt.eqlIgnoreCase(arg, "-nologo")) {
            nologo = true;
        } else if (rt.eqlIgnoreCase(arg, "/silent") or rt.eqlIgnoreCase(arg, "-silent")) {
            silent = true;
        } else if (rt.eqlIgnoreCase(arg, "/verbose") or rt.eqlIgnoreCase(arg, "-verbose")) {
            verbose = true;
        } else if (rt.startsWithIgnoreCase(arg, "/queue") or rt.startsWithIgnoreCase(arg, "-queue")) {
            queued = true;
        } else if (arg.len > 0 and (arg[0] == '/' or arg[0] == '-')) {
            // Accept optional switches like /NoDependencies, /Debug, /Profile, /ExeConfig:..., /AppBase:...
        } else if (pos_count < pos_args.len) {
            pos_args[pos_count] = arg;
            pos_count += 1;
        }
    }

    if (pos_count == 0) {
        printHelp();
        rt.ExitProcess(0);
    }

    printBanner(nologo, silent);
    const cmd = pos_args[0];

    if (rt.eqlIgnoreCase(cmd, "install")) {
        if (pos_count < 2) {
            rt.eprintln("ngen: install requires an assembly path or display name.");
            rt.ExitProcess(1);
        }
        const asm_arg = pos_args[1];
        if (looksLikeFilePath(asm_arg)) {
            switch (verifyPeIfPresent(asm_arg)) {
                .not_pe => {
                    rt.eprint("ngen: File is not a valid PE assembly: ");
                    rt.eprintln(asm_arg);
                    rt.ExitProcess(1);
                },
                .valid_pe => {
                    if (verbose and !silent) {
                        rt.print("Verified PE header for ");
                        rt.println(asm_arg);
                    }
                },
                .not_on_disk => {},
            }
        }
        const key_name = baseName(asm_arg);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NGEN_IMAGES_KEY, key_name, asm_arg);
        if (queued) {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NGEN_ROOT_KEY, "PendingQueueCount", "1");
            if (!silent) {
                rt.print("Queued compilation of assembly ");
                rt.println(asm_arg);
            }
        } else {
            if (!silent) {
                rt.print("Installing assembly ");
                rt.println(asm_arg);
                rt.print("    Compiling assembly ");
                rt.print(asm_arg);
                rt.println(" (CLR v4.0.30319) ...");
            }
        }
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(cmd, "uninstall")) {
        if (pos_count < 2) {
            rt.eprintln("ngen: uninstall requires an assembly path or display name.");
            rt.ExitProcess(1);
        }
        const asm_arg = pos_args[1];
        const key_name = baseName(asm_arg);
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, NGEN_IMAGES_KEY, key_name);
        if (!silent) {
            rt.print("Uninstalling assembly ");
            rt.println(asm_arg);
        }
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(cmd, "update")) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NGEN_ROOT_KEY, "LastUpdateStatus", "Succeeded");
        if (!silent) {
            if (queued) {
                rt.println("Queued update of all native images.");
            } else {
                rt.println("All native images are up to date.");
            }
        }
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(cmd, "display")) {
        const filter: ?[]const u8 = if (pos_count >= 2) pos_args[1] else null;
        doDisplay(filter, silent);
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(cmd, "executeQueuedItems") or rt.eqlIgnoreCase(cmd, "eqi")) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NGEN_ROOT_KEY, "PendingQueueCount", "0");
        if (!silent) {
            rt.println("All compilation targets are up to date.");
        }
        rt.ExitProcess(0);
    } else if (rt.eqlIgnoreCase(cmd, "queue")) {
        const sub = if (pos_count >= 2) pos_args[1] else "status";
        if (rt.eqlIgnoreCase(sub, "pause")) {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NGEN_ROOT_KEY, "ServiceState", "Paused");
            if (!silent) rt.println("The .NET Runtime Optimization Service is paused.");
        } else if (rt.eqlIgnoreCase(sub, "continue")) {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NGEN_ROOT_KEY, "ServiceState", "Running");
            if (!silent) rt.println("The .NET Runtime Optimization Service is running.");
        } else if (rt.eqlIgnoreCase(sub, "status")) {
            var st_buf: [64]u8 = undefined;
            var cnt_buf: [32]u8 = undefined;
            const state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, NGEN_ROOT_KEY, "ServiceState", &st_buf) orelse "Running";
            const pending = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, NGEN_ROOT_KEY, "PendingQueueCount", &cnt_buf) orelse "0";
            if (!silent) {
                rt.print("The .NET Runtime Optimization Service is ");
                rt.print(state);
                rt.print(" (queued items: ");
                rt.print(pending);
                rt.println(").");
            }
        } else {
            rt.eprint("ngen: Unknown queue subcommand: ");
            rt.eprintln(sub);
            rt.ExitProcess(1);
        }
        rt.ExitProcess(0);
    } else {
        rt.eprint("ngen: Unrecognized action: ");
        rt.eprintln(cmd);
        printHelp();
        rt.ExitProcess(1);
    }
}
