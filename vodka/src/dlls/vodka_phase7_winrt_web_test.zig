// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Live PE64 WinRT/UWP, Web/XML/Scripting & Gaming/AMD/MF/TTS/Fonts
// verification binary (vodka_phase7_winrt_web_test.exe).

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
    writeStr("PHASE7_FAIL: ");
    writeStr(msg);
    writeStr("\r\n");
    ExitProcess(code);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    // 1. WinRT/UWP: wintypes.dll + gameinput.dll + uiautomationcore.dll + windows.gaming.input.dll
    const wintypes = LoadLibraryA("wintypes.dll");
    if (wintypes == 0) fail(1, "load wintypes.dll");
    const pRoIsApi = GetProcAddress(wintypes, "RoIsApiContractPresent") orelse fail(2, "RoIsApiContractPresent");
    const roIsApiFn: *const fn ([*:0]const u16, u16, u16, *u8) callconv(.winapi) i32 = @ptrCast(@alignCast(pRoIsApi));
    const contract = [_:0]u16{ 'W', 'i', 'n', 'd', 'o', 'w', 's', '.', 'F', 'o', 'u', 'n', 'd', 'a', 't', 'i', 'o', 'n' };
    var present: u8 = 0;
    if (roIsApiFn(&contract, 1, 0, &present) != 0) fail(3, "RoIsApiContractPresent failed");

    const gameinput = LoadLibraryA("gameinput.dll");
    if (gameinput == 0) fail(4, "load gameinput.dll");
    const pGameInputCreate = GetProcAddress(gameinput, "GameInputCreate") orelse fail(5, "GameInputCreate");
    const gameInputCreateFn: *const fn (*?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pGameInputCreate));
    var gi_obj: ?*anyopaque = null;
    if (gameInputCreateFn(&gi_obj) != 0 or gi_obj == null) fail(6, "GameInputCreate");

    const uia = LoadLibraryA("uiautomationcore.dll");
    if (uia == 0) fail(7, "load uiautomationcore.dll");
    const pUiaListening = GetProcAddress(uia, "UiaClientsAreListening") orelse fail(8, "UiaClientsAreListening");
    const uiaListeningFn: *const fn () callconv(.winapi) i32 = @ptrCast(@alignCast(pUiaListening));
    _ = uiaListeningFn();

    const wgi = LoadLibraryA("windows.gaming.input.dll");
    if (wgi == 0) fail(9, "load windows.gaming.input.dll");
    if (GetProcAddress(wgi, "DllGetActivationFactory") == null) fail(10, "windows.gaming.input DllGetActivationFactory");

    // 2. XML/Web/Scripting: xmllite.dll + iertutil.dll + msxml6.dll + jscript.dll
    const xmllite = LoadLibraryA("xmllite.dll");
    if (xmllite == 0) fail(11, "load xmllite.dll");
    const pCreateXmlReader = GetProcAddress(xmllite, "CreateXmlReader") orelse fail(12, "CreateXmlReader");
    const createXmlReaderFn: *const fn (*const [16]u8, *?*anyopaque, ?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pCreateXmlReader));
    const iid_ixmlreader = [16]u8{ 0x81, 0xFC, 0x79, 0x72, 0x9D, 0x70, 0x95, 0x40, 0xB6, 0x3D, 0x69, 0xFE, 0x4B, 0x0D, 0x90, 0x30 };
    var xml_reader: ?*anyopaque = null;
    if (createXmlReaderFn(&iid_ixmlreader, &xml_reader, null) != 0 or xml_reader == null) fail(13, "CreateXmlReader");

    const iertutil = LoadLibraryA("iertutil.dll");
    if (iertutil == 0) fail(14, "load iertutil.dll");
    const pCreateUri = GetProcAddress(iertutil, "CreateUri") orelse fail(15, "CreateUri");
    const createUriFn: *const fn ([*:0]const u16, u32, usize, *?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pCreateUri));
    const uri_str = [_:0]u16{ 'h', 't', 't', 'p', 's', ':', '/', '/', 'v', 'o', 'd', 'k', 'a', '.', 'd', 'e', 'v', '/' };
    var uri_obj: ?*anyopaque = null;
    if (createUriFn(&uri_str, 0, 0, &uri_obj) != 0 or uri_obj == null) fail(16, "CreateUri");

    const msxml6 = LoadLibraryA("msxml6.dll");
    if (msxml6 == 0) fail(17, "load msxml6.dll");
    if (GetProcAddress(msxml6, "DllGetClassObject") == null) fail(18, "msxml6 DllGetClassObject");

    const jscript = LoadLibraryA("jscript.dll");
    if (jscript == 0) fail(19, "load jscript.dll");
    if (GetProcAddress(jscript, "DllGetClassObject") == null) fail(20, "jscript DllGetClassObject");

    // 3. Extended Gaming/Display: amd_ags_x64.dll + dxcore.dll + rtworkq.dll + magnification.dll + cards.dll
    const ags = LoadLibraryA("amd_ags_x64.dll");
    if (ags == 0) fail(21, "load amd_ags_x64.dll");
    const pAgsVer = GetProcAddress(ags, "agsGetVersionNumber") orelse fail(22, "agsGetVersionNumber");
    const agsVerFn: *const fn () callconv(.c) i32 = @ptrCast(@alignCast(pAgsVer));
    if (agsVerFn() == 0) fail(23, "agsGetVersionNumber == 0");

    const dxcore = LoadLibraryA("dxcore.dll");
    if (dxcore == 0) fail(24, "load dxcore.dll");
    const pDxCore = GetProcAddress(dxcore, "DXCoreCreateAdapterFactory") orelse fail(25, "DXCoreCreateAdapterFactory");
    const dxCoreFn: *const fn (*const [16]u8, *?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pDxCore));
    const iid_dxcore = [16]u8{ 0x45, 0x59, 0xEE, 0x78, 0x6E, 0xC3, 0x13, 0x4B, 0xA6, 0x69, 0x00, 0x5D, 0xD1, 0x1C, 0x0F, 0x06 };
    var dxcore_fac: ?*anyopaque = null;
    if (dxCoreFn(&iid_dxcore, &dxcore_fac) != 0 or dxcore_fac == null) fail(26, "DXCoreCreateAdapterFactory");

    const rtwq = LoadLibraryA("rtworkq.dll");
    if (rtwq == 0) fail(27, "load rtworkq.dll");
    const pRtwqStart = GetProcAddress(rtwq, "RtwqStartup") orelse fail(28, "RtwqStartup");
    const pRtwqStop = GetProcAddress(rtwq, "RtwqShutdown") orelse fail(29, "RtwqShutdown");
    const rtwqStartFn: *const fn () callconv(.winapi) i32 = @ptrCast(@alignCast(pRtwqStart));
    const rtwqStopFn: *const fn () callconv(.winapi) i32 = @ptrCast(@alignCast(pRtwqStop));
    if (rtwqStartFn() != 0) fail(30, "RtwqStartup");
    if (rtwqStopFn() != 0) fail(31, "RtwqShutdown");

    const mag = LoadLibraryA("magnification.dll");
    if (mag == 0) fail(32, "load magnification.dll");
    const pMagInit = GetProcAddress(mag, "MagInitialize") orelse fail(33, "MagInitialize");
    const pMagUninit = GetProcAddress(mag, "MagUninitialize") orelse fail(34, "MagUninitialize");
    const magInitFn: *const fn () callconv(.winapi) i32 = @ptrCast(@alignCast(pMagInit));
    const magUninitFn: *const fn () callconv(.winapi) i32 = @ptrCast(@alignCast(pMagUninit));
    if (magInitFn() == 0) fail(35, "MagInitialize");
    if (magUninitFn() == 0) fail(36, "MagUninitialize");

    const cards = LoadLibraryA("cards.dll");
    if (cards == 0) fail(37, "load cards.dll");
    const pCdtInit = GetProcAddress(cards, "cdtInit") orelse fail(38, "cdtInit");
    const cdtInitFn: *const fn (*i32, *i32) callconv(.winapi) i32 = @ptrCast(@alignCast(pCdtInit));
    var cw: i32 = 0;
    var ch: i32 = 0;
    if (cdtInitFn(&cw, &ch) == 0 or cw != 71 or ch != 96) fail(39, "cdtInit");

    writeStr("PHASE7_WINRT_WEB_GAMING_OK\r\n");
    ExitProcess(0);
}
