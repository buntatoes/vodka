// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 notepad.exe
// Notepad Text Editor supporting /p (print), /a (ANSI), /w (Unicode),
// --dump <file>, opening/creating text files, and GUI window presentation.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var g_file_buf: [65536]u8 = undefined;

fn printUsage() void {
    rt.println("Vodka Notepad");
    rt.println("Usage: notepad.exe [/p | /a | /w] [--dump <file>] [<file>]");
}

fn countLines(data: []const u8) u64 {
    if (data.len == 0) return 0;
    var lines: u64 = 1;
    for (data) |c| {
        if (c == '\n') lines += 1;
    }
    return lines;
}

fn printPreview(data: []const u8, max_lines: usize) void {
    var shown: usize = 0;
    var iter = std.mem.splitScalar(u8, data, '\n');
    while (iter.next()) |line| {
        if (shown >= max_lines) {
            rt.println("  ...");
            break;
        }
        const clean = std.mem.trimEnd(u8, line, "\r");
        rt.print("  ");
        rt.println(clean);
        shown += 1;
    }
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var mode_print = false;
    var mode_ansi = false;
    var mode_unicode = false;
    var mode_dump = false;
    var file_path: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/p") or rt.eqlIgnoreCase(arg, "/pt")) {
            mode_print = true;
        } else if (rt.eqlIgnoreCase(arg, "/a")) {
            mode_ansi = true;
        } else if (rt.eqlIgnoreCase(arg, "/w")) {
            mode_unicode = true;
        } else if (rt.eqlIgnoreCase(arg, "--dump")) {
            mode_dump = true;
            if (it.next()) |p| file_path = p;
        } else if (file_path == null) {
            file_path = arg;
        }
    }

    if (mode_dump) {
        const path = file_path orelse {
            rt.eprintln("notepad: --dump requires a file path");
            rt.ExitProcess(1);
        };
        const data = rt.readFileInto(path, &g_file_buf) orelse {
            rt.eprint("notepad: unable to open file: ");
            rt.eprintln(path);
            rt.ExitProcess(1);
        };
        rt.print(data);
        if (data.len > 0 and data[data.len - 1] != '\n') rt.println("");
        rt.ExitProcess(0);
    }

    const enc_label: []const u8 = if (mode_unicode) "UTF-16" else if (mode_ansi) "ANSI" else "UTF-8";

    if (file_path) |path| {
        var created = false;
        var data: []const u8 = "";

        if (rt.fileExists(path)) {
            data = rt.readFileInto(path, &g_file_buf) orelse {
                rt.eprint("notepad: cannot read file: ");
                rt.eprintln(path);
                rt.ExitProcess(1);
            };
        } else {
            if (!rt.writeFileFrom(path, "")) {
                rt.eprint("notepad: cannot create file: ");
                rt.eprintln(path);
                rt.ExitProcess(1);
            }
            created = true;
        }

        if (mode_print) {
            rt.print("Notepad Print Job: ");
            rt.println(path);
            rt.println("----------------------------------------");
            rt.print(data);
            if (data.len > 0 and data[data.len - 1] != '\n') rt.println("");
            rt.println("----------------------------------------");
            rt.ExitProcess(0);
        }

        rt.print("Notepad: ");
        rt.println(path);
        rt.print("  Status   : ");
        rt.println(if (created) "Created new file" else "Opened existing file");
        rt.print("  Encoding : ");
        rt.println(enc_label);
        rt.print("  Size     : ");
        rt.printU64(data.len);
        rt.println(" bytes");
        rt.print("  Lines    : ");
        rt.printU64(countLines(data));
        rt.println("");
        if (data.len > 0) {
            rt.println("  Preview  :");
            printPreview(data, 10);
        }

        var title_buf: [128]u8 = undefined;
        const title = std.fmt.bufPrint(&title_buf, "{s} - Notepad", .{path}) catch "Notepad";
        _ = rt.presentGuiWindow(title, 800, 600);
        rt.ExitProcess(0);
    }

    rt.println("Notepad: Untitled");
    rt.print("  Encoding : ");
    rt.println(enc_label);
    _ = rt.presentGuiWindow("Untitled - Notepad", 800, 600);
    rt.ExitProcess(0);
}
