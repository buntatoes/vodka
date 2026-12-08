// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Standard OLE 1.0 TypeLib DLL (stdole32.tlb) for Vodka.
// Embeds a valid binary MSFT (0x5446534D) TypeLib header, segment directory,
// LIBID_STDOLE v1.0 GUID table, and library name table.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const MSFT_SIGNATURE: u32 = 0x5446534D; // "MSFT"
pub const MSFT_FORMAT_VERSION: u32 = 0x00020001;

pub const LIBID_STDOLE = abi.Guid{
    .data1 = 0x00020430,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

const LIB_NAME = "stdole";
const NAME_PADDED_LEN = (LIB_NAME.len + 3) & ~@as(usize, 3);
const HEADER_SIZE: usize = 84;
const SEG_DIR_SIZE: usize = 15 * 16;
const GUID_SEG_OFFSET: usize = HEADER_SIZE + SEG_DIR_SIZE;
const GUID_SEG_SIZE: usize = 24;
const NAME_SEG_OFFSET: usize = GUID_SEG_OFFSET + GUID_SEG_SIZE;
const NAME_SEG_SIZE: usize = 12 + NAME_PADDED_LEN;
const TOTAL_SIZE: usize = NAME_SEG_OFFSET + NAME_SEG_SIZE;

fn buildMsftTypeLib() [TOTAL_SIZE]u8 {
    var buf: [TOTAL_SIZE]u8 = @splat(0);
    const writeU32 = struct {
        fn call(b: []u8, off: usize, v: u32) void {
            std.mem.writeInt(u32, b[off..][0..4], v, .little);
        }
    }.call;

    writeU32(&buf, 0, MSFT_SIGNATURE);
    writeU32(&buf, 4, MSFT_FORMAT_VERSION);
    writeU32(&buf, 8, 0);
    writeU32(&buf, 12, 0x00000409);
    writeU32(&buf, 16, 0);
    writeU32(&buf, 20, 0x00000041);
    writeU32(&buf, 24, 0x00010000); // Version 1.0
    writeU32(&buf, 28, 0);
    writeU32(&buf, 32, 0);
    writeU32(&buf, 36, 0xFFFFFFFF);
    writeU32(&buf, 40, 0);
    writeU32(&buf, 44, 0);
    writeU32(&buf, 48, 1);
    writeU32(&buf, 52, LIB_NAME.len);
    writeU32(&buf, 56, 0);
    writeU32(&buf, 60, 0xFFFFFFFF);
    writeU32(&buf, 64, 0xFFFFFFFF);
    writeU32(&buf, 68, 0x00000020);
    writeU32(&buf, 72, 0x00000080);
    writeU32(&buf, 76, 0xFFFFFFFF);
    writeU32(&buf, 80, 0);

    for (0..15) |seg| {
        const off = HEADER_SIZE + seg * 16;
        writeU32(&buf, off + 0, 0xFFFFFFFF);
        writeU32(&buf, off + 4, 0);
        writeU32(&buf, off + 8, 0xFFFFFFFF);
        writeU32(&buf, off + 12, 0x0000000F);
    }
    writeU32(&buf, HEADER_SIZE + 5 * 16 + 0, GUID_SEG_OFFSET);
    writeU32(&buf, HEADER_SIZE + 5 * 16 + 4, GUID_SEG_SIZE);
    writeU32(&buf, HEADER_SIZE + 7 * 16 + 0, NAME_SEG_OFFSET);
    writeU32(&buf, HEADER_SIZE + 7 * 16 + 4, NAME_SEG_SIZE);

    std.mem.writeInt(u32, buf[GUID_SEG_OFFSET + 0 ..][0..4], LIBID_STDOLE.data1, .little);
    std.mem.writeInt(u16, buf[GUID_SEG_OFFSET + 4 ..][0..2], LIBID_STDOLE.data2, .little);
    std.mem.writeInt(u16, buf[GUID_SEG_OFFSET + 6 ..][0..2], LIBID_STDOLE.data3, .little);
    @memcpy(buf[GUID_SEG_OFFSET + 8 ..][0..8], &LIBID_STDOLE.data4);
    writeU32(&buf, GUID_SEG_OFFSET + 16, 0xFFFFFFFE);
    writeU32(&buf, GUID_SEG_OFFSET + 20, 0xFFFFFFFF);

    writeU32(&buf, NAME_SEG_OFFSET + 0, 0xFFFFFFFF);
    writeU32(&buf, NAME_SEG_OFFSET + 4, 0xFFFFFFFF);
    writeU32(&buf, NAME_SEG_OFFSET + 8, LIB_NAME.len);
    @memcpy(buf[NAME_SEG_OFFSET + 12 ..][0..LIB_NAME.len], LIB_NAME);
    for (LIB_NAME.len..NAME_PADDED_LEN) |p| {
        buf[NAME_SEG_OFFSET + 12 + p] = 0x57;
    }
    return buf;
}

const g_typelib_data: [TOTAL_SIZE]u8 = buildMsftTypeLib();

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn VodkaGetTypeLibData() callconv(abi.win_cc) [*]const u8 {
    return &g_typelib_data;
}

pub export fn VodkaGetTypeLibSize() callconv(abi.win_cc) u32 {
    return TOTAL_SIZE;
}

test "stdole32_tlb embeds valid MSFT v1.0 header and LIBID_STDOLE" {
    const ptr = VodkaGetTypeLibData();
    const size = VodkaGetTypeLibSize();
    try std.testing.expectEqual(@as(u32, TOTAL_SIZE), size);
    try std.testing.expectEqual(MSFT_SIGNATURE, std.mem.readInt(u32, ptr[0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x00010000), std.mem.readInt(u32, ptr[24..28], .little));
    try std.testing.expectEqual(LIBID_STDOLE.data1, std.mem.readInt(u32, ptr[GUID_SEG_OFFSET..][0..4], .little));
    try std.testing.expectEqualStrings(LIB_NAME, ptr[NAME_SEG_OFFSET + 12 ..][0..LIB_NAME.len]);
}
