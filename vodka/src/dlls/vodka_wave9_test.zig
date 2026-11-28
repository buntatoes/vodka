// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 9 live PE64 verification binary (vodka_wave9_test.exe).
// Exercises d3d11.dll, d3d12.dll, opengl32.dll, d3dcompiler_47.dll, vcruntime140.dll,
// vcruntime140_1.dll, msvcp140.dll, rpcrt4.dll, combase.dll, and sechost.dll end-to-end.

const std = @import("std");
pub const panic = std.debug.no_panic;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(0xFFFFFFF5);
    var w: u32 = 0;

    // 1. D3D11 + D3D12 + OpenGL32 + D3DCompiler
    const d3d11 = LoadLibraryA("d3d11.dll");
    if (d3d11 == 0) ExitProcess(90);
    const fn_d11: *const fn (?*anyopaque, u32, usize, u32, ?[*]const u32, u32, u32, *?*anyopaque, *u32, *?*anyopaque) callconv(.winapi) i32 =
        @ptrCast(@alignCast(GetProcAddress(d3d11, "D3D11CreateDevice") orelse ExitProcess(91)));
    var dev11: ?*anyopaque = null;
    var ctx11: ?*anyopaque = null;
    var fl11: u32 = 0;
    if (fn_d11(null, 1, 0, 0, null, 0, 7, &dev11, &fl11, &ctx11) != 0 or fl11 != 0xB100) ExitProcess(92);

    const d3d12 = LoadLibraryA("d3d12.dll");
    if (d3d12 == 0) ExitProcess(93);
    const fn_d12: *const fn (?*anyopaque, u32, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32 =
        @ptrCast(@alignCast(GetProcAddress(d3d12, "D3D12CreateDevice") orelse ExitProcess(94)));
    var dev12: ?*anyopaque = null;
    if (fn_d12(null, 0xC000, null, &dev12) != 0 or dev12 == null) ExitProcess(95);

    const gl32 = LoadLibraryA("opengl32.dll");
    if (gl32 == 0) ExitProcess(96);
    const fn_glstr: *const fn (u32) callconv(.winapi) [*:0]const u8 =
        @ptrCast(@alignCast(GetProcAddress(gl32, "glGetString") orelse ExitProcess(97)));
    if (fn_glstr(0x1F00)[0] != 'V') ExitProcess(98);

    const d3dc = LoadLibraryA("d3dcompiler_47.dll");
    if (d3dc == 0) ExitProcess(99);

    // 2. MSVC C++140 + RPC + ComBase + SecHost
    if (LoadLibraryA("vcruntime140.dll") == 0) ExitProcess(100);
    if (LoadLibraryA("vcruntime140_1.dll") == 0) ExitProcess(101);
    const msvcp = LoadLibraryA("msvcp140.dll");
    if (msvcp == 0) ExitProcess(102);
    const fn_conc: *const fn () callconv(.c) u32 =
        @ptrCast(@alignCast(GetProcAddress(msvcp, "_Thrd_hardware_concurrency") orelse ExitProcess(103)));
    if (fn_conc() == 0) ExitProcess(104);

    if (LoadLibraryA("rpcrt4.dll") == 0) ExitProcess(105);
    if (LoadLibraryA("combase.dll") == 0) ExitProcess(106);
    if (LoadLibraryA("sechost.dll") == 0) ExitProcess(107);

    const ok = "VODKA_WAVE9_D3D_GL_MSVC140_OK (d3d11 + d3d12 + opengl32 + d3dcompiler + vcruntime140 + msvcp140 + rpcrt4 + combase + sechost)\n";
    _ = WriteFile(stdout, ok.ptr, ok.len, &w, null);
    ExitProcess(0);
}
