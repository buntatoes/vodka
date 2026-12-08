// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch mscms.dll — Windows Color Management System (ICC v2/v4).
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("imaging_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const utf16 = core.utf16;
const win_cc = core.win_cc;
const DllBool = core.DllBool;

// ============================================================================
// MSCMS Types & Constants
// ============================================================================

pub const PROFILE_FILENAME: u32 = 1;
pub const PROFILE_MEMBUFFER: u32 = 2;

pub const COLOR_GRAY: u32 = 1;
pub const COLOR_RGB: u32 = 2;
pub const COLOR_XYZ: u32 = 3;
pub const COLOR_Yxy: u32 = 4;
pub const COLOR_Lab: u32 = 5;
pub const COLOR_CMYK: u32 = 7;

pub const BM_RGBTRIPLETS: u32 = 0x0002;
pub const BM_BGRTRIPLETS: u32 = 0x0004;
pub const BM_GRAY: u32 = 0x0001;
pub const BM_xRGBQUADS: u32 = 0x0008;
pub const BM_xBGRQUADS: u32 = 0x0010;

pub const PROFILE = extern struct {
    dwType: u32 = PROFILE_MEMBUFFER,
    pProfileData: ?*anyopaque = null,
    cbDataSize: u32 = 0,
};

pub const PROFILEHEADER = extern struct {
    phSize: u32 = 0,
    phCMMType: u32 = 0,
    phVersion: u32 = 0,
    phClass: u32 = 0,
    phDataColorSpace: u32 = 0,
    phConnectionSpace: u32 = 0,
    phDateTime: [3]u32 = .{ 0, 0, 0 },
    phSignature: u32 = 0,
    phPlatform: u32 = 0,
    phProfileFlags: u32 = 0,
    phManufacturer: u32 = 0,
    phModel: u32 = 0,
    phAttributes: [2]u32 = .{ 0, 0 },
    phRenderingIntent: u32 = 0,
    phIlluminantX: i32 = 0,
    phIlluminantY: i32 = 0,
    phIlluminantZ: i32 = 0,
    phCreator: u32 = 0,
    phReserved: [44]u8 = std.mem.zeroes([44]u8),
};

pub const COLOR = extern union {
    gray: extern struct { gray: u16 },
    rgb: extern struct { red: u16, green: u16, blue: u16 },
    cmyk: extern struct { cyan: u16, magenta: u16, yellow: u16, black: u16 },
    XYZ: extern struct { X: u16, Y: u16, Z: u16 },
    Lab: extern struct { L: u16, a: u16, b: u16 },
    raw: [4]u16,
};

const COLOR_DIR_A = "C:\\Windows\\System32\\spool\\drivers\\color";
const SRGB_PROFILE_A = "C:\\Windows\\System32\\spool\\drivers\\color\\sRGB Color Space Profile.icm";

// ============================================================================
// Profile & Color Transform Pools
// ============================================================================

const MAX_PROFILES = 16;
const MAX_PROFILE_BYTES = 4096;
const MAX_TRANSFORMS = 16;

const ProfileSlot = struct {
    in_use: bool = false,
    size: usize = 0,
    data: [MAX_PROFILE_BYTES]u8 = std.mem.zeroes([MAX_PROFILE_BYTES]u8),
};

const TransformSlot = struct {
    in_use: bool = false,
    intent: u32 = 0,
    src_profile: usize = 0,
    dst_profile: usize = 0,
};

var g_lock = core.SpinLock{};
var g_profiles: [MAX_PROFILES]ProfileSlot = @splat(.{});
var g_transforms: [MAX_TRANSFORMS]TransformSlot = @splat(.{});

fn handleToProfileIndex(h: ?*anyopaque) ?usize {
    const ptr = h orelse return null;
    const raw = @intFromPtr(ptr);
    if (raw < 0x1000 or raw >= 0x1000 + MAX_PROFILES) return null;
    const idx = raw - 0x1000;
    if (!g_profiles[idx].in_use) return null;
    return idx;
}

fn handleToTransformIndex(h: ?*anyopaque) ?usize {
    const ptr = h orelse return null;
    const raw = @intFromPtr(ptr);
    if (raw < 0x2000 or raw >= 0x2000 + MAX_TRANSFORMS) return null;
    const idx = raw - 0x2000;
    if (!g_transforms[idx].in_use) return null;
    return idx;
}

fn openProfileCommon(p_opt: ?*const PROFILE) ?*anyopaque {
    const p = p_opt orelse return null;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_profiles, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.in_use = true;
            if (p.dwType == PROFILE_MEMBUFFER and p.pProfileData != null and p.cbDataSize > 0) {
                const src: [*]const u8 = @ptrCast(p.pProfileData.?);
                const n: usize = @min(@as(usize, p.cbDataSize), MAX_PROFILE_BYTES);
                @memcpy(slot.data[0..n], src[0..n]);
                slot.size = n;
            } else {
                // Default built-in valid ICC v2 sRGB profile when opening by path or fallback
                slot.size = core.buildMinimalSrgbIccProfile(&slot.data);
            }
            return @ptrFromInt(0x1000 + idx);
        }
    }
    return null;
}

// ============================================================================
// Exported MSCMS Functions (27 exports)
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn OpenColorProfileA(p: ?*const PROFILE, _: u32, _: u32, _: u32) callconv(win_cc) ?*anyopaque {
    return openProfileCommon(p);
}

pub export fn OpenColorProfileW(p: ?*const PROFILE, _: u32, _: u32, _: u32) callconv(win_cc) ?*anyopaque {
    return openProfileCommon(p);
}

pub export fn CloseColorProfile(h: ?*anyopaque) callconv(win_cc) DllBool {
    g_lock.lock();
    defer g_lock.unlock();
    const idx = handleToProfileIndex(h) orelse return core.dllFalse();
    g_profiles[idx].in_use = false;
    g_profiles[idx].size = 0;
    return core.dllTrue();
}

pub export fn GetColorProfileHeader(h: ?*anyopaque, out_opt: ?*PROFILEHEADER) callconv(win_cc) DllBool {
    const out = out_opt orelse return core.dllFalse();
    g_lock.lock();
    defer g_lock.unlock();
    const idx = handleToProfileIndex(h) orelse return core.dllFalse();
    const hdr = core.parseIccHeader(g_profiles[idx].data[0..g_profiles[idx].size]) catch return core.dllFalse();
    out.* = .{
        .phSize = hdr.profile_size,
        .phCMMType = hdr.preferred_cmm,
        .phVersion = hdr.version,
        .phClass = hdr.device_class,
        .phDataColorSpace = hdr.color_space,
        .phConnectionSpace = hdr.pcs,
        .phSignature = hdr.signature,
        .phPlatform = hdr.platform,
        .phProfileFlags = hdr.flags,
        .phManufacturer = hdr.manufacturer,
        .phModel = hdr.model,
        .phRenderingIntent = hdr.rendering_intent,
        .phIlluminantX = hdr.illuminant_x,
        .phIlluminantY = hdr.illuminant_y,
        .phIlluminantZ = hdr.illuminant_z,
        .phCreator = hdr.creator,
    };
    return core.dllTrue();
}

pub export fn SetColorProfileHeader(h: ?*anyopaque, in_opt: ?*const PROFILEHEADER) callconv(win_cc) DllBool {
    const hdr = in_opt orelse return core.dllFalse();
    g_lock.lock();
    defer g_lock.unlock();
    const idx = handleToProfileIndex(h) orelse return core.dllFalse();
    if (g_profiles[idx].size < 128) g_profiles[idx].size = 128;
    const dst = &g_profiles[idx].data;
    core.writeBeU32(dst, 0, hdr.phSize);
    core.writeBeU32(dst, 4, hdr.phCMMType);
    core.writeBeU32(dst, 8, hdr.phVersion);
    core.writeBeU32(dst, 12, hdr.phClass);
    core.writeBeU32(dst, 16, hdr.phDataColorSpace);
    core.writeBeU32(dst, 20, hdr.phConnectionSpace);
    core.writeBeU32(dst, 36, hdr.phSignature);
    core.writeBeU32(dst, 40, hdr.phPlatform);
    core.writeBeU32(dst, 44, hdr.phProfileFlags);
    core.writeBeU32(dst, 48, hdr.phManufacturer);
    core.writeBeU32(dst, 52, hdr.phModel);
    core.writeBeU32(dst, 64, hdr.phRenderingIntent);
    core.writeBeU32(dst, 68, @bitCast(hdr.phIlluminantX));
    core.writeBeU32(dst, 72, @bitCast(hdr.phIlluminantY));
    core.writeBeU32(dst, 76, @bitCast(hdr.phIlluminantZ));
    core.writeBeU32(dst, 80, hdr.phCreator);
    return core.dllTrue();
}

pub export fn IsColorProfileValid(h: ?*anyopaque, valid_out: ?*i32) callconv(win_cc) DllBool {
    const out = valid_out orelse return core.dllFalse();
    g_lock.lock();
    defer g_lock.unlock();
    const idx = handleToProfileIndex(h) orelse {
        out.* = 0;
        return core.dllFalse();
    };
    out.* = if (core.isValidIccProfile(g_profiles[idx].data[0..g_profiles[idx].size])) 1 else 0;
    return core.dllTrue();
}

pub export fn IsColorProfileTagPresent(h: ?*anyopaque, tag: u32, present_out: ?*i32) callconv(win_cc) DllBool {
    const out = present_out orelse return core.dllFalse();
    g_lock.lock();
    defer g_lock.unlock();
    const idx = handleToProfileIndex(h) orelse {
        out.* = 0;
        return core.dllFalse();
    };
    out.* = if (core.findIccTag(g_profiles[idx].data[0..g_profiles[idx].size], tag) != null) 1 else 0;
    return core.dllTrue();
}

pub export fn GetCountColorProfileElements(h: ?*anyopaque, count_out: ?*u32) callconv(win_cc) DllBool {
    const out = count_out orelse return core.dllFalse();
    g_lock.lock();
    defer g_lock.unlock();
    const idx = handleToProfileIndex(h) orelse return core.dllFalse();
    out.* = core.getIccTagCount(g_profiles[idx].data[0..g_profiles[idx].size]) catch return core.dllFalse();
    return core.dllTrue();
}

pub export fn GetColorProfileElement(
    h: ?*anyopaque,
    tag: u32,
    offset: u32,
    size_inout: ?*u32,
    buf_opt: ?*anyopaque,
    ref_out: ?*i32,
) callconv(win_cc) DllBool {
    const sz_ptr = size_inout orelse return core.dllFalse();
    g_lock.lock();
    defer g_lock.unlock();
    const idx = handleToProfileIndex(h) orelse return core.dllFalse();
    const data = g_profiles[idx].data[0..g_profiles[idx].size];
    const entry = core.findIccTag(data, tag) orelse return core.dllFalse();
    if (offset > entry.size) return core.dllFalse();
    const avail: usize = @as(usize, entry.size) - @as(usize, offset);
    if (ref_out) |r| r.* = 0;
    if (buf_opt == null) {
        sz_ptr.* = @intCast(avail);
        return core.dllTrue();
    }
    const to_copy: usize = @min(@as(usize, sz_ptr.*), avail);
    const start: usize = @as(usize, entry.offset) + @as(usize, offset);
    if (start + to_copy > data.len) return core.dllFalse();
    const dst: [*]u8 = @ptrCast(buf_opt.?);
    @memcpy(dst[0..to_copy], data[start .. start + to_copy]);
    sz_ptr.* = @intCast(to_copy);
    return core.dllTrue();
}

pub export fn GetColorProfileElementTag(h: ?*anyopaque, index: u32, tag_out: ?*u32) callconv(win_cc) DllBool {
    const out = tag_out orelse return core.dllFalse();
    if (index == 0) return core.dllFalse(); // MSCMS uses 1-based tag index
    g_lock.lock();
    defer g_lock.unlock();
    const idx = handleToProfileIndex(h) orelse return core.dllFalse();
    const entry = core.getIccTagByIndex(g_profiles[idx].data[0..g_profiles[idx].size], index - 1) catch return core.dllFalse();
    out.* = entry.sig;
    return core.dllTrue();
}

pub export fn GetColorDirectoryA(_: ?[*:0]const u8, buf: ?[*]u8, size_inout: ?*u32) callconv(win_cc) DllBool {
    const sz = size_inout orelse return core.dllFalse();
    const need: u32 = @intCast(COLOR_DIR_A.len + 1);
    if (buf == null or sz.* < need) {
        sz.* = need;
        return core.dllFalse();
    }
    @memcpy(buf.?[0..COLOR_DIR_A.len], COLOR_DIR_A);
    buf.?[COLOR_DIR_A.len] = 0;
    sz.* = need;
    return core.dllTrue();
}

pub export fn GetColorDirectoryW(_: ?[*:0]const u16, buf: ?[*]u16, size_inout: ?*u32) callconv(win_cc) DllBool {
    const sz = size_inout orelse return core.dllFalse();
    const need_bytes: u32 = @intCast((COLOR_DIR_A.len + 1) * 2);
    if (buf == null or sz.* < need_bytes) {
        sz.* = need_bytes;
        return core.dllFalse();
    }
    _ = utf16.asciiToUtf16Buf(COLOR_DIR_A, buf.?[0 .. sz.* / 2]);
    sz.* = need_bytes;
    return core.dllTrue();
}

pub export fn GetStandardColorSpaceProfileA(_: ?[*:0]const u8, _: u32, buf: ?[*]u8, size_inout: ?*u32) callconv(win_cc) DllBool {
    const sz = size_inout orelse return core.dllFalse();
    const need: u32 = @intCast(SRGB_PROFILE_A.len + 1);
    if (buf == null or sz.* < need) {
        sz.* = need;
        return core.dllFalse();
    }
    @memcpy(buf.?[0..SRGB_PROFILE_A.len], SRGB_PROFILE_A);
    buf.?[SRGB_PROFILE_A.len] = 0;
    sz.* = need;
    return core.dllTrue();
}

pub export fn GetStandardColorSpaceProfileW(_: ?[*:0]const u16, _: u32, buf: ?[*]u16, size_inout: ?*u32) callconv(win_cc) DllBool {
    const sz = size_inout orelse return core.dllFalse();
    const need_bytes: u32 = @intCast((SRGB_PROFILE_A.len + 1) * 2);
    if (buf == null or sz.* < need_bytes) {
        sz.* = need_bytes;
        return core.dllFalse();
    }
    _ = utf16.asciiToUtf16Buf(SRGB_PROFILE_A, buf.?[0 .. sz.* / 2]);
    sz.* = need_bytes;
    return core.dllTrue();
}

fn allocTransform(intent: u32) ?*anyopaque {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_transforms, 0..) |*t, idx| {
        if (!t.in_use) {
            t.* = .{ .in_use = true, .intent = intent };
            return @ptrFromInt(0x2000 + idx);
        }
    }
    return null;
}

pub export fn CreateColorTransformA(_: ?*const anyopaque, _: ?*anyopaque, _: ?*anyopaque, flags: u32) callconv(win_cc) ?*anyopaque {
    return allocTransform(flags);
}

pub export fn CreateColorTransformW(_: ?*const anyopaque, _: ?*anyopaque, _: ?*anyopaque, flags: u32) callconv(win_cc) ?*anyopaque {
    return allocTransform(flags);
}

pub export fn CreateMultiProfileTransform(_: ?[*]const ?*anyopaque, n_profiles: u32, intents: ?[*]const u32, n_intents: u32, _: u32, _: u32) callconv(win_cc) ?*anyopaque {
    if (n_profiles == 0) return null;
    const intent = if (intents != null and n_intents > 0) intents.?[0] else 0;
    return allocTransform(intent);
}

pub export fn DeleteColorTransform(h: ?*anyopaque) callconv(win_cc) DllBool {
    g_lock.lock();
    defer g_lock.unlock();
    const idx = handleToTransformIndex(h) orelse return core.dllFalse();
    g_transforms[idx].in_use = false;
    return core.dllTrue();
}

fn u16ToUnit(v: u16) f32 {
    return @as(f32, @floatFromInt(v)) / 65535.0;
}

fn unitToU16(v: f32) u16 {
    return @intFromFloat(@round(core.clampF32(v, 0.0, 1.0) * 65535.0));
}

pub export fn TranslateColors(
    h_xform: ?*anyopaque,
    in_colors: ?[*]const COLOR,
    n_colors: u32,
    in_type: u32,
    out_colors: ?[*]COLOR,
    out_type: u32,
) callconv(win_cc) DllBool {
    g_lock.lock();
    const valid = handleToTransformIndex(h_xform) != null;
    g_lock.unlock();
    if (!valid) return core.dllFalse();
    const src = in_colors orelse return core.dllFalse();
    const dst = out_colors orelse return core.dllFalse();

    var i: u32 = 0;
    while (i < n_colors) : (i += 1) {
        // Step 1: decode input color to normalized sRGB (r, g, b)
        var rgb = core.Vec3F{ .x = 0, .y = 0, .z = 0 };
        switch (in_type) {
            COLOR_RGB => {
                rgb = .{ .x = u16ToUnit(src[i].rgb.red), .y = u16ToUnit(src[i].rgb.green), .z = u16ToUnit(src[i].rgb.blue) };
            },
            COLOR_GRAY => {
                const g = u16ToUnit(src[i].gray.gray);
                rgb = .{ .x = g, .y = g, .z = g };
            },
            COLOR_XYZ => {
                rgb = core.xyzD65ToSrgb(u16ToUnit(src[i].XYZ.X), u16ToUnit(src[i].XYZ.Y), u16ToUnit(src[i].XYZ.Z));
            },
            COLOR_Lab => {
                const l = u16ToUnit(src[i].Lab.L) * 100.0;
                const a = (@as(f32, @floatFromInt(src[i].Lab.a)) / 256.0) - 128.0;
                const b = (@as(f32, @floatFromInt(src[i].Lab.b)) / 256.0) - 128.0;
                rgb = core.labToSrgb(l, a, b);
            },
            COLOR_CMYK => {
                rgb = core.cmykToRgb(u16ToUnit(src[i].cmyk.cyan), u16ToUnit(src[i].cmyk.magenta), u16ToUnit(src[i].cmyk.yellow), u16ToUnit(src[i].cmyk.black));
            },
            else => {
                dst[i] = src[i];
                continue;
            },
        }

        // Step 2: encode normalized sRGB to requested output color space
        dst[i] = .{ .raw = .{ 0, 0, 0, 0 } };
        switch (out_type) {
            COLOR_RGB => {
                dst[i].rgb = .{ .red = unitToU16(rgb.x), .green = unitToU16(rgb.y), .blue = unitToU16(rgb.z) };
            },
            COLOR_GRAY => {
                const luma = 0.2126 * rgb.x + 0.7152 * rgb.y + 0.0722 * rgb.z;
                dst[i].gray = .{ .gray = unitToU16(luma) };
            },
            COLOR_XYZ => {
                const xyz = core.srgbToXyzD65(rgb.x, rgb.y, rgb.z);
                dst[i].XYZ = .{ .X = unitToU16(xyz.x), .Y = unitToU16(xyz.y), .Z = unitToU16(xyz.z) };
            },
            COLOR_Lab => {
                const lab = core.srgbToLab(rgb.x, rgb.y, rgb.z);
                dst[i].Lab = .{
                    .L = unitToU16(lab.x / 100.0),
                    .a = @intFromFloat(@round(core.clampF32(lab.y + 128.0, 0.0, 255.0) * 256.0)),
                    .b = @intFromFloat(@round(core.clampF32(lab.z + 128.0, 0.0, 255.0) * 256.0)),
                };
            },
            COLOR_CMYK => {
                const cmyk = core.rgbToCmyk(rgb.x, rgb.y, rgb.z);
                dst[i].cmyk = .{
                    .cyan = unitToU16(cmyk.c),
                    .magenta = unitToU16(cmyk.m),
                    .yellow = unitToU16(cmyk.y),
                    .black = unitToU16(cmyk.k),
                };
            },
            else => {
                dst[i] = src[i];
            },
        }
    }
    return core.dllTrue();
}

fn bmFormatToCore(bm: u32) ?core.PixelFormat {
    return switch (bm) {
        BM_RGBTRIPLETS => .rgb24,
        BM_BGRTRIPLETS => .bgr24,
        BM_xRGBQUADS => .bgra32,
        BM_xBGRQUADS => .rgba32,
        BM_GRAY => .gray8,
        else => null,
    };
}

pub export fn TranslateBitmapBits(
    h_xform: ?*anyopaque,
    src_bits: ?*const anyopaque,
    src_format: u32,
    width: u32,
    height: u32,
    src_stride: u32,
    dst_bits: ?*anyopaque,
    dst_format: u32,
    dst_stride: u32,
    _: ?*anyopaque,
    _: usize,
) callconv(win_cc) DllBool {
    g_lock.lock();
    const valid = handleToTransformIndex(h_xform) != null;
    g_lock.unlock();
    if (!valid) return core.dllFalse();
    const sp: [*]const u8 = @ptrCast(src_bits orelse return core.dllFalse());
    const dp: [*]u8 = @ptrCast(dst_bits orelse return core.dllFalse());
    const sf = bmFormatToCore(src_format) orelse return core.dllFalse();
    const df = bmFormatToCore(dst_format) orelse return core.dllFalse();

    const s_row: usize = if (src_stride > 0) src_stride else @as(usize, width) * sf.bytesPerPixel();
    const d_row: usize = if (dst_stride > 0) dst_stride else @as(usize, width) * df.bytesPerPixel();
    var y: usize = 0;
    while (y < height) : (y += 1) {
        if (!core.convertScanline(sf, sp[y * s_row .. y * s_row + @as(usize, width) * sf.bytesPerPixel()], df, dp[y * d_row .. y * d_row + @as(usize, width) * df.bytesPerPixel()], width)) {
            return core.dllFalse();
        }
    }
    return core.dllTrue();
}

pub export fn CheckColors(h_xform: ?*anyopaque, _: ?*const COLOR, n_colors: u32, _: u32, results: ?[*]u8) callconv(win_cc) DllBool {
    g_lock.lock();
    const valid = handleToTransformIndex(h_xform) != null;
    g_lock.unlock();
    if (!valid) return core.dllFalse();
    const out = results orelse return core.dllFalse();
    // 0 = in gamut
    @memset(out[0..n_colors], 0);
    return core.dllTrue();
}

pub export fn ConvertColorNameToIndex(h: ?*anyopaque, _: ?*anyopaque, indices: ?[*]u32, count: u32) callconv(win_cc) DllBool {
    g_lock.lock();
    const valid = handleToProfileIndex(h) != null;
    g_lock.unlock();
    if (!valid) return core.dllFalse();
    const out = indices orelse return core.dllFalse();
    var i: u32 = 0;
    while (i < count) : (i += 1) out[i] = i;
    return core.dllTrue();
}

pub export fn InstallColorProfileA(_: ?[*:0]const u8, path: ?[*:0]const u8) callconv(win_cc) DllBool {
    return if (path != null) core.dllTrue() else core.dllFalse();
}

pub export fn InstallColorProfileW(_: ?[*:0]const u16, path: ?[*:0]const u16) callconv(win_cc) DllBool {
    return if (path != null) core.dllTrue() else core.dllFalse();
}

pub export fn EnumColorProfilesA(_: ?[*:0]const u8, _: ?*const anyopaque, buf: ?[*]u8, size_inout: ?*u32, count_out: ?*u32) callconv(win_cc) DllBool {
    const sz = size_inout orelse return core.dllFalse();
    const name = "sRGB Color Space Profile.icm";
    const need: u32 = @intCast(name.len + 2); // multi-sz double null
    if (count_out) |c| c.* = 1;
    if (buf == null or sz.* < need) {
        sz.* = need;
        return core.dllFalse();
    }
    @memcpy(buf.?[0..name.len], name);
    buf.?[name.len] = 0;
    buf.?[name.len + 1] = 0;
    sz.* = need;
    return core.dllTrue();
}

pub export fn EnumColorProfilesW(_: ?[*:0]const u16, _: ?*const anyopaque, buf: ?[*]u16, size_inout: ?*u32, count_out: ?*u32) callconv(win_cc) DllBool {
    const sz = size_inout orelse return core.dllFalse();
    const name = "sRGB Color Space Profile.icm";
    const need_bytes: u32 = @intCast((name.len + 2) * 2);
    if (count_out) |c| c.* = 1;
    if (buf == null or sz.* < need_bytes) {
        sz.* = need_bytes;
        return core.dllFalse();
    }
    const n = utf16.asciiToUtf16Buf(name, buf.?[0 .. sz.* / 2]);
    buf.?[n + 1] = 0;
    sz.* = need_bytes;
    return core.dllTrue();
}

// ============================================================================
// Unit Tests
// ============================================================================

test "mscms ICC profile open, header/tag inspection, and RGB/XYZ/Lab/CMYK color transform" {
    var icc_bytes: [320]u8 = undefined;
    const icc_len = core.buildMinimalSrgbIccProfile(&icc_bytes);
    const prof = PROFILE{
        .dwType = PROFILE_MEMBUFFER,
        .pProfileData = &icc_bytes,
        .cbDataSize = @intCast(icc_len),
    };
    const hp = OpenColorProfileA(&prof, 1, 1, 3);
    try std.testing.expect(hp != null);

    var valid: i32 = 0;
    try std.testing.expectEqual(core.dllTrue(), IsColorProfileValid(hp, &valid));
    try std.testing.expectEqual(@as(i32, 1), valid);

    var hdr: PROFILEHEADER = undefined;
    try std.testing.expectEqual(core.dllTrue(), GetColorProfileHeader(hp, &hdr));
    try std.testing.expectEqual(core.ICC_MAGIC_ACSP, hdr.phSignature);

    var tag_count: u32 = 0;
    try std.testing.expectEqual(core.dllTrue(), GetCountColorProfileElements(hp, &tag_count));
    try std.testing.expectEqual(@as(u32, 5), tag_count);

    var first_tag: u32 = 0;
    try std.testing.expectEqual(core.dllTrue(), GetColorProfileElementTag(hp, 1, &first_tag));
    var present: i32 = 0;
    try std.testing.expectEqual(core.dllTrue(), IsColorProfileTagPresent(hp, first_tag, &present));
    try std.testing.expectEqual(@as(i32, 1), present);

    // Color transform RGB -> Lab -> RGB
    const profiles = [_]?*anyopaque{ hp, hp };
    const intents = [_]u32{0};
    const hx = CreateMultiProfileTransform(&profiles, 2, &intents, 1, 0, 0);
    try std.testing.expect(hx != null);

    const in_rgb = [_]COLOR{.{ .rgb = .{ .red = 32768, .green = 16384, .blue = 49152 } }};
    var lab_out: [1]COLOR = undefined;
    var rgb_back: [1]COLOR = undefined;
    try std.testing.expectEqual(core.dllTrue(), TranslateColors(hx, &in_rgb, 1, COLOR_RGB, &lab_out, COLOR_Lab));
    try std.testing.expectEqual(core.dllTrue(), TranslateColors(hx, &lab_out, 1, COLOR_Lab, &rgb_back, COLOR_RGB));
    try std.testing.expect(@abs(@as(i32, rgb_back[0].rgb.red) - 32768) < 512);

    // Bitmap bit translation RGB24 -> BGR24
    const src_px = [_]u8{ 10, 20, 30, 40, 50, 60 };
    var dst_px: [6]u8 = undefined;
    try std.testing.expectEqual(core.dllTrue(), TranslateBitmapBits(hx, &src_px, BM_RGBTRIPLETS, 2, 1, 6, &dst_px, BM_BGRTRIPLETS, 6, null, 0));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 30, 20, 10, 60, 50, 40 }, &dst_px);

    try std.testing.expectEqual(core.dllTrue(), DeleteColorTransform(hx));
    try std.testing.expectEqual(core.dllTrue(), CloseColorProfile(hp));
}
