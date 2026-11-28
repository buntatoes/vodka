// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 8 live PE64 verification binary (vodka_wave8_test.exe).
// Exercises dxgi.dll (COM factory -> EnumAdapters1 -> GetDesc1), xaudio2_9.dll, dsound.dll,
// crypt32.dll, iphlpapi.dll, setupapi.dll, winhttp.dll, and dinput8.dll end-to-end.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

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

const ComObj = extern struct { lpVtbl: [*]const usize };
const PfnEnumAdapters1 = *const fn (*anyopaque, u32, *?*anyopaque) callconv(.winapi) i32;
const PfnGetDesc1 = *const fn (*anyopaque, *DxgiAdapterDesc1) callconv(.winapi) i32;
const PfnCreateDxgi = *const fn (?*const anyopaque, *?*anyopaque) callconv(.winapi) i32;
const PfnXa2Create = *const fn (*?*anyopaque, u32, u32) callconv(.winapi) i32;
const PfnDsCreate8 = *const fn (?*const anyopaque, *?*anyopaque, ?*anyopaque) callconv(.winapi) i32;
const PfnDi8Create = *const fn (usize, u32, ?*const anyopaque, *?*anyopaque, ?*anyopaque) callconv(.winapi) i32;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

extern "crypt32" fn CertOpenSystemStoreA(prov: usize, name: [*:0]const u8) callconv(.winapi) usize;
extern "crypt32" fn CertCloseStore(st: usize, flags: u32) callconv(.winapi) i32;
extern "iphlpapi" fn GetBestInterface(dest: u32, idx: *u32) callconv(.winapi) u32;
extern "setupapi" fn SetupDiGetClassDevsA(g: ?*const anyopaque, e: ?[*:0]const u8, h: usize, f: u32) callconv(.winapi) usize;
extern "setupapi" fn SetupDiDestroyDeviceInfoList(h: usize) callconv(.winapi) i32;
extern "winhttp" fn WinHttpCheckPlatform() callconv(.winapi) i32;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var w: u32 = 0;

    // 1. DXGI COM Factory -> Adapter1 -> GetDesc1
    const dxgi_mod = LoadLibraryA("dxgi.dll");
    if (dxgi_mod == 0) ExitProcess(70);
    const create_fac: PfnCreateDxgi = @ptrCast(@alignCast(GetProcAddress(dxgi_mod, "CreateDXGIFactory1") orelse ExitProcess(71)));
    var fac_ptr: ?*anyopaque = null;
    if (create_fac(null, &fac_ptr) != 0 or fac_ptr == null) ExitProcess(72);
    const fac: *ComObj = @ptrCast(@alignCast(fac_ptr.?));
    const enum_adp1: PfnEnumAdapters1 = @ptrFromInt(fac.lpVtbl[12]);
    var adp_ptr: ?*anyopaque = null;
    if (enum_adp1(fac_ptr.?, 0, &adp_ptr) != 0 or adp_ptr == null) ExitProcess(73);
    const adp: *ComObj = @ptrCast(@alignCast(adp_ptr.?));
    const get_desc1: PfnGetDesc1 = @ptrFromInt(adp.lpVtbl[10]);
    var desc: DxgiAdapterDesc1 = undefined;
    if (get_desc1(adp_ptr.?, &desc) != 0 or desc.VendorId != 0x1002) ExitProcess(74);

    // 2. XAudio2 + DirectSound + DirectInput8 (dynamic LoadLibraryA)
    const xa_mod = LoadLibraryA("xaudio2_9.dll");
    if (xa_mod == 0) ExitProcess(75);
    const xa_create: PfnXa2Create = @ptrCast(@alignCast(GetProcAddress(xa_mod, "XAudio2Create") orelse ExitProcess(76)));
    var xa_obj: ?*anyopaque = null;
    if (xa_create(&xa_obj, 0, 1) != 0 or xa_obj == null) ExitProcess(77);

    const ds_mod = LoadLibraryA("dsound.dll");
    if (ds_mod == 0) ExitProcess(78);
    const ds_create: PfnDsCreate8 = @ptrCast(@alignCast(GetProcAddress(ds_mod, "DirectSoundCreate8") orelse ExitProcess(79)));
    var ds_obj: ?*anyopaque = null;
    if (ds_create(null, &ds_obj, null) != 0 or ds_obj == null) ExitProcess(80);

    const di_mod = LoadLibraryA("dinput8.dll");
    if (di_mod == 0) ExitProcess(81);
    const di_create: PfnDi8Create = @ptrCast(@alignCast(GetProcAddress(di_mod, "DirectInput8Create") orelse ExitProcess(82)));
    var di_obj: ?*anyopaque = null;
    if (di_create(0, 0x0800, null, &di_obj, null) != 0 or di_obj == null) ExitProcess(83);

    // 3. Crypt32 + IPHlpApi + SetupApi + WinHttp
    const st = CertOpenSystemStoreA(0, "ROOT");
    if (st == 0 or CertCloseStore(st, 0) == 0) ExitProcess(84);
    var if_idx: u32 = 0;
    if (GetBestInterface(0x0100007F, &if_idx) != 0) ExitProcess(85);
    const devh = SetupDiGetClassDevsA(null, null, 0, 0);
    if (devh == 0 or SetupDiDestroyDeviceInfoList(devh) == 0) ExitProcess(86);
    if (WinHttpCheckPlatform() != 1) ExitProcess(87);

    const ok = "VODKA_WAVE8_AUDIO_DXGI_GAME_OK (dxgi + xaudio2_9 + dsound + dinput8 + crypt32 + iphlpapi + setupapi + winhttp)\n";
    _ = WriteFile(stdout, ok.ptr, ok.len, &w, null);
    ExitProcess(0);
}
