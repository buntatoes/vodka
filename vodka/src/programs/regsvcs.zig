// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 regsvcs.exe — .NET COM+ Services Registration Tool.
// Supports /fc, /c, /u, /tlb:<file>, /appname:<name>, /quiet, inspects the PE
// assembly header, writes optional MSFT TypeLib output, and registers COM+
// application metadata in HKLM\Software\Microsoft\COM3\Applications & HKCR\AppID.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const COM3_APPS_KEY = "Software\\Microsoft\\COM3\\Applications";
const RUNTIME_VER = "v4.0.30319";

var g_pe_buf: [8192]u8 = undefined;

const Mode = enum {
    find_or_create,
    create_new,
    uninstall,
};

const PeInfo = struct {
    machine: u16,
    is_pe64: bool,
    has_clr: bool,
};

fn printHelp() void {
    rt.println("Microsoft (R) .NET Framework Services Installation Utility (regsvcs.exe)");
    rt.println("Usage: regsvcs [options] <AssemblyName>");
    rt.println("");
    rt.println("Options:");
    rt.println("  /fc               Find or create target COM+ application (default)");
    rt.println("  /c                Create a new COM+ application");
    rt.println("  /u                Uninstall / unregister COM+ application");
    rt.println("  /tlb:<file>       Export type library to the specified file");
    rt.println("  /appname:<name>   Use the specified COM+ application name");
    rt.println("  /quiet, /q        Suppress banner and informational output");
    rt.println("  /?, /h            Display this help message");
}

fn inspectPe(path: []const u8) union(enum) { ok: PeInfo, open_failed: void, invalid_pe: void } {
    const data = rt.readFileInto(path, &g_pe_buf) orelse return .open_failed;
    if (data.len < 64 or data[0] != 'M' or data[1] != 'Z') return .invalid_pe;
    const pe_off: usize = std.mem.readInt(u32, data[0x3C..0x40], .little);
    if (pe_off + 24 + 24 > data.len) return .invalid_pe;
    if (!std.mem.eql(u8, data[pe_off .. pe_off + 4], "PE\x00\x00")) return .invalid_pe;

    const coff = data[pe_off + 4 ..];
    const machine = std.mem.readInt(u16, coff[0..2], .little);
    const opt_size = std.mem.readInt(u16, coff[16..18], .little);
    const opt_off = pe_off + 24;
    if (opt_size < 2 or opt_off + 2 > data.len) return .invalid_pe;
    const opt_magic = std.mem.readInt(u16, data[opt_off..][0..2], .little);
    const is_pe64 = (opt_magic == 0x020B);
    if (!is_pe64 and opt_magic != 0x010B) return .invalid_pe;

    const clr_off = opt_off + (if (is_pe64) @as(usize, 224) else @as(usize, 208));
    var has_clr = false;
    if (clr_off + 8 <= data.len and clr_off + 8 <= opt_off + opt_size) {
        const rva = std.mem.readInt(u32, data[clr_off..][0..4], .little);
        const sz = std.mem.readInt(u32, data[clr_off + 4 ..][0..4], .little);
        has_clr = (rva != 0 and sz >= 72);
    }

    return .{ .ok = .{ .machine = machine, .is_pe64 = is_pe64, .has_clr = has_clr } };
}

fn baseName(path: []const u8) []const u8 {
    var start: usize = 0;
    for (path, 0..) |ch, idx| {
        if (ch == '\\' or ch == '/') start = idx + 1;
    }
    return path[start..];
}

fn stripExt(name: []const u8) []const u8 {
    var i: usize = name.len;
    while (i > 0) {
        i -= 1;
        if (name[i] == '.') return name[0..i];
    }
    return name;
}

fn deriveAppId(seed: []const u8, out: *[38]u8) []const u8 {
    var ha: u64 = 0x811c9dc512345678;
    var hb: u64 = 0x517cc1b727220a95;
    for (seed) |ch| {
        const lc = std.ascii.toLower(ch);
        ha = (ha ^ lc) *% 0x100000001b3;
        hb = (hb ^ (@as(u64, lc) << 3)) *% 0x9e3779b97f4a7c15;
    }
    const p0: u32 = @truncate(ha >> 32);
    const p1: u16 = @truncate(ha >> 16);
    const p2: u16 = (@as(u16, @truncate(ha)) & 0x0FFF) | 0x4000;
    const p3: u16 = (@as(u16, @truncate(hb >> 48)) & 0x3FFF) | 0x8000;
    const p4: u48 = @truncate(hb);
    return std.fmt.bufPrint(out, "{{{X:0>8}-{X:0>4}-{X:0>4}-{X:0>4}-{X:0>12}}}", .{ p0, p1, p2, p3, p4 }) catch "{00000000-0000-4000-8000-000000000000}";
}

fn writeMinimalTlb(path: []const u8, name: []const u8) bool {
    var buf: [128]u8 = @splat(0);
    @memcpy(buf[0..4], "MSFT");
    std.mem.writeInt(u16, buf[4..6], 2, .little);
    std.mem.writeInt(u32, buf[12..16], 0x0409, .little);
    std.mem.writeInt(u32, buf[20..24], 3, .little);
    const n: usize = @min(name.len, 60);
    @memcpy(buf[64 .. 64 + n], name[0..n]);
    return rt.writeFileFrom(path, &buf);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var mode: Mode = .find_or_create;
    var quiet = false;
    var asm_path: ?[]const u8 = null;
    var tlb_path: ?[]const u8 = null;
    var app_name_override: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "/h") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printHelp();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/fc") or rt.eqlIgnoreCase(arg, "-fc")) {
            mode = .find_or_create;
        } else if (rt.eqlIgnoreCase(arg, "/c") or rt.eqlIgnoreCase(arg, "-c")) {
            mode = .create_new;
        } else if (rt.eqlIgnoreCase(arg, "/u") or rt.eqlIgnoreCase(arg, "-u")) {
            mode = .uninstall;
        } else if (rt.eqlIgnoreCase(arg, "/quiet") or rt.eqlIgnoreCase(arg, "-quiet") or rt.eqlIgnoreCase(arg, "/q") or rt.eqlIgnoreCase(arg, "-q") or rt.eqlIgnoreCase(arg, "/nologo")) {
            quiet = true;
        } else if (rt.startsWithIgnoreCase(arg, "/tlb:") or rt.startsWithIgnoreCase(arg, "-tlb:")) {
            tlb_path = arg[5..];
        } else if (rt.startsWithIgnoreCase(arg, "/appname:") or rt.startsWithIgnoreCase(arg, "-appname:")) {
            app_name_override = arg[9..];
        } else if (arg.len > 0 and arg[0] != '/' and arg[0] != '-' and asm_path == null) {
            asm_path = arg;
        }
    }

    if (!quiet) {
        rt.println("Microsoft (R) .NET Framework Services Installation Utility Version 4.8.4084.0");
    }

    const target = asm_path orelse {
        printHelp();
        rt.ExitProcess(1);
    };

    const pe_info = switch (inspectPe(target)) {
        .open_failed => {
            if (!quiet) {
                rt.eprint("regsvcs: Failed to open assembly: ");
                rt.eprintln(target);
            }
            rt.ExitProcess(1);
        },
        .invalid_pe => {
            if (!quiet) {
                rt.eprint("regsvcs: Input file is not a valid PE assembly: ");
                rt.eprintln(target);
            }
            rt.ExitProcess(1);
        },
        .ok => |info| info,
    };

    const stem = stripExt(baseName(target));
    const app_name = app_name_override orelse stem;
    var appid_buf: [38]u8 = undefined;
    const app_id = deriveAppId(app_name, &appid_buf);

    var com3_key_buf: [512]u8 = undefined;
    var appid_key_buf: [256]u8 = undefined;
    const com3_key = std.fmt.bufPrint(&com3_key_buf, "{s}\\{s}", .{ COM3_APPS_KEY, app_name }) catch COM3_APPS_KEY;
    const appid_key = std.fmt.bufPrint(&appid_key_buf, "AppID\\{s}", .{app_id}) catch "AppID";

    if (mode == .uninstall) {
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, com3_key, "AppID");
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, com3_key, "Assembly");
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, com3_key, "TypeLib");
        _ = rt.regDeleteValue(rt.HKEY_CLASSES_ROOT, appid_key, "");
        if (!quiet) {
            rt.print("Uninstalled COM+ application '");
            rt.print(app_name);
            rt.println("'.");
        }
        rt.ExitProcess(0);
    }

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, com3_key, "AppID", app_id);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, com3_key, "Assembly", target);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, com3_key, "RuntimeVersion", RUNTIME_VER);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, com3_key, "Activation", "Library");
    _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, appid_key, "", app_name);

    if (tlb_path) |tp| {
        if (!writeMinimalTlb(tp, stem)) {
            if (!quiet) {
                rt.eprint("regsvcs: Failed to write TypeLib: ");
                rt.eprintln(tp);
            }
            rt.ExitProcess(1);
        }
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, com3_key, "TypeLib", tp);
    }

    if (!quiet) {
        rt.println("Installed Assembly:");
        rt.print("    Assembly: ");
        rt.print(target);
        rt.print(" (");
        rt.print(if (pe_info.is_pe64) "PE32+" else "PE32");
        if (pe_info.has_clr) rt.print(", CLR");
        rt.println(")");
        rt.print("    Application: ");
        rt.print(app_name);
        rt.print(" ");
        rt.println(app_id);
        if (tlb_path) |tp| {
            rt.print("    TypeLib: ");
            rt.println(tp);
        }
    }

    rt.ExitProcess(0);
}
