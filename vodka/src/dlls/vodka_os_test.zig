// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Track 2 live PE64 verification binary (vodka_os_test.exe).
// Exercises Win32 File I/O (Z:\tmp\...), HeapAlloc/HeapFree, VirtualAlloc/VirtualFree,
// CreateThread (with per-thread TEB64), CreateEventA/SetEvent, and WaitForSingleObject.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const GENERIC_READ: u32 = 0x80000000;
const GENERIC_WRITE: u32 = 0x40000000;
const CREATE_ALWAYS: u32 = 2;
const OPEN_EXISTING: u32 = 3;
const INFINITE: u32 = 0xFFFFFFFF;
const WAIT_OBJECT_0: u32 = 0;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn CreateFileA(name: [*:0]const u8, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: usize) callconv(.winapi) usize;
extern "kernel32" fn ReadFile(h: usize, buf: [*]u8, len: u32, read_n: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
extern "kernel32" fn DeleteFileA(name: [*:0]const u8) callconv(.winapi) i32;
extern "kernel32" fn GetProcessHeap() callconv(.winapi) usize;
extern "kernel32" fn HeapAlloc(heap: usize, flags: u32, bytes: usize) callconv(.winapi) ?[*]u8;
extern "kernel32" fn HeapFree(heap: usize, flags: u32, ptr: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn VirtualAlloc(addr: ?*anyopaque, size: usize, typ: u32, prot: u32) callconv(.winapi) ?[*]u8;
extern "kernel32" fn VirtualFree(addr: ?*anyopaque, size: usize, typ: u32) callconv(.winapi) i32;
extern "kernel32" fn CreateEventA(sa: ?*anyopaque, manual: i32, init_state: i32, name: ?[*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn SetEvent(h: usize) callconv(.winapi) i32;
extern "kernel32" fn CreateThread(sa: ?*anyopaque, stack: usize, start: usize, param: u64, flags: u32, tid: ?*u32) callconv(.winapi) usize;
extern "kernel32" fn WaitForSingleObject(h: usize, ms: u32) callconv(.winapi) u32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

var g_worker_magic: u32 = 0;

fn workerProc(event_handle: u64) callconv(.winapi) u32 {
    g_worker_magic = 0x564F444B;
    _ = SetEvent(@intCast(event_handle));
    return 7;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var written: u32 = 0;

    // 1. File I/O round-trip via Z:\tmp\vodka-os-layer-test.txt
    const fpath = "Z:\\tmp\\vodka-os-layer-test.txt";
    const wf = CreateFileA(fpath, GENERIC_WRITE, 0, null, CREATE_ALWAYS, 0, 0);
    if (wf == std.math.maxInt(usize)) ExitProcess(20);
    const payload = "VODKA_FILE_IO_OK";
    _ = WriteFile(wf, payload.ptr, payload.len, &written, null);
    _ = CloseHandle(wf);

    const rf = CreateFileA(fpath, GENERIC_READ, 0, null, OPEN_EXISTING, 0, 0);
    if (rf == std.math.maxInt(usize)) ExitProcess(21);
    var rbuf: [32]u8 = @splat(0);
    var rlen: u32 = 0;
    _ = ReadFile(rf, &rbuf, 32, &rlen, null);
    _ = CloseHandle(rf);
    _ = DeleteFileA(fpath);
    if (rlen != payload.len or rbuf[0] != 'V' or rbuf[15] != 'K') ExitProcess(22);

    // 2. HeapAlloc + VirtualAlloc
    const heap = GetProcessHeap();
    const hptr = HeapAlloc(heap, 0x08, 128) orelse ExitProcess(23);
    hptr[0] = 0xAA;
    _ = HeapFree(heap, 0, hptr);

    const vptr = VirtualAlloc(null, 8192, 0x3000, 0x04) orelse ExitProcess(24);
    vptr[4096] = 0x55;
    _ = VirtualFree(vptr, 0, 0x8000);

    // 3. Multi-threading (CreateThread + TEB64 + Event + WaitForSingleObject)
    const ev = CreateEventA(null, 1, 0, null);
    if (ev == 0) ExitProcess(25);
    var tid: u32 = 0;
    const th = CreateThread(null, 0, @intFromPtr(&workerProc), ev, 0, &tid);
    if (th == 0 or tid == 0) ExitProcess(26);
    if (WaitForSingleObject(ev, INFINITE) != WAIT_OBJECT_0) ExitProcess(27);
    if (WaitForSingleObject(th, INFINITE) != WAIT_OBJECT_0) ExitProcess(28);
    if (g_worker_magic != 0x564F444B) ExitProcess(29);
    _ = CloseHandle(th);
    _ = CloseHandle(ev);

    const ok = "VODKA_OS_LAYER_OK (FileIO + Heap + VirtualAlloc + CreateThread + EventWait)\n";
    _ = WriteFile(stdout, ok.ptr, ok.len, &written, null);
    ExitProcess(0);
}
