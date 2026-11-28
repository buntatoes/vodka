// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 mshta.exe (Microsoft HTML Application Host).
// Reads .hta/.html files or inline javascript:/vbscript: URIs, extracts <title>
// and <script> blocks, evaluates document.write / alert / close, and supports
// --headless or native window presentation via rt.presentGuiWindow.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var g_doc_buf: [65536]u8 = undefined;

fn printUsage() void {
    rt.println("HTML Application Host (mshta.exe)");
    rt.println("");
    rt.println("Usage: mshta [options] <file.hta | file.html | javascript:... | vbscript:...>");
    rt.println("");
    rt.println("Options:");
    rt.println("  --headless, /headless   Run without creating a GUI window");
    rt.println("  --help, /?              Display this help message");
}

fn trimWs(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

fn stripQuotes(s: []const u8) []const u8 {
    const t = trimWs(s);
    if (t.len >= 2 and ((t[0] == '"' and t[t.len - 1] == '"') or (t[0] == '\'' and t[t.len - 1] == '\''))) {
        return t[1 .. t.len - 1];
    }
    return t;
}

fn indexOfIgnoreCase(hay: []const u8, needle: []const u8, start: usize) ?usize {
    if (needle.len == 0 or start + needle.len > hay.len) return null;
    var i: usize = start;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (rt.eqlIgnoreCase(hay[i .. i + needle.len], needle)) return i;
    }
    return null;
}

fn extractTitle(doc: []const u8) []const u8 {
    if (indexOfIgnoreCase(doc, "<title", 0)) |open_idx| {
        if (std.mem.indexOfScalarPos(u8, doc, open_idx, '>')) |gt| {
            if (indexOfIgnoreCase(doc, "</title>", gt + 1)) |close_idx| {
                const t = trimWs(doc[gt + 1 .. close_idx]);
                if (t.len > 0) return t;
            }
        }
    }
    return "HTML Application";
}

fn evalScriptStatement(raw: []const u8, closed: *bool) void {
    var stmt = trimWs(raw);
    if (stmt.len == 0) return;
    if (std.mem.startsWith(u8, stmt, "//") or stmt[0] == '\'' or std.mem.startsWith(u8, stmt, "<!--")) return;
    if (stmt[stmt.len - 1] == ';') stmt = trimWs(stmt[0 .. stmt.len - 1]);
    if (stmt.len == 0) return;

    if (rt.startsWithIgnoreCase(stmt, "document.writeln(") and stmt[stmt.len - 1] == ')') {
        rt.println(stripQuotes(stmt[17 .. stmt.len - 1]));
        return;
    }
    if (rt.startsWithIgnoreCase(stmt, "document.write(") and stmt[stmt.len - 1] == ')') {
        rt.print(stripQuotes(stmt[15 .. stmt.len - 1]));
        return;
    }
    if (rt.startsWithIgnoreCase(stmt, "alert(") and stmt[stmt.len - 1] == ')') {
        rt.println(stripQuotes(stmt[6 .. stmt.len - 1]));
        return;
    }
    if (rt.startsWithIgnoreCase(stmt, "window.alert(") and stmt[stmt.len - 1] == ')') {
        rt.println(stripQuotes(stmt[13 .. stmt.len - 1]));
        return;
    }
    if (rt.startsWithIgnoreCase(stmt, "MsgBox")) {
        var rest = trimWs(stmt[6..]);
        if (rest.len >= 2 and rest[0] == '(' and rest[rest.len - 1] == ')') {
            rest = rest[1 .. rest.len - 1];
        }
        rt.println(stripQuotes(rest));
        return;
    }
    if (rt.eqlIgnoreCase(stmt, "close()") or rt.eqlIgnoreCase(stmt, "window.close()") or
        rt.eqlIgnoreCase(stmt, "self.close()") or rt.eqlIgnoreCase(stmt, "close") or
        rt.eqlIgnoreCase(stmt, "window.close"))
    {
        closed.* = true;
        return;
    }
}

fn evalScriptBlock(block: []const u8, closed: *bool) void {
    var line_it = std.mem.splitScalar(u8, block, '\n');
    while (line_it.next()) |raw_line| {
        if (closed.*) return;
        const line = trimWs(raw_line);
        if (line.len == 0) continue;

        var in_dq = false;
        var in_sq = false;
        var start: usize = 0;
        for (line, 0..) |c, idx| {
            if (c == '"' and !in_sq) in_dq = !in_dq else if (c == '\'' and !in_dq) in_sq = !in_sq else if (c == ';' and !in_dq and !in_sq) {
                evalScriptStatement(line[start..idx], closed);
                if (closed.*) return;
                start = idx + 1;
            }
        }
        if (!closed.* and start <= line.len) {
            evalScriptStatement(line[start..], closed);
        }
    }
}

fn executeHtmlDocument(doc: []const u8, headless: bool) void {
    const title = extractTitle(doc);
    if (!headless) {
        _ = rt.presentGuiWindow(title, 640, 480);
    }

    var closed = false;
    var pos: usize = 0;
    while (!closed and pos < doc.len) {
        const open_idx = indexOfIgnoreCase(doc, "<script", pos) orelse break;
        const gt = std.mem.indexOfScalarPos(u8, doc, open_idx, '>') orelse break;
        const close_idx = indexOfIgnoreCase(doc, "</script>", gt + 1) orelse doc.len;
        evalScriptBlock(doc[gt + 1 .. close_idx], &closed);
        pos = if (close_idx < doc.len) close_idx + 9 else doc.len;
    }
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var headless = false;
    var target: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        }
        if (rt.eqlIgnoreCase(arg, "--headless") or rt.eqlIgnoreCase(arg, "/headless")) {
            headless = true;
            continue;
        }
        if (target == null) {
            target = arg;
        }
    }

    const src = target orelse {
        printUsage();
        rt.ExitProcess(1);
    };

    if (rt.startsWithIgnoreCase(src, "javascript:")) {
        if (!headless) _ = rt.presentGuiWindow("HTML Application", 640, 480);
        var closed = false;
        evalScriptBlock(src[11..], &closed);
        rt.ExitProcess(0);
    }
    if (rt.startsWithIgnoreCase(src, "vbscript:")) {
        if (!headless) _ = rt.presentGuiWindow("HTML Application", 640, 480);
        var closed = false;
        evalScriptBlock(src[9..], &closed);
        rt.ExitProcess(0);
    }

    const doc = rt.readFileInto(src, &g_doc_buf) orelse {
        rt.eprint("mshta: Cannot open HTA/HTML file '");
        rt.eprint(src);
        rt.eprintln("'.");
        rt.ExitProcess(1);
    };

    executeHtmlDocument(doc, headless);
    rt.ExitProcess(0);
}
