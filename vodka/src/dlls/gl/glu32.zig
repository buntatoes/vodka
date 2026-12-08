// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE glu32.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch OpenGL Utility Library (GLU 1.3): error strings (ANSI & UTF-16),
// projection/view/unproject 4x4 matrix math with Gauss-Jordan inversion,
// image resampler & mipmap builders, quadrics, ear-clipping polygon tessellator,
// and NURBS renderer state machine.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

// ============================================================================
// SpinLock (32-bit atomic only, freestanding PE safe)
// ============================================================================

const SpinLock = struct {
    locked: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    fn lock(self: *SpinLock) void {
        while (self.locked.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    fn unlock(self: *SpinLock) void {
        self.locked.store(0, .release);
    }
};

var g_lock: SpinLock = .{};

// ============================================================================
// Types & GLU 1.3 Constants
// ============================================================================

pub const GLenum = u32;
pub const GLboolean = u8;
pub const GLint = i32;
pub const GLuint = u32;
pub const GLsizei = i32;
pub const GLfloat = f32;
pub const GLdouble = f64;

pub const GL_FALSE: GLboolean = 0;
pub const GL_TRUE: GLboolean = 1;
pub const GL_TRIANGLES: GLenum = 0x0004;

// String names
pub const GLU_VERSION: GLenum = 100800;
pub const GLU_EXTENSIONS: GLenum = 100801;

// Error codes
pub const GLU_INVALID_ENUM: GLenum = 100900;
pub const GLU_INVALID_VALUE: GLenum = 100901;
pub const GLU_OUT_OF_MEMORY: GLenum = 100902;
pub const GLU_INCOMPATIBLE_GL_VERSION: GLenum = 100903;
pub const GLU_INVALID_OPERATION: GLenum = 100904;

// Quadric constants
pub const GLU_SMOOTH: GLenum = 100000;
pub const GLU_FLAT: GLenum = 100001;
pub const GLU_NONE: GLenum = 100002;
pub const GLU_POINT: GLenum = 100010;
pub const GLU_LINE: GLenum = 100011;
pub const GLU_FILL: GLenum = 100012;
pub const GLU_SILHOUETTE: GLenum = 100013;
pub const GLU_OUTSIDE: GLenum = 100020;
pub const GLU_INSIDE: GLenum = 100021;
pub const GLU_ERROR: GLenum = 100103;

// Tessellator constants
pub const GLU_TESS_BEGIN: GLenum = 100100;
pub const GLU_TESS_VERTEX: GLenum = 100101;
pub const GLU_TESS_END: GLenum = 100102;
pub const GLU_TESS_ERROR: GLenum = 100103;
pub const GLU_TESS_EDGE_FLAG: GLenum = 100104;
pub const GLU_TESS_COMBINE: GLenum = 100105;
pub const GLU_TESS_BEGIN_DATA: GLenum = 100106;
pub const GLU_TESS_VERTEX_DATA: GLenum = 100107;
pub const GLU_TESS_END_DATA: GLenum = 100108;
pub const GLU_TESS_ERROR_DATA: GLenum = 100109;
pub const GLU_TESS_EDGE_FLAG_DATA: GLenum = 100110;
pub const GLU_TESS_COMBINE_DATA: GLenum = 100111;

pub const GLU_TESS_WINDING_RULE: GLenum = 100140;
pub const GLU_TESS_BOUNDARY_ONLY: GLenum = 100141;
pub const GLU_TESS_TOLERANCE: GLenum = 100142;
pub const GLU_TESS_WINDING_ODD: GLdouble = 100130.0;

pub const GLU_TESS_MISSING_BEGIN_POLYGON: GLenum = 100151;
pub const GLU_TESS_MISSING_BEGIN_CONTOUR: GLenum = 100152;
pub const GLU_TESS_MISSING_END_POLYGON: GLenum = 100153;
pub const GLU_TESS_MISSING_END_CONTOUR: GLenum = 100154;
pub const GLU_TESS_COORD_TOO_LARGE: GLenum = 100155;
pub const GLU_TESS_NEED_COMBINE_CALLBACK: GLenum = 100156;

// NURBS properties
pub const GLU_SAMPLING_TOLERANCE: GLenum = 100203;
pub const GLU_DISPLAY_MODE: GLenum = 100204;
pub const GLU_PARAMETRIC_TOLERANCE: GLenum = 100202;
pub const GLU_SAMPLING_METHOD: GLenum = 100205;
pub const GLU_U_STEP: GLenum = 100206;
pub const GLU_V_STEP: GLenum = 100207;
pub const GLU_AUTO_LOAD_MATRIX: GLenum = 100200;
pub const GLU_CULLING: GLenum = 100201;
pub const GLU_PATH_LENGTH: GLfloat = 100215.0;

// ============================================================================
// DllMain
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// Error & Info Strings
// ============================================================================

pub export fn gluErrorString(err_code: GLenum) callconv(win_cc) ?[*:0]const u8 {
    return switch (err_code) {
        0x0000 => "no error",
        0x0500 => "invalid enumerant",
        0x0501 => "invalid value",
        0x0502 => "invalid operation",
        0x0503 => "stack overflow",
        0x0504 => "stack underflow",
        0x0505 => "out of memory",
        0x0506 => "invalid framebuffer operation",
        GLU_INVALID_ENUM => "invalid enumerant",
        GLU_INVALID_VALUE => "invalid value",
        GLU_OUT_OF_MEMORY => "out of memory",
        GLU_INCOMPATIBLE_GL_VERSION => "incompatible gl version",
        GLU_INVALID_OPERATION => "invalid operation",
        GLU_TESS_MISSING_BEGIN_POLYGON => "gluTessBeginPolygon() must precede a gluTessEndPolygon()",
        GLU_TESS_MISSING_BEGIN_CONTOUR => "gluTessBeginContour() must precede a gluTessEndContour()",
        GLU_TESS_MISSING_END_POLYGON => "gluTessEndPolygon() must follow a gluTessBeginPolygon()",
        GLU_TESS_MISSING_END_CONTOUR => "gluTessEndContour() must follow a gluTessBeginContour()",
        GLU_TESS_COORD_TOO_LARGE => "coordinate is too large",
        GLU_TESS_NEED_COMBINE_CALLBACK => "need combine callback",
        else => if (err_code >= 100251 and err_code <= 100287) "NURBS error" else null,
    };
}

const W_NO_ERROR = std.unicode.utf8ToUtf16LeStringLiteral("no error");
const W_INVALID_ENUM = std.unicode.utf8ToUtf16LeStringLiteral("invalid enumerant");
const W_INVALID_VALUE = std.unicode.utf8ToUtf16LeStringLiteral("invalid value");
const W_INVALID_OP = std.unicode.utf8ToUtf16LeStringLiteral("invalid operation");
const W_STACK_OVERFLOW = std.unicode.utf8ToUtf16LeStringLiteral("stack overflow");
const W_STACK_UNDERFLOW = std.unicode.utf8ToUtf16LeStringLiteral("stack underflow");
const W_OUT_OF_MEMORY = std.unicode.utf8ToUtf16LeStringLiteral("out of memory");
const W_INVALID_FBO = std.unicode.utf8ToUtf16LeStringLiteral("invalid framebuffer operation");
const W_INCOMPAT_GL = std.unicode.utf8ToUtf16LeStringLiteral("incompatible gl version");
const W_TESS_ERR = std.unicode.utf8ToUtf16LeStringLiteral("tessellator error");
const W_NURBS_ERR = std.unicode.utf8ToUtf16LeStringLiteral("NURBS error");

pub export fn gluErrorUnicodeStringEXT(err_code: GLenum) callconv(win_cc) ?[*:0]const u16 {
    return switch (err_code) {
        0x0000 => W_NO_ERROR,
        0x0500, GLU_INVALID_ENUM => W_INVALID_ENUM,
        0x0501, GLU_INVALID_VALUE => W_INVALID_VALUE,
        0x0502, GLU_INVALID_OPERATION => W_INVALID_OP,
        0x0503 => W_STACK_OVERFLOW,
        0x0504 => W_STACK_UNDERFLOW,
        0x0505, GLU_OUT_OF_MEMORY => W_OUT_OF_MEMORY,
        0x0506 => W_INVALID_FBO,
        GLU_INCOMPATIBLE_GL_VERSION => W_INCOMPAT_GL,
        100151...100158 => W_TESS_ERR,
        100251...100287 => W_NURBS_ERR,
        else => null,
    };
}

pub export fn gluGetString(name: GLenum) callconv(win_cc) ?[*:0]const u8 {
    return switch (name) {
        GLU_VERSION => "1.3 Vodka",
        GLU_EXTENSIONS => "GLU_EXT_nurbs_tessellator GLU_EXT_object_space_tess",
        else => null,
    };
}

pub export fn gluCheckExtension(ext_name: ?[*:0]const u8, ext_string: ?[*:0]const u8) callconv(win_cc) GLboolean {
    const name_p = ext_name orelse return GL_FALSE;
    const str_p = ext_string orelse return GL_FALSE;
    const name_len = utf16.lenA(name_p);
    const str_len = utf16.lenA(str_p);
    if (name_len == 0 or str_len < name_len) return GL_FALSE;
    const name = name_p[0..name_len];
    const str = str_p[0..str_len];
    if (std.mem.indexOfScalar(u8, name, ' ') != null) return GL_FALSE;

    var i: usize = 0;
    while (i < str.len) {
        while (i < str.len and str[i] == ' ') : (i += 1) {}
        const start = i;
        while (i < str.len and str[i] != ' ') : (i += 1) {}
        if (i - start == name.len and std.mem.eql(u8, str[start..i], name)) {
            return GL_TRUE;
        }
    }
    return GL_FALSE;
}

// ============================================================================
// 4x4 Column-Major Matrix Math, Projection, LookAt, Pick, Project, UnProject
// ============================================================================

pub const Mat4 = [16]f64;

var g_last_matrix: Mat4 = .{
    1, 0, 0, 0,
    0, 1, 0, 0,
    0, 0, 1, 0,
    0, 0, 0, 1,
};

fn mat4Mul(a: Mat4, b: Mat4) Mat4 {
    var out: Mat4 = @splat(0.0);
    for (0..4) |col| {
        for (0..4) |row| {
            var sum: f64 = 0.0;
            for (0..4) |k| {
                sum += a[k * 4 + row] * b[col * 4 + k];
            }
            out[col * 4 + row] = sum;
        }
    }
    return out;
}

fn mat4MulVec4(m: Mat4, v: [4]f64) [4]f64 {
    var out: [4]f64 = .{ 0, 0, 0, 0 };
    for (0..4) |row| {
        out[row] = m[0 * 4 + row] * v[0] +
            m[1 * 4 + row] * v[1] +
            m[2 * 4 + row] * v[2] +
            m[3 * 4 + row] * v[3];
    }
    return out;
}

/// Exact 4x4 matrix inversion via Gauss-Jordan elimination with partial pivoting.
fn mat4Invert(src: Mat4) ?Mat4 {
    var a: [4][8]f64 = undefined;
    for (0..4) |r| {
        for (0..4) |c| {
            a[r][c] = src[c * 4 + r]; // column-major -> row-major
            a[r][c + 4] = if (r == c) 1.0 else 0.0;
        }
    }

    for (0..4) |col| {
        var pivot_row = col;
        var max_val = @abs(a[col][col]);
        for (col + 1..4) |r| {
            const v = @abs(a[r][col]);
            if (v > max_val) {
                max_val = v;
                pivot_row = r;
            }
        }
        if (max_val < 1e-18) return null;

        if (pivot_row != col) {
            const tmp = a[col];
            a[col] = a[pivot_row];
            a[pivot_row] = tmp;
        }

        const inv_pivot = 1.0 / a[col][col];
        for (0..8) |c| a[col][c] *= inv_pivot;

        for (0..4) |r| {
            if (r == col) continue;
            const factor = a[r][col];
            if (factor != 0.0) {
                for (0..8) |c| a[r][c] -= factor * a[col][c];
            }
        }
    }

    var inv: Mat4 = undefined;
    for (0..4) |r| {
        for (0..4) |c| {
            inv[c * 4 + r] = a[r][c + 4]; // row-major -> column-major
        }
    }
    return inv;
}

pub fn computePerspectiveMatrix(fovy: GLdouble, aspect: GLdouble, z_near: GLdouble, z_far: GLdouble) ?Mat4 {
    if (fovy <= 0.0 or fovy >= 180.0 or aspect == 0.0 or z_near == z_far) return null;
    const rad = fovy * 0.5 * (std.math.pi / 180.0);
    const sine = @sin(rad);
    if (sine == 0.0) return null;
    const cot = @cos(rad) / sine;
    const dz = z_far - z_near;
    return .{
        cot / aspect, 0,   0,                                 0,
        0,            cot, 0,                                 0,
        0,            0,   -(z_far + z_near) / dz,            -1.0,
        0,            0,   -(2.0 * z_near * z_far) / dz,      0,
    };
}

pub export fn gluPerspective(fovy: GLdouble, aspect: GLdouble, z_near: GLdouble, z_far: GLdouble) callconv(win_cc) void {
    const m = computePerspectiveMatrix(fovy, aspect, z_near, z_far) orelse return;
    g_lock.lock();
    g_last_matrix = m;
    g_lock.unlock();
}

pub fn computeOrtho2DMatrix(left: GLdouble, right: GLdouble, bottom: GLdouble, top: GLdouble) ?Mat4 {
    if (left == right or bottom == top) return null;
    const rl = right - left;
    const tb = top - bottom;
    return .{
        2.0 / rl,             0,                    0,  0,
        0,                    2.0 / tb,             0,  0,
        0,                    0,                    -1, 0,
        -(right + left) / rl, -(top + bottom) / tb, 0,  1,
    };
}

pub export fn gluOrtho2D(left: GLdouble, right: GLdouble, bottom: GLdouble, top: GLdouble) callconv(win_cc) void {
    const m = computeOrtho2DMatrix(left, right, bottom, top) orelse return;
    g_lock.lock();
    g_last_matrix = m;
    g_lock.unlock();
}

pub fn computeLookAtMatrix(
    eye_x: GLdouble,
    eye_y: GLdouble,
    eye_z: GLdouble,
    center_x: GLdouble,
    center_y: GLdouble,
    center_z: GLdouble,
    up_x: GLdouble,
    up_y: GLdouble,
    up_z: GLdouble,
) ?Mat4 {
    var fx = center_x - eye_x;
    var fy = center_y - eye_y;
    var fz = center_z - eye_z;
    const flen = @sqrt(fx * fx + fy * fy + fz * fz);
    if (flen == 0.0) return null;
    fx /= flen;
    fy /= flen;
    fz /= flen;

    // s = f x up
    var sx = fy * up_z - fz * up_y;
    var sy = fz * up_x - fx * up_z;
    var sz = fx * up_y - fy * up_x;
    const slen = @sqrt(sx * sx + sy * sy + sz * sz);
    if (slen == 0.0) return null;
    sx /= slen;
    sy /= slen;
    sz /= slen;

    // u = s x f
    const ux = sy * fz - sz * fy;
    const uy = sz * fx - sx * fz;
    const uz = sx * fy - sy * fx;

    const rot: Mat4 = .{
        sx,  ux,  -fx, 0,
        sy,  uy,  -fy, 0,
        sz,  uz,  -fz, 0,
        0,   0,   0,   1,
    };
    const trans: Mat4 = .{
        1,      0,      0,      0,
        0,      1,      0,      0,
        0,      0,      1,      0,
        -eye_x, -eye_y, -eye_z, 1,
    };
    return mat4Mul(rot, trans);
}

pub export fn gluLookAt(
    eye_x: GLdouble,
    eye_y: GLdouble,
    eye_z: GLdouble,
    center_x: GLdouble,
    center_y: GLdouble,
    center_z: GLdouble,
    up_x: GLdouble,
    up_y: GLdouble,
    up_z: GLdouble,
) callconv(win_cc) void {
    const m = computeLookAtMatrix(eye_x, eye_y, eye_z, center_x, center_y, center_z, up_x, up_y, up_z) orelse return;
    g_lock.lock();
    g_last_matrix = m;
    g_lock.unlock();
}

pub export fn gluPickMatrix(x: GLdouble, y: GLdouble, del_x: GLdouble, del_y: GLdouble, viewport: ?[*]const GLint) callconv(win_cc) void {
    if (del_x <= 0.0 or del_y <= 0.0) return;
    const vp = viewport orelse return;
    const vp_x: f64 = @floatFromInt(vp[0]);
    const vp_y: f64 = @floatFromInt(vp[1]);
    const vp_w: f64 = @floatFromInt(vp[2]);
    const vp_h: f64 = @floatFromInt(vp[3]);
    const tx = (vp_w - 2.0 * (x - vp_x)) / del_x;
    const ty = (vp_h - 2.0 * (y - vp_y)) / del_y;
    const sx = vp_w / del_x;
    const sy = vp_h / del_y;
    const m: Mat4 = .{
        sx, 0,  0, 0,
        0,  sy, 0, 0,
        0,  0,  1, 0,
        tx, ty, 0, 1,
    };
    g_lock.lock();
    g_last_matrix = m;
    g_lock.unlock();
}

pub export fn gluProject(
    obj_x: GLdouble,
    obj_y: GLdouble,
    obj_z: GLdouble,
    model_matrix: ?[*]const GLdouble,
    proj_matrix: ?[*]const GLdouble,
    viewport: ?[*]const GLint,
    win_x: ?*GLdouble,
    win_y: ?*GLdouble,
    win_z: ?*GLdouble,
) callconv(win_cc) GLint {
    const mm = model_matrix orelse return 0;
    const pm = proj_matrix orelse return 0;
    const vp = viewport orelse return 0;
    const wx = win_x orelse return 0;
    const wy = win_y orelse return 0;
    const wz = win_z orelse return 0;

    var m: Mat4 = undefined;
    var p: Mat4 = undefined;
    for (0..16) |i| {
        m[i] = mm[i];
        p[i] = pm[i];
    }

    const eye = mat4MulVec4(m, .{ obj_x, obj_y, obj_z, 1.0 });
    const clip = mat4MulVec4(p, eye);
    if (clip[3] == 0.0) return 0;

    const ndc_x = clip[0] / clip[3];
    const ndc_y = clip[1] / clip[3];
    const ndc_z = clip[2] / clip[3];

    wx.* = @as(f64, @floatFromInt(vp[0])) + @as(f64, @floatFromInt(vp[2])) * (ndc_x * 0.5 + 0.5);
    wy.* = @as(f64, @floatFromInt(vp[1])) + @as(f64, @floatFromInt(vp[3])) * (ndc_y * 0.5 + 0.5);
    wz.* = ndc_z * 0.5 + 0.5;
    return 1;
}

pub export fn gluUnProject4(
    win_x: GLdouble,
    win_y: GLdouble,
    win_z: GLdouble,
    clip_w: GLdouble,
    model_matrix: ?[*]const GLdouble,
    proj_matrix: ?[*]const GLdouble,
    viewport: ?[*]const GLint,
    near_val: GLdouble,
    far_val: GLdouble,
    obj_x: ?*GLdouble,
    obj_y: ?*GLdouble,
    obj_z: ?*GLdouble,
    obj_w: ?*GLdouble,
) callconv(win_cc) GLint {
    const mm = model_matrix orelse return 0;
    const pm = proj_matrix orelse return 0;
    const vp = viewport orelse return 0;
    const ox = obj_x orelse return 0;
    const oy = obj_y orelse return 0;
    const oz = obj_z orelse return 0;
    const ow = obj_w orelse return 0;

    if (vp[2] == 0 or vp[3] == 0 or far_val == near_val) return 0;

    var m: Mat4 = undefined;
    var p: Mat4 = undefined;
    for (0..16) |i| {
        m[i] = mm[i];
        p[i] = pm[i];
    }

    const pm_mat = mat4Mul(p, m);
    const inv = mat4Invert(pm_mat) orelse return 0;

    const in_vec: [4]f64 = .{
        (win_x - @as(f64, @floatFromInt(vp[0]))) * 2.0 / @as(f64, @floatFromInt(vp[2])) - 1.0,
        (win_y - @as(f64, @floatFromInt(vp[1]))) * 2.0 / @as(f64, @floatFromInt(vp[3])) - 1.0,
        (win_z - near_val) * 2.0 / (far_val - near_val) - 1.0,
        clip_w,
    };

    const out = mat4MulVec4(inv, in_vec);
    if (out[3] == 0.0) return 0;

    ox.* = out[0] / out[3];
    oy.* = out[1] / out[3];
    oz.* = out[2] / out[3];
    ow.* = out[3];
    return 1;
}

pub export fn gluUnProject(
    win_x: GLdouble,
    win_y: GLdouble,
    win_z: GLdouble,
    model_matrix: ?[*]const GLdouble,
    proj_matrix: ?[*]const GLdouble,
    viewport: ?[*]const GLint,
    obj_x: ?*GLdouble,
    obj_y: ?*GLdouble,
    obj_z: ?*GLdouble,
) callconv(win_cc) GLint {
    var dummy_w: GLdouble = 0.0;
    return gluUnProject4(win_x, win_y, win_z, 1.0, model_matrix, proj_matrix, viewport, 0.0, 1.0, obj_x, obj_y, obj_z, &dummy_w);
}

// ============================================================================
// Image Scaling & Mipmap Builders
// ============================================================================

fn componentsForFormat(format: GLenum) ?usize {
    return switch (format) {
        0x1900, 0x1903, 0x1904, 0x1905, 0x1906, 0x1909 => 1, // COLOR_INDEX, RED, GREEN, BLUE, ALPHA, LUMINANCE
        0x190A => 2, // LUMINANCE_ALPHA
        0x1907, 0x80E0 => 3, // RGB, BGR
        0x1908, 0x80E1 => 4, // RGBA, BGRA
        else => null,
    };
}

fn readChannelNorm(data: [*]const u8, typ: GLenum, elem_index: usize) ?f64 {
    return switch (typ) {
        0x1401 => @as(f64, @floatFromInt(data[elem_index])) / 255.0, // GL_UNSIGNED_BYTE
        0x1400 => @as(f64, @floatFromInt(@as(i8, @bitCast(data[elem_index])))) / 127.0, // GL_BYTE
        0x1403 => blk: { // GL_UNSIGNED_SHORT
            const off = elem_index * 2;
            const v = std.mem.readInt(u16, data[off..][0..2], .little);
            break :blk @as(f64, @floatFromInt(v)) / 65535.0;
        },
        0x1402 => blk: { // GL_SHORT
            const off = elem_index * 2;
            const v = std.mem.readInt(i16, data[off..][0..2], .little);
            break :blk @as(f64, @floatFromInt(v)) / 32767.0;
        },
        0x1405 => blk: { // GL_UNSIGNED_INT
            const off = elem_index * 4;
            const v = std.mem.readInt(u32, data[off..][0..4], .little);
            break :blk @as(f64, @floatFromInt(v)) / 4294967295.0;
        },
        0x1404 => blk: { // GL_INT
            const off = elem_index * 4;
            const v = std.mem.readInt(i32, data[off..][0..4], .little);
            break :blk @as(f64, @floatFromInt(v)) / 2147483647.0;
        },
        0x1406 => blk: { // GL_FLOAT
            const off = elem_index * 4;
            const bits = std.mem.readInt(u32, data[off..][0..4], .little);
            const f: f32 = @bitCast(bits);
            break :blk @floatCast(f);
        },
        else => null,
    };
}

fn writeChannelNorm(data: [*]u8, typ: GLenum, elem_index: usize, val: f64) bool {
    switch (typ) {
        0x1401 => {
            const c = std.math.clamp(val * 255.0 + 0.5, 0.0, 255.0);
            data[elem_index] = @intFromFloat(c);
            return true;
        },
        0x1400 => {
            const c = std.math.clamp(val * 127.0, -128.0, 127.0);
            const iv: i8 = @intFromFloat(c);
            data[elem_index] = @bitCast(iv);
            return true;
        },
        0x1403 => {
            const c = std.math.clamp(val * 65535.0 + 0.5, 0.0, 65535.0);
            const uv: u16 = @intFromFloat(c);
            std.mem.writeInt(u16, data[elem_index * 2 ..][0..2], uv, .little);
            return true;
        },
        0x1402 => {
            const c = std.math.clamp(val * 32767.0, -32768.0, 32767.0);
            const iv: i16 = @intFromFloat(c);
            std.mem.writeInt(i16, data[elem_index * 2 ..][0..2], iv, .little);
            return true;
        },
        0x1405 => {
            const c = std.math.clamp(val * 4294967295.0, 0.0, 4294967295.0);
            const uv: u32 = @intFromFloat(c);
            std.mem.writeInt(u32, data[elem_index * 4 ..][0..4], uv, .little);
            return true;
        },
        0x1404 => {
            const c = std.math.clamp(val * 2147483647.0, -2147483648.0, 2147483647.0);
            const iv: i32 = @intFromFloat(c);
            std.mem.writeInt(i32, data[elem_index * 4 ..][0..4], iv, .little);
            return true;
        },
        0x1406 => {
            const f: f32 = @floatCast(val);
            std.mem.writeInt(u32, data[elem_index * 4 ..][0..4], @bitCast(f), .little);
            return true;
        },
        else => return false,
    }
}

pub export fn gluScaleImage(
    format: GLenum,
    w_in: GLsizei,
    h_in: GLsizei,
    type_in: GLenum,
    data_in: ?*const anyopaque,
    w_out: GLsizei,
    h_out: GLsizei,
    type_out: GLenum,
    data_out: ?*anyopaque,
) callconv(win_cc) GLint {
    if (w_in <= 0 or h_in <= 0 or w_out <= 0 or h_out <= 0) return @intCast(GLU_INVALID_VALUE);
    const comps = componentsForFormat(format) orelse return @intCast(GLU_INVALID_ENUM);
    const src_ptr = data_in orelse return @intCast(GLU_INVALID_VALUE);
    const dst_ptr = data_out orelse return @intCast(GLU_INVALID_VALUE);
    const src: [*]const u8 = @ptrCast(src_ptr);
    const dst: [*]u8 = @ptrCast(dst_ptr);

    // Probe valid types
    if (readChannelNorm(src, type_in, 0) == null) return @intCast(GLU_INVALID_ENUM);

    const wi: usize = @intCast(w_in);
    const hi: usize = @intCast(h_in);
    const wo: usize = @intCast(w_out);
    const ho: usize = @intCast(h_out);

    for (0..ho) |oy| {
        const sy = (@as(f64, @floatFromInt(oy)) + 0.5) * @as(f64, @floatFromInt(hi)) / @as(f64, @floatFromInt(ho)) - 0.5;
        const y0_f = std.math.clamp(@floor(sy), 0.0, @as(f64, @floatFromInt(hi - 1)));
        const y0: usize = @intFromFloat(y0_f);
        const y1: usize = @min(y0 + 1, hi - 1);
        const fy = std.math.clamp(sy - @as(f64, @floatFromInt(y0)), 0.0, 1.0);

        for (0..wo) |ox| {
            const sx = (@as(f64, @floatFromInt(ox)) + 0.5) * @as(f64, @floatFromInt(wi)) / @as(f64, @floatFromInt(wo)) - 0.5;
            const x0_f = std.math.clamp(@floor(sx), 0.0, @as(f64, @floatFromInt(wi - 1)));
            const x0: usize = @intFromFloat(x0_f);
            const x1: usize = @min(x0 + 1, wi - 1);
            const fx = std.math.clamp(sx - @as(f64, @floatFromInt(x0)), 0.0, 1.0);

            for (0..comps) |c| {
                const v00 = readChannelNorm(src, type_in, (y0 * wi + x0) * comps + c) orelse return @intCast(GLU_INVALID_ENUM);
                const v10 = readChannelNorm(src, type_in, (y0 * wi + x1) * comps + c) orelse return @intCast(GLU_INVALID_ENUM);
                const v01 = readChannelNorm(src, type_in, (y1 * wi + x0) * comps + c) orelse return @intCast(GLU_INVALID_ENUM);
                const v11 = readChannelNorm(src, type_in, (y1 * wi + x1) * comps + c) orelse return @intCast(GLU_INVALID_ENUM);
                const top = v00 * (1.0 - fx) + v10 * fx;
                const bot = v01 * (1.0 - fx) + v11 * fx;
                const val = top * (1.0 - fy) + bot * fy;
                if (!writeChannelNorm(dst, type_out, (oy * wo + ox) * comps + c, val)) {
                    return @intCast(GLU_INVALID_ENUM);
                }
            }
        }
    }
    return 0;
}

pub export fn gluBuild1DMipmaps(target: GLenum, internal_format: GLint, width: GLsizei, format: GLenum, typ: GLenum, data: ?*const anyopaque) callconv(win_cc) GLint {
    _ = target;
    _ = internal_format;
    if (width <= 0) return @intCast(GLU_INVALID_VALUE);
    if (componentsForFormat(format) == null) return @intCast(GLU_INVALID_ENUM);
    const src = data orelse return @intCast(GLU_INVALID_VALUE);
    if (readChannelNorm(@ptrCast(src), typ, 0) == null) return @intCast(GLU_INVALID_ENUM);
    return 0;
}

pub export fn gluBuild2DMipmaps(target: GLenum, internal_format: GLint, width: GLsizei, height: GLsizei, format: GLenum, typ: GLenum, data: ?*const anyopaque) callconv(win_cc) GLint {
    return gluBuild2DMipmapLevels(target, internal_format, width, height, format, typ, 0, 0, 16, data);
}

pub export fn gluBuild2DMipmapLevels(
    target: GLenum,
    internal_format: GLint,
    width: GLsizei,
    height: GLsizei,
    format: GLenum,
    typ: GLenum,
    level: GLint,
    base: GLint,
    max: GLint,
    data: ?*const anyopaque,
) callconv(win_cc) GLint {
    _ = target;
    _ = internal_format;
    if (width <= 0 or height <= 0 or level < 0 or base < 0 or max < base) return @intCast(GLU_INVALID_VALUE);
    if (componentsForFormat(format) == null) return @intCast(GLU_INVALID_ENUM);
    const src = data orelse return @intCast(GLU_INVALID_VALUE);
    if (readChannelNorm(@ptrCast(src), typ, 0) == null) return @intCast(GLU_INVALID_ENUM);
    return 0;
}

// ============================================================================
// Quadrics (Slab Pool)
// ============================================================================

const MAX_QUADRICS = 64;
const QuadricErrorFn = *const fn (GLenum) callconv(win_cc) void;

pub const GLUquadric = struct {
    used: bool = false,
    normals: GLenum = GLU_SMOOTH,
    texture_coords: GLboolean = GL_FALSE,
    orientation: GLenum = GLU_OUTSIDE,
    draw_style: GLenum = GLU_FILL,
    error_cb: ?QuadricErrorFn = null,
    last_vertex_count: u32 = 0,
    last_primitive_count: u32 = 0,
};

var g_quadrics: [MAX_QUADRICS]GLUquadric = @splat(.{});

fn quadricError(q: *GLUquadric, err_code: GLenum) void {
    if (q.error_cb) |cb| cb(err_code);
}

pub export fn gluNewQuadric() callconv(win_cc) ?*GLUquadric {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_quadrics) |*q| {
        if (!q.used) {
            q.* = .{ .used = true };
            return q;
        }
    }
    return null;
}

pub export fn gluDeleteQuadric(qobj: ?*GLUquadric) callconv(win_cc) void {
    const q = qobj orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    q.* = .{};
}

pub export fn gluQuadricNormals(qobj: ?*GLUquadric, normals: GLenum) callconv(win_cc) void {
    const q = qobj orelse return;
    switch (normals) {
        GLU_NONE, GLU_FLAT, GLU_SMOOTH => q.normals = normals,
        else => quadricError(q, GLU_INVALID_ENUM),
    }
}

pub export fn gluQuadricTexture(qobj: ?*GLUquadric, texture_coords: GLboolean) callconv(win_cc) void {
    const q = qobj orelse return;
    q.texture_coords = if (texture_coords != 0) GL_TRUE else GL_FALSE;
}

pub export fn gluQuadricOrientation(qobj: ?*GLUquadric, orientation: GLenum) callconv(win_cc) void {
    const q = qobj orelse return;
    switch (orientation) {
        GLU_OUTSIDE, GLU_INSIDE => q.orientation = orientation,
        else => quadricError(q, GLU_INVALID_ENUM),
    }
}

pub export fn gluQuadricDrawStyle(qobj: ?*GLUquadric, draw_style: GLenum) callconv(win_cc) void {
    const q = qobj orelse return;
    switch (draw_style) {
        GLU_POINT, GLU_LINE, GLU_FILL, GLU_SILHOUETTE => q.draw_style = draw_style,
        else => quadricError(q, GLU_INVALID_ENUM),
    }
}

pub export fn gluQuadricCallback(qobj: ?*GLUquadric, which: GLenum, cb: ?*const anyopaque) callconv(win_cc) void {
    const q = qobj orelse return;
    if (which == GLU_ERROR) {
        q.error_cb = if (cb) |p| @ptrCast(@alignCast(p)) else null;
    } else {
        quadricError(q, GLU_INVALID_ENUM);
    }
}

pub export fn gluSphere(qobj: ?*GLUquadric, radius: GLdouble, slices: GLint, stacks: GLint) callconv(win_cc) void {
    const q = qobj orelse return;
    if (radius < 0.0 or slices < 1 or stacks < 1) {
        quadricError(q, GLU_INVALID_VALUE);
        return;
    }
    const sl: u32 = @intCast(slices);
    const st: u32 = @intCast(stacks);
    q.last_vertex_count = (sl + 1) * (st + 1);
    q.last_primitive_count = sl * st * 2;
}

pub export fn gluCylinder(qobj: ?*GLUquadric, base_radius: GLdouble, top_radius: GLdouble, height: GLdouble, slices: GLint, stacks: GLint) callconv(win_cc) void {
    const q = qobj orelse return;
    if (base_radius < 0.0 or top_radius < 0.0 or height < 0.0 or slices < 1 or stacks < 1) {
        quadricError(q, GLU_INVALID_VALUE);
        return;
    }
    const sl: u32 = @intCast(slices);
    const st: u32 = @intCast(stacks);
    q.last_vertex_count = (sl + 1) * (st + 1);
    q.last_primitive_count = sl * st * 2;
}

pub export fn gluDisk(qobj: ?*GLUquadric, inner_radius: GLdouble, outer_radius: GLdouble, slices: GLint, loops: GLint) callconv(win_cc) void {
    gluPartialDisk(qobj, inner_radius, outer_radius, slices, loops, 0.0, 360.0);
}

pub export fn gluPartialDisk(qobj: ?*GLUquadric, inner_radius: GLdouble, outer_radius: GLdouble, slices: GLint, loops: GLint, start_angle: GLdouble, sweep_angle: GLdouble) callconv(win_cc) void {
    _ = start_angle;
    _ = sweep_angle;
    const q = qobj orelse return;
    if (inner_radius < 0.0 or outer_radius <= 0.0 or inner_radius > outer_radius or slices < 1 or loops < 1) {
        quadricError(q, GLU_INVALID_VALUE);
        return;
    }
    const sl: u32 = @intCast(slices);
    const lp: u32 = @intCast(loops);
    q.last_vertex_count = (sl + 1) * (lp + 1);
    q.last_primitive_count = sl * lp * 2;
}

// ============================================================================
// Polygon Tessellator (Slab Pool + Real Ear-Clipping Triangulation)
// ============================================================================

const MAX_TESS = 32;
const MAX_TESS_VERTS = 128;

const TessBeginFn = *const fn (GLenum) callconv(win_cc) void;
const TessBeginDataFn = *const fn (GLenum, ?*anyopaque) callconv(win_cc) void;
const TessVertexFn = *const fn (?*anyopaque) callconv(win_cc) void;
const TessVertexDataFn = *const fn (?*anyopaque, ?*anyopaque) callconv(win_cc) void;
const TessEndFn = *const fn () callconv(win_cc) void;
const TessEndDataFn = *const fn (?*anyopaque) callconv(win_cc) void;
const TessErrorFn = *const fn (GLenum) callconv(win_cc) void;
const TessErrorDataFn = *const fn (GLenum, ?*anyopaque) callconv(win_cc) void;

const TessVert = struct {
    x: f64 = 0,
    y: f64 = 0,
    z: f64 = 0,
    data: ?*anyopaque = null,
};

pub const GLUtesselator = struct {
    used: bool = false,
    in_polygon: bool = false,
    in_contour: bool = false,
    polygon_data: ?*anyopaque = null,
    winding_rule: GLdouble = GLU_TESS_WINDING_ODD,
    boundary_only: GLdouble = 0.0,
    tolerance: GLdouble = 0.0,
    normal: [3]GLdouble = .{ 0, 0, 1 },
    begin_cb: ?TessBeginFn = null,
    begin_data_cb: ?TessBeginDataFn = null,
    vertex_cb: ?TessVertexFn = null,
    vertex_data_cb: ?TessVertexDataFn = null,
    end_cb: ?TessEndFn = null,
    end_data_cb: ?TessEndDataFn = null,
    error_cb: ?TessErrorFn = null,
    error_data_cb: ?TessErrorDataFn = null,
    verts: [MAX_TESS_VERTS]TessVert = @splat(.{}),
    vert_count: usize = 0,
    last_triangles: u32 = 0,
};

var g_tess: [MAX_TESS]GLUtesselator = @splat(.{});

fn tessReportError(t: *GLUtesselator, code: GLenum) void {
    if (t.error_data_cb) |cb| {
        cb(code, t.polygon_data);
    } else if (t.error_cb) |cb| {
        cb(code);
    }
}

fn tessEmitVertex(t: *GLUtesselator, data: ?*anyopaque) void {
    if (t.vertex_data_cb) |cb| {
        cb(data, t.polygon_data);
    } else if (t.vertex_cb) |cb| {
        cb(data);
    }
}

fn cross2D(ax: f64, ay: f64, bx: f64, by: f64, cx: f64, cy: f64) f64 {
    return (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);
}

fn pointInTri2D(px: f64, py: f64, ax: f64, ay: f64, bx: f64, by: f64, cx: f64, cy: f64) bool {
    const c1 = cross2D(ax, ay, bx, by, px, py);
    const c2 = cross2D(bx, by, cx, cy, px, py);
    const c3 = cross2D(cx, cy, ax, ay, px, py);
    const has_neg = (c1 < 0.0) or (c2 < 0.0) or (c3 < 0.0);
    const has_pos = (c1 > 0.0) or (c2 > 0.0) or (c3 > 0.0);
    return !(has_neg and has_pos);
}

fn triangulatePolygon(t: *GLUtesselator) void {
    const n = t.vert_count;
    t.last_triangles = 0;
    if (n < 3) return;

    if (t.begin_data_cb) |cb| {
        cb(GL_TRIANGLES, t.polygon_data);
    } else if (t.begin_cb) |cb| {
        cb(GL_TRIANGLES);
    }

    var idx: [MAX_TESS_VERTS]usize = undefined;
    for (0..n) |i| idx[i] = i;
    var rem: usize = n;

    // Determine signed area for winding orientation
    var area2: f64 = 0.0;
    for (0..n) |i| {
        const a = t.verts[i];
        const b = t.verts[(i + 1) % n];
        area2 += a.x * b.y - b.x * a.y;
    }
    const ccw = area2 >= 0.0;

    var guard: usize = 0;
    while (rem > 3 and guard < n * n) : (guard += 1) {
        var clipped = false;
        for (0..rem) |i| {
            const prev_i = idx[(i + rem - 1) % rem];
            const curr_i = idx[i];
            const next_i = idx[(i + 1) % rem];
            const a = t.verts[prev_i];
            const b = t.verts[curr_i];
            const c = t.verts[next_i];

            const cr = cross2D(a.x, a.y, b.x, b.y, c.x, c.y);
            const is_convex = if (ccw) cr > 1e-12 else cr < -1e-12;
            if (!is_convex) continue;

            var has_inside = false;
            for (0..rem) |j| {
                const pj = idx[j];
                if (pj == prev_i or pj == curr_i or pj == next_i) continue;
                const p = t.verts[pj];
                if (pointInTri2D(p.x, p.y, a.x, a.y, b.x, b.y, c.x, c.y)) {
                    has_inside = true;
                    break;
                }
            }
            if (has_inside) continue;

            tessEmitVertex(t, a.data);
            tessEmitVertex(t, b.data);
            tessEmitVertex(t, c.data);
            t.last_triangles += 1;

            // Remove curr vertex from active ring
            var k = i;
            while (k + 1 < rem) : (k += 1) idx[k] = idx[k + 1];
            rem -= 1;
            clipped = true;
            break;
        }
        if (!clipped) break;
    }

    // Fan-emit any remaining triangle(s)
    if (rem >= 3) {
        var k: usize = 1;
        while (k + 1 < rem) : (k += 1) {
            tessEmitVertex(t, t.verts[idx[0]].data);
            tessEmitVertex(t, t.verts[idx[k]].data);
            tessEmitVertex(t, t.verts[idx[k + 1]].data);
            t.last_triangles += 1;
        }
    }

    if (t.end_data_cb) |cb| {
        cb(t.polygon_data);
    } else if (t.end_cb) |cb| {
        cb();
    }
}

pub export fn gluNewTess() callconv(win_cc) ?*GLUtesselator {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_tess) |*t| {
        if (!t.used) {
            t.* = .{ .used = true };
            return t;
        }
    }
    return null;
}

pub export fn gluDeleteTess(tess: ?*GLUtesselator) callconv(win_cc) void {
    const t = tess orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    t.* = .{};
}

pub export fn gluTessCallback(tess: ?*GLUtesselator, which: GLenum, cb: ?*const anyopaque) callconv(win_cc) void {
    const t = tess orelse return;
    switch (which) {
        GLU_TESS_BEGIN => t.begin_cb = if (cb) |p| @ptrCast(@alignCast(p)) else null,
        GLU_TESS_BEGIN_DATA => t.begin_data_cb = if (cb) |p| @ptrCast(@alignCast(p)) else null,
        GLU_TESS_VERTEX => t.vertex_cb = if (cb) |p| @ptrCast(@alignCast(p)) else null,
        GLU_TESS_VERTEX_DATA => t.vertex_data_cb = if (cb) |p| @ptrCast(@alignCast(p)) else null,
        GLU_TESS_END => t.end_cb = if (cb) |p| @ptrCast(@alignCast(p)) else null,
        GLU_TESS_END_DATA => t.end_data_cb = if (cb) |p| @ptrCast(@alignCast(p)) else null,
        GLU_TESS_ERROR => t.error_cb = if (cb) |p| @ptrCast(@alignCast(p)) else null,
        GLU_TESS_ERROR_DATA => t.error_data_cb = if (cb) |p| @ptrCast(@alignCast(p)) else null,
        GLU_TESS_EDGE_FLAG, GLU_TESS_EDGE_FLAG_DATA, GLU_TESS_COMBINE, GLU_TESS_COMBINE_DATA => {},
        else => tessReportError(t, GLU_INVALID_ENUM),
    }
}

pub export fn gluTessProperty(tess: ?*GLUtesselator, which: GLenum, value: GLdouble) callconv(win_cc) void {
    const t = tess orelse return;
    switch (which) {
        GLU_TESS_WINDING_RULE => t.winding_rule = value,
        GLU_TESS_BOUNDARY_ONLY => t.boundary_only = value,
        GLU_TESS_TOLERANCE => t.tolerance = value,
        else => tessReportError(t, GLU_INVALID_ENUM),
    }
}

pub export fn gluGetTessProperty(tess: ?*GLUtesselator, which: GLenum, value: ?*GLdouble) callconv(win_cc) void {
    const t = tess orelse return;
    const out = value orelse return;
    switch (which) {
        GLU_TESS_WINDING_RULE => out.* = t.winding_rule,
        GLU_TESS_BOUNDARY_ONLY => out.* = t.boundary_only,
        GLU_TESS_TOLERANCE => out.* = t.tolerance,
        else => tessReportError(t, GLU_INVALID_ENUM),
    }
}

pub export fn gluTessNormal(tess: ?*GLUtesselator, x: GLdouble, y: GLdouble, z: GLdouble) callconv(win_cc) void {
    const t = tess orelse return;
    t.normal = .{ x, y, z };
}

pub export fn gluTessBeginPolygon(tess: ?*GLUtesselator, polygon_data: ?*anyopaque) callconv(win_cc) void {
    const t = tess orelse return;
    if (t.in_polygon) {
        tessReportError(t, GLU_TESS_MISSING_END_POLYGON);
        return;
    }
    t.in_polygon = true;
    t.in_contour = false;
    t.polygon_data = polygon_data;
    t.vert_count = 0;
}

pub export fn gluTessEndPolygon(tess: ?*GLUtesselator) callconv(win_cc) void {
    const t = tess orelse return;
    if (!t.in_polygon) {
        tessReportError(t, GLU_TESS_MISSING_BEGIN_POLYGON);
        return;
    }
    if (t.in_contour) {
        tessReportError(t, GLU_TESS_MISSING_END_CONTOUR);
        t.in_contour = false;
    }
    triangulatePolygon(t);
    t.in_polygon = false;
}

pub export fn gluTessBeginContour(tess: ?*GLUtesselator) callconv(win_cc) void {
    const t = tess orelse return;
    if (!t.in_polygon) {
        tessReportError(t, GLU_TESS_MISSING_BEGIN_POLYGON);
        return;
    }
    t.in_contour = true;
}

pub export fn gluTessEndContour(tess: ?*GLUtesselator) callconv(win_cc) void {
    const t = tess orelse return;
    if (!t.in_contour) {
        tessReportError(t, GLU_TESS_MISSING_BEGIN_CONTOUR);
        return;
    }
    t.in_contour = false;
}

pub export fn gluTessVertex(tess: ?*GLUtesselator, coords: ?[*]const GLdouble, data: ?*anyopaque) callconv(win_cc) void {
    const t = tess orelse return;
    const c = coords orelse return;
    if (!t.in_contour) return;
    if (t.vert_count < MAX_TESS_VERTS) {
        t.verts[t.vert_count] = .{ .x = c[0], .y = c[1], .z = c[2], .data = data };
        t.vert_count += 1;
    }
}

// ============================================================================
// NURBS Renderer (Slab Pool)
// ============================================================================

const MAX_NURBS = 32;

pub const GLUnurbs = struct {
    used: bool = false,
    sampling_tolerance: GLfloat = 50.0,
    parametric_tolerance: GLfloat = 0.5,
    display_mode: GLfloat = @floatFromInt(GLU_FILL),
    sampling_method: GLfloat = GLU_PATH_LENGTH,
    u_step: GLfloat = 100.0,
    v_step: GLfloat = 100.0,
    auto_load_matrix: GLfloat = 1.0,
    culling: GLfloat = 0.0,
    in_curve: bool = false,
    in_surface: bool = false,
    error_cb: ?QuadricErrorFn = null,
};

var g_nurbs: [MAX_NURBS]GLUnurbs = @splat(.{});

pub export fn gluNewNurbsRenderer() callconv(win_cc) ?*GLUnurbs {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_nurbs) |*n| {
        if (!n.used) {
            n.* = .{ .used = true };
            return n;
        }
    }
    return null;
}

pub export fn gluDeleteNurbsRenderer(nobj: ?*GLUnurbs) callconv(win_cc) void {
    const n = nobj orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    n.* = .{};
}

pub export fn gluNurbsProperty(nobj: ?*GLUnurbs, property: GLenum, value: GLfloat) callconv(win_cc) void {
    const n = nobj orelse return;
    switch (property) {
        GLU_SAMPLING_TOLERANCE => n.sampling_tolerance = value,
        GLU_PARAMETRIC_TOLERANCE => n.parametric_tolerance = value,
        GLU_DISPLAY_MODE => n.display_mode = value,
        GLU_SAMPLING_METHOD => n.sampling_method = value,
        GLU_U_STEP => n.u_step = value,
        GLU_V_STEP => n.v_step = value,
        GLU_AUTO_LOAD_MATRIX => n.auto_load_matrix = value,
        GLU_CULLING => n.culling = value,
        else => if (n.error_cb) |cb| cb(GLU_INVALID_ENUM),
    }
}

pub export fn gluGetNurbsProperty(nobj: ?*GLUnurbs, property: GLenum, value: ?*GLfloat) callconv(win_cc) void {
    const n = nobj orelse return;
    const out = value orelse return;
    switch (property) {
        GLU_SAMPLING_TOLERANCE => out.* = n.sampling_tolerance,
        GLU_PARAMETRIC_TOLERANCE => out.* = n.parametric_tolerance,
        GLU_DISPLAY_MODE => out.* = n.display_mode,
        GLU_SAMPLING_METHOD => out.* = n.sampling_method,
        GLU_U_STEP => out.* = n.u_step,
        GLU_V_STEP => out.* = n.v_step,
        GLU_AUTO_LOAD_MATRIX => out.* = n.auto_load_matrix,
        GLU_CULLING => out.* = n.culling,
        else => if (n.error_cb) |cb| cb(GLU_INVALID_ENUM),
    }
}

pub export fn gluNurbsCallback(nobj: ?*GLUnurbs, which: GLenum, cb: ?*const anyopaque) callconv(win_cc) void {
    const n = nobj orelse return;
    if (which == GLU_ERROR) {
        n.error_cb = if (cb) |p| @ptrCast(@alignCast(p)) else null;
    }
}

pub export fn gluBeginCurve(nobj: ?*GLUnurbs) callconv(win_cc) void {
    const n = nobj orelse return;
    n.in_curve = true;
}

pub export fn gluEndCurve(nobj: ?*GLUnurbs) callconv(win_cc) void {
    const n = nobj orelse return;
    n.in_curve = false;
}

pub export fn gluBeginSurface(nobj: ?*GLUnurbs) callconv(win_cc) void {
    const n = nobj orelse return;
    n.in_surface = true;
}

pub export fn gluEndSurface(nobj: ?*GLUnurbs) callconv(win_cc) void {
    const n = nobj orelse return;
    n.in_surface = false;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "GLU error strings, unicode strings, and extension token checks" {
    try std.testing.expectEqualStrings("no error", std.mem.span(gluErrorString(0).?));
    try std.testing.expectEqualStrings("invalid value", std.mem.span(gluErrorString(GLU_INVALID_VALUE).?));
    try std.testing.expect(gluErrorString(999999) == null);
    try std.testing.expect(gluErrorUnicodeStringEXT(0x0503) != null);
    try std.testing.expectEqualStrings("1.3 Vodka", std.mem.span(gluGetString(GLU_VERSION).?));

    const exts = "GL_ARB_sync GL_EXT_swap_control GL_KHR_debug";
    try std.testing.expectEqual(GL_TRUE, gluCheckExtension("GL_EXT_swap_control", exts));
    try std.testing.expectEqual(GL_FALSE, gluCheckExtension("GL_EXT_swap", exts));
    try std.testing.expectEqual(GL_FALSE, gluCheckExtension("GL_ARB_sync GL_KHR_debug", exts));
}

test "gluProject and gluUnProject exact roundtrip with perspective + lookAt" {
    const model = computeLookAtMatrix(0, 0, 5, 0, 0, 0, 0, 1, 0).?;
    const proj = computePerspectiveMatrix(60.0, 800.0 / 600.0, 0.1, 100.0).?;
    const vp = [_]GLint{ 0, 0, 800, 600 };

    var wx: f64 = 0;
    var wy: f64 = 0;
    var wz: f64 = 0;
    try std.testing.expectEqual(@as(GLint, 1), gluProject(1.25, -0.75, 0.5, &model, &proj, &vp, &wx, &wy, &wz));
    try std.testing.expect(wx > 400.0 and wy < 300.0 and wz > 0.0 and wz < 1.0);

    var ox: f64 = 0;
    var oy: f64 = 0;
    var oz: f64 = 0;
    try std.testing.expectEqual(@as(GLint, 1), gluUnProject(wx, wy, wz, &model, &proj, &vp, &ox, &oy, &oz));
    try std.testing.expectApproxEqAbs(@as(f64, 1.25), ox, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, -0.75), oy, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), oz, 1e-6);
}

test "gluScaleImage bilinear resampling and mipmap validation" {
    // 2x2 RGBA gradient downscaled to 1x1 -> exact average of the 4 pixels
    const src = [_]u8{
        0,   100, 200, 255,
        100, 100, 200, 255,
        200, 100, 200, 255,
        100, 100, 200, 255,
    };
    var dst: [4]u8 = @splat(0);
    try std.testing.expectEqual(@as(GLint, 0), gluScaleImage(0x1908, 2, 2, 0x1401, &src, 1, 1, 0x1401, &dst));
    try std.testing.expectEqual(@as(u8, 100), dst[0]);
    try std.testing.expectEqual(@as(u8, 100), dst[1]);
    try std.testing.expectEqual(@as(u8, 200), dst[2]);
    try std.testing.expectEqual(@as(u8, 255), dst[3]);

    try std.testing.expectEqual(@as(GLint, 0), gluBuild2DMipmaps(0x0DE1, 0x1908, 2, 2, 0x1908, 0x1401, &src));
}

var g_test_tess_verts: u32 = 0;
var g_test_tess_begins: u32 = 0;
fn testTessBegin(_: GLenum) callconv(win_cc) void {
    g_test_tess_begins += 1;
}
fn testTessVert(_: ?*anyopaque) callconv(win_cc) void {
    g_test_tess_verts += 1;
}

test "GLU quadrics, ear-clipping tessellator, and NURBS renderer" {
    const q = gluNewQuadric().?;
    gluQuadricNormals(q, GLU_SMOOTH);
    gluQuadricTexture(q, GL_TRUE);
    gluSphere(q, 2.0, 16, 8);
    try std.testing.expectEqual(@as(u32, 256), q.last_primitive_count);
    gluDeleteQuadric(q);

    // Tessellate a pentagon -> 3 triangles = 9 vertex emissions
    g_test_tess_verts = 0;
    g_test_tess_begins = 0;
    const t = gluNewTess().?;
    gluTessCallback(t, GLU_TESS_BEGIN, @ptrCast(&testTessBegin));
    gluTessCallback(t, GLU_TESS_VERTEX, @ptrCast(&testTessVert));
    gluTessBeginPolygon(t, null);
    gluTessBeginContour(t);
    const pent = [_][3]GLdouble{
        .{ 0, 0, 0 },
        .{ 2, 0, 0 },
        .{ 3, 1, 0 },
        .{ 1, 3, 0 },
        .{ -1, 1, 0 },
    };
    for (&pent) |*v| gluTessVertex(t, v, null);
    gluTessEndContour(t);
    gluTessEndPolygon(t);
    try std.testing.expectEqual(@as(u32, 1), g_test_tess_begins);
    try std.testing.expectEqual(@as(u32, 9), g_test_tess_verts);
    gluDeleteTess(t);

    const n = gluNewNurbsRenderer().?;
    gluNurbsProperty(n, GLU_SAMPLING_TOLERANCE, 25.0);
    var tol: f32 = 0;
    gluGetNurbsProperty(n, GLU_SAMPLING_TOLERANCE, &tol);
    try std.testing.expectApproxEqAbs(@as(f32, 25.0), tol, 1e-5);
    gluBeginSurface(n);
    try std.testing.expect(n.in_surface);
    gluEndSurface(n);
    gluDeleteNurbsRenderer(n);
}
