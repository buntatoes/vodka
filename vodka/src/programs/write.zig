// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 write.exe
// Classic Windows Write launcher supporting .wri, .rtf, and .txt document
// preview as well as optional delegation to wordpad.exe and GUI presentation.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var g_raw_buf: [65536]u8 = undefined;
var g_plain_buf: [65536]u8 = undefined;

fn printUsage() void {
    rt.println("Vodka Windows Write");
    rt.println("Usage: write.exe [--dump <file>] [--wordpad] [<file.wri|file.rtf|file.txt>]");
}

fn isWriDocument(data: []const u8) bool {
    if (data.len < 0x12) return false;
    const magic = std.mem.readInt(u16, data[0..2], .little);
    return magic == 0xBE31 or magic == 0xBE32;
}

fn extractWriPreview(data: []const u8, dst: []u8) []const u8 {
    if (data.len <= 0x80) return "";
    const fc_mac = std.mem.readInt(u32, data[0x0E..0x12], .little);
    const end_off: usize = if (fc_mac > 0x80 and fc_mac <= data.len) @intCast(fc_mac) else data.len;
    var out: usize = 0;
    for (data[0x80..end_off]) |ch| {
        if (out >= dst.len) break;
        if (ch == '\r' or ch == '\n' or ch == '\t' or (ch >= 0x20 and ch <= 0x7E)) {
            dst[out] = ch;
            out += 1;
        }
    }
    return std.mem.trim(u8, dst[0..out], "\r\n");
}

fn isRtfDocument(data: []const u8) bool {
    const trimmed = std.mem.trimStart(u8, data, " \t\r\n");
    return rt.startsWithIgnoreCase(trimmed, "{\\rtf");
}

fn stripRtfBasic(src: []const u8, dst: []u8) []const u8 {
    var out: usize = 0;
    var i: usize = 0;
    var depth: usize = 0;
    var skip_depth: usize = 0;

    while (i < src.len and out < dst.len) {
        const ch = src[i];
        if (ch == '{') {
            depth += 1;
            i += 1;
            continue;
        }
        if (ch == '}') {
            if (skip_depth != 0 and depth == skip_depth) skip_depth = 0;
            if (depth > 0) depth -= 1;
            i += 1;
            continue;
        }
        if (ch == '\r' or ch == '\n') {
            i += 1;
            continue;
        }
        if (ch == '\\') {
            i += 1;
            if (i >= src.len) break;
            if (src[i] == '\\' or src[i] == '{' or src[i] == '}') {
                if (skip_depth == 0) {
                    dst[out] = src[i];
                    out += 1;
                }
                i += 1;
                continue;
            }
            if (src[i] == '*') {
                if (skip_depth == 0) skip_depth = depth;
                i += 1;
                continue;
            }
            const ws = i;
            while (i < src.len and std.ascii.isAlphabetic(src[i])) : (i += 1) {}
            const word = src[ws..i];
            if (i < src.len and (src[i] == '-' or std.ascii.isDigit(src[i]))) {
                if (src[i] == '-') i += 1;
                while (i < src.len and std.ascii.isDigit(src[i])) : (i += 1) {}
            }
            if (i < src.len and src[i] == ' ') i += 1;
            if (std.mem.eql(u8, word, "fonttbl") or std.mem.eql(u8, word, "colortbl") or std.mem.eql(u8, word, "stylesheet")) {
                if (skip_depth == 0) skip_depth = depth;
            } else if (skip_depth == 0 and (std.mem.eql(u8, word, "par") or std.mem.eql(u8, word, "line"))) {
                if (out + 1 < dst.len) {
                    dst[out] = '\r';
                    dst[out + 1] = '\n';
                    out += 2;
                }
            } else if (skip_depth == 0 and std.mem.eql(u8, word, "tab")) {
                dst[out] = '\t';
                out += 1;
            }
            continue;
        }
        if (skip_depth == 0) {
            dst[out] = ch;
            out += 1;
        }
        i += 1;
    }
    return std.mem.trim(u8, dst[0..out], "\r\n");
}

fn launchWordpad(file_opt: ?[]const u8) bool {
    var cmd_buf: [600]u8 = undefined;
    const cmd = if (file_opt) |fp|
        std.fmt.bufPrint(&cmd_buf, "wordpad.exe \"{s}\"", .{fp}) catch "wordpad.exe"
    else
        "wordpad.exe";
    return rt.runChildProcess(cmd) == 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var mode_dump = false;
    var force_wordpad = false;
    var file_path: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--dump")) {
            mode_dump = true;
            if (it.next()) |p| file_path = p;
        } else if (rt.eqlIgnoreCase(arg, "--wordpad") or rt.eqlIgnoreCase(arg, "--launch")) {
            force_wordpad = true;
        } else if (file_path == null) {
            file_path = arg;
        }
    }

    if (force_wordpad) {
        if (launchWordpad(file_path)) {
            rt.ExitProcess(0);
        }
        rt.println("write: wordpad.exe unavailable in search path; using built-in Write viewer");
    }

    if (file_path) |path| {
        const raw = rt.readFileInto(path, &g_raw_buf) orelse {
            rt.eprint("write: unable to open file: ");
            rt.eprintln(path);
            rt.ExitProcess(1);
        };

        var fmt_label: []const u8 = "Plain Text (.txt)";
        var plain: []const u8 = raw;
        if (isWriDocument(raw)) {
            fmt_label = "Windows Write Binary (.wri)";
            plain = extractWriPreview(raw, &g_plain_buf);
        } else if (isRtfDocument(raw)) {
            fmt_label = "Rich Text Format (.rtf)";
            plain = stripRtfBasic(raw, &g_plain_buf);
        }

        if (mode_dump) {
            rt.print(plain);
            if (plain.len > 0 and plain[plain.len - 1] != '\n') rt.println("");
            rt.ExitProcess(0);
        }

        rt.print("Windows Write: ");
        rt.println(path);
        rt.print("  Format    : ");
        rt.println(fmt_label);
        rt.print("  Raw Size  : ");
        rt.printU64(raw.len);
        rt.println(" bytes");
        rt.print("  Text Size : ");
        rt.printU64(plain.len);
        rt.println(" bytes");
        if (plain.len > 0) {
            rt.println("  Preview   :");
            rt.println(plain[0..@min(plain.len, 512)]);
        }

        var title_buf: [128]u8 = undefined;
        const title = std.fmt.bufPrint(&title_buf, "Write - {s}", .{path}) catch "Write";
        _ = rt.presentGuiWindow(title, 840, 620);
        rt.ExitProcess(0);
    }

    if (mode_dump) {
        rt.eprintln("write: --dump requires a file path");
        rt.ExitProcess(1);
    }

    rt.println("Vodka Classic Windows Write (WordPad compatible launcher)");
    _ = rt.presentGuiWindow("Write - (Untitled)", 840, 620);
    rt.ExitProcess(0);
}
