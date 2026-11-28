// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Live PE64 Phase 5 Windowing, Drivers, XAudio2/X3DAudio, ACM/HID/Input & Media Foundation
// verification binary (vodka_phase5_media_test.exe).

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
    writeStr("PHASE5_FAIL: ");
    writeStr(msg);
    writeStr("\r\n");
    ExitProcess(code);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    // 1. dwmapi.dll + uxtheme.dll + winspool.drv
    const dwm = LoadLibraryA("dwmapi.dll");
    if (dwm == 0) fail(1, "load dwmapi.dll");
    const pDwmEn = GetProcAddress(dwm, "DwmIsCompositionEnabled") orelse fail(2, "DwmIsCompositionEnabled");
    const dwmEnFn: *const fn (*i32) callconv(.winapi) i32 = @ptrCast(@alignCast(pDwmEn));
    var enabled: i32 = 0;
    if (dwmEnFn(&enabled) != 0 or enabled == 0) fail(3, "DwmIsCompositionEnabled != TRUE");

    const uxt = LoadLibraryA("uxtheme.dll");
    if (uxt == 0) fail(4, "load uxtheme.dll");
    const pThmAct = GetProcAddress(uxt, "IsThemeActive") orelse fail(5, "IsThemeActive");
    const thmActFn: *const fn () callconv(.winapi) i32 = @ptrCast(@alignCast(pThmAct));
    if (thmActFn() == 0) fail(6, "IsThemeActive == 0");

    const spool = LoadLibraryA("winspool.drv");
    if (spool == 0) fail(7, "load winspool.drv");
    const pOpenPrn = GetProcAddress(spool, "OpenPrinterA") orelse fail(8, "OpenPrinterA");
    const pClosePrn = GetProcAddress(spool, "ClosePrinter") orelse fail(9, "ClosePrinter");
    const openPrnFn: *const fn (?[*:0]const u8, *usize, ?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pOpenPrn));
    const closePrnFn: *const fn (usize) callconv(.winapi) i32 = @ptrCast(@alignCast(pClosePrn));
    var hPrn: usize = 0;
    if (openPrnFn("Vodka PDF Printer", &hPrn, null) == 0 or hPrn == 0) fail(10, "OpenPrinterA");
    _ = closePrnFn(hPrn);

    // 2. xaudio2_9.dll + x3daudio1_7.dll
    const xa = LoadLibraryA("xaudio2_9.dll");
    if (xa == 0) fail(11, "load xaudio2_9.dll");
    const pXaCreate = GetProcAddress(xa, "XAudio2Create") orelse fail(12, "XAudio2Create");
    const xaCreateFn: *const fn (*?*anyopaque, u32, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pXaCreate));
    var xa_obj: ?*anyopaque = null;
    if (xaCreateFn(&xa_obj, 0, 0) != 0 or xa_obj == null) fail(13, "XAudio2Create");

    const x3d = LoadLibraryA("x3daudio1_7.dll");
    if (x3d == 0) fail(14, "load x3daudio1_7.dll");
    const pX3dInit = GetProcAddress(x3d, "X3DAudioInitialize") orelse fail(15, "X3DAudioInitialize");
    const x3dInitFn: *const fn (u32, f32, *[20]u8) callconv(.winapi) i32 = @ptrCast(@alignCast(pX3dInit));
    var x3d_inst: [20]u8 = @splat(0);
    if (x3dInitFn(3, 343.5, &x3d_inst) != 0) fail(16, "X3DAudioInitialize");

    // 3. msacm32.dll + hid.dll + avrt.dll
    const acm = LoadLibraryA("msacm32.dll");
    if (acm == 0) fail(17, "load msacm32.dll");
    const pAcmVer = GetProcAddress(acm, "acmGetVersion") orelse fail(18, "acmGetVersion");
    const acmVerFn: *const fn () callconv(.winapi) u32 = @ptrCast(@alignCast(pAcmVer));
    if (acmVerFn() < 0x04000000) fail(19, "acmGetVersion");

    const hid = LoadLibraryA("hid.dll");
    if (hid == 0) fail(20, "load hid.dll");
    const pHidGuid = GetProcAddress(hid, "HidD_GetHidGuid") orelse fail(21, "HidD_GetHidGuid");
    const hidGuidFn: *const fn (*[16]u8) callconv(.winapi) void = @ptrCast(@alignCast(pHidGuid));
    var hguid: [16]u8 = @splat(0);
    hidGuidFn(&hguid);
    if (hguid[0] == 0 and hguid[1] == 0 and hguid[2] == 0 and hguid[3] == 0) fail(22, "HidD_GetHidGuid zero");

    const avrt = LoadLibraryA("avrt.dll");
    if (avrt == 0) fail(23, "load avrt.dll");
    const pAvSet = GetProcAddress(avrt, "AvSetMmThreadCharacteristicsA") orelse fail(24, "AvSetMmThreadCharacteristicsA");
    const pAvRev = GetProcAddress(avrt, "AvRevertMmThreadCharacteristics") orelse fail(25, "AvRevertMmThreadCharacteristics");
    const avSetFn: *const fn ([*:0]const u8, *u32) callconv(.winapi) usize = @ptrCast(@alignCast(pAvSet));
    const avRevFn: *const fn (usize) callconv(.winapi) i32 = @ptrCast(@alignCast(pAvRev));
    var task_idx: u32 = 0;
    const hAv = avSetFn("Pro Audio", &task_idx);
    if (hAv == 0) fail(26, "AvSetMmThreadCharacteristicsA");
    _ = avRevFn(hAv);

    // 4. mfplat.dll + quartz.dll + vodkagstreamer.dll
    const mfp = LoadLibraryA("mfplat.dll");
    if (mfp == 0) fail(27, "load mfplat.dll");
    const pMfStart = GetProcAddress(mfp, "MFStartup") orelse fail(28, "MFStartup");
    const pMfAttr = GetProcAddress(mfp, "MFCreateAttributes") orelse fail(29, "MFCreateAttributes");
    const pMfStop = GetProcAddress(mfp, "MFShutdown") orelse fail(30, "MFShutdown");
    const mfStartFn: *const fn (u32, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pMfStart));
    const mfAttrFn: *const fn (*?*anyopaque, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pMfAttr));
    const mfStopFn: *const fn () callconv(.winapi) i32 = @ptrCast(@alignCast(pMfStop));
    if (mfStartFn(0x00020070, 0) != 0) fail(31, "MFStartup");
    var attr_obj: ?*anyopaque = null;
    if (mfAttrFn(&attr_obj, 4) != 0 or attr_obj == null) fail(32, "MFCreateAttributes");
    _ = mfStopFn();

    const qtz = LoadLibraryA("quartz.dll");
    if (qtz == 0) fail(33, "load quartz.dll");
    const pAmErr = GetProcAddress(qtz, "AMGetErrorTextA") orelse fail(34, "AMGetErrorTextA");
    const amErrFn: *const fn (i32, [*]u8, u32) callconv(.winapi) u32 = @ptrCast(@alignCast(pAmErr));
    var err_buf: [64]u8 = @splat(0);
    if (amErrFn(0, &err_buf, 64) == 0) fail(35, "AMGetErrorTextA");

    const gst = LoadLibraryA("vodkagstreamer.dll");
    if (gst == 0) fail(36, "load vodkagstreamer.dll");
    const pGstUnload = GetProcAddress(gst, "DllCanUnloadNow") orelse fail(37, "vodkagstreamer DllCanUnloadNow");
    if (@intFromPtr(pGstUnload) == 0) fail(38, "vodkagstreamer null");

    writeStr("VODKA_PHASE5_MEDIA_OK (dwm=on, uxtheme=on, spooler=ok, xaudio2=ok, x3daudio=ok, acm=ok, hid=ok, avrt=ok, mfplat=ok, quartz=ok, gst=ok)\r\n");
    ExitProcess(0);
}
