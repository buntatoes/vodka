// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Enhanced Metafile 32-to-16 Converter (mf3216.dll) for Vodka.
// Validates EMF binary headers (ENHMETA_SIGNATURE 0x464D4520) and emits valid
// Windows Metafile (WMF) headers and viewport records.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const EMR_HEADER: u32 = 1;
pub const ENHMETA_SIGNATURE: u32 = 0x464D4520; // " EMF" little-endian
pub const MIN_EMF_HEADER_BYTES: u32 = 88;

const META_MEMORYMETAFILE: u16 = 1;
const META_VERSION_300: u16 = 0x0300;
const META_EOF: u16 = 0x0000;
const META_SETMAPMODE: u16 = 0x0103;
const META_SETWINDOWORG: u16 = 0x020B;
const META_SETWINDOWEXT: u16 = 0x020C;
const MM_ANISOTROPIC: i32 = 8;

// 18-byte WMF header + SetMapMode(8) + SetWindowOrg(10) + SetWindowExt(10) + EOF(6) = 52 bytes
pub const MIN_WMF_OUTPUT_BYTES: u32 = 52;

fn readU32Le(buf: [*]const u8, off: usize) u32 {
    return std.mem.readInt(u32, buf[off..][0..4], .little);
}

fn readI32Le(buf: [*]const u8, off: usize) i32 {
    return std.mem.readInt(i32, buf[off..][0..4], .little);
}

fn writeU16Le(buf: [*]u8, off: usize, val: u16) void {
    std.mem.writeInt(u16, buf[off..][0..2], val, .little);
}

fn writeU32Le(buf: [*]u8, off: usize, val: u32) void {
    std.mem.writeInt(u32, buf[off..][0..4], val, .little);
}

fn clampI16(v: i32) u16 {
    const clamped: i16 = @intCast(std.math.clamp(v, -32768, 32767));
    return @bitCast(clamped);
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn ConvertEmfToWmfBits(
    pMeta32Data: ?[*]const u8,
    cbData16: u32,
    pData16: ?[*]u8,
    iMapMode: i32,
    _: u32,
) callconv(abi.win_cc) u32 {
    const emf = pMeta32Data orelse return 0;

    // Validate ENHMETAHEADER fields: iType, nSize, dSignature, nBytes
    const rec_type = readU32Le(emf, 0);
    const hdr_size = readU32Le(emf, 4);
    const sig = readU32Le(emf, 40);
    const total_bytes = readU32Le(emf, 48);

    if (rec_type != EMR_HEADER or hdr_size < MIN_EMF_HEADER_BYTES or
        sig != ENHMETA_SIGNATURE or total_bytes < MIN_EMF_HEADER_BYTES)
    {
        return 0;
    }

    if (pData16 == null or cbData16 == 0) return MIN_WMF_OUTPUT_BYTES;
    if (cbData16 < MIN_WMF_OUTPUT_BYTES) return 0;

    const dst = pData16.?;
    const left = readI32Le(emf, 8);
    const top = readI32Le(emf, 12);
    const right = readI32Le(emf, 16);
    const bottom = readI32Le(emf, 20);
    const width = if (right > left) right - left else 1;
    const height = if (bottom > top) bottom - top else 1;
    const map_mode: u16 = if (iMapMode >= 1 and iMapMode <= 8) @intCast(iMapMode) else @intCast(MM_ANISOTROPIC);

    // 18-byte METAHEADER
    writeU16Le(dst, 0, META_MEMORYMETAFILE);
    writeU16Le(dst, 2, 9); // header size in 16-bit words
    writeU16Le(dst, 4, META_VERSION_300);
    writeU32Le(dst, 6, MIN_WMF_OUTPUT_BYTES / 2); // total size in 16-bit words
    writeU16Le(dst, 10, 0); // mtNoObjects
    writeU32Le(dst, 12, 5); // mtMaxRecord (5 words)
    writeU16Le(dst, 16, 0); // mtNoParameters

    // Record 1: META_SETMAPMODE (4 words = 8 bytes)
    writeU32Le(dst, 18, 4);
    writeU16Le(dst, 22, META_SETMAPMODE);
    writeU16Le(dst, 24, map_mode);

    // Record 2: META_SETWINDOWORG (5 words = 10 bytes)
    writeU32Le(dst, 26, 5);
    writeU16Le(dst, 30, META_SETWINDOWORG);
    writeU16Le(dst, 32, clampI16(top));
    writeU16Le(dst, 34, clampI16(left));

    // Record 3: META_SETWINDOWEXT (5 words = 10 bytes)
    writeU32Le(dst, 36, 5);
    writeU16Le(dst, 40, META_SETWINDOWEXT);
    writeU16Le(dst, 42, clampI16(height));
    writeU16Le(dst, 44, clampI16(width));

    // Record 4: META_EOF (3 words = 6 bytes)
    writeU32Le(dst, 46, 3);
    writeU16Le(dst, 50, META_EOF);

    return MIN_WMF_OUTPUT_BYTES;
}

test "mf3216 ConvertEmfToWmfBits validates EMF signature and writes valid WMF" {
    var emf: [88]u8 = @splat(0);
    std.mem.writeInt(u32, emf[0..4], EMR_HEADER, .little);
    std.mem.writeInt(u32, emf[4..8], 88, .little);
    std.mem.writeInt(i32, emf[8..12], 0, .little);
    std.mem.writeInt(i32, emf[12..16], 0, .little);
    std.mem.writeInt(i32, emf[16..20], 640, .little);
    std.mem.writeInt(i32, emf[20..24], 480, .little);
    std.mem.writeInt(u32, emf[40..44], ENHMETA_SIGNATURE, .little);
    std.mem.writeInt(u32, emf[48..52], 88, .little);

    const needed = ConvertEmfToWmfBits(&emf, 0, null, MM_ANISOTROPIC, 0);
    try std.testing.expectEqual(MIN_WMF_OUTPUT_BYTES, needed);

    var wmf: [64]u8 = @splat(0);
    const written = ConvertEmfToWmfBits(&emf, 64, &wmf, MM_ANISOTROPIC, 0);
    try std.testing.expectEqual(MIN_WMF_OUTPUT_BYTES, written);
    try std.testing.expectEqual(@as(u16, META_MEMORYMETAFILE), std.mem.readInt(u16, wmf[0..2], .little));
    try std.testing.expectEqual(@as(u16, META_VERSION_300), std.mem.readInt(u16, wmf[4..6], .little));
    try std.testing.expectEqual(@as(u16, 480), std.mem.readInt(u16, wmf[42..44], .little));
    try std.testing.expectEqual(@as(u16, 640), std.mem.readInt(u16, wmf[44..46], .little));

    // Corrupt signature must be rejected
    std.mem.writeInt(u32, emf[40..44], 0xDEADBEEF, .little);
    try std.testing.expectEqual(@as(u32, 0), ConvertEmfToWmfBits(&emf, 64, &wmf, MM_ANISOTROPIC, 0));
}
