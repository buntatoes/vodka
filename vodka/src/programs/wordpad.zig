// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 wordpad.exe
// WordPad RTF/TXT Document Viewer supporting /p, --dump <file>,
// {\rtf1 header detection with RTF control-word stripping to plain text,
// and interactive GUI window presentation.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var g_raw_buf: [65536]u8 = undefined;
var g_plain_buf: [65536]u8 = undefined;

fn printUsage() void {
    rt.println("Vodka WordPad");
    rt.println("Usage: wordpad.exe [/p] [--dump <file>] [<file>]");
}

fn isRtfDocument(data: []const u8) bool {
    const trimmed = std.mem.trimStart(u8, data, " \t\r\n");
    return rt.startsWithIgnoreCase(trimmed, "{\\rtf1") or rt.startsWithIgnoreCase(trimmed, "{\\rtf");
}

fn hexNibble(ch: u8) ?u8 {
    if (ch >= '0' and ch <= '9') return ch - '0';
    if (ch >= 'a' and ch <= 'f') return ch - 'a' + 10;
    if (ch >= 'A' and ch <= 'F') return ch - 'A' + 10;
    return null;
}

fn isSkipDestination(word: []const u8) bool {
    return std.mem.eql(u8, word, "fonttbl") or
        std.mem.eql(u8, word, "colortbl") or
        std.mem.eql(u8, word, "stylesheet") or
        std.mem.eql(u8, word, "info") or
        std.mem.eql(u8, word, "pict") or
        std.mem.eql(u8, word, "header") or
        std.mem.eql(u8, word, "footer") or
        std.mem.eql(u8, word, "listtable") or
        std.mem.eql(u8, word, "listoverridetable") or
        std.mem.eql(u8, word, "generator");
}

fn stripRtfToPlain(src: []const u8, dst: []u8) []const u8 {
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
            if (skip_depth != 0 and depth == skip_depth) {
                skip_depth = 0;
            }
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
            const esc = src[i];
            if (esc == '\\' or esc == '{' or esc == '}') {
                if (skip_depth == 0) {
                    dst[out] = esc;
                    out += 1;
                }
                i += 1;
                continue;
            }
            if (esc == '*') {
                if (skip_depth == 0) skip_depth = depth;
                i += 1;
                continue;
            }
            if (esc == '~') {
                if (skip_depth == 0) {
                    dst[out] = ' ';
                    out += 1;
                }
                i += 1;
                continue;
            }
            if (esc == '\'' and i + 2 < src.len) {
                const hi = hexNibble(src[i + 1]);
                const lo = hexNibble(src[i + 2]);
                if (hi != null and lo != null and skip_depth == 0) {
                    const byte: u8 = (hi.? << 4) | lo.?;
                    if (byte >= 0x20 and byte <= 0x7E) {
                        dst[out] = byte;
                        out += 1;
                    }
                }
                i += 3;
                continue;
            }
            if (esc == '\r' or esc == '\n') {
                if (skip_depth == 0 and out + 1 < dst.len) {
                    dst[out] = '\r';
                    dst[out + 1] = '\n';
                    out += 2;
                }
                i += 1;
                continue;
            }

            // Control word: ASCII letters followed by optional signed integer + optional single space delimiter
            const word_start = i;
            while (i < src.len and std.ascii.isAlphabetic(src[i])) : (i += 1) {}
            const word = src[word_start..i];
            if (i < src.len and (src[i] == '-' or std.ascii.isDigit(src[i]))) {
                if (src[i] == '-') i += 1;
                while (i < src.len and std.ascii.isDigit(src[i])) : (i += 1) {}
            }
            if (i < src.len and src[i] == ' ') i += 1;

            if (word.len == 0) {
                if (i < src.len) i += 1;
                continue;
            }
            if (isSkipDestination(word)) {
                if (skip_depth == 0) skip_depth = depth;
                continue;
            }
            if (skip_depth == 0) {
                if (std.mem.eql(u8, word, "par") or std.mem.eql(u8, word, "line")) {
                    if (out + 1 < dst.len) {
                        dst[out] = '\r';
                        dst[out + 1] = '\n';
                        out += 2;
                    }
                } else if (std.mem.eql(u8, word, "tab")) {
                    dst[out] = '\t';
                    out += 1;
                }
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

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var mode_print = false;
    var mode_dump = false;
    var file_path: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/p") or rt.eqlIgnoreCase(arg, "/pt")) {
            mode_print = true;
        } else if (rt.eqlIgnoreCase(arg, "--dump")) {
            mode_dump = true;
            if (it.next()) |p| file_path = p;
        } else if (file_path == null) {
            file_path = arg;
        }
    }

    if (file_path) |path| {
        const raw = rt.readFileInto(path, &g_raw_buf) orelse {
            rt.eprint("wordpad: unable to open document: ");
            rt.eprintln(path);
            rt.ExitProcess(1);
        };
        const is_rtf = isRtfDocument(raw);
        const plain = if (is_rtf) stripRtfToPlain(raw, &g_plain_buf) else raw;

        if (mode_dump) {
            rt.print(plain);
            if (plain.len > 0 and plain[plain.len - 1] != '\n') rt.println("");
            rt.ExitProcess(0);
        }

        if (mode_print) {
            rt.print("WordPad Print Job: ");
            rt.println(path);
            rt.println("----------------------------------------");
            rt.print(plain);
            if (plain.len > 0 and plain[plain.len - 1] != '\n') rt.println("");
            rt.println("----------------------------------------");
            rt.ExitProcess(0);
        }

        rt.print("WordPad Document: ");
        rt.println(path);
        rt.print("  Format    : ");
        rt.println(if (is_rtf) "Rich Text Format (RTF)" else "Plain Text");
        rt.print("  Raw Size  : ");
        rt.printU64(raw.len);
        rt.println(" bytes");
        rt.print("  Text Size : ");
        rt.printU64(plain.len);
        rt.println(" bytes");
        if (plain.len > 0) {
            rt.println("  Preview   :");
            const preview_len = @min(plain.len, 512);
            rt.println(plain[0..preview_len]);
        }

        var title_buf: [128]u8 = undefined;
        const title = std.fmt.bufPrint(&title_buf, "{s} - WordPad", .{path}) catch "WordPad";
        _ = rt.presentGuiWindow(title, 900, 660);
        rt.ExitProcess(0);
    }

    if (mode_dump) {
        rt.eprintln("wordpad: --dump requires a file path");
        rt.ExitProcess(1);
    }

    rt.println("WordPad: New Document");
    _ = rt.presentGuiWindow("Document - WordPad", 900, 660);
    rt.ExitProcess(0);
}
