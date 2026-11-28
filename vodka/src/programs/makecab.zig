// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 makecab.exe.
// Real Microsoft Cabinet (MSCF) builder supporting:
//   makecab <source> [destination.cab]
//   makecab /F <directive.ddf>

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const GENERIC_READ: u32 = 0x80000000;
const GENERIC_WRITE: u32 = 0x40000000;
const OPEN_EXISTING: u32 = 3;
const CREATE_ALWAYS: u32 = 2;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);
const CAB_SIGNATURE: u32 = 0x4643534D;
const CFDATA_BLOCK_MAX: usize = 32768;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn CreateFileA(name: [*:0]const u8, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: usize) callconv(.winapi) usize;
extern "kernel32" fn ReadFile(h: usize, buf: [*]u8, len: u32, read_n: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn GetFileSizeEx(h: usize, out_size: *i64) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
extern "kernel32" fn GetProcessHeap() callconv(.winapi) usize;
extern "kernel32" fn HeapAlloc(heap: usize, flags: u32, bytes: usize) callconv(.winapi) ?[*]u8;
extern "kernel32" fn HeapFree(heap: usize, flags: u32, ptr: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn writeStr(h: usize, s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(h, s.ptr, @intCast(s.len), &w, null);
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

fn readWholeFile(path: []const u8, out_len: *usize) ?[*]u8 {
    var z: [260]u8 = @splat(0);
    const h = CreateFileA(toZPath(path, &z), GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
    if (h == INVALID_HANDLE_VALUE) return null;
    defer _ = CloseHandle(h);
    var fsz: i64 = 0;
    if (GetFileSizeEx(h, &fsz) == 0 or fsz < 0 or fsz > 16 * 1024 * 1024) return null;
    const sz: usize = @intCast(fsz);
    const mem = HeapAlloc(GetProcessHeap(), 0, if (sz == 0) 1 else sz) orelse return null;
    var total: usize = 0;
    while (total < sz) {
        var nr: u32 = 0;
        const want: u32 = @intCast(@min(sz - total, 65536));
        if (ReadFile(h, mem + total, want, &nr, null) == 0 or nr == 0) break;
        total += nr;
    }
    out_len.* = total;
    return mem;
}

fn buildCabinet(stdout: usize, cab_path: []const u8, files: []const []const u8) u32 {
    if (files.len == 0 or files.len > 64) {
        writeStr(stdout, "MakeCAB: no input files specified.\r\n");
        return 1;
    }
    var ptrs: [64]?[*]u8 = @splat(null);
    var lens: [64]usize = @splat(0);
    defer {
        for (0..files.len) |i| {
            if (ptrs[i]) |p| _ = HeapFree(GetProcessHeap(), 0, p);
        }
    }

    var total_payload: usize = 0;
    var cffile_bytes: usize = 0;
    for (files, 0..) |f, i| {
        var flen: usize = 0;
        ptrs[i] = readWholeFile(f, &flen) orelse {
            writeStr(stdout, "MakeCAB: cannot read source file.\r\n");
            return 1;
        };
        lens[i] = flen;
        total_payload += flen;
        cffile_bytes += 16 + baseName(f).len + 1;
    }

    const num_blocks: usize = if (total_payload == 0) 1 else (total_payload + CFDATA_BLOCK_MAX - 1) / CFDATA_BLOCK_MAX;
    const coff_files: u32 = 44;
    const coff_data: u32 = coff_files + @as(u32, @intCast(cffile_bytes));
    const total_size: u32 = coff_data + @as(u32, @intCast(num_blocks * 8 + total_payload));

    var zcab: [260]u8 = @splat(0);
    const wh = CreateFileA(toZPath(cab_path, &zcab), GENERIC_WRITE, 0, null, CREATE_ALWAYS, 0, 0);
    if (wh == INVALID_HANDLE_VALUE) {
        writeStr(stdout, "MakeCAB: cannot create cabinet file.\r\n");
        return 1;
    }
    defer _ = CloseHandle(wh);

    var nw: u32 = 0;
    var hdr: [36]u8 = @splat(0);
    std.mem.writeInt(u32, hdr[0..4], CAB_SIGNATURE, .little);
    std.mem.writeInt(u32, hdr[8..12], total_size, .little);
    std.mem.writeInt(u32, hdr[16..20], coff_files, .little);
    hdr[24] = 3;
    hdr[25] = 1;
    std.mem.writeInt(u16, hdr[26..28], 1, .little);
    std.mem.writeInt(u16, hdr[28..30], @intCast(files.len), .little);
    std.mem.writeInt(u16, hdr[32..34], 0x4321, .little);
    _ = WriteFile(wh, &hdr, hdr.len, &nw, null);

    var fld: [8]u8 = @splat(0);
    std.mem.writeInt(u32, fld[0..4], coff_data, .little);
    std.mem.writeInt(u16, fld[4..6], @intCast(num_blocks), .little);
    _ = WriteFile(wh, &fld, fld.len, &nw, null);

    var uoff: u32 = 0;
    for (files, 0..) |f, i| {
        var fe: [16]u8 = @splat(0);
        std.mem.writeInt(u32, fe[0..4], @intCast(lens[i]), .little);
        std.mem.writeInt(u32, fe[4..8], uoff, .little);
        std.mem.writeInt(u16, fe[10..12], 0x5A21, .little);
        std.mem.writeInt(u16, fe[14..16], 0x20, .little);
        _ = WriteFile(wh, &fe, fe.len, &nw, null);
        const bn = baseName(f);
        _ = WriteFile(wh, bn.ptr, @intCast(bn.len), &nw, null);
        const nul = [1]u8{0};
        _ = WriteFile(wh, &nul, 1, &nw, null);
        uoff += @intCast(lens[i]);
    }

    const merged = HeapAlloc(GetProcessHeap(), 0, if (total_payload == 0) 1 else total_payload) orelse return 1;
    defer _ = HeapFree(GetProcessHeap(), 0, merged);
    var mpos: usize = 0;
    for (0..files.len) |i| {
        if (lens[i] > 0) {
            @memcpy(merged[mpos .. mpos + lens[i]], ptrs[i].?[0..lens[i]]);
            mpos += lens[i];
        }
    }

    var boff: usize = 0;
    for (0..num_blocks) |_| {
        const chunk_len = @min(total_payload - boff, CFDATA_BLOCK_MAX);
        const chunk = merged[boff .. boff + chunk_len];
        var dhdr: [8]u8 = @splat(0);
        std.mem.writeInt(u16, dhdr[4..6], @intCast(chunk_len), .little);
        std.mem.writeInt(u16, dhdr[6..8], @intCast(chunk_len), .little);
        const seed = cabChecksum(dhdr[4..8], 0);
        std.mem.writeInt(u32, dhdr[0..4], cabChecksum(chunk, seed), .little);
        _ = WriteFile(wh, &dhdr, dhdr.len, &nw, null);
        if (chunk_len > 0) _ = WriteFile(wh, chunk.ptr, @intCast(chunk_len), &nw, null);
        boff += chunk_len;
    }

    writeStr(stdout, "100.00% - Created ");
    writeStr(stdout, cab_path);
    writeStr(stdout, "\r\n");
    return 0;
}

fn trimLine(s: []const u8) []const u8 {
    var a: usize = 0;
    var b: usize = s.len;
    while (a < b and (s[a] == ' ' or s[a] == '\t' or s[a] == '\r')) : (a += 1) {}
    while (b > a and (s[b - 1] == ' ' or s[b - 1] == '\t' or s[b - 1] == '\r')) : (b -= 1) {}
    return s[a..b];
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    _ = nextToken(cmd, &pos);

    const first = nextToken(cmd, &pos) orelse {
        writeStr(stdout, "Usage: makecab <source> [destination.cab] | makecab /F <directives.ddf>\r\n");
        ExitProcess(0);
    };

    if (eqlIgnoreCase(first, "/F") or eqlIgnoreCase(first, "-F")) {
        const ddf_path = nextToken(cmd, &pos) orelse ExitProcess(1);
        var ddf_len: usize = 0;
        const ddf_ptr = readWholeFile(ddf_path, &ddf_len) orelse {
            writeStr(stdout, "MakeCAB: cannot open DDF directive file.\r\n");
            ExitProcess(1);
        };
        defer _ = HeapFree(GetProcessHeap(), 0, ddf_ptr);
        const ddf = ddf_ptr[0..ddf_len];

        var out_cab: []const u8 = "1.cab";
        var files: [64][]const u8 = undefined;
        var nf: usize = 0;

        var start: usize = 0;
        while (start < ddf.len) {
            var end = start;
            while (end < ddf.len and ddf[end] != '\n') : (end += 1) {}
            const line = trimLine(ddf[start..end]);
            start = if (end < ddf.len) end + 1 else ddf.len;
            if (line.len == 0 or line[0] == ';') continue;
            if (line[0] == '.') {
                // Parse `.Set CabinetNameTemplate=foo.cab`
                if (std.mem.indexOfScalar(u8, line, '=')) |eq| {
                    const key = trimLine(line[1..eq]);
                    const val = trimLine(line[eq + 1 ..]);
                    if (std.mem.indexOf(u8, key, "CabinetNameTemplate") != null and val.len > 0) {
                        out_cab = val;
                    }
                }
            } else if (nf < files.len) {
                var fpath = line;
                if (fpath.len >= 2 and fpath[0] == '"' and fpath[fpath.len - 1] == '"') {
                    fpath = fpath[1 .. fpath.len - 1];
                }
                files[nf] = fpath;
                nf += 1;
            }
        }
        ExitProcess(buildCabinet(stdout, out_cab, files[0..nf]));
    }

    var dst_buf: [260]u8 = @splat(0);
    var dst_slice: []const u8 = undefined;
    if (nextToken(cmd, &pos)) |d| {
        dst_slice = d;
    } else {
        const n = @min(first.len, 255);
        @memcpy(dst_buf[0..n], first[0..n]);
        if (n > 0) {
            dst_buf[n - 1] = '_';
            dst_slice = dst_buf[0..n];
        } else {
            dst_slice = "out.cab";
        }
    }
    const single = [1][]const u8{first};
    ExitProcess(buildCabinet(stdout, dst_slice, &single));
}
