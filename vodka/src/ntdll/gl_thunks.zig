// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka OpenGL / WGL Bridge (WGL -> host Linux GLX + Win64 -> SysV x86_64 OpenGL ABI
// trampoline pool and float-argument wrapper table inside libvodka_ntdll.so).

const std = @import("std");
const builtin = @import("builtin");
const gui_thunks = @import("gui_thunks.zig");
const os_thunks = @import("os_thunks.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const RTLD_NOW: c_int = 2;
const RTLD_GLOBAL: c_int = 0x100;
const RTLD_LOCAL: c_int = 0;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: isize) ?*anyopaque;

fn glTraceEnabled() bool {
    const v = getenv("VODKA_GL_TRACE") orelse return false;
    return v[0] != 0 and v[0] != '0';
}

// Hand-assembled Win64-to-SysV ABI trampolines: because shuffling RCX/RDX/R8/R9 and XMM0..XMM3 across OpenGL entrypoints by hand is how you earn permanent liver damage and spiritual enlightenment.
const PROT_READ: c_int = 1;
const PROT_WRITE: c_int = 2;
const PROT_EXEC: c_int = 4;
const MAP_PRIVATE: c_int = 0x02;
const MAP_ANONYMOUS: c_int = os_thunks.POSIX_MAP_ANON;

// ============================================================================
// Host GLX / X11 Dynamic Function Table
// ============================================================================

const GlxGetProcAddressFn = *const fn ([*:0]const u8) callconv(.c) ?*anyopaque;
const GlxChooseFBConfigFn = *const fn (*anyopaque, c_int, [*]const c_int, *c_int) callconv(.c) ?[*]?*anyopaque;
const GlxGetFBConfigAttribFn = *const fn (*anyopaque, ?*anyopaque, c_int, *c_int) callconv(.c) c_int;
const GlxCreateNewContextFn = *const fn (*anyopaque, ?*anyopaque, c_int, ?*anyopaque, c_int) callconv(.c) ?*anyopaque;
const GlxCreateContextAttribsArbFn = *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, c_int, ?[*]const c_int) callconv(.c) ?*anyopaque;
const GlxDestroyContextFn = *const fn (*anyopaque, ?*anyopaque) callconv(.c) void;
const GlxMakeCurrentFn = *const fn (*anyopaque, u64, ?*anyopaque) callconv(.c) c_int;
const GlxSwapBuffersFn = *const fn (*anyopaque, u64) callconv(.c) void;
const GlxSwapIntervalExtFn = *const fn (*anyopaque, u64, c_int) callconv(.c) void;
const GlxSwapIntervalMesaFn = *const fn (c_uint) callconv(.c) c_int;
const GlxSwapIntervalSgiFn = *const fn (c_int) callconv(.c) c_int;
const XDefaultScreenFn = *const fn (*anyopaque) callconv(.c) c_int;
const XFreeFn = *const fn (?*anyopaque) callconv(.c) c_int;
const XGetWindowAttributesFn = *const fn (*anyopaque, u64, *[256]u8) callconv(.c) c_int;
const XVisualIDFromVisualFn = *const fn (?*anyopaque) callconv(.c) u64;

const GLX_RGBA_TYPE: c_int = 0x8014;
const GLX_VISUAL_ID: c_int = 0x800B;
const GLX_X_RENDERABLE: c_int = 0x8012;
const GLX_DRAWABLE_TYPE: c_int = 0x8010;
const GLX_RENDER_TYPE: c_int = 0x8011;
const GLX_WINDOW_BIT: c_int = 0x00000001;
const GLX_RGBA_BIT: c_int = 0x00000001;
const GLX_DOUBLEBUFFER: c_int = 5;
const GLX_RED_SIZE: c_int = 8;
const GLX_GREEN_SIZE: c_int = 9;
const GLX_BLUE_SIZE: c_int = 10;
const GLX_ALPHA_SIZE: c_int = 11;
const GLX_DEPTH_SIZE: c_int = 12;
const GLX_STENCIL_SIZE: c_int = 13;

// GLX_ARB_create_context constants (identical to WGL_ARB_create_context!)
const GLX_CONTEXT_MAJOR_VERSION_ARB: c_int = 0x2091;
const GLX_CONTEXT_MINOR_VERSION_ARB: c_int = 0x2092;
const GLX_CONTEXT_FLAGS_ARB: c_int = 0x2094;
const GLX_CONTEXT_PROFILE_MASK_ARB: c_int = 0x9126;

const GlxState = struct {
    probed: bool = false,
    available: bool = false,
    gl_lib: ?*anyopaque = null,
    x11_lib: ?*anyopaque = null,
    fn_get_proc: ?GlxGetProcAddressFn = null,
    fn_choose_fbconfig: ?GlxChooseFBConfigFn = null,
    fn_get_fbconfig_attrib: ?GlxGetFBConfigAttribFn = null,
    fn_create_new_context: ?GlxCreateNewContextFn = null,
    fn_create_context_attribs: ?GlxCreateContextAttribsArbFn = null,
    fn_destroy_context: ?GlxDestroyContextFn = null,
    fn_make_current: ?GlxMakeCurrentFn = null,
    fn_swap_buffers: ?GlxSwapBuffersFn = null,
    fn_swap_interval_ext: ?GlxSwapIntervalExtFn = null,
    fn_swap_interval_mesa: ?GlxSwapIntervalMesaFn = null,
    fn_swap_interval_sgi: ?GlxSwapIntervalSgiFn = null,
    fn_default_screen: ?XDefaultScreenFn = null,
    fn_xfree: ?XFreeFn = null,
    fn_get_win_attrs: ?XGetWindowAttributesFn = null,
    fn_visual_id: ?XVisualIDFromVisualFn = null,
};

// Native Wayland EGL dynamic function table (libEGL.so.1 + libwayland-egl.so.1)
const EglGetDisplayFn = *const fn (?*anyopaque) callconv(.c) ?*anyopaque;
const EglGetPlatformDisplayFn = *const fn (c_uint, ?*anyopaque, ?[*]const isize) callconv(.c) ?*anyopaque;
const EglGetPlatformDisplayExtFn = *const fn (c_uint, ?*anyopaque, ?[*]const c_int) callconv(.c) ?*anyopaque;
const EglInitializeFn = *const fn (?*anyopaque, ?*c_int, ?*c_int) callconv(.c) c_uint;
const EglTerminateFn = *const fn (?*anyopaque) callconv(.c) c_uint;
const EglQueryStringFn = *const fn (?*anyopaque, c_int) callconv(.c) ?[*:0]const u8;
const EglBindApiFn = *const fn (c_uint) callconv(.c) c_uint;
const EglChooseConfigFn = *const fn (?*anyopaque, [*]const c_int, *?*anyopaque, c_int, *c_int) callconv(.c) c_uint;
const EglCreateWindowSurfaceFn = *const fn (?*anyopaque, ?*anyopaque, ?*anyopaque, ?[*]const c_int) callconv(.c) ?*anyopaque;
const EglDestroySurfaceFn = *const fn (?*anyopaque, ?*anyopaque) callconv(.c) c_uint;
const EglCreateContextFn = *const fn (?*anyopaque, ?*anyopaque, ?*anyopaque, ?[*]const c_int) callconv(.c) ?*anyopaque;
const EglDestroyContextFn = *const fn (?*anyopaque, ?*anyopaque) callconv(.c) c_uint;
const EglMakeCurrentFn = *const fn (?*anyopaque, ?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(.c) c_uint;
const EglSwapBuffersFn = *const fn (?*anyopaque, ?*anyopaque) callconv(.c) c_uint;
const EglSwapIntervalFn = *const fn (?*anyopaque, c_int) callconv(.c) c_uint;
const EglGetProcAddressFn = *const fn ([*:0]const u8) callconv(.c) ?*anyopaque;
const WlEglWindowCreateFn = *const fn (*anyopaque, c_int, c_int) callconv(.c) ?*anyopaque;
const WlEglWindowResizeFn = *const fn (*anyopaque, c_int, c_int, c_int, c_int) callconv(.c) void;
const WlEglWindowDestroyFn = *const fn (*anyopaque) callconv(.c) void;

const EGL_OPENGL_API: c_uint = 0x30A2;
const EGL_PLATFORM_WAYLAND_KHR: c_uint = 0x31D8;
const EGL_VENDOR: c_int = 0x3053;
const EGL_NONE: c_int = 0x3038;
const EGL_RED_SIZE: c_int = 0x3024;
const EGL_GREEN_SIZE: c_int = 0x3023;
const EGL_BLUE_SIZE: c_int = 0x3022;
const EGL_ALPHA_SIZE: c_int = 0x3021;
const EGL_DEPTH_SIZE: c_int = 0x3025;
const EGL_STENCIL_SIZE: c_int = 0x3026;
const EGL_SURFACE_TYPE: c_int = 0x3033;
const EGL_WINDOW_BIT: c_int = 0x0004;
const EGL_RENDERABLE_TYPE: c_int = 0x3040;
const EGL_OPENGL_BIT: c_int = 0x0008;
const EGL_CONTEXT_MAJOR_VERSION: c_int = 0x3098;
const EGL_CONTEXT_MINOR_VERSION: c_int = 0x30FB;
const EGL_CONTEXT_OPENGL_PROFILE_MASK: c_int = 0x30FD;
const EGL_CONTEXT_OPENGL_COMPATIBILITY_PROFILE_BIT: c_int = 0x00000002;

const EglState = struct {
    probed: bool = false,
    available: bool = false,
    egl_lib: ?*anyopaque = null,
    wl_egl_lib: ?*anyopaque = null,
    egl_display: ?*anyopaque = null,
    egl_config: ?*anyopaque = null,
    fn_get_display: ?EglGetDisplayFn = null,
    fn_get_platform_display: ?EglGetPlatformDisplayFn = null,
    fn_get_platform_display_ext: ?EglGetPlatformDisplayExtFn = null,
    fn_initialize: ?EglInitializeFn = null,
    fn_terminate: ?EglTerminateFn = null,
    fn_query_string: ?EglQueryStringFn = null,
    fn_bind_api: ?EglBindApiFn = null,
    fn_choose_config: ?EglChooseConfigFn = null,
    fn_create_window_surface: ?EglCreateWindowSurfaceFn = null,
    fn_destroy_surface: ?EglDestroySurfaceFn = null,
    fn_create_context: ?EglCreateContextFn = null,
    fn_destroy_context: ?EglDestroyContextFn = null,
    fn_make_current: ?EglMakeCurrentFn = null,
    fn_swap_buffers: ?EglSwapBuffersFn = null,
    fn_swap_interval: ?EglSwapIntervalFn = null,
    fn_get_proc: ?EglGetProcAddressFn = null,
    fn_wl_egl_create: ?WlEglWindowCreateFn = null,
    fn_wl_egl_resize: ?WlEglWindowResizeFn = null,
    fn_wl_egl_destroy: ?WlEglWindowDestroyFn = null,
};

var g_glx = GlxState{};
var g_egl = EglState{};
var g_gl_lock: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

fn glLock() void {
    while (g_gl_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}
fn glUnlock() void {
    g_gl_lock.store(0, .release);
}

fn loadSym(comptime T: type, lib: ?*anyopaque, name: [*:0]const u8) ?T {
    const h = lib orelse return null;
    const p = dlsym(h, name) orelse return null;
    return @ptrCast(@alignCast(p));
}

fn loadInterposableSym(comptime T: type, lib: ?*anyopaque, name: [*:0]const u8) ?T {
    if (dlsym(null, name)) |p| return @ptrCast(@alignCast(p));
    return loadSym(T, lib, name);
}

const multiarch_lib_dirs = if (builtin.os.tag == .freebsd) switch (builtin.cpu.arch) {
    .aarch64 => [_][]const u8{
        "/usr/local/lib/",
        "/usr/lib/",
        "/usr/local/lib64/",
    },
    else => [_][]const u8{
        "/usr/local/lib/",
        "/usr/lib/",
        "/usr/local/lib/nvidia/",
    },
} else switch (builtin.cpu.arch) {
    .x86 => [_][]const u8{
        "/usr/lib32/",
        "/usr/lib/i386-linux-gnu/",
        "/usr/lib/",
    },
    .aarch64 => [_][]const u8{
        "/usr/lib64/",
        "/usr/lib/aarch64-linux-gnu/",
        "/usr/lib/",
    },
    else => [_][]const u8{
        "/usr/lib64/", // Solus, Fedora, openSUSE
        "/usr/lib/x86_64-linux-gnu/", // Pop!_OS, Ubuntu, Debian
        "/usr/lib/", // Arch, Manjaro
        "/usr/lib64/nvidia/", // Solus NVIDIA proprietary libs
    },
};

fn dlopenMultiarch(sonames: []const [*:0]const u8, flags: c_int) ?*anyopaque {
    for (sonames) |name| {
        if (dlopen(name, flags)) |h| return h;
    }
    var path_buf: [256]u8 = undefined;
    for (sonames) |name| {
        const span = std.mem.span(name);
        for (multiarch_lib_dirs) |dir| {
            const full = std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "{s}{s}", .{ dir, span }) catch continue;
            path_buf[full.len] = 0;
            if (dlopen(@ptrCast(&path_buf), flags)) |h| return h;
        }
    }
    return null;
}

pub const WaylandEglDisplayResult = struct {
    display: ?*anyopaque = null,
    major: c_int = 0,
    minor: c_int = 0,
    path: enum { none, platform_1_5, platform_ext, legacy_get_display } = .none,
};

/// Acquires and initializes an EGLDisplay for a Wayland `wl_display`, preferring
/// EGL 1.5 `eglGetPlatformDisplay(EGL_PLATFORM_WAYLAND_KHR)` -> `eglGetPlatformDisplayEXT`
/// -> legacy `eglGetDisplay` so NVIDIA egl-wayland and Intel/AMD Mesa GLVND select
/// the Wayland platform reliably even when XWayland `DISPLAY` is also set.
pub fn acquireWaylandEglDisplay(
    wl_display: *anyopaque,
    get_platform: ?EglGetPlatformDisplayFn,
    get_platform_ext: ?EglGetPlatformDisplayExtFn,
    get_display: ?EglGetDisplayFn,
    init_fn: EglInitializeFn,
) WaylandEglDisplayResult {
    var maj: c_int = 0;
    var min: c_int = 0;

    if (get_platform) |gp| {
        if (gp(EGL_PLATFORM_WAYLAND_KHR, wl_display, null)) |edpy| {
            if (init_fn(edpy, &maj, &min) != 0) {
                return .{ .display = edpy, .major = maj, .minor = min, .path = .platform_1_5 };
            }
        }
    }
    if (get_platform_ext) |gpe| {
        if (gpe(EGL_PLATFORM_WAYLAND_KHR, wl_display, null)) |edpy| {
            if (init_fn(edpy, &maj, &min) != 0) {
                return .{ .display = edpy, .major = maj, .minor = min, .path = .platform_ext };
            }
        }
    }
    if (get_display) |gd| {
        if (gd(wl_display)) |edpy| {
            if (init_fn(edpy, &maj, &min) != 0) {
                return .{ .display = edpy, .major = maj, .minor = min, .path = .legacy_get_display };
            }
        }
    }
    return .{};
}

fn ensureWlEglLoaded(wl_display: *anyopaque) bool {
    if (g_egl.probed) return g_egl.available;
    g_egl.probed = true;

    const egl_h = dlopenMultiarch(&.{ "libEGL.so.1", "libEGL.so" }, RTLD_NOW | RTLD_GLOBAL) orelse return false;
    const wl_egl_h = dlopenMultiarch(&.{ "libwayland-egl.so.1", "libwayland-egl.so" }, RTLD_NOW | RTLD_GLOBAL) orelse return false;
    g_egl.egl_lib = egl_h;
    g_egl.wl_egl_lib = wl_egl_h;

    g_egl.fn_get_display = loadSym(EglGetDisplayFn, egl_h, "eglGetDisplay");
    g_egl.fn_get_platform_display = loadSym(EglGetPlatformDisplayFn, egl_h, "eglGetPlatformDisplay");
    g_egl.fn_get_platform_display_ext = loadSym(EglGetPlatformDisplayExtFn, egl_h, "eglGetPlatformDisplayEXT");
    g_egl.fn_initialize = loadSym(EglInitializeFn, egl_h, "eglInitialize");
    g_egl.fn_terminate = loadSym(EglTerminateFn, egl_h, "eglTerminate");
    g_egl.fn_query_string = loadSym(EglQueryStringFn, egl_h, "eglQueryString");
    g_egl.fn_bind_api = loadSym(EglBindApiFn, egl_h, "eglBindAPI");
    g_egl.fn_choose_config = loadSym(EglChooseConfigFn, egl_h, "eglChooseConfig");
    g_egl.fn_create_window_surface = loadSym(EglCreateWindowSurfaceFn, egl_h, "eglCreateWindowSurface");
    g_egl.fn_destroy_surface = loadSym(EglDestroySurfaceFn, egl_h, "eglDestroySurface");
    g_egl.fn_create_context = loadSym(EglCreateContextFn, egl_h, "eglCreateContext");
    g_egl.fn_destroy_context = loadSym(EglDestroyContextFn, egl_h, "eglDestroyContext");
    g_egl.fn_make_current = loadSym(EglMakeCurrentFn, egl_h, "eglMakeCurrent");
    g_egl.fn_swap_buffers = loadInterposableSym(EglSwapBuffersFn, egl_h, "eglSwapBuffers");
    g_egl.fn_swap_interval = loadSym(EglSwapIntervalFn, egl_h, "eglSwapInterval");
    g_egl.fn_get_proc = loadSym(EglGetProcAddressFn, egl_h, "eglGetProcAddress");
    g_egl.fn_wl_egl_create = loadSym(WlEglWindowCreateFn, wl_egl_h, "wl_egl_window_create");
    g_egl.fn_wl_egl_resize = loadSym(WlEglWindowResizeFn, wl_egl_h, "wl_egl_window_resize");
    g_egl.fn_wl_egl_destroy = loadSym(WlEglWindowDestroyFn, wl_egl_h, "wl_egl_window_destroy");

    if (g_egl.fn_get_platform_display_ext == null) {
        if (g_egl.fn_get_proc) |ep| {
            if (ep("eglGetPlatformDisplayEXT")) |p| {
                g_egl.fn_get_platform_display_ext = @ptrCast(@alignCast(p));
            }
        }
    }

    const init_fn = g_egl.fn_initialize orelse return false;
    const bind_fn = g_egl.fn_bind_api orelse return false;
    const choose_fn = g_egl.fn_choose_config orelse return false;
    if (g_egl.fn_create_window_surface == null or g_egl.fn_create_context == null or
        g_egl.fn_make_current == null or g_egl.fn_swap_buffers == null or
        g_egl.fn_wl_egl_create == null) return false;

    const disp_res = acquireWaylandEglDisplay(
        wl_display,
        g_egl.fn_get_platform_display,
        g_egl.fn_get_platform_display_ext,
        g_egl.fn_get_display,
        init_fn,
    );
    const edpy = disp_res.display orelse return false;
    if (bind_fn(EGL_OPENGL_API) == 0) return false;

    const cfg_rgba_d24s8 = [_]c_int{
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_ALPHA_SIZE, 8,
        EGL_DEPTH_SIZE, 24,
        EGL_STENCIL_SIZE, 8,
        EGL_NONE,
    };
    const cfg_rgb_d24s8 = [_]c_int{
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_DEPTH_SIZE, 24,
        EGL_STENCIL_SIZE, 8,
        EGL_NONE,
    };
    const cfg_rgba_d16 = [_]c_int{
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_DEPTH_SIZE, 16,
        EGL_NONE,
    };
    const cfg_simple = [_]c_int{
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
        EGL_NONE,
    };

    var cfg: ?*anyopaque = null;
    var ncfg: c_int = 0;
    const cfg_candidates = [_][*]const c_int{
        &cfg_rgba_d24s8,
        &cfg_rgb_d24s8,
        &cfg_rgba_d16,
        &cfg_simple,
    };
    for (cfg_candidates) |cand| {
        if (choose_fn(edpy, cand, &cfg, 1, &ncfg) != 0 and ncfg > 0 and cfg != null) break;
        cfg = null;
        ncfg = 0;
    }
    if (cfg == null) return false;

    if (glTraceEnabled()) {
        const vendor_s: []const u8 = if (g_egl.fn_query_string) |qs|
            (if (qs(edpy, EGL_VENDOR)) |v| std.mem.span(v) else "unknown")
        else
            "unknown";
        std.debug.print("vodka-gl: Wayland EGL {d}.{d} initialized via {s} (vendor={s})\n", .{
            disp_res.major,
            disp_res.minor,
            @tagName(disp_res.path),
            vendor_s,
        });
    }

    g_egl.egl_display = edpy;
    g_egl.egl_config = cfg;
    g_egl.available = true;
    gui_thunks.registerWaylandOpenGlResizeCallback(&onWaylandOpenGlResize);
    return true;
}

fn ensureGlxLoaded() bool {
    if (g_glx.probed) return g_glx.available;
    g_glx.probed = true;

    const gl_h = dlopenMultiarch(&.{ "libGL.so.1", "libGLX.so.0" }, RTLD_NOW | RTLD_GLOBAL) orelse return false;
    g_glx.gl_lib = gl_h;
    g_glx.x11_lib = dlopenMultiarch(&.{ "libX11.so.6", "libX11.so" }, RTLD_NOW | RTLD_LOCAL);

    g_glx.fn_get_proc = loadSym(GlxGetProcAddressFn, gl_h, "glXGetProcAddressARB") orelse
        loadSym(GlxGetProcAddressFn, gl_h, "glXGetProcAddress");
    g_glx.fn_choose_fbconfig = loadSym(GlxChooseFBConfigFn, gl_h, "glXChooseFBConfig");
    g_glx.fn_get_fbconfig_attrib = loadSym(GlxGetFBConfigAttribFn, gl_h, "glXGetFBConfigAttrib");
    g_glx.fn_create_new_context = loadSym(GlxCreateNewContextFn, gl_h, "glXCreateNewContext");
    g_glx.fn_destroy_context = loadSym(GlxDestroyContextFn, gl_h, "glXDestroyContext");
    g_glx.fn_make_current = loadInterposableSym(GlxMakeCurrentFn, gl_h, "glXMakeCurrent");
    g_glx.fn_swap_buffers = loadInterposableSym(GlxSwapBuffersFn, gl_h, "glXSwapBuffers");
    g_glx.fn_default_screen = loadSym(XDefaultScreenFn, g_glx.x11_lib, "XDefaultScreen");
    g_glx.fn_xfree = loadSym(XFreeFn, g_glx.x11_lib, "XFree");
    g_glx.fn_get_win_attrs = loadSym(XGetWindowAttributesFn, g_glx.x11_lib, "XGetWindowAttributes");
    g_glx.fn_visual_id = loadSym(XVisualIDFromVisualFn, g_glx.x11_lib, "XVisualIDFromVisual");

    if (g_glx.fn_get_proc) |gp| {
        if (gp("glXCreateContextAttribsARB")) |p| g_glx.fn_create_context_attribs = @ptrCast(@alignCast(p));
        if (gp("glXSwapIntervalEXT")) |p| g_glx.fn_swap_interval_ext = @ptrCast(@alignCast(p));
        if (gp("glXSwapIntervalMESA")) |p| g_glx.fn_swap_interval_mesa = @ptrCast(@alignCast(p));
        if (gp("glXSwapIntervalSGI")) |p| g_glx.fn_swap_interval_sgi = @ptrCast(@alignCast(p));
    }

    g_glx.available = (g_glx.fn_get_proc != null and g_glx.fn_make_current != null and g_glx.fn_swap_buffers != null);
    return g_glx.available;
}

fn resolveHostGlSym(name: [*:0]const u8) ?*anyopaque {
    if (g_egl.available) {
        if (g_egl.fn_get_proc) |ep| {
            if (ep(name)) |p| return p;
        }
    }
    if (!ensureGlxLoaded()) return null;
    if (g_glx.fn_get_proc) |gp| {
        if (gp(name)) |p| return p;
    }
    if (g_glx.gl_lib) |h| {
        if (dlsym(h, name)) |p| return p;
    }
    return null;
}

// ============================================================================
// x86_64 Win64 -> SysV Generic Trampoline Pool (up to 12 int/ptr args)
// ============================================================================

pub fn glWin64ToSysvTrampoline() callconv(.naked) void {
    if (builtin.cpu.arch == .x86_64) {
        asm volatile (
            \\push %%rdi
            \\push %%rsi
            \\sub $0xd8, %%rsp
            \\movups %%xmm6, 0x30(%%rsp)
            \\movups %%xmm7, 0x40(%%rsp)
            \\movups %%xmm8, 0x50(%%rsp)
            \\movups %%xmm9, 0x60(%%rsp)
            \\movups %%xmm10, 0x70(%%rsp)
            \\movups %%xmm11, 0x80(%%rsp)
            \\movups %%xmm12, 0x90(%%rsp)
            \\movups %%xmm13, 0xa0(%%rsp)
            \\movups %%xmm14, 0xb0(%%rsp)
            \\movups %%xmm15, 0xc0(%%rsp)
            \\mov %%rcx, %%rdi
            \\mov %%rdx, %%rsi
            \\mov %%r8, %%rdx
            \\mov %%r9, %%rcx
            \\mov 0x110(%%rsp), %%r8
            \\mov 0x118(%%rsp), %%r9
            \\mov 0x120(%%rsp), %%rax
            \\mov %%rax, 0x00(%%rsp)
            \\mov 0x128(%%rsp), %%rax
            \\mov %%rax, 0x08(%%rsp)
            \\mov 0x130(%%rsp), %%rax
            \\mov %%rax, 0x10(%%rsp)
            \\mov 0x138(%%rsp), %%rax
            \\mov %%rax, 0x18(%%rsp)
            \\mov 0x140(%%rsp), %%rax
            \\mov %%rax, 0x20(%%rsp)
            \\mov 0x148(%%rsp), %%rax
            \\mov %%rax, 0x28(%%rsp)
            \\call *%%r11
            \\movups 0x30(%%rsp), %%xmm6
            \\movups 0x40(%%rsp), %%xmm7
            \\movups 0x50(%%rsp), %%xmm8
            \\movups 0x60(%%rsp), %%xmm9
            \\movups 0x70(%%rsp), %%xmm10
            \\movups 0x80(%%rsp), %%xmm11
            \\movups 0x90(%%rsp), %%xmm12
            \\movups 0xa0(%%rsp), %%xmm13
            \\movups 0xb0(%%rsp), %%xmm14
            \\movups 0xc0(%%rsp), %%xmm15
            \\add $0xd8, %%rsp
            \\pop %%rsi
            \\pop %%rdi
            \\ret
        );
    }
}

const MAX_GL_THUNKS: usize = 2048;
const THUNK_STRIDE: usize = 24;
const GlThunkCacheEntry = struct {
    host_ptr: usize = 0,
    stub_addr: usize = 0,
};

var g_thunk_pool: ?[*]u8 = null;
var g_thunk_count: usize = 0;
var g_thunk_cache: [MAX_GL_THUNKS]GlThunkCacheEntry = @splat(.{});

fn emitWin64ToSysvStub(host_fn: *anyopaque) usize {
    if (builtin.cpu.arch != .x86_64) return @intFromPtr(host_fn);
    glLock();
    defer glUnlock();

    const host_addr = @intFromPtr(host_fn);
    for (0..g_thunk_count) |i| {
        if (g_thunk_cache[i].host_ptr == host_addr) return g_thunk_cache[i].stub_addr;
    }
    if (g_thunk_count >= MAX_GL_THUNKS) return 0;

    if (g_thunk_pool == null) {
        const mem = mmap(null, MAX_GL_THUNKS * THUNK_STRIDE, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (mem == null or @intFromPtr(mem.?) == std.math.maxInt(usize)) return 0;
        g_thunk_pool = @ptrCast(mem.?);
    }

    const idx = g_thunk_count;
    const stub = g_thunk_pool.? + idx * THUNK_STRIDE;
    const tramp_addr = @intFromPtr(&glWin64ToSysvTrampoline);

    // 49 BB <imm64 host_addr>   ; movabs r11, host_addr
    // 48 B8 <imm64 tramp_addr>  ; movabs rax, glWin64ToSysvTrampoline
    // FF E0                     ; jmp rax
    stub[0] = 0x49;
    stub[1] = 0xBB;
    std.mem.writeInt(u64, stub[2..10], host_addr, .little);
    stub[10] = 0x48;
    stub[11] = 0xB8;
    std.mem.writeInt(u64, stub[12..20], tramp_addr, .little);
    stub[20] = 0xFF;
    stub[21] = 0xE0;
    stub[22] = 0x90;
    stub[23] = 0x90;

    const stub_addr = @intFromPtr(stub);
    g_thunk_cache[idx] = .{ .host_ptr = host_addr, .stub_addr = stub_addr };
    g_thunk_count += 1;
    return stub_addr;
}

// ============================================================================
// Typed Win64 -> SysV Wrappers for OpenGL Functions Taking Scalar Float/Double Args
// (Win64 passes arg N in xmm(N-1) if float; SysV packs floats separately into xmm0..)
// ============================================================================

fn glWrap_f1(comptime name: [*:0]const u8) type {
    return struct {
        fn call(a: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(a);
        }
    };
}
fn glWrap_d1(comptime name: [*:0]const u8) type {
    return struct {
        fn call(a: f64) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (f64) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(a);
        }
    };
}
fn glWrap_f2(comptime name: [*:0]const u8) type {
    return struct {
        fn call(a: f32, b: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (f32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(a, b);
        }
    };
}
fn glWrap_d2(comptime name: [*:0]const u8) type {
    return struct {
        fn call(a: f64, b: f64) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (f64, f64) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(a, b);
        }
    };
}
fn glWrap_f3(comptime name: [*:0]const u8) type {
    return struct {
        fn call(a: f32, b: f32, c: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (f32, f32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(a, b, c);
        }
    };
}
fn glWrap_f4(comptime name: [*:0]const u8) type {
    return struct {
        fn call(a: f32, b: f32, c: f32, d: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (f32, f32, f32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(a, b, c, d);
        }
    };
}
fn glWrap_d6(comptime name: [*:0]const u8) type {
    return struct {
        fn call(a: f64, b: f64, c: f64, d: f64, e: f64, g: f64) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (f64, f64, f64, f64, f64, f64) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(a, b, c, d, e, g);
        }
    };
}
fn glWrap_if1(comptime name: [*:0]const u8) type {
    return struct {
        fn call(p0: i32, a: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (i32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(p0, a);
        }
    };
}
fn glWrap_if2(comptime name: [*:0]const u8) type {
    return struct {
        fn call(p0: i32, a: f32, b: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (i32, f32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(p0, a, b);
        }
    };
}
fn glWrap_if3(comptime name: [*:0]const u8) type {
    return struct {
        fn call(p0: i32, a: f32, b: f32, c: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (i32, f32, f32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(p0, a, b, c);
        }
    };
}
fn glWrap_if4(comptime name: [*:0]const u8) type {
    return struct {
        fn call(p0: i32, a: f32, b: f32, c: f32, d: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (i32, f32, f32, f32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(p0, a, b, c, d);
        }
    };
}
fn glWrap_iif1(comptime name: [*:0]const u8) type {
    return struct {
        fn call(p0: u32, p1: u32, a: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (u32, u32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(p0, p1, a);
        }
    };
}
fn glWrap_iif2(comptime name: [*:0]const u8) type {
    return struct {
        fn call(p0: u32, p1: i32, a: f32, b: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (u32, i32, f32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(p0, p1, a, b);
        }
    };
}
fn glWrap_iif3(comptime name: [*:0]const u8) type {
    return struct {
        fn call(p0: u32, p1: i32, a: f32, b: f32, c: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (u32, i32, f32, f32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(p0, p1, a, b, c);
        }
    };
}
fn glWrap_iif4(comptime name: [*:0]const u8) type {
    return struct {
        fn call(p0: u32, p1: i32, a: f32, b: f32, c: f32, d: f32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (u32, i32, f32, f32, f32, f32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(p0, p1, a, b, c, d);
        }
    };
}
fn glWrap_fi(comptime name: [*:0]const u8) type {
    return struct {
        fn call(a: f32, p0: u8) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (f32, u8) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(a, p0);
        }
    };
}
fn glWrap_iifi(comptime name: [*:0]const u8) type {
    return struct {
        fn call(p0: u32, p1: i32, a: f32, p2: i32) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (u32, i32, f32, i32) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(p0, p1, a, p2);
        }
    };
}
fn glWrap_id2(comptime name: [*:0]const u8) type {
    return struct {
        fn call(p0: u32, a: f64, b: f64) callconv(win64_cc) void {
            const S = struct { var p: ?*const fn (u32, f64, f64) callconv(.c) void = null; };
            if (S.p == null) {
                if (resolveHostGlSym(name)) |raw| S.p = @ptrCast(@alignCast(raw));
            }
            if (S.p) |f| f(p0, a, b);
        }
    };
}

fn resolveTypedFloatGlWrapper(name: []const u8) ?usize {
    const map = .{
        .{ "glClearColor", @intFromPtr(&glWrap_f4("glClearColor").call) },
        .{ "glBlendColor", @intFromPtr(&glWrap_f4("glBlendColor").call) },
        .{ "glClearDepth", @intFromPtr(&glWrap_d1("glClearDepth").call) },
        .{ "glClearDepthf", @intFromPtr(&glWrap_f1("glClearDepthf").call) },
        .{ "glDepthRange", @intFromPtr(&glWrap_d2("glDepthRange").call) },
        .{ "glDepthRangef", @intFromPtr(&glWrap_f2("glDepthRangef").call) },
        .{ "glDepthRangeIndexed", @intFromPtr(&glWrap_id2("glDepthRangeIndexed").call) },
        .{ "glLineWidth", @intFromPtr(&glWrap_f1("glLineWidth").call) },
        .{ "glPointSize", @intFromPtr(&glWrap_f1("glPointSize").call) },
        .{ "glMinSampleShading", @intFromPtr(&glWrap_f1("glMinSampleShading").call) },
        .{ "glMinSampleShadingARB", @intFromPtr(&glWrap_f1("glMinSampleShadingARB").call) },
        .{ "glPolygonOffset", @intFromPtr(&glWrap_f2("glPolygonOffset").call) },
        .{ "glSampleCoverage", @intFromPtr(&glWrap_fi("glSampleCoverage").call) },
        .{ "glAlphaFunc", @intFromPtr(&glWrap_if1("glAlphaFunc").call) },
        .{ "glPixelStoref", @intFromPtr(&glWrap_if1("glPixelStoref").call) },
        .{ "glPixelTransferf", @intFromPtr(&glWrap_if1("glPixelTransferf").call) },
        .{ "glPixelZoom", @intFromPtr(&glWrap_f2("glPixelZoom").call) },
        .{ "glPointParameterf", @intFromPtr(&glWrap_if1("glPointParameterf").call) },
        .{ "glTexParameterf", @intFromPtr(&glWrap_iif1("glTexParameterf").call) },
        .{ "glTextureParameterf", @intFromPtr(&glWrap_iif1("glTextureParameterf").call) },
        .{ "glSamplerParameterf", @intFromPtr(&glWrap_iif1("glSamplerParameterf").call) },
        .{ "glTexEnvf", @intFromPtr(&glWrap_iif1("glTexEnvf").call) },
        .{ "glTexGenf", @intFromPtr(&glWrap_iif1("glTexGenf").call) },
        .{ "glMaterialf", @intFromPtr(&glWrap_iif1("glMaterialf").call) },
        .{ "glLightf", @intFromPtr(&glWrap_iif1("glLightf").call) },
        .{ "glLightModelf", @intFromPtr(&glWrap_if1("glLightModelf").call) },
        .{ "glFogf", @intFromPtr(&glWrap_if1("glFogf").call) },
        .{ "glUniform1f", @intFromPtr(&glWrap_if1("glUniform1f").call) },
        .{ "glUniform2f", @intFromPtr(&glWrap_if2("glUniform2f").call) },
        .{ "glUniform3f", @intFromPtr(&glWrap_if3("glUniform3f").call) },
        .{ "glUniform4f", @intFromPtr(&glWrap_if4("glUniform4f").call) },
        .{ "glUniform1fARB", @intFromPtr(&glWrap_if1("glUniform1fARB").call) },
        .{ "glUniform2fARB", @intFromPtr(&glWrap_if2("glUniform2fARB").call) },
        .{ "glUniform3fARB", @intFromPtr(&glWrap_if3("glUniform3fARB").call) },
        .{ "glUniform4fARB", @intFromPtr(&glWrap_if4("glUniform4fARB").call) },
        .{ "glProgramUniform1f", @intFromPtr(&glWrap_iif1("glProgramUniform1f").call) },
        .{ "glProgramUniform2f", @intFromPtr(&glWrap_iif2("glProgramUniform2f").call) },
        .{ "glProgramUniform3f", @intFromPtr(&glWrap_iif3("glProgramUniform3f").call) },
        .{ "glProgramUniform4f", @intFromPtr(&glWrap_iif4("glProgramUniform4f").call) },
        .{ "glVertexAttrib1f", @intFromPtr(&glWrap_if1("glVertexAttrib1f").call) },
        .{ "glVertexAttrib2f", @intFromPtr(&glWrap_if2("glVertexAttrib2f").call) },
        .{ "glVertexAttrib3f", @intFromPtr(&glWrap_if3("glVertexAttrib3f").call) },
        .{ "glVertexAttrib4f", @intFromPtr(&glWrap_if4("glVertexAttrib4f").call) },
        .{ "glClearBufferfi", @intFromPtr(&glWrap_iifi("glClearBufferfi").call) },
        .{ "glColor3f", @intFromPtr(&glWrap_f3("glColor3f").call) },
        .{ "glColor4f", @intFromPtr(&glWrap_f4("glColor4f").call) },
        .{ "glNormal3f", @intFromPtr(&glWrap_f3("glNormal3f").call) },
        .{ "glVertex2f", @intFromPtr(&glWrap_f2("glVertex2f").call) },
        .{ "glVertex3f", @intFromPtr(&glWrap_f3("glVertex3f").call) },
        .{ "glVertex4f", @intFromPtr(&glWrap_f4("glVertex4f").call) },
        .{ "glTexCoord1f", @intFromPtr(&glWrap_f1("glTexCoord1f").call) },
        .{ "glTexCoord2f", @intFromPtr(&glWrap_f2("glTexCoord2f").call) },
        .{ "glTexCoord3f", @intFromPtr(&glWrap_f3("glTexCoord3f").call) },
        .{ "glTexCoord4f", @intFromPtr(&glWrap_f4("glTexCoord4f").call) },
        .{ "glMultiTexCoord2f", @intFromPtr(&glWrap_if2("glMultiTexCoord2f").call) },
        .{ "glTranslatef", @intFromPtr(&glWrap_f3("glTranslatef").call) },
        .{ "glScalef", @intFromPtr(&glWrap_f3("glScalef").call) },
        .{ "glRotatef", @intFromPtr(&glWrap_f4("glRotatef").call) },
        .{ "glOrtho", @intFromPtr(&glWrap_d6("glOrtho").call) },
        .{ "glFrustum", @intFromPtr(&glWrap_d6("glFrustum").call) },
        .{ "glViewportIndexedf", @intFromPtr(&glWrap_if4("glViewportIndexedf").call) },
        .{ "glPatchParameterf", @intFromPtr(&glWrap_if1("glPatchParameterf").call) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, name, entry[0])) return entry[1];
    }
    return null;
}

// ============================================================================
// WGL Context & Pixel Format Management
// ============================================================================

pub const PixelFormatDescriptor = extern struct {
    nSize: u16 = 40,
    nVersion: u16 = 1,
    dwFlags: u32 = 0x00000025, // PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER
    iPixelType: u8 = 0, // PFD_TYPE_RGBA
    cColorBits: u8 = 32,
    cRedBits: u8 = 8,
    cRedShift: u8 = 16,
    cGreenBits: u8 = 8,
    cGreenShift: u8 = 8,
    cBlueBits: u8 = 8,
    cBlueShift: u8 = 0,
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
    iLayerType: u8 = 0, // PFD_MAIN_PLANE
    bReserved: u8 = 0,
    dwLayerMask: u32 = 0,
    dwVisibleMask: u32 = 0,
    dwDamageMask: u32 = 0,
};

const WglContext = struct {
    in_use: bool = false,
    is_egl: bool = false,
    handle: usize = 0,
    display: ?*anyopaque = null,
    glx_ctx: ?*anyopaque = null,
    egl_surface: ?*anyopaque = null,
    wl_egl_win: ?*anyopaque = null,
    x11_window: u64 = 0,
    hwnd: usize = 0,
};

const MAX_WGL_CONTEXTS: usize = 32;
var g_wgl_contexts: [MAX_WGL_CONTEXTS]WglContext = @splat(.{});
var g_next_wgl_handle: usize = 0x6100_0001;
var g_swap_interval: i32 = 1;

fn onWaylandOpenGlResize(hwnd: usize, w: i32, h: i32) void {
    const resize_fn = g_egl.fn_wl_egl_resize orelse return;
    if (w <= 0 or h <= 0) return;
    glLock();
    defer glUnlock();
    for (&g_wgl_contexts) |*c| {
        if (c.in_use and c.is_egl and c.hwnd == hwnd) {
            if (c.wl_egl_win) |ew| resize_fn(ew, w, h, 0, 0);
        }
    }
}

fn findEglSurfaceForHwnd(hwnd: usize) ?*anyopaque {
    for (&g_wgl_contexts) |*c| {
        if (c.in_use and c.is_egl and c.hwnd == hwnd and c.egl_surface != null) return c.egl_surface;
    }
    return null;
}

fn createWlEglContextInternal(hdc: usize, share_hglrc: usize, attrib_list: ?[*]const i32) usize {
    const wh = gui_thunks.getWindowWaylandHandles(hdc) orelse return 0;
    if (!ensureWlEglLoaded(wh.wl_display)) return 0;
    const edpy = g_egl.egl_display orelse return 0;
    const cfg = g_egl.egl_config orelse return 0;
    const wl_create = g_egl.fn_wl_egl_create orelse return 0;
    const surf_create = g_egl.fn_create_window_surface orelse return 0;
    const ctx_create = g_egl.fn_create_context orelse return 0;

    const wl_egl_win = wl_create(wh.wl_surface, @intCast(@max(wh.width, 1)), @intCast(@max(wh.height, 1))) orelse return 0;
    const egl_surf = surf_create(edpy, cfg, wl_egl_win, null) orelse {
        if (g_egl.fn_wl_egl_destroy) |wd| wd(wl_egl_win);
        return 0;
    };

    var share_ctx: ?*anyopaque = null;
    if (findWglContext(share_hglrc)) |sc| {
        if (sc.is_egl) share_ctx = sc.glx_ctx;
    }

    var egl_ctx: ?*anyopaque = null;
    if (attrib_list) |al| {
        var maj: c_int = 3;
        var min: c_int = 3;
        var prof: c_int = EGL_CONTEXT_OPENGL_COMPATIBILITY_PROFILE_BIT;
        var in_i: usize = 0;
        while (in_i < 30) : (in_i += 2) {
            const k = al[in_i];
            if (k == 0) break;
            const v = al[in_i + 1];
            if (k == GLX_CONTEXT_MAJOR_VERSION_ARB) maj = v;
            if (k == GLX_CONTEXT_MINOR_VERSION_ARB) min = v;
            if (k == GLX_CONTEXT_PROFILE_MASK_ARB and v != 0) prof = v;
        }
        const cattrs = [_]c_int{
            EGL_CONTEXT_MAJOR_VERSION, maj,
            EGL_CONTEXT_MINOR_VERSION, min,
            EGL_CONTEXT_OPENGL_PROFILE_MASK, prof,
            EGL_NONE,
        };
        egl_ctx = ctx_create(edpy, cfg, share_ctx, &cattrs);
    }
    if (egl_ctx == null) {
        const def_attrs = [_]c_int{
            EGL_CONTEXT_MAJOR_VERSION, 3,
            EGL_CONTEXT_MINOR_VERSION, 3,
            EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_COMPATIBILITY_PROFILE_BIT,
            EGL_NONE,
        };
        egl_ctx = ctx_create(edpy, cfg, share_ctx, &def_attrs);
    }
    if (egl_ctx == null) {
        const bare = [_]c_int{EGL_NONE};
        egl_ctx = ctx_create(edpy, cfg, share_ctx, &bare);
    }
    if (egl_ctx == null) {
        if (g_egl.fn_destroy_surface) |ds| _ = ds(edpy, egl_surf);
        if (g_egl.fn_wl_egl_destroy) |wd| wd(wl_egl_win);
        return 0;
    }

    glLock();
    defer glUnlock();
    for (&g_wgl_contexts) |*slot| {
        if (!slot.in_use) {
            const h = g_next_wgl_handle;
            g_next_wgl_handle += 1;
            slot.* = .{
                .in_use = true,
                .is_egl = true,
                .handle = h,
                .display = edpy,
                .glx_ctx = egl_ctx,
                .egl_surface = egl_surf,
                .wl_egl_win = wl_egl_win,
                .x11_window = 0,
                .hwnd = hdc,
            };
            if (glTraceEnabled()) std.debug.print("vodka-gl: createWlEglContext OK hglrc=0x{x} hdc=0x{x} ({d}x{d})\n", .{ h, hdc, wh.width, wh.height });
            return h;
        }
    }
    if (g_egl.fn_destroy_context) |dc| _ = dc(edpy, egl_ctx);
    if (g_egl.fn_destroy_surface) |ds| _ = ds(edpy, egl_surf);
    if (g_egl.fn_wl_egl_destroy) |wd| wd(wl_egl_win);
    return 0;
}

threadlocal var tls_cur_hglrc: usize = 0;
threadlocal var tls_cur_hdc: usize = 0;

const MAX_DC_PF: usize = 32;
const DcPixelFormat = struct {
    hdc: usize = 0,
    pf: i32 = 0,
};
var g_dc_pfs: [MAX_DC_PF]DcPixelFormat = @splat(.{});

fn findWglContext(hglrc: usize) ?*WglContext {
    if (hglrc == 0) return null;
    for (&g_wgl_contexts) |*c| {
        if (c.in_use and c.handle == hglrc) return c;
    }
    return null;
}

fn selectMatchingFBConfig(display: *anyopaque, x11_window: u64) ?*anyopaque {
    const choose_fn = g_glx.fn_choose_fbconfig orelse return null;
    const screen: c_int = if (g_glx.fn_default_screen) |ds| ds(display) else 0;

    var target_vid: u64 = 0;
    if (x11_window != 0) {
        if (g_glx.fn_get_win_attrs) |gwa| {
            var attrs: [256]u8 = @splat(0);
            if (gwa(display, x11_window, &attrs) != 0) {
                // XWindowAttributes on x86_64 Linux: visual pointer is at offset 24
                const vis_ptr_val = std.mem.readInt(usize, attrs[24..32], .little);
                if (vis_ptr_val >= 0x10000) {
                    if (g_glx.fn_visual_id) |vid_fn| {
                        target_vid = vid_fn(@ptrFromInt(vis_ptr_val));
                    }
                }
            }
        }
    }

    const attribs = [_]c_int{
        GLX_X_RENDERABLE, 1,
        GLX_DRAWABLE_TYPE, GLX_WINDOW_BIT,
        GLX_RENDER_TYPE, GLX_RGBA_BIT,
        GLX_DOUBLEBUFFER, 1,
        GLX_RED_SIZE, 8,
        GLX_GREEN_SIZE, 8,
        GLX_BLUE_SIZE, 8,
        GLX_DEPTH_SIZE, 24,
        GLX_STENCIL_SIZE, 8,
        0,
    };
    var count: c_int = 0;
    const list = choose_fn(display, screen, &attribs, &count) orelse blk: {
        const simple = [_]c_int{ GLX_DOUBLEBUFFER, 1, GLX_RGBA_BIT, 1, 0 };
        break :blk choose_fn(display, screen, &simple, &count) orelse return null;
    };
    defer if (g_glx.fn_xfree) |xf| {
        _ = xf(@ptrCast(list));
    };
    if (count <= 0) return null;

    const n: usize = @intCast(count);
    if (target_vid != 0) {
        if (g_glx.fn_get_fbconfig_attrib) |get_attr| {
            for (0..n) |i| {
                const cfg = list[i] orelse continue;
                var vid: c_int = 0;
                if (get_attr(display, cfg, GLX_VISUAL_ID, &vid) == 0 and @as(u64, @intCast(@as(u32, @bitCast(vid)))) == target_vid) {
                    return cfg;
                }
            }
        }
    }
    return list[0];
}

fn createWglContextInternal(hdc: usize, share_hglrc: usize, attrib_list: ?[*]const i32) usize {
    gui_thunks.setWindowPresentationMode(hdc, .opengl_drawable);
    if (!gui_thunks.shouldUseX11()) {
        return createWlEglContextInternal(hdc, share_hglrc, attrib_list);
    }
    if (!ensureGlxLoaded()) return 0;
    const xh = gui_thunks.getWindowX11Handles(hdc) orelse return 0;
    gui_thunks.setWindowPresentationMode(hdc, .opengl_drawable);
    const fb = selectMatchingFBConfig(xh.display, xh.window) orelse return 0;

    var share_glx: ?*anyopaque = null;
    if (findWglContext(share_hglrc)) |sc| share_glx = sc.glx_ctx;

    var glx_ctx: ?*anyopaque = null;
    if (g_glx.fn_create_context_attribs) |cca| {
        if (attrib_list) |al| {
            var glx_attrs: [32]c_int = @splat(0);
            var out_i: usize = 0;
            var in_i: usize = 0;
            while (in_i < 30 and out_i + 2 < glx_attrs.len) : (in_i += 2) {
                const k = al[in_i];
                if (k == 0) break;
                const v = al[in_i + 1];
                if (k == GLX_CONTEXT_MAJOR_VERSION_ARB or
                    k == GLX_CONTEXT_MINOR_VERSION_ARB or
                    k == GLX_CONTEXT_FLAGS_ARB or
                    k == GLX_CONTEXT_PROFILE_MASK_ARB)
                {
                    glx_attrs[out_i] = k;
                    glx_attrs[out_i + 1] = v;
                    out_i += 2;
                }
            }
            glx_attrs[out_i] = 0;
            glx_ctx = cca(xh.display, fb, share_glx, 1, &glx_attrs);
        } else {
            // Default: try OpenGL 3.3 compatibility profile, then fallback to glXCreateNewContext
            const def_attrs = [_]c_int{
                GLX_CONTEXT_MAJOR_VERSION_ARB, 3,
                GLX_CONTEXT_MINOR_VERSION_ARB, 3,
                GLX_CONTEXT_PROFILE_MASK_ARB, 2, // Compatibility profile
                0,
            };
            glx_ctx = cca(xh.display, fb, share_glx, 1, &def_attrs);
        }
    }
    if (glx_ctx == null) {
        if (g_glx.fn_create_new_context) |cnc| {
            glx_ctx = cnc(xh.display, fb, GLX_RGBA_TYPE, share_glx, 1);
        }
    }
    if (glx_ctx == null) {
        if (glTraceEnabled()) std.debug.print("vodka-gl: createWglContext FAILED hdc=0x{x} win=0x{x}\n", .{ hdc, xh.window });
        return 0;
    }

    glLock();
    defer glUnlock();
    for (&g_wgl_contexts) |*slot| {
        if (!slot.in_use) {
            const h = g_next_wgl_handle;
            g_next_wgl_handle += 1;
            slot.* = .{
                .in_use = true,
                .handle = h,
                .display = xh.display,
                .glx_ctx = glx_ctx,
                .x11_window = xh.window,
                .hwnd = hdc,
            };
            const Once = struct { var logged: bool = false; };
            if (!Once.logged or glTraceEnabled()) {
                std.debug.print("vodka-gl: createWglContext OK hglrc=0x{x} hdc=0x{x} win=0x{x} fb={*}\n", .{ h, hdc, xh.window, fb });
            }
            Once.logged = true;
            return h;
        }
    }
    if (g_glx.fn_destroy_context) |dc| dc(xh.display, glx_ctx);
    return 0;
}

// ============================================================================
// GDI Pixel Format & SwapBuffers Thunks
// ============================================================================

pub fn thunkChoosePixelFormat(_: usize, _: ?*const PixelFormatDescriptor) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkDescribePixelFormat(_: usize, i_pf: i32, n_bytes: u32, ppfd: ?*PixelFormatDescriptor) callconv(win64_cc) i32 {
    if (ppfd) |pfd| {
        if (n_bytes >= @sizeOf(PixelFormatDescriptor)) {
            pfd.* = .{};
        }
    }
    _ = i_pf;
    return 1; // total number of supported pixel formats
}

pub fn thunkGetPixelFormat(hdc: usize) callconv(win64_cc) i32 {
    for (&g_dc_pfs) |*e| {
        if (e.hdc == hdc and e.pf != 0) return e.pf;
    }
    return 1;
}

pub fn thunkSetPixelFormat(hdc: usize, pf: i32, _: ?*const PixelFormatDescriptor) callconv(win64_cc) i32 {
    gui_thunks.setWindowPresentationMode(hdc, .opengl_drawable);
    for (&g_dc_pfs) |*e| {
        if (e.hdc == hdc or e.hdc == 0) {
            e.hdc = hdc;
            e.pf = if (pf > 0) pf else 1;
            return 1;
        }
    }
    return 1;
}

pub fn thunkSwapBuffers(hdc: usize) callconv(win64_cc) i32 {
    gui_thunks.noteWindowPresented(hdc, .opengl_drawable);
    if (g_egl.available) {
        if (g_egl.fn_swap_buffers) |esb| {
            if (g_egl.egl_display) |edpy| {
                const surf = findEglSurfaceForHwnd(hdc) orelse (if (findWglContext(tls_cur_hglrc)) |c| c.egl_surface else null);
                if (surf != null) {
                    _ = esb(edpy, surf);
                    return 1;
                }
            }
        }
    }
    if (g_glx.available) {
        if (g_glx.fn_swap_buffers) |sb| {
            const S = struct {
                var n: u32 = 0;
                var sized_logged: bool = false;
            };
            S.n +%= 1;
            if (gui_thunks.getWindowX11Handles(hdc)) |xh| {
                const verbose = glTraceEnabled() and (S.n <= 5 or (S.n % 120) == 0);
                if (verbose or !S.sized_logged) {
                    std.debug.print("vodka-gl: SwapBuffers #{d} hdc=0x{x} win=0x{x} ({d}x{d})\n", .{ S.n, hdc, xh.window, xh.width, xh.height });
                    S.sized_logged = true;
                }
                sb(xh.display, xh.window);
            } else if (findWglContext(tls_cur_hglrc)) |ctx| {
                if (ctx.display) |d| {
                    if (ctx.x11_window != 0) {
                        if (glTraceEnabled() and (S.n <= 5 or (S.n % 120) == 0)) {
                            std.debug.print("vodka-gl: SwapBuffers(fallback) #{d} win=0x{x}\n", .{ S.n, ctx.x11_window });
                        }
                        sb(d, ctx.x11_window);
                    }
                }
            }
        }
    }
    return 1;
}

// ============================================================================
// WGL Core & Extension Thunks
// ============================================================================

pub fn thunkWglCreateContext(hdc: usize) callconv(win64_cc) usize {
    return createWglContextInternal(hdc, 0, null);
}

pub fn thunkWglCreateContextAttribsARB(hdc: usize, share_ctx: usize, attrib_list: ?[*]const i32) callconv(win64_cc) usize {
    return createWglContextInternal(hdc, share_ctx, attrib_list);
}

pub fn thunkWglDeleteContext(hglrc: usize) callconv(win64_cc) i32 {
    glLock();
    defer glUnlock();
    const ctx = findWglContext(hglrc) orelse return 0;
    if (ctx.is_egl) {
        if (tls_cur_hglrc == hglrc) {
            if (ctx.display) |d| {
                if (g_egl.fn_make_current) |mc| _ = mc(d, null, null, null);
            }
            tls_cur_hglrc = 0;
            tls_cur_hdc = 0;
        }
        if (ctx.display) |d| {
            if (g_egl.fn_destroy_context) |dc| _ = dc(d, ctx.glx_ctx);
            if (ctx.egl_surface) |s| {
                if (g_egl.fn_destroy_surface) |ds| _ = ds(d, s);
            }
        }
        if (ctx.wl_egl_win) |ew| {
            if (g_egl.fn_wl_egl_destroy) |wd| wd(ew);
        }
        ctx.* = .{};
        return 1;
    }
    if (tls_cur_hglrc == hglrc) {
        if (ctx.display) |d| {
            if (g_glx.fn_make_current) |mc| _ = mc(d, 0, null);
        }
        tls_cur_hglrc = 0;
        tls_cur_hdc = 0;
    }
    if (ctx.display) |d| {
        if (g_glx.fn_destroy_context) |dc| dc(d, ctx.glx_ctx);
    }
    ctx.* = .{};
    return 1;
}

pub fn thunkWglMakeCurrent(hdc: usize, hglrc: usize) callconv(win64_cc) i32 {
    if (hglrc == 0) {
        if (findWglContext(tls_cur_hglrc)) |cur| {
            if (cur.is_egl) {
                if (cur.display) |d| {
                    if (g_egl.fn_make_current) |emc| _ = emc(d, null, null, null);
                }
            } else if (cur.display) |d| {
                if (g_glx.fn_make_current) |mc| _ = mc(d, 0, null);
            }
        }
        tls_cur_hglrc = 0;
        tls_cur_hdc = 0;
        return 1;
    }
    const ctx = findWglContext(hglrc) orelse return 0;
    if (ctx.is_egl) {
        const emc = g_egl.fn_make_current orelse return 0;
        const d = ctx.display orelse return 0;
        const surf = if (hdc != 0) (findEglSurfaceForHwnd(hdc) orelse ctx.egl_surface) else ctx.egl_surface;
        if (emc(d, surf, surf, ctx.glx_ctx) != 0) {
            tls_cur_hglrc = hglrc;
            tls_cur_hdc = hdc;
            return 1;
        }
        return 0;
    }
    if (!ensureGlxLoaded()) return 0;
    const mc = g_glx.fn_make_current orelse return 0;
    var disp = ctx.display;
    var win = ctx.x11_window;
    if (hdc != 0) {
        gui_thunks.setWindowPresentationMode(hdc, .opengl_drawable);
        if (gui_thunks.getWindowX11Handles(hdc)) |xh| {
            disp = xh.display;
            win = xh.window;
            ctx.x11_window = win;
            ctx.hwnd = hdc;
        }
    }
    const d = disp orelse return 0;
    const ok = mc(d, win, ctx.glx_ctx);
    if (glTraceEnabled()) {
        std.debug.print("vodka-gl: wglMakeCurrent hdc=0x{x} hglrc=0x{x} win=0x{x} -> {d}\n", .{ hdc, hglrc, win, ok });
    }
    if (ok != 0) {
        tls_cur_hglrc = hglrc;
        tls_cur_hdc = hdc;
        return 1;
    }
    return 0;
}

pub fn thunkWglGetCurrentContext() callconv(win64_cc) usize {
    return tls_cur_hglrc;
}

pub fn thunkWglGetCurrentDC() callconv(win64_cc) usize {
    return tls_cur_hdc;
}

pub fn thunkWglShareLists(_: usize, _: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkWglSwapIntervalEXT(interval: i32) callconv(win64_cc) i32 {
    g_swap_interval = interval;
    if (findWglContext(tls_cur_hglrc)) |ctx| {
        if (ctx.is_egl) {
            if (ctx.display) |d| {
                if (g_egl.fn_swap_interval) |esi| _ = esi(d, interval);
            }
            return 1;
        }
        if (ctx.display) |d| {
            if (g_glx.fn_swap_interval_ext) |f| {
                f(d, ctx.x11_window, interval);
                return 1;
            }
            if (g_glx.fn_swap_interval_mesa) |f| {
                _ = f(@intCast(@max(interval, 0)));
                return 1;
            }
            if (g_glx.fn_swap_interval_sgi) |f| {
                _ = f(interval);
                return 1;
            }
        }
    }
    return 1;
}

pub fn thunkWglGetSwapIntervalEXT() callconv(win64_cc) i32 {
    return g_swap_interval;
}

const g_wgl_ext_str = "WGL_ARB_extensions_string WGL_EXT_extensions_string WGL_ARB_pixel_format WGL_ARB_create_context WGL_ARB_create_context_profile WGL_EXT_swap_control WGL_EXT_swap_control_tear WGL_ARB_multisample WGL_ARB_framebuffer_sRGB";

pub fn thunkWglGetExtensionsStringARB(_: usize) callconv(win64_cc) [*:0]const u8 {
    return g_wgl_ext_str;
}

pub fn thunkWglGetExtensionsStringEXT() callconv(win64_cc) [*:0]const u8 {
    return g_wgl_ext_str;
}

pub fn thunkWglChoosePixelFormatARB(
    _: usize,
    _: ?[*]const i32,
    _: ?[*]const f32,
    n_max_formats: u32,
    pi_formats: ?[*]i32,
    n_num_formats: ?*u32,
) callconv(win64_cc) i32 {
    if (n_max_formats > 0) {
        if (pi_formats) |fmts| fmts[0] = 1;
    }
    if (n_num_formats) |cnt| cnt.* = if (n_max_formats > 0) 1 else 0;
    return 1;
}

pub fn thunkWglGetPixelFormatAttribivARB(
    _: usize,
    _: i32,
    _: i32,
    n_attributes: u32,
    pi_attributes: ?[*]const i32,
    pi_values: ?[*]i32,
) callconv(win64_cc) i32 {
    const attrs = pi_attributes orelse return 0;
    const vals = pi_values orelse return 0;
    for (0..n_attributes) |i| {
        vals[i] = switch (attrs[i]) {
            0x2000 => 1, // WGL_NUMBER_PIXEL_FORMATS_ARB
            0x2001 => 1, // WGL_DRAW_TO_WINDOW_ARB
            0x2003 => 0x2027, // WGL_ACCELERATION_ARB -> WGL_FULL_ACCELERATION_ARB
            0x2007 => 1, // WGL_SWAP_METHOD_ARB -> WGL_SWAP_EXCHANGE_ARB
            0x2010 => 1, // WGL_SUPPORT_OPENGL_ARB
            0x2011 => 1, // WGL_DOUBLE_BUFFER_ARB
            0x2013 => 0x202B, // WGL_PIXEL_TYPE_ARB -> WGL_TYPE_RGBA_ARB
            0x2014 => 32, // WGL_COLOR_BITS_ARB
            0x2015, 0x2017, 0x2019, 0x201B => 8, // R/G/B/A bits
            0x2022 => 24, // WGL_DEPTH_BITS_ARB
            0x2023 => 8, // WGL_STENCIL_BITS_ARB
            0x2041 => 0, // WGL_SAMPLE_BUFFERS_ARB
            0x2042 => 0, // WGL_SAMPLES_ARB
            0x20A9 => 1, // WGL_FRAMEBUFFER_SRGB_CAPABLE_ARB
            else => 0,
        };
    }
    return 1;
}

pub fn thunkWglGetProcAddress(name_opt: ?[*:0]const u8) callconv(win64_cc) usize {
    const name_z = name_opt orelse return 0;
    const name = std.mem.span(name_z);
    if (name.len == 0) return 0;

    // WGL extension functions
    if (std.mem.eql(u8, name, "wglCreateContextAttribsARB")) return @intFromPtr(&thunkWglCreateContextAttribsARB);
    if (std.mem.eql(u8, name, "wglSwapIntervalEXT")) return @intFromPtr(&thunkWglSwapIntervalEXT);
    if (std.mem.eql(u8, name, "wglGetSwapIntervalEXT")) return @intFromPtr(&thunkWglGetSwapIntervalEXT);
    if (std.mem.eql(u8, name, "wglGetExtensionsStringARB")) return @intFromPtr(&thunkWglGetExtensionsStringARB);
    if (std.mem.eql(u8, name, "wglGetExtensionsStringEXT")) return @intFromPtr(&thunkWglGetExtensionsStringEXT);
    if (std.mem.eql(u8, name, "wglChoosePixelFormatARB")) return @intFromPtr(&thunkWglChoosePixelFormatARB);
    if (std.mem.eql(u8, name, "wglGetPixelFormatAttribivARB")) return @intFromPtr(&thunkWglGetPixelFormatAttribivARB);

    // Float-parameter OpenGL functions (explicit Win64->SysV typed wrappers)
    if (resolveTypedFloatGlWrapper(name)) |addr| return addr;

    // All other OpenGL functions via host glXGetProcAddressARB + Win64->SysV JIT stub
    if (resolveHostGlSym(name_z)) |host_fn| {
        return emitWin64ToSysvStub(host_fn);
    }
    return 0;
}

const dll_domain = @import("dll_domain.zig");

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    return switch (domain) {
        .opengl32 => resolveGlThunk(func_name),
        .gdi_dwm => {
            if (std.mem.eql(u8, func_name, "ChoosePixelFormat")) return @intFromPtr(&thunkChoosePixelFormat);
            if (std.mem.eql(u8, func_name, "DescribePixelFormat")) return @intFromPtr(&thunkDescribePixelFormat);
            if (std.mem.eql(u8, func_name, "GetPixelFormat")) return @intFromPtr(&thunkGetPixelFormat);
            if (std.mem.eql(u8, func_name, "SetPixelFormat")) return @intFromPtr(&thunkSetPixelFormat);
            if (std.mem.eql(u8, func_name, "SwapBuffers")) return @intFromPtr(&thunkSwapBuffers);
            return null;
        },
        else => null,
    };
}

pub fn resolveGlThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "ChoosePixelFormat", @intFromPtr(&thunkChoosePixelFormat) },
        .{ "DescribePixelFormat", @intFromPtr(&thunkDescribePixelFormat) },
        .{ "GetPixelFormat", @intFromPtr(&thunkGetPixelFormat) },
        .{ "SetPixelFormat", @intFromPtr(&thunkSetPixelFormat) },
        .{ "SwapBuffers", @intFromPtr(&thunkSwapBuffers) },
        .{ "wglCreateContext", @intFromPtr(&thunkWglCreateContext) },
        .{ "wglDeleteContext", @intFromPtr(&thunkWglDeleteContext) },
        .{ "wglMakeCurrent", @intFromPtr(&thunkWglMakeCurrent) },
        .{ "wglGetCurrentContext", @intFromPtr(&thunkWglGetCurrentContext) },
        .{ "wglGetCurrentDC", @intFromPtr(&thunkWglGetCurrentDC) },
        .{ "wglGetProcAddress", @intFromPtr(&thunkWglGetProcAddress) },
        .{ "wglShareLists", @intFromPtr(&thunkWglShareLists) },
        .{ "wglChoosePixelFormat", @intFromPtr(&thunkChoosePixelFormat) },
        .{ "wglDescribePixelFormat", @intFromPtr(&thunkDescribePixelFormat) },
        .{ "wglGetPixelFormat", @intFromPtr(&thunkGetPixelFormat) },
        .{ "wglSetPixelFormat", @intFromPtr(&thunkSetPixelFormat) },
        .{ "wglSwapBuffers", @intFromPtr(&thunkSwapBuffers) },
        .{ "wglCreateContextAttribsARB", @intFromPtr(&thunkWglCreateContextAttribsARB) },
        .{ "wglSwapIntervalEXT", @intFromPtr(&thunkWglSwapIntervalEXT) },
        .{ "wglGetSwapIntervalEXT", @intFromPtr(&thunkWglGetSwapIntervalEXT) },
        .{ "wglGetExtensionsStringARB", @intFromPtr(&thunkWglGetExtensionsStringARB) },
        .{ "wglGetExtensionsStringEXT", @intFromPtr(&thunkWglGetExtensionsStringEXT) },
        .{ "wglChoosePixelFormatARB", @intFromPtr(&thunkWglChoosePixelFormatARB) },
        .{ "wglGetPixelFormatAttribivARB", @intFromPtr(&thunkWglGetPixelFormatAttribivARB) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }

    // Dynamic OpenGL 1.1+ symbol lookup (e.g. GetProcAddress(hOpenGL32, "glClear"))
    if (func_name.len > 2 and func_name[0] == 'g' and func_name[1] == 'l' and func_name[2] >= 'A' and func_name[2] <= 'Z') {
        if (resolveTypedFloatGlWrapper(func_name)) |addr| return addr;
        var buf: [128]u8 = undefined;
        if (func_name.len < buf.len) {
            @memcpy(buf[0..func_name.len], func_name);
            buf[func_name.len] = 0;
            const name_z: [*:0]const u8 = @ptrCast(&buf);
            if (resolveHostGlSym(name_z)) |host_fn| {
                const stub = emitWin64ToSysvStub(host_fn);
                if (stub != 0) return stub;
            }
        }
    }
    return null;
}

// ============================================================================
// Unit Tests
// ============================================================================

fn testSysv12Args(
    a1: u64,
    a2: u64,
    a3: u64,
    a4: u64,
    a5: u64,
    a6: u64,
    a7: u64,
    a8: u64,
    a9: u64,
    a10: u64,
    a11: u64,
    a12: u64,
) callconv(.c) u64 {
    return a1 * 1 + a2 * 2 + a3 * 3 + a4 * 4 + a5 * 5 + a6 * 6 +
        a7 * 7 + a8 * 8 + a9 * 9 + a10 * 10 + a11 * 11 + a12 * 12;
}

test "gl_thunks Win64 -> SysV 12-argument JIT trampoline and WGL pixel formats" {
    // Verify 12-arg Win64 -> SysV ABI translation
    const stub_addr = emitWin64ToSysvStub(@ptrCast(@constCast(&testSysv12Args)));
    try std.testing.expect(stub_addr != 0);
    // Caching returns the same stub for the same host pointer
    try std.testing.expectEqual(stub_addr, emitWin64ToSysvStub(@ptrCast(@constCast(&testSysv12Args))));

    const Win64Fn12 = *const fn (u64, u64, u64, u64, u64, u64, u64, u64, u64, u64, u64, u64) callconv(win64_cc) u64;
    const f: Win64Fn12 = @ptrFromInt(stub_addr);
    const sum = f(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12);
    // 1^2 + 2^2 + ... + 12^2 = 650
    try std.testing.expectEqual(@as(u64, 650), sum);

    // Pixel format descriptors & WGL extension resolution
    var pfd = std.mem.zeroes(PixelFormatDescriptor);
    try std.testing.expectEqual(@as(i32, 1), thunkDescribePixelFormat(0x1000, 1, @sizeOf(PixelFormatDescriptor), &pfd));
    try std.testing.expectEqual(@as(u8, 32), pfd.cColorBits);
    try std.testing.expectEqual(@as(u8, 24), pfd.cDepthBits);
    try std.testing.expectEqual(@as(u8, 8), pfd.cStencilBits);
    try std.testing.expectEqual(@as(i32, 1), thunkSetPixelFormat(0x1000, 1, &pfd));
    try std.testing.expectEqual(@as(i32, 1), thunkGetPixelFormat(0x1000));

    try std.testing.expect(thunkWglGetProcAddress("wglCreateContextAttribsARB") != 0);
    try std.testing.expect(thunkWglGetProcAddress("wglSwapIntervalEXT") != 0);
    try std.testing.expect(thunkWglGetProcAddress("wglChoosePixelFormatARB") != 0);
    try std.testing.expect(resolveGlThunk("glClearColor") != null);
    try std.testing.expect(resolveGlThunk("SwapBuffers") != null);
    _ = os_thunks;
}

test "gl_thunks Wayland EGL display selection prefers EGL_PLATFORM_WAYLAND_KHR with clean fallbacks" {
    const MockEgl = struct {
        var dpy_plat: u8 = 1;
        var dpy_ext: u8 = 2;
        var dpy_legacy: u8 = 3;
        var fail_plat_init: bool = false;
        var last_platform: c_uint = 0;

        fn getPlatform(plat: c_uint, native: ?*anyopaque, _: ?[*]const isize) callconv(.c) ?*anyopaque {
            last_platform = plat;
            return if (native != null) @ptrCast(&dpy_plat) else null;
        }
        fn getPlatformExt(plat: c_uint, native: ?*anyopaque, _: ?[*]const c_int) callconv(.c) ?*anyopaque {
            last_platform = plat;
            return if (native != null) @ptrCast(&dpy_ext) else null;
        }
        fn getLegacy(native: ?*anyopaque) callconv(.c) ?*anyopaque {
            return if (native != null) @ptrCast(&dpy_legacy) else null;
        }
        fn initDisplay(dpy: ?*anyopaque, maj: ?*c_int, min: ?*c_int) callconv(.c) c_uint {
            if (fail_plat_init and dpy == @as(?*anyopaque, @ptrCast(&dpy_plat))) return 0;
            if (maj) |m| m.* = 1;
            if (min) |m| m.* = 5;
            return 1;
        }
    };

    var dummy_wl: u8 = 42;
    MockEgl.fail_plat_init = false;
    const r1 = acquireWaylandEglDisplay(&dummy_wl, &MockEgl.getPlatform, &MockEgl.getPlatformExt, &MockEgl.getLegacy, &MockEgl.initDisplay);
    try std.testing.expectEqual(EGL_PLATFORM_WAYLAND_KHR, MockEgl.last_platform);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&MockEgl.dpy_plat)), r1.display);
    try std.testing.expectEqual(@as(c_int, 1), r1.major);
    try std.testing.expectEqual(@as(c_int, 5), r1.minor);
    try std.testing.expectEqual(.platform_1_5, r1.path);

    // If EGL 1.5 init fails, falls back cleanly to eglGetPlatformDisplayEXT
    MockEgl.fail_plat_init = true;
    const r2 = acquireWaylandEglDisplay(&dummy_wl, &MockEgl.getPlatform, &MockEgl.getPlatformExt, &MockEgl.getLegacy, &MockEgl.initDisplay);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&MockEgl.dpy_ext)), r2.display);
    try std.testing.expectEqual(.platform_ext, r2.path);

    // If platform entrypoints are absent, falls back to legacy eglGetDisplay
    const r3 = acquireWaylandEglDisplay(&dummy_wl, null, null, &MockEgl.getLegacy, &MockEgl.initDisplay);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&MockEgl.dpy_legacy)), r3.display);
    try std.testing.expectEqual(.legacy_get_display, r3.path);
}
