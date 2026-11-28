// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Track 1 live PE64 verification binary (vodka_dll_test.exe).
// Proves recursive PE64 DLL loading, DllMain invocation, LoadLibraryA, GetProcAddress,
// and direct execution inside cross-compiled Vodka PE64 DLLs (version.dll, kernelbase.dll, ntdll.dll).

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(nStdHandle: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;
extern "kernel32" fn MultiByteToWideChar(cp: u32, flags: u32, src: [*]const u8, slen: i32, dst: [*]u16, dcap: i32) callconv(.winapi) i32;
extern "ntdll" fn RtlNtStatusToDosError(status: u32) callconv(.winapi) u32;

const VerLangFn = *const fn (u32, [*]u16, u32) callconv(.winapi) u32;
const GetVerFn = *const fn () callconv(.winapi) u32;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var written: u32 = 0;

    // 1. Direct IAT call into cross-compiled Vodka PE64 ntdll.dll
    const dos_err = RtlNtStatusToDosError(0xc0000034); // STATUS_OBJECT_NAME_NOT_FOUND -> ERROR_FILE_NOT_FOUND (2)
    if (dos_err != 2) ExitProcess(10);

    // 2. Direct IAT call into cross-compiled Vodka PE64 kernel32.dll
    var wide: [32]u16 = @splat(0);
    const wlen = MultiByteToWideChar(65001, 0, "Vodka", -1, &wide, 32);
    if (wlen != 6 or wide[0] != 'V' or wide[4] != 'a') ExitProcess(11);

    // 3. Dynamic LoadLibraryA + GetProcAddress into cross-compiled Vodka PE64 kernelbase.dll
    const kb_mod = LoadLibraryA("kernelbase.dll");
    if (kb_mod == 0) ExitProcess(12);
    const kb_ver_addr = GetProcAddress(kb_mod, "GetVersion");
    if (kb_ver_addr == 0) ExitProcess(13);
    const kbGetVer: GetVerFn = @ptrFromInt(kb_ver_addr);
    if ((kbGetVer() & 0xff) != 10) ExitProcess(14);

    // 4. Dynamic LoadLibraryA + GetProcAddress into cross-compiled Vodka PE64 version.dll
    const ver_mod = LoadLibraryA("version.dll");
    if (ver_mod == 0) ExitProcess(15);
    const fn_addr = GetProcAddress(ver_mod, "VerLanguageNameW");
    if (fn_addr == 0) ExitProcess(16);

    const verLang: VerLangFn = @ptrFromInt(fn_addr);
    var lang: [32]u16 = @splat(0);
    const n = verLang(0x0409, &lang, 32);
    if (n != 23 or lang[0] != 'E') ExitProcess(17);

    const ok = "VODKA_MULTI_DLL_EXEC_OK (ntdll.dll + kernel32.dll + kernelbase.dll + version.dll)\n";
    _ = WriteFile(stdout, ok.ptr, ok.len, &written, null);
    ExitProcess(0);
}
