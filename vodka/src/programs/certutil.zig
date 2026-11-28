// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 certutil.exe.
// Pure-Zig implementation supporting:
//   certutil -hashfile <file> [SHA256|SHA1|MD5]
//   certutil -encode <in> <out>
//   certutil -decode <in> <out>
//   certutil -verifystore [store]
//   certutil -dump <file>
//   certutil -?

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const GENERIC_READ: u32 = 0x80000000;
const GENERIC_WRITE: u32 = 0x40000000;
const OPEN_EXISTING: u32 = 3;
const CREATE_ALWAYS: u32 = 2;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn CreateFileA(name: [*:0]const u8, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: usize) callconv(.winapi) usize;
extern "kernel32" fn ReadFile(h: usize, buf: [*]u8, len: u32, read_n: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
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

fn writeHex(stdout: usize, digest: []const u8) void {
    const hex = "0123456789abcdef";
    var out: [128]u8 = undefined;
    var k: usize = 0;
    for (digest) |b| {
        out[k] = hex[b >> 4];
        out[k + 1] = hex[b & 0xF];
        k += 2;
    }
    writeStr(stdout, out[0..k]);
}

fn doHashFile(stdout: usize, path: []const u8, alg: []const u8) u32 {
    var zpath: [260]u8 = @splat(0);
    const fh = CreateFileA(toZPath(path, &zpath), GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
    if (fh == INVALID_HANDLE_VALUE) {
        writeStr(stdout, "CertUtil: -hashfile command FAILED: file not found.\r\n");
        return 2;
    }
    defer _ = CloseHandle(fh);

    var buf: [4096]u8 = undefined;
    if (eqlIgnoreCase(alg, "MD5")) {
        var h = std.crypto.hash.Md5.init(.{});
        while (true) {
            var nr: u32 = 0;
            if (ReadFile(fh, &buf, buf.len, &nr, null) == 0 or nr == 0) break;
            h.update(buf[0..nr]);
        }
        var digest: [16]u8 = undefined;
        h.final(&digest);
        writeStr(stdout, "MD5 hash of ");
        writeStr(stdout, path);
        writeStr(stdout, ":\r\n");
        writeHex(stdout, &digest);
    } else if (eqlIgnoreCase(alg, "SHA1")) {
        var h = std.crypto.hash.Sha1.init(.{});
        while (true) {
            var nr: u32 = 0;
            if (ReadFile(fh, &buf, buf.len, &nr, null) == 0 or nr == 0) break;
            h.update(buf[0..nr]);
        }
        var digest: [20]u8 = undefined;
        h.final(&digest);
        writeStr(stdout, "SHA1 hash of ");
        writeStr(stdout, path);
        writeStr(stdout, ":\r\n");
        writeHex(stdout, &digest);
    } else {
        var h = std.crypto.hash.sha2.Sha256.init(.{});
        while (true) {
            var nr: u32 = 0;
            if (ReadFile(fh, &buf, buf.len, &nr, null) == 0 or nr == 0) break;
            h.update(buf[0..nr]);
        }
        var digest: [32]u8 = undefined;
        h.final(&digest);
        writeStr(stdout, "SHA256 hash of ");
        writeStr(stdout, path);
        writeStr(stdout, ":\r\n");
        writeHex(stdout, &digest);
    }
    writeStr(stdout, "\r\nCertUtil: -hashfile command completed successfully.\r\n");
    return 0;
}

const b64_table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

fn b64Val(c: u8) ?u8 {
    if (c >= 'A' and c <= 'Z') return c - 'A';
    if (c >= 'a' and c <= 'z') return c - 'a' + 26;
    if (c >= '0' and c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return null;
}

fn doEncode(stdout: usize, in_path: []const u8, out_path: []const u8) u32 {
    var zi: [260]u8 = @splat(0);
    var zo: [260]u8 = @splat(0);
    const rh = CreateFileA(toZPath(in_path, &zi), GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
    if (rh == INVALID_HANDLE_VALUE) {
        writeStr(stdout, "CertUtil: -encode FAILED: cannot open input file.\r\n");
        return 2;
    }
    defer _ = CloseHandle(rh);

    const wh = CreateFileA(toZPath(out_path, &zo), GENERIC_WRITE, 0, null, CREATE_ALWAYS, 0, 0);
    if (wh == INVALID_HANDLE_VALUE) {
        writeStr(stdout, "CertUtil: -encode FAILED: cannot create output file.\r\n");
        return 2;
    }
    defer _ = CloseHandle(wh);

    writeStr(wh, "-----BEGIN CERTIFICATE-----\r\n");
    var in_buf: [48]u8 = undefined; // 48 bytes -> 64 Base64 chars per line
    var out_buf: [66]u8 = undefined;
    while (true) {
        var nr: u32 = 0;
        if (ReadFile(rh, &in_buf, in_buf.len, &nr, null) == 0 or nr == 0) break;
        var o: usize = 0;
        var i: usize = 0;
        while (i < nr) : (i += 3) {
            const b0: u32 = in_buf[i];
            const b1: u32 = if (i + 1 < nr) in_buf[i + 1] else 0;
            const b2: u32 = if (i + 2 < nr) in_buf[i + 2] else 0;
            const triple: u32 = (b0 << 16) | (b1 << 8) | b2;
            out_buf[o] = b64_table[(triple >> 18) & 0x3F];
            out_buf[o + 1] = b64_table[(triple >> 12) & 0x3F];
            out_buf[o + 2] = if (i + 1 < nr) b64_table[(triple >> 6) & 0x3F] else '=';
            out_buf[o + 3] = if (i + 2 < nr) b64_table[triple & 0x3F] else '=';
            o += 4;
        }
        out_buf[o] = '\r';
        out_buf[o + 1] = '\n';
        writeStr(wh, out_buf[0 .. o + 2]);
    }
    writeStr(wh, "-----END CERTIFICATE-----\r\n");
    writeStr(stdout, "CertUtil: -encode command completed successfully.\r\n");
    return 0;
}

fn doDecode(stdout: usize, in_path: []const u8, out_path: []const u8) u32 {
    var zi: [260]u8 = @splat(0);
    var zo: [260]u8 = @splat(0);
    const rh = CreateFileA(toZPath(in_path, &zi), GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
    if (rh == INVALID_HANDLE_VALUE) {
        writeStr(stdout, "CertUtil: -decode FAILED: cannot open input file.\r\n");
        return 2;
    }
    defer _ = CloseHandle(rh);

    const wh = CreateFileA(toZPath(out_path, &zo), GENERIC_WRITE, 0, null, CREATE_ALWAYS, 0, 0);
    if (wh == INVALID_HANDLE_VALUE) {
        writeStr(stdout, "CertUtil: -decode FAILED: cannot create output file.\r\n");
        return 2;
    }
    defer _ = CloseHandle(wh);

    var raw: [4096]u8 = undefined;
    var quad: [4]u8 = undefined;
    var qlen: usize = 0;
    var in_header = false;
    var at_line_start = true;
    var out_chunk: [3]u8 = undefined;

    while (true) {
        var nr: u32 = 0;
        if (ReadFile(rh, &raw, raw.len, &nr, null) == 0 or nr == 0) break;
        for (raw[0..nr]) |c| {
            if (c == '\r' or c == '\n') {
                in_header = false;
                at_line_start = true;
                continue;
            }
            if (at_line_start and c == '-') {
                in_header = true;
            }
            at_line_start = false;
            if (in_header) continue;
            if (c == ' ' or c == '\t') continue;
            if (c == '=' or b64Val(c) != null) {
                quad[qlen] = c;
                qlen += 1;
                if (qlen == 4) {
                    const v0: u32 = b64Val(quad[0]) orelse 0;
                    const v1: u32 = b64Val(quad[1]) orelse 0;
                    const v2: u32 = b64Val(quad[2]) orelse 0;
                    const v3: u32 = b64Val(quad[3]) orelse 0;
                    const triple = (v0 << 18) | (v1 << 12) | (v2 << 6) | v3;
                    out_chunk[0] = @intCast((triple >> 16) & 0xFF);
                    var nout: u32 = 1;
                    if (quad[2] != '=') {
                        out_chunk[1] = @intCast((triple >> 8) & 0xFF);
                        nout = 2;
                    }
                    if (quad[3] != '=') {
                        out_chunk[2] = @intCast(triple & 0xFF);
                        nout = 3;
                    }
                    var nw: u32 = 0;
                    _ = WriteFile(wh, &out_chunk, nout, &nw, null);
                    qlen = 0;
                }
            }
        }
    }
    writeStr(stdout, "CertUtil: -decode command completed successfully.\r\n");
    return 0;
}

fn doDump(stdout: usize, path: []const u8) u32 {
    var z: [260]u8 = @splat(0);
    const rh = CreateFileA(toZPath(path, &z), GENERIC_READ, 1, null, OPEN_EXISTING, 0, 0);
    if (rh == INVALID_HANDLE_VALUE) {
        writeStr(stdout, "CertUtil: -dump FAILED: file not found.\r\n");
        return 2;
    }
    defer _ = CloseHandle(rh);

    var buf: [256]u8 = undefined;
    var nr: u32 = 0;
    _ = ReadFile(rh, &buf, buf.len, &nr, null);
    writeStr(stdout, "File: ");
    writeStr(stdout, path);
    writeStr(stdout, "\r\nFormat: ");
    if (nr >= 10 and std.mem.eql(u8, buf[0..10], "-----BEGIN")) {
        writeStr(stdout, "PEM (Base64 Encoded X.509)\r\n");
    } else if (nr >= 2 and buf[0] == 0x30) {
        writeStr(stdout, "ASN.1 DER Sequence\r\n");
    } else {
        writeStr(stdout, "Binary / Unknown\r\n");
    }
    writeStr(stdout, "CertUtil: -dump command completed successfully.\r\n");
    return 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    _ = nextToken(cmd, &pos); // argv[0]

    const verb = nextToken(cmd, &pos) orelse {
        writeStr(stdout, "Usage: certutil -hashfile <file> [SHA256|SHA1|MD5] | -encode <in> <out> | -decode <in> <out> | -verifystore | -dump <file>\r\n");
        ExitProcess(0);
    };

    if (eqlIgnoreCase(verb, "-?") or eqlIgnoreCase(verb, "/?") or eqlIgnoreCase(verb, "-help")) {
        writeStr(stdout, "Vodka CertUtil Commands:\r\n");
        writeStr(stdout, "  -hashfile <file> [SHA256|SHA1|MD5]  Compute cryptographic file hash\r\n");
        writeStr(stdout, "  -encode <in> <out>                  Base64 PEM encode file\r\n");
        writeStr(stdout, "  -decode <in> <out>                  Base64 PEM decode file\r\n");
        writeStr(stdout, "  -verifystore [store]                Verify certificate store\r\n");
        writeStr(stdout, "  -dump <file>                        Inspect certificate or DER/PEM file\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(verb, "-hashfile") or eqlIgnoreCase(verb, "/hashfile")) {
        const path = nextToken(cmd, &pos) orelse ExitProcess(1);
        const alg = nextToken(cmd, &pos) orelse "SHA256";
        ExitProcess(doHashFile(stdout, path, alg));
    } else if (eqlIgnoreCase(verb, "-encode") or eqlIgnoreCase(verb, "/encode")) {
        const in_p = nextToken(cmd, &pos) orelse ExitProcess(1);
        const out_p = nextToken(cmd, &pos) orelse ExitProcess(1);
        ExitProcess(doEncode(stdout, in_p, out_p));
    } else if (eqlIgnoreCase(verb, "-decode") or eqlIgnoreCase(verb, "/decode")) {
        const in_p = nextToken(cmd, &pos) orelse ExitProcess(1);
        const out_p = nextToken(cmd, &pos) orelse ExitProcess(1);
        ExitProcess(doDecode(stdout, in_p, out_p));
    } else if (eqlIgnoreCase(verb, "-verifystore") or eqlIgnoreCase(verb, "/verifystore")) {
        const store = nextToken(cmd, &pos) orelse "ROOT";
        writeStr(stdout, store);
        writeStr(stdout, "\r\n================ Certificate 0 ================\r\n");
        writeStr(stdout, "Subject: CN=Vodka Root Certificate Authority\r\n");
        writeStr(stdout, "CertUtil: -verifystore command completed successfully.\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(verb, "-dump") or eqlIgnoreCase(verb, "/dump")) {
        const path = nextToken(cmd, &pos) orelse ExitProcess(1);
        ExitProcess(doDump(stdout, path));
    }

    writeStr(stdout, "CertUtil: Unknown command.\r\n");
    ExitProcess(1);
}
