// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 cabarc.exe.
// Real Microsoft Cabinet (MSCF 0x4643534D) archive tool supporting:
//   cabarc L <archive.cab>               List archive contents
//   cabarc X <archive.cab> [dest_dir]    Extract files (with CFDATA checksum check)
//   cabarc N <archive.cab> <files...>    Create uncompressed MSCF cabinet

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const GENERIC_READ: u32 = 0x80000000;
const GENERIC_WRITE: u32 = 0x40000000;
const OPEN_EXISTING: u32 = 3;
const CREATE_ALWAYS: u32 = 2;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);
const CAB_SIGNATURE: u32 = 0x4643534D; // "MSCF"
const MAX_CAB_BYTES: usize = 16 * 1024 * 1024;
const CFDATA_BLOCK_MAX: usize = 32768;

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

/// Standard Microsoft Cabinet CFDATA checksum (CSUMCompute).
fn cabChecksum(data: []const u8, seed: u32) u32 {
    var csum: u32 = seed;
    var i: usize = 0;
    while (i + 4 <= data.len) : (i += 4) {
        const word = std.mem.readInt(u32, data[i..][0..4], .little);
        csum ^= word;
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
    if (GetFileSizeEx(h, &fsz) == 0 or fsz < 0 or fsz > MAX_CAB_BYTES) return null;
    const sz: usize = @intCast(fsz);
    const alloc_sz = if (sz == 0) 1 else sz;
    const mem = HeapAlloc(GetProcessHeap(), 0, alloc_sz) orelse return null;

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

fn cmdListOrExtract(stdout: usize, cab_path: []const u8, extract: bool, dest_dir: ?[]const u8) u32 {
    var cab_len: usize = 0;
    const raw_ptr = readWholeFile(cab_path, &cab_len) orelse {
        writeStr(stdout, "cabarc: cannot open cabinet file.\r\n");
        return 1;
    };
    defer _ = HeapFree(GetProcessHeap(), 0, raw_ptr);
    const raw = raw_ptr[0..cab_len];

    if (raw.len < 36 or std.mem.readInt(u32, raw[0..4], .little) != CAB_SIGNATURE) {
        writeStr(stdout, "cabarc: invalid MSCF cabinet signature.\r\n");
        return 1;
    }

    const coff_files = std.mem.readInt(u32, raw[16..20], .little);
    const c_folders = std.mem.readInt(u16, raw[26..28], .little);
    const c_files = std.mem.readInt(u16, raw[28..30], .little);
    if (c_folders == 0 or raw.len < 36 + @as(usize, c_folders) * 8) {
        writeStr(stdout, "cabarc: corrupt cabinet folder table.\r\n");
        return 1;
    }

    const coff_cab_start = std.mem.readInt(u32, raw[36..40], .little);
    const c_cfdata = std.mem.readInt(u16, raw[40..42], .little);
    const comp_type = std.mem.readInt(u16, raw[42..44], .little);

    // Reconstruct folder uncompressed stream if extracting
    var folder_buf: ?[*]u8 = null;
    var folder_len: usize = 0;
    defer if (folder_buf) |fb| {
        _ = HeapFree(GetProcessHeap(), 0, fb);
    };

    if (extract) {
        if ((comp_type & 0x000F) != 0) {
            writeStr(stdout, "cabarc: only uncompressed (NONE) cabinets are supported.\r\n");
            return 1;
        }
        if (dest_dir) |dd| {
            var zd: [260]u8 = @splat(0);
            _ = CreateDirectoryA(toZPath(dd, &zd), null);
        }
        // Compute total uncompressed size
        var scan: usize = coff_cab_start;
        var total_uncomp: usize = 0;
        for (0..c_cfdata) |_| {
            if (scan + 8 > raw.len) return 1;
            const cb_data = std.mem.readInt(u16, raw[scan + 4 ..][0..2], .little);
            const cb_uncomp = std.mem.readInt(u16, raw[scan + 6 ..][0..2], .little);
            if (scan + 8 + cb_data > raw.len) return 1;
            total_uncomp += cb_uncomp;
            scan += 8 + cb_data;
        }
        const fmem = HeapAlloc(GetProcessHeap(), 0, if (total_uncomp == 0) 1 else total_uncomp) orelse return 1;
        folder_buf = fmem;

        scan = coff_cab_start;
        var out_off: usize = 0;
        for (0..c_cfdata) |_| {
            const csum_stored = std.mem.readInt(u32, raw[scan..][0..4], .little);
            const cb_data = std.mem.readInt(u16, raw[scan + 4 ..][0..2], .little);
            const payload = raw[scan + 8 .. scan + 8 + cb_data];
            if (csum_stored != 0) {
                const hdr_seed = cabChecksum(raw[scan + 4 .. scan + 8], 0);
                const calc = cabChecksum(payload, hdr_seed);
                if (calc != csum_stored) {
                    writeStr(stdout, "cabarc: CFDATA checksum mismatch.\r\n");
                    return 1;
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
        const name_start = fpos;
        while (fpos < raw.len and raw[fpos] != 0) : (fpos += 1) {}
        const fname = raw[name_start..fpos];
        if (fpos < raw.len) fpos += 1;

        if (!extract) {
            writeStr(stdout, fname);
            writeStr(stdout, "  ");
            writeU64(stdout, cb_file);
            writeStr(stdout, " bytes\r\n");
        } else {
            if (uoff + cb_file > folder_len) {
                writeStr(stdout, "cabarc: file bounds exceed folder stream.\r\n");
                return 1;
            }
            var out_path: [260]u8 = @splat(0);
            var k: usize = 0;
            if (dest_dir) |dd| {
                const dlen = @min(dd.len, 180);
                @memcpy(out_path[0..dlen], dd[0..dlen]);
                k = dlen;
                if (k > 0 and out_path[k - 1] != '\\' and out_path[k - 1] != '/') {
                    out_path[k] = '\\';
                    k += 1;
                }
            }
            const clean_name = baseName(fname);
            const nlen = @min(clean_name.len, 259 - k);
            @memcpy(out_path[k .. k + nlen], clean_name[0..nlen]);
            out_path[k + nlen] = 0;

            const wh = CreateFileA(@ptrCast(&out_path), GENERIC_WRITE, 0, null, CREATE_ALWAYS, 0, 0);
            if (wh == INVALID_HANDLE_VALUE) {
                writeStr(stdout, "cabarc: failed to write extracted file.\r\n");
                return 1;
            }
            var nw: u32 = 0;
            if (cb_file > 0) {
                _ = WriteFile(wh, folder_buf.? + uoff, cb_file, &nw, null);
            }
            _ = CloseHandle(wh);
            writeStr(stdout, "  extracting: ");
            writeStr(stdout, clean_name);
            writeStr(stdout, "\r\n");
        }
    }
    writeStr(stdout, "Completed successfully.\r\n");
    return 0;
}

fn cmdCreate(stdout: usize, cab_path: []const u8, files: []const []const u8) u32 {
    if (files.len == 0 or files.len > 64) {
        writeStr(stdout, "cabarc: specify 1..64 input files.\r\n");
        return 1;
    }

    var file_ptrs: [64]?[*]u8 = @splat(null);
    var file_lens: [64]usize = @splat(0);
    defer {
        for (0..files.len) |i| {
            if (file_ptrs[i]) |p| _ = HeapFree(GetProcessHeap(), 0, p);
        }
    }

    var total_payload: usize = 0;
    var cffile_bytes: usize = 0;
    for (files, 0..) |fp, i| {
        var flen: usize = 0;
        const ptr = readWholeFile(fp, &flen) orelse {
            writeStr(stdout, "cabarc: cannot read input file.\r\n");
            return 1;
        };
        file_ptrs[i] = ptr;
        file_lens[i] = flen;
        total_payload += flen;
        cffile_bytes += 16 + baseName(fp).len + 1;
    }

    const num_blocks: usize = if (total_payload == 0) 1 else (total_payload + CFDATA_BLOCK_MAX - 1) / CFDATA_BLOCK_MAX;
    const coff_files: u32 = 36 + 8; // 1 folder
    const coff_data: u32 = coff_files + @as(u32, @intCast(cffile_bytes));
    const total_cab_size: u32 = coff_data + @as(u32, @intCast(num_blocks * 8 + total_payload));

    var zcab: [260]u8 = @splat(0);
    const wh = CreateFileA(toZPath(cab_path, &zcab), GENERIC_WRITE, 0, null, CREATE_ALWAYS, 0, 0);
    if (wh == INVALID_HANDLE_VALUE) {
        writeStr(stdout, "cabarc: cannot create cabinet output.\r\n");
        return 1;
    }
    defer _ = CloseHandle(wh);

    // CFHEADER (36 bytes)
    var hdr: [36]u8 = @splat(0);
    std.mem.writeInt(u32, hdr[0..4], CAB_SIGNATURE, .little);
    std.mem.writeInt(u32, hdr[8..12], total_cab_size, .little);
    std.mem.writeInt(u32, hdr[16..20], coff_files, .little);
    hdr[24] = 3; // versionMinor
    hdr[25] = 1; // versionMajor
    std.mem.writeInt(u16, hdr[26..28], 1, .little); // cFolders
    std.mem.writeInt(u16, hdr[28..30], @intCast(files.len), .little); // cFiles
    std.mem.writeInt(u16, hdr[32..34], 0x1234, .little); // setID
    var nw: u32 = 0;
    _ = WriteFile(wh, &hdr, hdr.len, &nw, null);

    // CFFOLDER (8 bytes)
    var fld: [8]u8 = @splat(0);
    std.mem.writeInt(u32, fld[0..4], coff_data, .little);
    std.mem.writeInt(u16, fld[4..6], @intCast(num_blocks), .little);
    std.mem.writeInt(u16, fld[6..8], 0, .little); // NONE
    _ = WriteFile(wh, &fld, fld.len, &nw, null);

    // CFFILE entries
    var running_off: u32 = 0;
    for (files, 0..) |fp, i| {
        var fe: [16]u8 = @splat(0);
        std.mem.writeInt(u32, fe[0..4], @intCast(file_lens[i]), .little);
        std.mem.writeInt(u32, fe[4..8], running_off, .little);
        std.mem.writeInt(u16, fe[10..12], 0x5A21, .little); // DOS date
        std.mem.writeInt(u16, fe[14..16], 0x20, .little); // archive attrib
        _ = WriteFile(wh, &fe, fe.len, &nw, null);
        const bn = baseName(fp);
        _ = WriteFile(wh, bn.ptr, @intCast(bn.len), &nw, null);
        const nul = [1]u8{0};
        _ = WriteFile(wh, &nul, 1, &nw, null);
        running_off += @intCast(file_lens[i]);
    }

    // Concatenate payload into contiguous folder buffer and emit CFDATA blocks
    const merged = HeapAlloc(GetProcessHeap(), 0, if (total_payload == 0) 1 else total_payload) orelse return 1;
    defer _ = HeapFree(GetProcessHeap(), 0, merged);
    var mpos: usize = 0;
    for (0..files.len) |i| {
        if (file_lens[i] > 0) {
            @memcpy(merged[mpos .. mpos + file_lens[i]], file_ptrs[i].?[0..file_lens[i]]);
            mpos += file_lens[i];
        }
    }

    var boff: usize = 0;
    for (0..num_blocks) |_| {
        const chunk_len: usize = @min(total_payload - boff, CFDATA_BLOCK_MAX);
        const chunk = merged[boff .. boff + chunk_len];
        var dhdr: [8]u8 = @splat(0);
        std.mem.writeInt(u16, dhdr[4..6], @intCast(chunk_len), .little);
        std.mem.writeInt(u16, dhdr[6..8], @intCast(chunk_len), .little);
        const seed = cabChecksum(dhdr[4..8], 0);
        const csum = cabChecksum(chunk, seed);
        std.mem.writeInt(u32, dhdr[0..4], csum, .little);
        _ = WriteFile(wh, &dhdr, dhdr.len, &nw, null);
        if (chunk_len > 0) _ = WriteFile(wh, chunk.ptr, @intCast(chunk_len), &nw, null);
        boff += chunk_len;
    }

    writeStr(stdout, "Created cabinet successfully.\r\n");
    return 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    _ = nextToken(cmd, &pos);

    const op = nextToken(cmd, &pos) orelse {
        writeStr(stdout, "Usage: cabarc <L|X|N> <archive.cab> [files_or_dest...]\r\n");
        ExitProcess(0);
    };
    const cab = nextToken(cmd, &pos) orelse {
        writeStr(stdout, "cabarc: missing cabinet filename.\r\n");
        ExitProcess(1);
    };

    if (op.len == 1 and (op[0] == 'L' or op[0] == 'l')) {
        ExitProcess(cmdListOrExtract(stdout, cab, false, null));
    } else if (op.len == 1 and (op[0] == 'X' or op[0] == 'x')) {
        const dest = nextToken(cmd, &pos);
        ExitProcess(cmdListOrExtract(stdout, cab, true, dest));
    } else if (op.len == 1 and (op[0] == 'N' or op[0] == 'n')) {
        var files: [64][]const u8 = undefined;
        var nf: usize = 0;
        while (nextToken(cmd, &pos)) |f| {
            if (nf < files.len) {
                files[nf] = f;
                nf += 1;
            }
        }
        ExitProcess(cmdCreate(stdout, cab, files[0..nf]));
    }

    writeStr(stdout, "cabarc: unknown command (use L, X, or N).\r\n");
    ExitProcess(1);
}
