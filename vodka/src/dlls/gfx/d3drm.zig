// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE d3drm.dll (x86_64, i386, aarch64).
// From-scratch Direct3D Retained Mode COM creation, ARGB color helpers,
// 3D vector algebra, quaternion math (SLERP), and rotation matrix conversion.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub const D3DVector = extern struct {
    x: f32,
    y: f32,
    z: f32,
};

pub const D3DRMQuaternion = extern struct {
    s: f32,
    v: D3DVector,
};

pub const D3DRMMatrix4D = [4][4]f32;

const IDirect3DRMVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateObject: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateFrame: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateMesh: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Tick: *const fn (*anyopaque, f32) callconv(win_cc) i32,
};

fn drmCreateObj(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const o = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    out.* = o;
    return gfx.S_OK;
}
fn drmCreateFrame(_: *anyopaque, _: ?*anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const o = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    out.* = o;
    return gfx.S_OK;
}
fn drmCreateMesh(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const o = gfx.allocComObject(.d3d9_resource, &gfx.g_d3d11_child_vtbl) orelse return gfx.E_OUTOFMEMORY;
    out.* = o;
    return gfx.S_OK;
}
fn drmTick(_: *anyopaque, _: f32) callconv(win_cc) i32 {
    return gfx.S_OK;
}

const g_drm_vtbl = IDirect3DRMVtbl{
    .QueryInterface = gfx.comQueryInterface,
    .AddRef = gfx.comAddRef,
    .Release = gfx.comRelease,
    .CreateObject = drmCreateObj,
    .CreateFrame = drmCreateFrame,
    .CreateMesh = drmCreateMesh,
    .Tick = drmTick,
};

fn clampChannel(v: f32) u32 {
    if (v <= 0.0) return 0;
    if (v >= 1.0) return 255;
    return @intFromFloat(v * 255.0 + 0.5);
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn Direct3DRMCreate(pp_drm: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_drm orelse return gfx.E_INVALIDARG;
    const obj = gfx.allocComObject(.d3d9_iface, &g_drm_vtbl) orelse return gfx.E_OUTOFMEMORY;
    out.* = obj;
    return gfx.S_OK;
}

pub export fn D3DRMColorGetRed(color: u32) callconv(win_cc) f32 {
    return @as(f32, @floatFromInt((color >> 16) & 0xFF)) / 255.0;
}

pub export fn D3DRMColorGetGreen(color: u32) callconv(win_cc) f32 {
    return @as(f32, @floatFromInt((color >> 8) & 0xFF)) / 255.0;
}

pub export fn D3DRMColorGetBlue(color: u32) callconv(win_cc) f32 {
    return @as(f32, @floatFromInt(color & 0xFF)) / 255.0;
}

pub export fn D3DRMColorGetAlpha(color: u32) callconv(win_cc) f32 {
    return @as(f32, @floatFromInt((color >> 24) & 0xFF)) / 255.0;
}

pub export fn D3DRMCreateColorRGBA(r: f32, g: f32, b: f32, a: f32) callconv(win_cc) u32 {
    return (clampChannel(a) << 24) | (clampChannel(r) << 16) | (clampChannel(g) << 8) | clampChannel(b);
}

pub export fn D3DRMCreateColorRGB(r: f32, g: f32, b: f32) callconv(win_cc) u32 {
    return D3DRMCreateColorRGBA(r, g, b, 1.0);
}

pub export fn D3DRMVectorAdd(d: *D3DVector, s1: *const D3DVector, s2: *const D3DVector) callconv(win_cc) *D3DVector {
    d.* = .{ .x = s1.x + s2.x, .y = s1.y + s2.y, .z = s1.z + s2.z };
    return d;
}

pub export fn D3DRMVectorSubtract(d: *D3DVector, s1: *const D3DVector, s2: *const D3DVector) callconv(win_cc) *D3DVector {
    d.* = .{ .x = s1.x - s2.x, .y = s1.y - s2.y, .z = s1.z - s2.z };
    return d;
}

pub export fn D3DRMVectorCrossProduct(d: *D3DVector, s1: *const D3DVector, s2: *const D3DVector) callconv(win_cc) *D3DVector {
    const rx = s1.y * s2.z - s1.z * s2.y;
    const ry = s1.z * s2.x - s1.x * s2.z;
    const rz = s1.x * s2.y - s1.y * s2.x;
    d.* = .{ .x = rx, .y = ry, .z = rz };
    return d;
}

pub export fn D3DRMVectorDotProduct(s1: *const D3DVector, s2: *const D3DVector) callconv(win_cc) f32 {
    return s1.x * s2.x + s1.y * s2.y + s1.z * s2.z;
}

pub export fn D3DRMVectorModulus(v: *const D3DVector) callconv(win_cc) f32 {
    return @sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
}

pub export fn D3DRMVectorNormalize(v: *D3DVector) callconv(win_cc) *D3DVector {
    const len = D3DRMVectorModulus(v);
    if (len > 1e-6) {
        const inv = 1.0 / len;
        v.x *= inv;
        v.y *= inv;
        v.z *= inv;
    } else {
        v.* = .{ .x = 1.0, .y = 0.0, .z = 0.0 };
    }
    return v;
}

pub export fn D3DRMVectorScale(d: *D3DVector, s: *const D3DVector, factor: f32) callconv(win_cc) *D3DVector {
    d.* = .{ .x = s.x * factor, .y = s.y * factor, .z = s.z * factor };
    return d;
}

pub export fn D3DRMVectorReflect(d: *D3DVector, ray: *const D3DVector, norm: *const D3DVector) callconv(win_cc) *D3DVector {
    const dot2 = 2.0 * D3DRMVectorDotProduct(ray, norm);
    d.* = .{
        .x = dot2 * norm.x - ray.x,
        .y = dot2 * norm.y - ray.y,
        .z = dot2 * norm.z - ray.z,
    };
    return d;
}

pub export fn D3DRMVectorRotate(r: *D3DVector, v: *const D3DVector, axis: *const D3DVector, theta: f32) callconv(win_cc) *D3DVector {
    var k = axis.*;
    _ = D3DRMVectorNormalize(&k);
    const cos_t = @cos(theta);
    const sin_t = @sin(theta);
    var kxv: D3DVector = undefined;
    _ = D3DRMVectorCrossProduct(&kxv, &k, v);
    const kdotv = D3DRMVectorDotProduct(&k, v);
    const one_m_cos = 1.0 - cos_t;
    r.* = .{
        .x = v.x * cos_t + kxv.x * sin_t + k.x * kdotv * one_m_cos,
        .y = v.y * cos_t + kxv.y * sin_t + k.y * kdotv * one_m_cos,
        .z = v.z * cos_t + kxv.z * sin_t + k.z * kdotv * one_m_cos,
    };
    return r;
}

pub export fn D3DRMQuaternionFromRotation(q: *D3DRMQuaternion, axis: *const D3DVector, theta: f32) callconv(win_cc) *D3DRMQuaternion {
    var n = axis.*;
    _ = D3DRMVectorNormalize(&n);
    const half = theta * 0.5;
    const s = @sin(half);
    q.* = .{
        .s = @cos(half),
        .v = .{ .x = n.x * s, .y = n.y * s, .z = n.z * s },
    };
    return q;
}

pub export fn D3DRMQuaternionMultiply(q: *D3DRMQuaternion, a: *const D3DRMQuaternion, b: *const D3DRMQuaternion) callconv(win_cc) *D3DRMQuaternion {
    const s = a.s * b.s - D3DRMVectorDotProduct(&a.v, &b.v);
    var cross: D3DVector = undefined;
    _ = D3DRMVectorCrossProduct(&cross, &a.v, &b.v);
    q.* = .{
        .s = s,
        .v = .{
            .x = a.s * b.v.x + b.s * a.v.x + cross.x,
            .y = a.s * b.v.y + b.s * a.v.y + cross.y,
            .z = a.s * b.v.z + b.s * a.v.z + cross.z,
        },
    };
    return q;
}

pub export fn D3DRMQuaternionSlerp(q: *D3DRMQuaternion, a: *const D3DRMQuaternion, b: *const D3DRMQuaternion, alpha: f32) callconv(win_cc) *D3DRMQuaternion {
    var dot = a.s * b.s + D3DRMVectorDotProduct(&a.v, &b.v);
    var b_adj = b.*;
    if (dot < 0.0) {
        dot = -dot;
        b_adj.s = -b_adj.s;
        b_adj.v.x = -b_adj.v.x;
        b_adj.v.y = -b_adj.v.y;
        b_adj.v.z = -b_adj.v.z;
    }
    var w1: f32 = 1.0 - alpha;
    var w2: f32 = alpha;
    if (dot < 0.9995) {
        const theta = std.math.acos(dot);
        const sin_t = @sin(theta);
        w1 = @sin((1.0 - alpha) * theta) / sin_t;
        w2 = @sin(alpha * theta) / sin_t;
    }
    q.* = .{
        .s = w1 * a.s + w2 * b_adj.s,
        .v = .{
            .x = w1 * a.v.x + w2 * b_adj.v.x,
            .y = w1 * a.v.y + w2 * b_adj.v.y,
            .z = w1 * a.v.z + w2 * b_adj.v.z,
        },
    };
    return q;
}

pub export fn D3DRMMatrixFromQuaternion(mat: *D3DRMMatrix4D, q: *const D3DRMQuaternion) callconv(win_cc) void {
    const x = q.v.x;
    const y = q.v.y;
    const z = q.v.z;
    const w = q.s;
    mat[0] = .{ 1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y + w * z), 2.0 * (x * z - w * y), 0.0 };
    mat[1] = .{ 2.0 * (x * y - w * z), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z + w * x), 0.0 };
    mat[2] = .{ 2.0 * (x * z + w * y), 2.0 * (y * z - w * x), 1.0 - 2.0 * (x * x + y * y), 0.0 };
    mat[3] = .{ 0.0, 0.0, 0.0, 1.0 };
}

test "Vodka PE d3drm vector, quaternion SLERP, matrix, and RGBA math" {
    const col = D3DRMCreateColorRGBA(1.0, 0.5, 0.0, 1.0);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), D3DRMColorGetRed(col), 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), D3DRMColorGetGreen(col), 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), D3DRMColorGetBlue(col), 0.01);

    const vx = D3DVector{ .x = 1, .y = 0, .z = 0 };
    const vy = D3DVector{ .x = 0, .y = 1, .z = 0 };
    var vz: D3DVector = undefined;
    _ = D3DRMVectorCrossProduct(&vz, &vx, &vy);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), vz.z, 1e-5);

    var q: D3DRMQuaternion = undefined;
    _ = D3DRMQuaternionFromRotation(&q, &vz, std.math.pi * 0.5);
    var mat: D3DRMMatrix4D = undefined;
    D3DRMMatrixFromQuaternion(&mat, &q);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), mat[0][0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), mat[0][1], 1e-4);

    var drm: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, Direct3DRMCreate(&drm));
    defer _ = gfx.comRelease(drm.?);
}
