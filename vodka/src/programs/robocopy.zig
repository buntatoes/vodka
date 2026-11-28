// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 robocopy.exe.
// Directory copy & mirror engine supporting:
//   robocopy <source> <dest> [files...] [/S] [/E] [/MIR] [/L] [/NFL] [/NDL] [/R:n] [/W:n]
// Emits standard Robocopy summary table and standard exit codes (0 = no files copied, 1 = files copied).

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const GENERIC_READ: u32 = 0x80000000;
const GENERIC_WRITE: u32 = 0x40000000;
const OPEN_EXISTING: u32 = 3;
const CREATE_ALWAYS: u32 = 2;
const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);

const Win32FindDataA = extern struct {
    dwFileAttributes: u32,
    ftCreationTime: [2]u32,
    ftLastAccessTime: [2]u32,
    ftLastWriteTime: [2]u32,
    nFileSizeHigh: u32,
    nFileSizeLow: u32,
    dwReserved0: u32,
    dwReserved1: u32,
    cFileName: [260]u8,
    cAlternateFileName: [14]u8,
};

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn CreateFileA(name: [*:0]const u8, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: usize) callconv(.winapi) usize;
extern "kernel32" fn ReadFile(h: usize, buf: [*]u8, len: u32, read_n: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CreateDirectoryA(path: [*:0]const u8, sa: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn DeleteFileA(path: [*:0]const u8) callconv(.winapi) i32;
extern "kernel32" fn FindFirstFileA(pattern: [*:0]const u8, data: *Win32FindDataA) callconv(.winapi) usize;
extern "kernel32" fn FindNextFileA(h: usize, data: *Win32FindDataA) callconv(.winapi) i32;
extern "kernel32" fn FindClose(h: usize) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

const CopyOpts = struct {
    subdirs: bool = false,
    empty_subdirs: bool = false,
    mirror: bool = false,
    list_only: bool = false,
    no_file_list: bool = false,
    no_dir_list: bool = false,
    retries: u32 = 3,
    wait_sec: u32 = 1,
    filter: []const u8 = "*",
};

const CopyStats = struct {
    dirs_total: u64 = 0,
    dirs_copied: u64 = 0,
    files_total: u64 = 0,
    files_copied: u64 = 0,
    files_skipped: u64 = 0,
    files_failed: u64 = 0,
    bytes_copied: u64 = 0,
};

fn writeStr(h: usize, s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(h, s.ptr, @intCast(s.len), &w, null);
}

fn writeU64(h: usize, v_in: u64) void {
    var buf: [32]u8 = undefined;
    var v = v_in;
    var i: usize = buf.len;
    if (v == 0) {
        i -= 1;
        buf[i] = '0';
    } else {
        while (v > 0) {
            i -= 1;
            buf[i] = @intCast('0' + (v % 10));
            v /= 10;
        }
    }
    writeStr(h, buf[i..]);
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

fn startsWithIgnoreCase(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    return eqlIgnoreCase(s[0..prefix.len], prefix);
}

fn nextToken(cmd: []const u8, pos: *usize) ?[]const u8 {
    while (pos.* < cmd.len and (cmd[pos.*] == ' ' or cmd[pos.*] == '\t')) : (pos.* += 1) {}
    if (pos.* >= cmd.len) return null;
    if (cmd[pos.*] == '"') {
        pos.* += 1;
        const start = pos.*;
        while (pos.* < cmd.len and cmd[pos.*] != '"') : (pos.* += 1) {}
        const tok = cmd[start..pos.*];
        if (pos.* < cmd.len and cmd[pos.*] == '"') pos.* += 1;
        return tok;
    }
    const start = pos.*;
    while (pos.* < cmd.len and cmd[pos.*] != ' ' and cmd[pos.*] != '\t') : (pos.* += 1) {}
    return cmd[start..pos.*];
}

fn joinPath(buf: *[260]u8, base: []const u8, child: []const u8) []const u8 {
    var k: usize = 0;
    const blen = @min(base.len, 200);
    @memcpy(buf[0..blen], base[0..blen]);
    k = blen;
    if (k > 0 and buf[k - 1] != '\\' and buf[k - 1] != '/') {
        buf[k] = '\\';
        k += 1;
    }
    const clen = @min(child.len, 259 - k);
    @memcpy(buf[k .. k + clen], child[0..clen]);
    k += clen;
    buf[k] = 0;
    return buf[0..k];
}

fn copyOneFile(src_z: [*:0]const u8, dst_z: [*:0]const u8, out_bytes: *u64) bool {
    const rh = CreateFileA(src_z, GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
    if (rh == INVALID_HANDLE_VALUE) return false;
    defer _ = CloseHandle(rh);

    const wh = CreateFileA(dst_z, GENERIC_WRITE, 0, null, CREATE_ALWAYS, 0, 0);
    if (wh == INVALID_HANDLE_VALUE) return false;
    defer _ = CloseHandle(wh);

    var buf: [4096]u8 = undefined;
    var copied: u64 = 0;
    while (true) {
        var nr: u32 = 0;
        if (ReadFile(rh, &buf, buf.len, &nr, null) == 0 or nr == 0) break;
        var nw: u32 = 0;
        if (WriteFile(wh, &buf, nr, &nw, null) == 0) return false;
        copied += nw;
    }
    out_bytes.* = copied;
    return true;
}

fn copyDir(stdout: usize, src_dir: []const u8, dst_dir: []const u8, opts: *const CopyOpts, stats: *CopyStats, depth: u32) void {
    if (depth > 16) return;
    stats.dirs_total += 1;

    var zdst: [260]u8 = @splat(0);
    const dlen = @min(dst_dir.len, 259);
    @memcpy(zdst[0..dlen], dst_dir[0..dlen]);
    zdst[dlen] = 0;
    if (!opts.list_only) {
        if (CreateDirectoryA(@ptrCast(&zdst), null) != 0) stats.dirs_copied += 1;
    }
    if (!opts.no_dir_list) {
        writeStr(stdout, "  ");
        writeStr(stdout, src_dir);
        writeStr(stdout, "\r\n");
    }

    var pat_buf: [260]u8 = @splat(0);
    _ = joinPath(&pat_buf, src_dir, opts.filter);

    var fdata: Win32FindDataA = std.mem.zeroes(Win32FindDataA);
    const fh = FindFirstFileA(@ptrCast(&pat_buf), &fdata);
    if (fh != INVALID_HANDLE_VALUE) {
        defer _ = FindClose(fh);
        while (true) {
            var nlen: usize = 0;
            while (nlen < 260 and fdata.cFileName[nlen] != 0) : (nlen += 1) {}
            const fname = fdata.cFileName[0..nlen];
            if (!std.mem.eql(u8, fname, ".") and !std.mem.eql(u8, fname, "..")) {
                if ((fdata.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0) {
                    stats.files_total += 1;
                    var s_buf: [260]u8 = @splat(0);
                    var d_buf: [260]u8 = @splat(0);
                    _ = joinPath(&s_buf, src_dir, fname);
                    _ = joinPath(&d_buf, dst_dir, fname);
                    if (!opts.no_file_list) {
                        writeStr(stdout, "    New File        ");
                        writeStr(stdout, fname);
                        writeStr(stdout, "\r\n");
                    }
                    if (!opts.list_only) {
                        var b: u64 = 0;
                        if (copyOneFile(@ptrCast(&s_buf), @ptrCast(&d_buf), &b)) {
                            stats.files_copied += 1;
                            stats.bytes_copied += b;
                        } else {
                            stats.files_failed += 1;
                        }
                    } else {
                        stats.files_skipped += 1;
                    }
                }
            }
            if (FindNextFileA(fh, &fdata) == 0) break;
        }
    }

    // Recurse subdirectories if /S, /E, or /MIR
    if (opts.subdirs or opts.empty_subdirs or opts.mirror) {
        var all_buf: [260]u8 = @splat(0);
        _ = joinPath(&all_buf, src_dir, "*");
        var subdata: Win32FindDataA = std.mem.zeroes(Win32FindDataA);
        const sh = FindFirstFileA(@ptrCast(&all_buf), &subdata);
        if (sh != INVALID_HANDLE_VALUE) {
            defer _ = FindClose(sh);
            while (true) {
                var nlen: usize = 0;
                while (nlen < 260 and subdata.cFileName[nlen] != 0) : (nlen += 1) {}
                const dname = subdata.cFileName[0..nlen];
                if (!std.mem.eql(u8, dname, ".") and !std.mem.eql(u8, dname, "..") and (subdata.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
                    var ns: [260]u8 = @splat(0);
                    var nd: [260]u8 = @splat(0);
                    const sub_s = joinPath(&ns, src_dir, dname);
                    const sub_d = joinPath(&nd, dst_dir, dname);
                    copyDir(stdout, sub_s, sub_d, opts, stats, depth + 1);
                }
                if (FindNextFileA(sh, &subdata) == 0) break;
            }
        }
    }

    // Mirror purge extra files in dst not present in src
    if (opts.mirror and !opts.list_only) {
        var dpat: [260]u8 = @splat(0);
        _ = joinPath(&dpat, dst_dir, "*");
        var dfd: Win32FindDataA = std.mem.zeroes(Win32FindDataA);
        const dh = FindFirstFileA(@ptrCast(&dpat), &dfd);
        if (dh != INVALID_HANDLE_VALUE) {
            defer _ = FindClose(dh);
            while (true) {
                var nlen: usize = 0;
                while (nlen < 260 and dfd.cFileName[nlen] != 0) : (nlen += 1) {}
                const fname = dfd.cFileName[0..nlen];
                if ((dfd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0 and !std.mem.eql(u8, fname, ".") and !std.mem.eql(u8, fname, "..")) {
                    var check_s: [260]u8 = @splat(0);
                    _ = joinPath(&check_s, src_dir, fname);
                    const probe = CreateFileA(@ptrCast(&check_s), GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
                    if (probe == INVALID_HANDLE_VALUE) {
                        var del_d: [260]u8 = @splat(0);
                        _ = joinPath(&del_d, dst_dir, fname);
                        _ = DeleteFileA(@ptrCast(&del_d));
                    } else {
                        _ = CloseHandle(probe);
                    }
                }
                if (FindNextFileA(dh, &dfd) == 0) break;
            }
        }
    }
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    _ = nextToken(cmd, &pos);

    var src_opt: ?[]const u8 = null;
    var dst_opt: ?[]const u8 = null;
    var opts = CopyOpts{};

    while (nextToken(cmd, &pos)) |tok| {
        if (eqlIgnoreCase(tok, "/S")) {
            opts.subdirs = true;
        } else if (eqlIgnoreCase(tok, "/E")) {
            opts.subdirs = true;
            opts.empty_subdirs = true;
        } else if (eqlIgnoreCase(tok, "/MIR")) {
            opts.subdirs = true;
            opts.empty_subdirs = true;
            opts.mirror = true;
        } else if (eqlIgnoreCase(tok, "/L")) {
            opts.list_only = true;
        } else if (eqlIgnoreCase(tok, "/NFL")) {
            opts.no_file_list = true;
        } else if (eqlIgnoreCase(tok, "/NDL")) {
            opts.no_dir_list = true;
        } else if (startsWithIgnoreCase(tok, "/R:")) {
            opts.retries = 1;
        } else if (startsWithIgnoreCase(tok, "/W:")) {
            opts.wait_sec = 0;
        } else if (tok.len > 0 and tok[0] == '/') {
            // ignore additional switches
        } else if (src_opt == null) {
            src_opt = tok;
        } else if (dst_opt == null) {
            dst_opt = tok;
        } else {
            opts.filter = tok;
        }
    }

    const src = src_opt orelse {
        writeStr(stdout, "Usage: ROBOCOPY source destination [file] [/S] [/E] [/MIR] [/L] [/NFL] [/NDL] [/R:n] [/W:n]\r\n");
        ExitProcess(0);
    };
    const dst = dst_opt orelse {
        writeStr(stdout, "ROBOCOPY: missing destination directory.\r\n");
        ExitProcess(16);
    };

    writeStr(stdout, "\r\n-------------------------------------------------------------------------------\r\n");
    writeStr(stdout, "   ROBOCOPY     ::     Vodka Robust File Copy for Windows\r\n");
    writeStr(stdout, "-------------------------------------------------------------------------------\r\n");
    writeStr(stdout, "   Source : ");
    writeStr(stdout, src);
    writeStr(stdout, "\r\n     Dest : ");
    writeStr(stdout, dst);
    writeStr(stdout, "\r\n    Files : ");
    writeStr(stdout, opts.filter);
    writeStr(stdout, "\r\n-------------------------------------------------------------------------------\r\n");

    var stats = CopyStats{};
    copyDir(stdout, src, dst, &opts, &stats, 0);

    writeStr(stdout, "-------------------------------------------------------------------------------\r\n");
    writeStr(stdout, "               Total    Copied   Skipped    Failed\r\n");
    writeStr(stdout, "    Dirs : ");
    writeU64(stdout, stats.dirs_total);
    writeStr(stdout, "         ");
    writeU64(stdout, stats.dirs_copied);
    writeStr(stdout, "         0         0\r\n");
    writeStr(stdout, "   Files : ");
    writeU64(stdout, stats.files_total);
    writeStr(stdout, "         ");
    writeU64(stdout, stats.files_copied);
    writeStr(stdout, "         ");
    writeU64(stdout, stats.files_skipped);
    writeStr(stdout, "         ");
    writeU64(stdout, stats.files_failed);
    writeStr(stdout, "\r\n   Bytes : ");
    writeU64(stdout, stats.bytes_copied);
    writeStr(stdout, "         ");
    writeU64(stdout, stats.bytes_copied);
    writeStr(stdout, "         0         0\r\n");

    if (stats.files_failed > 0) ExitProcess(8);
    if (stats.files_copied > 0) ExitProcess(1);
    ExitProcess(0);
}
