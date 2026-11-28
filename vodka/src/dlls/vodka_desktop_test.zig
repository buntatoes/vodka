// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 7 live PE64 Desktop/COM/Crypto/PSAPI verification binary (vodka_desktop_test.exe).
// Exercises bcrypt.dll, ole32.dll, shell32.dll, shlwapi.dll, and psapi.dll end-to-end.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

const Guid = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,
};

const ProcessMemoryCounters = extern struct {
    cb: u32,
    PageFaultCount: u32,
    PeakWorkingSetSize: usize,
    WorkingSetSize: usize,
    QuotaPeakPagedPoolUsage: usize,
    QuotaPagedPoolUsage: usize,
    QuotaPeakNonPagedPoolUsage: usize,
    QuotaNonPagedPoolUsage: usize,
    PagefileUsage: usize,
    PeakPagefileUsage: usize,
};

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

extern "bcrypt" fn BCryptGenRandom(alg: ?*anyopaque, buf: [*]u8, len: u32, flags: u32) callconv(.winapi) i32;
extern "ole32" fn CoInitializeEx(res: ?*anyopaque, coinit: u32) callconv(.winapi) i32;
extern "ole32" fn CoUninitialize() callconv(.winapi) void;
extern "ole32" fn CoCreateGuid(guid: *Guid) callconv(.winapi) i32;
extern "ole32" fn CoTaskMemAlloc(cb: usize) callconv(.winapi) ?[*]u8;
extern "ole32" fn CoTaskMemFree(pv: ?*anyopaque) callconv(.winapi) void;
extern "shell32" fn SHGetFolderPathA(hwnd: usize, csidl: i32, tok: usize, flags: u32, out: [*]u8) callconv(.winapi) i32;
extern "shlwapi" fn PathFindFileNameA(p: [*:0]const u8) callconv(.winapi) [*:0]const u8;
extern "shlwapi" fn StrCmpICA(a: [*:0]const u8, b: [*:0]const u8) callconv(.winapi) i32;
extern "psapi" fn GetProcessMemoryInfo(h: usize, pmc: *ProcessMemoryCounters, cb: u32) callconv(.winapi) i32;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var w: u32 = 0;

    var rnd: [16]u8 = @splat(0);
    if (BCryptGenRandom(null, &rnd, 16, 0) != 0) ExitProcess(60);

    if (CoInitializeEx(null, 0) != 0) ExitProcess(61);
    var guid: Guid = undefined;
    if (CoCreateGuid(&guid) != 0) ExitProcess(62);
    if ((guid.data3 & 0xF000) != 0x4000) ExitProcess(63);
    const mem = CoTaskMemAlloc(64) orelse ExitProcess(64);
    mem[0] = 0x56;
    CoTaskMemFree(mem);
    CoUninitialize();

    var folder: [260]u8 = @splat(0);
    if (SHGetFolderPathA(0, 0x25, 0, 0, &folder) != 0) ExitProcess(65);
    if (folder[0] != 'C' or folder[1] != ':') ExitProcess(66);

    const fname = PathFindFileNameA("C:\\Windows\\System32\\vodka.dll");
    if (StrCmpICA(fname, "VODKA.DLL") != 0) ExitProcess(67);

    var pmc: ProcessMemoryCounters = undefined;
    if (GetProcessMemoryInfo(0, &pmc, @sizeOf(ProcessMemoryCounters)) == 0 or pmc.WorkingSetSize == 0) ExitProcess(68);

    const ok = "VODKA_WAVE7_DESKTOP_OK (bcrypt + ole32 + shell32 + shlwapi + psapi)\n";
    _ = WriteFile(stdout, ok.ptr, ok.len, &w, null);
    ExitProcess(0);
}
