// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 winhlp32.exe
// 32-bit Windows Help Viewer validating .hlp 0x00035F3F header magic,
// internal directory offset, free block list, declared file size, and GUI window.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const HLP_MAGIC: u32 = 0x00035F3F;

var g_hlp_buf: [65536]u8 = undefined;

fn printUsage() void {
    rt.println("Vodka 32-bit Windows Help Viewer");
    rt.println("Usage: winhlp32.exe [-i <topic_id> | -k <keyword> | -n <context_num>] [<file.hlp>]");
}

fn inspectHlp(path: []const u8, topic_id: ?[]const u8, keyword: ?[]const u8, ctx_num: ?u64) bool {
    const data = rt.readFileInto(path, &g_hlp_buf) orelse {
        rt.eprint("winhlp32: unable to open help file: ");
        rt.eprintln(path);
        return false;
    };

    if (data.len < 16) {
        rt.eprintln("winhlp32: file too small to contain .hlp header (expected >= 16 bytes)");
        return false;
    }

    const magic = std.mem.readInt(u32, data[0..4], .little);
    var buf: [160]u8 = undefined;
    if (magic != HLP_MAGIC) {
        rt.eprintln(std.fmt.bufPrint(&buf, "winhlp32: invalid .hlp magic 0x{x:0>8} (expected 0x00035F3F)", .{magic}) catch "winhlp32: invalid .hlp magic");
        return false;
    }

    const dir_start = std.mem.readInt(u32, data[4..8], .little);
    const first_free = std.mem.readInt(u32, data[8..12], .little);
    const entire_size = std.mem.readInt(u32, data[12..16], .little);

    rt.print("Windows Help File: ");
    rt.println(path);
    rt.println(std.fmt.bufPrint(&buf, "  Header Magic     : 0x{x:0>8} (Valid WinHelp)", .{magic}) catch "  Header Magic     : 0x00035F3F");
    rt.println(std.fmt.bufPrint(&buf, "  Directory Offset : 0x{x:0>8} ({d})", .{ dir_start, dir_start }) catch "  Directory Offset : 0");
    rt.println(std.fmt.bufPrint(&buf, "  First Free Block : 0x{x:0>8}", .{first_free}) catch "  First Free Block : 0xFFFFFFFF");
    rt.println(std.fmt.bufPrint(&buf, "  Declared Size    : {d} bytes", .{entire_size}) catch "  Declared Size    : 0 bytes");
    rt.println(std.fmt.bufPrint(&buf, "  Bytes Read       : {d} bytes", .{data.len}) catch "  Bytes Read       : 0 bytes");

    if (dir_start >= 16 and dir_start + 9 <= data.len) {
        const dir_off: usize = @intCast(dir_start);
        const reserved_space = std.mem.readInt(u32, data[dir_off..][0..4], .little);
        const used_space = std.mem.readInt(u32, data[dir_off + 4 ..][0..4], .little);
        rt.println(std.fmt.bufPrint(&buf, "  Directory Block  : reserved={d} bytes, used={d} bytes", .{ reserved_space, used_space }) catch "  Directory Block  : present");
    }

    if (topic_id) |tid| {
        rt.print("  Topic ID         : ");
        rt.println(tid);
    }
    if (keyword) |kw| {
        rt.print("  Keyword          : ");
        rt.println(kw);
    }
    if (ctx_num) |cn| {
        rt.print("  Context Number   : ");
        rt.printU64(cn);
        rt.println("");
    }
    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var topic_id: ?[]const u8 = null;
    var keyword: ?[]const u8 = null;
    var ctx_num: ?u64 = null;
    var hlp_path: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-i") or rt.eqlIgnoreCase(arg, "/i")) {
            topic_id = it.next();
        } else if (rt.eqlIgnoreCase(arg, "-k") or rt.eqlIgnoreCase(arg, "/k")) {
            keyword = it.next();
        } else if (rt.eqlIgnoreCase(arg, "-n") or rt.eqlIgnoreCase(arg, "/n")) {
            if (it.next()) |n_str| ctx_num = rt.parseU64(n_str);
        } else if (rt.eqlIgnoreCase(arg, "-g") or rt.eqlIgnoreCase(arg, "-x")) {
            // Standard legacy display flags accepted
        } else if (hlp_path == null) {
            hlp_path = arg;
        }
    }

    if (hlp_path) |path| {
        if (!inspectHlp(path, topic_id, keyword, ctx_num)) {
            rt.ExitProcess(1);
        }
        var title_buf: [128]u8 = undefined;
        const title = std.fmt.bufPrint(&title_buf, "Windows Help - {s}", .{path}) catch "Windows Help";
        _ = rt.presentGuiWindow(title, 820, 600);
        rt.ExitProcess(0);
    }

    rt.println("Vodka 32-bit Windows Help Viewer (.hlp)");
    _ = rt.presentGuiWindow("Windows Help", 820, 600);
    rt.ExitProcess(0);
}
