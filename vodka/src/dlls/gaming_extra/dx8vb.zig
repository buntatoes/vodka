// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dx8vb.dll (x86_64, i386, aarch64).
// From-scratch DirectX 8 for Visual Basic COM server and math/buffer exports.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const core = @import("gaming_extra_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const Vec2 = extern struct { x: f32, y: f32 };
pub const Vec3 = extern struct { x: f32, y: f32, z: f32 };
pub const Vec4 = extern struct { x: f32, y: f32, z: f32, w: f32 };
pub const Mat4 = extern struct { m: [16]f32 };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllGetClassObject(rclsid: ?*const core.Guid, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = core.CLSID_DirectX8,
        .iid = core.IID_IUnknown,
        .instance = &com_base.g_empty_factory,
    }};
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

// Color helpers
pub export fn VB_D3DColorRGBA(r: i32, g: i32, b: i32, a: i32) callconv(win_cc) u32 {
    return ((@as(u32, @intCast(a & 0xFF)) << 24) |
        (@as(u32, @intCast(r & 0xFF)) << 16) |
        (@as(u32, @intCast(g & 0xFF)) << 8) |
        @as(u32, @intCast(b & 0xFF)));
}
pub export fn VB_D3DColorARGB(a: i32, r: i32, g: i32, b: i32) callconv(win_cc) u32 {
    return VB_D3DColorRGBA(r, g, b, a);
}
pub export fn VB_D3DColorXRGB(r: i32, g: i32, b: i32) callconv(win_cc) u32 {
    return VB_D3DColorRGBA(r, g, b, 0xFF);
}
pub export fn VB_D3DColorMake(r: f32, g: f32, b: f32, a: f32) callconv(win_cc) u32 {
    const ri: i32 = @intFromFloat(std.math.clamp(r, 0.0, 1.0) * 255.0);
    const gi: i32 = @intFromFloat(std.math.clamp(g, 0.0, 1.0) * 255.0);
    const bi: i32 = @intFromFloat(std.math.clamp(b, 0.0, 1.0) * 255.0);
    const ai: i32 = @intFromFloat(std.math.clamp(a, 0.0, 1.0) * 255.0);
    return VB_D3DColorRGBA(ri, gi, bi, ai);
}

// Core Vec2/Vec3/Vec4/Matrix helpers
pub export fn VB_D3DXVec2Length(v: ?*const Vec2) callconv(win_cc) f32 {
    const p = v orelse return 0;
    return @sqrt(p.x * p.x + p.y * p.y);
}
pub export fn VB_D3DXVec2LengthSq(v: ?*const Vec2) callconv(win_cc) f32 {
    const p = v orelse return 0;
    return p.x * p.x + p.y * p.y;
}
pub export fn VB_D3DXVec2Dot(a: ?*const Vec2, b: ?*const Vec2) callconv(win_cc) f32 {
    if (a == null or b == null) return 0;
    return a.?.x * b.?.x + a.?.y * b.?.y;
}
pub export fn VB_D3DXVec2CCW(a: ?*const Vec2, b: ?*const Vec2) callconv(win_cc) f32 {
    if (a == null or b == null) return 0;
    return a.?.x * b.?.y - a.?.y * b.?.x;
}
pub export fn VB_D3DXVec2Add(out: ?*Vec2, a: ?*const Vec2, b: ?*const Vec2) callconv(win_cc) ?*Vec2 {
    if (out != null and a != null and b != null) out.?.* = .{ .x = a.?.x + b.?.x, .y = a.?.y + b.?.y };
    return out;
}
pub export fn VB_D3DXVec2Subtract(out: ?*Vec2, a: ?*const Vec2, b: ?*const Vec2) callconv(win_cc) ?*Vec2 {
    if (out != null and a != null and b != null) out.?.* = .{ .x = a.?.x - b.?.x, .y = a.?.y - b.?.y };
    return out;
}
pub export fn VB_D3DXVec3Length(v: ?*const Vec3) callconv(win_cc) f32 {
    const p = v orelse return 0;
    return @sqrt(p.x * p.x + p.y * p.y + p.z * p.z);
}
pub export fn VB_D3DXVec3LengthSq(v: ?*const Vec3) callconv(win_cc) f32 {
    const p = v orelse return 0;
    return p.x * p.x + p.y * p.y + p.z * p.z;
}
pub export fn VB_D3DXVec3Dot(a: ?*const Vec3, b: ?*const Vec3) callconv(win_cc) f32 {
    if (a == null or b == null) return 0;
    return a.?.x * b.?.x + a.?.y * b.?.y + a.?.z * b.?.z;
}
pub export fn VB_D3DXVec3Cross(out: ?*Vec3, a: ?*const Vec3, b: ?*const Vec3) callconv(win_cc) ?*Vec3 {
    if (out != null and a != null and b != null) {
        out.?.* = .{
            .x = a.?.y * b.?.z - a.?.z * b.?.y,
            .y = a.?.z * b.?.x - a.?.x * b.?.z,
            .z = a.?.x * b.?.y - a.?.y * b.?.x,
        };
    }
    return out;
}
pub export fn VB_D3DXVec3Add(out: ?*Vec3, a: ?*const Vec3, b: ?*const Vec3) callconv(win_cc) ?*Vec3 {
    if (out != null and a != null and b != null) out.?.* = .{ .x = a.?.x + b.?.x, .y = a.?.y + b.?.y, .z = a.?.z + b.?.z };
    return out;
}
pub export fn VB_D3DXVec3Subtract(out: ?*Vec3, a: ?*const Vec3, b: ?*const Vec3) callconv(win_cc) ?*Vec3 {
    if (out != null and a != null and b != null) out.?.* = .{ .x = a.?.x - b.?.x, .y = a.?.y - b.?.y, .z = a.?.z - b.?.z };
    return out;
}
pub export fn VB_D3DXMatrixIdentity(out: ?*Mat4) callconv(win_cc) ?*Mat4 {
    if (out) |m| m.m = .{ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 };
    return out;
}
pub export fn DXCopyMemory(dst: ?[*]u8, src: ?[*]const u8, len: u32) callconv(win_cc) i32 {
    if (dst == null or src == null) return core.E_INVALIDARG;
    @memcpy(dst.?[0..len], src.?[0..len]);
    return core.S_OK;
}

// Remaining VB_D3DX / Buffer compatibility exports
fn vbNotImpl() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}

comptime {
    const names = [_][]const u8{
        "VB_D3DXVec2Minimize",              "VB_D3DXVec2Maximize",            "VB_D3DXVec2Scale",
        "VB_D3DXVec2Lerp",                  "VB_D3DXVec2Normalize",           "VB_D3DXVec2Hermite",
        "VB_D3DXVec2BaryCentric",           "VB_D3DXVec2Transform",           "VB_D3DXVec2TransformCoord",
        "VB_D3DXVec2TransformNormal",       "VB_D3DXVec2CatmullRom",          "VB_D3DXVec3Minimize",
        "VB_D3DXVec3Maximize",              "VB_D3DXVec3Scale",               "VB_D3DXVec3Lerp",
        "VB_D3DXVec3Normalize",             "VB_D3DXVec3Hermite",             "VB_D3DXVec3BaryCentric",
        "VB_D3DXVec3Transform",             "VB_D3DXVec3TransformCoord",      "VB_D3DXVec3TransformNormal",
        "VB_D3DXVec3CatmullRom",            "VB_D3DXVec3Project",             "VB_D3DXVec3Unproject",
        "VB_D3DXVec4Length",                "VB_D3DXVec4LengthSq",            "VB_D3DXVec4Dot",
        "VB_D3DXVec4Add",                   "VB_D3DXVec4Subtract",            "VB_D3DXVec4Minimize",
        "VB_D3DXVec4Maximize",              "VB_D3DXVec4Scale",               "VB_D3DXVec4Lerp",
        "VB_D3DXVec4Cross",                 "VB_D3DXVec4Normalize",           "VB_D3DXVec4Hermite",
        "VB_D3DXVec4BaryCentric",           "VB_D3DXVec4Transform",           "VB_D3DXVec4CatmullRom",
        "VB_D3DXMatrixIsIdentity",          "VB_D3DXMatrixfDeterminant",      "VB_D3DXMatrixMultiply",
        "VB_D3DXMatrixTranspose",           "VB_D3DXMatrixInverse",           "VB_D3DXMatrixScaling",
        "VB_D3DXMatrixTranslation",         "VB_D3DXMatrixRotationX",         "VB_D3DXMatrixRotationY",
        "VB_D3DXMatrixRotationZ",           "VB_D3DXMatrixRotationAxis",      "VB_D3DXMatrixRotationQuaternion",
        "VB_D3DXMatrixRotationYawPitchRoll","VB_D3DXMatrixTransformation",    "VB_D3DXMatrixAffineTransformation",
        "VB_D3DXMatrixLookAtRH",            "VB_D3DXMatrixLookAtLH",          "VB_D3DXMatrixPerspectiveRH",
        "VB_D3DXMatrixPerspectiveLH",       "VB_D3DXMatrixPerspectiveFovRH",  "VB_D3DXMatrixPerspectiveFovLH",
        "VB_D3DXMatrixPerspectiveOffCenterRH", "VB_D3DXMatrixPerspectiveOffCenterLH",
        "VB_D3DXMatrixOrthoRH",             "VB_D3DXMatrixOrthoLH",           "VB_D3DXMatrixOrthoOffCenterRH",
        "VB_D3DXMatrixOrthoOffCenterLH",    "VB_D3DXMatrixShadow",            "VB_D3DXMatrixReflect",
        "VB_D3DXQuaternionLength",          "VB_D3DXQuaternionLengthSq",      "VB_D3DXQuaternionIdentity",
        "VB_D3DXQuaternionIsIdentity",      "VB_D3DXQuaternionConjugate",     "VB_D3DXQuaternionToAxisAngle",
        "VB_D3DXQuaternionRotationMatrix",  "VB_D3DXQuaternionRotationAxis",  "VB_D3DXQuaternionRotationYawPitchRoll",
        "VB_D3DXQuaternionMultiply",        "VB_D3DXQuaternionNormalize",     "VB_D3DXQuaternionInverse",
        "VB_D3DXQuaternionLn",              "VB_D3DXQuaternionExp",           "VB_D3DXQuaternionSlerp",
        "VB_D3DXQuaternionSquad",           "VB_D3DXQuaternionBaryCentric",   "VB_D3DXQuaternionDot",
        "VB_D3DXPlaneDot",                  "VB_D3DXPlaneDotCoord",           "VB_D3DXPlaneDotNormal",
        "VB_D3DXPlaneNormalize",            "VB_D3DXPlaneIntersectLine",      "VB_D3DXPlaneFromPointNormal",
        "VB_D3DXPlaneFromPoints",           "VB_D3DXPlaneTransform",          "VB_D3DXColorNegative",
        "VB_D3DXColorAdd",                  "VB_D3DXColorSubtract",           "VB_D3DXColorScale",
        "VB_D3DXColorModulate",             "VB_D3DXColorLerp",               "VB_D3DXColorAdjustSaturation",
        "VB_D3DXColorAdjustContrast",       "D3DVertexBuffer8SetData",        "D3DVertexBuffer8GetData",
        "D3DIndexBuffer8SetData",           "D3DIndexBuffer8GetData",         "DXLockArray8",
        "DXUnlockArray8",                   "VB_NewBuffer",                   "VB_AddDataToBuffer",
        "VB_AddStringToBuffer",             "VB_GetDataFromBuffer",           "VB_GetStringFromBuffer",
        "D3DXMeshVertexBuffer8SetData",     "D3DXMeshVertexBuffer8GetData",   "D3DXMeshIndexBuffer8SetData",
        "D3DXMeshIndexBuffer8GetData",
    };
    for (names) |sym| {
        @export(&vbNotImpl, .{ .name = sym });
    }
}

test "dx8vb math and color helpers" {
    try std.testing.expectEqual(@as(u32, 0xFF112233), VB_D3DColorXRGB(0x11, 0x22, 0x33));
    const a = Vec3{ .x = 1, .y = 0, .z = 0 };
    const b = Vec3{ .x = 0, .y = 1, .z = 0 };
    var c: Vec3 = undefined;
    _ = VB_D3DXVec3Cross(&c, &a, &b);
    try std.testing.expectEqual(@as(f32, 1.0), c.z);
}
