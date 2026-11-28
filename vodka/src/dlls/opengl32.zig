// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE opengl32.dll (x86_64, i386, aarch64 Windows PE).
// Clean-room OpenGL 1.1-4.6 Core + Compatibility + WGL state machine,
// matrix stacks, shader/program/buffer/VAO/FBO/texture registries, and
// 190+ GL 1.2-4.6 / ARB / EXT / WGL extension dispatch table.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

// ============================================================================
// SpinLock (32-bit atomic only, zero OS syscalls, freestanding PE safe)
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
// OpenGL / WGL Types & Constants
// ============================================================================

pub const GLboolean = u8;
pub const GLbyte = i8;
pub const GLubyte = u8;
pub const GLshort = i16;
pub const GLushort = u16;
pub const GLint = i32;
pub const GLuint = u32;
pub const GLsizei = i32;
pub const GLenum = u32;
pub const GLbitfield = u32;
pub const GLfloat = f32;
pub const GLclampf = f32;
pub const GLdouble = f64;
pub const GLclampd = f64;
pub const GLintptr = isize;
pub const GLsizeiptr = isize;
pub const GLint64 = i64;
pub const GLuint64 = u64;
pub const GLchar = u8;
pub const GLsync = ?*anyopaque;

pub const GL_FALSE: GLboolean = 0;
pub const GL_TRUE: GLboolean = 1;

// Errors
pub const GL_NO_ERROR: GLenum = 0x0000;
pub const GL_INVALID_ENUM: GLenum = 0x0500;
pub const GL_INVALID_VALUE: GLenum = 0x0501;
pub const GL_INVALID_OPERATION: GLenum = 0x0502;
pub const GL_STACK_OVERFLOW: GLenum = 0x0503;
pub const GL_STACK_UNDERFLOW: GLenum = 0x0504;
pub const GL_OUT_OF_MEMORY: GLenum = 0x0505;
pub const GL_INVALID_FRAMEBUFFER_OPERATION: GLenum = 0x0506;

// Strings
pub const GL_VENDOR: GLenum = 0x1F00;
pub const GL_RENDERER: GLenum = 0x1F01;
pub const GL_VERSION: GLenum = 0x1F02;
pub const GL_EXTENSIONS: GLenum = 0x1F03;
pub const GL_SHADING_LANGUAGE_VERSION: GLenum = 0x8B8C;

// Matrix Modes
pub const GL_MODELVIEW: GLenum = 0x1700;
pub const GL_PROJECTION: GLenum = 0x1701;
pub const GL_TEXTURE: GLenum = 0x1702;
pub const GL_COLOR: GLenum = 0x1800;

// Capabilities / State Enums
pub const GL_POINTS: GLenum = 0x0000;
pub const GL_LINES: GLenum = 0x0001;
pub const GL_LINE_LOOP: GLenum = 0x0002;
pub const GL_LINE_STRIP: GLenum = 0x0003;
pub const GL_TRIANGLES: GLenum = 0x0004;
pub const GL_TRIANGLE_STRIP: GLenum = 0x0005;
pub const GL_TRIANGLE_FAN: GLenum = 0x0006;
pub const GL_QUADS: GLenum = 0x0007;
pub const GL_QUAD_STRIP: GLenum = 0x0008;
pub const GL_POLYGON: GLenum = 0x0009;
pub const GL_PATCHES: GLenum = 0x000E;

pub const GL_NEVER: GLenum = 0x0200;
pub const GL_LESS: GLenum = 0x0201;
pub const GL_EQUAL: GLenum = 0x0202;
pub const GL_LEQUAL: GLenum = 0x0203;
pub const GL_GREATER: GLenum = 0x0204;
pub const GL_NOTEQUAL: GLenum = 0x0205;
pub const GL_GEQUAL: GLenum = 0x0206;
pub const GL_ALWAYS: GLenum = 0x0207;

pub const GL_FRONT: GLenum = 0x0404;
pub const GL_BACK: GLenum = 0x0405;
pub const GL_FRONT_AND_BACK: GLenum = 0x0408;
pub const GL_CW: GLenum = 0x0900;
pub const GL_CCW: GLenum = 0x0901;

pub const GL_POINT: GLenum = 0x1B00;
pub const GL_LINE: GLenum = 0x1B01;
pub const GL_FILL: GLenum = 0x1B02;

pub const GL_FLAT: GLenum = 0x1D00;
pub const GL_SMOOTH: GLenum = 0x1D01;

pub const GL_KEEP: GLenum = 0x1E00;
pub const GL_ZERO: GLenum = 0;
pub const GL_ONE: GLenum = 1;
pub const GL_SRC_ALPHA: GLenum = 0x0302;
pub const GL_ONE_MINUS_SRC_ALPHA: GLenum = 0x0303;
pub const GL_FUNC_ADD: GLenum = 0x8006;

pub const GL_LINE_SMOOTH: GLenum = 0x0B20;
pub const GL_POINT_SMOOTH: GLenum = 0x0B10;
pub const GL_CULL_FACE: GLenum = 0x0B44;
pub const GL_LIGHTING: GLenum = 0x0B50;
pub const GL_COLOR_MATERIAL: GLenum = 0x0B57;
pub const GL_FOG: GLenum = 0x0B60;
pub const GL_DEPTH_TEST: GLenum = 0x0B71;
pub const GL_STENCIL_TEST: GLenum = 0x0B90;
pub const GL_NORMALIZE: GLenum = 0x0BA1;
pub const GL_ALPHA_TEST: GLenum = 0x0BC0;
pub const GL_DITHER: GLenum = 0x0BD0;
pub const GL_BLEND: GLenum = 0x0BE2;
pub const GL_SCISSOR_TEST: GLenum = 0x0C11;
pub const GL_TEXTURE_1D: GLenum = 0x0DE0;
pub const GL_TEXTURE_2D: GLenum = 0x0DE1;
pub const GL_TEXTURE_3D: GLenum = 0x806F;
pub const GL_TEXTURE_CUBE_MAP: GLenum = 0x8513;
pub const GL_TEXTURE_2D_ARRAY: GLenum = 0x8C1A;
pub const GL_TEXTURE_2D_MULTISAMPLE: GLenum = 0x9100;
pub const GL_POLYGON_OFFSET_FILL: GLenum = 0x8037;
pub const GL_MULTISAMPLE: GLenum = 0x809D;
pub const GL_SAMPLE_ALPHA_TO_COVERAGE: GLenum = 0x809E;
pub const GL_PROGRAM_POINT_SIZE: GLenum = 0x8642;
pub const GL_FRAMEBUFFER_SRGB: GLenum = 0x8DB9;
pub const GL_PRIMITIVE_RESTART: GLenum = 0x8F9D;
pub const GL_DEBUG_OUTPUT: GLenum = 0x92E0;
pub const GL_LIGHT0: GLenum = 0x4000;
pub const GL_LIGHT7: GLenum = 0x4007;

// Client states
pub const GL_VERTEX_ARRAY: GLenum = 0x8074;
pub const GL_NORMAL_ARRAY: GLenum = 0x8075;
pub const GL_COLOR_ARRAY: GLenum = 0x8076;
pub const GL_TEXTURE_COORD_ARRAY: GLenum = 0x8078;

// Get parameters
pub const GL_CURRENT_COLOR: GLenum = 0x0B00;
pub const GL_CURRENT_NORMAL: GLenum = 0x0B02;
pub const GL_POINT_SIZE: GLenum = 0x0B11;
pub const GL_LINE_WIDTH: GLenum = 0x0B21;
pub const GL_POLYGON_MODE: GLenum = 0x0B40;
pub const GL_CULL_FACE_MODE: GLenum = 0x0B45;
pub const GL_FRONT_FACE: GLenum = 0x0B46;
pub const GL_SHADE_MODEL: GLenum = 0x0B54;
pub const GL_DEPTH_RANGE: GLenum = 0x0B70;
pub const GL_DEPTH_WRITEMASK: GLenum = 0x0B72;
pub const GL_DEPTH_CLEAR_VALUE: GLenum = 0x0B73;
pub const GL_DEPTH_FUNC: GLenum = 0x0B74;
pub const GL_STENCIL_CLEAR_VALUE: GLenum = 0x0B91;
pub const GL_MATRIX_MODE: GLenum = 0x0BA0;
pub const GL_VIEWPORT: GLenum = 0x0BA2;
pub const GL_MODELVIEW_STACK_DEPTH: GLenum = 0x0BA3;
pub const GL_PROJECTION_STACK_DEPTH: GLenum = 0x0BA4;
pub const GL_TEXTURE_STACK_DEPTH: GLenum = 0x0BA5;
pub const GL_MODELVIEW_MATRIX: GLenum = 0x0BA6;
pub const GL_PROJECTION_MATRIX: GLenum = 0x0BA7;
pub const GL_TEXTURE_MATRIX: GLenum = 0x0BA8;
pub const GL_BLEND_DST: GLenum = 0x0BE0;
pub const GL_BLEND_SRC: GLenum = 0x0BE1;
pub const GL_SCISSOR_BOX: GLenum = 0x0C10;
pub const GL_COLOR_CLEAR_VALUE: GLenum = 0x0C22;
pub const GL_COLOR_WRITEMASK: GLenum = 0x0C23;
pub const GL_UNPACK_ALIGNMENT: GLenum = 0x0CF5;
pub const GL_PACK_ALIGNMENT: GLenum = 0x0D05;
pub const GL_MAX_TEXTURE_SIZE: GLenum = 0x0D33;
pub const GL_MAX_MODELVIEW_STACK_DEPTH: GLenum = 0x0D36;
pub const GL_MAX_PROJECTION_STACK_DEPTH: GLenum = 0x0D38;
pub const GL_MAX_TEXTURE_STACK_DEPTH: GLenum = 0x0D39;
pub const GL_MAX_VIEWPORT_DIMS: GLenum = 0x0D3A;
pub const GL_TEXTURE_BINDING_1D: GLenum = 0x8068;
pub const GL_TEXTURE_BINDING_2D: GLenum = 0x8069;
pub const GL_TEXTURE_BINDING_3D: GLenum = 0x806A;
pub const GL_MAX_3D_TEXTURE_SIZE: GLenum = 0x8073;
pub const GL_MAX_ELEMENTS_VERTICES: GLenum = 0x80E8;
pub const GL_MAX_ELEMENTS_INDICES: GLenum = 0x80E9;
pub const GL_BLEND_DST_RGB: GLenum = 0x80C8;
pub const GL_BLEND_SRC_RGB: GLenum = 0x80C9;
pub const GL_BLEND_DST_ALPHA: GLenum = 0x80CA;
pub const GL_BLEND_SRC_ALPHA: GLenum = 0x80CB;
pub const GL_ACTIVE_TEXTURE: GLenum = 0x84E0;
pub const GL_TEXTURE0: GLenum = 0x84C0;
pub const GL_MAX_CUBE_MAP_TEXTURE_SIZE: GLenum = 0x851C;
pub const GL_MAX_VERTEX_ATTRIBS: GLenum = 0x8869;
pub const GL_MAX_TEXTURE_IMAGE_UNITS: GLenum = 0x8872;
pub const GL_MAX_DRAW_BUFFERS: GLenum = 0x8824;
pub const GL_ARRAY_BUFFER: GLenum = 0x8892;
pub const GL_ELEMENT_ARRAY_BUFFER: GLenum = 0x8893;
pub const GL_ARRAY_BUFFER_BINDING: GLenum = 0x8894;
pub const GL_ELEMENT_ARRAY_BUFFER_BINDING: GLenum = 0x8895;
pub const GL_PIXEL_PACK_BUFFER: GLenum = 0x88EB;
pub const GL_PIXEL_UNPACK_BUFFER: GLenum = 0x88EC;
pub const GL_UNIFORM_BUFFER: GLenum = 0x8A11;
pub const GL_COPY_READ_BUFFER: GLenum = 0x8F36;
pub const GL_COPY_WRITE_BUFFER: GLenum = 0x8F37;
pub const GL_SHADER_STORAGE_BUFFER: GLenum = 0x90D2;
pub const GL_DRAW_INDIRECT_BUFFER: GLenum = 0x8F3F;
pub const GL_DISPATCH_INDIRECT_BUFFER: GLenum = 0x90EE;
pub const GL_TRANSFORM_FEEDBACK_BUFFER: GLenum = 0x8C8E;
pub const GL_ATOMIC_COUNTER_BUFFER: GLenum = 0x92C0;
pub const GL_TEXTURE_BUFFER: GLenum = 0x8C2A;
pub const GL_CURRENT_PROGRAM: GLenum = 0x8B8D;
pub const GL_VERTEX_ARRAY_BINDING: GLenum = 0x85B5;
pub const GL_MAX_COMBINED_TEXTURE_IMAGE_UNITS: GLenum = 0x8B4D;
pub const GL_MAX_VERTEX_UNIFORM_COMPONENTS: GLenum = 0x8B4A;
pub const GL_MAX_FRAGMENT_UNIFORM_COMPONENTS: GLenum = 0x8B49;
pub const GL_MAX_UNIFORM_BUFFER_BINDINGS: GLenum = 0x8A2F;
pub const GL_MAX_UNIFORM_BLOCK_SIZE: GLenum = 0x8A30;
pub const GL_MAJOR_VERSION: GLenum = 0x821B;
pub const GL_MINOR_VERSION: GLenum = 0x821C;
pub const GL_NUM_EXTENSIONS: GLenum = 0x821D;
pub const GL_CONTEXT_FLAGS: GLenum = 0x821E;
pub const GL_CONTEXT_PROFILE_MASK: GLenum = 0x9126;
pub const GL_FRAMEBUFFER_BINDING: GLenum = 0x8CA6;
pub const GL_READ_FRAMEBUFFER_BINDING: GLenum = 0x8CAA;
pub const GL_READ_FRAMEBUFFER: GLenum = 0x8CA8;
pub const GL_DRAW_FRAMEBUFFER: GLenum = 0x8CA9;
pub const GL_FRAMEBUFFER: GLenum = 0x8D40;
pub const GL_RENDERBUFFER: GLenum = 0x8D41;
pub const GL_MAX_COLOR_ATTACHMENTS: GLenum = 0x8CDF;
pub const GL_MAX_SAMPLES: GLenum = 0x8D57;
pub const GL_FRAMEBUFFER_COMPLETE: GLenum = 0x8CD5;
pub const GL_FRAMEBUFFER_INCOMPLETE_MISSING_ATTACHMENT: GLenum = 0x8CD7;
pub const GL_FRAMEBUFFER_UNDEFINED: GLenum = 0x8219;

// Shaders & Programs
pub const GL_FRAGMENT_SHADER: GLenum = 0x8B30;
pub const GL_VERTEX_SHADER: GLenum = 0x8B31;
pub const GL_GEOMETRY_SHADER: GLenum = 0x8DD9;
pub const GL_TESS_EVALUATION_SHADER: GLenum = 0x8E87;
pub const GL_TESS_CONTROL_SHADER: GLenum = 0x8E88;
pub const GL_COMPUTE_SHADER: GLenum = 0x91B9;

pub const GL_SHADER_TYPE: GLenum = 0x8B4F;
pub const GL_DELETE_STATUS: GLenum = 0x8B80;
pub const GL_COMPILE_STATUS: GLenum = 0x8B81;
pub const GL_LINK_STATUS: GLenum = 0x8B82;
pub const GL_VALIDATE_STATUS: GLenum = 0x8B83;
pub const GL_INFO_LOG_LENGTH: GLenum = 0x8B84;
pub const GL_ATTACHED_SHADERS: GLenum = 0x8B85;
pub const GL_ACTIVE_UNIFORMS: GLenum = 0x8B86;
pub const GL_ACTIVE_UNIFORM_MAX_LENGTH: GLenum = 0x8B87;
pub const GL_SHADER_SOURCE_LENGTH: GLenum = 0x8B88;
pub const GL_ACTIVE_ATTRIBUTES: GLenum = 0x8B89;
pub const GL_ACTIVE_ATTRIBUTE_MAX_LENGTH: GLenum = 0x8B8A;

// Buffer params
pub const GL_BUFFER_SIZE: GLenum = 0x8764;
pub const GL_BUFFER_USAGE: GLenum = 0x8765;
pub const GL_BUFFER_MAPPED: GLenum = 0x88BC;

// Texture params
pub const GL_TEXTURE_MAG_FILTER: GLenum = 0x2800;
pub const GL_TEXTURE_MIN_FILTER: GLenum = 0x2801;
pub const GL_TEXTURE_WRAP_S: GLenum = 0x2802;
pub const GL_TEXTURE_WRAP_T: GLenum = 0x2803;
pub const GL_TEXTURE_WRAP_R: GLenum = 0x8072;
pub const GL_TEXTURE_WIDTH: GLenum = 0x1000;
pub const GL_TEXTURE_HEIGHT: GLenum = 0x1001;
pub const GL_TEXTURE_INTERNAL_FORMAT: GLenum = 0x1003;
pub const GL_NEAREST: GLint = 0x2600;
pub const GL_LINEAR: GLint = 0x2601;
pub const GL_REPEAT: GLint = 0x2901;

// Sync
pub const GL_ALREADY_SIGNALED: GLenum = 0x911A;
pub const GL_CONDITION_SATISFIED: GLenum = 0x911C;
pub const GL_SYNC_STATUS: GLenum = 0x9114;
pub const GL_SIGNALED: GLint = 0x9119;
pub const GL_OBJECT_TYPE: GLenum = 0x9112;
pub const GL_SYNC_FENCE: GLint = 0x9116;

// Clear bits
pub const GL_DEPTH_BUFFER_BIT: GLbitfield = 0x00000100;
pub const GL_STENCIL_BUFFER_BIT: GLbitfield = 0x00000400;
pub const GL_COLOR_BUFFER_BIT: GLbitfield = 0x00004000;

// WGL Pixel Format Descriptor
pub const PixelFormatDescriptor = extern struct {
    nSize: u16 = @sizeOf(PixelFormatDescriptor),
    nVersion: u16 = 1,
    dwFlags: u32 = 0,
    iPixelType: u8 = 0,
    cColorBits: u8 = 32,
    cRedBits: u8 = 8,
    cRedShift: u8 = 0,
    cGreenBits: u8 = 8,
    cGreenShift: u8 = 8,
    cBlueBits: u8 = 8,
    cBlueShift: u8 = 16,
    cAlphaBits: u8 = 8,
    cAlphaShift: u8 = 24,
    cAccumBits: u8 = 0,
    cAccumRedBits: u8 = 0,
    cAccumGreenBits: u8 = 0,
    cAccumBlueBits: u8 = 0,
    cAccumAlphaBits: u8 = 0,
    cDepthBits: u8 = 24,
    cStencilBits: u8 = 8,
    cAuxBuffers: u8 = 0,
    iLayerType: u8 = 0,
    bReserved: u8 = 0,
    dwLayerMask: u32 = 0,
    dwVisibleMask: u32 = 0,
    dwDamageMask: u32 = 0,
};

pub const PFD_DOUBLEBUFFER: u32 = 0x00000001;
pub const PFD_DRAW_TO_WINDOW: u32 = 0x00000004;
pub const PFD_SUPPORT_OPENGL: u32 = 0x00000020;
pub const PFD_TYPE_RGBA: u8 = 0;

// WGL ARB constants
pub const WGL_CONTEXT_MAJOR_VERSION_ARB: i32 = 0x2091;
pub const WGL_CONTEXT_MINOR_VERSION_ARB: i32 = 0x2092;
pub const WGL_CONTEXT_FLAGS_ARB: i32 = 0x2094;
pub const WGL_CONTEXT_PROFILE_MASK_ARB: i32 = 0x9126;

const STANDARD_PFDS = [_]PixelFormatDescriptor{
    // 1: 32-bit RGBA, 24-bit depth, 8-bit stencil, double-buffered
    .{
        .dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER,
        .iPixelType = PFD_TYPE_RGBA,
        .cColorBits = 32,
        .cRedBits = 8,
        .cGreenBits = 8,
        .cBlueBits = 8,
        .cAlphaBits = 8,
        .cDepthBits = 24,
        .cStencilBits = 8,
    },
    // 2: 32-bit RGBA, 24-bit depth, 0-bit stencil, double-buffered
    .{
        .dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER,
        .iPixelType = PFD_TYPE_RGBA,
        .cColorBits = 32,
        .cRedBits = 8,
        .cGreenBits = 8,
        .cBlueBits = 8,
        .cAlphaBits = 8,
        .cDepthBits = 24,
        .cStencilBits = 0,
    },
    // 3: 32-bit RGBA, 16-bit depth, 0-bit stencil, single-buffered
    .{
        .dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL,
        .iPixelType = PFD_TYPE_RGBA,
        .cColorBits = 32,
        .cRedBits = 8,
        .cGreenBits = 8,
        .cBlueBits = 8,
        .cAlphaBits = 8,
        .cDepthBits = 16,
        .cStencilBits = 0,
    },
    // 4: 24-bit RGB, 24-bit depth, 8-bit stencil, double-buffered
    .{
        .dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER,
        .iPixelType = PFD_TYPE_RGBA,
        .cColorBits = 24,
        .cRedBits = 8,
        .cGreenBits = 8,
        .cBlueBits = 8,
        .cAlphaBits = 0,
        .cDepthBits = 24,
        .cStencilBits = 8,
    },
};

// ============================================================================
// Extension Strings
// ============================================================================

const EXTENSIONS_LIST = [_][*:0]const u8{
    "GL_ARB_vertex_buffer_object",
    "GL_ARB_vertex_array_object",
    "GL_ARB_framebuffer_object",
    "GL_ARB_shader_objects",
    "GL_ARB_vertex_shader",
    "GL_ARB_fragment_shader",
    "GL_ARB_geometry_shader4",
    "GL_ARB_tessellation_shader",
    "GL_ARB_compute_shader",
    "GL_ARB_draw_instanced",
    "GL_ARB_instanced_arrays",
    "GL_ARB_draw_elements_base_vertex",
    "GL_ARB_uniform_buffer_object",
    "GL_ARB_shader_storage_buffer_object",
    "GL_ARB_sampler_objects",
    "GL_ARB_sync",
    "GL_ARB_direct_state_access",
    "GL_ARB_texture_storage",
    "GL_ARB_texture_multisample",
    "GL_ARB_multitexture",
    "GL_ARB_multisample",
    "GL_ARB_pixel_buffer_object",
    "GL_ARB_texture_float",
    "GL_ARB_half_float_pixel",
    "GL_ARB_depth_buffer_float",
    "GL_ARB_color_buffer_float",
    "GL_ARB_draw_buffers",
    "GL_ARB_separate_shader_objects",
    "GL_ARB_buffer_storage",
    "GL_ARB_clip_control",
    "GL_ARB_debug_output",
    "GL_EXT_framebuffer_object",
    "GL_EXT_framebuffer_blit",
    "GL_EXT_texture_filter_anisotropic",
    "GL_EXT_blend_func_separate",
    "GL_EXT_blend_equation_separate",
    "GL_KHR_debug",
};

const EXTENSIONS_COMBINED: [*:0]const u8 =
    "GL_ARB_vertex_buffer_object GL_ARB_vertex_array_object GL_ARB_framebuffer_object " ++
    "GL_ARB_shader_objects GL_ARB_vertex_shader GL_ARB_fragment_shader GL_ARB_geometry_shader4 " ++
    "GL_ARB_tessellation_shader GL_ARB_compute_shader GL_ARB_draw_instanced GL_ARB_instanced_arrays " ++
    "GL_ARB_draw_elements_base_vertex GL_ARB_uniform_buffer_object GL_ARB_shader_storage_buffer_object " ++
    "GL_ARB_sampler_objects GL_ARB_sync GL_ARB_direct_state_access GL_ARB_texture_storage " ++
    "GL_ARB_texture_multisample GL_ARB_multitexture GL_ARB_multisample GL_ARB_pixel_buffer_object " ++
    "GL_ARB_texture_float GL_ARB_half_float_pixel GL_ARB_depth_buffer_float GL_ARB_color_buffer_float " ++
    "GL_ARB_draw_buffers GL_ARB_separate_shader_objects GL_ARB_buffer_storage GL_ARB_clip_control " ++
    "GL_ARB_debug_output GL_EXT_framebuffer_object GL_EXT_framebuffer_blit " ++
    "GL_EXT_texture_filter_anisotropic GL_EXT_blend_func_separate GL_EXT_blend_equation_separate GL_KHR_debug";

const WGL_EXTENSIONS_STR: [*:0]const u8 =
    "WGL_ARB_extensions_string WGL_EXT_extensions_string WGL_ARB_create_context " ++
    "WGL_ARB_create_context_profile WGL_ARB_pixel_format WGL_ARB_make_current_read " ++
    "WGL_ARB_pbuffer WGL_ARB_multisample WGL_EXT_swap_control WGL_EXT_swap_control_tear";

// ============================================================================
// 4x4 Column-Major Matrix Math
// ============================================================================

pub const Mat4 = [16]f64;

fn mat4Identity() Mat4 {
    return .{
        1, 0, 0, 0,
        0, 1, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1,
    };
}

fn mat4Mul(a: Mat4, b: Mat4) Mat4 {
    var out: Mat4 = @splat(0.0);
    // Column-major: element (row, col) is at index col*4 + row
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

fn mat4Translate(x: f64, y: f64, z: f64) Mat4 {
    var m = mat4Identity();
    m[12] = x;
    m[13] = y;
    m[14] = z;
    return m;
}

fn mat4Scale(x: f64, y: f64, z: f64) Mat4 {
    var m = mat4Identity();
    m[0] = x;
    m[5] = y;
    m[10] = z;
    return m;
}

fn mat4Rotate(angle_deg: f64, rx: f64, ry: f64, rz: f64) Mat4 {
    const len = @sqrt(rx * rx + ry * ry + rz * rz);
    if (len == 0.0) return mat4Identity();
    const x = rx / len;
    const y = ry / len;
    const z = rz / len;
    const rad = angle_deg * (std.math.pi / 180.0);
    const c = @cos(rad);
    const s = @sin(rad);
    const t = 1.0 - c;
    return .{
        x * x * t + c,     y * x * t + z * s, z * x * t - y * s, 0,
        x * y * t - z * s, y * y * t + c,     z * y * t + x * s, 0,
        x * z * t + y * s, y * z * t - x * s, z * z * t + c,     0,
        0,                 0,                 0,                 1,
    };
}

fn mat4Ortho(left: f64, right: f64, bottom: f64, top: f64, near_val: f64, far_val: f64) Mat4 {
    const rl = right - left;
    const tb = top - bottom;
    const fn_diff = far_val - near_val;
    return .{
        2.0 / rl,                      0,                             0,                               0,
        0,                             2.0 / tb,                      0,                               0,
        0,                             0,                             -2.0 / fn_diff,                  0,
        -(right + left) / rl,          -(top + bottom) / tb,          -(far_val + near_val) / fn_diff, 1,
    };
}

fn mat4Frustum(left: f64, right: f64, bottom: f64, top: f64, near_val: f64, far_val: f64) Mat4 {
    const rl = right - left;
    const tb = top - bottom;
    const fn_diff = far_val - near_val;
    const two_n = 2.0 * near_val;
    return .{
        two_n / rl,             0,                      0,                                 0,
        0,                      two_n / tb,             0,                                 0,
        (right + left) / rl,    (top + bottom) / tb,    -(far_val + near_val) / fn_diff,   -1.0,
        0,                      0,                      -(two_n * far_val) / fn_diff,      0,
    };
}

// ============================================================================
// Object Registries (Buffers, VAOs, Shaders, Programs, Textures, FBOs, RBOs,
// Display Lists, Samplers, Queries, Syncs, Transform Feedbacks, Pipelines)
// ============================================================================

const MAX_BUFFERS = 128;
const BUFFER_POOL_PAGES = 128;
const BUFFER_PAGE_SIZE = 4096; // 512 KiB BSS slab pool

const BufferObj = struct {
    used: bool = false,
    id: GLuint = 0,
    target: GLenum = 0,
    usage: GLenum = 0x88E4, // GL_STATIC_DRAW
    size: usize = 0,
    pool_page: u16 = 0,
    pool_pages: u16 = 0,
    mapped: bool = false,
};

var g_buffers: [MAX_BUFFERS]BufferObj = @splat(.{});
var g_buffer_pool: [BUFFER_POOL_PAGES * BUFFER_PAGE_SIZE]u8 = @splat(0);
var g_buffer_page_used: [BUFFER_POOL_PAGES]bool = @splat(false);
var g_next_buffer_id: GLuint = 1;

fn allocBufferPages(byte_len: usize) ?u16 {
    if (byte_len == 0) return 0;
    const needed: usize = (byte_len + BUFFER_PAGE_SIZE - 1) / BUFFER_PAGE_SIZE;
    if (needed > BUFFER_POOL_PAGES) return null;
    var run: usize = 0;
    var start: usize = 0;
    for (0..BUFFER_POOL_PAGES) |i| {
        if (!g_buffer_page_used[i]) {
            if (run == 0) start = i;
            run += 1;
            if (run == needed) {
                for (start..start + needed) |p| g_buffer_page_used[p] = true;
                return @intCast(start);
            }
        } else {
            run = 0;
        }
    }
    return null;
}

fn freeBufferPages(start: u16, count: u16) void {
    if (count == 0) return;
    const s: usize = start;
    const e: usize = @min(s + count, BUFFER_POOL_PAGES);
    for (s..e) |p| g_buffer_page_used[p] = false;
}

fn findBuffer(id: GLuint) ?*BufferObj {
    if (id == 0) return null;
    for (&g_buffers) |*b| {
        if (b.used and b.id == id) return b;
    }
    return null;
}

fn createBufferSlot(id: GLuint) ?*BufferObj {
    if (findBuffer(id)) |b| return b;
    for (&g_buffers) |*b| {
        if (!b.used) {
            b.* = .{ .used = true, .id = id };
            return b;
        }
    }
    return null;
}

// VAOs
const MAX_VAOS = 64;
const MAX_VERTEX_ATTRIBS = 16;

const VertexAttribState = struct {
    enabled: bool = false,
    size: GLint = 4,
    typ: GLenum = 0x1406, // GL_FLOAT
    normalized: GLboolean = GL_FALSE,
    stride: GLsizei = 0,
    pointer: usize = 0,
    buffer: GLuint = 0,
    divisor: GLuint = 0,
    value: [4]f32 = .{ 0, 0, 0, 1 },
};

const VaoObj = struct {
    used: bool = false,
    id: GLuint = 0,
    element_array_buffer: GLuint = 0,
    attribs: [MAX_VERTEX_ATTRIBS]VertexAttribState = @splat(.{}),
};

var g_vaos: [MAX_VAOS]VaoObj = @splat(.{});
var g_default_vao: VaoObj = .{ .used = true, .id = 0 };
var g_next_vao_id: GLuint = 1;

fn findVao(id: GLuint) ?*VaoObj {
    if (id == 0) return &g_default_vao;
    for (&g_vaos) |*v| {
        if (v.used and v.id == id) return v;
    }
    return null;
}

// Shaders
const MAX_SHADERS = 64;
const MAX_SHADER_SRC = 2048;
const MAX_INFO_LOG = 256;

const ShaderObj = struct {
    used: bool = false,
    id: GLuint = 0,
    shader_type: GLenum = 0,
    compiled: bool = false,
    deleted: bool = false,
    source: [MAX_SHADER_SRC]u8 = @splat(0),
    source_len: usize = 0,
    info_log: [MAX_INFO_LOG]u8 = @splat(0),
    info_log_len: usize = 0,
};

var g_shaders: [MAX_SHADERS]ShaderObj = @splat(.{});
var g_next_shader_id: GLuint = 1;

fn findShader(id: GLuint) ?*ShaderObj {
    if (id == 0) return null;
    for (&g_shaders) |*s| {
        if (s.used and s.id == id) return s;
    }
    return null;
}

// Programs
const MAX_PROGRAMS = 32;
const MAX_ATTACHED_SHADERS = 6;
const MAX_UNIFORMS_PER_PROG = 32;
const MAX_UNIFORM_NAME = 64;

const UniformEntry = struct {
    used: bool = false,
    name: [MAX_UNIFORM_NAME]u8 = @splat(0),
    name_len: usize = 0,
    values_f: [16]f32 = @splat(0.0),
    values_i: [4]i32 = @splat(0),
};

const ProgramObj = struct {
    used: bool = false,
    id: GLuint = 0,
    linked: bool = false,
    validated: bool = false,
    deleted: bool = false,
    attached: [MAX_ATTACHED_SHADERS]GLuint = @splat(0),
    attached_count: usize = 0,
    uniforms: [MAX_UNIFORMS_PER_PROG]UniformEntry = @splat(.{}),
    attrib_names: [MAX_VERTEX_ATTRIBS][32]u8 = @splat(@splat(0)),
    attrib_lens: [MAX_VERTEX_ATTRIBS]usize = @splat(0),
    info_log: [MAX_INFO_LOG]u8 = @splat(0),
    info_log_len: usize = 0,
};

var g_programs: [MAX_PROGRAMS]ProgramObj = @splat(.{});
var g_next_program_id: GLuint = 1;

fn findProgram(id: GLuint) ?*ProgramObj {
    if (id == 0) return null;
    for (&g_programs) |*p| {
        if (p.used and p.id == id) return p;
    }
    return null;
}

// Textures
const MAX_TEXTURES = 128;

const TextureObj = struct {
    used: bool = false,
    id: GLuint = 0,
    target: GLenum = 0,
    width: GLsizei = 0,
    height: GLsizei = 0,
    depth: GLsizei = 1,
    internal_format: GLint = 0x1908, // GL_RGBA
    min_filter: GLint = GL_NEAREST,
    mag_filter: GLint = GL_LINEAR,
    wrap_s: GLint = GL_REPEAT,
    wrap_t: GLint = GL_REPEAT,
    wrap_r: GLint = GL_REPEAT,
    mip_levels: GLint = 1,
};

var g_textures: [MAX_TEXTURES]TextureObj = @splat(.{});
var g_next_texture_id: GLuint = 1;

fn findTexture(id: GLuint) ?*TextureObj {
    if (id == 0) return null;
    for (&g_textures) |*t| {
        if (t.used and t.id == id) return t;
    }
    return null;
}

fn ensureTexture(id: GLuint) ?*TextureObj {
    if (id == 0) return null;
    if (findTexture(id)) |t| return t;
    for (&g_textures) |*t| {
        if (!t.used) {
            t.* = .{ .used = true, .id = id };
            return t;
        }
    }
    return null;
}

// Framebuffers & Renderbuffers
const MAX_FBOS = 32;
const MAX_COLOR_ATTACHMENTS = 8;

const FboAttachment = struct {
    obj_type: GLenum = 0, // GL_TEXTURE or GL_RENDERBUFFER
    obj_id: GLuint = 0,
    level: GLint = 0,
};

const FboObj = struct {
    used: bool = false,
    id: GLuint = 0,
    color: [MAX_COLOR_ATTACHMENTS]FboAttachment = @splat(.{}),
    depth: FboAttachment = .{},
    stencil: FboAttachment = .{},
    draw_buffers_count: usize = 1,
    draw_buffers: [MAX_COLOR_ATTACHMENTS]GLenum = .{ 0x8CE0, 0, 0, 0, 0, 0, 0, 0 },
};

var g_fbos: [MAX_FBOS]FboObj = @splat(.{});
var g_next_fbo_id: GLuint = 1;

fn findFbo(id: GLuint) ?*FboObj {
    if (id == 0) return null;
    for (&g_fbos) |*f| {
        if (f.used and f.id == id) return f;
    }
    return null;
}

const MAX_RBOS = 32;
const RboObj = struct {
    used: bool = false,
    id: GLuint = 0,
    internal_format: GLenum = 0x1908,
    width: GLsizei = 0,
    height: GLsizei = 0,
    samples: GLsizei = 0,
};

var g_rbos: [MAX_RBOS]RboObj = @splat(.{});
var g_next_rbo_id: GLuint = 1;

fn findRbo(id: GLuint) ?*RboObj {
    if (id == 0) return null;
    for (&g_rbos) |*r| {
        if (r.used and r.id == id) return r;
    }
    return null;
}

// Display lists
const MAX_DISPLAY_LISTS = 256;
const DisplayListObj = struct {
    used: bool = false,
    compiled: bool = false,
    vertex_count: u32 = 0,
    call_count: u32 = 0,
};

var g_display_lists: [MAX_DISPLAY_LISTS]DisplayListObj = @splat(.{});

// Samplers, Queries, Syncs, Transform Feedbacks, Program Pipelines
const MAX_SAMPLERS = 64;
const SamplerObj = struct {
    used: bool = false,
    id: GLuint = 0,
    min_filter: GLint = GL_NEAREST,
    mag_filter: GLint = GL_LINEAR,
    wrap_s: GLint = GL_REPEAT,
    wrap_t: GLint = GL_REPEAT,
    wrap_r: GLint = GL_REPEAT,
};
var g_samplers: [MAX_SAMPLERS]SamplerObj = @splat(.{});
var g_next_sampler_id: GLuint = 1;

const MAX_QUERIES = 64;
const QueryObj = struct {
    used: bool = false,
    id: GLuint = 0,
    target: GLenum = 0,
    active: bool = false,
    result: u64 = 1,
};
var g_queries: [MAX_QUERIES]QueryObj = @splat(.{});
var g_next_query_id: GLuint = 1;

const MAX_SYNCS = 64;
const SyncObj = struct {
    used: bool = false,
    signaled: bool = true,
};
var g_syncs: [MAX_SYNCS]SyncObj = @splat(.{});

var g_next_xfb_id: GLuint = 1;
var g_next_pipeline_id: GLuint = 1;

// ============================================================================
// Per-Context OpenGL State Machine
// ============================================================================

const MODELVIEW_STACK_MAX = 32;
const PROJECTION_STACK_MAX = 8;
const TEXTURE_STACK_MAX = 8;
const COLOR_STACK_MAX = 4;
const MAX_TEX_UNITS = 16;

const LightState = struct {
    enabled: bool = false,
    ambient: [4]f32 = .{ 0, 0, 0, 1 },
    diffuse: [4]f32 = .{ 1, 1, 1, 1 },
    specular: [4]f32 = .{ 1, 1, 1, 1 },
    position: [4]f32 = .{ 0, 0, 1, 0 },
    spot_direction: [3]f32 = .{ 0, 0, -1 },
    spot_exponent: f32 = 0,
    spot_cutoff: f32 = 180,
    const_atten: f32 = 1,
    linear_atten: f32 = 0,
    quad_atten: f32 = 0,
};

const MaterialState = struct {
    ambient: [4]f32 = .{ 0.2, 0.2, 0.2, 1.0 },
    diffuse: [4]f32 = .{ 0.8, 0.8, 0.8, 1.0 },
    specular: [4]f32 = .{ 0, 0, 0, 1 },
    emission: [4]f32 = .{ 0, 0, 0, 1 },
    shininess: f32 = 0,
};

const GlState = struct {
    err: GLenum = GL_NO_ERROR,

    // Matrix stacks
    matrix_mode: GLenum = GL_MODELVIEW,
    mv_stack: [MODELVIEW_STACK_MAX]Mat4 = @splat(mat4Identity()),
    mv_top: usize = 0,
    proj_stack: [PROJECTION_STACK_MAX]Mat4 = @splat(mat4Identity()),
    proj_top: usize = 0,
    tex_stack: [TEXTURE_STACK_MAX]Mat4 = @splat(mat4Identity()),
    tex_top: usize = 0,
    color_stack: [COLOR_STACK_MAX]Mat4 = @splat(mat4Identity()),
    color_top: usize = 0,

    // Viewport / Scissor / Depth / Clear
    viewport: [4]GLint = .{ 0, 0, 800, 600 },
    scissor: [4]GLint = .{ 0, 0, 800, 600 },
    depth_range: [2]GLdouble = .{ 0.0, 1.0 },
    clear_color: [4]GLclampf = .{ 0, 0, 0, 0 },
    clear_depth: GLclampd = 1.0,
    clear_stencil: GLint = 0,
    clear_count: u32 = 0,

    // Capabilities bitset
    depth_test: bool = false,
    blend: bool = false,
    cull_face: bool = false,
    scissor_test: bool = false,
    stencil_test: bool = false,
    lighting: bool = false,
    color_material: bool = false,
    fog: bool = false,
    normalize: bool = false,
    alpha_test: bool = false,
    dither: bool = true,
    line_smooth: bool = false,
    point_smooth: bool = false,
    texture_1d: bool = false,
    texture_2d: bool = false,
    polygon_offset_fill: bool = false,
    multisample: bool = true,
    sample_alpha_to_coverage: bool = false,
    program_point_size: bool = false,
    framebuffer_srgb: bool = false,
    primitive_restart: bool = false,
    debug_output: bool = false,

    // Raster / Blend / Depth / Stencil / Face state
    blend_src_rgb: GLenum = GL_ONE,
    blend_dst_rgb: GLenum = GL_ZERO,
    blend_src_alpha: GLenum = GL_ONE,
    blend_dst_alpha: GLenum = GL_ZERO,
    blend_eq_rgb: GLenum = GL_FUNC_ADD,
    blend_eq_alpha: GLenum = GL_FUNC_ADD,
    blend_color: [4]f32 = .{ 0, 0, 0, 0 },
    depth_func: GLenum = GL_LESS,
    depth_mask: GLboolean = GL_TRUE,
    cull_face_mode: GLenum = GL_BACK,
    front_face: GLenum = GL_CCW,
    polygon_mode_front: GLenum = GL_FILL,
    polygon_mode_back: GLenum = GL_FILL,
    color_mask: [4]GLboolean = .{ GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE },
    line_width: GLfloat = 1.0,
    point_size: GLfloat = 1.0,
    shade_model: GLenum = GL_SMOOTH,
    stencil_func: GLenum = GL_ALWAYS,
    stencil_ref: GLint = 0,
    stencil_mask: GLuint = 0xFFFFFFFF,
    unpack_alignment: GLint = 4,
    pack_alignment: GLint = 4,
    polygon_offset_factor: GLfloat = 0,
    polygon_offset_units: GLfloat = 0,

    // Immediate mode
    in_begin: bool = false,
    begin_mode: GLenum = 0,
    imm_vertex_count: u32 = 0,
    current_color: [4]f32 = .{ 1, 1, 1, 1 },
    current_normal: [3]f32 = .{ 0, 0, 1 },
    current_texcoord: [4]f32 = .{ 0, 0, 0, 1 },

    // Client vertex arrays
    vertex_array_enabled: bool = false,
    normal_array_enabled: bool = false,
    color_array_enabled: bool = false,
    texcoord_array_enabled: bool = false,
    vertex_ptr: usize = 0,
    color_ptr: usize = 0,
    normal_ptr: usize = 0,
    texcoord_ptr: usize = 0,
    draw_calls: u32 = 0,

    // Bindings
    active_texture_unit: usize = 0,
    bound_tex_1d: [MAX_TEX_UNITS]GLuint = @splat(0),
    bound_tex_2d: [MAX_TEX_UNITS]GLuint = @splat(0),
    bound_tex_3d: [MAX_TEX_UNITS]GLuint = @splat(0),
    bound_tex_cube: [MAX_TEX_UNITS]GLuint = @splat(0),
    bound_samplers: [MAX_TEX_UNITS]GLuint = @splat(0),
    bound_array_buffer: GLuint = 0,
    bound_element_buffer: GLuint = 0,
    bound_uniform_buffer: GLuint = 0,
    bound_ssbo: GLuint = 0,
    bound_copy_read_buffer: GLuint = 0,
    bound_copy_write_buffer: GLuint = 0,
    bound_pixel_pack_buffer: GLuint = 0,
    bound_pixel_unpack_buffer: GLuint = 0,
    bound_vao: GLuint = 0,
    current_program: GLuint = 0,
    bound_draw_fbo: GLuint = 0,
    bound_read_fbo: GLuint = 0,
    bound_rbo: GLuint = 0,
    list_base: GLuint = 0,
    compiling_list: GLuint = 0,
    tex_env_mode: GLint = 0x2100, // GL_MODULATE

    // Lighting / Materials
    lights: [8]LightState = @splat(.{}),
    front_material: MaterialState = .{},
    back_material: MaterialState = .{},

    // Context version / profile metadata
    major_version: GLint = 4,
    minor_version: GLint = 6,
    context_flags: GLint = 0,
    profile_mask: GLint = 1, // GL_CONTEXT_CORE_PROFILE_BIT

    fn setError(self: *GlState, code: GLenum) void {
        if (self.err == GL_NO_ERROR) {
            self.err = code;
        }
    }

    fn currentMatrixPtr(self: *GlState) *Mat4 {
        return switch (self.matrix_mode) {
            GL_PROJECTION => &self.proj_stack[self.proj_top],
            GL_TEXTURE => &self.tex_stack[self.tex_top],
            GL_COLOR => &self.color_stack[self.color_top],
            else => &self.mv_stack[self.mv_top],
        };
    }

    fn boundBufferForTarget(self: *GlState, target: GLenum) ?*GLuint {
        return switch (target) {
            GL_ARRAY_BUFFER => &self.bound_array_buffer,
            GL_ELEMENT_ARRAY_BUFFER => blk: {
                if (findVao(self.bound_vao)) |vao| break :blk &vao.element_array_buffer;
                break :blk &self.bound_element_buffer;
            },
            GL_UNIFORM_BUFFER => &self.bound_uniform_buffer,
            GL_SHADER_STORAGE_BUFFER => &self.bound_ssbo,
            GL_COPY_READ_BUFFER => &self.bound_copy_read_buffer,
            GL_COPY_WRITE_BUFFER => &self.bound_copy_write_buffer,
            GL_PIXEL_PACK_BUFFER => &self.bound_pixel_pack_buffer,
            GL_PIXEL_UNPACK_BUFFER => &self.bound_pixel_unpack_buffer,
            GL_DRAW_INDIRECT_BUFFER, GL_DISPATCH_INDIRECT_BUFFER, GL_TRANSFORM_FEEDBACK_BUFFER, GL_ATOMIC_COUNTER_BUFFER, GL_TEXTURE_BUFFER => &self.bound_array_buffer,
            else => null,
        };
    }
};

// WGL Context Registry & DC Pixel Format Registry
const MAX_CONTEXTS = 16;
const WglContext = struct {
    used: bool = false,
    handle: usize = 0,
    hdc: usize = 0,
    layer_plane: i32 = 0,
    share_group: u32 = 0,
    swap_interval: i32 = 1,
    swap_count: u32 = 0,
    state: GlState = .{},
};

const MAX_DCS = 32;
const DcPixelFormat = struct {
    used: bool = false,
    hdc: usize = 0,
    format_index: i32 = 1,
};

var g_contexts: [MAX_CONTEXTS]WglContext = @splat(.{});
var g_default_state: GlState = .{};
var g_current_ctx: usize = 0;
var g_current_dc: usize = 0;
var g_current_read_dc: usize = 0;
var g_next_ctx_handle: usize = 0x6101;
var g_next_share_group: u32 = 1;
var g_dc_formats: [MAX_DCS]DcPixelFormat = @splat(.{});
var g_global_swap_interval: i32 = 1;

fn findContext(handle: usize) ?*WglContext {
    if (handle == 0) return null;
    for (&g_contexts) |*c| {
        if (c.used and c.handle == handle) return c;
    }
    return null;
}

fn activeState() *GlState {
    if (findContext(g_current_ctx)) |c| return &c.state;
    return &g_default_state;
}

fn copyInfoLog(dst: []u8, msg: []const u8) usize {
    const n: usize = @min(msg.len, dst.len - 1);
    @memcpy(dst[0..n], msg[0..n]);
    dst[n] = 0;
    return n;
}

// ============================================================================
// DllMain
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// WGL Exports
// ============================================================================

pub export fn wglCreateContext(hdc: usize) callconv(win_cc) usize {
    return wglCreateLayerContext(hdc, 0);
}

pub export fn wglCreateLayerContext(hdc: usize, layer_plane: i32) callconv(win_cc) usize {
    if (hdc == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_contexts) |*c| {
        if (!c.used) {
            const handle = g_next_ctx_handle;
            g_next_ctx_handle += 1;
            const sg = g_next_share_group;
            g_next_share_group += 1;
            c.* = .{
                .used = true,
                .handle = handle,
                .hdc = hdc,
                .layer_plane = layer_plane,
                .share_group = sg,
                .swap_interval = g_global_swap_interval,
                .state = .{},
            };
            return handle;
        }
    }
    return 0;
}

pub export fn wglDeleteContext(ctx: usize) callconv(win_cc) i32 {
    if (ctx == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    if (findContext(ctx)) |c| {
        if (g_current_ctx == ctx) {
            g_current_ctx = 0;
            g_current_dc = 0;
            g_current_read_dc = 0;
        }
        c.used = false;
        c.handle = 0;
        return 1;
    }
    return 0;
}

pub export fn wglMakeCurrent(hdc: usize, hglrc: usize) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    if (hglrc == 0) {
        g_current_ctx = 0;
        g_current_dc = 0;
        g_current_read_dc = 0;
        return 1;
    }
    if (findContext(hglrc)) |c| {
        c.hdc = hdc;
        g_current_ctx = hglrc;
        g_current_dc = hdc;
        g_current_read_dc = hdc;
        return 1;
    }
    return 0;
}

pub export fn wglGetCurrentContext() callconv(win_cc) usize {
    g_lock.lock();
    defer g_lock.unlock();
    return g_current_ctx;
}

pub export fn wglGetCurrentDC() callconv(win_cc) usize {
    g_lock.lock();
    defer g_lock.unlock();
    return g_current_dc;
}

pub export fn wglShareLists(hglrc1: usize, hglrc2: usize) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const c1 = findContext(hglrc1) orelse return 0;
    const c2 = findContext(hglrc2) orelse return 0;
    c2.share_group = c1.share_group;
    return 1;
}

pub export fn wglCopyContext(src_h: usize, dst_h: usize, mask: u32) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const src = findContext(src_h) orelse return 0;
    const dst = findContext(dst_h) orelse return 0;
    if (mask == 0xFFFFFFFF) {
        dst.state = src.state;
    } else {
        // Copy requested subset (viewport, enable, color, depth, transform)
        if ((mask & 0x00000800) != 0) dst.state.viewport = src.state.viewport;
        if ((mask & 0x00001000) != 0) {
            dst.state.matrix_mode = src.state.matrix_mode;
            dst.state.mv_stack = src.state.mv_stack;
            dst.state.mv_top = src.state.mv_top;
            dst.state.proj_stack = src.state.proj_stack;
            dst.state.proj_top = src.state.proj_top;
        }
        if ((mask & 0x00004000) != 0) {
            dst.state.clear_color = src.state.clear_color;
            dst.state.blend = src.state.blend;
            dst.state.blend_src_rgb = src.state.blend_src_rgb;
            dst.state.blend_dst_rgb = src.state.blend_dst_rgb;
        }
        if ((mask & 0x00000100) != 0) {
            dst.state.depth_test = src.state.depth_test;
            dst.state.depth_func = src.state.depth_func;
            dst.state.depth_mask = src.state.depth_mask;
            dst.state.clear_depth = src.state.clear_depth;
        }
    }
    return 1;
}

pub export fn wglSwapBuffers(hdc: usize) callconv(win_cc) i32 {
    if (hdc == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    if (findContext(g_current_ctx)) |c| {
        c.swap_count +%= 1;
    }
    return 1;
}

pub export fn wglSwapLayerBuffers(hdc: usize, planes: u32) callconv(win_cc) i32 {
    _ = planes;
    return wglSwapBuffers(hdc);
}

pub export fn wglChoosePixelFormat(hdc: usize, ppfd: ?*const PixelFormatDescriptor) callconv(win_cc) i32 {
    if (hdc == 0) return 0;
    const pfd = ppfd orelse return 1;
    const want_double = (pfd.dwFlags & PFD_DOUBLEBUFFER) != 0;
    if (!want_double) return 3;
    if (pfd.cStencilBits == 0 and pfd.cColorBits == 32) return 2;
    if (pfd.cColorBits == 24) return 4;
    return 1;
}

pub export fn wglDescribePixelFormat(hdc: usize, ipfd: i32, nbytes: u32, ppfd: ?*PixelFormatDescriptor) callconv(win_cc) i32 {
    _ = hdc;
    const max_fmt: i32 = @intCast(STANDARD_PFDS.len);
    if (ppfd) |out| {
        if (nbytes < @sizeOf(PixelFormatDescriptor)) return 0;
        if (ipfd < 1 or ipfd > max_fmt) return 0;
        out.* = STANDARD_PFDS[@intCast(ipfd - 1)];
    }
    return max_fmt;
}

pub export fn wglGetPixelFormat(hdc: usize) callconv(win_cc) i32 {
    if (hdc == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_dc_formats) |*entry| {
        if (entry.used and entry.hdc == hdc) return entry.format_index;
    }
    return 0;
}

pub export fn wglSetPixelFormat(hdc: usize, ipfd: i32, ppfd: ?*const PixelFormatDescriptor) callconv(win_cc) i32 {
    _ = ppfd;
    if (hdc == 0 or ipfd < 1 or ipfd > @as(i32, @intCast(STANDARD_PFDS.len))) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_dc_formats) |*entry| {
        if (entry.used and entry.hdc == hdc) {
            entry.format_index = ipfd;
            return 1;
        }
    }
    for (&g_dc_formats) |*entry| {
        if (!entry.used) {
            entry.* = .{ .used = true, .hdc = hdc, .format_index = ipfd };
            return 1;
        }
    }
    return 0;
}

pub export fn wglUseFontBitmapsA(hdc: usize, first: u32, count: u32, list_base: u32) callconv(win_cc) i32 {
    _ = first;
    if (hdc == 0) return 0;
    g_lock.lock();
    defer g_lock.unlock();
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const idx = list_base + i;
        if (idx > 0 and idx < MAX_DISPLAY_LISTS) {
            g_display_lists[idx] = .{ .used = true, .compiled = true };
        }
    }
    return 1;
}

pub export fn wglUseFontBitmapsW(hdc: usize, first: u32, count: u32, list_base: u32) callconv(win_cc) i32 {
    return wglUseFontBitmapsA(hdc, first, count, list_base);
}

pub export fn wglUseFontOutlinesA(
    hdc: usize,
    first: u32,
    count: u32,
    list_base: u32,
    deviation: f32,
    extrusion: f32,
    format: i32,
    lpgmf: ?*anyopaque,
) callconv(win_cc) i32 {
    _ = deviation;
    _ = extrusion;
    _ = format;
    _ = lpgmf;
    return wglUseFontBitmapsA(hdc, first, count, list_base);
}

pub export fn wglUseFontOutlinesW(
    hdc: usize,
    first: u32,
    count: u32,
    list_base: u32,
    deviation: f32,
    extrusion: f32,
    format: i32,
    lpgmf: ?*anyopaque,
) callconv(win_cc) i32 {
    return wglUseFontOutlinesA(hdc, first, count, list_base, deviation, extrusion, format, lpgmf);
}

// ============================================================================
// OpenGL 1.1 Direct PE Exports — Matrix Stacks
// ============================================================================

pub export fn glMatrixMode(mode: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    switch (mode) {
        GL_MODELVIEW, GL_PROJECTION, GL_TEXTURE, GL_COLOR => st.matrix_mode = mode,
        else => st.setError(GL_INVALID_ENUM),
    }
}

pub export fn glLoadIdentity() callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    st.currentMatrixPtr().* = mat4Identity();
}

pub export fn glLoadMatrixf(m: ?[*]const GLfloat) callconv(win_cc) void {
    const ptr = m orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    const dst = st.currentMatrixPtr();
    for (0..16) |i| dst[i] = @floatCast(ptr[i]);
}

pub export fn glLoadMatrixd(m: ?[*]const GLdouble) callconv(win_cc) void {
    const ptr = m orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    const dst = st.currentMatrixPtr();
    for (0..16) |i| dst[i] = ptr[i];
}

pub export fn glMultMatrixf(m: ?[*]const GLfloat) callconv(win_cc) void {
    const ptr = m orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    var rhs: Mat4 = undefined;
    for (0..16) |i| rhs[i] = @floatCast(ptr[i]);
    const dst = st.currentMatrixPtr();
    dst.* = mat4Mul(dst.*, rhs);
}

pub export fn glMultMatrixd(m: ?[*]const GLdouble) callconv(win_cc) void {
    const ptr = m orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    var rhs: Mat4 = undefined;
    for (0..16) |i| rhs[i] = ptr[i];
    const dst = st.currentMatrixPtr();
    dst.* = mat4Mul(dst.*, rhs);
}

pub export fn glPushMatrix() callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    switch (st.matrix_mode) {
        GL_MODELVIEW => {
            if (st.mv_top + 1 >= MODELVIEW_STACK_MAX) {
                st.setError(GL_STACK_OVERFLOW);
                return;
            }
            st.mv_stack[st.mv_top + 1] = st.mv_stack[st.mv_top];
            st.mv_top += 1;
        },
        GL_PROJECTION => {
            if (st.proj_top + 1 >= PROJECTION_STACK_MAX) {
                st.setError(GL_STACK_OVERFLOW);
                return;
            }
            st.proj_stack[st.proj_top + 1] = st.proj_stack[st.proj_top];
            st.proj_top += 1;
        },
        GL_TEXTURE => {
            if (st.tex_top + 1 >= TEXTURE_STACK_MAX) {
                st.setError(GL_STACK_OVERFLOW);
                return;
            }
            st.tex_stack[st.tex_top + 1] = st.tex_stack[st.tex_top];
            st.tex_top += 1;
        },
        GL_COLOR => {
            if (st.color_top + 1 >= COLOR_STACK_MAX) {
                st.setError(GL_STACK_OVERFLOW);
                return;
            }
            st.color_stack[st.color_top + 1] = st.color_stack[st.color_top];
            st.color_top += 1;
        },
        else => st.setError(GL_INVALID_ENUM),
    }
}

pub export fn glPopMatrix() callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    switch (st.matrix_mode) {
        GL_MODELVIEW => {
            if (st.mv_top == 0) {
                st.setError(GL_STACK_UNDERFLOW);
                return;
            }
            st.mv_top -= 1;
        },
        GL_PROJECTION => {
            if (st.proj_top == 0) {
                st.setError(GL_STACK_UNDERFLOW);
                return;
            }
            st.proj_top -= 1;
        },
        GL_TEXTURE => {
            if (st.tex_top == 0) {
                st.setError(GL_STACK_UNDERFLOW);
                return;
            }
            st.tex_top -= 1;
        },
        GL_COLOR => {
            if (st.color_top == 0) {
                st.setError(GL_STACK_UNDERFLOW);
                return;
            }
            st.color_top -= 1;
        },
        else => st.setError(GL_INVALID_ENUM),
    }
}

pub export fn glOrtho(left: GLdouble, right: GLdouble, bottom: GLdouble, top: GLdouble, near_val: GLdouble, far_val: GLdouble) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    if (left == right or bottom == top or near_val == far_val) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const dst = st.currentMatrixPtr();
    dst.* = mat4Mul(dst.*, mat4Ortho(left, right, bottom, top, near_val, far_val));
}

pub export fn glFrustum(left: GLdouble, right: GLdouble, bottom: GLdouble, top: GLdouble, near_val: GLdouble, far_val: GLdouble) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    if (near_val <= 0.0 or far_val <= 0.0 or left == right or bottom == top or near_val == far_val) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const dst = st.currentMatrixPtr();
    dst.* = mat4Mul(dst.*, mat4Frustum(left, right, bottom, top, near_val, far_val));
}

pub export fn glTranslated(x: GLdouble, y: GLdouble, z: GLdouble) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    const dst = st.currentMatrixPtr();
    dst.* = mat4Mul(dst.*, mat4Translate(x, y, z));
}

pub export fn glTranslatef(x: GLfloat, y: GLfloat, z: GLfloat) callconv(win_cc) void {
    glTranslated(@floatCast(x), @floatCast(y), @floatCast(z));
}

pub export fn glRotated(angle: GLdouble, x: GLdouble, y: GLdouble, z: GLdouble) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    const dst = st.currentMatrixPtr();
    dst.* = mat4Mul(dst.*, mat4Rotate(angle, x, y, z));
}

pub export fn glRotatef(angle: GLfloat, x: GLfloat, y: GLfloat, z: GLfloat) callconv(win_cc) void {
    glRotated(@floatCast(angle), @floatCast(x), @floatCast(y), @floatCast(z));
}

pub export fn glScaled(x: GLdouble, y: GLdouble, z: GLdouble) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    const dst = st.currentMatrixPtr();
    dst.* = mat4Mul(dst.*, mat4Scale(x, y, z));
}

pub export fn glScalef(x: GLfloat, y: GLfloat, z: GLfloat) callconv(win_cc) void {
    glScaled(@floatCast(x), @floatCast(y), @floatCast(z));
}

// ============================================================================
// OpenGL 1.1 Direct PE Exports — State Machine & Queries
// ============================================================================

fn capSlot(st: *GlState, cap: GLenum) ?*bool {
    if (cap >= GL_LIGHT0 and cap <= GL_LIGHT7) {
        return &st.lights[cap - GL_LIGHT0].enabled;
    }
    return switch (cap) {
        GL_DEPTH_TEST => &st.depth_test,
        GL_BLEND => &st.blend,
        GL_CULL_FACE => &st.cull_face,
        GL_SCISSOR_TEST => &st.scissor_test,
        GL_STENCIL_TEST => &st.stencil_test,
        GL_LIGHTING => &st.lighting,
        GL_COLOR_MATERIAL => &st.color_material,
        GL_FOG => &st.fog,
        GL_NORMALIZE => &st.normalize,
        GL_ALPHA_TEST => &st.alpha_test,
        GL_DITHER => &st.dither,
        GL_LINE_SMOOTH => &st.line_smooth,
        GL_POINT_SMOOTH => &st.point_smooth,
        GL_TEXTURE_1D => &st.texture_1d,
        GL_TEXTURE_2D => &st.texture_2d,
        GL_POLYGON_OFFSET_FILL => &st.polygon_offset_fill,
        GL_MULTISAMPLE => &st.multisample,
        GL_SAMPLE_ALPHA_TO_COVERAGE => &st.sample_alpha_to_coverage,
        GL_PROGRAM_POINT_SIZE => &st.program_point_size,
        GL_FRAMEBUFFER_SRGB => &st.framebuffer_srgb,
        GL_PRIMITIVE_RESTART => &st.primitive_restart,
        GL_DEBUG_OUTPUT => &st.debug_output,
        else => null,
    };
}

pub export fn glEnable(cap: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    if (capSlot(st, cap)) |slot| {
        slot.* = true;
    } else {
        st.setError(GL_INVALID_ENUM);
    }
}

pub export fn glDisable(cap: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    if (capSlot(st, cap)) |slot| {
        slot.* = false;
    } else {
        st.setError(GL_INVALID_ENUM);
    }
}

pub export fn glIsEnabled(cap: GLenum) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (capSlot(st, cap)) |slot| {
        return if (slot.*) GL_TRUE else GL_FALSE;
    }
    st.setError(GL_INVALID_ENUM);
    return GL_FALSE;
}

pub export fn glGetError() callconv(win_cc) GLenum {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const e = st.err;
    st.err = GL_NO_ERROR;
    return e;
}

pub export fn glGetString(name: u32) callconv(win_cc) [*:0]const u8 {
    return switch (name) {
        GL_VENDOR => "Vodka OpenGL",
        GL_RENDERER => "Vodka Vulkan/GL Bridge",
        GL_VERSION => "4.6 (Core Profile) Vodka",
        GL_SHADING_LANGUAGE_VERSION => "4.60 Vodka",
        GL_EXTENSIONS => EXTENSIONS_COMBINED,
        else => blk: {
            g_lock.lock();
            activeState().setError(GL_INVALID_ENUM);
            g_lock.unlock();
            break :blk "";
        },
    };
}

fn queryDoubleValues(st: *GlState, pname: GLenum, out: *[16]f64) usize {
    if (capSlot(st, pname)) |slot| {
        out[0] = if (slot.*) 1.0 else 0.0;
        return 1;
    }
    switch (pname) {
        GL_MODELVIEW_MATRIX => {
            out.* = st.mv_stack[st.mv_top];
            return 16;
        },
        GL_PROJECTION_MATRIX => {
            out.* = st.proj_stack[st.proj_top];
            return 16;
        },
        GL_TEXTURE_MATRIX => {
            out.* = st.tex_stack[st.tex_top];
            return 16;
        },
        GL_VIEWPORT => {
            for (0..4) |i| out[i] = @floatFromInt(st.viewport[i]);
            return 4;
        },
        GL_SCISSOR_BOX => {
            for (0..4) |i| out[i] = @floatFromInt(st.scissor[i]);
            return 4;
        },
        GL_COLOR_CLEAR_VALUE => {
            for (0..4) |i| out[i] = @floatCast(st.clear_color[i]);
            return 4;
        },
        GL_COLOR_WRITEMASK => {
            for (0..4) |i| out[i] = if (st.color_mask[i] != 0) 1.0 else 0.0;
            return 4;
        },
        GL_CURRENT_COLOR => {
            for (0..4) |i| out[i] = @floatCast(st.current_color[i]);
            return 4;
        },
        GL_CURRENT_NORMAL => {
            for (0..3) |i| out[i] = @floatCast(st.current_normal[i]);
            return 3;
        },
        GL_DEPTH_RANGE => {
            out[0] = st.depth_range[0];
            out[1] = st.depth_range[1];
            return 2;
        },
        GL_POLYGON_MODE => {
            out[0] = @floatFromInt(st.polygon_mode_front);
            out[1] = @floatFromInt(st.polygon_mode_back);
            return 2;
        },
        GL_MAX_VIEWPORT_DIMS => {
            out[0] = 16384.0;
            out[1] = 16384.0;
            return 2;
        },
        GL_DEPTH_CLEAR_VALUE => {
            out[0] = st.clear_depth;
            return 1;
        },
        GL_STENCIL_CLEAR_VALUE => {
            out[0] = @floatFromInt(st.clear_stencil);
            return 1;
        },
        GL_DEPTH_WRITEMASK => {
            out[0] = if (st.depth_mask != 0) 1.0 else 0.0;
            return 1;
        },
        GL_DEPTH_FUNC => {
            out[0] = @floatFromInt(st.depth_func);
            return 1;
        },
        GL_BLEND_SRC, GL_BLEND_SRC_RGB => {
            out[0] = @floatFromInt(st.blend_src_rgb);
            return 1;
        },
        GL_BLEND_DST, GL_BLEND_DST_RGB => {
            out[0] = @floatFromInt(st.blend_dst_rgb);
            return 1;
        },
        GL_BLEND_SRC_ALPHA => {
            out[0] = @floatFromInt(st.blend_src_alpha);
            return 1;
        },
        GL_BLEND_DST_ALPHA => {
            out[0] = @floatFromInt(st.blend_dst_alpha);
            return 1;
        },
        GL_CULL_FACE_MODE => {
            out[0] = @floatFromInt(st.cull_face_mode);
            return 1;
        },
        GL_FRONT_FACE => {
            out[0] = @floatFromInt(st.front_face);
            return 1;
        },
        GL_LINE_WIDTH => {
            out[0] = @floatCast(st.line_width);
            return 1;
        },
        GL_POINT_SIZE => {
            out[0] = @floatCast(st.point_size);
            return 1;
        },
        GL_SHADE_MODEL => {
            out[0] = @floatFromInt(st.shade_model);
            return 1;
        },
        GL_UNPACK_ALIGNMENT => {
            out[0] = @floatFromInt(st.unpack_alignment);
            return 1;
        },
        GL_PACK_ALIGNMENT => {
            out[0] = @floatFromInt(st.pack_alignment);
            return 1;
        },
        GL_MATRIX_MODE => {
            out[0] = @floatFromInt(st.matrix_mode);
            return 1;
        },
        GL_MODELVIEW_STACK_DEPTH => {
            out[0] = @floatFromInt(st.mv_top + 1);
            return 1;
        },
        GL_PROJECTION_STACK_DEPTH => {
            out[0] = @floatFromInt(st.proj_top + 1);
            return 1;
        },
        GL_TEXTURE_STACK_DEPTH => {
            out[0] = @floatFromInt(st.tex_top + 1);
            return 1;
        },
        GL_MAX_MODELVIEW_STACK_DEPTH => {
            out[0] = MODELVIEW_STACK_MAX;
            return 1;
        },
        GL_MAX_PROJECTION_STACK_DEPTH => {
            out[0] = PROJECTION_STACK_MAX;
            return 1;
        },
        GL_MAX_TEXTURE_STACK_DEPTH => {
            out[0] = TEXTURE_STACK_MAX;
            return 1;
        },
        GL_MAX_TEXTURE_SIZE, GL_MAX_CUBE_MAP_TEXTURE_SIZE => {
            out[0] = 16384.0;
            return 1;
        },
        GL_MAX_3D_TEXTURE_SIZE => {
            out[0] = 2048.0;
            return 1;
        },
        GL_MAX_VERTEX_ATTRIBS => {
            out[0] = MAX_VERTEX_ATTRIBS;
            return 1;
        },
        GL_MAX_TEXTURE_IMAGE_UNITS => {
            out[0] = MAX_TEX_UNITS;
            return 1;
        },
        GL_MAX_COMBINED_TEXTURE_IMAGE_UNITS => {
            out[0] = MAX_TEX_UNITS * 3;
            return 1;
        },
        GL_MAX_DRAW_BUFFERS, GL_MAX_COLOR_ATTACHMENTS => {
            out[0] = MAX_COLOR_ATTACHMENTS;
            return 1;
        },
        GL_MAX_SAMPLES => {
            out[0] = 8.0;
            return 1;
        },
        GL_MAX_UNIFORM_BUFFER_BINDINGS => {
            out[0] = 36.0;
            return 1;
        },
        GL_MAX_UNIFORM_BLOCK_SIZE => {
            out[0] = 65536.0;
            return 1;
        },
        GL_MAX_VERTEX_UNIFORM_COMPONENTS, GL_MAX_FRAGMENT_UNIFORM_COMPONENTS => {
            out[0] = 4096.0;
            return 1;
        },
        GL_MAX_ELEMENTS_VERTICES, GL_MAX_ELEMENTS_INDICES => {
            out[0] = 65536.0;
            return 1;
        },
        GL_MAJOR_VERSION => {
            out[0] = @floatFromInt(st.major_version);
            return 1;
        },
        GL_MINOR_VERSION => {
            out[0] = @floatFromInt(st.minor_version);
            return 1;
        },
        GL_NUM_EXTENSIONS => {
            out[0] = @floatFromInt(EXTENSIONS_LIST.len);
            return 1;
        },
        GL_CONTEXT_FLAGS => {
            out[0] = @floatFromInt(st.context_flags);
            return 1;
        },
        GL_CONTEXT_PROFILE_MASK => {
            out[0] = @floatFromInt(st.profile_mask);
            return 1;
        },
        GL_CURRENT_PROGRAM => {
            out[0] = @floatFromInt(st.current_program);
            return 1;
        },
        GL_VERTEX_ARRAY_BINDING => {
            out[0] = @floatFromInt(st.bound_vao);
            return 1;
        },
        GL_ARRAY_BUFFER_BINDING => {
            out[0] = @floatFromInt(st.bound_array_buffer);
            return 1;
        },
        GL_ELEMENT_ARRAY_BUFFER_BINDING => {
            const id = if (findVao(st.bound_vao)) |v| v.element_array_buffer else st.bound_element_buffer;
            out[0] = @floatFromInt(id);
            return 1;
        },
        GL_ACTIVE_TEXTURE => {
            out[0] = @floatFromInt(GL_TEXTURE0 + @as(GLenum, @intCast(st.active_texture_unit)));
            return 1;
        },
        GL_TEXTURE_BINDING_1D => {
            out[0] = @floatFromInt(st.bound_tex_1d[st.active_texture_unit]);
            return 1;
        },
        GL_TEXTURE_BINDING_2D => {
            out[0] = @floatFromInt(st.bound_tex_2d[st.active_texture_unit]);
            return 1;
        },
        GL_TEXTURE_BINDING_3D => {
            out[0] = @floatFromInt(st.bound_tex_3d[st.active_texture_unit]);
            return 1;
        },
        GL_FRAMEBUFFER_BINDING => {
            out[0] = @floatFromInt(st.bound_draw_fbo);
            return 1;
        },
        GL_READ_FRAMEBUFFER_BINDING => {
            out[0] = @floatFromInt(st.bound_read_fbo);
            return 1;
        },
        else => {
            st.setError(GL_INVALID_ENUM);
            return 0;
        },
    }
}

pub export fn glGetDoublev(pname: GLenum, data: ?[*]GLdouble) callconv(win_cc) void {
    const out = data orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    var vals: [16]f64 = @splat(0.0);
    const n = queryDoubleValues(activeState(), pname, &vals);
    for (0..n) |i| out[i] = vals[i];
}

pub export fn glGetFloatv(pname: GLenum, data: ?[*]GLfloat) callconv(win_cc) void {
    const out = data orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    var vals: [16]f64 = @splat(0.0);
    const n = queryDoubleValues(activeState(), pname, &vals);
    for (0..n) |i| out[i] = @floatCast(vals[i]);
}

pub export fn glGetIntegerv(pname: GLenum, data: ?[*]GLint) callconv(win_cc) void {
    const out = data orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    var vals: [16]f64 = @splat(0.0);
    const n = queryDoubleValues(activeState(), pname, &vals);
    for (0..n) |i| out[i] = @intFromFloat(vals[i]);
}

pub export fn glGetBooleanv(pname: GLenum, data: ?[*]GLboolean) callconv(win_cc) void {
    const out = data orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    var vals: [16]f64 = @splat(0.0);
    const n = queryDoubleValues(activeState(), pname, &vals);
    for (0..n) |i| out[i] = if (vals[i] != 0.0) GL_TRUE else GL_FALSE;
}

pub export fn glViewport(x: GLint, y: GLint, width: GLsizei, height: GLsizei) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (width < 0 or height < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.viewport = .{ x, y, width, height };
}

pub export fn glScissor(x: GLint, y: GLint, width: GLsizei, height: GLsizei) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (width < 0 or height < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.scissor = .{ x, y, width, height };
}

pub export fn glDepthRange(near_val: GLclampd, far_val: GLclampd) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    st.depth_range = .{ std.math.clamp(near_val, 0.0, 1.0), std.math.clamp(far_val, 0.0, 1.0) };
}

pub export fn glClearColor(r: GLclampf, g: GLclampf, b: GLclampf, a: GLclampf) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().clear_color = .{
        std.math.clamp(r, 0.0, 1.0),
        std.math.clamp(g, 0.0, 1.0),
        std.math.clamp(b, 0.0, 1.0),
        std.math.clamp(a, 0.0, 1.0),
    };
}

pub export fn glClearDepth(depth: GLclampd) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().clear_depth = std.math.clamp(depth, 0.0, 1.0);
}

pub export fn glClearStencil(s: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().clear_stencil = s;
}

pub export fn glClear(mask: GLbitfield) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const valid = GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT | 0x00000200;
    if ((mask & ~valid) != 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.clear_count +%= 1;
}

pub export fn glBlendFunc(sfactor: GLenum, dfactor: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    st.blend_src_rgb = sfactor;
    st.blend_dst_rgb = dfactor;
    st.blend_src_alpha = sfactor;
    st.blend_dst_alpha = dfactor;
}

pub export fn glDepthFunc(func: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (func < GL_NEVER or func > GL_ALWAYS) {
        st.setError(GL_INVALID_ENUM);
        return;
    }
    st.depth_func = func;
}

pub export fn glDepthMask(flag: GLboolean) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().depth_mask = if (flag != 0) GL_TRUE else GL_FALSE;
}

pub export fn glCullFace(mode: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    switch (mode) {
        GL_FRONT, GL_BACK, GL_FRONT_AND_BACK => st.cull_face_mode = mode,
        else => st.setError(GL_INVALID_ENUM),
    }
}

pub export fn glFrontFace(mode: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    switch (mode) {
        GL_CW, GL_CCW => st.front_face = mode,
        else => st.setError(GL_INVALID_ENUM),
    }
}

pub export fn glPolygonMode(face: GLenum, mode: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (mode != GL_POINT and mode != GL_LINE and mode != GL_FILL) {
        st.setError(GL_INVALID_ENUM);
        return;
    }
    switch (face) {
        GL_FRONT => st.polygon_mode_front = mode,
        GL_BACK => st.polygon_mode_back = mode,
        GL_FRONT_AND_BACK => {
            st.polygon_mode_front = mode;
            st.polygon_mode_back = mode;
        },
        else => st.setError(GL_INVALID_ENUM),
    }
}

pub export fn glColorMask(r: GLboolean, g: GLboolean, b: GLboolean, a: GLboolean) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().color_mask = .{
        if (r != 0) GL_TRUE else GL_FALSE,
        if (g != 0) GL_TRUE else GL_FALSE,
        if (b != 0) GL_TRUE else GL_FALSE,
        if (a != 0) GL_TRUE else GL_FALSE,
    };
}

pub export fn glLineWidth(width: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (width <= 0.0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.line_width = width;
}

pub export fn glPointSize(size: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (size <= 0.0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.point_size = size;
}

pub export fn glShadeModel(mode: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (mode != GL_FLAT and mode != GL_SMOOTH) {
        st.setError(GL_INVALID_ENUM);
        return;
    }
    st.shade_model = mode;
}

pub export fn glHint(target: GLenum, mode: GLenum) callconv(win_cc) void {
    _ = target;
    _ = mode;
}

pub export fn glFlush() callconv(win_cc) void {}
pub export fn glFinish() callconv(win_cc) void {}

pub export fn glPixelStorei(pname: GLenum, param: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (pname == GL_UNPACK_ALIGNMENT or pname == GL_PACK_ALIGNMENT) {
        if (param != 1 and param != 2 and param != 4 and param != 8) {
            st.setError(GL_INVALID_VALUE);
            return;
        }
        if (pname == GL_UNPACK_ALIGNMENT) st.unpack_alignment = param else st.pack_alignment = param;
    }
}

pub export fn glPixelStoref(pname: GLenum, param: GLfloat) callconv(win_cc) void {
    glPixelStorei(pname, @intFromFloat(param));
}

pub export fn glReadPixels(x: GLint, y: GLint, width: GLsizei, height: GLsizei, format: GLenum, typ: GLenum, pixels: ?*anyopaque) callconv(win_cc) void {
    _ = x;
    _ = y;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (width < 0 or height < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const out = pixels orelse return;
    if (width == 0 or height == 0) return;
    if (typ == 0x1401) { // GL_UNSIGNED_BYTE
        const comps: usize = switch (format) {
            0x1907, 0x80E0 => 3, // RGB / BGR
            0x1908, 0x80E1 => 4, // RGBA / BGRA
            0x1903, 0x1906, 0x1909 => 1, // RED / ALPHA / LUMINANCE
            else => 4,
        };
        const r: u8 = @intFromFloat(std.math.clamp(st.clear_color[0] * 255.0, 0.0, 255.0));
        const g: u8 = @intFromFloat(std.math.clamp(st.clear_color[1] * 255.0, 0.0, 255.0));
        const b: u8 = @intFromFloat(std.math.clamp(st.clear_color[2] * 255.0, 0.0, 255.0));
        const a: u8 = @intFromFloat(std.math.clamp(st.clear_color[3] * 255.0, 0.0, 255.0));
        const dst: [*]u8 = @ptrCast(out);
        const total: usize = @as(usize, @intCast(width)) * @as(usize, @intCast(height));
        for (0..total) |p| {
            const base = p * comps;
            if (comps >= 1) dst[base] = r;
            if (comps >= 2) dst[base + 1] = g;
            if (comps >= 3) dst[base + 2] = b;
            if (comps >= 4) dst[base + 3] = a;
        }
    }
}

pub export fn glStencilFunc(func: GLenum, ref: GLint, mask: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    st.stencil_func = func;
    st.stencil_ref = ref;
    st.stencil_mask = mask;
}

pub export fn glStencilOp(sfail: GLenum, dpfail: GLenum, dppass: GLenum) callconv(win_cc) void {
    _ = sfail;
    _ = dpfail;
    _ = dppass;
}

pub export fn glStencilMask(mask: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().stencil_mask = mask;
}

pub export fn glAlphaFunc(func: GLenum, ref: GLclampf) callconv(win_cc) void {
    _ = func;
    _ = ref;
}

pub export fn glPolygonOffset(factor: GLfloat, units: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    st.polygon_offset_factor = factor;
    st.polygon_offset_units = units;
}

pub export fn glDrawBuffer(mode: GLenum) callconv(win_cc) void {
    _ = mode;
}

pub export fn glReadBuffer(mode: GLenum) callconv(win_cc) void {
    _ = mode;
}

pub export fn glPushAttrib(mask: GLbitfield) callconv(win_cc) void {
    _ = mask;
}

pub export fn glPopAttrib() callconv(win_cc) void {}

// ============================================================================
// OpenGL 1.1 Direct PE Exports — Immediate Mode
// ============================================================================

pub export fn glBegin(mode: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    if (mode > GL_POLYGON) {
        st.setError(GL_INVALID_ENUM);
        return;
    }
    st.in_begin = true;
    st.begin_mode = mode;
    st.imm_vertex_count = 0;
}

pub export fn glEnd() callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (!st.in_begin) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    st.in_begin = false;
    st.draw_calls +%= 1;
}

fn recordImmVertex() void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.in_begin) {
        st.imm_vertex_count +%= 1;
        if (st.compiling_list > 0 and st.compiling_list < MAX_DISPLAY_LISTS) {
            g_display_lists[st.compiling_list].vertex_count +%= 1;
        }
    }
}

pub export fn glVertex2f(x: GLfloat, y: GLfloat) callconv(win_cc) void {
    _ = x;
    _ = y;
    recordImmVertex();
}
pub export fn glVertex3f(x: GLfloat, y: GLfloat, z: GLfloat) callconv(win_cc) void {
    _ = x;
    _ = y;
    _ = z;
    recordImmVertex();
}
pub export fn glVertex4f(x: GLfloat, y: GLfloat, z: GLfloat, w: GLfloat) callconv(win_cc) void {
    _ = x;
    _ = y;
    _ = z;
    _ = w;
    recordImmVertex();
}
pub export fn glVertex2d(x: GLdouble, y: GLdouble) callconv(win_cc) void {
    _ = x;
    _ = y;
    recordImmVertex();
}
pub export fn glVertex3d(x: GLdouble, y: GLdouble, z: GLdouble) callconv(win_cc) void {
    _ = x;
    _ = y;
    _ = z;
    recordImmVertex();
}
pub export fn glVertex2i(x: GLint, y: GLint) callconv(win_cc) void {
    _ = x;
    _ = y;
    recordImmVertex();
}
pub export fn glVertex3i(x: GLint, y: GLint, z: GLint) callconv(win_cc) void {
    _ = x;
    _ = y;
    _ = z;
    recordImmVertex();
}
pub export fn glVertex3fv(v: ?[*]const GLfloat) callconv(win_cc) void {
    _ = v;
    recordImmVertex();
}

pub export fn glColor3f(r: GLfloat, g: GLfloat, b: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().current_color = .{ r, g, b, 1.0 };
}
pub export fn glColor4f(r: GLfloat, g: GLfloat, b: GLfloat, a: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().current_color = .{ r, g, b, a };
}
pub export fn glColor3ub(r: GLubyte, g: GLubyte, b: GLubyte) callconv(win_cc) void {
    glColor4f(@as(f32, @floatFromInt(r)) / 255.0, @as(f32, @floatFromInt(g)) / 255.0, @as(f32, @floatFromInt(b)) / 255.0, 1.0);
}
pub export fn glColor4ub(r: GLubyte, g: GLubyte, b: GLubyte, a: GLubyte) callconv(win_cc) void {
    glColor4f(@as(f32, @floatFromInt(r)) / 255.0, @as(f32, @floatFromInt(g)) / 255.0, @as(f32, @floatFromInt(b)) / 255.0, @as(f32, @floatFromInt(a)) / 255.0);
}
pub export fn glColor3fv(v: ?[*]const GLfloat) callconv(win_cc) void {
    const p = v orelse return;
    glColor3f(p[0], p[1], p[2]);
}
pub export fn glColor4fv(v: ?[*]const GLfloat) callconv(win_cc) void {
    const p = v orelse return;
    glColor4f(p[0], p[1], p[2], p[3]);
}

pub export fn glNormal3f(nx: GLfloat, ny: GLfloat, nz: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().current_normal = .{ nx, ny, nz };
}
pub export fn glNormal3fv(v: ?[*]const GLfloat) callconv(win_cc) void {
    const p = v orelse return;
    glNormal3f(p[0], p[1], p[2]);
}

pub export fn glTexCoord2f(s: GLfloat, t: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().current_texcoord = .{ s, t, 0.0, 1.0 };
}
pub export fn glTexCoord2d(s: GLdouble, t: GLdouble) callconv(win_cc) void {
    glTexCoord2f(@floatCast(s), @floatCast(t));
}

// ============================================================================
// OpenGL 1.1 Direct PE Exports — Vertex Arrays & Drawing
// ============================================================================

pub export fn glEnableClientState(arr: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    switch (arr) {
        GL_VERTEX_ARRAY => st.vertex_array_enabled = true,
        GL_NORMAL_ARRAY => st.normal_array_enabled = true,
        GL_COLOR_ARRAY => st.color_array_enabled = true,
        GL_TEXTURE_COORD_ARRAY => st.texcoord_array_enabled = true,
        else => st.setError(GL_INVALID_ENUM),
    }
}

pub export fn glDisableClientState(arr: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    switch (arr) {
        GL_VERTEX_ARRAY => st.vertex_array_enabled = false,
        GL_NORMAL_ARRAY => st.normal_array_enabled = false,
        GL_COLOR_ARRAY => st.color_array_enabled = false,
        GL_TEXTURE_COORD_ARRAY => st.texcoord_array_enabled = false,
        else => st.setError(GL_INVALID_ENUM),
    }
}

pub export fn glVertexPointer(size: GLint, typ: GLenum, stride: GLsizei, ptr: ?*const anyopaque) callconv(win_cc) void {
    _ = typ;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (size < 2 or size > 4 or stride < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.vertex_ptr = @intFromPtr(ptr);
}

pub export fn glColorPointer(size: GLint, typ: GLenum, stride: GLsizei, ptr: ?*const anyopaque) callconv(win_cc) void {
    _ = typ;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if ((size != 3 and size != 4) or stride < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.color_ptr = @intFromPtr(ptr);
}

pub export fn glNormalPointer(typ: GLenum, stride: GLsizei, ptr: ?*const anyopaque) callconv(win_cc) void {
    _ = typ;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (stride < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.normal_ptr = @intFromPtr(ptr);
}

pub export fn glTexCoordPointer(size: GLint, typ: GLenum, stride: GLsizei, ptr: ?*const anyopaque) callconv(win_cc) void {
    _ = typ;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (size < 1 or size > 4 or stride < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.texcoord_ptr = @intFromPtr(ptr);
}

pub export fn glDrawArrays(mode: GLenum, first: GLint, count: GLsizei) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (mode > GL_PATCHES) {
        st.setError(GL_INVALID_ENUM);
        return;
    }
    if (first < 0 or count < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.draw_calls +%= 1;
}

pub export fn glDrawElements(mode: GLenum, count: GLsizei, typ: GLenum, indices: ?*const anyopaque) callconv(win_cc) void {
    _ = indices;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (mode > GL_PATCHES) {
        st.setError(GL_INVALID_ENUM);
        return;
    }
    if (count < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    if (typ != 0x1401 and typ != 0x1403 and typ != 0x1405) { // UBYTE, USHORT, UINT
        st.setError(GL_INVALID_ENUM);
        return;
    }
    st.draw_calls +%= 1;
}

// ============================================================================
// OpenGL 1.1 Direct PE Exports — Textures
// ============================================================================

pub export fn glGenTextures(n: GLsizei, textures: ?[*]GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (n < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const out = textures orelse return;
    const count: usize = @intCast(n);
    for (0..count) |i| {
        const id = g_next_texture_id;
        g_next_texture_id += 1;
        out[i] = id;
        _ = ensureTexture(id);
    }
}

pub export fn glDeleteTextures(n: GLsizei, textures: ?[*]const GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (n < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const ids = textures orelse return;
    const count: usize = @intCast(n);
    for (0..count) |i| {
        if (findTexture(ids[i])) |t| {
            t.used = false;
            t.id = 0;
        }
        for (0..MAX_TEX_UNITS) |u| {
            if (st.bound_tex_1d[u] == ids[i]) st.bound_tex_1d[u] = 0;
            if (st.bound_tex_2d[u] == ids[i]) st.bound_tex_2d[u] = 0;
            if (st.bound_tex_3d[u] == ids[i]) st.bound_tex_3d[u] = 0;
            if (st.bound_tex_cube[u] == ids[i]) st.bound_tex_cube[u] = 0;
        }
    }
}

pub export fn glBindTexture(target: GLenum, texture: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const u = st.active_texture_unit;
    switch (target) {
        GL_TEXTURE_1D => st.bound_tex_1d[u] = texture,
        GL_TEXTURE_2D, GL_TEXTURE_2D_MULTISAMPLE => st.bound_tex_2d[u] = texture,
        GL_TEXTURE_3D, GL_TEXTURE_2D_ARRAY => st.bound_tex_3d[u] = texture,
        GL_TEXTURE_CUBE_MAP => st.bound_tex_cube[u] = texture,
        else => {
            st.setError(GL_INVALID_ENUM);
            return;
        },
    }
    if (texture != 0) {
        if (ensureTexture(texture)) |t| {
            t.target = target;
        }
    }
}

pub export fn glIsTexture(texture: GLuint) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    return if (findTexture(texture) != null) GL_TRUE else GL_FALSE;
}

fn activeBoundTexture(st: *GlState, target: GLenum) ?*TextureObj {
    const u = st.active_texture_unit;
    const id = switch (target) {
        GL_TEXTURE_1D => st.bound_tex_1d[u],
        GL_TEXTURE_2D, GL_TEXTURE_2D_MULTISAMPLE => st.bound_tex_2d[u],
        GL_TEXTURE_3D, GL_TEXTURE_2D_ARRAY => st.bound_tex_3d[u],
        GL_TEXTURE_CUBE_MAP => st.bound_tex_cube[u],
        else => 0,
    };
    return findTexture(id);
}

pub export fn glTexImage2D(
    target: GLenum,
    level: GLint,
    internalformat: GLint,
    width: GLsizei,
    height: GLsizei,
    border: GLint,
    format: GLenum,
    typ: GLenum,
    pixels: ?*const anyopaque,
) callconv(win_cc) void {
    _ = format;
    _ = typ;
    _ = pixels;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (level < 0 or width < 0 or height < 0 or (border != 0 and border != 1)) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    if (activeBoundTexture(st, target)) |t| {
        if (level == 0) {
            t.width = width;
            t.height = height;
            t.internal_format = internalformat;
        }
        if (level + 1 > t.mip_levels) t.mip_levels = level + 1;
    }
}

pub export fn glTexSubImage2D(
    target: GLenum,
    level: GLint,
    xoffset: GLint,
    yoffset: GLint,
    width: GLsizei,
    height: GLsizei,
    format: GLenum,
    typ: GLenum,
    pixels: ?*const anyopaque,
) callconv(win_cc) void {
    _ = target;
    _ = format;
    _ = typ;
    _ = pixels;
    g_lock.lock();
    defer g_lock.unlock();
    if (level < 0 or xoffset < 0 or yoffset < 0 or width < 0 or height < 0) {
        activeState().setError(GL_INVALID_VALUE);
    }
}

pub export fn glTexParameteri(target: GLenum, pname: GLenum, param: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (activeBoundTexture(st, target)) |t| {
        switch (pname) {
            GL_TEXTURE_MIN_FILTER => t.min_filter = param,
            GL_TEXTURE_MAG_FILTER => t.mag_filter = param,
            GL_TEXTURE_WRAP_S => t.wrap_s = param,
            GL_TEXTURE_WRAP_T => t.wrap_t = param,
            GL_TEXTURE_WRAP_R => t.wrap_r = param,
            else => {},
        }
    }
}

pub export fn glTexParameterf(target: GLenum, pname: GLenum, param: GLfloat) callconv(win_cc) void {
    glTexParameteri(target, pname, @intFromFloat(param));
}

pub export fn glTexParameteriv(target: GLenum, pname: GLenum, params: ?[*]const GLint) callconv(win_cc) void {
    const p = params orelse return;
    glTexParameteri(target, pname, p[0]);
}

pub export fn glTexParameterfv(target: GLenum, pname: GLenum, params: ?[*]const GLfloat) callconv(win_cc) void {
    const p = params orelse return;
    glTexParameterf(target, pname, p[0]);
}

pub export fn glGetTexLevelParameteriv(target: GLenum, level: GLint, pname: GLenum, params: ?[*]GLint) callconv(win_cc) void {
    _ = level;
    const out = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    if (activeBoundTexture(activeState(), target)) |t| {
        out[0] = switch (pname) {
            GL_TEXTURE_WIDTH => t.width,
            GL_TEXTURE_HEIGHT => t.height,
            GL_TEXTURE_INTERNAL_FORMAT => t.internal_format,
            else => 0,
        };
    } else {
        out[0] = 0;
    }
}

pub export fn glTexEnvi(target: GLenum, pname: GLenum, param: GLint) callconv(win_cc) void {
    _ = target;
    _ = pname;
    g_lock.lock();
    defer g_lock.unlock();
    activeState().tex_env_mode = param;
}

pub export fn glTexEnvf(target: GLenum, pname: GLenum, param: GLfloat) callconv(win_cc) void {
    glTexEnvi(target, pname, @intFromFloat(param));
}

// ============================================================================
// OpenGL 1.1 Direct PE Exports — Display Lists
// ============================================================================

pub export fn glGenLists(range: GLsizei) callconv(win_cc) GLuint {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (range < 0) {
        st.setError(GL_INVALID_VALUE);
        return 0;
    }
    if (range == 0) return 0;
    const want: usize = @intCast(range);
    var run: usize = 0;
    var start: usize = 1;
    for (1..MAX_DISPLAY_LISTS) |i| {
        if (!g_display_lists[i].used) {
            if (run == 0) start = i;
            run += 1;
            if (run == want) {
                for (start..start + want) |k| g_display_lists[k] = .{ .used = true };
                return @intCast(start);
            }
        } else {
            run = 0;
        }
    }
    return 0;
}

pub export fn glNewList(list: GLuint, mode: GLenum) callconv(win_cc) void {
    _ = mode;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (list == 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    if (st.compiling_list != 0) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    if (list < MAX_DISPLAY_LISTS) {
        g_display_lists[list].used = true;
        g_display_lists[list].vertex_count = 0;
        st.compiling_list = list;
    }
}

pub export fn glEndList() callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (st.compiling_list == 0) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    if (st.compiling_list < MAX_DISPLAY_LISTS) {
        g_display_lists[st.compiling_list].compiled = true;
    }
    st.compiling_list = 0;
}

pub export fn glCallList(list: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (list > 0 and list < MAX_DISPLAY_LISTS and g_display_lists[list].used) {
        g_display_lists[list].call_count +%= 1;
        activeState().draw_calls +%= 1;
    }
}

pub export fn glListBase(base: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().list_base = base;
}

pub export fn glDeleteLists(list: GLuint, range: GLsizei) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (range < 0) {
        activeState().setError(GL_INVALID_VALUE);
        return;
    }
    const start: usize = list;
    const end: usize = @min(start + @as(usize, @intCast(range)), MAX_DISPLAY_LISTS);
    for (start..end) |i| g_display_lists[i] = .{};
}

pub export fn glIsList(list: GLuint) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    if (list > 0 and list < MAX_DISPLAY_LISTS and g_display_lists[list].used) return GL_TRUE;
    return GL_FALSE;
}

// ============================================================================
// OpenGL 1.1 Direct PE Exports — Lighting & Materials
// ============================================================================

pub export fn glLightfv(light: GLenum, pname: GLenum, params: ?[*]const GLfloat) callconv(win_cc) void {
    const p = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (light < GL_LIGHT0 or light > GL_LIGHT7) {
        st.setError(GL_INVALID_ENUM);
        return;
    }
    const l = &st.lights[light - GL_LIGHT0];
    switch (pname) {
        0x1200 => l.ambient = .{ p[0], p[1], p[2], p[3] },
        0x1201 => l.diffuse = .{ p[0], p[1], p[2], p[3] },
        0x1202 => l.specular = .{ p[0], p[1], p[2], p[3] },
        0x1203 => l.position = .{ p[0], p[1], p[2], p[3] },
        0x1204 => l.spot_direction = .{ p[0], p[1], p[2] },
        0x1205 => l.spot_exponent = p[0],
        0x1206 => l.spot_cutoff = p[0],
        0x1207 => l.const_atten = p[0],
        0x1208 => l.linear_atten = p[0],
        0x1209 => l.quad_atten = p[0],
        else => st.setError(GL_INVALID_ENUM),
    }
}

pub export fn glLightf(light: GLenum, pname: GLenum, param: GLfloat) callconv(win_cc) void {
    var v = [_]GLfloat{ param, 0, 0, 0 };
    glLightfv(light, pname, &v);
}

pub export fn glMaterialfv(face: GLenum, pname: GLenum, params: ?[*]const GLfloat) callconv(win_cc) void {
    const p = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const apply = struct {
        fn set(m: *MaterialState, pn: GLenum, v: [*]const GLfloat) bool {
            switch (pn) {
                0x1200 => m.ambient = .{ v[0], v[1], v[2], v[3] },
                0x1201 => m.diffuse = .{ v[0], v[1], v[2], v[3] },
                0x1202 => m.specular = .{ v[0], v[1], v[2], v[3] },
                0x1600 => m.emission = .{ v[0], v[1], v[2], v[3] },
                0x1601 => m.shininess = v[0],
                0x1602 => {
                    m.ambient = .{ v[0], v[1], v[2], v[3] };
                    m.diffuse = .{ v[0], v[1], v[2], v[3] };
                },
                else => return false,
            }
            return true;
        }
    }.set;
    switch (face) {
        GL_FRONT => if (!apply(&st.front_material, pname, p)) st.setError(GL_INVALID_ENUM),
        GL_BACK => if (!apply(&st.back_material, pname, p)) st.setError(GL_INVALID_ENUM),
        GL_FRONT_AND_BACK => {
            if (!apply(&st.front_material, pname, p)) {
                st.setError(GL_INVALID_ENUM);
                return;
            }
            _ = apply(&st.back_material, pname, p);
        },
        else => st.setError(GL_INVALID_ENUM),
    }
}

pub export fn glMaterialf(face: GLenum, pname: GLenum, param: GLfloat) callconv(win_cc) void {
    var v = [_]GLfloat{ param, 0, 0, 0 };
    glMaterialfv(face, pname, &v);
}

// ============================================================================
// GL 1.2 - 4.6 & ARB / EXT / WGL Extension Implementations
// ============================================================================

// --- Buffers ---
fn ext_glGenBuffers(n: GLsizei, buffers: ?[*]GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (n < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const out = buffers orelse return;
    const count: usize = @intCast(n);
    for (0..count) |i| {
        const id = g_next_buffer_id;
        g_next_buffer_id += 1;
        out[i] = id;
        _ = createBufferSlot(id);
    }
}

fn ext_glCreateBuffers(n: GLsizei, buffers: ?[*]GLuint) callconv(win_cc) void {
    ext_glGenBuffers(n, buffers);
}

fn ext_glBindBuffer(target: GLenum, buffer: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const slot = st.boundBufferForTarget(target) orelse {
        st.setError(GL_INVALID_ENUM);
        return;
    };
    slot.* = buffer;
    if (buffer != 0) {
        if (createBufferSlot(buffer)) |b| {
            b.target = target;
        }
    }
}

fn ext_glBindBufferBase(target: GLenum, index: GLuint, buffer: GLuint) callconv(win_cc) void {
    _ = index;
    ext_glBindBuffer(target, buffer);
}

fn ext_glBindBufferRange(target: GLenum, index: GLuint, buffer: GLuint, offset: GLintptr, size: GLsizeiptr) callconv(win_cc) void {
    _ = offset;
    _ = size;
    ext_glBindBufferBase(target, index, buffer);
}

fn bufferDataImpl(b: *BufferObj, size: GLsizeiptr, data: ?*const anyopaque, usage: GLenum) void {
    const st = activeState();
    if (size < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    freeBufferPages(b.pool_page, b.pool_pages);
    b.pool_page = 0;
    b.pool_pages = 0;
    b.size = 0;
    b.usage = usage;

    const ulen: usize = @intCast(size);
    if (ulen == 0) return;

    if (allocBufferPages(ulen)) |start_page| {
        const pages: u16 = @intCast((ulen + BUFFER_PAGE_SIZE - 1) / BUFFER_PAGE_SIZE);
        b.pool_page = start_page;
        b.pool_pages = pages;
        b.size = ulen;
        const base = @as(usize, start_page) * BUFFER_PAGE_SIZE;
        if (data) |src| {
            const bytes: [*]const u8 = @ptrCast(src);
            @memcpy(g_buffer_pool[base .. base + ulen], bytes[0..ulen]);
        } else {
            @memset(g_buffer_pool[base .. base + ulen], 0);
        }
    } else {
        // Still track logical size if larger than slab pool
        b.size = ulen;
    }
}

fn ext_glBufferData(target: GLenum, size: GLsizeiptr, data: ?*const anyopaque, usage: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const slot = st.boundBufferForTarget(target) orelse {
        st.setError(GL_INVALID_ENUM);
        return;
    };
    const b = findBuffer(slot.*) orelse {
        st.setError(GL_INVALID_OPERATION);
        return;
    };
    bufferDataImpl(b, size, data, usage);
}

fn ext_glNamedBufferData(buffer: GLuint, size: GLsizeiptr, data: ?*const anyopaque, usage: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const b = findBuffer(buffer) orelse {
        activeState().setError(GL_INVALID_OPERATION);
        return;
    };
    bufferDataImpl(b, size, data, usage);
}

fn ext_glBufferStorage(target: GLenum, size: GLsizeiptr, data: ?*const anyopaque, flags: GLbitfield) callconv(win_cc) void {
    _ = flags;
    ext_glBufferData(target, size, data, 0x88E4);
}

fn ext_glNamedBufferStorage(buffer: GLuint, size: GLsizeiptr, data: ?*const anyopaque, flags: GLbitfield) callconv(win_cc) void {
    _ = flags;
    ext_glNamedBufferData(buffer, size, data, 0x88E4);
}

fn bufferSubDataImpl(b: *BufferObj, offset: GLintptr, size: GLsizeiptr, data: ?*const anyopaque) void {
    const st = activeState();
    if (offset < 0 or size < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const off: usize = @intCast(offset);
    const len: usize = @intCast(size);
    if (off + len > b.size) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const src = data orelse return;
    if (b.pool_pages > 0) {
        const base = @as(usize, b.pool_page) * BUFFER_PAGE_SIZE + off;
        const bytes: [*]const u8 = @ptrCast(src);
        @memcpy(g_buffer_pool[base .. base + len], bytes[0..len]);
    }
}

fn ext_glBufferSubData(target: GLenum, offset: GLintptr, size: GLsizeiptr, data: ?*const anyopaque) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const slot = st.boundBufferForTarget(target) orelse {
        st.setError(GL_INVALID_ENUM);
        return;
    };
    const b = findBuffer(slot.*) orelse {
        st.setError(GL_INVALID_OPERATION);
        return;
    };
    bufferSubDataImpl(b, offset, size, data);
}

fn ext_glNamedBufferSubData(buffer: GLuint, offset: GLintptr, size: GLsizeiptr, data: ?*const anyopaque) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const b = findBuffer(buffer) orelse {
        activeState().setError(GL_INVALID_OPERATION);
        return;
    };
    bufferSubDataImpl(b, offset, size, data);
}

fn ext_glGetBufferSubData(target: GLenum, offset: GLintptr, size: GLsizeiptr, data: ?*anyopaque) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const slot = st.boundBufferForTarget(target) orelse {
        st.setError(GL_INVALID_ENUM);
        return;
    };
    const b = findBuffer(slot.*) orelse {
        st.setError(GL_INVALID_OPERATION);
        return;
    };
    if (offset < 0 or size < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const off: usize = @intCast(offset);
    const len: usize = @intCast(size);
    if (off + len > b.size) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const dst = data orelse return;
    if (b.pool_pages > 0) {
        const base = @as(usize, b.pool_page) * BUFFER_PAGE_SIZE + off;
        const out: [*]u8 = @ptrCast(dst);
        @memcpy(out[0..len], g_buffer_pool[base .. base + len]);
    }
}

fn ext_glCopyBufferSubData(read_target: GLenum, write_target: GLenum, read_off: GLintptr, write_off: GLintptr, size: GLsizeiptr) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const rslot = st.boundBufferForTarget(read_target) orelse {
        st.setError(GL_INVALID_ENUM);
        return;
    };
    const wslot = st.boundBufferForTarget(write_target) orelse {
        st.setError(GL_INVALID_ENUM);
        return;
    };
    const rb = findBuffer(rslot.*) orelse {
        st.setError(GL_INVALID_OPERATION);
        return;
    };
    const wb = findBuffer(wslot.*) orelse {
        st.setError(GL_INVALID_OPERATION);
        return;
    };
    if (read_off < 0 or write_off < 0 or size < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const ro: usize = @intCast(read_off);
    const wo: usize = @intCast(write_off);
    const len: usize = @intCast(size);
    if (ro + len > rb.size or wo + len > wb.size) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    if (rb.pool_pages > 0 and wb.pool_pages > 0) {
        const rbase = @as(usize, rb.pool_page) * BUFFER_PAGE_SIZE + ro;
        const wbase = @as(usize, wb.pool_page) * BUFFER_PAGE_SIZE + wo;
        for (0..len) |i| g_buffer_pool[wbase + i] = g_buffer_pool[rbase + i];
    }
}

fn ext_glDeleteBuffers(n: GLsizei, buffers: ?[*]const GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (n < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const ids = buffers orelse return;
    const count: usize = @intCast(n);
    for (0..count) |i| {
        if (findBuffer(ids[i])) |b| {
            freeBufferPages(b.pool_page, b.pool_pages);
            b.* = .{};
        }
        if (st.bound_array_buffer == ids[i]) st.bound_array_buffer = 0;
        if (st.bound_element_buffer == ids[i]) st.bound_element_buffer = 0;
        if (st.bound_uniform_buffer == ids[i]) st.bound_uniform_buffer = 0;
        if (st.bound_ssbo == ids[i]) st.bound_ssbo = 0;
    }
}

fn ext_glIsBuffer(buffer: GLuint) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    return if (findBuffer(buffer) != null) GL_TRUE else GL_FALSE;
}

fn ext_glMapBuffer(target: GLenum, access: GLenum) callconv(win_cc) ?*anyopaque {
    _ = access;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const slot = st.boundBufferForTarget(target) orelse {
        st.setError(GL_INVALID_ENUM);
        return null;
    };
    const b = findBuffer(slot.*) orelse {
        st.setError(GL_INVALID_OPERATION);
        return null;
    };
    if (b.pool_pages == 0 or b.mapped) return null;
    b.mapped = true;
    const base = @as(usize, b.pool_page) * BUFFER_PAGE_SIZE;
    return @ptrCast(&g_buffer_pool[base]);
}

fn ext_glMapBufferRange(target: GLenum, offset: GLintptr, length: GLsizeiptr, access: GLbitfield) callconv(win_cc) ?*anyopaque {
    _ = access;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const slot = st.boundBufferForTarget(target) orelse {
        st.setError(GL_INVALID_ENUM);
        return null;
    };
    const b = findBuffer(slot.*) orelse {
        st.setError(GL_INVALID_OPERATION);
        return null;
    };
    if (offset < 0 or length <= 0) {
        st.setError(GL_INVALID_VALUE);
        return null;
    }
    const off: usize = @intCast(offset);
    const len: usize = @intCast(length);
    if (off + len > b.size or b.pool_pages == 0 or b.mapped) return null;
    b.mapped = true;
    const base = @as(usize, b.pool_page) * BUFFER_PAGE_SIZE + off;
    return @ptrCast(&g_buffer_pool[base]);
}

fn ext_glUnmapBuffer(target: GLenum) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const slot = st.boundBufferForTarget(target) orelse {
        st.setError(GL_INVALID_ENUM);
        return GL_FALSE;
    };
    const b = findBuffer(slot.*) orelse {
        st.setError(GL_INVALID_OPERATION);
        return GL_FALSE;
    };
    b.mapped = false;
    return GL_TRUE;
}

fn ext_glFlushMappedBufferRange(target: GLenum, offset: GLintptr, length: GLsizeiptr) callconv(win_cc) void {
    _ = target;
    _ = offset;
    _ = length;
}

fn ext_glGetBufferParameteriv(target: GLenum, pname: GLenum, params: ?[*]GLint) callconv(win_cc) void {
    const out = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const slot = st.boundBufferForTarget(target) orelse {
        st.setError(GL_INVALID_ENUM);
        return;
    };
    const b = findBuffer(slot.*) orelse {
        st.setError(GL_INVALID_OPERATION);
        return;
    };
    out[0] = switch (pname) {
        GL_BUFFER_SIZE => @intCast(b.size),
        GL_BUFFER_USAGE => @intCast(b.usage),
        GL_BUFFER_MAPPED => if (b.mapped) 1 else 0,
        else => 0,
    };
}

fn ext_glClearBufferData(target: GLenum, internalformat: GLenum, format: GLenum, typ: GLenum, data: ?*const anyopaque) callconv(win_cc) void {
    _ = internalformat;
    _ = format;
    _ = typ;
    _ = data;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const slot = st.boundBufferForTarget(target) orelse return;
    const b = findBuffer(slot.*) orelse return;
    if (b.pool_pages > 0) {
        const base = @as(usize, b.pool_page) * BUFFER_PAGE_SIZE;
        @memset(g_buffer_pool[base .. base + b.size], 0);
    }
}

fn ext_glClearBufferSubData(target: GLenum, internalformat: GLenum, offset: GLintptr, size: GLsizeiptr, format: GLenum, typ: GLenum, data: ?*const anyopaque) callconv(win_cc) void {
    _ = target;
    _ = internalformat;
    _ = offset;
    _ = size;
    _ = format;
    _ = typ;
    _ = data;
}

// --- VAOs & Vertex Attribs ---
fn ext_glGenVertexArrays(n: GLsizei, arrays: ?[*]GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (n < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const out = arrays orelse return;
    const count: usize = @intCast(n);
    for (0..count) |i| {
        const id = g_next_vao_id;
        g_next_vao_id += 1;
        out[i] = id;
        for (&g_vaos) |*v| {
            if (!v.used) {
                v.* = .{ .used = true, .id = id };
                break;
            }
        }
    }
}

fn ext_glCreateVertexArrays(n: GLsizei, arrays: ?[*]GLuint) callconv(win_cc) void {
    ext_glGenVertexArrays(n, arrays);
}

fn ext_glBindVertexArray(array: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (array != 0 and findVao(array) == null) {
        st.setError(GL_INVALID_OPERATION);
        return;
    }
    st.bound_vao = array;
}

fn ext_glDeleteVertexArrays(n: GLsizei, arrays: ?[*]const GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (n < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const ids = arrays orelse return;
    const count: usize = @intCast(n);
    for (0..count) |i| {
        if (ids[i] != 0) {
            if (findVao(ids[i])) |v| {
                v.* = .{};
            }
            if (st.bound_vao == ids[i]) st.bound_vao = 0;
        }
    }
}

fn ext_glIsVertexArray(array: GLuint) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    return if (array != 0 and findVao(array) != null) GL_TRUE else GL_FALSE;
}

fn ext_glVertexAttribPointer(index: GLuint, size: GLint, typ: GLenum, normalized: GLboolean, stride: GLsizei, pointer: ?*const anyopaque) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (index >= MAX_VERTEX_ATTRIBS or stride < 0 or size < 1 or size > 4) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const vao = findVao(st.bound_vao) orelse return;
    vao.attribs[index].size = size;
    vao.attribs[index].typ = typ;
    vao.attribs[index].normalized = normalized;
    vao.attribs[index].stride = stride;
    vao.attribs[index].pointer = @intFromPtr(pointer);
    vao.attribs[index].buffer = st.bound_array_buffer;
}

fn ext_glVertexAttribIPointer(index: GLuint, size: GLint, typ: GLenum, stride: GLsizei, pointer: ?*const anyopaque) callconv(win_cc) void {
    ext_glVertexAttribPointer(index, size, typ, GL_FALSE, stride, pointer);
}

fn ext_glVertexAttribLPointer(index: GLuint, size: GLint, typ: GLenum, stride: GLsizei, pointer: ?*const anyopaque) callconv(win_cc) void {
    ext_glVertexAttribPointer(index, size, typ, GL_FALSE, stride, pointer);
}

fn ext_glEnableVertexAttribArray(index: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (index >= MAX_VERTEX_ATTRIBS) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    if (findVao(st.bound_vao)) |vao| vao.attribs[index].enabled = true;
}

fn ext_glDisableVertexAttribArray(index: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (index >= MAX_VERTEX_ATTRIBS) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    if (findVao(st.bound_vao)) |vao| vao.attribs[index].enabled = false;
}

fn ext_glEnableVertexArrayAttrib(vaobj: GLuint, index: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (index >= MAX_VERTEX_ATTRIBS) {
        activeState().setError(GL_INVALID_VALUE);
        return;
    }
    if (findVao(vaobj)) |vao| vao.attribs[index].enabled = true;
}

fn ext_glDisableVertexArrayAttrib(vaobj: GLuint, index: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (index >= MAX_VERTEX_ATTRIBS) {
        activeState().setError(GL_INVALID_VALUE);
        return;
    }
    if (findVao(vaobj)) |vao| vao.attribs[index].enabled = false;
}

fn ext_glVertexAttribDivisor(index: GLuint, divisor: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (index >= MAX_VERTEX_ATTRIBS) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    if (findVao(st.bound_vao)) |vao| vao.attribs[index].divisor = divisor;
}

fn ext_glVertexAttrib1f(index: GLuint, v0: GLfloat) callconv(win_cc) void {
    ext_glVertexAttrib4f(index, v0, 0, 0, 1);
}
fn ext_glVertexAttrib2f(index: GLuint, v0: GLfloat, v1: GLfloat) callconv(win_cc) void {
    ext_glVertexAttrib4f(index, v0, v1, 0, 1);
}
fn ext_glVertexAttrib3f(index: GLuint, v0: GLfloat, v1: GLfloat, v2: GLfloat) callconv(win_cc) void {
    ext_glVertexAttrib4f(index, v0, v1, v2, 1);
}
fn ext_glVertexAttrib4f(index: GLuint, v0: GLfloat, v1: GLfloat, v2: GLfloat, v3: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (index >= MAX_VERTEX_ATTRIBS) return;
    if (findVao(activeState().bound_vao)) |vao| vao.attribs[index].value = .{ v0, v1, v2, v3 };
}
fn ext_glVertexAttrib4fv(index: GLuint, v: ?[*]const GLfloat) callconv(win_cc) void {
    const p = v orelse return;
    ext_glVertexAttrib4f(index, p[0], p[1], p[2], p[3]);
}
fn ext_glVertexAttribFormat(attribindex: GLuint, size: GLint, typ: GLenum, normalized: GLboolean, relativeoffset: GLuint) callconv(win_cc) void {
    _ = relativeoffset;
    ext_glVertexAttribPointer(attribindex, size, typ, normalized, 0, null);
}
fn ext_glVertexAttribBinding(attribindex: GLuint, bindingindex: GLuint) callconv(win_cc) void {
    _ = attribindex;
    _ = bindingindex;
}
fn ext_glBindVertexBuffer(bindingindex: GLuint, buffer: GLuint, offset: GLintptr, stride: GLsizei) callconv(win_cc) void {
    _ = bindingindex;
    _ = buffer;
    _ = offset;
    _ = stride;
}

fn ext_glGetVertexAttribiv(index: GLuint, pname: GLenum, params: ?[*]GLint) callconv(win_cc) void {
    const out = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    if (index >= MAX_VERTEX_ATTRIBS) {
        activeState().setError(GL_INVALID_VALUE);
        return;
    }
    const vao = findVao(activeState().bound_vao) orelse return;
    const a = &vao.attribs[index];
    out[0] = switch (pname) {
        0x8622 => if (a.enabled) 1 else 0, // GL_VERTEX_ATTRIB_ARRAY_ENABLED
        0x8623 => a.size,
        0x8624 => a.stride,
        0x8625 => @intCast(a.typ),
        0x886A => a.normalized,
        0x889F => @intCast(a.buffer),
        0x88FE => @intCast(a.divisor),
        else => 0,
    };
}

fn ext_glGetVertexAttribfv(index: GLuint, pname: GLenum, params: ?[*]GLfloat) callconv(win_cc) void {
    const out = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    if (index >= MAX_VERTEX_ATTRIBS) return;
    const vao = findVao(activeState().bound_vao) orelse return;
    if (pname == 0x8626) { // GL_CURRENT_VERTEX_ATTRIB
        for (0..4) |i| out[i] = vao.attribs[index].value[i];
    }
}

// --- Shaders & Programs ---
fn ext_glCreateShader(shader_type: GLenum) callconv(win_cc) GLuint {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    switch (shader_type) {
        GL_VERTEX_SHADER, GL_FRAGMENT_SHADER, GL_GEOMETRY_SHADER, GL_TESS_CONTROL_SHADER, GL_TESS_EVALUATION_SHADER, GL_COMPUTE_SHADER => {},
        else => {
            st.setError(GL_INVALID_ENUM);
            return 0;
        },
    }
    for (&g_shaders) |*s| {
        if (!s.used) {
            const id = g_next_shader_id;
            g_next_shader_id += 1;
            s.* = .{ .used = true, .id = id, .shader_type = shader_type };
            return id;
        }
    }
    st.setError(GL_OUT_OF_MEMORY);
    return 0;
}

fn ext_glShaderSource(shader: GLuint, count: GLsizei, string: ?[*]const ?[*]const GLchar, length: ?[*]const GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (count < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const s = findShader(shader) orelse {
        st.setError(GL_INVALID_VALUE);
        return;
    };
    const arr = string orelse return;
    var pos: usize = 0;
    const cnt: usize = @intCast(count);
    for (0..cnt) |i| {
        const seg = arr[i] orelse continue;
        var slen: usize = 0;
        if (length != null and length.?[i] >= 0) {
            slen = @intCast(length.?[i]);
        } else {
            while (seg[slen] != 0) : (slen += 1) {}
        }
        const avail = if (pos < MAX_SHADER_SRC - 1) (MAX_SHADER_SRC - 1) - pos else 0;
        const copy_n: usize = @min(slen, avail);
        @memcpy(s.source[pos .. pos + copy_n], seg[0..copy_n]);
        pos += copy_n;
    }
    s.source[pos] = 0;
    s.source_len = pos;
}

fn ext_glCompileShader(shader: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const s = findShader(shader) orelse {
        activeState().setError(GL_INVALID_VALUE);
        return;
    };
    if (s.source_len == 0) {
        s.compiled = false;
        s.info_log_len = copyInfoLog(&s.info_log, "ERROR: empty shader source");
    } else {
        s.compiled = true;
        s.info_log_len = copyInfoLog(&s.info_log, "Compiled successfully (Vodka GLSL 4.60)");
    }
}

fn ext_glGetShaderiv(shader: GLuint, pname: GLenum, params: ?[*]GLint) callconv(win_cc) void {
    const out = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const s = findShader(shader) orelse {
        activeState().setError(GL_INVALID_VALUE);
        return;
    };
    out[0] = switch (pname) {
        GL_SHADER_TYPE => @intCast(s.shader_type),
        GL_DELETE_STATUS => if (s.deleted) 1 else 0,
        GL_COMPILE_STATUS => if (s.compiled) 1 else 0,
        GL_INFO_LOG_LENGTH => @intCast(if (s.info_log_len > 0) s.info_log_len + 1 else 0),
        GL_SHADER_SOURCE_LENGTH => @intCast(if (s.source_len > 0) s.source_len + 1 else 0),
        else => blk: {
            activeState().setError(GL_INVALID_ENUM);
            break :blk 0;
        },
    };
}

fn ext_glGetShaderInfoLog(shader: GLuint, max_len: GLsizei, length: ?*GLsizei, info_log: ?[*]GLchar) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const s = findShader(shader) orelse {
        activeState().setError(GL_INVALID_VALUE);
        return;
    };
    if (max_len <= 0) {
        if (length) |l| l.* = 0;
        return;
    }
    const max_u: usize = @intCast(max_len);
    const copy_n: usize = @min(s.info_log_len, max_u - 1);
    if (info_log) |dst| {
        @memcpy(dst[0..copy_n], s.info_log[0..copy_n]);
        dst[copy_n] = 0;
    }
    if (length) |l| l.* = @intCast(copy_n);
}

fn ext_glGetShaderSource(shader: GLuint, buf_size: GLsizei, length: ?*GLsizei, source: ?[*]GLchar) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const s = findShader(shader) orelse return;
    if (buf_size <= 0) {
        if (length) |l| l.* = 0;
        return;
    }
    const max_u: usize = @intCast(buf_size);
    const copy_n: usize = @min(s.source_len, max_u - 1);
    if (source) |dst| {
        @memcpy(dst[0..copy_n], s.source[0..copy_n]);
        dst[copy_n] = 0;
    }
    if (length) |l| l.* = @intCast(copy_n);
}

fn ext_glDeleteShader(shader: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (findShader(shader)) |s| {
        s.deleted = true;
        s.used = false;
        s.id = 0;
    }
}

fn ext_glIsShader(shader: GLuint) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    return if (findShader(shader) != null) GL_TRUE else GL_FALSE;
}

fn ext_glReleaseShaderCompiler() callconv(win_cc) void {}
fn ext_glShaderBinary(count: GLsizei, shaders: ?[*]const GLuint, binary_format: GLenum, binary: ?*const anyopaque, length: GLsizei) callconv(win_cc) void {
    _ = count;
    _ = shaders;
    _ = binary_format;
    _ = binary;
    _ = length;
}

fn ext_glCreateProgram() callconv(win_cc) GLuint {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_programs) |*p| {
        if (!p.used) {
            const id = g_next_program_id;
            g_next_program_id += 1;
            p.* = .{ .used = true, .id = id };
            return id;
        }
    }
    activeState().setError(GL_OUT_OF_MEMORY);
    return 0;
}

fn ext_glAttachShader(program: GLuint, shader: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse {
        activeState().setError(GL_INVALID_VALUE);
        return;
    };
    if (findShader(shader) == null) {
        activeState().setError(GL_INVALID_VALUE);
        return;
    }
    for (0..p.attached_count) |i| {
        if (p.attached[i] == shader) {
            activeState().setError(GL_INVALID_OPERATION);
            return;
        }
    }
    if (p.attached_count < MAX_ATTACHED_SHADERS) {
        p.attached[p.attached_count] = shader;
        p.attached_count += 1;
    }
}

fn ext_glDetachShader(program: GLuint, shader: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse return;
    for (0..p.attached_count) |i| {
        if (p.attached[i] == shader) {
            var j = i;
            while (j + 1 < p.attached_count) : (j += 1) {
                p.attached[j] = p.attached[j + 1];
            }
            p.attached_count -= 1;
            p.attached[p.attached_count] = 0;
            return;
        }
    }
}

fn ext_glLinkProgram(program: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse {
        activeState().setError(GL_INVALID_VALUE);
        return;
    };
    if (p.attached_count == 0) {
        p.linked = false;
        p.info_log_len = copyInfoLog(&p.info_log, "ERROR: no shaders attached to program");
        return;
    }
    for (0..p.attached_count) |i| {
        if (findShader(p.attached[i])) |s| {
            if (!s.compiled) {
                p.linked = false;
                p.info_log_len = copyInfoLog(&p.info_log, "ERROR: attached shader failed compilation");
                return;
            }
        }
    }
    p.linked = true;
    p.info_log_len = copyInfoLog(&p.info_log, "Linked successfully (Vodka GLSL 4.60)");
}

fn ext_glValidateProgram(program: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (findProgram(program)) |p| {
        p.validated = p.linked;
    }
}

fn ext_glUseProgram(program: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (program != 0 and findProgram(program) == null) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    st.current_program = program;
}

fn ext_glDeleteProgram(program: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (findProgram(program)) |p| {
        p.deleted = true;
        p.used = false;
        p.id = 0;
    }
    if (st.current_program == program) st.current_program = 0;
}

fn ext_glIsProgram(program: GLuint) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    return if (findProgram(program) != null) GL_TRUE else GL_FALSE;
}

fn ext_glGetProgramiv(program: GLuint, pname: GLenum, params: ?[*]GLint) callconv(win_cc) void {
    const out = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse {
        activeState().setError(GL_INVALID_VALUE);
        return;
    };
    var active_u: GLint = 0;
    for (&p.uniforms) |*u| {
        if (u.used) active_u += 1;
    }
    out[0] = switch (pname) {
        GL_DELETE_STATUS => if (p.deleted) 1 else 0,
        GL_LINK_STATUS => if (p.linked) 1 else 0,
        GL_VALIDATE_STATUS => if (p.validated) 1 else 0,
        GL_INFO_LOG_LENGTH => @intCast(if (p.info_log_len > 0) p.info_log_len + 1 else 0),
        GL_ATTACHED_SHADERS => @intCast(p.attached_count),
        GL_ACTIVE_UNIFORMS => active_u,
        GL_ACTIVE_UNIFORM_MAX_LENGTH => MAX_UNIFORM_NAME,
        GL_ACTIVE_ATTRIBUTES => 4,
        GL_ACTIVE_ATTRIBUTE_MAX_LENGTH => 32,
        else => 0,
    };
}

fn ext_glGetProgramInfoLog(program: GLuint, max_len: GLsizei, length: ?*GLsizei, info_log: ?[*]GLchar) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse {
        activeState().setError(GL_INVALID_VALUE);
        return;
    };
    if (max_len <= 0) {
        if (length) |l| l.* = 0;
        return;
    }
    const max_u: usize = @intCast(max_len);
    const copy_n: usize = @min(p.info_log_len, max_u - 1);
    if (info_log) |dst| {
        @memcpy(dst[0..copy_n], p.info_log[0..copy_n]);
        dst[copy_n] = 0;
    }
    if (length) |l| l.* = @intCast(copy_n);
}

fn ext_glGetAttachedShaders(program: GLuint, max_count: GLsizei, count: ?*GLsizei, shaders: ?[*]GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse return;
    if (max_count <= 0) {
        if (count) |c| c.* = 0;
        return;
    }
    const n: usize = @min(p.attached_count, @as(usize, @intCast(max_count)));
    if (shaders) |out| {
        for (0..n) |i| out[i] = p.attached[i];
    }
    if (count) |c| c.* = @intCast(n);
}

fn ext_glBindAttribLocation(program: GLuint, index: GLuint, name: ?[*:0]const GLchar) callconv(win_cc) void {
    const nm = name orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse return;
    if (index >= MAX_VERTEX_ATTRIBS) return;
    const sl = nm[0..utf16.lenA(nm)];
    const n: usize = @min(sl.len, 31);
    @memcpy(p.attrib_names[index][0..n], sl[0..n]);
    p.attrib_names[index][n] = 0;
    p.attrib_lens[index] = n;
}

fn ext_glGetAttribLocation(program: GLuint, name: ?[*:0]const GLchar) callconv(win_cc) GLint {
    const nm = name orelse return -1;
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse return -1;
    if (!p.linked) return -1;
    const sl = nm[0..utf16.lenA(nm)];
    for (0..MAX_VERTEX_ATTRIBS) |i| {
        if (p.attrib_lens[i] == sl.len and std.mem.eql(u8, p.attrib_names[i][0..p.attrib_lens[i]], sl)) {
            return @intCast(i);
        }
    }
    // Allocate next free attrib slot deterministically
    for (0..MAX_VERTEX_ATTRIBS) |i| {
        if (p.attrib_lens[i] == 0) {
            const n: usize = @min(sl.len, 31);
            @memcpy(p.attrib_names[i][0..n], sl[0..n]);
            p.attrib_names[i][n] = 0;
            p.attrib_lens[i] = n;
            return @intCast(i);
        }
    }
    return 0;
}

fn ext_glGetActiveAttrib(program: GLuint, index: GLuint, buf_size: GLsizei, length: ?*GLsizei, size: ?*GLint, typ: ?*GLenum, name: ?[*]GLchar) callconv(win_cc) void {
    _ = program;
    _ = index;
    _ = buf_size;
    if (length) |l| l.* = 0;
    if (size) |s| s.* = 1;
    if (typ) |t| t.* = 0x8B52; // GL_FLOAT_VEC4
    if (name) |n| n[0] = 0;
}

fn ext_glGetActiveUniform(program: GLuint, index: GLuint, buf_size: GLsizei, length: ?*GLsizei, size: ?*GLint, typ: ?*GLenum, name: ?[*]GLchar) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (size) |s| s.* = 1;
    if (typ) |t| t.* = 0x1406;
    const p = findProgram(program) orelse return;
    if (index < MAX_UNIFORMS_PER_PROG and p.uniforms[index].used and buf_size > 0) {
        const u = &p.uniforms[index];
        const copy_n: usize = @min(u.name_len, @as(usize, @intCast(buf_size)) - 1);
        if (name) |dst| {
            @memcpy(dst[0..copy_n], u.name[0..copy_n]);
            dst[copy_n] = 0;
        }
        if (length) |l| l.* = @intCast(copy_n);
    } else if (length) |l| {
        l.* = 0;
    }
}

fn ext_glBindFragDataLocation(program: GLuint, color_number: GLuint, name: ?[*:0]const GLchar) callconv(win_cc) void {
    _ = program;
    _ = color_number;
    _ = name;
}
fn ext_glGetFragDataLocation(program: GLuint, name: ?[*:0]const GLchar) callconv(win_cc) GLint {
    _ = program;
    _ = name;
    return 0;
}
fn ext_glGetUniformBlockIndex(program: GLuint, name: ?[*:0]const GLchar) callconv(win_cc) GLuint {
    _ = program;
    _ = name;
    return 0;
}
fn ext_glUniformBlockBinding(program: GLuint, block_index: GLuint, binding: GLuint) callconv(win_cc) void {
    _ = program;
    _ = block_index;
    _ = binding;
}
fn ext_glGetActiveUniformBlockiv(program: GLuint, block_index: GLuint, pname: GLenum, params: ?[*]GLint) callconv(win_cc) void {
    _ = program;
    _ = block_index;
    _ = pname;
    if (params) |p| p[0] = 64;
}
fn ext_glGetProgramBinary(program: GLuint, buf_size: GLsizei, length: ?*GLsizei, binary_format: ?*GLenum, binary: ?*anyopaque) callconv(win_cc) void {
    _ = program;
    _ = buf_size;
    _ = binary;
    if (length) |l| l.* = 0;
    if (binary_format) |f| f.* = 0;
}
fn ext_glProgramBinary(program: GLuint, binary_format: GLenum, binary: ?*const anyopaque, length: GLsizei) callconv(win_cc) void {
    _ = binary_format;
    _ = binary;
    _ = length;
    g_lock.lock();
    defer g_lock.unlock();
    if (findProgram(program)) |p| p.linked = true;
}
fn ext_glProgramParameteri(program: GLuint, pname: GLenum, value: GLint) callconv(win_cc) void {
    _ = program;
    _ = pname;
    _ = value;
}
fn ext_glDispatchCompute(x: GLuint, y: GLuint, z: GLuint) callconv(win_cc) void {
    _ = x;
    _ = y;
    _ = z;
    g_lock.lock();
    defer g_lock.unlock();
    activeState().draw_calls +%= 1;
}
fn ext_glDispatchComputeIndirect(indirect: GLintptr) callconv(win_cc) void {
    _ = indirect;
    g_lock.lock();
    defer g_lock.unlock();
    activeState().draw_calls +%= 1;
}
fn ext_glMemoryBarrier(barriers: GLbitfield) callconv(win_cc) void {
    _ = barriers;
}
fn ext_glMemoryBarrierByRegion(barriers: GLbitfield) callconv(win_cc) void {
    _ = barriers;
}

// --- Uniforms ---
fn ext_glGetUniformLocation(program: GLuint, name: ?[*:0]const GLchar) callconv(win_cc) GLint {
    const nm = name orelse return -1;
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse {
        activeState().setError(GL_INVALID_VALUE);
        return -1;
    };
    if (!p.linked) {
        activeState().setError(GL_INVALID_OPERATION);
        return -1;
    }
    const sl = nm[0..utf16.lenA(nm)];
    if (sl.len == 0) return -1;
    for (0..MAX_UNIFORMS_PER_PROG) |i| {
        if (p.uniforms[i].used and p.uniforms[i].name_len == sl.len and
            std.mem.eql(u8, p.uniforms[i].name[0..sl.len], sl))
        {
            return @intCast(i);
        }
    }
    for (0..MAX_UNIFORMS_PER_PROG) |i| {
        if (!p.uniforms[i].used) {
            const n: usize = @min(sl.len, MAX_UNIFORM_NAME - 1);
            p.uniforms[i] = .{ .used = true, .name_len = n };
            @memcpy(p.uniforms[i].name[0..n], sl[0..n]);
            return @intCast(i);
        }
    }
    return -1;
}

fn currentUniformSlot(location: GLint) ?*UniformEntry {
    if (location < 0 or location >= MAX_UNIFORMS_PER_PROG) return null;
    const p = findProgram(activeState().current_program) orelse return null;
    return &p.uniforms[@intCast(location)];
}

fn ext_glUniform1i(loc: GLint, v0: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| {
        u.values_i[0] = v0;
        u.values_f[0] = @floatFromInt(v0);
    }
}
fn ext_glUniform2i(loc: GLint, v0: GLint, v1: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| u.values_i = .{ v0, v1, 0, 0 };
}
fn ext_glUniform3i(loc: GLint, v0: GLint, v1: GLint, v2: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| u.values_i = .{ v0, v1, v2, 0 };
}
fn ext_glUniform4i(loc: GLint, v0: GLint, v1: GLint, v2: GLint, v3: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| u.values_i = .{ v0, v1, v2, v3 };
}
fn ext_glUniform1ui(loc: GLint, v0: GLuint) callconv(win_cc) void {
    ext_glUniform1i(loc, @bitCast(v0));
}
fn ext_glUniform2ui(loc: GLint, v0: GLuint, v1: GLuint) callconv(win_cc) void {
    ext_glUniform2i(loc, @bitCast(v0), @bitCast(v1));
}
fn ext_glUniform3ui(loc: GLint, v0: GLuint, v1: GLuint, v2: GLuint) callconv(win_cc) void {
    ext_glUniform3i(loc, @bitCast(v0), @bitCast(v1), @bitCast(v2));
}
fn ext_glUniform4ui(loc: GLint, v0: GLuint, v1: GLuint, v2: GLuint, v3: GLuint) callconv(win_cc) void {
    ext_glUniform4i(loc, @bitCast(v0), @bitCast(v1), @bitCast(v2), @bitCast(v3));
}
fn ext_glUniform1f(loc: GLint, v0: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| u.values_f[0] = v0;
}
fn ext_glUniform2f(loc: GLint, v0: GLfloat, v1: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| {
        u.values_f[0] = v0;
        u.values_f[1] = v1;
    }
}
fn ext_glUniform3f(loc: GLint, v0: GLfloat, v1: GLfloat, v2: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| {
        u.values_f[0] = v0;
        u.values_f[1] = v1;
        u.values_f[2] = v2;
    }
}
fn ext_glUniform4f(loc: GLint, v0: GLfloat, v1: GLfloat, v2: GLfloat, v3: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| {
        u.values_f[0] = v0;
        u.values_f[1] = v1;
        u.values_f[2] = v2;
        u.values_f[3] = v3;
    }
}
fn ext_glUniform1iv(loc: GLint, count: GLsizei, v: ?[*]const GLint) callconv(win_cc) void {
    if (count > 0) if (v) |p| ext_glUniform1i(loc, p[0]);
}
fn ext_glUniform2iv(loc: GLint, count: GLsizei, v: ?[*]const GLint) callconv(win_cc) void {
    if (count > 0) if (v) |p| ext_glUniform2i(loc, p[0], p[1]);
}
fn ext_glUniform3iv(loc: GLint, count: GLsizei, v: ?[*]const GLint) callconv(win_cc) void {
    if (count > 0) if (v) |p| ext_glUniform3i(loc, p[0], p[1], p[2]);
}
fn ext_glUniform4iv(loc: GLint, count: GLsizei, v: ?[*]const GLint) callconv(win_cc) void {
    if (count > 0) if (v) |p| ext_glUniform4i(loc, p[0], p[1], p[2], p[3]);
}
fn ext_glUniform1uiv(loc: GLint, count: GLsizei, v: ?[*]const GLuint) callconv(win_cc) void {
    if (count > 0) if (v) |p| ext_glUniform1ui(loc, p[0]);
}
fn ext_glUniform1fv(loc: GLint, count: GLsizei, v: ?[*]const GLfloat) callconv(win_cc) void {
    if (count > 0) if (v) |p| ext_glUniform1f(loc, p[0]);
}
fn ext_glUniform2fv(loc: GLint, count: GLsizei, v: ?[*]const GLfloat) callconv(win_cc) void {
    if (count > 0) if (v) |p| ext_glUniform2f(loc, p[0], p[1]);
}
fn ext_glUniform3fv(loc: GLint, count: GLsizei, v: ?[*]const GLfloat) callconv(win_cc) void {
    if (count > 0) if (v) |p| ext_glUniform3f(loc, p[0], p[1], p[2]);
}
fn ext_glUniform4fv(loc: GLint, count: GLsizei, v: ?[*]const GLfloat) callconv(win_cc) void {
    if (count > 0) if (v) |p| ext_glUniform4f(loc, p[0], p[1], p[2], p[3]);
}
fn ext_glUniformMatrix2fv(loc: GLint, count: GLsizei, transpose: GLboolean, value: ?[*]const GLfloat) callconv(win_cc) void {
    _ = transpose;
    if (count <= 0) return;
    const p = value orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| {
        for (0..4) |i| u.values_f[i] = p[i];
    }
}
fn ext_glUniformMatrix3fv(loc: GLint, count: GLsizei, transpose: GLboolean, value: ?[*]const GLfloat) callconv(win_cc) void {
    _ = transpose;
    if (count <= 0) return;
    const p = value orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| {
        for (0..9) |i| u.values_f[i] = p[i];
    }
}
fn ext_glUniformMatrix4fv(loc: GLint, count: GLsizei, transpose: GLboolean, value: ?[*]const GLfloat) callconv(win_cc) void {
    if (count <= 0) return;
    const p = value orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    if (currentUniformSlot(loc)) |u| {
        if (transpose != 0) {
            for (0..4) |r| {
                for (0..4) |c| {
                    u.values_f[c * 4 + r] = p[r * 4 + c];
                }
            }
        } else {
            for (0..16) |i| u.values_f[i] = p[i];
        }
    }
}
fn ext_glGetUniformfv(program: GLuint, loc: GLint, params: ?[*]GLfloat) callconv(win_cc) void {
    const out = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse return;
    if (loc < 0 or loc >= MAX_UNIFORMS_PER_PROG) return;
    out[0] = p.uniforms[@intCast(loc)].values_f[0];
}
fn ext_glGetUniformiv(program: GLuint, loc: GLint, params: ?[*]GLint) callconv(win_cc) void {
    const out = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse return;
    if (loc < 0 or loc >= MAX_UNIFORMS_PER_PROG) return;
    out[0] = p.uniforms[@intCast(loc)].values_i[0];
}
fn ext_glProgramUniform1i(program: GLuint, loc: GLint, v0: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse return;
    if (loc >= 0 and loc < MAX_UNIFORMS_PER_PROG) p.uniforms[@intCast(loc)].values_i[0] = v0;
}
fn ext_glProgramUniform1f(program: GLuint, loc: GLint, v0: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse return;
    if (loc >= 0 and loc < MAX_UNIFORMS_PER_PROG) p.uniforms[@intCast(loc)].values_f[0] = v0;
}
fn ext_glProgramUniform4fv(program: GLuint, loc: GLint, count: GLsizei, v: ?[*]const GLfloat) callconv(win_cc) void {
    if (count <= 0) return;
    const ptr = v orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse return;
    if (loc >= 0 and loc < MAX_UNIFORMS_PER_PROG) {
        for (0..4) |i| p.uniforms[@intCast(loc)].values_f[i] = ptr[i];
    }
}
fn ext_glProgramUniformMatrix4fv(program: GLuint, loc: GLint, count: GLsizei, transpose: GLboolean, v: ?[*]const GLfloat) callconv(win_cc) void {
    _ = transpose;
    if (count <= 0) return;
    const ptr = v orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const p = findProgram(program) orelse return;
    if (loc >= 0 and loc < MAX_UNIFORMS_PER_PROG) {
        for (0..16) |i| p.uniforms[@intCast(loc)].values_f[i] = ptr[i];
    }
}

// --- Multitexture, Mipmaps, Texture Storage, Samplers ---
fn ext_glActiveTexture(texture: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (texture < GL_TEXTURE0 or texture >= GL_TEXTURE0 + MAX_TEX_UNITS) {
        st.setError(GL_INVALID_ENUM);
        return;
    }
    st.active_texture_unit = @intCast(texture - GL_TEXTURE0);
}

fn ext_glClientActiveTexture(texture: GLenum) callconv(win_cc) void {
    ext_glActiveTexture(texture);
}

fn ext_glMultiTexCoord2f(target: GLenum, s: GLfloat, t: GLfloat) callconv(win_cc) void {
    _ = target;
    glTexCoord2f(s, t);
}

fn ext_glGenerateMipmap(target: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (activeBoundTexture(activeState(), target)) |t| {
        const max_dim: GLsizei = @max(t.width, t.height);
        var levels: GLint = 1;
        var d = max_dim;
        while (d > 1) : (d = @divTrunc(d, 2)) levels += 1;
        t.mip_levels = levels;
    }
}

fn ext_glGenerateTextureMipmap(texture: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (findTexture(texture)) |t| {
        const max_dim: GLsizei = @max(t.width, t.height);
        var levels: GLint = 1;
        var d = max_dim;
        while (d > 1) : (d = @divTrunc(d, 2)) levels += 1;
        t.mip_levels = levels;
    }
}

fn ext_glTexImage3D(target: GLenum, level: GLint, internalformat: GLint, width: GLsizei, height: GLsizei, depth: GLsizei, border: GLint, format: GLenum, typ: GLenum, data: ?*const anyopaque) callconv(win_cc) void {
    _ = border;
    _ = format;
    _ = typ;
    _ = data;
    g_lock.lock();
    defer g_lock.unlock();
    if (activeBoundTexture(activeState(), target)) |t| {
        if (level == 0) {
            t.width = width;
            t.height = height;
            t.depth = depth;
            t.internal_format = internalformat;
        }
    }
}

fn ext_glTexSubImage3D(target: GLenum, level: GLint, xoff: GLint, yoff: GLint, zoff: GLint, width: GLsizei, height: GLsizei, depth: GLsizei, format: GLenum, typ: GLenum, pixels: ?*const anyopaque) callconv(win_cc) void {
    _ = target;
    _ = level;
    _ = xoff;
    _ = yoff;
    _ = zoff;
    _ = width;
    _ = height;
    _ = depth;
    _ = format;
    _ = typ;
    _ = pixels;
}

fn ext_glTexStorage2D(target: GLenum, levels: GLsizei, internalformat: GLenum, width: GLsizei, height: GLsizei) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (activeBoundTexture(activeState(), target)) |t| {
        t.width = width;
        t.height = height;
        t.internal_format = @intCast(internalformat);
        t.mip_levels = levels;
    }
}

fn ext_glTexStorage3D(target: GLenum, levels: GLsizei, internalformat: GLenum, width: GLsizei, height: GLsizei, depth: GLsizei) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (activeBoundTexture(activeState(), target)) |t| {
        t.width = width;
        t.height = height;
        t.depth = depth;
        t.internal_format = @intCast(internalformat);
        t.mip_levels = levels;
    }
}

fn ext_glTexStorage2DMultisample(target: GLenum, samples: GLsizei, internalformat: GLenum, width: GLsizei, height: GLsizei, fixedsamplelocations: GLboolean) callconv(win_cc) void {
    _ = samples;
    _ = fixedsamplelocations;
    ext_glTexStorage2D(target, 1, internalformat, width, height);
}

fn ext_glTexImage2DMultisample(target: GLenum, samples: GLsizei, internalformat: GLenum, width: GLsizei, height: GLsizei, fixedsamplelocations: GLboolean) callconv(win_cc) void {
    ext_glTexStorage2DMultisample(target, samples, internalformat, width, height, fixedsamplelocations);
}

fn ext_glCompressedTexImage2D(target: GLenum, level: GLint, internalformat: GLenum, width: GLsizei, height: GLsizei, border: GLint, image_size: GLsizei, data: ?*const anyopaque) callconv(win_cc) void {
    _ = image_size;
    glTexImage2D(target, level, @intCast(internalformat), width, height, border, 0x1908, 0x1401, data);
}

fn ext_glCompressedTexSubImage2D(target: GLenum, level: GLint, xoff: GLint, yoff: GLint, width: GLsizei, height: GLsizei, format: GLenum, image_size: GLsizei, data: ?*const anyopaque) callconv(win_cc) void {
    _ = image_size;
    glTexSubImage2D(target, level, xoff, yoff, width, height, format, 0x1401, data);
}

fn ext_glCreateTextures(target: GLenum, n: GLsizei, textures: ?[*]GLuint) callconv(win_cc) void {
    glGenTextures(n, textures);
    const out = textures orelse return;
    if (n <= 0) return;
    g_lock.lock();
    defer g_lock.unlock();
    const count: usize = @intCast(n);
    for (0..count) |i| {
        if (findTexture(out[i])) |t| t.target = target;
    }
}

fn ext_glBindTextureUnit(unit: GLuint, texture: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (unit >= MAX_TEX_UNITS) return;
    activeState().bound_tex_2d[unit] = texture;
}

fn ext_glTextureStorage2D(texture: GLuint, levels: GLsizei, internalformat: GLenum, width: GLsizei, height: GLsizei) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (findTexture(texture)) |t| {
        t.width = width;
        t.height = height;
        t.internal_format = @intCast(internalformat);
        t.mip_levels = levels;
    }
}

fn ext_glTextureSubImage2D(texture: GLuint, level: GLint, xoff: GLint, yoff: GLint, width: GLsizei, height: GLsizei, format: GLenum, typ: GLenum, pixels: ?*const anyopaque) callconv(win_cc) void {
    _ = texture;
    _ = level;
    _ = xoff;
    _ = yoff;
    _ = width;
    _ = height;
    _ = format;
    _ = typ;
    _ = pixels;
}

fn ext_glTextureParameteri(texture: GLuint, pname: GLenum, param: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (findTexture(texture)) |t| {
        switch (pname) {
            GL_TEXTURE_MIN_FILTER => t.min_filter = param,
            GL_TEXTURE_MAG_FILTER => t.mag_filter = param,
            GL_TEXTURE_WRAP_S => t.wrap_s = param,
            GL_TEXTURE_WRAP_T => t.wrap_t = param,
            else => {},
        }
    }
}

fn ext_glBindImageTexture(unit: GLuint, texture: GLuint, level: GLint, layered: GLboolean, layer: GLint, access: GLenum, format: GLenum) callconv(win_cc) void {
    _ = unit;
    _ = texture;
    _ = level;
    _ = layered;
    _ = layer;
    _ = access;
    _ = format;
}

fn ext_glGenSamplers(n: GLsizei, samplers: ?[*]GLuint) callconv(win_cc) void {
    if (n <= 0) return;
    const out = samplers orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const count: usize = @intCast(n);
    for (0..count) |i| {
        const id = g_next_sampler_id;
        g_next_sampler_id += 1;
        out[i] = id;
        for (&g_samplers) |*s| {
            if (!s.used) {
                s.* = .{ .used = true, .id = id };
                break;
            }
        }
    }
}

fn ext_glDeleteSamplers(n: GLsizei, samplers: ?[*]const GLuint) callconv(win_cc) void {
    if (n <= 0) return;
    const ids = samplers orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const count: usize = @intCast(n);
    for (0..count) |i| {
        for (&g_samplers) |*s| {
            if (s.used and s.id == ids[i]) s.* = .{};
        }
    }
}

fn ext_glIsSampler(sampler: GLuint) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_samplers) |*s| {
        if (s.used and s.id == sampler) return GL_TRUE;
    }
    return GL_FALSE;
}

fn ext_glBindSampler(unit: GLuint, sampler: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (unit < MAX_TEX_UNITS) activeState().bound_samplers[unit] = sampler;
}

fn ext_glSamplerParameteri(sampler: GLuint, pname: GLenum, param: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_samplers) |*s| {
        if (s.used and s.id == sampler) {
            switch (pname) {
                GL_TEXTURE_MIN_FILTER => s.min_filter = param,
                GL_TEXTURE_MAG_FILTER => s.mag_filter = param,
                GL_TEXTURE_WRAP_S => s.wrap_s = param,
                GL_TEXTURE_WRAP_T => s.wrap_t = param,
                GL_TEXTURE_WRAP_R => s.wrap_r = param,
                else => {},
            }
            return;
        }
    }
}

fn ext_glSamplerParameterf(sampler: GLuint, pname: GLenum, param: GLfloat) callconv(win_cc) void {
    ext_glSamplerParameteri(sampler, pname, @intFromFloat(param));
}

// --- Framebuffers & Renderbuffers ---
fn ext_glGenFramebuffers(n: GLsizei, framebuffers: ?[*]GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (n < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const out = framebuffers orelse return;
    const count: usize = @intCast(n);
    for (0..count) |i| {
        const id = g_next_fbo_id;
        g_next_fbo_id += 1;
        out[i] = id;
        for (&g_fbos) |*f| {
            if (!f.used) {
                f.* = .{ .used = true, .id = id };
                break;
            }
        }
    }
}

fn ext_glCreateFramebuffers(n: GLsizei, framebuffers: ?[*]GLuint) callconv(win_cc) void {
    ext_glGenFramebuffers(n, framebuffers);
}

fn ext_glBindFramebuffer(target: GLenum, framebuffer: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    switch (target) {
        GL_FRAMEBUFFER => {
            st.bound_draw_fbo = framebuffer;
            st.bound_read_fbo = framebuffer;
        },
        GL_DRAW_FRAMEBUFFER => st.bound_draw_fbo = framebuffer,
        GL_READ_FRAMEBUFFER => st.bound_read_fbo = framebuffer,
        else => {
            st.setError(GL_INVALID_ENUM);
            return;
        },
    }
}

fn ext_glDeleteFramebuffers(n: GLsizei, framebuffers: ?[*]const GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    if (n < 0) {
        st.setError(GL_INVALID_VALUE);
        return;
    }
    const ids = framebuffers orelse return;
    const count: usize = @intCast(n);
    for (0..count) |i| {
        if (findFbo(ids[i])) |f| f.* = .{};
        if (st.bound_draw_fbo == ids[i]) st.bound_draw_fbo = 0;
        if (st.bound_read_fbo == ids[i]) st.bound_read_fbo = 0;
    }
}

fn ext_glIsFramebuffer(framebuffer: GLuint) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    return if (findFbo(framebuffer) != null) GL_TRUE else GL_FALSE;
}

fn attachToFbo(f: *FboObj, attachment: GLenum, obj_type: GLenum, obj_id: GLuint, level: GLint) void {
    const att = FboAttachment{ .obj_type = if (obj_id != 0) obj_type else 0, .obj_id = obj_id, .level = level };
    if (attachment >= 0x8CE0 and attachment < 0x8CE0 + MAX_COLOR_ATTACHMENTS) {
        f.color[attachment - 0x8CE0] = att;
    } else if (attachment == 0x8D00) { // GL_DEPTH_ATTACHMENT
        f.depth = att;
    } else if (attachment == 0x8D20) { // GL_STENCIL_ATTACHMENT
        f.stencil = att;
    } else if (attachment == 0x821A) { // GL_DEPTH_STENCIL_ATTACHMENT
        f.depth = att;
        f.stencil = att;
    }
}

fn fboForTarget(st: *GlState, target: GLenum) ?*FboObj {
    const id = switch (target) {
        GL_FRAMEBUFFER, GL_DRAW_FRAMEBUFFER => st.bound_draw_fbo,
        GL_READ_FRAMEBUFFER => st.bound_read_fbo,
        else => return null,
    };
    return findFbo(id);
}

fn ext_glFramebufferTexture2D(target: GLenum, attachment: GLenum, textarget: GLenum, texture: GLuint, level: GLint) callconv(win_cc) void {
    _ = textarget;
    g_lock.lock();
    defer g_lock.unlock();
    const f = fboForTarget(activeState(), target) orelse {
        activeState().setError(GL_INVALID_OPERATION);
        return;
    };
    attachToFbo(f, attachment, GL_TEXTURE, texture, level);
}

fn ext_glFramebufferTexture(target: GLenum, attachment: GLenum, texture: GLuint, level: GLint) callconv(win_cc) void {
    ext_glFramebufferTexture2D(target, attachment, GL_TEXTURE_2D, texture, level);
}

fn ext_glFramebufferTexture1D(target: GLenum, attachment: GLenum, textarget: GLenum, texture: GLuint, level: GLint) callconv(win_cc) void {
    ext_glFramebufferTexture2D(target, attachment, textarget, texture, level);
}

fn ext_glFramebufferTexture3D(target: GLenum, attachment: GLenum, textarget: GLenum, texture: GLuint, level: GLint, zoffset: GLint) callconv(win_cc) void {
    _ = zoffset;
    ext_glFramebufferTexture2D(target, attachment, textarget, texture, level);
}

fn ext_glFramebufferTextureLayer(target: GLenum, attachment: GLenum, texture: GLuint, level: GLint, layer: GLint) callconv(win_cc) void {
    _ = layer;
    ext_glFramebufferTexture2D(target, attachment, GL_TEXTURE_2D_ARRAY, texture, level);
}

fn ext_glNamedFramebufferTexture(framebuffer: GLuint, attachment: GLenum, texture: GLuint, level: GLint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const f = findFbo(framebuffer) orelse return;
    attachToFbo(f, attachment, GL_TEXTURE, texture, level);
}

fn ext_glFramebufferRenderbuffer(target: GLenum, attachment: GLenum, rbo_target: GLenum, renderbuffer: GLuint) callconv(win_cc) void {
    _ = rbo_target;
    g_lock.lock();
    defer g_lock.unlock();
    const f = fboForTarget(activeState(), target) orelse {
        activeState().setError(GL_INVALID_OPERATION);
        return;
    };
    attachToFbo(f, attachment, GL_RENDERBUFFER, renderbuffer, 0);
}

fn ext_glNamedFramebufferRenderbuffer(framebuffer: GLuint, attachment: GLenum, rbo_target: GLenum, renderbuffer: GLuint) callconv(win_cc) void {
    _ = rbo_target;
    g_lock.lock();
    defer g_lock.unlock();
    const f = findFbo(framebuffer) orelse return;
    attachToFbo(f, attachment, GL_RENDERBUFFER, renderbuffer, 0);
}

fn checkFboStatusObj(f: *const FboObj) GLenum {
    for (f.color) |c| {
        if (c.obj_id != 0) return GL_FRAMEBUFFER_COMPLETE;
    }
    if (f.depth.obj_id != 0 or f.stencil.obj_id != 0) return GL_FRAMEBUFFER_COMPLETE;
    return GL_FRAMEBUFFER_INCOMPLETE_MISSING_ATTACHMENT;
}

fn ext_glCheckFramebufferStatus(target: GLenum) callconv(win_cc) GLenum {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const id = switch (target) {
        GL_FRAMEBUFFER, GL_DRAW_FRAMEBUFFER => st.bound_draw_fbo,
        GL_READ_FRAMEBUFFER => st.bound_read_fbo,
        else => {
            st.setError(GL_INVALID_ENUM);
            return 0;
        },
    };
    if (id == 0) return GL_FRAMEBUFFER_COMPLETE;
    const f = findFbo(id) orelse return GL_FRAMEBUFFER_UNDEFINED;
    return checkFboStatusObj(f);
}

fn ext_glCheckNamedFramebufferStatus(framebuffer: GLuint, target: GLenum) callconv(win_cc) GLenum {
    _ = target;
    g_lock.lock();
    defer g_lock.unlock();
    if (framebuffer == 0) return GL_FRAMEBUFFER_COMPLETE;
    const f = findFbo(framebuffer) orelse return GL_FRAMEBUFFER_UNDEFINED;
    return checkFboStatusObj(f);
}

fn ext_glBlitFramebuffer(sx0: GLint, sy0: GLint, sx1: GLint, sy1: GLint, dx0: GLint, dy0: GLint, dx1: GLint, dy1: GLint, mask: GLbitfield, filter: GLenum) callconv(win_cc) void {
    _ = sx0;
    _ = sy0;
    _ = sx1;
    _ = sy1;
    _ = dx0;
    _ = dy0;
    _ = dx1;
    _ = dy1;
    _ = mask;
    _ = filter;
}

fn ext_glDrawBuffers(n: GLsizei, bufs: ?[*]const GLenum) callconv(win_cc) void {
    if (n <= 0) return;
    const arr = bufs orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    if (findFbo(activeState().bound_draw_fbo)) |f| {
        const cnt: usize = @min(@as(usize, @intCast(n)), MAX_COLOR_ATTACHMENTS);
        f.draw_buffers_count = cnt;
        for (0..cnt) |i| f.draw_buffers[i] = arr[i];
    }
}

fn ext_glInvalidateFramebuffer(target: GLenum, num_attachments: GLsizei, attachments: ?[*]const GLenum) callconv(win_cc) void {
    _ = target;
    _ = num_attachments;
    _ = attachments;
}

fn ext_glClearBufferfv(buffer: GLenum, drawbuffer: GLint, value: ?[*]const GLfloat) callconv(win_cc) void {
    _ = buffer;
    _ = drawbuffer;
    _ = value;
}
fn ext_glClearBufferiv(buffer: GLenum, drawbuffer: GLint, value: ?[*]const GLint) callconv(win_cc) void {
    _ = buffer;
    _ = drawbuffer;
    _ = value;
}
fn ext_glClearBufferuiv(buffer: GLenum, drawbuffer: GLint, value: ?[*]const GLuint) callconv(win_cc) void {
    _ = buffer;
    _ = drawbuffer;
    _ = value;
}
fn ext_glClearBufferfi(buffer: GLenum, drawbuffer: GLint, depth: GLfloat, stencil: GLint) callconv(win_cc) void {
    _ = buffer;
    _ = drawbuffer;
    _ = depth;
    _ = stencil;
}

fn ext_glGenRenderbuffers(n: GLsizei, rbos: ?[*]GLuint) callconv(win_cc) void {
    if (n <= 0) return;
    const out = rbos orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const count: usize = @intCast(n);
    for (0..count) |i| {
        const id = g_next_rbo_id;
        g_next_rbo_id += 1;
        out[i] = id;
        for (&g_rbos) |*r| {
            if (!r.used) {
                r.* = .{ .used = true, .id = id };
                break;
            }
        }
    }
}

fn ext_glBindRenderbuffer(target: GLenum, rbo: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    if (target != GL_RENDERBUFFER) {
        activeState().setError(GL_INVALID_ENUM);
        return;
    }
    activeState().bound_rbo = rbo;
}

fn ext_glDeleteRenderbuffers(n: GLsizei, rbos: ?[*]const GLuint) callconv(win_cc) void {
    if (n <= 0) return;
    const ids = rbos orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    const count: usize = @intCast(n);
    for (0..count) |i| {
        if (findRbo(ids[i])) |r| r.* = .{};
        if (st.bound_rbo == ids[i]) st.bound_rbo = 0;
    }
}

fn ext_glIsRenderbuffer(rbo: GLuint) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    return if (findRbo(rbo) != null) GL_TRUE else GL_FALSE;
}

fn ext_glRenderbufferStorage(target: GLenum, internalformat: GLenum, width: GLsizei, height: GLsizei) callconv(win_cc) void {
    ext_glRenderbufferStorageMultisample(target, 0, internalformat, width, height);
}

fn ext_glRenderbufferStorageMultisample(target: GLenum, samples: GLsizei, internalformat: GLenum, width: GLsizei, height: GLsizei) callconv(win_cc) void {
    _ = target;
    g_lock.lock();
    defer g_lock.unlock();
    if (findRbo(activeState().bound_rbo)) |r| {
        r.internal_format = internalformat;
        r.width = width;
        r.height = height;
        r.samples = samples;
    }
}

fn ext_glGetRenderbufferParameteriv(target: GLenum, pname: GLenum, params: ?[*]GLint) callconv(win_cc) void {
    _ = target;
    const out = params orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    if (findRbo(activeState().bound_rbo)) |r| {
        out[0] = switch (pname) {
            0x8D42 => r.width,
            0x8D43 => r.height,
            0x8D44 => @intCast(r.internal_format),
            0x8CAB => r.samples,
            else => 0,
        };
    } else {
        out[0] = 0;
    }
}

// --- Instanced & Modern Drawing ---
fn ext_glDrawArraysInstanced(mode: GLenum, first: GLint, count: GLsizei, instancecount: GLsizei) callconv(win_cc) void {
    if (instancecount < 0) {
        g_lock.lock();
        activeState().setError(GL_INVALID_VALUE);
        g_lock.unlock();
        return;
    }
    glDrawArrays(mode, first, count);
}

fn ext_glDrawArraysInstancedBaseInstance(mode: GLenum, first: GLint, count: GLsizei, instancecount: GLsizei, baseinstance: GLuint) callconv(win_cc) void {
    _ = baseinstance;
    ext_glDrawArraysInstanced(mode, first, count, instancecount);
}

fn ext_glDrawElementsInstanced(mode: GLenum, count: GLsizei, typ: GLenum, indices: ?*const anyopaque, instancecount: GLsizei) callconv(win_cc) void {
    if (instancecount < 0) {
        g_lock.lock();
        activeState().setError(GL_INVALID_VALUE);
        g_lock.unlock();
        return;
    }
    glDrawElements(mode, count, typ, indices);
}

fn ext_glDrawElementsBaseVertex(mode: GLenum, count: GLsizei, typ: GLenum, indices: ?*const anyopaque, basevertex: GLint) callconv(win_cc) void {
    _ = basevertex;
    glDrawElements(mode, count, typ, indices);
}

fn ext_glDrawElementsInstancedBaseVertex(mode: GLenum, count: GLsizei, typ: GLenum, indices: ?*const anyopaque, instancecount: GLsizei, basevertex: GLint) callconv(win_cc) void {
    _ = basevertex;
    ext_glDrawElementsInstanced(mode, count, typ, indices, instancecount);
}

fn ext_glDrawElementsInstancedBaseVertexBaseInstance(mode: GLenum, count: GLsizei, typ: GLenum, indices: ?*const anyopaque, instancecount: GLsizei, basevertex: GLint, baseinstance: GLuint) callconv(win_cc) void {
    _ = basevertex;
    _ = baseinstance;
    ext_glDrawElementsInstanced(mode, count, typ, indices, instancecount);
}

fn ext_glDrawRangeElements(mode: GLenum, start: GLuint, end: GLuint, count: GLsizei, typ: GLenum, indices: ?*const anyopaque) callconv(win_cc) void {
    _ = start;
    _ = end;
    glDrawElements(mode, count, typ, indices);
}

fn ext_glMultiDrawArrays(mode: GLenum, first: ?[*]const GLint, count: ?[*]const GLsizei, drawcount: GLsizei) callconv(win_cc) void {
    _ = first;
    _ = count;
    if (drawcount > 0) glDrawArrays(mode, 0, 1);
}

fn ext_glMultiDrawElements(mode: GLenum, count: ?[*]const GLsizei, typ: GLenum, indices: ?[*]const ?*const anyopaque, drawcount: GLsizei) callconv(win_cc) void {
    _ = count;
    _ = indices;
    if (drawcount > 0) glDrawElements(mode, 1, typ, null);
}

fn ext_glDrawArraysIndirect(mode: GLenum, indirect: ?*const anyopaque) callconv(win_cc) void {
    _ = indirect;
    glDrawArrays(mode, 0, 1);
}

fn ext_glDrawElementsIndirect(mode: GLenum, typ: GLenum, indirect: ?*const anyopaque) callconv(win_cc) void {
    _ = indirect;
    glDrawElements(mode, 1, typ, null);
}

fn ext_glPrimitiveRestartIndex(index: GLuint) callconv(win_cc) void {
    _ = index;
}

// --- Blend / Stencil / Indexed State / Queries / Sync / Debug ---
fn ext_glBlendFuncSeparate(src_rgb: GLenum, dst_rgb: GLenum, src_a: GLenum, dst_a: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    st.blend_src_rgb = src_rgb;
    st.blend_dst_rgb = dst_rgb;
    st.blend_src_alpha = src_a;
    st.blend_dst_alpha = dst_a;
}

fn ext_glBlendEquation(mode: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    st.blend_eq_rgb = mode;
    st.blend_eq_alpha = mode;
}

fn ext_glBlendEquationSeparate(mode_rgb: GLenum, mode_alpha: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    const st = activeState();
    st.blend_eq_rgb = mode_rgb;
    st.blend_eq_alpha = mode_alpha;
}

fn ext_glBlendColor(r: GLfloat, g: GLfloat, b: GLfloat, a: GLfloat) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    activeState().blend_color = .{ r, g, b, a };
}

fn ext_glBlendFunci(buf: GLuint, src: GLenum, dst: GLenum) callconv(win_cc) void {
    _ = buf;
    glBlendFunc(src, dst);
}
fn ext_glBlendFuncSeparatei(buf: GLuint, sr: GLenum, dr: GLenum, sa: GLenum, da: GLenum) callconv(win_cc) void {
    _ = buf;
    ext_glBlendFuncSeparate(sr, dr, sa, da);
}
fn ext_glBlendEquationi(buf: GLuint, mode: GLenum) callconv(win_cc) void {
    _ = buf;
    ext_glBlendEquation(mode);
}
fn ext_glBlendEquationSeparatei(buf: GLuint, mr: GLenum, ma: GLenum) callconv(win_cc) void {
    _ = buf;
    ext_glBlendEquationSeparate(mr, ma);
}
fn ext_glColorMaski(buf: GLuint, r: GLboolean, g: GLboolean, b: GLboolean, a: GLboolean) callconv(win_cc) void {
    _ = buf;
    glColorMask(r, g, b, a);
}
fn ext_glEnablei(cap: GLenum, index: GLuint) callconv(win_cc) void {
    _ = index;
    glEnable(cap);
}
fn ext_glDisablei(cap: GLenum, index: GLuint) callconv(win_cc) void {
    _ = index;
    glDisable(cap);
}
fn ext_glIsEnabledi(cap: GLenum, index: GLuint) callconv(win_cc) GLboolean {
    _ = index;
    return glIsEnabled(cap);
}
fn ext_glStencilFuncSeparate(face: GLenum, func: GLenum, ref: GLint, mask: GLuint) callconv(win_cc) void {
    _ = face;
    glStencilFunc(func, ref, mask);
}
fn ext_glStencilOpSeparate(face: GLenum, sfail: GLenum, dpfail: GLenum, dppass: GLenum) callconv(win_cc) void {
    _ = face;
    glStencilOp(sfail, dpfail, dppass);
}
fn ext_glStencilMaskSeparate(face: GLenum, mask: GLuint) callconv(win_cc) void {
    _ = face;
    glStencilMask(mask);
}
fn ext_glSampleCoverage(value: GLfloat, invert: GLboolean) callconv(win_cc) void {
    _ = value;
    _ = invert;
}
fn ext_glClampColor(target: GLenum, clamp: GLenum) callconv(win_cc) void {
    _ = target;
    _ = clamp;
}
fn ext_glDepthRangef(n: GLfloat, f: GLfloat) callconv(win_cc) void {
    glDepthRange(@floatCast(n), @floatCast(f));
}
fn ext_glClearDepthf(d: GLfloat) callconv(win_cc) void {
    glClearDepth(@floatCast(d));
}
fn ext_glClipControl(origin: GLenum, depth: GLenum) callconv(win_cc) void {
    _ = origin;
    _ = depth;
}
fn ext_glPatchParameteri(pname: GLenum, value: GLint) callconv(win_cc) void {
    _ = pname;
    _ = value;
}
fn ext_glProvokingVertex(mode: GLenum) callconv(win_cc) void {
    _ = mode;
}

fn ext_glGetStringi(name: GLenum, index: GLuint) callconv(win_cc) ?[*:0]const u8 {
    if (name == GL_EXTENSIONS) {
        if (index < EXTENSIONS_LIST.len) return EXTENSIONS_LIST[index];
        g_lock.lock();
        activeState().setError(GL_INVALID_VALUE);
        g_lock.unlock();
        return null;
    }
    g_lock.lock();
    activeState().setError(GL_INVALID_ENUM);
    g_lock.unlock();
    return null;
}

fn ext_glGetIntegeri_v(target: GLenum, index: GLuint, data: ?[*]GLint) callconv(win_cc) void {
    _ = index;
    glGetIntegerv(target, data);
}

fn ext_glGetInteger64v(pname: GLenum, data: ?[*]GLint64) callconv(win_cc) void {
    const out = data orelse return;
    var tmp: [16]GLint = @splat(0);
    glGetIntegerv(pname, &tmp);
    out[0] = tmp[0];
}

fn ext_glGetInteger64i_v(target: GLenum, index: GLuint, data: ?[*]GLint64) callconv(win_cc) void {
    _ = index;
    ext_glGetInteger64v(target, data);
}

fn ext_glGetBooleani_v(target: GLenum, index: GLuint, data: ?[*]GLboolean) callconv(win_cc) void {
    _ = index;
    glGetBooleanv(target, data);
}

// Queries
fn ext_glGenQueries(n: GLsizei, ids: ?[*]GLuint) callconv(win_cc) void {
    if (n <= 0) return;
    const out = ids orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const count: usize = @intCast(n);
    for (0..count) |i| {
        const id = g_next_query_id;
        g_next_query_id += 1;
        out[i] = id;
        for (&g_queries) |*q| {
            if (!q.used) {
                q.* = .{ .used = true, .id = id };
                break;
            }
        }
    }
}

fn ext_glDeleteQueries(n: GLsizei, ids: ?[*]const GLuint) callconv(win_cc) void {
    if (n <= 0) return;
    const arr = ids orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const count: usize = @intCast(n);
    for (0..count) |i| {
        for (&g_queries) |*q| {
            if (q.used and q.id == arr[i]) q.* = .{};
        }
    }
}

fn ext_glIsQuery(id: GLuint) callconv(win_cc) GLboolean {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_queries) |*q| {
        if (q.used and q.id == id) return GL_TRUE;
    }
    return GL_FALSE;
}

fn ext_glBeginQuery(target: GLenum, id: GLuint) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_queries) |*q| {
        if (q.used and q.id == id) {
            q.target = target;
            q.active = true;
            return;
        }
    }
}

fn ext_glEndQuery(target: GLenum) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_queries) |*q| {
        if (q.used and q.active and q.target == target) {
            q.active = false;
            return;
        }
    }
}

fn ext_glGetQueryObjectiv(id: GLuint, pname: GLenum, params: ?[*]GLint) callconv(win_cc) void {
    const out = params orelse return;
    _ = id;
    out[0] = if (pname == 0x8867) 1 else 1; // GL_QUERY_RESULT_AVAILABLE / GL_QUERY_RESULT
}

fn ext_glGetQueryObjectuiv(id: GLuint, pname: GLenum, params: ?[*]GLuint) callconv(win_cc) void {
    const out = params orelse return;
    _ = id;
    _ = pname;
    out[0] = 1;
}

fn ext_glGetQueryObjectui64v(id: GLuint, pname: GLenum, params: ?[*]GLuint64) callconv(win_cc) void {
    const out = params orelse return;
    _ = id;
    _ = pname;
    out[0] = 1;
}

fn ext_glQueryCounter(id: GLuint, target: GLenum) callconv(win_cc) void {
    _ = id;
    _ = target;
}

// Sync objects
fn ext_glFenceSync(condition: GLenum, flags: GLbitfield) callconv(win_cc) GLsync {
    _ = condition;
    _ = flags;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_syncs) |*s| {
        if (!s.used) {
            s.* = .{ .used = true, .signaled = true };
            return @ptrCast(s);
        }
    }
    return null;
}

fn ext_glIsSync(sync: GLsync) callconv(win_cc) GLboolean {
    return if (sync != null) GL_TRUE else GL_FALSE;
}

fn ext_glDeleteSync(sync: GLsync) callconv(win_cc) void {
    const p = sync orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    const s: *SyncObj = @ptrCast(@alignCast(p));
    s.* = .{};
}

fn ext_glClientWaitSync(sync: GLsync, flags: GLbitfield, timeout: GLuint64) callconv(win_cc) GLenum {
    _ = sync;
    _ = flags;
    _ = timeout;
    return GL_ALREADY_SIGNALED;
}

fn ext_glWaitSync(sync: GLsync, flags: GLbitfield, timeout: GLuint64) callconv(win_cc) void {
    _ = sync;
    _ = flags;
    _ = timeout;
}

fn ext_glGetSynciv(sync: GLsync, pname: GLenum, buf_size: GLsizei, length: ?*GLsizei, values: ?[*]GLint) callconv(win_cc) void {
    _ = sync;
    if (buf_size <= 0) return;
    if (length) |l| l.* = 1;
    if (values) |v| {
        v[0] = switch (pname) {
            GL_SYNC_STATUS => GL_SIGNALED,
            GL_OBJECT_TYPE => GL_SYNC_FENCE,
            else => 0,
        };
    }
}

// Debug & Labels
fn ext_glDebugMessageCallback(cb: ?*const anyopaque, user_param: ?*const anyopaque) callconv(win_cc) void {
    _ = cb;
    _ = user_param;
}
fn ext_glDebugMessageControl(source: GLenum, typ: GLenum, severity: GLenum, count: GLsizei, ids: ?[*]const GLuint, enabled: GLboolean) callconv(win_cc) void {
    _ = source;
    _ = typ;
    _ = severity;
    _ = count;
    _ = ids;
    _ = enabled;
}
fn ext_glDebugMessageInsert(source: GLenum, typ: GLenum, id: GLuint, severity: GLenum, length: GLsizei, buf: ?[*]const GLchar) callconv(win_cc) void {
    _ = source;
    _ = typ;
    _ = id;
    _ = severity;
    _ = length;
    _ = buf;
}
fn ext_glPushDebugGroup(source: GLenum, id: GLuint, length: GLsizei, message: ?[*]const GLchar) callconv(win_cc) void {
    _ = source;
    _ = id;
    _ = length;
    _ = message;
}
fn ext_glPopDebugGroup() callconv(win_cc) void {}
fn ext_glObjectLabel(identifier: GLenum, name: GLuint, length: GLsizei, label: ?[*]const GLchar) callconv(win_cc) void {
    _ = identifier;
    _ = name;
    _ = length;
    _ = label;
}

// Transform feedback & Program pipelines
fn ext_glGenTransformFeedbacks(n: GLsizei, ids: ?[*]GLuint) callconv(win_cc) void {
    if (n <= 0) return;
    const out = ids orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    for (0..@as(usize, @intCast(n))) |i| {
        out[i] = g_next_xfb_id;
        g_next_xfb_id += 1;
    }
}
fn ext_glDeleteTransformFeedbacks(n: GLsizei, ids: ?[*]const GLuint) callconv(win_cc) void {
    _ = n;
    _ = ids;
}
fn ext_glBindTransformFeedback(target: GLenum, id: GLuint) callconv(win_cc) void {
    _ = target;
    _ = id;
}
fn ext_glBeginTransformFeedback(primitive_mode: GLenum) callconv(win_cc) void {
    _ = primitive_mode;
}
fn ext_glEndTransformFeedback() callconv(win_cc) void {}
fn ext_glTransformFeedbackVaryings(program: GLuint, count: GLsizei, varyings: ?[*]const ?[*:0]const GLchar, buffer_mode: GLenum) callconv(win_cc) void {
    _ = program;
    _ = count;
    _ = varyings;
    _ = buffer_mode;
}
fn ext_glGenProgramPipelines(n: GLsizei, pipelines: ?[*]GLuint) callconv(win_cc) void {
    if (n <= 0) return;
    const out = pipelines orelse return;
    g_lock.lock();
    defer g_lock.unlock();
    for (0..@as(usize, @intCast(n))) |i| {
        out[i] = g_next_pipeline_id;
        g_next_pipeline_id += 1;
    }
}
fn ext_glDeleteProgramPipelines(n: GLsizei, pipelines: ?[*]const GLuint) callconv(win_cc) void {
    _ = n;
    _ = pipelines;
}
fn ext_glBindProgramPipeline(pipeline: GLuint) callconv(win_cc) void {
    _ = pipeline;
}
fn ext_glUseProgramStages(pipeline: GLuint, stages: GLbitfield, program: GLuint) callconv(win_cc) void {
    _ = pipeline;
    _ = stages;
    _ = program;
}

// --- WGL Extensions ---
fn ext_wglCreateContextAttribsARB(hdc: usize, share_ctx: usize, attrib_list: ?[*]const i32) callconv(win_cc) usize {
    const h = wglCreateContext(hdc);
    if (h == 0) return 0;
    if (share_ctx != 0) _ = wglShareLists(share_ctx, h);
    if (attrib_list) |attrs| {
        g_lock.lock();
        defer g_lock.unlock();
        if (findContext(h)) |c| {
            var i: usize = 0;
            while (i < 64 and attrs[i] != 0) : (i += 2) {
                const key = attrs[i];
                const val = attrs[i + 1];
                switch (key) {
                    WGL_CONTEXT_MAJOR_VERSION_ARB => c.state.major_version = val,
                    WGL_CONTEXT_MINOR_VERSION_ARB => c.state.minor_version = val,
                    WGL_CONTEXT_FLAGS_ARB => c.state.context_flags = val,
                    WGL_CONTEXT_PROFILE_MASK_ARB => c.state.profile_mask = val,
                    else => {},
                }
            }
        }
    }
    return h;
}

fn ext_wglChoosePixelFormatARB(
    hdc: usize,
    piAttribIList: ?[*]const i32,
    pfAttribFList: ?[*]const f32,
    nMaxFormats: u32,
    piFormats: ?[*]i32,
    nNumFormats: ?*u32,
) callconv(win_cc) i32 {
    _ = piAttribIList;
    _ = pfAttribFList;
    if (hdc == 0) return 0;
    const count: u32 = @min(nMaxFormats, @as(u32, @intCast(STANDARD_PFDS.len)));
    if (piFormats) |out| {
        for (0..count) |i| out[i] = @intCast(i + 1);
    }
    if (nNumFormats) |n| n.* = count;
    return 1;
}

fn ext_wglGetPixelFormatAttribivARB(
    hdc: usize,
    iPixelFormat: i32,
    iLayerPlane: i32,
    nAttributes: u32,
    piAttributes: ?[*]const i32,
    piValues: ?[*]i32,
) callconv(win_cc) i32 {
    _ = hdc;
    _ = iLayerPlane;
    if (iPixelFormat < 1 or iPixelFormat > @as(i32, @intCast(STANDARD_PFDS.len))) return 0;
    const attrs = piAttributes orelse return 0;
    const vals = piValues orelse return 0;
    const pfd = STANDARD_PFDS[@intCast(iPixelFormat - 1)];
    for (0..nAttributes) |i| {
        vals[i] = switch (attrs[i]) {
            0x2001 => 1, // WGL_DRAW_TO_WINDOW_ARB
            0x2010 => 1, // WGL_SUPPORT_OPENGL_ARB
            0x2011 => if ((pfd.dwFlags & PFD_DOUBLEBUFFER) != 0) 1 else 0, // WGL_DOUBLE_BUFFER_ARB
            0x2014 => pfd.cColorBits,
            0x2015 => pfd.cRedBits,
            0x2017 => pfd.cGreenBits,
            0x2019 => pfd.cBlueBits,
            0x201B => pfd.cAlphaBits,
            0x2022 => pfd.cDepthBits,
            0x2023 => pfd.cStencilBits,
            else => 0,
        };
    }
    return 1;
}

fn ext_wglSwapIntervalEXT(interval: i32) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    g_global_swap_interval = interval;
    if (findContext(g_current_ctx)) |c| c.swap_interval = interval;
    return 1;
}

fn ext_wglGetSwapIntervalEXT() callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    if (findContext(g_current_ctx)) |c| return c.swap_interval;
    return g_global_swap_interval;
}

fn ext_wglGetExtensionsStringARB(hdc: usize) callconv(win_cc) [*:0]const u8 {
    _ = hdc;
    return WGL_EXTENSIONS_STR;
}

fn ext_wglGetExtensionsStringEXT() callconv(win_cc) [*:0]const u8 {
    return WGL_EXTENSIONS_STR;
}

fn ext_wglMakeContextCurrentARB(hDrawDC: usize, hReadDC: usize, hglrc: usize) callconv(win_cc) i32 {
    const res = wglMakeCurrent(hDrawDC, hglrc);
    if (res != 0) {
        g_lock.lock();
        g_current_read_dc = hReadDC;
        g_lock.unlock();
    }
    return res;
}

fn ext_wglGetCurrentReadDCARB() callconv(win_cc) usize {
    g_lock.lock();
    defer g_lock.unlock();
    return g_current_read_dc;
}

// ============================================================================
// wglGetProcAddress Symbol Dispatch Table (190+ GL 1.2-4.6 / ARB / EXT / WGL)
// ============================================================================

const ProcEntry = struct {
    name: []const u8,
    ptr: *const anyopaque,
};

fn fnPtr(comptime f: anytype) *const anyopaque {
    return @ptrCast(&f);
}

const PROC_TABLE = [_]ProcEntry{
    // Buffers (core + DSA + ARB)
    .{ .name = "glGenBuffers", .ptr = fnPtr(ext_glGenBuffers) },
    .{ .name = "glCreateBuffers", .ptr = fnPtr(ext_glCreateBuffers) },
    .{ .name = "glBindBuffer", .ptr = fnPtr(ext_glBindBuffer) },
    .{ .name = "glBindBufferBase", .ptr = fnPtr(ext_glBindBufferBase) },
    .{ .name = "glBindBufferRange", .ptr = fnPtr(ext_glBindBufferRange) },
    .{ .name = "glBufferData", .ptr = fnPtr(ext_glBufferData) },
    .{ .name = "glNamedBufferData", .ptr = fnPtr(ext_glNamedBufferData) },
    .{ .name = "glBufferStorage", .ptr = fnPtr(ext_glBufferStorage) },
    .{ .name = "glNamedBufferStorage", .ptr = fnPtr(ext_glNamedBufferStorage) },
    .{ .name = "glBufferSubData", .ptr = fnPtr(ext_glBufferSubData) },
    .{ .name = "glNamedBufferSubData", .ptr = fnPtr(ext_glNamedBufferSubData) },
    .{ .name = "glGetBufferSubData", .ptr = fnPtr(ext_glGetBufferSubData) },
    .{ .name = "glCopyBufferSubData", .ptr = fnPtr(ext_glCopyBufferSubData) },
    .{ .name = "glDeleteBuffers", .ptr = fnPtr(ext_glDeleteBuffers) },
    .{ .name = "glIsBuffer", .ptr = fnPtr(ext_glIsBuffer) },
    .{ .name = "glMapBuffer", .ptr = fnPtr(ext_glMapBuffer) },
    .{ .name = "glMapBufferRange", .ptr = fnPtr(ext_glMapBufferRange) },
    .{ .name = "glUnmapBuffer", .ptr = fnPtr(ext_glUnmapBuffer) },
    .{ .name = "glFlushMappedBufferRange", .ptr = fnPtr(ext_glFlushMappedBufferRange) },
    .{ .name = "glGetBufferParameteriv", .ptr = fnPtr(ext_glGetBufferParameteriv) },
    .{ .name = "glClearBufferData", .ptr = fnPtr(ext_glClearBufferData) },
    .{ .name = "glClearBufferSubData", .ptr = fnPtr(ext_glClearBufferSubData) },
    .{ .name = "glGenBuffersARB", .ptr = fnPtr(ext_glGenBuffers) },
    .{ .name = "glBindBufferARB", .ptr = fnPtr(ext_glBindBuffer) },
    .{ .name = "glBufferDataARB", .ptr = fnPtr(ext_glBufferData) },
    .{ .name = "glBufferSubDataARB", .ptr = fnPtr(ext_glBufferSubData) },
    .{ .name = "glGetBufferSubDataARB", .ptr = fnPtr(ext_glGetBufferSubData) },
    .{ .name = "glDeleteBuffersARB", .ptr = fnPtr(ext_glDeleteBuffers) },
    .{ .name = "glIsBufferARB", .ptr = fnPtr(ext_glIsBuffer) },
    .{ .name = "glMapBufferARB", .ptr = fnPtr(ext_glMapBuffer) },
    .{ .name = "glUnmapBufferARB", .ptr = fnPtr(ext_glUnmapBuffer) },
    // VAOs & Vertex Attributes
    .{ .name = "glGenVertexArrays", .ptr = fnPtr(ext_glGenVertexArrays) },
    .{ .name = "glCreateVertexArrays", .ptr = fnPtr(ext_glCreateVertexArrays) },
    .{ .name = "glBindVertexArray", .ptr = fnPtr(ext_glBindVertexArray) },
    .{ .name = "glDeleteVertexArrays", .ptr = fnPtr(ext_glDeleteVertexArrays) },
    .{ .name = "glIsVertexArray", .ptr = fnPtr(ext_glIsVertexArray) },
    .{ .name = "glVertexAttribPointer", .ptr = fnPtr(ext_glVertexAttribPointer) },
    .{ .name = "glVertexAttribIPointer", .ptr = fnPtr(ext_glVertexAttribIPointer) },
    .{ .name = "glVertexAttribLPointer", .ptr = fnPtr(ext_glVertexAttribLPointer) },
    .{ .name = "glEnableVertexAttribArray", .ptr = fnPtr(ext_glEnableVertexAttribArray) },
    .{ .name = "glDisableVertexAttribArray", .ptr = fnPtr(ext_glDisableVertexAttribArray) },
    .{ .name = "glEnableVertexArrayAttrib", .ptr = fnPtr(ext_glEnableVertexArrayAttrib) },
    .{ .name = "glDisableVertexArrayAttrib", .ptr = fnPtr(ext_glDisableVertexArrayAttrib) },
    .{ .name = "glVertexAttribDivisor", .ptr = fnPtr(ext_glVertexAttribDivisor) },
    .{ .name = "glVertexAttribDivisorARB", .ptr = fnPtr(ext_glVertexAttribDivisor) },
    .{ .name = "glVertexAttrib1f", .ptr = fnPtr(ext_glVertexAttrib1f) },
    .{ .name = "glVertexAttrib2f", .ptr = fnPtr(ext_glVertexAttrib2f) },
    .{ .name = "glVertexAttrib3f", .ptr = fnPtr(ext_glVertexAttrib3f) },
    .{ .name = "glVertexAttrib4f", .ptr = fnPtr(ext_glVertexAttrib4f) },
    .{ .name = "glVertexAttrib4fv", .ptr = fnPtr(ext_glVertexAttrib4fv) },
    .{ .name = "glVertexAttribFormat", .ptr = fnPtr(ext_glVertexAttribFormat) },
    .{ .name = "glVertexAttribBinding", .ptr = fnPtr(ext_glVertexAttribBinding) },
    .{ .name = "glBindVertexBuffer", .ptr = fnPtr(ext_glBindVertexBuffer) },
    .{ .name = "glGetVertexAttribiv", .ptr = fnPtr(ext_glGetVertexAttribiv) },
    .{ .name = "glGetVertexAttribfv", .ptr = fnPtr(ext_glGetVertexAttribfv) },
    // Shaders & Programs
    .{ .name = "glCreateShader", .ptr = fnPtr(ext_glCreateShader) },
    .{ .name = "glShaderSource", .ptr = fnPtr(ext_glShaderSource) },
    .{ .name = "glCompileShader", .ptr = fnPtr(ext_glCompileShader) },
    .{ .name = "glGetShaderiv", .ptr = fnPtr(ext_glGetShaderiv) },
    .{ .name = "glGetShaderInfoLog", .ptr = fnPtr(ext_glGetShaderInfoLog) },
    .{ .name = "glGetShaderSource", .ptr = fnPtr(ext_glGetShaderSource) },
    .{ .name = "glDeleteShader", .ptr = fnPtr(ext_glDeleteShader) },
    .{ .name = "glIsShader", .ptr = fnPtr(ext_glIsShader) },
    .{ .name = "glReleaseShaderCompiler", .ptr = fnPtr(ext_glReleaseShaderCompiler) },
    .{ .name = "glShaderBinary", .ptr = fnPtr(ext_glShaderBinary) },
    .{ .name = "glCreateProgram", .ptr = fnPtr(ext_glCreateProgram) },
    .{ .name = "glAttachShader", .ptr = fnPtr(ext_glAttachShader) },
    .{ .name = "glDetachShader", .ptr = fnPtr(ext_glDetachShader) },
    .{ .name = "glLinkProgram", .ptr = fnPtr(ext_glLinkProgram) },
    .{ .name = "glValidateProgram", .ptr = fnPtr(ext_glValidateProgram) },
    .{ .name = "glUseProgram", .ptr = fnPtr(ext_glUseProgram) },
    .{ .name = "glDeleteProgram", .ptr = fnPtr(ext_glDeleteProgram) },
    .{ .name = "glIsProgram", .ptr = fnPtr(ext_glIsProgram) },
    .{ .name = "glGetProgramiv", .ptr = fnPtr(ext_glGetProgramiv) },
    .{ .name = "glGetProgramInfoLog", .ptr = fnPtr(ext_glGetProgramInfoLog) },
    .{ .name = "glGetAttachedShaders", .ptr = fnPtr(ext_glGetAttachedShaders) },
    .{ .name = "glBindAttribLocation", .ptr = fnPtr(ext_glBindAttribLocation) },
    .{ .name = "glGetAttribLocation", .ptr = fnPtr(ext_glGetAttribLocation) },
    .{ .name = "glGetActiveAttrib", .ptr = fnPtr(ext_glGetActiveAttrib) },
    .{ .name = "glGetActiveUniform", .ptr = fnPtr(ext_glGetActiveUniform) },
    .{ .name = "glBindFragDataLocation", .ptr = fnPtr(ext_glBindFragDataLocation) },
    .{ .name = "glGetFragDataLocation", .ptr = fnPtr(ext_glGetFragDataLocation) },
    .{ .name = "glGetUniformBlockIndex", .ptr = fnPtr(ext_glGetUniformBlockIndex) },
    .{ .name = "glUniformBlockBinding", .ptr = fnPtr(ext_glUniformBlockBinding) },
    .{ .name = "glGetActiveUniformBlockiv", .ptr = fnPtr(ext_glGetActiveUniformBlockiv) },
    .{ .name = "glGetProgramBinary", .ptr = fnPtr(ext_glGetProgramBinary) },
    .{ .name = "glProgramBinary", .ptr = fnPtr(ext_glProgramBinary) },
    .{ .name = "glProgramParameteri", .ptr = fnPtr(ext_glProgramParameteri) },
    .{ .name = "glDispatchCompute", .ptr = fnPtr(ext_glDispatchCompute) },
    .{ .name = "glDispatchComputeIndirect", .ptr = fnPtr(ext_glDispatchComputeIndirect) },
    .{ .name = "glMemoryBarrier", .ptr = fnPtr(ext_glMemoryBarrier) },
    .{ .name = "glMemoryBarrierByRegion", .ptr = fnPtr(ext_glMemoryBarrierByRegion) },
    // Uniforms
    .{ .name = "glGetUniformLocation", .ptr = fnPtr(ext_glGetUniformLocation) },
    .{ .name = "glUniform1i", .ptr = fnPtr(ext_glUniform1i) },
    .{ .name = "glUniform2i", .ptr = fnPtr(ext_glUniform2i) },
    .{ .name = "glUniform3i", .ptr = fnPtr(ext_glUniform3i) },
    .{ .name = "glUniform4i", .ptr = fnPtr(ext_glUniform4i) },
    .{ .name = "glUniform1ui", .ptr = fnPtr(ext_glUniform1ui) },
    .{ .name = "glUniform2ui", .ptr = fnPtr(ext_glUniform2ui) },
    .{ .name = "glUniform3ui", .ptr = fnPtr(ext_glUniform3ui) },
    .{ .name = "glUniform4ui", .ptr = fnPtr(ext_glUniform4ui) },
    .{ .name = "glUniform1f", .ptr = fnPtr(ext_glUniform1f) },
    .{ .name = "glUniform2f", .ptr = fnPtr(ext_glUniform2f) },
    .{ .name = "glUniform3f", .ptr = fnPtr(ext_glUniform3f) },
    .{ .name = "glUniform4f", .ptr = fnPtr(ext_glUniform4f) },
    .{ .name = "glUniform1iv", .ptr = fnPtr(ext_glUniform1iv) },
    .{ .name = "glUniform2iv", .ptr = fnPtr(ext_glUniform2iv) },
    .{ .name = "glUniform3iv", .ptr = fnPtr(ext_glUniform3iv) },
    .{ .name = "glUniform4iv", .ptr = fnPtr(ext_glUniform4iv) },
    .{ .name = "glUniform1uiv", .ptr = fnPtr(ext_glUniform1uiv) },
    .{ .name = "glUniform1fv", .ptr = fnPtr(ext_glUniform1fv) },
    .{ .name = "glUniform2fv", .ptr = fnPtr(ext_glUniform2fv) },
    .{ .name = "glUniform3fv", .ptr = fnPtr(ext_glUniform3fv) },
    .{ .name = "glUniform4fv", .ptr = fnPtr(ext_glUniform4fv) },
    .{ .name = "glUniformMatrix2fv", .ptr = fnPtr(ext_glUniformMatrix2fv) },
    .{ .name = "glUniformMatrix3fv", .ptr = fnPtr(ext_glUniformMatrix3fv) },
    .{ .name = "glUniformMatrix4fv", .ptr = fnPtr(ext_glUniformMatrix4fv) },
    .{ .name = "glGetUniformfv", .ptr = fnPtr(ext_glGetUniformfv) },
    .{ .name = "glGetUniformiv", .ptr = fnPtr(ext_glGetUniformiv) },
    .{ .name = "glProgramUniform1i", .ptr = fnPtr(ext_glProgramUniform1i) },
    .{ .name = "glProgramUniform1f", .ptr = fnPtr(ext_glProgramUniform1f) },
    .{ .name = "glProgramUniform4fv", .ptr = fnPtr(ext_glProgramUniform4fv) },
    .{ .name = "glProgramUniformMatrix4fv", .ptr = fnPtr(ext_glProgramUniformMatrix4fv) },
    // Textures / Mipmaps / Samplers / DSA
    .{ .name = "glActiveTexture", .ptr = fnPtr(ext_glActiveTexture) },
    .{ .name = "glActiveTextureARB", .ptr = fnPtr(ext_glActiveTexture) },
    .{ .name = "glClientActiveTexture", .ptr = fnPtr(ext_glClientActiveTexture) },
    .{ .name = "glClientActiveTextureARB", .ptr = fnPtr(ext_glClientActiveTexture) },
    .{ .name = "glMultiTexCoord2f", .ptr = fnPtr(ext_glMultiTexCoord2f) },
    .{ .name = "glMultiTexCoord2fARB", .ptr = fnPtr(ext_glMultiTexCoord2f) },
    .{ .name = "glGenerateMipmap", .ptr = fnPtr(ext_glGenerateMipmap) },
    .{ .name = "glGenerateMipmapEXT", .ptr = fnPtr(ext_glGenerateMipmap) },
    .{ .name = "glGenerateTextureMipmap", .ptr = fnPtr(ext_glGenerateTextureMipmap) },
    .{ .name = "glTexImage3D", .ptr = fnPtr(ext_glTexImage3D) },
    .{ .name = "glTexSubImage3D", .ptr = fnPtr(ext_glTexSubImage3D) },
    .{ .name = "glTexStorage2D", .ptr = fnPtr(ext_glTexStorage2D) },
    .{ .name = "glTexStorage3D", .ptr = fnPtr(ext_glTexStorage3D) },
    .{ .name = "glTexStorage2DMultisample", .ptr = fnPtr(ext_glTexStorage2DMultisample) },
    .{ .name = "glTexImage2DMultisample", .ptr = fnPtr(ext_glTexImage2DMultisample) },
    .{ .name = "glCompressedTexImage2D", .ptr = fnPtr(ext_glCompressedTexImage2D) },
    .{ .name = "glCompressedTexSubImage2D", .ptr = fnPtr(ext_glCompressedTexSubImage2D) },
    .{ .name = "glCreateTextures", .ptr = fnPtr(ext_glCreateTextures) },
    .{ .name = "glBindTextureUnit", .ptr = fnPtr(ext_glBindTextureUnit) },
    .{ .name = "glTextureStorage2D", .ptr = fnPtr(ext_glTextureStorage2D) },
    .{ .name = "glTextureSubImage2D", .ptr = fnPtr(ext_glTextureSubImage2D) },
    .{ .name = "glTextureParameteri", .ptr = fnPtr(ext_glTextureParameteri) },
    .{ .name = "glBindImageTexture", .ptr = fnPtr(ext_glBindImageTexture) },
    .{ .name = "glGenSamplers", .ptr = fnPtr(ext_glGenSamplers) },
    .{ .name = "glDeleteSamplers", .ptr = fnPtr(ext_glDeleteSamplers) },
    .{ .name = "glIsSampler", .ptr = fnPtr(ext_glIsSampler) },
    .{ .name = "glBindSampler", .ptr = fnPtr(ext_glBindSampler) },
    .{ .name = "glSamplerParameteri", .ptr = fnPtr(ext_glSamplerParameteri) },
    .{ .name = "glSamplerParameterf", .ptr = fnPtr(ext_glSamplerParameterf) },
    // Framebuffers & Renderbuffers (core + DSA + EXT)
    .{ .name = "glGenFramebuffers", .ptr = fnPtr(ext_glGenFramebuffers) },
    .{ .name = "glCreateFramebuffers", .ptr = fnPtr(ext_glCreateFramebuffers) },
    .{ .name = "glBindFramebuffer", .ptr = fnPtr(ext_glBindFramebuffer) },
    .{ .name = "glDeleteFramebuffers", .ptr = fnPtr(ext_glDeleteFramebuffers) },
    .{ .name = "glIsFramebuffer", .ptr = fnPtr(ext_glIsFramebuffer) },
    .{ .name = "glFramebufferTexture", .ptr = fnPtr(ext_glFramebufferTexture) },
    .{ .name = "glFramebufferTexture1D", .ptr = fnPtr(ext_glFramebufferTexture1D) },
    .{ .name = "glFramebufferTexture2D", .ptr = fnPtr(ext_glFramebufferTexture2D) },
    .{ .name = "glFramebufferTexture3D", .ptr = fnPtr(ext_glFramebufferTexture3D) },
    .{ .name = "glFramebufferTextureLayer", .ptr = fnPtr(ext_glFramebufferTextureLayer) },
    .{ .name = "glNamedFramebufferTexture", .ptr = fnPtr(ext_glNamedFramebufferTexture) },
    .{ .name = "glFramebufferRenderbuffer", .ptr = fnPtr(ext_glFramebufferRenderbuffer) },
    .{ .name = "glNamedFramebufferRenderbuffer", .ptr = fnPtr(ext_glNamedFramebufferRenderbuffer) },
    .{ .name = "glCheckFramebufferStatus", .ptr = fnPtr(ext_glCheckFramebufferStatus) },
    .{ .name = "glCheckNamedFramebufferStatus", .ptr = fnPtr(ext_glCheckNamedFramebufferStatus) },
    .{ .name = "glBlitFramebuffer", .ptr = fnPtr(ext_glBlitFramebuffer) },
    .{ .name = "glDrawBuffers", .ptr = fnPtr(ext_glDrawBuffers) },
    .{ .name = "glInvalidateFramebuffer", .ptr = fnPtr(ext_glInvalidateFramebuffer) },
    .{ .name = "glClearBufferfv", .ptr = fnPtr(ext_glClearBufferfv) },
    .{ .name = "glClearBufferiv", .ptr = fnPtr(ext_glClearBufferiv) },
    .{ .name = "glClearBufferuiv", .ptr = fnPtr(ext_glClearBufferuiv) },
    .{ .name = "glClearBufferfi", .ptr = fnPtr(ext_glClearBufferfi) },
    .{ .name = "glGenRenderbuffers", .ptr = fnPtr(ext_glGenRenderbuffers) },
    .{ .name = "glBindRenderbuffer", .ptr = fnPtr(ext_glBindRenderbuffer) },
    .{ .name = "glDeleteRenderbuffers", .ptr = fnPtr(ext_glDeleteRenderbuffers) },
    .{ .name = "glIsRenderbuffer", .ptr = fnPtr(ext_glIsRenderbuffer) },
    .{ .name = "glRenderbufferStorage", .ptr = fnPtr(ext_glRenderbufferStorage) },
    .{ .name = "glRenderbufferStorageMultisample", .ptr = fnPtr(ext_glRenderbufferStorageMultisample) },
    .{ .name = "glGetRenderbufferParameteriv", .ptr = fnPtr(ext_glGetRenderbufferParameteriv) },
    .{ .name = "glGenFramebuffersEXT", .ptr = fnPtr(ext_glGenFramebuffers) },
    .{ .name = "glBindFramebufferEXT", .ptr = fnPtr(ext_glBindFramebuffer) },
    .{ .name = "glDeleteFramebuffersEXT", .ptr = fnPtr(ext_glDeleteFramebuffers) },
    .{ .name = "glFramebufferTexture2DEXT", .ptr = fnPtr(ext_glFramebufferTexture2D) },
    .{ .name = "glFramebufferRenderbufferEXT", .ptr = fnPtr(ext_glFramebufferRenderbuffer) },
    .{ .name = "glCheckFramebufferStatusEXT", .ptr = fnPtr(ext_glCheckFramebufferStatus) },
    .{ .name = "glBlitFramebufferEXT", .ptr = fnPtr(ext_glBlitFramebuffer) },
    .{ .name = "glGenRenderbuffersEXT", .ptr = fnPtr(ext_glGenRenderbuffers) },
    .{ .name = "glBindRenderbufferEXT", .ptr = fnPtr(ext_glBindRenderbuffer) },
    .{ .name = "glDeleteRenderbuffersEXT", .ptr = fnPtr(ext_glDeleteRenderbuffers) },
    .{ .name = "glRenderbufferStorageEXT", .ptr = fnPtr(ext_glRenderbufferStorage) },
    // Instanced / Indirect Drawing
    .{ .name = "glDrawArraysInstanced", .ptr = fnPtr(ext_glDrawArraysInstanced) },
    .{ .name = "glDrawArraysInstancedARB", .ptr = fnPtr(ext_glDrawArraysInstanced) },
    .{ .name = "glDrawArraysInstancedBaseInstance", .ptr = fnPtr(ext_glDrawArraysInstancedBaseInstance) },
    .{ .name = "glDrawElementsInstanced", .ptr = fnPtr(ext_glDrawElementsInstanced) },
    .{ .name = "glDrawElementsInstancedARB", .ptr = fnPtr(ext_glDrawElementsInstanced) },
    .{ .name = "glDrawElementsBaseVertex", .ptr = fnPtr(ext_glDrawElementsBaseVertex) },
    .{ .name = "glDrawElementsInstancedBaseVertex", .ptr = fnPtr(ext_glDrawElementsInstancedBaseVertex) },
    .{ .name = "glDrawElementsInstancedBaseVertexBaseInstance", .ptr = fnPtr(ext_glDrawElementsInstancedBaseVertexBaseInstance) },
    .{ .name = "glDrawRangeElements", .ptr = fnPtr(ext_glDrawRangeElements) },
    .{ .name = "glMultiDrawArrays", .ptr = fnPtr(ext_glMultiDrawArrays) },
    .{ .name = "glMultiDrawElements", .ptr = fnPtr(ext_glMultiDrawElements) },
    .{ .name = "glDrawArraysIndirect", .ptr = fnPtr(ext_glDrawArraysIndirect) },
    .{ .name = "glDrawElementsIndirect", .ptr = fnPtr(ext_glDrawElementsIndirect) },
    .{ .name = "glPrimitiveRestartIndex", .ptr = fnPtr(ext_glPrimitiveRestartIndex) },
    // Blend / Stencil / Queries / Sync / Debug / Misc
    .{ .name = "glBlendFuncSeparate", .ptr = fnPtr(ext_glBlendFuncSeparate) },
    .{ .name = "glBlendFuncSeparateEXT", .ptr = fnPtr(ext_glBlendFuncSeparate) },
    .{ .name = "glBlendEquation", .ptr = fnPtr(ext_glBlendEquation) },
    .{ .name = "glBlendEquationEXT", .ptr = fnPtr(ext_glBlendEquation) },
    .{ .name = "glBlendEquationSeparate", .ptr = fnPtr(ext_glBlendEquationSeparate) },
    .{ .name = "glBlendEquationSeparateEXT", .ptr = fnPtr(ext_glBlendEquationSeparate) },
    .{ .name = "glBlendColor", .ptr = fnPtr(ext_glBlendColor) },
    .{ .name = "glBlendFunci", .ptr = fnPtr(ext_glBlendFunci) },
    .{ .name = "glBlendFuncSeparatei", .ptr = fnPtr(ext_glBlendFuncSeparatei) },
    .{ .name = "glBlendEquationi", .ptr = fnPtr(ext_glBlendEquationi) },
    .{ .name = "glBlendEquationSeparatei", .ptr = fnPtr(ext_glBlendEquationSeparatei) },
    .{ .name = "glColorMaski", .ptr = fnPtr(ext_glColorMaski) },
    .{ .name = "glEnablei", .ptr = fnPtr(ext_glEnablei) },
    .{ .name = "glDisablei", .ptr = fnPtr(ext_glDisablei) },
    .{ .name = "glIsEnabledi", .ptr = fnPtr(ext_glIsEnabledi) },
    .{ .name = "glStencilFuncSeparate", .ptr = fnPtr(ext_glStencilFuncSeparate) },
    .{ .name = "glStencilOpSeparate", .ptr = fnPtr(ext_glStencilOpSeparate) },
    .{ .name = "glStencilMaskSeparate", .ptr = fnPtr(ext_glStencilMaskSeparate) },
    .{ .name = "glSampleCoverage", .ptr = fnPtr(ext_glSampleCoverage) },
    .{ .name = "glClampColor", .ptr = fnPtr(ext_glClampColor) },
    .{ .name = "glDepthRangef", .ptr = fnPtr(ext_glDepthRangef) },
    .{ .name = "glClearDepthf", .ptr = fnPtr(ext_glClearDepthf) },
    .{ .name = "glClipControl", .ptr = fnPtr(ext_glClipControl) },
    .{ .name = "glPatchParameteri", .ptr = fnPtr(ext_glPatchParameteri) },
    .{ .name = "glProvokingVertex", .ptr = fnPtr(ext_glProvokingVertex) },
    .{ .name = "glGetStringi", .ptr = fnPtr(ext_glGetStringi) },
    .{ .name = "glGetIntegeri_v", .ptr = fnPtr(ext_glGetIntegeri_v) },
    .{ .name = "glGetInteger64v", .ptr = fnPtr(ext_glGetInteger64v) },
    .{ .name = "glGetInteger64i_v", .ptr = fnPtr(ext_glGetInteger64i_v) },
    .{ .name = "glGetBooleani_v", .ptr = fnPtr(ext_glGetBooleani_v) },
    .{ .name = "glGenQueries", .ptr = fnPtr(ext_glGenQueries) },
    .{ .name = "glDeleteQueries", .ptr = fnPtr(ext_glDeleteQueries) },
    .{ .name = "glIsQuery", .ptr = fnPtr(ext_glIsQuery) },
    .{ .name = "glBeginQuery", .ptr = fnPtr(ext_glBeginQuery) },
    .{ .name = "glEndQuery", .ptr = fnPtr(ext_glEndQuery) },
    .{ .name = "glGetQueryObjectiv", .ptr = fnPtr(ext_glGetQueryObjectiv) },
    .{ .name = "glGetQueryObjectuiv", .ptr = fnPtr(ext_glGetQueryObjectuiv) },
    .{ .name = "glGetQueryObjectui64v", .ptr = fnPtr(ext_glGetQueryObjectui64v) },
    .{ .name = "glQueryCounter", .ptr = fnPtr(ext_glQueryCounter) },
    .{ .name = "glFenceSync", .ptr = fnPtr(ext_glFenceSync) },
    .{ .name = "glIsSync", .ptr = fnPtr(ext_glIsSync) },
    .{ .name = "glDeleteSync", .ptr = fnPtr(ext_glDeleteSync) },
    .{ .name = "glClientWaitSync", .ptr = fnPtr(ext_glClientWaitSync) },
    .{ .name = "glWaitSync", .ptr = fnPtr(ext_glWaitSync) },
    .{ .name = "glGetSynciv", .ptr = fnPtr(ext_glGetSynciv) },
    .{ .name = "glDebugMessageCallback", .ptr = fnPtr(ext_glDebugMessageCallback) },
    .{ .name = "glDebugMessageCallbackARB", .ptr = fnPtr(ext_glDebugMessageCallback) },
    .{ .name = "glDebugMessageControl", .ptr = fnPtr(ext_glDebugMessageControl) },
    .{ .name = "glDebugMessageInsert", .ptr = fnPtr(ext_glDebugMessageInsert) },
    .{ .name = "glPushDebugGroup", .ptr = fnPtr(ext_glPushDebugGroup) },
    .{ .name = "glPopDebugGroup", .ptr = fnPtr(ext_glPopDebugGroup) },
    .{ .name = "glObjectLabel", .ptr = fnPtr(ext_glObjectLabel) },
    .{ .name = "glGenTransformFeedbacks", .ptr = fnPtr(ext_glGenTransformFeedbacks) },
    .{ .name = "glDeleteTransformFeedbacks", .ptr = fnPtr(ext_glDeleteTransformFeedbacks) },
    .{ .name = "glBindTransformFeedback", .ptr = fnPtr(ext_glBindTransformFeedback) },
    .{ .name = "glBeginTransformFeedback", .ptr = fnPtr(ext_glBeginTransformFeedback) },
    .{ .name = "glEndTransformFeedback", .ptr = fnPtr(ext_glEndTransformFeedback) },
    .{ .name = "glTransformFeedbackVaryings", .ptr = fnPtr(ext_glTransformFeedbackVaryings) },
    .{ .name = "glGenProgramPipelines", .ptr = fnPtr(ext_glGenProgramPipelines) },
    .{ .name = "glDeleteProgramPipelines", .ptr = fnPtr(ext_glDeleteProgramPipelines) },
    .{ .name = "glBindProgramPipeline", .ptr = fnPtr(ext_glBindProgramPipeline) },
    .{ .name = "glUseProgramStages", .ptr = fnPtr(ext_glUseProgramStages) },
    // WGL Extensions
    .{ .name = "wglCreateContextAttribsARB", .ptr = fnPtr(ext_wglCreateContextAttribsARB) },
    .{ .name = "wglChoosePixelFormatARB", .ptr = fnPtr(ext_wglChoosePixelFormatARB) },
    .{ .name = "wglGetPixelFormatAttribivARB", .ptr = fnPtr(ext_wglGetPixelFormatAttribivARB) },
    .{ .name = "wglSwapIntervalEXT", .ptr = fnPtr(ext_wglSwapIntervalEXT) },
    .{ .name = "wglGetSwapIntervalEXT", .ptr = fnPtr(ext_wglGetSwapIntervalEXT) },
    .{ .name = "wglGetExtensionsStringARB", .ptr = fnPtr(ext_wglGetExtensionsStringARB) },
    .{ .name = "wglGetExtensionsStringEXT", .ptr = fnPtr(ext_wglGetExtensionsStringEXT) },
    .{ .name = "wglMakeContextCurrentARB", .ptr = fnPtr(ext_wglMakeContextCurrentARB) },
    .{ .name = "wglGetCurrentReadDCARB", .ptr = fnPtr(ext_wglGetCurrentReadDCARB) },
};

pub export fn wglGetProcAddress(proc_name: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    const p = proc_name orelse return null;
    const len = utf16.lenA(p);
    if (len == 0) return null;
    const target = p[0..len];
    for (PROC_TABLE) |entry| {
        if (std.mem.eql(u8, entry.name, target)) {
            return @constCast(entry.ptr);
        }
    }
    return null;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "Vodka PE opengl32 WGL context and glGetString" {
    const ctx = wglCreateContext(1);
    try std.testing.expect(ctx != 0);
    try std.testing.expectEqualStrings("Vodka OpenGL", std.mem.span(glGetString(0x1F00)));
    try std.testing.expectEqual(@as(i32, 1), wglDeleteContext(ctx));
}

test "WGL pixel formats, context isolation, and extensions" {
    var pfd: PixelFormatDescriptor = .{ .dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER };
    const chosen = wglChoosePixelFormat(0x100, &pfd);
    try std.testing.expectEqual(@as(i32, 1), chosen);
    try std.testing.expectEqual(@as(i32, 1), wglSetPixelFormat(0x100, chosen, &pfd));
    try std.testing.expectEqual(@as(i32, 1), wglGetPixelFormat(0x100));

    var desc: PixelFormatDescriptor = .{};
    try std.testing.expectEqual(@as(i32, 4), wglDescribePixelFormat(0x100, 1, @sizeOf(PixelFormatDescriptor), &desc));
    try std.testing.expectEqual(@as(u8, 24), desc.cDepthBits);

    const c1 = wglCreateContext(0x100);
    const c2 = wglCreateContext(0x100);
    try std.testing.expect(c1 != 0 and c2 != 0 and c1 != c2);
    try std.testing.expectEqual(@as(i32, 1), wglShareLists(c1, c2));

    // Context 1 state
    try std.testing.expectEqual(@as(i32, 1), wglMakeCurrent(0x100, c1));
    try std.testing.expectEqual(c1, wglGetCurrentContext());
    try std.testing.expectEqual(@as(usize, 0x100), wglGetCurrentDC());
    glClearColor(0.25, 0.5, 0.75, 1.0);
    glEnable(GL_DEPTH_TEST);

    // Context 2 has isolated state
    try std.testing.expectEqual(@as(i32, 1), wglMakeCurrent(0x100, c2));
    try std.testing.expectEqual(GL_FALSE, glIsEnabled(GL_DEPTH_TEST));

    // Switch back to c1 and verify state preserved
    try std.testing.expectEqual(@as(i32, 1), wglMakeCurrent(0x100, c1));
    try std.testing.expectEqual(GL_TRUE, glIsEnabled(GL_DEPTH_TEST));
    var cc: [4]f32 = undefined;
    glGetFloatv(GL_COLOR_CLEAR_VALUE, &cc);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), cc[0], 1e-5);

    // WGL extension dispatch via wglGetProcAddress
    try std.testing.expect(PROC_TABLE.len >= 150);
    const swap_fn_raw = wglGetProcAddress("wglSwapIntervalEXT") orelse return error.MissingProc;
    const get_swap_raw = wglGetProcAddress("wglGetSwapIntervalEXT") orelse return error.MissingProc;
    const swap_fn: *const fn (i32) callconv(win_cc) i32 = @ptrCast(@alignCast(swap_fn_raw));
    const get_swap_fn: *const fn () callconv(win_cc) i32 = @ptrCast(@alignCast(get_swap_raw));
    try std.testing.expectEqual(@as(i32, 1), swap_fn(0));
    try std.testing.expectEqual(@as(i32, 0), get_swap_fn());
    try std.testing.expect(wglGetProcAddress("glTotallyBogusSymbol999") == null);

    try std.testing.expectEqual(@as(i32, 1), wglMakeCurrent(0, 0));
    try std.testing.expectEqual(@as(i32, 1), wglDeleteContext(c1));
    try std.testing.expectEqual(@as(i32, 1), wglDeleteContext(c2));
}

test "OpenGL 1.1 matrix stacks, transforms, and stack overflow/underflow errors" {
    const ctx = wglCreateContext(0x200);
    defer _ = wglDeleteContext(ctx);
    _ = wglMakeCurrent(0x200, ctx);
    defer _ = wglMakeCurrent(0, 0);

    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glTranslatef(3.0, 4.0, 5.0);
    glScalef(2.0, 2.0, 2.0);
    var m: [16]f64 = undefined;
    glGetDoublev(GL_MODELVIEW_MATRIX, &m);
    try std.testing.expectApproxEqAbs(@as(f64, 2.0), m[0], 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 3.0), m[12], 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 4.0), m[13], 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 5.0), m[14], 1e-9);

    // Rotation by 90 deg around Z: x -> y, y -> -x
    glLoadIdentity();
    glRotatef(90.0, 0.0, 0.0, 1.0);
    glGetDoublev(GL_MODELVIEW_MATRIX, &m);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), m[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0), m[1], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, -1.0), m[4], 1e-6);

    // Push/Pop & underflow error
    glPushMatrix();
    glLoadIdentity();
    glPopMatrix();
    try std.testing.expectEqual(GL_NO_ERROR, glGetError());
    glPopMatrix(); // underflow!
    try std.testing.expectEqual(GL_STACK_UNDERFLOW, glGetError());
    try std.testing.expectEqual(GL_NO_ERROR, glGetError());

    // Projection stack overflow (max 8 -> 7 pushes ok, 8th overflows)
    glMatrixMode(GL_PROJECTION);
    for (0..7) |_| glPushMatrix();
    try std.testing.expectEqual(GL_NO_ERROR, glGetError());
    glPushMatrix();
    try std.testing.expectEqual(GL_STACK_OVERFLOW, glGetError());
}

test "Modern OpenGL VBO, VAO, Shader/Program, Uniform, and FBO registries" {
    const ctx = wglCreateContext(0x300);
    defer _ = wglDeleteContext(ctx);
    _ = wglMakeCurrent(0x300, ctx);
    defer _ = wglMakeCurrent(0, 0);

    // VAO + VBO roundtrip
    var vao: GLuint = 0;
    var vbo: GLuint = 0;
    ext_glGenVertexArrays(1, @ptrCast(&vao));
    ext_glBindVertexArray(vao);
    ext_glGenBuffers(1, @ptrCast(&vbo));
    ext_glBindBuffer(GL_ARRAY_BUFFER, vbo);

    // Stay on target — Red Five shader vertex payload.
    const verts = [_]f32{ -0.5, -0.5, 0.0, 0.5, -0.5, 0.0, 0.0, 0.5, 0.0 };
    ext_glBufferData(GL_ARRAY_BUFFER, @sizeOf(@TypeOf(verts)), &verts, 0x88E4);
    var readback: [9]f32 = @splat(0.0);
    ext_glGetBufferSubData(GL_ARRAY_BUFFER, 0, @sizeOf(@TypeOf(readback)), &readback);
    try std.testing.expectApproxEqAbs(@as(f32, -0.5), readback[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), readback[7], 1e-6);

    ext_glEnableVertexAttribArray(0);
    ext_glVertexAttribPointer(0, 3, 0x1406, GL_FALSE, 12, null);

    // Shader + Program + Uniforms
    const vs = ext_glCreateShader(GL_VERTEX_SHADER);
    const fs = ext_glCreateShader(GL_FRAGMENT_SHADER);
    const vs_src: [*:0]const u8 = "#version 460 core\nvoid main(){gl_Position=vec4(0.0);}";
    const fs_src: [*:0]const u8 = "#version 460 core\nout vec4 c;void main(){c=vec4(1.0);}";
    const vs_arr = [_]?[*]const u8{vs_src};
    const fs_arr = [_]?[*]const u8{fs_src};
    ext_glShaderSource(vs, 1, &vs_arr, null);
    ext_glShaderSource(fs, 1, &fs_arr, null);
    ext_glCompileShader(vs);
    ext_glCompileShader(fs);

    var ok: GLint = 0;
    ext_glGetShaderiv(vs, GL_COMPILE_STATUS, @ptrCast(&ok));
    try std.testing.expectEqual(@as(GLint, 1), ok);

    const prog = ext_glCreateProgram();
    ext_glAttachShader(prog, vs);
    ext_glAttachShader(prog, fs);
    ext_glLinkProgram(prog);
    ext_glGetProgramiv(prog, GL_LINK_STATUS, @ptrCast(&ok));
    try std.testing.expectEqual(@as(GLint, 1), ok);
    ext_glUseProgram(prog);

    const loc = ext_glGetUniformLocation(prog, "u_mvp");
    try std.testing.expect(loc >= 0);
    ext_glUniform1f(loc, 42.5);
    var uf: f32 = 0;
    ext_glGetUniformfv(prog, loc, @ptrCast(&uf));
    try std.testing.expectApproxEqAbs(@as(f32, 42.5), uf, 1e-6);

    // FBO completeness lifecycle
    var fbo: GLuint = 0;
    var tex: GLuint = 0;
    ext_glGenFramebuffers(1, @ptrCast(&fbo));
    ext_glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    try std.testing.expectEqual(GL_FRAMEBUFFER_INCOMPLETE_MISSING_ATTACHMENT, ext_glCheckFramebufferStatus(GL_FRAMEBUFFER));
    glGenTextures(1, @ptrCast(&tex));
    glBindTexture(GL_TEXTURE_2D, tex);
    glTexImage2D(GL_TEXTURE_2D, 0, 0x1908, 256, 256, 0, 0x1908, 0x1401, null);
    ext_glFramebufferTexture2D(GL_FRAMEBUFFER, 0x8CE0, GL_TEXTURE_2D, tex, 0);
    try std.testing.expectEqual(GL_FRAMEBUFFER_COMPLETE, ext_glCheckFramebufferStatus(GL_FRAMEBUFFER));

    // Cleanup
    ext_glDeleteFramebuffers(1, @ptrCast(&fbo));
    glDeleteTextures(1, @ptrCast(&tex));
    ext_glDeleteProgram(prog);
    ext_glDeleteShader(vs);
    ext_glDeleteShader(fs);
    ext_glDeleteBuffers(1, @ptrCast(&vbo));
    ext_glDeleteVertexArrays(1, @ptrCast(&vao));
    try std.testing.expectEqual(GL_NO_ERROR, glGetError());
}
