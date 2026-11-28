// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 iexplore.exe — HTML & URL Viewer.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var html_buf: [65536]u8 = undefined;

fn printUsage() void {
    rt.println("Vodka Internet Explorer / HTML Viewer");
    rt.println("Usage: iexplore.exe [-nohome] [-extoff] [-k] [-private] [url | local.html]");
}

fn detectScheme(target: []const u8) []const u8 {
    if (rt.startsWithIgnoreCase(target, "https://")) return "https";
    if (rt.startsWithIgnoreCase(target, "http://")) return "http";
    if (rt.startsWithIgnoreCase(target, "file://")) return "file";
    if (rt.startsWithIgnoreCase(target, "about:")) return "about";
    if (rt.startsWithIgnoreCase(target, "ftp://")) return "ftp";
    if (rt.startsWithIgnoreCase(target, "mailto:")) return "mailto";
    if (rt.startsWithIgnoreCase(target, "data:")) return "data";
    return "local";
}

fn findIgnoreCase(hay: []const u8, needle: []const u8, start_idx: usize) ?usize {
    if (needle.len == 0 or start_idx + needle.len > hay.len) return null;
    var idx: usize = start_idx;
    while (idx + needle.len <= hay.len) : (idx += 1) {
        if (rt.eqlIgnoreCase(hay[idx .. idx + needle.len], needle)) return idx;
    }
    return null;
}

fn extractHtmlTitle(doc: []const u8) ?[]const u8 {
    const open_pos = findIgnoreCase(doc, "<title", 0) orelse return null;
    var gt_pos: usize = open_pos + 6;
    while (gt_pos < doc.len and doc[gt_pos] != '>') : (gt_pos += 1) {}
    if (gt_pos >= doc.len) return null;
    const content_start = gt_pos + 1;
    const close_pos = findIgnoreCase(doc, "</title>", content_start) orelse return null;
    return std.mem.trim(u8, doc[content_start..close_pos], " \t\r\n");
}

fn countTagPrefix(doc: []const u8, prefix: []const u8) usize {
    var count: usize = 0;
    var pos: usize = 0;
    while (findIgnoreCase(doc, prefix, pos)) |found| {
        count += 1;
        pos = found + prefix.len;
    }
    return count;
}

fn stripFileUri(uri: []const u8) []const u8 {
    var s = uri[7..]; // after "file://"
    if (s.len >= 3 and s[0] == '/' and s[2] == ':') {
        s = s[1..];
    }
    return s;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var nohome = false;
    var extoff = false;
    var kiosk = false;
    var private_mode = false;
    var target: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-nohome")) {
            nohome = true;
        } else if (rt.eqlIgnoreCase(arg, "-extoff")) {
            extoff = true;
        } else if (rt.eqlIgnoreCase(arg, "-k")) {
            kiosk = true;
        } else if (rt.eqlIgnoreCase(arg, "-private")) {
            private_mode = true;
        } else if (target == null) {
            target = arg;
        }
    }

    const effective_target = target orelse (if (nohome) "about:blank" else "about:home");
    const scheme = detectScheme(effective_target);

    rt.print("Internet Explorer: target=");
    rt.print(effective_target);
    rt.print(" scheme=");
    rt.println(scheme);

    if (nohome or extoff or kiosk or private_mode) {
        rt.print("Flags:");
        if (nohome) rt.print(" -nohome");
        if (extoff) rt.print(" -extoff");
        if (kiosk) rt.print(" -k");
        if (private_mode) rt.print(" -private");
        rt.println("");
    }

    var title_buf: [128]u8 = @splat(0);
    var win_title: []const u8 = "Internet Explorer";

    var local_path: ?[]const u8 = null;
    if (std.mem.eql(u8, scheme, "local")) {
        local_path = effective_target;
    } else if (std.mem.eql(u8, scheme, "file")) {
        local_path = stripFileUri(effective_target);
    }

    if (local_path) |path| {
        if (rt.readFileInto(path, &html_buf)) |data| {
            rt.print("Loaded local document (");
            rt.printU64(data.len);
            rt.println(" bytes)");
            const links = countTagPrefix(data, "<a ");
            const images = countTagPrefix(data, "<img");
            if (extractHtmlTitle(data)) |doc_title| {
                rt.print("HTML Title: ");
                rt.println(doc_title);
                win_title = std.fmt.bufPrint(&title_buf, "{s} - Internet Explorer", .{doc_title[0..@min(doc_title.len, 96)]}) catch "Internet Explorer";
            } else {
                rt.println("HTML Title: (none)");
            }
            rt.print("Document stats: links=");
            rt.printU64(links);
            rt.print(" images=");
            rt.printU64(images);
            rt.println("");
        } else {
            rt.print("Notice: local file not accessible: ");
            rt.println(path);
        }
    } else {
        win_title = std.fmt.bufPrint(&title_buf, "{s} - Internet Explorer", .{effective_target[0..@min(effective_target.len, 96)]}) catch "Internet Explorer";
    }

    const w: i32 = if (kiosk) 1280 else 1024;
    const h: i32 = if (kiosk) 800 else 768;
    _ = rt.presentGuiWindow(win_title, w, h);
    rt.ExitProcess(0);
}
