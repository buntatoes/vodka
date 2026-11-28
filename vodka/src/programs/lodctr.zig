// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 Performance Counter Loader (lodctr.exe).
// Supports <ini_file>, /R[:file], /S:<file>, /Q[:service], /E:<service>,
// and /D:<service>; parses .ini section headers and updates Registry
// HKLM\SYSTEM\CurrentControlSet\Services\<svc>\Performance.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const perflib_key = "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Perflib\\009";
var ini_storage: [65536]u8 = undefined;

fn printUsage() void {
    rt.println("Vodka Performance Counter Loader (lodctr.exe)");
    rt.println("Usage:");
    rt.println("  lodctr.exe <ini_file>     Load performance counters from an .ini definition file");
    rt.println("  lodctr.exe /R[:file]      Rebuild or restore performance counter registry settings");
    rt.println("  lodctr.exe /S:<file>      Save current performance counter settings to a file");
    rt.println("  lodctr.exe /Q[:service]   Query performance counter status for a service");
    rt.println("  lodctr.exe /E:<service>   Enable performance counters for a service");
    rt.println("  lodctr.exe /D:<service>   Disable performance counters for a service");
    rt.println("  lodctr.exe /?             Show this help message");
}

fn perfKeyFor(buf: []u8, svc: []const u8) []const u8 {
    return std.fmt.bufPrint(buf, "SYSTEM\\CurrentControlSet\\Services\\{s}\\Performance", .{svc}) catch "";
}

fn trimWs(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

fn fileStem(path: []const u8) []const u8 {
    var start: usize = 0;
    for (path, 0..) |ch, idx| {
        if (ch == '\\' or ch == '/') start = idx + 1;
    }
    const base = path[start..];
    if (std.mem.lastIndexOfScalar(u8, base, '.')) |dot| {
        if (dot > 0) return base[0..dot];
    }
    return base;
}

fn setServiceEnabled(svc: []const u8, enable: bool) u32 {
    if (svc.len == 0) {
        rt.eprintln("lodctr.exe: service name cannot be empty.");
        return 1;
    }
    var key_buf: [320]u8 = undefined;
    const pkey = perfKeyFor(&key_buf, svc);
    if (pkey.len == 0) return 1;

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "Disable Performance Counters", if (enable) "0" else "1");
    rt.print("Performance counters for service '");
    rt.print(svc);
    if (enable) {
        rt.println("' have been enabled.");
    } else {
        rt.println("' have been disabled.");
    }
    return 0;
}

fn queryService(svc_opt: ?[]const u8) u32 {
    if (svc_opt) |svc| {
        if (svc.len > 0) {
            var key_buf: [320]u8 = undefined;
            const pkey = perfKeyFor(&key_buf, svc);
            var dis_buf: [32]u8 = undefined;
            var ini_buf: [256]u8 = undefined;
            var first_buf: [32]u8 = undefined;
            var last_buf: [32]u8 = undefined;

            const dis = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, pkey, "Disable Performance Counters", &dis_buf);
            const first = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, pkey, "First Counter", &first_buf);
            const last = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, pkey, "Last Counter", &last_buf);
            const ini = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, pkey, "CounterIni", &ini_buf);

            rt.print("Performance Counter Query: ");
            rt.println(svc);
            if (dis == null and first == null and ini == null) {
                rt.println("  Status   : Not installed");
                return 0;
            }
            const enabled = if (dis) |d| !std.mem.eql(u8, d, "1") else true;
            rt.print("  Status   : ");
            rt.println(if (enabled) "Enabled" else "Disabled");
            if (first != null and last != null) {
                rt.print("  Counters : ");
                rt.print(first.?);
                rt.print(" .. ");
                rt.println(last.?);
            }
            if (ini) |ini_path| {
                rt.print("  IniFile  : ");
                rt.println(ini_path);
            }
            return 0;
        }
    }

    var st_buf: [64]u8 = undefined;
    var last_buf: [32]u8 = undefined;
    const status = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Status", &st_buf) orelse "Consistent";
    const last_ctr = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Last Counter", &last_buf) orelse "1846";
    rt.println("Performance Counter Registry Summary:");
    rt.print("  Perflib Status : ");
    rt.println(status);
    rt.print("  Last Counter   : ");
    rt.println(last_ctr);
    return 0;
}

fn saveBackup(path: []const u8) u32 {
    if (path.len == 0) {
        rt.eprintln("lodctr.exe: /S requires a destination file path.");
        return 1;
    }
    var last_ctr_buf: [32]u8 = undefined;
    var last_hlp_buf: [32]u8 = undefined;
    const last_ctr = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Last Counter", &last_ctr_buf) orelse "1846";
    const last_hlp = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Last Help", &last_hlp_buf) orelse "1847";

    var out_buf: [512]u8 = undefined;
    const payload = std.fmt.bufPrint(
        &out_buf,
        "[Perflib]\r\nLast Counter={s}\r\nLast Help={s}\r\nStatus=Consistent\r\n",
        .{ last_ctr, last_hlp },
    ) catch return 1;

    if (!rt.writeFileFrom(path, payload)) {
        rt.eprint("lodctr.exe: unable to write backup file: ");
        rt.eprintln(path);
        return 1;
    }
    rt.print("Performance counter settings saved to ");
    rt.println(path);
    return 0;
}

fn rebuildCounters(file_opt: ?[]const u8) u32 {
    var last_ctr: []const u8 = "1846";
    var last_hlp: []const u8 = "1847";

    if (file_opt) |src_file| {
        if (src_file.len > 0) {
            const content = rt.readFileInto(src_file, &ini_storage) orelse {
                rt.eprint("lodctr.exe: unable to open restore file: ");
                rt.eprintln(src_file);
                return 1;
            };
            var lines = std.mem.splitScalar(u8, content, '\n');
            while (lines.next()) |raw| {
                const line = trimWs(raw);
                if (line.len == 0 or line[0] == ';' or line[0] == '[') continue;
                if (std.mem.indexOfScalar(u8, line, '=')) |eq| {
                    const k = trimWs(line[0..eq]);
                    const v = trimWs(line[eq + 1 ..]);
                    if (rt.eqlIgnoreCase(k, "Last Counter")) last_ctr = v;
                    if (rt.eqlIgnoreCase(k, "Last Help")) last_hlp = v;
                }
            }
        }
    }

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Last Counter", last_ctr);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Last Help", last_hlp);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Status", "Consistent");

    rt.println("Info: Successfully rebuilt performance counter setting from system backup store");
    return 0;
}

fn loadIniFile(ini_path: []const u8) u32 {
    const data = rt.readFileInto(ini_path, &ini_storage) orelse {
        rt.eprint("lodctr.exe: unable to open INI file: ");
        rt.eprintln(ini_path);
        return 1;
    };

    var current_section: []const u8 = "";
    var driver_name: []const u8 = "";
    var symbol_file: []const u8 = "";
    var section_count: usize = 0;
    var text_entries: usize = 0;
    var object_count: usize = 0;

    var lines = std.mem.splitScalar(u8, data, '\n');
    while (lines.next()) |raw| {
        const line = trimWs(raw);
        if (line.len == 0 or line[0] == ';' or line[0] == '#') continue;

        if (line[0] == '[' and line[line.len - 1] == ']') {
            current_section = trimWs(line[1 .. line.len - 1]);
            section_count += 1;
            continue;
        }

        if (std.mem.indexOfScalar(u8, line, '=')) |eq| {
            const key = trimWs(line[0..eq]);
            const val = trimWs(line[eq + 1 ..]);
            if (rt.eqlIgnoreCase(current_section, "info")) {
                if (rt.eqlIgnoreCase(key, "drivername")) {
                    driver_name = val;
                } else if (rt.eqlIgnoreCase(key, "symbolfile")) {
                    symbol_file = val;
                }
            } else if (rt.eqlIgnoreCase(current_section, "objects")) {
                object_count += 1;
            } else if (rt.eqlIgnoreCase(current_section, "text")) {
                text_entries += 1;
            }
        }
    }

    if (driver_name.len == 0) {
        driver_name = fileStem(ini_path);
    }
    if (driver_name.len == 0) {
        rt.eprintln("lodctr.exe: could not determine drivername from INI file.");
        return 1;
    }

    var last_buf: [32]u8 = undefined;
    const prev_last_str = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Last Counter", &last_buf) orelse "1846";
    const base_id: u64 = (rt.parseU64(prev_last_str) orelse 1846) + 2;
    const span: u64 = @max(@as(u64, 2), @as(u64, @intCast(text_entries)));
    const first_counter = base_id;
    const last_counter = base_id + span * 2;
    const first_help = base_id + 1;
    const last_help = last_counter + 1;

    var key_buf: [320]u8 = undefined;
    const pkey = perfKeyFor(&key_buf, driver_name);
    if (pkey.len == 0) return 1;

    var fc_buf: [32]u8 = undefined;
    var lc_buf: [32]u8 = undefined;
    var fh_buf: [32]u8 = undefined;
    var lh_buf: [32]u8 = undefined;
    var obj_buf: [32]u8 = undefined;
    const fc_str = std.fmt.bufPrint(&fc_buf, "{d}", .{first_counter}) catch "1848";
    const lc_str = std.fmt.bufPrint(&lc_buf, "{d}", .{last_counter}) catch "1852";
    const fh_str = std.fmt.bufPrint(&fh_buf, "{d}", .{first_help}) catch "1849";
    const lh_str = std.fmt.bufPrint(&lh_buf, "{d}", .{last_help}) catch "1853";
    const obj_str = std.fmt.bufPrint(&obj_buf, "{d}", .{object_count}) catch "0";

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "First Counter", fc_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "Last Counter", lc_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "First Help", fh_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "Last Help", lh_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "CounterIni", ini_path);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "ObjectCount", obj_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "Disable Performance Counters", "0");
    if (symbol_file.len > 0) {
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, pkey, "SymbolFile", symbol_file);
    }

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Last Counter", lc_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Last Help", lh_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, perflib_key, "Status", "Consistent");

    rt.print("Loaded performance counters for service '");
    rt.print(driver_name);
    rt.print("' (sections=");
    rt.printU64(section_count);
    rt.print(", counters=");
    rt.print(fc_str);
    rt.print("..");
    rt.print(lc_str);
    rt.println(").");
    return 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    const first = args.next() orelse {
        printUsage();
        rt.ExitProcess(0);
    };

    if (rt.eqlIgnoreCase(first, "/?") or rt.eqlIgnoreCase(first, "-h") or rt.eqlIgnoreCase(first, "--help")) {
        printUsage();
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(first, "/R") or rt.eqlIgnoreCase(first, "-R")) {
        rt.ExitProcess(rebuildCounters(args.next()));
    }
    if (rt.startsWithIgnoreCase(first, "/R:") or rt.startsWithIgnoreCase(first, "-R:")) {
        rt.ExitProcess(rebuildCounters(first[3..]));
    }

    if (rt.startsWithIgnoreCase(first, "/S:") or rt.startsWithIgnoreCase(first, "-S:")) {
        rt.ExitProcess(saveBackup(first[3..]));
    }
    if (rt.eqlIgnoreCase(first, "/S") or rt.eqlIgnoreCase(first, "-S")) {
        const dest = args.next() orelse "";
        rt.ExitProcess(saveBackup(dest));
    }

    if (rt.eqlIgnoreCase(first, "/Q") or rt.eqlIgnoreCase(first, "-Q")) {
        rt.ExitProcess(queryService(args.next()));
    }
    if (rt.startsWithIgnoreCase(first, "/Q:") or rt.startsWithIgnoreCase(first, "-Q:")) {
        rt.ExitProcess(queryService(first[3..]));
    }

    if (rt.startsWithIgnoreCase(first, "/E:") or rt.startsWithIgnoreCase(first, "-E:")) {
        rt.ExitProcess(setServiceEnabled(first[3..], true));
    }
    if (rt.eqlIgnoreCase(first, "/E") or rt.eqlIgnoreCase(first, "-E")) {
        const svc = args.next() orelse "";
        rt.ExitProcess(setServiceEnabled(svc, true));
    }

    if (rt.startsWithIgnoreCase(first, "/D:") or rt.startsWithIgnoreCase(first, "-D:")) {
        rt.ExitProcess(setServiceEnabled(first[3..], false));
    }
    if (rt.eqlIgnoreCase(first, "/D") or rt.eqlIgnoreCase(first, "-D")) {
        const svc = args.next() orelse "";
        rt.ExitProcess(setServiceEnabled(svc, false));
    }

    rt.ExitProcess(loadIniFile(first));
}
