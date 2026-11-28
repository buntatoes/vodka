// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Live PE64 verification binary (vodka_dxgi_d3d11_test.exe).
// Exercises live DXGI-over-Vulkan adapter enumeration, D3D11 device creation,
// GDI32 DIB raster BitBlt/SetPixel/GetPixel, and MSVCRT qsort/strtod via
// LoadLibraryA + GetProcAddress.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const SRCCOPY: u32 = 0x00CC0020;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

const DxgiAdapterDesc1 = extern struct {
    Description: [128]u16,
    VendorId: u32,
    DeviceId: u32,
    SubSysId: u32,
    Revision: u32,
    DedicatedVideoMemory: usize,
    DedicatedSystemMemory: usize,
    SharedSystemMemory: usize,
    AdapterLuidLow: u32,
    AdapterLuidHigh: i32,
    Flags: u32,
};

const FactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32,
    AddRef: *const fn (*anyopaque) callconv(.winapi) u32,
    Release: *const fn (*anyopaque) callconv(.winapi) u32,
    SetPrivateData: *const fn (*anyopaque) callconv(.winapi) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(.winapi) i32,
    GetPrivateData: *const fn (*anyopaque) callconv(.winapi) i32,
    GetParent: *const fn (*anyopaque) callconv(.winapi) i32,
    EnumAdapters: *const fn (*anyopaque, u32, *?*anyopaque) callconv(.winapi) i32,
    MakeWindowAssociation: *const fn (*anyopaque) callconv(.winapi) i32,
    GetWindowAssociation: *const fn (*anyopaque) callconv(.winapi) i32,
    CreateSwapChain: *const fn (*anyopaque) callconv(.winapi) i32,
    CreateSoftwareAdapter: *const fn (*anyopaque) callconv(.winapi) i32,
    EnumAdapters1: *const fn (*anyopaque, u32, *?*anyopaque) callconv(.winapi) i32,
    IsCurrent: *const fn (*anyopaque) callconv(.winapi) i32,
};

const AdapterVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32,
    AddRef: *const fn (*anyopaque) callconv(.winapi) u32,
    Release: *const fn (*anyopaque) callconv(.winapi) u32,
    SetPrivateData: *const fn (*anyopaque) callconv(.winapi) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(.winapi) i32,
    GetPrivateData: *const fn (*anyopaque) callconv(.winapi) i32,
    GetParent: *const fn (*anyopaque) callconv(.winapi) i32,
    EnumOutputs: *const fn (*anyopaque, u32, *?*anyopaque) callconv(.winapi) i32,
    GetDesc: *const fn (*anyopaque, *DxgiAdapterDesc1) callconv(.winapi) i32,
    CheckInterfaceSupport: *const fn (*anyopaque) callconv(.winapi) i32,
    GetDesc1: *const fn (*anyopaque, *DxgiAdapterDesc1) callconv(.winapi) i32,
};

const ComObj = extern struct {
    lpVtbl: *const anyopaque,
};

const BitmapInfoHeader = extern struct {
    biSize: u32,
    biWidth: i32,
    biHeight: i32,
    biPlanes: u16,
    biBitCount: u16,
    biCompression: u32,
    biSizeImage: u32,
    biXPelsPerMeter: i32,
    biYPelsPerMeter: i32,
    biClrUsed: u32,
    biClrImportant: u32,
};

const BitmapInfo = extern struct {
    bmiHeader: BitmapInfoHeader,
    bmiColors: [1]u32,
};

const CmpFn = *const fn (*const anyopaque, *const anyopaque) callconv(.winapi) i32;

fn cmpI32(a: *const anyopaque, b: *const anyopaque) callconv(.winapi) i32 {
    const pa: *const i32 = @ptrCast(@alignCast(a));
    const pb: *const i32 = @ptrCast(@alignCast(b));
    if (pa.* < pb.*) return -1;
    if (pa.* > pb.*) return 1;
    return 0;
}

fn writeStr(h: usize, s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(h, s.ptr, @intCast(s.len), &w, null);
}

fn formatU64(buf: *[32]u8, v_in: u64) []const u8 {
    var v = v_in;
    var i: usize = buf.len;
    if (v == 0) {
        i -= 1;
        buf[i] = '0';
        return buf[i..];
    }
    while (v > 0) {
        i -= 1;
        buf[i] = @intCast('0' + (v % 10));
        v /= 10;
    }
    return buf[i..];
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);

    // 1. Live DXGI-over-Vulkan Adapter Enumeration
    const h_dxgi = LoadLibraryA("dxgi.dll");
    if (h_dxgi == 0) ExitProcess(10);
    const fn_create_fac: *const fn (?*const anyopaque, *?*anyopaque) callconv(.winapi) i32 =
        @ptrCast(@alignCast(GetProcAddress(h_dxgi, "CreateDXGIFactory1") orelse ExitProcess(11)));

    var fac_ptr: ?*anyopaque = null;
    if (fn_create_fac(null, &fac_ptr) != 0 or fac_ptr == null) ExitProcess(12);
    const fac_obj: *ComObj = @ptrCast(@alignCast(fac_ptr.?));
    const fvtbl: *const FactoryVtbl = @ptrCast(@alignCast(fac_obj.lpVtbl));

    var adp_ptr: ?*anyopaque = null;
    if (fvtbl.EnumAdapters1(fac_ptr.?, 0, &adp_ptr) != 0 or adp_ptr == null) ExitProcess(13);
    const adp_obj: *ComObj = @ptrCast(@alignCast(adp_ptr.?));
    const avtbl: *const AdapterVtbl = @ptrCast(@alignCast(adp_obj.lpVtbl));

    var desc: DxgiAdapterDesc1 = std.mem.zeroes(DxgiAdapterDesc1);
    if (avtbl.GetDesc1(adp_ptr.?, &desc) != 0) ExitProcess(14);
    if (desc.VendorId == 0 or desc.Description[0] == 0) ExitProcess(15);

    var gpu_name: [128]u8 = @splat(0);
    var gpu_len: usize = 0;
    while (gpu_len < 127 and desc.Description[gpu_len] != 0) : (gpu_len += 1) {
        const ch = desc.Description[gpu_len];
        gpu_name[gpu_len] = if (ch < 128) @intCast(ch) else '?';
    }
    const vram_mb: u64 = @as(u64, desc.DedicatedVideoMemory) / (1024 * 1024);

    // 2. Live D3D11CreateDevice -> feature level 11_1 (0xB100)
    const h_d3d11 = LoadLibraryA("d3d11.dll");
    if (h_d3d11 == 0) ExitProcess(20);
    const fn_d3d11: *const fn (?*anyopaque, u32, usize, u32, ?[*]const u32, u32, u32, *?*anyopaque, *u32, *?*anyopaque) callconv(.winapi) i32 =
        @ptrCast(@alignCast(GetProcAddress(h_d3d11, "D3D11CreateDevice") orelse ExitProcess(21)));

    var d3d_dev: ?*anyopaque = null;
    var d3d_ctx: ?*anyopaque = null;
    var fl: u32 = 0;
    if (fn_d3d11(adp_ptr, 0, 0, 0, null, 0, 7, &d3d_dev, &fl, &d3d_ctx) != 0) ExitProcess(22);
    if (fl != 0xB100 or d3d_dev == null or d3d_ctx == null) ExitProcess(23);

    // 3. Live GDI32 DIB Software Rasterization (SetPixel + BitBlt + GetPixel)
    const h_gdi = LoadLibraryA("gdi32.dll");
    if (h_gdi == 0) ExitProcess(30);
    const fn_create_dc: *const fn (usize) callconv(.winapi) usize =
        @ptrCast(@alignCast(GetProcAddress(h_gdi, "CreateCompatibleDC") orelse ExitProcess(31)));
    const fn_create_dib: *const fn (usize, *const BitmapInfo, u32, *?*anyopaque, usize, u32) callconv(.winapi) usize =
        @ptrCast(@alignCast(GetProcAddress(h_gdi, "CreateDIBSection") orelse ExitProcess(32)));
    const fn_select_obj: *const fn (usize, usize) callconv(.winapi) usize =
        @ptrCast(@alignCast(GetProcAddress(h_gdi, "SelectObject") orelse ExitProcess(33)));
    const fn_set_pixel: *const fn (usize, i32, i32, u32) callconv(.winapi) u32 =
        @ptrCast(@alignCast(GetProcAddress(h_gdi, "SetPixel") orelse ExitProcess(34)));
    const fn_get_pixel: *const fn (usize, i32, i32) callconv(.winapi) u32 =
        @ptrCast(@alignCast(GetProcAddress(h_gdi, "GetPixel") orelse ExitProcess(35)));
    const fn_bitblt: *const fn (usize, i32, i32, i32, i32, usize, i32, i32, u32) callconv(.winapi) i32 =
        @ptrCast(@alignCast(GetProcAddress(h_gdi, "BitBlt") orelse ExitProcess(36)));
    const fn_delete_dc: *const fn (usize) callconv(.winapi) i32 =
        @ptrCast(@alignCast(GetProcAddress(h_gdi, "DeleteDC") orelse ExitProcess(37)));

    const dc1 = fn_create_dc(0);
    const dc2 = fn_create_dc(0);
    if (dc1 == 0 or dc2 == 0) ExitProcess(38);

    var bmi = std.mem.zeroes(BitmapInfo);
    bmi.bmiHeader.biSize = @sizeOf(BitmapInfoHeader);
    bmi.bmiHeader.biWidth = 16;
    bmi.bmiHeader.biHeight = -16;
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;

    var bits1: ?*anyopaque = null;
    var bits2: ?*anyopaque = null;
    const bmp1 = fn_create_dib(dc1, &bmi, 0, &bits1, 0, 0);
    const bmp2 = fn_create_dib(dc2, &bmi, 0, &bits2, 0, 0);
    if (bmp1 == 0 or bmp2 == 0) ExitProcess(39);
    _ = fn_select_obj(dc1, bmp1);
    _ = fn_select_obj(dc2, bmp2);

    _ = fn_set_pixel(dc1, 4, 4, 0x00112233);
    if (fn_bitblt(dc2, 0, 0, 16, 16, dc1, 0, 0, SRCCOPY) == 0) ExitProcess(40);
    if (fn_get_pixel(dc2, 4, 4) != 0x00112233) ExitProcess(41);
    _ = fn_delete_dc(dc1);
    _ = fn_delete_dc(dc2);

    // 4. Live CRT qsort + strtod
    const h_crt = LoadLibraryA("msvcrt.dll");
    if (h_crt == 0) ExitProcess(50);
    const fn_qsort: *const fn (*anyopaque, usize, usize, CmpFn) callconv(.winapi) void =
        @ptrCast(@alignCast(GetProcAddress(h_crt, "qsort") orelse ExitProcess(51)));
    const fn_strtod: *const fn ([*:0]const u8, ?*?[*:0]const u8) callconv(.winapi) f64 =
        @ptrCast(@alignCast(GetProcAddress(h_crt, "strtod") orelse ExitProcess(52)));

    var arr = [_]i32{ 50, 10, 40, 20, 30 };
    fn_qsort(&arr, arr.len, @sizeOf(i32), cmpI32);
    if (arr[0] != 10 or arr[1] != 20 or arr[2] != 30 or arr[3] != 40 or arr[4] != 50) ExitProcess(53);

    const parsed = fn_strtod("42.5", null);
    if (parsed < 42.49 or parsed > 42.51) ExitProcess(54);

    // Report live pass
    var mb_buf: [32]u8 = undefined;
    const mb_str = formatU64(&mb_buf, vram_mb);
    writeStr(stdout, "VODKA_DXGI_D3D11_CRT_GDI_OK (adapter=");
    writeStr(stdout, gpu_name[0..gpu_len]);
    writeStr(stdout, ", vram=");
    writeStr(stdout, mb_str);
    writeStr(stdout, "MB, feature=11_1, dib_blt=ok, crt=ok)\n");
    ExitProcess(0);
}
