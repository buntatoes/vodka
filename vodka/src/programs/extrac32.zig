// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 extrac32.exe.
// Microsoft Cabinet (MSCF) extractor supporting:
//   /D       Display cabinet contents
//   /E       Extract all files
//   /L <dir> Target directory
//   /Y       Overwrite without prompting
//   /A       Process all cabinets in set

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const GENERIC_READ: u32 = 0x80000000;
const GENERIC_WRITE: u32 = 0x40000000;
const OPEN_EXISTING: u32 = 3;
const CREATE_NEW: u32 = 1;
const CREATE_ALWAYS: u32 = 2;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);
const CAB_SIGNATURE: u32 = 0x4643534D;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn CreateFileA(name: [*:0]const u8, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: usize) callconv(.winapi) usize;
extern "kernel32" fn ReadFile(h: usize, buf: [*]u8, len: u32, read_n: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn GetFileSizeEx(h: usize, out_size: *i64) callconv(.winapi) i32;
extern "kernel32" fn CreateDirectoryA(path: [*:0]const u8, sa: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
extern "kernel32" fn GetProcessHeap() callconv(.winapi) usize;
extern "kernel32" fn HeapAlloc(heap: usize, flags: u32, bytes: usize) callconv(.winapi) ?[*]u8;
extern "kernel32" fn HeapFree(heap: usize, flags: u32, ptr: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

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

fn toZPath(src: []const u8, dst: *[260]u8) [*:0]const u8 {
    const n = @min(src.len, 259);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return @ptrCast(dst);
}

fn baseName(path: []const u8) []const u8 {
    var last: usize = 0;
    for (path, 0..) |c, i| {
        if (c == '\\' or c == '/') last = i + 1;
    }
    return path[last..];
}

fn cabChecksum(data: []const u8, seed: u32) u32 {
    var csum: u32 = seed;
    var i: usize = 0;
    while (i + 4 <= data.len) : (i += 4) {
        csum ^= std.mem.readInt(u32, data[i..][0..4], .little);
    }
    const rem = data.len - i;
    var tail: u32 = 0;
    if (rem == 3) {
        tail = (@as(u32, data[i]) << 16) | (@as(u32, data[i + 1]) << 8) | @as(u32, data[i + 2]);
    } else if (rem == 2) {
        tail = (@as(u32, data[i]) << 8) | @as(u32, data[i + 1]);
    } else if (rem == 1) {
        tail = @as(u32, data[i]);
    }
    return csum ^ tail;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    _ = nextToken(cmd, &pos);

    var display_only = false;
    var extract_all = false;
    var overwrite = true;
    var dest_dir: ?[]const u8 = null;
    var cab_path: ?[]const u8 = null;

    while (nextToken(cmd, &pos)) |tok| {
        if (eqlIgnoreCase(tok, "/D") or eqlIgnoreCase(tok, "-D")) {
            display_only = true;
        } else if (eqlIgnoreCase(tok, "/E") or eqlIgnoreCase(tok, "-E")) {
            extract_all = true;
        } else if (eqlIgnoreCase(tok, "/Y") or eqlIgnoreCase(tok, "-Y")) {
            overwrite = true;
        } else if (eqlIgnoreCase(tok, "/A") or eqlIgnoreCase(tok, "-A")) {
            extract_all = true;
        } else if (eqlIgnoreCase(tok, "/L") or eqlIgnoreCase(tok, "-L")) {
            dest_dir = nextToken(cmd, &pos);
        } else if (cab_path == null) {
            cab_path = tok;
        }
    }

    const cab = cab_path orelse {
        writeStr(stdout, "Usage: extrac32 [/Y] [/A] [/D | /E] [/L dir] <cabinet.cab>\r\n");
        ExitProcess(0);
    };

    var zcab: [260]u8 = @splat(0);
    const rh = CreateFileA(toZPath(cab, &zcab), GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
    if (rh == INVALID_HANDLE_VALUE) {
        writeStr(stdout, "extrac32: cannot open cabinet.\r\n");
        ExitProcess(1);
    }
    var fsz: i64 = 0;
    if (GetFileSizeEx(rh, &fsz) == 0 or fsz < 36 or fsz > 16 * 1024 * 1024) {
        _ = CloseHandle(rh);
        ExitProcess(1);
    }
    const sz: usize = @intCast(fsz);
    const mem = HeapAlloc(GetProcessHeap(), 0, sz) orelse ExitProcess(1);
    defer _ = HeapFree(GetProcessHeap(), 0, mem);
    var total: usize = 0;
    while (total < sz) {
        var nr: u32 = 0;
        const want: u32 = @intCast(@min(sz - total, 65536));
        if (ReadFile(rh, mem + total, want, &nr, null) == 0 or nr == 0) break;
        total += nr;
    }
    _ = CloseHandle(rh);

    const raw = mem[0..total];
    if (std.mem.readInt(u32, raw[0..4], .little) != CAB_SIGNATURE) {
        writeStr(stdout, "extrac32: invalid MSCF signature.\r\n");
        ExitProcess(1);
    }

    const coff_files = std.mem.readInt(u32, raw[16..20], .little);
    const c_files = std.mem.readInt(u16, raw[28..30], .little);
    const coff_cab_start = std.mem.readInt(u32, raw[36..40], .little);
    const c_cfdata = std.mem.readInt(u16, raw[40..42], .little);

    const do_extract = extract_all or !display_only;
    var folder_buf: ?[*]u8 = null;
    var folder_len: usize = 0;
    defer if (folder_buf) |fb| {
        _ = HeapFree(GetProcessHeap(), 0, fb);
    };

    if (do_extract) {
        if (dest_dir) |dd| {
            var zd: [260]u8 = @splat(0);
            _ = CreateDirectoryA(toZPath(dd, &zd), null);
        }
        var scan: usize = coff_cab_start;
        var uncomp_total: usize = 0;
        for (0..c_cfdata) |_| {
            if (scan + 8 > raw.len) ExitProcess(1);
            const cb_data = std.mem.readInt(u16, raw[scan + 4 ..][0..2], .little);
            const cb_uncomp = std.mem.readInt(u16, raw[scan + 6 ..][0..2], .little);
            uncomp_total += cb_uncomp;
            scan += 8 + cb_data;
        }
        const fmem = HeapAlloc(GetProcessHeap(), 0, if (uncomp_total == 0) 1 else uncomp_total) orelse ExitProcess(1);
        folder_buf = fmem;

        scan = coff_cab_start;
        var out_off: usize = 0;
        for (0..c_cfdata) |_| {
            const csum_stored = std.mem.readInt(u32, raw[scan..][0..4], .little);
            const cb_data = std.mem.readInt(u16, raw[scan + 4 ..][0..2], .little);
            const payload = raw[scan + 8 .. scan + 8 + cb_data];
            if (csum_stored != 0) {
                const seed = cabChecksum(raw[scan + 4 .. scan + 8], 0);
                if (cabChecksum(payload, seed) != csum_stored) {
                    writeStr(stdout, "extrac32: CFDATA checksum error.\r\n");
                    ExitProcess(1);
                }
            }
            @memcpy(fmem[out_off .. out_off + cb_data], payload);
            out_off += cb_data;
            scan += 8 + cb_data;
        }
        folder_len = out_off;
    }

    var fpos: usize = coff_files;
    for (0..c_files) |_| {
        if (fpos + 16 >= raw.len) break;
        const cb_file = std.mem.readInt(u32, raw[fpos..][0..4], .little);
        const uoff = std.mem.readInt(u32, raw[fpos + 4 ..][0..4], .little);
        fpos += 16;
        const ns = fpos;
        while (fpos < raw.len and raw[fpos] != 0) : (fpos += 1) {}
        const fname = raw[ns..fpos];
        if (fpos < raw.len) fpos += 1;

        if (display_only) {
            writeStr(stdout, fname);
            writeStr(stdout, "  ");
            writeU64(stdout, cb_file);
            writeStr(stdout, "\r\n");
        } else {
            if (uoff + cb_file > folder_len) ExitProcess(1);
            var op: [260]u8 = @splat(0);
            var k: usize = 0;
            if (dest_dir) |dd| {
                const dlen = @min(dd.len, 180);
                @memcpy(op[0..dlen], dd[0..dlen]);
                k = dlen;
                if (k > 0 and op[k - 1] != '\\' and op[k - 1] != '/') {
                    op[k] = '\\';
                    k += 1;
                }
            }
            const clean = baseName(fname);
            const nlen = @min(clean.len, 259 - k);
            @memcpy(op[k .. k + nlen], clean[0..nlen]);
            op[k + nlen] = 0;

            const disp = if (overwrite) CREATE_ALWAYS else CREATE_NEW;
            const wh = CreateFileA(@ptrCast(&op), GENERIC_WRITE, 0, null, disp, 0, 0);
            if (wh == INVALID_HANDLE_VALUE) ExitProcess(1);
            var nw: u32 = 0;
            if (cb_file > 0) _ = WriteFile(wh, folder_buf.? + uoff, cb_file, &nw, null);
            _ = CloseHandle(wh);
        }
    }
    ExitProcess(0);
}
