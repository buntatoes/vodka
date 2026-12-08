// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE winbio.dll — Windows Biometric Framework (WBF) API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const WINBIO_TYPE_FINGERPRINT: u32 = 0x00000008;
pub const WINBIO_POOL_SYSTEM: u32 = 1;
pub const WINBIO_POOL_PRIVATE: u32 = 2;

pub const WINBIO_E_UNSUPPORTED_FACTOR: i32 = @bitCast(@as(u32, 0x80098001));
pub const WINBIO_E_INVALID_UNIT: i32 = @bitCast(@as(u32, 0x80098002));
pub const WINBIO_E_UNKNOWN_ID: i32 = @bitCast(@as(u32, 0x80098003));
pub const WINBIO_E_NO_CAPTURE_DATA: i32 = @bitCast(@as(u32, 0x8009800B));

pub const WinBioVersion = extern struct {
    major_version: u32,
    minor_version: u32,
};

pub const WinBioUnitSchema = extern struct {
    unit_id: u32,
    pool_type: u32,
    biometric_factor: u32,
    sensor_sub_type: u32,
    capabilities: u32,
    device_instance_id: [64]u16,
    description: [64]u16,
    manufacturer: [32]u16,
    model: [32]u16,
    serial_number: [32]u16,
    firmware_version: WinBioVersion,
};

pub const WinBioStorageSchema = extern struct {
    biometric_factor: u32,
    database_id: abi.Guid,
    data_format: abi.Guid,
    attributes: u32,
    file_path: [64]u16,
    connection_string: [64]u16,
};

const MAX_SESSIONS: usize = 16;
const SESSION_MAGIC: u32 = 0x5742_0000;

const BioSession = struct {
    active: bool = false,
    factor: u32 = 0,
    pool_type: u32 = 0,
};

var g_sessions: [MAX_SESSIONS]BioSession = @splat(.{});
var g_unit_schema: WinBioUnitSchema = std.mem.zeroes(WinBioUnitSchema);
var g_storage_schema: WinBioStorageSchema = std.mem.zeroes(WinBioStorageSchema);
var g_schemas_inited: bool = false;

fn ensureSchemas() void {
    if (g_schemas_inited) return;
    g_unit_schema = std.mem.zeroes(WinBioUnitSchema);
    g_unit_schema.unit_id = 1;
    g_unit_schema.pool_type = WINBIO_POOL_SYSTEM;
    g_unit_schema.biometric_factor = WINBIO_TYPE_FINGERPRINT;
    g_unit_schema.firmware_version = .{ .major_version = 1, .minor_version = 0 };
    _ = utf16.asciiToUtf16Buf("VODKA\\BIO_FP_0", &g_unit_schema.device_instance_id);
    _ = utf16.asciiToUtf16Buf("Virtual Fingerprint Reader", &g_unit_schema.description);
    _ = utf16.asciiToUtf16Buf("Vodka", &g_unit_schema.manufacturer);
    _ = utf16.asciiToUtf16Buf("WBF-Sim", &g_unit_schema.model);

    g_storage_schema = std.mem.zeroes(WinBioStorageSchema);
    g_storage_schema.biometric_factor = WINBIO_TYPE_FINGERPRINT;
    g_storage_schema.database_id = .{
        .data1 = 0x10203040,
        .data2 = 0x5060,
        .data3 = 0x7080,
        .data4 = .{ 0x90, 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0, 0x01 },
    };
    _ = utf16.asciiToUtf16Buf("C:\\Windows\\System32\\WinBioDatabase\\default.dat", &g_storage_schema.file_path);
    g_schemas_inited = true;
}

fn getSession(h: u32) ?*BioSession {
    if ((h & 0xFFFF_0000) != SESSION_MAGIC) return null;
    const idx: usize = h & 0xFFFF;
    if (idx >= MAX_SESSIONS or !g_sessions[idx].active) return null;
    return &g_sessions[idx];
}

pub export fn WinBioOpenSession(
    factor: u32,
    pool_type: u32,
    _: u32,
    _: ?[*]const u32,
    _: usize,
    _: ?*const abi.Guid,
    session_handle: ?*u32,
) callconv(abi.win_cc) i32 {
    const out = session_handle orelse return abi.E_POINTER;
    if (factor != WINBIO_TYPE_FINGERPRINT) return WINBIO_E_UNSUPPORTED_FACTOR;
    if (pool_type != WINBIO_POOL_SYSTEM and pool_type != WINBIO_POOL_PRIVATE) return abi.E_INVALIDARG;

    for (&g_sessions, 0..) |*s, idx| {
        if (!s.active) {
            s.* = .{ .active = true, .factor = factor, .pool_type = pool_type };
            out.* = SESSION_MAGIC | @as(u32, @intCast(idx));
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

pub export fn WinBioCloseSession(session_handle: u32) callconv(abi.win_cc) i32 {
    const s = getSession(session_handle) orelse return abi.E_HANDLE;
    s.active = false;
    return abi.S_OK;
}

pub export fn WinBioEnumBiometricUnits(
    factor: u32,
    unit_schema_array: ?*?*WinBioUnitSchema,
    unit_count: ?*usize,
) callconv(abi.win_cc) i32 {
    const out_arr = unit_schema_array orelse return abi.E_POINTER;
    const out_cnt = unit_count orelse return abi.E_POINTER;
    if (factor != WINBIO_TYPE_FINGERPRINT) {
        out_arr.* = null;
        out_cnt.* = 0;
        return WINBIO_E_UNSUPPORTED_FACTOR;
    }
    ensureSchemas();
    out_arr.* = &g_unit_schema;
    out_cnt.* = 1;
    return abi.S_OK;
}

pub export fn WinBioEnumDatabases(
    factor: u32,
    storage_schema_array: ?*?*WinBioStorageSchema,
    storage_count: ?*usize,
) callconv(abi.win_cc) i32 {
    const out_arr = storage_schema_array orelse return abi.E_POINTER;
    const out_cnt = storage_count orelse return abi.E_POINTER;
    if (factor != WINBIO_TYPE_FINGERPRINT) {
        out_arr.* = null;
        out_cnt.* = 0;
        return WINBIO_E_UNSUPPORTED_FACTOR;
    }
    ensureSchemas();
    out_arr.* = &g_storage_schema;
    out_cnt.* = 1;
    return abi.S_OK;
}

pub export fn WinBioVerify(
    session_handle: u32,
    identity: ?*const anyopaque,
    _: u8,
    unit_id: ?*u32,
    match: ?*u8,
    reject_detail: ?*u32,
) callconv(abi.win_cc) i32 {
    _ = getSession(session_handle) orelse return abi.E_HANDLE;
    if (identity == null) return abi.E_INVALIDARG;
    if (unit_id) |u| u.* = 1;
    if (match) |m| m.* = 0;
    if (reject_detail) |r| r.* = 0;
    return WINBIO_E_NO_CAPTURE_DATA;
}

pub export fn WinBioIdentify(
    session_handle: u32,
    unit_id: ?*u32,
    _: ?*anyopaque,
    sub_factor: ?*u8,
    reject_detail: ?*u32,
) callconv(abi.win_cc) i32 {
    _ = getSession(session_handle) orelse return abi.E_HANDLE;
    if (unit_id) |u| u.* = 1;
    if (sub_factor) |sf| sf.* = 0;
    if (reject_detail) |r| r.* = 0;
    return WINBIO_E_NO_CAPTURE_DATA;
}

pub export fn WinBioFree(address: ?*anyopaque) callconv(abi.win_cc) i32 {
    if (address == null) return abi.E_INVALIDARG;
    return abi.S_OK;
}

test "winbio session lifecycle, unit/database enumeration, and verify/identify" {
    var sess: u32 = 0;
    try std.testing.expectEqual(WINBIO_E_UNSUPPORTED_FACTOR, WinBioOpenSession(0x01, WINBIO_POOL_SYSTEM, 0, null, 0, null, &sess));
    try std.testing.expectEqual(abi.S_OK, WinBioOpenSession(WINBIO_TYPE_FINGERPRINT, WINBIO_POOL_SYSTEM, 0, null, 0, null, &sess));

    var units: ?*WinBioUnitSchema = null;
    var ucount: usize = 0;
    try std.testing.expectEqual(abi.S_OK, WinBioEnumBiometricUnits(WINBIO_TYPE_FINGERPRINT, &units, &ucount));
    try std.testing.expectEqual(@as(usize, 1), ucount);
    try std.testing.expectEqual(@as(u32, 1), units.?.unit_id);
    try std.testing.expectEqual(abi.S_OK, WinBioFree(units));

    var dbs: ?*WinBioStorageSchema = null;
    var dcount: usize = 0;
    try std.testing.expectEqual(abi.S_OK, WinBioEnumDatabases(WINBIO_TYPE_FINGERPRINT, &dbs, &dcount));
    try std.testing.expectEqual(@as(usize, 1), dcount);
    try std.testing.expectEqual(abi.S_OK, WinBioFree(dbs));

    var uid: u32 = 0;
    var matched: u8 = 1;
    var reject: u32 = 0;
    var dummy_id: u32 = 1;
    try std.testing.expectEqual(WINBIO_E_NO_CAPTURE_DATA, WinBioVerify(sess, &dummy_id, 0, &uid, &matched, &reject));
    try std.testing.expectEqual(@as(u8, 0), matched);
    try std.testing.expectEqual(WINBIO_E_NO_CAPTURE_DATA, WinBioIdentify(sess, &uid, null, null, &reject));

    try std.testing.expectEqual(abi.S_OK, WinBioCloseSession(sess));
    try std.testing.expectEqual(abi.E_HANDLE, WinBioCloseSession(sess));
}
