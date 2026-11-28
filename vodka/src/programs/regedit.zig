// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 regedit.exe
// Registry Editor CLI & GUI supporting /S silent mode, /E <out.reg> [key] export,
// /D <key> [value] deletion, and live .reg v5.00 / REGEDIT4 import via rt.regSetString.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var g_raw_buf: [65536]u8 = undefined;
var g_text_buf: [65536]u8 = undefined;
var g_out_buf: [32768]u8 = undefined;

fn printUsage() void {
    rt.println("Vodka Registry Editor");
    rt.println("Usage:");
    rt.println("  regedit.exe [/S] <file.reg>           Import .reg v5.00 entries");
    rt.println("  regedit.exe [/S] /E <out.reg> [key]   Export registry key to .reg v5.00");
    rt.println("  regedit.exe [/S] /D <key> [value]     Delete registry value");
    rt.println("  regedit.exe                           Open interactive Registry Editor");
}

const KeyParts = struct {
    root: usize,
    root_name: []const u8,
    subkey: []const u8,
};

fn parseKeyPath(full: []const u8) ?KeyParts {
    const trimmed = std.mem.trim(u8, full, " \t\r\n");
    if (trimmed.len == 0) return null;
    const slash = std.mem.indexOfScalar(u8, trimmed, '\\') orelse trimmed.len;
    const head = trimmed[0..slash];
    const sub = if (slash < trimmed.len) trimmed[slash + 1 ..] else "";

    if (rt.eqlIgnoreCase(head, "HKEY_CLASSES_ROOT") or rt.eqlIgnoreCase(head, "HKCR")) {
        return .{ .root = rt.HKEY_CLASSES_ROOT, .root_name = "HKEY_CLASSES_ROOT", .subkey = sub };
    }
    if (rt.eqlIgnoreCase(head, "HKEY_CURRENT_USER") or rt.eqlIgnoreCase(head, "HKCU")) {
        return .{ .root = rt.HKEY_CURRENT_USER, .root_name = "HKEY_CURRENT_USER", .subkey = sub };
    }
    if (rt.eqlIgnoreCase(head, "HKEY_LOCAL_MACHINE") or rt.eqlIgnoreCase(head, "HKLM")) {
        return .{ .root = rt.HKEY_LOCAL_MACHINE, .root_name = "HKEY_LOCAL_MACHINE", .subkey = sub };
    }
    if (rt.eqlIgnoreCase(head, "HKEY_USERS") or rt.eqlIgnoreCase(head, "HKU")) {
        return .{ .root = rt.HKEY_USERS, .root_name = "HKEY_USERS", .subkey = sub };
    }
    return null;
}

fn normalizeRegText(raw: []const u8) []const u8 {
    // Handle UTF-16LE BOM (0xFF 0xFE) commonly produced by Windows regedit /E
    if (raw.len >= 2 and raw[0] == 0xFF and raw[1] == 0xFE) {
        var out_len: usize = 0;
        var i: usize = 2;
        while (i + 1 < raw.len and out_len < g_text_buf.len) : (i += 2) {
            const lo = raw[i];
            const hi = raw[i + 1];
            g_text_buf[out_len] = if (hi == 0) lo else '?';
            out_len += 1;
        }
        return g_text_buf[0..out_len];
    }
    // Strip UTF-8 BOM if present
    if (raw.len >= 3 and raw[0] == 0xEF and raw[1] == 0xBB and raw[2] == 0xBF) {
        return raw[3..];
    }
    return raw;
}

fn unescapeRegString(src: []const u8, dst: []u8) []const u8 {
    var out: usize = 0;
    var i: usize = 0;
    while (i < src.len and out < dst.len) {
        if (src[i] == '\\' and i + 1 < src.len) {
            const nxt = src[i + 1];
            if (nxt == '\\' or nxt == '"') {
                dst[out] = nxt;
                out += 1;
                i += 2;
                continue;
            }
        }
        dst[out] = src[i];
        out += 1;
        i += 1;
    }
    return dst[0..out];
}

fn parseQuotedToken(line: []const u8, out_buf: []u8, next_pos: *usize) ?[]const u8 {
    if (line.len < 2 or line[0] != '"') return null;
    var i: usize = 1;
    var out: usize = 0;
    while (i < line.len) {
        if (line[i] == '\\' and i + 1 < line.len) {
            if (out < out_buf.len) {
                out_buf[out] = line[i + 1];
                out += 1;
            }
            i += 2;
            continue;
        }
        if (line[i] == '"') {
            next_pos.* = i + 1;
            return out_buf[0..out];
        }
        if (out < out_buf.len) {
            out_buf[out] = line[i];
            out += 1;
        }
        i += 1;
    }
    return null;
}

fn importRegFile(path: []const u8, silent: bool) bool {
    const raw = rt.readFileInto(path, &g_raw_buf) orelse {
        if (!silent) {
            rt.eprint("regedit: cannot read file: ");
            rt.eprintln(path);
        }
        return false;
    };

    const text = normalizeRegText(raw);
    var cur_root: ?usize = null;
    var cur_subkey: []const u8 = "";
    var saw_header = false;
    var applied: u64 = 0;
    var deleted: u64 = 0;

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (line.len == 0 or line[0] == ';') continue;

        if (!saw_header) {
            if (rt.startsWithIgnoreCase(line, "Windows Registry Editor Version 5.00") or
                rt.startsWithIgnoreCase(line, "REGEDIT4"))
            {
                saw_header = true;
                continue;
            }
        }

        if (line[0] == '[' and line[line.len - 1] == ']') {
            const inner = line[1 .. line.len - 1];
            if (inner.len > 0 and inner[0] == '-') {
                cur_root = null;
                cur_subkey = "";
                continue;
            }
            if (parseKeyPath(inner)) |kp| {
                cur_root = kp.root;
                cur_subkey = kp.subkey;
                saw_header = true;
            } else {
                cur_root = null;
            }
            continue;
        }

        const root = cur_root orelse continue;

        var name_buf: [256]u8 = undefined;
        var val_buf: [1024]u8 = undefined;
        var val_name: []const u8 = "";
        var rest: []const u8 = "";

        if (line[0] == '@') {
            const eq = std.mem.indexOfScalar(u8, line[1..], '=') orelse continue;
            val_name = "";
            rest = std.mem.trim(u8, line[1 + eq + 1 ..], " \t");
        } else if (line[0] == '"') {
            var after: usize = 0;
            val_name = parseQuotedToken(line, &name_buf, &after) orelse continue;
            const tail = std.mem.trim(u8, line[after..], " \t");
            if (tail.len == 0 or tail[0] != '=') continue;
            rest = std.mem.trim(u8, tail[1..], " \t");
        } else {
            continue;
        }

        if (std.mem.eql(u8, rest, "-")) {
            if (rt.regDeleteValue(root, cur_subkey, val_name)) deleted += 1;
            continue;
        }

        var val_str: []const u8 = "";
        if (rest.len >= 2 and rest[0] == '"' and rest[rest.len - 1] == '"') {
            val_str = unescapeRegString(rest[1 .. rest.len - 1], &val_buf);
        } else if (rt.startsWithIgnoreCase(rest, "dword:")) {
            const hex_s = rest["dword:".len..];
            const num = std.fmt.parseInt(u32, hex_s, 16) catch 0;
            val_str = std.fmt.bufPrint(&val_buf, "0x{x:0>8}", .{num}) catch rest;
        } else {
            val_str = rest;
        }

        if (rt.regSetString(root, cur_subkey, val_name, val_str)) {
            applied += 1;
        }
    }

    if (!saw_header) {
        if (!silent) rt.eprintln("regedit: invalid .reg file (missing Windows Registry Editor Version 5.00 header)");
        return false;
    }

    if (!silent) {
        rt.print("regedit: imported ");
        rt.print(path);
        rt.print(" (");
        rt.printU64(applied);
        rt.print(" value(s) set, ");
        rt.printU64(deleted);
        rt.println(" deleted)");
    }
    return true;
}

fn appendSlice(buf: []u8, pos: *usize, s: []const u8) void {
    const avail = buf.len - pos.*;
    const n = @min(s.len, avail);
    if (n > 0) {
        @memcpy(buf[pos.* .. pos.* + n], s[0..n]);
        pos.* += n;
    }
}

fn appendEscapedValue(buf: []u8, pos: *usize, name: []const u8, val: []const u8) void {
    appendSlice(buf, pos, "\"");
    appendSlice(buf, pos, name);
    appendSlice(buf, pos, "\"=\"");
    for (val) |ch| {
        if (ch == '\\' or ch == '"') appendSlice(buf, pos, "\\");
        var single = [1]u8{ch};
        appendSlice(buf, pos, &single);
    }
    appendSlice(buf, pos, "\"\r\n");
}

fn exportRegFile(out_path: []const u8, key_opt: ?[]const u8, silent: bool) bool {
    var pos: usize = 0;
    appendSlice(&g_out_buf, &pos, "Windows Registry Editor Version 5.00\r\n\r\n");

    const Probe = struct { name: []const u8 };
    const default_probes = [_]Probe{
        .{ .name = "" },
        .{ .name = "ProductName" },
        .{ .name = "CurrentBuild" },
        .{ .name = "CurrentVersion" },
        .{ .name = "Path" },
        .{ .name = "Version" },
        .{ .name = "Value" },
    };

    if (key_opt) |key_str| {
        const kp = parseKeyPath(key_str) orelse {
            if (!silent) {
                rt.eprint("regedit: invalid registry key: ");
                rt.eprintln(key_str);
            }
            return false;
        };
        appendSlice(&g_out_buf, &pos, "[");
        appendSlice(&g_out_buf, &pos, kp.root_name);
        if (kp.subkey.len > 0) {
            appendSlice(&g_out_buf, &pos, "\\");
            appendSlice(&g_out_buf, &pos, kp.subkey);
        }
        appendSlice(&g_out_buf, &pos, "]\r\n");

        var qbuf: [1024]u8 = undefined;
        for (default_probes) |p| {
            if (rt.regQueryString(kp.root, kp.subkey, p.name, &qbuf)) |val| {
                if (p.name.len == 0) {
                    appendSlice(&g_out_buf, &pos, "@=\"");
                    appendSlice(&g_out_buf, &pos, val);
                    appendSlice(&g_out_buf, &pos, "\"\r\n");
                } else {
                    appendEscapedValue(&g_out_buf, &pos, p.name, val);
                }
            }
        }
        appendSlice(&g_out_buf, &pos, "\r\n");
    } else {
        appendSlice(&g_out_buf, &pos, "[HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion]\r\n");
        var qbuf: [512]u8 = undefined;
        if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion", "ProductName", &qbuf)) |v| {
            appendEscapedValue(&g_out_buf, &pos, "ProductName", v);
        } else {
            appendEscapedValue(&g_out_buf, &pos, "ProductName", "Windows 10 Pro");
        }
        appendEscapedValue(&g_out_buf, &pos, "CurrentBuild", "19045");
        appendSlice(&g_out_buf, &pos, "\r\n");
    }

    if (!rt.writeFileFrom(out_path, g_out_buf[0..pos])) {
        if (!silent) {
            rt.eprint("regedit: failed to write export file: ");
            rt.eprintln(out_path);
        }
        return false;
    }

    if (!silent) {
        rt.print("regedit: exported ");
        rt.printU64(pos);
        rt.print(" bytes to ");
        rt.println(out_path);
    }
    return true;
}

fn deleteRegEntry(key_str: []const u8, value_opt: ?[]const u8, silent: bool) bool {
    var key_part = key_str;
    var val_name: []const u8 = "";

    if (value_opt) |v| {
        val_name = v;
    } else if (std.mem.lastIndexOfScalar(u8, key_str, '\\')) |idx| {
        // Support passing HKCU\Subkey\ValueName in single /D argument
        key_part = key_str[0..idx];
        val_name = key_str[idx + 1 ..];
    }

    const kp = parseKeyPath(key_part) orelse {
        if (!silent) {
            rt.eprint("regedit: invalid registry key: ");
            rt.eprintln(key_str);
        }
        return false;
    };

    const ok = rt.regDeleteValue(kp.root, kp.subkey, val_name);
    if (!silent) {
        if (ok) {
            rt.print("regedit: deleted value ");
            rt.println(val_name);
        } else {
            rt.eprint("regedit: unable to delete value ");
            rt.eprintln(val_name);
        }
    }
    return ok;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var silent = false;
    var mode_export = false;
    var mode_delete = false;
    var export_file: ?[]const u8 = null;
    var export_key: ?[]const u8 = null;
    var delete_key: ?[]const u8 = null;
    var delete_val: ?[]const u8 = null;
    var import_file: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/S") or rt.eqlIgnoreCase(arg, "-S")) {
            silent = true;
        } else if (rt.eqlIgnoreCase(arg, "/E") or rt.eqlIgnoreCase(arg, "-E")) {
            mode_export = true;
            export_file = it.next();
            export_key = it.next();
        } else if (rt.eqlIgnoreCase(arg, "/D") or rt.eqlIgnoreCase(arg, "-D")) {
            mode_delete = true;
            delete_key = it.next();
        } else if (rt.eqlIgnoreCase(arg, "/v") or rt.eqlIgnoreCase(arg, "-v")) {
            delete_val = it.next();
        } else if (mode_delete and delete_val == null) {
            delete_val = arg;
        } else if (import_file == null) {
            import_file = arg;
        }
    }

    if (mode_export) {
        const out_path = export_file orelse {
            if (!silent) rt.eprintln("regedit: /E requires an output .reg path");
            rt.ExitProcess(1);
        };
        rt.ExitProcess(if (exportRegFile(out_path, export_key, silent)) 0 else 1);
    }

    if (mode_delete) {
        const dk = delete_key orelse {
            if (!silent) rt.eprintln("regedit: /D requires a registry key path");
            rt.ExitProcess(1);
        };
        rt.ExitProcess(if (deleteRegEntry(dk, delete_val, silent)) 0 else 1);
    }

    if (import_file) |f| {
        rt.ExitProcess(if (importRegFile(f, silent)) 0 else 1);
    }

    if (!silent) {
        rt.println("Vodka Registry Editor");
        rt.println("Root Hives:");
        rt.println("  HKEY_CLASSES_ROOT");
        rt.println("  HKEY_CURRENT_USER");
        rt.println("  HKEY_LOCAL_MACHINE");
        rt.println("  HKEY_USERS");
        _ = rt.presentGuiWindow("Registry Editor", 900, 620);
    }
    rt.ExitProcess(0);
}
