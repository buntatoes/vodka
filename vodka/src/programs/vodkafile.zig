// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkafile.exe — From-scratch Win32 File Manager.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn printUsage() void {
    rt.println("Vodka Win32 File Manager (vodkafile)");
    rt.println("Usage: vodkafile.exe [--list [directory]] [directory]");
}

fn cStrSlice(buf: []const u8) []const u8 {
    var n: usize = 0;
    while (n < buf.len and buf[n] != 0) : (n += 1) {}
    return buf[0..n];
}

fn printPaddedSize(size: u64) void {
    var num_buf: [32]u8 = undefined;
    const s = std.fmt.bufPrint(&num_buf, "{d}", .{size}) catch return;
    if (s.len < 12) {
        var pad: usize = 12 - s.len;
        while (pad > 0) : (pad -= 1) rt.print(" ");
    }
    rt.print(s);
}

fn listDirectory(dir_in: []const u8) bool {
    var pattern_buf: [512]u8 = @splat(0);
    var dir_clean = dir_in;
    while (dir_clean.len > 1 and (dir_clean[dir_clean.len - 1] == '\\' or dir_clean[dir_clean.len - 1] == '/')) {
        if (dir_clean.len == 3 and dir_clean[1] == ':') break;
        dir_clean = dir_clean[0 .. dir_clean.len - 1];
    }

    const pat_slice = if (dir_clean.len == 0)
        std.fmt.bufPrint(&pattern_buf, "*", .{}) catch return false
    else if (dir_clean[dir_clean.len - 1] == '\\' or dir_clean[dir_clean.len - 1] == '/')
        std.fmt.bufPrint(&pattern_buf, "{s}*", .{dir_clean}) catch return false
    else
        std.fmt.bufPrint(&pattern_buf, "{s}\\*", .{dir_clean}) catch return false;

    if (pat_slice.len >= pattern_buf.len) return false;
    pattern_buf[pat_slice.len] = 0;

    var fdata: rt.Win32FindDataA = std.mem.zeroes(rt.Win32FindDataA);
    const h = rt.FindFirstFileA(@ptrCast(&pattern_buf), &fdata);
    if (h == rt.INVALID_HANDLE_VALUE) {
        rt.eprint("vodkafile: cannot enumerate directory: ");
        rt.eprintln(dir_in);
        return false;
    }
    defer _ = rt.FindClose(h);

    rt.print("Directory of ");
    rt.println(if (dir_clean.len > 0) dir_clean else ".");

    var dir_count: u64 = 0;
    var file_count: u64 = 0;
    var total_bytes: u64 = 0;

    while (true) {
        const name = cStrSlice(&fdata.cFileName);
        const is_dir = (fdata.dwFileAttributes & rt.FILE_ATTRIBUTE_DIRECTORY) != 0;
        if (is_dir) {
            dir_count += 1;
            rt.print("  <DIR>        ");
            rt.println(name);
        } else {
            const sz: u64 = (@as(u64, fdata.nFileSizeHigh) << 32) | @as(u64, fdata.nFileSizeLow);
            file_count += 1;
            total_bytes += sz;
            rt.print("  ");
            printPaddedSize(sz);
            rt.print(" ");
            rt.println(name);
        }
        if (rt.FindNextFileA(h, &fdata) == 0) break;
    }

    rt.print("Summary: ");
    rt.printU64(file_count);
    rt.print(" file(s), ");
    rt.printU64(total_bytes);
    rt.print(" bytes, ");
    rt.printU64(dir_count);
    rt.println(" dir(s)");
    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var target_dir: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--list") or rt.eqlIgnoreCase(arg, "-l")) {
            if (args.next()) |d| target_dir = d;
        } else if (target_dir == null) {
            target_dir = arg;
        }
    }

    var cwd_buf: [512]u8 = @splat(0);
    const dir_to_list = if (target_dir) |d| d else blk: {
        const n = rt.GetCurrentDirectoryA(cwd_buf.len, &cwd_buf);
        if (n > 0 and n < cwd_buf.len) break :blk cwd_buf[0..n];
        break :blk ".";
    };

    const ok = listDirectory(dir_to_list);
    _ = rt.presentGuiWindow("Vodka File Manager", 900, 640);
    rt.ExitProcess(if (ok) 0 else 1);
}
