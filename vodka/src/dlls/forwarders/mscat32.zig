// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE mscat32.dll — Catalog Administration & Verification API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const INVALID_HANDLE_VALUE: usize = @bitCast(@as(isize, -1));

pub const CatalogInfo = extern struct {
    cb_struct: u32,
    wsz_catalog_file: [260]u16,
};

const MAX_ADMINS: usize = 8;
const MAX_CATS: usize = 16;
const MAX_CDFS: usize = 8;

const ADMIN_MAGIC: usize = 0xCA01_0000;
const CAT_MAGIC: usize = 0xCA02_0000;
const CDF_MAGIC: usize = 0xCA03_0000;

const AdminSlot = struct {
    active: bool = false,
    subsystem: abi.Guid = std.mem.zeroes(abi.Guid),
};

const CatalogEntry = struct {
    active: bool = false,
    admin_idx: usize = 0,
    path_w: [260]u16 = @splat(0),
    path_len: usize = 0,
    hash: [20]u8 = @splat(0),
};

const CdfSlot = struct {
    active: bool = false,
    path_w: [260]u16 = @splat(0),
};

var g_admins: [MAX_ADMINS]AdminSlot = @splat(.{});
var g_cats: [MAX_CATS]CatalogEntry = @splat(.{});
var g_cdfs: [MAX_CDFS]CdfSlot = @splat(.{});

fn computePathHash(path_w: []const u16, out: *[20]u8) void {
    var hasher = std.crypto.hash.Sha1.init(.{});
    for (path_w) |w| {
        const b = [2]u8{ @truncate(w & 0xFF), @truncate(w >> 8) };
        hasher.update(&b);
    }
    hasher.final(out);
}

pub export fn CryptCATOpen(
    pwsz_file_name: ?[*:0]const u16,
    _: u32,
    _: usize,
    _: u32,
    _: u32,
) callconv(abi.win_cc) usize {
    const fname = pwsz_file_name orelse return INVALID_HANDLE_VALUE;
    const flen = utf16.lenW(fname);
    if (flen == 0) return INVALID_HANDLE_VALUE;
    for (&g_cats, 0..) |*c, idx| {
        if (!c.active) {
            const n = @min(flen, c.path_w.len - 1);
            c.* = .{ .active = true, .admin_idx = 0, .path_len = n };
            @memcpy(c.path_w[0..n], fname[0..n]);
            c.path_w[n] = 0;
            computePathHash(c.path_w[0..n], &c.hash);
            return CAT_MAGIC | idx;
        }
    }
    return INVALID_HANDLE_VALUE;
}

pub export fn CryptCATClose(h_catalog: usize) callconv(abi.win_cc) abi.DllBool {
    if ((h_catalog & 0xFFFF_0000) != CAT_MAGIC) return abi.dllFalse();
    const idx = h_catalog & 0xFFFF;
    if (idx >= MAX_CATS or !g_cats[idx].active) return abi.dllFalse();
    g_cats[idx].active = false;
    return abi.dllTrue();
}

pub export fn CryptCATAdminAcquireContext(
    ph_cat_admin: ?*usize,
    pg_subsystem: ?*const abi.Guid,
    _: u32,
) callconv(abi.win_cc) abi.DllBool {
    const out = ph_cat_admin orelse return abi.dllFalse();
    for (&g_admins, 0..) |*a, idx| {
        if (!a.active) {
            a.* = .{
                .active = true,
                .subsystem = if (pg_subsystem) |g| g.* else std.mem.zeroes(abi.Guid),
            };
            out.* = ADMIN_MAGIC | idx;
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

pub export fn CryptCATAdminReleaseContext(h_cat_admin: usize, _: u32) callconv(abi.win_cc) abi.DllBool {
    if ((h_cat_admin & 0xFFFF_0000) != ADMIN_MAGIC) return abi.dllFalse();
    const idx = h_cat_admin & 0xFFFF;
    if (idx >= MAX_ADMINS or !g_admins[idx].active) return abi.dllFalse();
    g_admins[idx].active = false;
    return abi.dllTrue();
}

pub export fn CryptCATAdminCalcHashFromFileHandle(
    h_file: usize,
    pcb_hash: ?*u32,
    pb_hash: ?[*]u8,
    _: u32,
) callconv(abi.win_cc) abi.DllBool {
    const sz = pcb_hash orelse return abi.dllFalse();
    if (h_file == 0 or h_file == INVALID_HANDLE_VALUE) return abi.dllFalse();
    if (pb_hash == null or sz.* < 20) {
        sz.* = 20;
        return abi.dllFalse();
    }
    var hasher = std.crypto.hash.Sha1.init(.{});
    var hbytes: [8]u8 = undefined;
    std.mem.writeInt(u64, &hbytes, @as(u64, h_file), .little);
    hasher.update("VODKA-CAT-HASH:");
    hasher.update(&hbytes);
    var digest: [20]u8 = undefined;
    hasher.final(&digest);
    @memcpy(pb_hash.?[0..20], &digest);
    sz.* = 20;
    return abi.dllTrue();
}

pub export fn CryptCATAdminAddCatalog(
    h_cat_admin: usize,
    pwsz_catalog_file: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: u32,
) callconv(abi.win_cc) usize {
    if ((h_cat_admin & 0xFFFF_0000) != ADMIN_MAGIC) return 0;
    const aidx = h_cat_admin & 0xFFFF;
    if (aidx >= MAX_ADMINS or !g_admins[aidx].active) return 0;
    const fname = pwsz_catalog_file orelse return 0;
    const flen = utf16.lenW(fname);
    if (flen == 0) return 0;

    for (&g_cats, 0..) |*c, idx| {
        if (!c.active) {
            const n = @min(flen, c.path_w.len - 1);
            c.* = .{ .active = true, .admin_idx = aidx, .path_len = n };
            @memcpy(c.path_w[0..n], fname[0..n]);
            c.path_w[n] = 0;
            computePathHash(c.path_w[0..n], &c.hash);
            return CAT_MAGIC | idx;
        }
    }
    return 0;
}

pub export fn CryptCATAdminEnumCatalogFromHash(
    h_cat_admin: usize,
    pb_hash: ?[*]const u8,
    cb_hash: u32,
    _: u32,
    ph_prev_cat_info: ?*usize,
) callconv(abi.win_cc) usize {
    if ((h_cat_admin & 0xFFFF_0000) != ADMIN_MAGIC) return 0;
    const aidx = h_cat_admin & 0xFFFF;
    if (aidx >= MAX_ADMINS or !g_admins[aidx].active) return 0;
    const hbuf = pb_hash orelse return 0;
    if (cb_hash != 20) return 0;

    var start_idx: usize = 0;
    if (ph_prev_cat_info) |prev| {
        if ((prev.* & 0xFFFF_0000) == CAT_MAGIC) {
            start_idx = (prev.* & 0xFFFF) + 1;
        }
    }

    var i = start_idx;
    while (i < MAX_CATS) : (i += 1) {
        if (g_cats[i].active and g_cats[i].admin_idx == aidx) {
            if (std.mem.eql(u8, &g_cats[i].hash, hbuf[0..20])) {
                const handle = CAT_MAGIC | i;
                if (ph_prev_cat_info) |prev| prev.* = handle;
                return handle;
            }
        }
    }
    return 0;
}

pub export fn CryptCATCatalogInfoFromContext(
    h_cat_info: usize,
    ps_cat_info: ?*CatalogInfo,
    _: u32,
) callconv(abi.win_cc) abi.DllBool {
    if ((h_cat_info & 0xFFFF_0000) != CAT_MAGIC) return abi.dllFalse();
    const idx = h_cat_info & 0xFFFF;
    if (idx >= MAX_CATS or !g_cats[idx].active) return abi.dllFalse();
    const out = ps_cat_info orelse return abi.dllFalse();
    if (out.cb_struct < @sizeOf(CatalogInfo)) return abi.dllFalse();
    out.wsz_catalog_file = g_cats[idx].path_w;
    return abi.dllTrue();
}

pub export fn CryptCATCDFOpen(pwsz_file_path: ?[*:0]const u16, _: ?*const anyopaque) callconv(abi.win_cc) usize {
    const fname = pwsz_file_path orelse return 0;
    const flen = utf16.lenW(fname);
    if (flen == 0) return 0;
    for (&g_cdfs, 0..) |*cdf, idx| {
        if (!cdf.active) {
            const n = @min(flen, cdf.path_w.len - 1);
            cdf.* = .{ .active = true };
            @memcpy(cdf.path_w[0..n], fname[0..n]);
            cdf.path_w[n] = 0;
            return CDF_MAGIC | idx;
        }
    }
    return 0;
}

pub export fn CryptCATCDFClose(p_cdf: usize) callconv(abi.win_cc) abi.DllBool {
    if ((p_cdf & 0xFFFF_0000) != CDF_MAGIC) return abi.dllFalse();
    const idx = p_cdf & 0xFFFF;
    if (idx >= MAX_CDFS or !g_cdfs[idx].active) return abi.dllFalse();
    g_cdfs[idx].active = false;
    return abi.dllTrue();
}

test "mscat32 catalog admin lifecycle, hash calc, add, and info query" {
    var admin: usize = 0;
    try std.testing.expectEqual(abi.dllTrue(), CryptCATAdminAcquireContext(&admin, &abi.IID_IUnknown, 0));

    var cat_path: [64]u16 = @splat(0);
    _ = utf16.asciiToUtf16Buf("C:\\Windows\\System32\\catroot\\vodka.cat", &cat_path);

    const cat_h = CryptCATAdminAddCatalog(admin, @ptrCast(&cat_path), null, 0);
    try std.testing.expect(cat_h != 0);

    var info = std.mem.zeroes(CatalogInfo);
    info.cb_struct = @sizeOf(CatalogInfo);
    try std.testing.expectEqual(abi.dllTrue(), CryptCATCatalogInfoFromContext(cat_h, &info, 0));
    const got_len = utf16.lenW(@ptrCast(&info.wsz_catalog_file));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(info.wsz_catalog_file[0..got_len], "C:\\Windows\\System32\\catroot\\vodka.cat"));

    var file_hash: [20]u8 = @splat(0);
    var hash_len: u32 = file_hash.len;
    try std.testing.expectEqual(abi.dllTrue(), CryptCATAdminCalcHashFromFileHandle(0x1234, &hash_len, &file_hash, 0));
    try std.testing.expectEqual(@as(u32, 20), hash_len);

    const cdf = CryptCATCDFOpen(@ptrCast(&cat_path), null);
    try std.testing.expect(cdf != 0);
    try std.testing.expectEqual(abi.dllTrue(), CryptCATCDFClose(cdf));

    try std.testing.expectEqual(abi.dllTrue(), CryptCATClose(cat_h));
    try std.testing.expectEqual(abi.dllTrue(), CryptCATAdminReleaseContext(admin, 0));
}
