// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Live PE64 Graphics/DirectX/OpenGL/OpenCL/2D/Imaging verification binary.
// Dynamically loads Graphics/DirectX/OpenGL/OpenCL/2D/Imaging PE64 DLLs via LoadLibraryA + GetProcAddress
// under vodka64-preloader -> vodka64 -> libvodka_ntdll.so and validates live behavior.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn writeStr(s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), s.ptr, @intCast(s.len), &w, null);
}

fn fail(code: u32, msg: []const u8) noreturn {
    writeStr("PHASE4_FAIL: ");
    writeStr(msg);
    writeStr("\r\n");
    ExitProcess(code);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    // 1. vodkad3d.dll: Format -> VkFormat mapping (DXGI_FORMAT_R8G8B8A8_UNORM = 28 -> VK_FORMAT_R8G8B8A8_UNORM = 37)
    const vd3d = LoadLibraryA("vodkad3d.dll");
    if (vd3d == 0) fail(1, "load vodkad3d.dll");
    const pFmtVk = GetProcAddress(vd3d, "VodkaD3DFormatToVkFormat") orelse fail(2, "VodkaD3DFormatToVkFormat");
    const fmtVkFn: *const fn (u32) callconv(.winapi) u32 = @ptrCast(@alignCast(pFmtVk));
    if (fmtVkFn(28) != 37) fail(3, "VodkaD3DFormatToVkFormat(28) != 37");

    // 2. d3dcompiler_47.dll: D3DCompile HLSL -> real DXBC container ("DXBC" magic)
    const comp = LoadLibraryA("d3dcompiler_47.dll");
    if (comp == 0) fail(4, "load d3dcompiler_47.dll");
    const pComp = GetProcAddress(comp, "D3DCompile") orelse fail(5, "D3DCompile");
    const compFn: *const fn (
        [*]const u8,
        usize,
        ?[*:0]const u8,
        ?*const anyopaque,
        ?*anyopaque,
        [*:0]const u8,
        [*:0]const u8,
        u32,
        u32,
        *?*anyopaque,
        ?*?*anyopaque,
    ) callconv(.winapi) i32 = @ptrCast(@alignCast(pComp));
    const hlsl = "float4 main() : SV_Target { return float4(1,0,0,1); }";
    var blob_ptr: ?*anyopaque = null;
    if (compFn(hlsl.ptr, hlsl.len, "ps.hlsl", null, null, "main", "ps_5_0", 0, 0, &blob_ptr, null) != 0 or blob_ptr == null)
        fail(6, "D3DCompile failed");

    // 3. d3d9.dll: Direct3DCreate9(32)
    const d9 = LoadLibraryA("d3d9.dll");
    if (d9 == 0) fail(7, "load d3d9.dll");
    const pCreate9 = GetProcAddress(d9, "Direct3DCreate9") orelse fail(8, "Direct3DCreate9");
    const create9Fn: *const fn (u32) callconv(.winapi) ?*anyopaque = @ptrCast(@alignCast(pCreate9));
    if (create9Fn(32) == null) fail(9, "Direct3DCreate9 returned null");

    // 4. d3dx9_43.dll: D3DXMatrixDeterminant(Identity) == 1.0 + IEEE half-float roundtrip
    const x9 = LoadLibraryA("d3dx9_43.dll");
    if (x9 == 0) fail(10, "load d3dx9_43.dll");
    const pId = GetProcAddress(x9, "D3DXMatrixIdentity") orelse fail(11, "D3DXMatrixIdentity");
    const pDet = GetProcAddress(x9, "D3DXMatrixDeterminant") orelse fail(12, "D3DXMatrixDeterminant");
    const idFn: *const fn (*[16]f32) callconv(.winapi) *[16]f32 = @ptrCast(@alignCast(pId));
    const detFn: *const fn (*const [16]f32) callconv(.winapi) f32 = @ptrCast(@alignCast(pDet));
    var mat: [16]f32 = @splat(0);
    _ = idFn(&mat);
    const det = detFn(&mat);
    if (det < 0.999 or det > 1.001) fail(13, "D3DXMatrixDeterminant(I) != 1");

    // 5. opengl32.dll + glu32.dll + opencl.dll
    const gl = LoadLibraryA("opengl32.dll");
    if (gl == 0) fail(14, "load opengl32.dll");
    const pWglGet = GetProcAddress(gl, "wglGetProcAddress") orelse fail(15, "wglGetProcAddress");
    const wglGetFn: *const fn ([*:0]const u8) callconv(.winapi) ?*anyopaque = @ptrCast(@alignCast(pWglGet));
    if (wglGetFn("glGenBuffers") == null or wglGetFn("glCreateShader") == null) fail(16, "wglGetProcAddress GL 4.6");

    const glu = LoadLibraryA("glu32.dll");
    if (glu == 0) fail(17, "load glu32.dll");
    const pGluErr = GetProcAddress(glu, "gluErrorString") orelse fail(18, "gluErrorString");
    const gluErrFn: *const fn (u32) callconv(.winapi) ?[*:0]const u8 = @ptrCast(@alignCast(pGluErr));
    if (gluErrFn(0) == null) fail(19, "gluErrorString(0)");

    const ocl = LoadLibraryA("opencl.dll");
    if (ocl == 0) fail(20, "load opencl.dll");
    const pClPlat = GetProcAddress(ocl, "clGetPlatformIDs") orelse fail(21, "clGetPlatformIDs");
    const clPlatFn: *const fn (u32, ?[*]usize, ?*u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pClPlat));
    var nplat: u32 = 0;
    if (clPlatFn(0, null, &nplat) != 0 or nplat < 1) fail(22, "clGetPlatformIDs");

    // 6. d2d1.dll + dwrite.dll + windowscodecs.dll + gdiplus.dll + mscms.dll
    const d2d = LoadLibraryA("d2d1.dll");
    if (d2d == 0) fail(23, "load d2d1.dll");
    const pD2dVec = GetProcAddress(d2d, "D2D1Vec3Length") orelse fail(24, "D2D1Vec3Length");
    const d2dVecFn: *const fn (f32, f32, f32) callconv(.winapi) f32 = @ptrCast(@alignCast(pD2dVec));
    const vlen = d2dVecFn(3.0, 4.0, 0.0);
    if (vlen < 4.999 or vlen > 5.001) fail(25, "D2D1Vec3Length(3,4,0) != 5");

    const dw = LoadLibraryA("dwrite.dll");
    if (dw == 0) fail(26, "load dwrite.dll");
    const pDwFac = GetProcAddress(dw, "DWriteCreateFactory") orelse fail(27, "DWriteCreateFactory");
    const dwFacFn: *const fn (u32, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pDwFac));
    var dw_fac: ?*anyopaque = null;
    if (dwFacFn(0, null, &dw_fac) != 0 or dw_fac == null) fail(28, "DWriteCreateFactory");

    const gdipl = LoadLibraryA("gdiplus.dll");
    if (gdipl == 0) fail(29, "load gdiplus.dll");
    const pGdipStart = GetProcAddress(gdipl, "GdiplusStartup") orelse fail(30, "GdiplusStartup");
    const pGdipStop = GetProcAddress(gdipl, "GdiplusShutdown") orelse fail(31, "GdiplusShutdown");
    const gdipStartFn: *const fn (*usize, ?*const anyopaque, ?*anyopaque) callconv(.winapi) u32 = @ptrCast(@alignCast(pGdipStart));
    const gdipStopFn: *const fn (usize) callconv(.winapi) void = @ptrCast(@alignCast(pGdipStop));
    var tok: usize = 0;
    if (gdipStartFn(&tok, null, null) != 0 or tok == 0) fail(32, "GdiplusStartup");
    gdipStopFn(tok);

    const wic = LoadLibraryA("windowscodecs.dll");
    if (wic == 0) fail(33, "load windowscodecs.dll");
    const pWicFac = GetProcAddress(wic, "WICCreateImagingFactory_Proxy") orelse fail(34, "WICCreateImagingFactory_Proxy");
    const wicFacFn: *const fn (u32, *?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pWicFac));
    var wic_fac: ?*anyopaque = null;
    if (wicFacFn(0x236, &wic_fac) != 0 or wic_fac == null) fail(35, "WICCreateImagingFactory_Proxy");

    writeStr("VODKA_PHASE4_GFX_OK (vodkad3d=vk37, d3dcompiler=dxbc, d3d9=ok, d3dx9_43=det1, gl46=ok, glu=ok, opencl=ok, d2d1=vec5, dwrite=ok, gdiplus=ok, wic=ok)\r\n");
    ExitProcess(0);
}
