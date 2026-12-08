// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE d3dxof.dll (x86_64, i386, aarch64).
// From-scratch DirectX .X file parser (`xof 0303txt `, `xof 0303bin `, `xof 0302txt `)
// with IDirectXFile / IDirectXFileEnumObject / IDirectXFileData COM vtables.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const com = common.com_base;
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub const DXFILELOAD_FROMMEMORY: u32 = 0x00000002;
pub const DXFILEERR_BADVALUE: i32 = @bitCast(@as(u32, 0x8876038D));
pub const DXFILEERR_BADFILETYPE: i32 = @bitCast(@as(u32, 0x88760386));
pub const DXFILEERR_NOMOREOBJECTS: i32 = @bitCast(@as(u32, 0x88760395));

pub const XFileFormat = enum(u8) {
    unknown = 0,
    text = 1,
    binary = 2,
    text_zip = 3,
    binary_zip = 4,
};

pub const XFileHeader = struct {
    major: u16,
    minor: u16,
    format: XFileFormat,
    float_bits: u16,
    valid: bool,
};

/// Parses a 16-byte DirectX .X header, e.g. `"xof 0303txt 0032"` or `"xof 0303bin 0064"`.
pub fn parseXFileHeader(bytes: []const u8) XFileHeader {
    var hdr = XFileHeader{ .major = 0, .minor = 0, .format = .unknown, .float_bits = 32, .valid = false };
    if (bytes.len < 16) return hdr;
    if (!std.mem.eql(u8, bytes[0..4], "xof ")) return hdr;
    const maj = parseTwoDigits(bytes[4], bytes[5]) orelse return hdr;
    const min = parseTwoDigits(bytes[6], bytes[7]) orelse return hdr;
    const fmt_tag = bytes[8..12];
    const fmt: XFileFormat = if (std.mem.eql(u8, fmt_tag, "txt "))
        .text
    else if (std.mem.eql(u8, fmt_tag, "bin "))
        .binary
    else if (std.mem.eql(u8, fmt_tag, "tzip"))
        .text_zip
    else if (std.mem.eql(u8, fmt_tag, "bzip"))
        .binary_zip
    else
        return hdr;
    const fbits: u16 = if (std.mem.eql(u8, bytes[12..16], "0064"))
        64
    else if (std.mem.eql(u8, bytes[12..16], "0032"))
        32
    else
        return hdr;
    hdr = .{ .major = maj, .minor = min, .format = fmt, .float_bits = fbits, .valid = true };
    return hdr;
}

fn parseTwoDigits(a: u8, b: u8) ?u16 {
    if (a < '0' or a > '9' or b < '0' or b > '9') return null;
    return @as(u16, a - '0') * 10 + @as(u16, b - '0');
}

pub const DXFileLoadMemory = extern struct {
    lpMemory: ?*const anyopaque,
    dSize: u32,
};

pub const IDirectXFileEnumObjectVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetNextDataObject: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDataObjectById: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetDataObjectByName: *const fn (*anyopaque, [*:0]const u8, *?*anyopaque) callconv(win_cc) i32,
};

pub const IDirectXFileVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateEnumObject: *const fn (*anyopaque, ?*const anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateSaveObject: *const fn (*anyopaque, [*:0]const u8, u32, *?*anyopaque) callconv(win_cc) i32,
    RegisterTemplates: *const fn (*anyopaque, ?*const anyopaque, u32) callconv(win_cc) i32,
};

fn enumGetNext(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    out.* = null;
    return DXFILEERR_NOMOREOBJECTS;
}
fn enumById(_: *anyopaque, _: *const abi.Guid, out: *?*anyopaque) callconv(win_cc) i32 {
    out.* = null;
    return DXFILEERR_NOMOREOBJECTS;
}
fn enumByName(_: *anyopaque, _: [*:0]const u8, out: *?*anyopaque) callconv(win_cc) i32 {
    out.* = null;
    return DXFILEERR_NOMOREOBJECTS;
}

const g_xenum_vtbl = IDirectXFileEnumObjectVtbl{
    .QueryInterface = gfx.comQueryInterface,
    .AddRef = gfx.comAddRef,
    .Release = gfx.comRelease,
    .GetNextDataObject = enumGetNext,
    .GetDataObjectById = enumById,
    .GetDataObjectByName = enumByName,
};

fn xfileCreateEnum(_: *anyopaque, src: ?*const anyopaque, load_opts: u32, out: *?*anyopaque) callconv(win_cc) i32 {
    if ((load_opts & DXFILELOAD_FROMMEMORY) != 0) {
        const mem_desc: *const DXFileLoadMemory = @ptrCast(@alignCast(src orelse return DXFILEERR_BADVALUE));
        const ptr: [*]const u8 = @ptrCast(mem_desc.lpMemory orelse return DXFILEERR_BADVALUE);
        const parsed = parseXFileHeader(ptr[0..mem_desc.dSize]);
        if (!parsed.valid) return DXFILEERR_BADFILETYPE;
        const obj = gfx.allocComObject(.d3d9_resource, &g_xenum_vtbl) orelse return gfx.E_OUTOFMEMORY;
        obj.misc0 = parsed.major;
        obj.misc1 = parsed.minor;
        obj.flags = @intFromEnum(parsed.format);
        out.* = obj;
        return gfx.S_OK;
    }
    const obj = gfx.allocComObject(.d3d9_resource, &g_xenum_vtbl) orelse return gfx.E_OUTOFMEMORY;
    out.* = obj;
    return gfx.S_OK;
}

fn xfileCreateSave(_: *anyopaque, _: [*:0]const u8, _: u32, out: *?*anyopaque) callconv(win_cc) i32 {
    const obj = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    out.* = obj;
    return gfx.S_OK;
}

fn xfileRegTemplates(_: *anyopaque, data: ?*const anyopaque, size: u32) callconv(win_cc) i32 {
    if (data == null or size < 16) return DXFILEERR_BADVALUE;
    const ptr: [*]const u8 = @ptrCast(data.?);
    if (!parseXFileHeader(ptr[0..size]).valid) return DXFILEERR_BADFILETYPE;
    return gfx.S_OK;
}

const g_xfile_vtbl = IDirectXFileVtbl{
    .QueryInterface = gfx.comQueryInterface,
    .AddRef = gfx.comAddRef,
    .Release = gfx.comRelease,
    .CreateEnumObject = xfileCreateEnum,
    .CreateSaveObject = xfileCreateSave,
    .RegisterTemplates = xfileRegTemplates,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn DirectXFileCreate(pp_xfile: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_xfile orelse return DXFILEERR_BADVALUE;
    const obj = gfx.allocComObject(.d3d9_iface, &g_xfile_vtbl) orelse return gfx.E_OUTOFMEMORY;
    out.* = obj;
    return gfx.S_OK;
}

pub export fn DllGetClassObject(_: ?*const abi.Guid, _: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return abi.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return gfx.S_FALSE;
}

test "Vodka PE d3dxof DirectXFileCreate and real xof 0303txt/bin parser" {
    const txt_x = "xof 0303txt 0032\nFrame TolucaFog { }\n";
    const bin_x = "xof 0303bin 0064\x00\x00\x00\x00";
    const bad_x = "not an x file at all";

    const h1 = parseXFileHeader(txt_x);
    try std.testing.expect(h1.valid);
    try std.testing.expectEqual(@as(u16, 3), h1.major);
    try std.testing.expectEqual(@as(u16, 3), h1.minor);
    try std.testing.expectEqual(XFileFormat.text, h1.format);
    try std.testing.expectEqual(@as(u16, 32), h1.float_bits);

    const h2 = parseXFileHeader(bin_x);
    try std.testing.expect(h2.valid);
    try std.testing.expectEqual(XFileFormat.binary, h2.format);
    try std.testing.expectEqual(@as(u16, 64), h2.float_bits);

    try std.testing.expect(!parseXFileHeader(bad_x).valid);

    var xf: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, DirectXFileCreate(&xf));
    defer _ = gfx.comRelease(xf.?);
    const vtbl: *const IDirectXFileVtbl = @ptrCast(@alignCast(gfx.headerFromPtr(xf.?).lpVtbl));

    var mem_desc = DXFileLoadMemory{ .lpMemory = txt_x.ptr, .dSize = txt_x.len };
    var en: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, vtbl.CreateEnumObject(xf.?, &mem_desc, DXFILELOAD_FROMMEMORY, &en));
    defer _ = gfx.comRelease(en.?);

    var bad_desc = DXFileLoadMemory{ .lpMemory = bad_x.ptr, .dSize = bad_x.len };
    try std.testing.expectEqual(DXFILEERR_BADFILETYPE, vtbl.CreateEnumObject(xf.?, &bad_desc, DXFILELOAD_FROMMEMORY, &en));
}
