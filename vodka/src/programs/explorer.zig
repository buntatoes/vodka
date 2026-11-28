// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 explorer.exe
// Windows Explorer & Virtual Desktop Shell supporting /desktop=<name>,<WxH>,
// /root,<path>, /select,<path>, /e, /n, directory enumeration, child command
// execution, and interactive GUI window presentation.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn printUsage() void {
    rt.println("Vodka Windows Explorer");
    rt.println("Usage: explorer.exe [/desktop=<name>[,<WxH>] [cmd]] [/root,<path>] [/select,<path>] [/e] [/n] [<path>]");
}

fn parseDesktopSpec(spec: []const u8, name_out: *[]const u8, w_out: *i32, h_out: *i32) void {
    if (std.mem.indexOfScalar(u8, spec, ',')) |comma| {
        name_out.* = spec[0..comma];
        const dims = spec[comma + 1 ..];
        const x_idx = std.mem.indexOfAny(u8, dims, "xX");
        if (x_idx) |xi| {
            if (rt.parseU64(dims[0..xi])) |wv| {
                if (wv >= 320 and wv <= 7680) w_out.* = @intCast(wv);
            }
            if (rt.parseU64(dims[xi + 1 ..])) |hv| {
                if (hv >= 200 and hv <= 4320) h_out.* = @intCast(hv);
            }
        }
    } else {
        name_out.* = spec;
    }
    if (name_out.*.len == 0) name_out.* = "default";
}

fn parentDirectory(path: []const u8) []const u8 {
    var i: usize = path.len;
    while (i > 0) {
        i -= 1;
        if (path[i] == '\\' or path[i] == '/') {
            if (i == 2 and path[1] == ':') return path[0..3];
            if (i == 0) return path[0..1];
            return path[0..i];
        }
    }
    return ".";
}

fn baseName(path: []const u8) []const u8 {
    var i: usize = path.len;
    while (i > 0) {
        i -= 1;
        if (path[i] == '\\' or path[i] == '/') {
            return path[i + 1 ..];
        }
    }
    return path;
}

fn listDirectory(dir_path: []const u8, highlight_name: ?[]const u8) bool {
    var pattern_buf: [520]u8 = @splat(0);
    var len: usize = 0;
    const base_len = @min(dir_path.len, 512);
    @memcpy(pattern_buf[0..base_len], dir_path[0..base_len]);
    len = base_len;
    if (len > 0 and pattern_buf[len - 1] != '\\' and pattern_buf[len - 1] != '/') {
        pattern_buf[len] = '\\';
        len += 1;
    }
    pattern_buf[len] = '*';
    len += 1;
    pattern_buf[len] = 0;

    var fd: rt.Win32FindDataA = undefined;
    const h = rt.FindFirstFileA(@ptrCast(&pattern_buf), &fd);
    if (h == rt.INVALID_HANDLE_VALUE) {
        rt.eprint("explorer: unable to enumerate directory: ");
        rt.eprintln(dir_path);
        return false;
    }
    defer _ = rt.FindClose(h);

    rt.print("Directory of ");
    rt.println(dir_path);
    rt.println("");

    var dir_count: u64 = 0;
    var file_count: u64 = 0;
    var total_bytes: u64 = 0;

    while (true) {
        var name_len: usize = 0;
        while (name_len < fd.cFileName.len and fd.cFileName[name_len] != 0) : (name_len += 1) {}
        const name = fd.cFileName[0..name_len];
        const is_dir = (fd.dwFileAttributes & rt.FILE_ATTRIBUTE_DIRECTORY) != 0;
        const size: u64 = (@as(u64, fd.nFileSizeHigh) << 32) | @as(u64, fd.nFileSizeLow);
        const selected = if (highlight_name) |hl| rt.eqlIgnoreCase(name, hl) else false;

        if (selected) rt.print("* ") else rt.print("  ");
        if (is_dir) {
            dir_count += 1;
            rt.print("<DIR>          ");
        } else {
            file_count += 1;
            total_bytes += size;
            var sz_buf: [24]u8 = undefined;
            const sz_str = std.fmt.bufPrint(&sz_buf, "{d:>12}   ", .{size}) catch "           0   ";
            rt.print(sz_str);
        }
        rt.println(name);

        if (rt.FindNextFileA(h, &fd) == 0) break;
    }

    rt.println("");
    rt.print("  ");
    rt.printU64(file_count);
    rt.print(" File(s)  ");
    rt.printU64(total_bytes);
    rt.println(" bytes");
    rt.print("  ");
    rt.printU64(dir_count);
    rt.println(" Dir(s)");
    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var desktop_mode = false;
    var desktop_name: []const u8 = "default";
    var desktop_w: i32 = 1024;
    var desktop_h: i32 = 768;
    var explore_pane = false;
    var new_window = false;
    var root_path: ?[]const u8 = null;
    var select_path: ?[]const u8 = null;
    var target_path: ?[]const u8 = null;
    var child_cmd_buf: [1024]u8 = @splat(0);
    var child_cmd_len: usize = 0;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.startsWithIgnoreCase(arg, "/desktop=")) {
            desktop_mode = true;
            parseDesktopSpec(arg["/desktop=".len..], &desktop_name, &desktop_w, &desktop_h);
            const rem = it.rest();
            if (rem.len > 0) {
                const n = @min(rem.len, child_cmd_buf.len - 1);
                @memcpy(child_cmd_buf[0..n], rem[0..n]);
                child_cmd_len = n;
            }
            break;
        } else if (rt.eqlIgnoreCase(arg, "/desktop")) {
            desktop_mode = true;
            if (it.next()) |spec| {
                parseDesktopSpec(spec, &desktop_name, &desktop_w, &desktop_h);
            }
        } else if (rt.startsWithIgnoreCase(arg, "/root,")) {
            root_path = arg["/root,".len..];
        } else if (rt.eqlIgnoreCase(arg, "/root")) {
            root_path = it.next();
        } else if (rt.startsWithIgnoreCase(arg, "/select,")) {
            select_path = arg["/select,".len..];
        } else if (rt.eqlIgnoreCase(arg, "/select")) {
            select_path = it.next();
        } else if (rt.eqlIgnoreCase(arg, "/e") or rt.eqlIgnoreCase(arg, "/e,")) {
            explore_pane = true;
        } else if (rt.eqlIgnoreCase(arg, "/n") or rt.eqlIgnoreCase(arg, "/n,")) {
            new_window = true;
        } else if (rt.eqlIgnoreCase(arg, "/separate")) {
            new_window = true;
        } else if (arg.len > 0 and arg[0] == ',') {
            if (arg.len > 1) target_path = arg[1..];
        } else {
            target_path = arg;
        }
    }

    if (desktop_mode) {
        var title_buf: [128]u8 = undefined;
        const title = std.fmt.bufPrint(&title_buf, "Vodka Desktop - {s} ({d}x{d})", .{
            desktop_name,
            desktop_w,
            desktop_h,
        }) catch "Vodka Virtual Desktop";
        rt.println(title);
        _ = rt.presentGuiWindow(title, desktop_w, desktop_h);
        if (child_cmd_len > 0) {
            const rc = rt.runChildProcess(child_cmd_buf[0..child_cmd_len]);
            rt.ExitProcess(rc);
        }
        rt.ExitProcess(0);
    }

    var cwd_buf: [512]u8 = @splat(0);
    const cwd_len = rt.GetCurrentDirectoryA(cwd_buf.len, &cwd_buf);
    const cwd: []const u8 = if (cwd_len > 0 and cwd_len < cwd_buf.len) cwd_buf[0..cwd_len] else ".";

    var highlight: ?[]const u8 = null;
    var enum_dir: []const u8 = cwd;

    if (select_path) |sp| {
        if (!rt.fileExists(sp)) {
            rt.eprint("explorer: selected path not found: ");
            rt.eprintln(sp);
            rt.ExitProcess(1);
        }
        highlight = baseName(sp);
        enum_dir = parentDirectory(sp);
    } else if (root_path) |rp| {
        enum_dir = rp;
    } else if (target_path) |tp| {
        enum_dir = tp;
    }

    rt.print("Vodka Explorer");
    if (explore_pane) rt.print(" [Tree View]");
    if (new_window) rt.print(" [New Window]");
    rt.println("");

    var path_z: [520]u8 = @splat(0);
    const attrs = rt.GetFileAttributesA(rt.copyZ(&path_z, enum_dir));
    if (attrs == rt.INVALID_FILE_ATTRIBUTES) {
        rt.eprint("explorer: path not found: ");
        rt.eprintln(enum_dir);
        rt.ExitProcess(1);
    }

    if ((attrs & rt.FILE_ATTRIBUTE_DIRECTORY) != 0) {
        if (!listDirectory(enum_dir, highlight)) {
            rt.ExitProcess(1);
        }
    } else {
        rt.print("File: ");
        rt.println(enum_dir);
    }

    var win_title_buf: [128]u8 = undefined;
    const win_title = std.fmt.bufPrint(&win_title_buf, "File Explorer - {s}", .{enum_dir}) catch "File Explorer";
    _ = rt.presentGuiWindow(win_title, 960, 640);
    rt.ExitProcess(0);
}
