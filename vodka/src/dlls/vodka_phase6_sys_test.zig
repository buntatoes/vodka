// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Live PE64 COM/OLE/RPC, Shell/ComCtl/MSI/DbgHelp, Networking/HTTP & Crypto/SSPI/WMI
// verification binary (vodka_phase6_sys_test.exe).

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
    writeStr("PHASE6_FAIL: ");
    writeStr(msg);
    writeStr("\r\n");
    ExitProcess(code);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    // 1. COM/OLE/RPC: ole32.dll + oleaut32.dll + rpcrt4.dll
    const ole32 = LoadLibraryA("ole32.dll");
    if (ole32 == 0) fail(1, "load ole32.dll");
    const pCoInit = GetProcAddress(ole32, "CoInitializeEx") orelse fail(2, "CoInitializeEx");
    const pCoUninit = GetProcAddress(ole32, "CoUninitialize") orelse fail(3, "CoUninitialize");
    const pCoGuid = GetProcAddress(ole32, "CoCreateGuid") orelse fail(4, "CoCreateGuid");
    const pCoAlloc = GetProcAddress(ole32, "CoTaskMemAlloc") orelse fail(5, "CoTaskMemAlloc");
    const pCoFree = GetProcAddress(ole32, "CoTaskMemFree") orelse fail(6, "CoTaskMemFree");
    const coInitFn: *const fn (?*anyopaque, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pCoInit));
    const coUninitFn: *const fn () callconv(.winapi) void = @ptrCast(@alignCast(pCoUninit));
    const coGuidFn: *const fn (*[16]u8) callconv(.winapi) i32 = @ptrCast(@alignCast(pCoGuid));
    const coAllocFn: *const fn (usize) callconv(.winapi) ?*anyopaque = @ptrCast(@alignCast(pCoAlloc));
    const coFreeFn: *const fn (?*anyopaque) callconv(.winapi) void = @ptrCast(@alignCast(pCoFree));

    if (coInitFn(null, 0) < 0) fail(7, "CoInitializeEx");
    var guid: [16]u8 = @splat(0);
    if (coGuidFn(&guid) != 0) fail(8, "CoCreateGuid");
    const mem = coAllocFn(64) orelse fail(9, "CoTaskMemAlloc");
    coFreeFn(mem);
    coUninitFn();

    const oleaut = LoadLibraryA("oleaut32.dll");
    if (oleaut == 0) fail(10, "load oleaut32.dll");
    const pSysAlloc = GetProcAddress(oleaut, "SysAllocString") orelse fail(11, "SysAllocString");
    const pSysLen = GetProcAddress(oleaut, "SysStringLen") orelse fail(12, "SysStringLen");
    const pSysFree = GetProcAddress(oleaut, "SysFreeString") orelse fail(13, "SysFreeString");
    const sysAllocFn: *const fn ([*:0]const u16) callconv(.winapi) ?[*]u16 = @ptrCast(@alignCast(pSysAlloc));
    const sysLenFn: *const fn (?[*]const u16) callconv(.winapi) u32 = @ptrCast(@alignCast(pSysLen));
    const sysFreeFn: *const fn (?[*]u16) callconv(.winapi) void = @ptrCast(@alignCast(pSysFree));

    const w_vodka = [_:0]u16{ 'V', 'o', 'd', 'k', 'a' };
    const bstr = sysAllocFn(&w_vodka) orelse fail(14, "SysAllocString");
    if (sysLenFn(bstr) != 5) fail(15, "SysStringLen != 5");
    sysFreeFn(bstr);

    const rpc = LoadLibraryA("rpcrt4.dll");
    if (rpc == 0) fail(16, "load rpcrt4.dll");
    const pUuidCreate = GetProcAddress(rpc, "UuidCreate") orelse fail(17, "UuidCreate");
    const uuidCreateFn: *const fn (*[16]u8) callconv(.winapi) i32 = @ptrCast(@alignCast(pUuidCreate));
    var rpc_uuid: [16]u8 = @splat(0);
    if (uuidCreateFn(&rpc_uuid) != 0) fail(18, "UuidCreate");

    // 2. Shell/UI/MSI/DbgHelp: shlwapi.dll + comctl32.dll + msi.dll + dbghelp.dll
    const shlw = LoadLibraryA("shlwapi.dll");
    if (shlw == 0) fail(19, "load shlwapi.dll");
    const pStrCmpI = GetProcAddress(shlw, "StrCmpIA") orelse fail(20, "StrCmpIA");
    const strCmpIFn: *const fn ([*:0]const u8, [*:0]const u8) callconv(.winapi) i32 = @ptrCast(@alignCast(pStrCmpI));
    if (strCmpIFn("Vodka", "VODKA") != 0) fail(21, "StrCmpIA");

    const comctl = LoadLibraryA("comctl32.dll");
    if (comctl == 0) fail(22, "load comctl32.dll");
    const pIlCreate = GetProcAddress(comctl, "ImageList_Create") orelse fail(23, "ImageList_Create");
    const pIlCount = GetProcAddress(comctl, "ImageList_GetImageCount") orelse fail(24, "ImageList_GetImageCount");
    const pIlDestroy = GetProcAddress(comctl, "ImageList_Destroy") orelse fail(25, "ImageList_Destroy");
    const ilCreateFn: *const fn (i32, i32, u32, i32, i32) callconv(.winapi) usize = @ptrCast(@alignCast(pIlCreate));
    const ilCountFn: *const fn (usize) callconv(.winapi) i32 = @ptrCast(@alignCast(pIlCount));
    const ilDestroyFn: *const fn (usize) callconv(.winapi) i32 = @ptrCast(@alignCast(pIlDestroy));
    const himl = ilCreateFn(16, 16, 0x20, 4, 4);
    if (himl == 0 or ilCountFn(himl) != 0) fail(26, "ImageList_Create");
    _ = ilDestroyFn(himl);

    const msi = LoadLibraryA("msi.dll");
    if (msi == 0) fail(27, "load msi.dll");
    const pMsiRec = GetProcAddress(msi, "MsiCreateRecord") orelse fail(28, "MsiCreateRecord");
    const pMsiSet = GetProcAddress(msi, "MsiRecordSetInteger") orelse fail(29, "MsiRecordSetInteger");
    const pMsiGet = GetProcAddress(msi, "MsiRecordGetInteger") orelse fail(30, "MsiRecordGetInteger");
    const pMsiClose = GetProcAddress(msi, "MsiCloseHandle") orelse fail(31, "MsiCloseHandle");
    const msiRecFn: *const fn (u32) callconv(.winapi) u32 = @ptrCast(@alignCast(pMsiRec));
    const msiSetFn: *const fn (u32, u32, i32) callconv(.winapi) u32 = @ptrCast(@alignCast(pMsiSet));
    const msiGetFn: *const fn (u32, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pMsiGet));
    const msiCloseFn: *const fn (u32) callconv(.winapi) u32 = @ptrCast(@alignCast(pMsiClose));
    const hRec = msiRecFn(2);
    if (hRec == 0 or msiSetFn(hRec, 1, 1337) != 0 or msiGetFn(hRec, 1) != 1337) fail(32, "MsiRecord");
    _ = msiCloseFn(hRec);

    const dbg = LoadLibraryA("dbghelp.dll");
    if (dbg == 0) fail(33, "load dbghelp.dll");
    const pUndec = GetProcAddress(dbg, "UnDecorateSymbolName") orelse fail(34, "UnDecorateSymbolName");
    const undecFn: *const fn ([*:0]const u8, [*]u8, u32, u32) callconv(.winapi) u32 = @ptrCast(@alignCast(pUndec));
    var sym_buf: [64]u8 = @splat(0);
    if (undecFn("?foo@@YAXXZ", &sym_buf, 64, 0) == 0) fail(35, "UnDecorateSymbolName");

    // 3. Networking/HTTP: ws2_32.dll + dnsapi.dll + winhttp.dll + netapi32.dll
    const ws2 = LoadLibraryA("ws2_32.dll");
    if (ws2 == 0) fail(36, "load ws2_32.dll");
    const pWsaStart = GetProcAddress(ws2, "WSAStartup") orelse fail(37, "WSAStartup");
    const pWsaClean = GetProcAddress(ws2, "WSACleanup") orelse fail(38, "WSACleanup");
    const pHtons = GetProcAddress(ws2, "htons") orelse fail(39, "htons");
    const pInetAddr = GetProcAddress(ws2, "inet_addr") orelse fail(40, "inet_addr");
    const wsaStartFn: *const fn (u16, *[408]u8) callconv(.winapi) i32 = @ptrCast(@alignCast(pWsaStart));
    const wsaCleanFn: *const fn () callconv(.winapi) i32 = @ptrCast(@alignCast(pWsaClean));
    const htonsFn: *const fn (u16) callconv(.winapi) u16 = @ptrCast(@alignCast(pHtons));
    const inetAddrFn: *const fn ([*:0]const u8) callconv(.winapi) u32 = @ptrCast(@alignCast(pInetAddr));
    var wsa_data: [408]u8 = @splat(0);
    if (wsaStartFn(0x0202, &wsa_data) != 0) fail(41, "WSAStartup");
    if (htonsFn(0x1234) != 0x3412) fail(42, "htons");
    if (inetAddrFn("127.0.0.1") != 0x0100007F) fail(43, "inet_addr");
    _ = wsaCleanFn();

    const dns = LoadLibraryA("dnsapi.dll");
    if (dns == 0) fail(44, "load dnsapi.dll");
    const pDnsVal = GetProcAddress(dns, "DnsValidateName_A") orelse fail(45, "DnsValidateName_A");
    const dnsValFn: *const fn ([*:0]const u8, u32) callconv(.winapi) u32 = @ptrCast(@alignCast(pDnsVal));
    if (dnsValFn("vodka.local", 0) != 0) fail(46, "DnsValidateName_A");

    const whttp = LoadLibraryA("winhttp.dll");
    if (whttp == 0) fail(47, "load winhttp.dll");
    const pHttpPlat = GetProcAddress(whttp, "WinHttpCheckPlatform") orelse fail(48, "WinHttpCheckPlatform");
    const httpPlatFn: *const fn () callconv(.winapi) i32 = @ptrCast(@alignCast(pHttpPlat));
    if (httpPlatFn() == 0) fail(49, "WinHttpCheckPlatform");

    const netapi = LoadLibraryA("netapi32.dll");
    if (netapi == 0) fail(50, "load netapi32.dll");
    const pNetAlloc = GetProcAddress(netapi, "NetApiBufferAllocate") orelse fail(51, "NetApiBufferAllocate");
    const pNetFree = GetProcAddress(netapi, "NetApiBufferFree") orelse fail(52, "NetApiBufferFree");
    const netAllocFn: *const fn (u32, *?*anyopaque) callconv(.winapi) u32 = @ptrCast(@alignCast(pNetAlloc));
    const netFreeFn: *const fn (?*anyopaque) callconv(.winapi) u32 = @ptrCast(@alignCast(pNetFree));
    var nbuf: ?*anyopaque = null;
    if (netAllocFn(128, &nbuf) != 0 or nbuf == null) fail(53, "NetApiBufferAllocate");
    if (netFreeFn(nbuf) != 0) fail(54, "NetApiBufferFree");

    // 4. Crypto/AMSI/WMI: bcrypt.dll (real SHA-256) + crypt32.dll (real Base64) + amsi.dll + wbemprox.dll
    const bcr = LoadLibraryA("bcrypt.dll");
    if (bcr == 0) fail(55, "load bcrypt.dll");
    const pBOpen = GetProcAddress(bcr, "BCryptOpenAlgorithmProvider") orelse fail(56, "BCryptOpenAlgorithmProvider");
    const pBHash = GetProcAddress(bcr, "BCryptHash") orelse fail(57, "BCryptHash");
    const pBClose = GetProcAddress(bcr, "BCryptCloseAlgorithmProvider") orelse fail(58, "BCryptCloseAlgorithmProvider");
    const bOpenFn: *const fn (*usize, [*:0]const u16, ?[*:0]const u16, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pBOpen));
    const bHashFn: *const fn (usize, ?[*]const u8, u32, [*]const u8, u32, [*]u8, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pBHash));
    const bCloseFn: *const fn (usize, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pBClose));

    const alg_sha256 = [_:0]u16{ 'S', 'H', 'A', '2', '5', '6' };
    var hAlg: usize = 0;
    if (bOpenFn(&hAlg, &alg_sha256, null, 0) != 0 or hAlg == 0) fail(59, "BCryptOpenAlgorithmProvider");
    const msg_abc = "abc";
    var digest: [32]u8 = @splat(0);
    if (bHashFn(hAlg, null, 0, msg_abc.ptr, 3, &digest, 32) != 0) fail(60, "BCryptHash");
    // SHA-256("abc") starts with ba 78 16 bf 8f 01 cf ea
    if (digest[0] != 0xba or digest[1] != 0x78 or digest[2] != 0x16 or digest[3] != 0xbf) fail(61, "SHA-256 vector mismatch");
    _ = bCloseFn(hAlg, 0);

    const c32 = LoadLibraryA("crypt32.dll");
    if (c32 == 0) fail(62, "load crypt32.dll");
    const pB2S = GetProcAddress(c32, "CryptBinaryToStringA") orelse fail(63, "CryptBinaryToStringA");
    const b2sFn: *const fn ([*]const u8, u32, u32, ?[*]u8, *u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pB2S));
    var b64: [32]u8 = @splat(0);
    var b64_len: u32 = 32;
    if (b2sFn(msg_abc.ptr, 3, 0x40000001, &b64, &b64_len) == 0) fail(64, "CryptBinaryToStringA");
    if (b64[0] != 'Y' or b64[1] != 'W' or b64[2] != 'J' or b64[3] != 'j') fail(65, "Base64(abc) != YWJj");

    const amsi = LoadLibraryA("amsi.dll");
    if (amsi == 0) fail(66, "load amsi.dll");
    const pAmsiInit = GetProcAddress(amsi, "AmsiInitialize") orelse fail(67, "AmsiInitialize");
    const pAmsiUninit = GetProcAddress(amsi, "AmsiUninitialize") orelse fail(68, "AmsiUninitialize");
    const amsiInitFn: *const fn ([*:0]const u16, *usize) callconv(.winapi) i32 = @ptrCast(@alignCast(pAmsiInit));
    const amsiUninitFn: *const fn (usize) callconv(.winapi) void = @ptrCast(@alignCast(pAmsiUninit));
    var hAmsi: usize = 0;
    if (amsiInitFn(&w_vodka, &hAmsi) != 0 or hAmsi == 0) fail(69, "AmsiInitialize");
    amsiUninitFn(hAmsi);

    const wbem = LoadLibraryA("wbemprox.dll");
    if (wbem == 0) fail(70, "load wbemprox.dll");
    if (GetProcAddress(wbem, "DllGetClassObject") == null) fail(71, "wbemprox DllGetClassObject");

    writeStr("VODKA_PHASE6_SYS_OK (com/ole=ok, bstr=ok, rpc=ok, shlwapi=ok, comctl=ok, msi=ok, dbghelp=ok, ws2=ok, dns=ok, winhttp=ok, netapi=ok, sha256=ok, base64=ok, amsi=ok, wmi=ok)\r\n");
    ExitProcess(0);
}
