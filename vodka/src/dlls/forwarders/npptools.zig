// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE npptools.dll (Network Packet Provider Tools).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const NMERR_SUCCESS: u32 = 0;
pub const NMERR_MEMORY_MAPPED_FILE_ERROR: u32 = 1;
pub const NMERR_INVALID_PARAMETER: u32 = 2;
pub const NMERR_OUT_OF_MEMORY: u32 = 15;
pub const NMERR_BLOB_ENTRY_DOES_NOT_EXIST: u32 = 4000;
pub const NMERR_INVALID_HBLOB: u32 = 4001;

const MAX_BLOBS = 16;
const MAX_ENTRIES_PER_BLOB = 16;

const BlobEntry = struct {
    used: bool = false,
    owner: [32]u8 = @splat(0),
    category: [32]u8 = @splat(0),
    tag: [32]u8 = @splat(0),
    value: [128]u8 = @splat(0),
};

const BlobSlot = struct {
    active: bool = false,
    entries: [MAX_ENTRIES_PER_BLOB]BlobEntry = @splat(.{}),
};

pub const BLOB_TABLE = extern struct {
    dwNumBlobs: u32,
    hBlobs: [1]?*anyopaque,
};

var g_blobs: [MAX_BLOBS]BlobSlot = @splat(.{});
var g_empty_table = BLOB_TABLE{ .dwNumBlobs = 0, .hBlobs = .{null} };

fn findBlob(hBlob: ?*anyopaque) ?*BlobSlot {
    const ptr = hBlob orelse return null;
    const addr = @intFromPtr(ptr);
    const base = @intFromPtr(&g_blobs[0]);
    const end = base + @sizeOf(@TypeOf(g_blobs));
    if (addr < base or addr >= end) return null;
    if ((addr - base) % @sizeOf(BlobSlot) != 0) return null;
    const b: *BlobSlot = @ptrCast(@alignCast(ptr));
    return if (b.active) b else null;
}

fn copyStr(dst: []u8, src: [*:0]const u8) void {
    const len = @min(utf16.lenA(src), dst.len - 1);
    @memcpy(dst[0..len], src[0..len]);
    dst[len] = 0;
}

fn eqlBufStr(buf: []const u8, s: [*:0]const u8) bool {
    const slen = utf16.lenA(s);
    const blen = utf16.lenA(@ptrCast(buf.ptr));
    if (blen != slen) return false;
    return utf16.eqlAsciiIgnoreCase(buf[0..blen], s[0..slen]);
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn CreateBlob(phBlob: ?*?*anyopaque) callconv(abi.win_cc) u32 {
    const out = phBlob orelse return NMERR_INVALID_PARAMETER;
    out.* = null;
    for (&g_blobs) |*b| {
        if (!b.active) {
            b.* = .{ .active = true };
            out.* = b;
            return NMERR_SUCCESS;
        }
    }
    return NMERR_OUT_OF_MEMORY;
}

pub export fn DestroyBlob(hBlob: ?*anyopaque) callconv(abi.win_cc) u32 {
    const b = findBlob(hBlob) orelse return NMERR_INVALID_HBLOB;
    b.active = false;
    return NMERR_SUCCESS;
}

pub export fn SetStringInBlob(
    hBlob: ?*anyopaque,
    pOwnerName: ?[*:0]const u8,
    pCategoryName: ?[*:0]const u8,
    pTagName: ?[*:0]const u8,
    pString: ?[*:0]const u8,
) callconv(abi.win_cc) u32 {
    const b = findBlob(hBlob) orelse return NMERR_INVALID_HBLOB;
    const owner = pOwnerName orelse return NMERR_INVALID_PARAMETER;
    const cat = pCategoryName orelse return NMERR_INVALID_PARAMETER;
    const tag = pTagName orelse return NMERR_INVALID_PARAMETER;
    const val = pString orelse return NMERR_INVALID_PARAMETER;

    var free_slot: ?*BlobEntry = null;
    for (&b.entries) |*e| {
        if (e.used and eqlBufStr(&e.owner, owner) and eqlBufStr(&e.category, cat) and eqlBufStr(&e.tag, tag)) {
            copyStr(&e.value, val);
            return NMERR_SUCCESS;
        }
        if (!e.used and free_slot == null) free_slot = e;
    }
    const target = free_slot orelse return NMERR_OUT_OF_MEMORY;
    target.used = true;
    copyStr(&target.owner, owner);
    copyStr(&target.category, cat);
    copyStr(&target.tag, tag);
    copyStr(&target.value, val);
    return NMERR_SUCCESS;
}

pub export fn GetStringFromBlob(
    hBlob: ?*anyopaque,
    pOwnerName: ?[*:0]const u8,
    pCategoryName: ?[*:0]const u8,
    pTagName: ?[*:0]const u8,
    ppString: ?*?[*:0]const u8,
) callconv(abi.win_cc) u32 {
    const out = ppString orelse return NMERR_INVALID_PARAMETER;
    out.* = null;
    const b = findBlob(hBlob) orelse return NMERR_INVALID_HBLOB;
    const owner = pOwnerName orelse return NMERR_INVALID_PARAMETER;
    const cat = pCategoryName orelse return NMERR_INVALID_PARAMETER;
    const tag = pTagName orelse return NMERR_INVALID_PARAMETER;

    for (&b.entries) |*e| {
        if (e.used and eqlBufStr(&e.owner, owner) and eqlBufStr(&e.category, cat) and eqlBufStr(&e.tag, tag)) {
            out.* = @ptrCast(&e.value[0]);
            return NMERR_SUCCESS;
        }
    }
    return NMERR_BLOB_ENTRY_DOES_NOT_EXIST;
}

pub export fn GetNPPBlobTable(hFilterBlob: ?*anyopaque, ppBlobTable: ?*?*BLOB_TABLE) callconv(abi.win_cc) u32 {
    _ = hFilterBlob;
    const out = ppBlobTable orelse return NMERR_INVALID_PARAMETER;
    out.* = &g_empty_table;
    return NMERR_SUCCESS;
}

pub export fn CreateNPPInterface(
    hBlob: ?*anyopaque,
    iid: ?*const abi.Guid,
    ppvObject: ?*?*anyopaque,
) callconv(abi.win_cc) u32 {
    const out = ppvObject orelse return NMERR_INVALID_PARAMETER;
    out.* = null;
    if (findBlob(hBlob) == null) return NMERR_INVALID_HBLOB;
    if (iid == null) return NMERR_INVALID_PARAMETER;
    return NMERR_BLOB_ENTRY_DOES_NOT_EXIST;
}

test "npptools blob create, set/get string key-values, table query, and destroy" {
    var hblob: ?*anyopaque = null;
    try std.testing.expectEqual(NMERR_SUCCESS, CreateBlob(&hblob));
    try std.testing.expect(hblob != null);

    try std.testing.expectEqual(
        NMERR_SUCCESS,
        SetStringInBlob(hblob, "NPP", "Locations", "Adapter", "Ethernet0"),
    );

    var val: ?[*:0]const u8 = null;
    try std.testing.expectEqual(
        NMERR_SUCCESS,
        GetStringFromBlob(hblob, "NPP", "Locations", "Adapter", &val),
    );
    try std.testing.expectEqualStrings("Ethernet0", std.mem.span(val.?));

    var tbl: ?*BLOB_TABLE = null;
    try std.testing.expectEqual(NMERR_SUCCESS, GetNPPBlobTable(hblob, &tbl));
    try std.testing.expectEqual(@as(u32, 0), tbl.?.dwNumBlobs);

    try std.testing.expectEqual(NMERR_SUCCESS, DestroyBlob(hblob));
    try std.testing.expectEqual(NMERR_INVALID_HBLOB, DestroyBlob(hblob));
}
