// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 live PE64 end-to-end verification binary (vodka_server_rpc_test.exe).
// Exercises live AF_UNIX binary RPC calls from a Windows PE64 binary through
// libvodka_ntdll.so directly into vodkaserver's NT kernel subsystems:
// ping, global atoms, IOCP, job objects, named pipes, mailslots, clipboard, and file locks.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;
extern "kernel32" fn GlobalAddAtomA(lpString: [*:0]const u8) callconv(.winapi) u16;
extern "kernel32" fn GlobalFindAtomA(lpString: [*:0]const u8) callconv(.winapi) u16;
extern "kernel32" fn GlobalGetAtomNameA(nAtom: u16, lpBuffer: [*]u8, nSize: i32) callconv(.winapi) u32;
extern "kernel32" fn GlobalDeleteAtom(nAtom: u16) callconv(.winapi) u16;
extern "kernel32" fn CreateIoCompletionPort(file_handle: usize, existing_port: usize, key: usize, concurrency: u32) callconv(.winapi) usize;
extern "kernel32" fn PostQueuedCompletionStatus(port: usize, bytes: u32, key: usize, overlapped: usize) callconv(.winapi) i32;
extern "kernel32" fn GetQueuedCompletionStatus(port: usize, bytes: *u32, key: *usize, overlapped: *usize, timeout_ms: u32) callconv(.winapi) i32;
extern "kernel32" fn CreateJobObjectA(attrs: ?*anyopaque, name: ?[*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn AssignProcessToJobObject(hJob: usize, hProcess: usize) callconv(.winapi) i32;
extern "kernel32" fn GetModuleHandleA(name: ?[*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;

fn bytesEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (ca != cb) return false;
    }
    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var written: u32 = 0;

    const mod = GetModuleHandleA(null);

    // 1. VodkaRpcPing -> verifies live vodkaserver responds with "VODK" (0x564F444B)
    const fn_ping: *const fn () callconv(.winapi) u32 =
        @ptrCast(@alignCast(GetProcAddress(mod, "VodkaRpcPing") orelse ExitProcess(10)));
    if (fn_ping() != 0x564F444B) ExitProcess(11);

    // 2. Global Atoms: Add -> Find -> GetName -> Delete
    const atom_name = "VodkaWave11Atom";
    const atom_id = GlobalAddAtomA(atom_name);
    if (atom_id < 0xC000) ExitProcess(20);

    const found_id = GlobalFindAtomA("vodkawave11atom");
    if (found_id != atom_id) ExitProcess(21);

    var name_buf: [64]u8 = @splat(0);
    const name_len = GlobalGetAtomNameA(atom_id, &name_buf, name_buf.len);
    if (name_len != atom_name.len or !bytesEql(name_buf[0..name_len], atom_name)) ExitProcess(22);

    if (GlobalDeleteAtom(atom_id) != 0) ExitProcess(23);
    if (GlobalFindAtomA(atom_name) != 0) ExitProcess(24);

    // 3. IOCP: Create -> Post(1337, 0xCAFE, 0x1234) -> Get -> verify
    const iocp = CreateIoCompletionPort(INVALID_HANDLE_VALUE, 0, 0, 2);
    if (iocp == 0) ExitProcess(30);

    if (PostQueuedCompletionStatus(iocp, 1337, 0xCAFE, 0x1234) == 0) ExitProcess(31);

    var dq_bytes: u32 = 0;
    var dq_key: usize = 0;
    var dq_ov: usize = 0;
    if (GetQueuedCompletionStatus(iocp, &dq_bytes, &dq_key, &dq_ov, 0) == 0) ExitProcess(32);
    if (dq_bytes != 1337 or dq_key != 0xCAFE or dq_ov != 0x1234) ExitProcess(33);

    // 4. Job Object: Create -> Assign
    const job = CreateJobObjectA(null, "VodkaJob1");
    if (job == 0) ExitProcess(40);
    if (AssignProcessToJobObject(job, INVALID_HANDLE_VALUE) == 0) ExitProcess(41);

    // 5. Pipe, Mailslot, Clipboard, FileLock live RPC round-trips
    const fn_pipe: *const fn ([*:0]const u8, [*]const u8, u32, [*]u8, u32) callconv(.winapi) i32 =
        @ptrCast(@alignCast(GetProcAddress(mod, "VodkaRpcPipeRoundTrip") orelse ExitProcess(50)));
    const pipe_msg = "VodkaPipeOk";
    var pipe_out: [64]u8 = @splat(0);
    const pipe_n = fn_pipe("\\\\.\\pipe\\vodka_wave11", pipe_msg.ptr, pipe_msg.len, &pipe_out, pipe_out.len);
    if (pipe_n != pipe_msg.len or !bytesEql(pipe_out[0..@intCast(pipe_n)], pipe_msg)) ExitProcess(51);

    const fn_slot: *const fn ([*:0]const u8, [*]const u8, u32, [*]u8, u32) callconv(.winapi) i32 =
        @ptrCast(@alignCast(GetProcAddress(mod, "VodkaRpcMailslotRoundTrip") orelse ExitProcess(60)));
    const slot_msg = "VodkaMailslotOk";
    var slot_out: [64]u8 = @splat(0);
    const slot_n = fn_slot("\\\\.\\mailslot\\vodka_wave11", slot_msg.ptr, slot_msg.len, &slot_out, slot_out.len);
    if (slot_n != slot_msg.len or !bytesEql(slot_out[0..@intCast(slot_n)], slot_msg)) ExitProcess(61);

    const fn_clip: *const fn (u32, [*]const u8, u32, [*]u8, u32) callconv(.winapi) i32 =
        @ptrCast(@alignCast(GetProcAddress(mod, "VodkaRpcClipboardRoundTrip") orelse ExitProcess(70)));
    const clip_msg = "VodkaClipboardOk";
    var clip_out: [64]u8 = @splat(0);
    const clip_n = fn_clip(1, clip_msg.ptr, clip_msg.len, &clip_out, clip_out.len);
    if (clip_n != clip_msg.len or !bytesEql(clip_out[0..@intCast(clip_n)], clip_msg)) ExitProcess(71);

    const fn_lock: *const fn (u64, u64, u64) callconv(.winapi) i32 =
        @ptrCast(@alignCast(GetProcAddress(mod, "VodkaRpcFileLockTest") orelse ExitProcess(80)));
    if (fn_lock(0x1001, 64, 128) == 0) ExitProcess(81);

    const ok = "VODKA_SERVER_KERNEL_RPC_OK (ping=VODK, atoms=ok, iocp=1337, job=ok, pipe=ok, mailslot=ok, clipboard=ok, lock=ok)\n";
    _ = WriteFile(stdout, ok.ptr, ok.len, &written, null);
    ExitProcess(0);
}
