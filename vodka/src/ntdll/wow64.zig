// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka 32-bit PE32 (i386-windows) WoW64 Native Hardware Execution Engine:
// Maps PE32 images below 4 GiB (MAP_32BIT), applies HIGHLOW base relocations, binds 32-bit IATs
// to dynamic 32->64 hardware mode-switch stubs (CS=0x23 <-> CS=0x33), initializes TEB32/PEB32,
// and executes real compiled x86-32 Windows PE32 binaries at native CPU speed on Linux x86_64.

const std = @import("std");
const builtin = @import("builtin");
const pe = @import("pe.zig");
const os_thunks = @import("os_thunks.zig");
const win32_deep = @import("win32_deep_thunks.zig");
const gui_thunks = @import("gui_thunks.zig");
const syscall = @import("syscall.zig");

const PROT_READ: c_int = 1;
const PROT_WRITE: c_int = 2;
const PROT_EXEC: c_int = 4;
const MAP_PRIVATE: c_int = 2;
const MAP_ANONYMOUS: c_int = if (builtin.os.tag == .freebsd) 0x1000 else 0x20;
const MAP_32BIT: c_int = if (builtin.os.tag == .freebsd) 0x80000 else 0x40;
const MAP_FAILED: usize = std.math.maxInt(usize);

extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: i64) usize;
extern "c" fn munmap(addr: *anyopaque, len: usize) c_int;
extern "c" fn _exit(status: c_int) noreturn;

/// 32-bit Windows NT_TIB32 at %fs:0x00 (exact Win32 WoW64 layout).
pub const NtTib32 = extern struct {
    exception_list: u32 = 0xFFFFFFFF,
    stack_base: u32 = 0,
    stack_limit: u32 = 0,
    sub_system_tib: u32 = 0,
    fiber_data: u32 = 0,
    arbitrary_user_pointer: u32 = 0,
    self: u32 = 0, // %fs:0x18
};

/// 32-bit Windows TEB32 (%fs segment base).
pub const Teb32 = extern struct {
    tib: NtTib32 = .{},
    environment_pointer: u32 = 0,
    client_pid: u32 = 0, // 0x20
    client_tid: u32 = 0, // 0x24
    active_rpc_handle: u32 = 0,
    tls_pointer: u32 = 0, // 0x2C
    peb: u32 = 0, // %fs:0x30
    last_error_value: u32 = 0, // 0x34
    _pad: [0x88]u8 = @splat(0),
    wow64_reserved: u32 = 0, // 0xC0 -> Wow64Transition gate
};

/// 32-bit Windows PEB32.
pub const Peb32 = extern struct {
    inherited_address_space: u8 = 0,
    read_image_file_exec_options: u8 = 0,
    being_debugged: u8 = 0,
    bit_field: u8 = 0,
    mutant: u32 = 0xFFFFFFFF,
    image_base_address: u32 = 0, // 0x08
    ldr: u32 = 0, // 0x0C
    process_parameters: u32 = 0, // 0x10
};

pub const ImportDescriptor32 = extern struct {
    original_first_thunk: u32,
    time_date_stamp: u32,
    forwarder_chain: u32,
    name_rva: u32,
    first_thunk: u32,
};

pub const Pe32MappedImage = struct {
    allocator: std.mem.Allocator,
    buffer: []u8,
    info: pe.PeImageInfo,
    base32: u32,
    relocs_applied: usize,
    imports_bound: usize,

    pub fn deinit(self: *Pe32MappedImage) void {
        self.allocator.free(self.buffer);
    }
};

fn cStrAt(buf: []const u8, rva: usize) []const u8 {
    if (rva >= buf.len) return "";
    var end = rva;
    while (end < buf.len and buf[end] != 0) : (end += 1) {}
    return buf[rva..end];
}

pub const Wow64ResolverFn = *const fn (dll_name: []const u8, func_name: []const u8) ?u32;

/// Map a 32-bit PE32 (i386) image into a buffer, apply HIGHLOW relocations for `target_base32`,
/// and resolve 32-bit IAT entries via `resolver` (if provided).
pub fn mapPe32Image(
    allocator: std.mem.Allocator,
    raw: []const u8,
    target_base32: u32,
    resolver: ?Wow64ResolverFn,
) !Pe32MappedImage {
    const info = try pe.parsePeHeaders(raw);
    if (info.is_64bit or info.machine != pe.MACHINE_I386) return error.NotPe32Image;

    const mapped = try pe.mapIntoBuffer(allocator, raw, &info);
    errdefer allocator.free(mapped);

    const relocs = try pe.applyBaseRelocations(mapped, &info, target_base32);

    var bound: usize = 0;
    const imp_dir = info.data_dirs[pe.DIR_IMPORT];
    if (imp_dir.virtual_address != 0 and imp_dir.size >= @sizeOf(ImportDescriptor32)) {
        var off: usize = imp_dir.virtual_address;
        while (off + @sizeOf(ImportDescriptor32) <= mapped.len) : (off += @sizeOf(ImportDescriptor32)) {
            var desc: ImportDescriptor32 = undefined;
            @memcpy(std.mem.asBytes(&desc), mapped[off .. off + @sizeOf(ImportDescriptor32)]);
            if (desc.name_rva == 0 and desc.first_thunk == 0) break;

            const dll_name = cStrAt(mapped, desc.name_rva);
            var ilt_rva: usize = if (desc.original_first_thunk != 0) desc.original_first_thunk else desc.first_thunk;
            var iat_rva: usize = desc.first_thunk;

            while (ilt_rva + 4 <= mapped.len and iat_rva + 4 <= mapped.len) : ({
                ilt_rva += 4;
                iat_rva += 4;
            }) {
                const thunk = std.mem.readInt(u32, mapped[ilt_rva..][0..4], .little);
                if (thunk == 0) break;
                if ((thunk & 0x80000000) != 0) continue; // ordinal import

                const hint_rva: usize = thunk & 0x7FFFFFFF;
                if (hint_rva + 2 >= mapped.len) return error.InvalidImport;
                const func_name = cStrAt(mapped, hint_rva + 2);
                if (resolver) |r| {
                    if (r(dll_name, func_name)) |addr32| {
                        std.mem.writeInt(u32, mapped[iat_rva..][0..4], addr32, .little);
                        bound += 1;
                    }
                }
            }
        }
    }

    return .{
        .allocator = allocator,
        .buffer = mapped,
        .info = info,
        .base32 = target_base32,
        .relocs_applied = relocs,
        .imports_bound = bound,
    };
}

// ============================================================================
// Live Hardware WoW64 32-bit Execution Engine (CS=0x23 <-> CS=0x33 Call Gate)
// ============================================================================

const Wow64ThunkId = enum(u32) {
    exit_process = 1,
    get_std_handle = 2,
    write_file = 3,
    read_file = 4,
    create_file_a = 5,
    close_handle = 6,
    delete_file_a = 7,
    get_current_process_id = 8,
    get_current_thread_id = 9,
    get_last_error = 10,
    set_last_error = 11,
    get_version = 12,
    sleep = 13,
    get_process_heap = 14,
    heap_alloc = 15,
    heap_free = 16,
    virtual_alloc = 17,
    virtual_free = 18,
    get_command_line_a = 19,
    create_file_w = 20,
    set_file_pointer = 21,
    get_file_size = 22,
    get_file_attributes_a = 23,
    create_directory_a = 24,
    get_tick_count = 25,
    query_perf_counter = 26,
    query_perf_freq = 27,
    get_module_handle_a = 28,
    get_module_file_name_a = 29,
    get_env_var_a = 30,
    tls_alloc = 31,
    tls_free = 32,
    tls_get_value = 33,
    tls_set_value = 34,
    init_cs = 35,
    enter_cs = 36,
    leave_cs = 37,
    delete_cs = 38,
    create_event_a = 39,
    set_event = 40,
    reset_event = 41,
    wait_single = 42,
    virtual_protect = 43,
    message_box_a = 44,
    crt_malloc = 45,
    crt_calloc = 46,
    crt_free = 47,
    crt_puts = 48,
    crt_exit = 49,
    crt_strlen = 50,
    crt_memcpy = 51,
    crt_memset = 52,
    noop_ok = 63,
};

fn resolveWow64ThunkId(func_name: []const u8) Wow64ThunkId {
    const map = .{
        .{ "ExitProcess", Wow64ThunkId.exit_process },
        .{ "GetStdHandle", Wow64ThunkId.get_std_handle },
        .{ "WriteFile", Wow64ThunkId.write_file },
        .{ "ReadFile", Wow64ThunkId.read_file },
        .{ "CreateFileA", Wow64ThunkId.create_file_a },
        .{ "CreateFileW", Wow64ThunkId.create_file_w },
        .{ "CloseHandle", Wow64ThunkId.close_handle },
        .{ "DeleteFileA", Wow64ThunkId.delete_file_a },
        .{ "SetFilePointer", Wow64ThunkId.set_file_pointer },
        .{ "GetFileSize", Wow64ThunkId.get_file_size },
        .{ "GetFileAttributesA", Wow64ThunkId.get_file_attributes_a },
        .{ "CreateDirectoryA", Wow64ThunkId.create_directory_a },
        .{ "GetCurrentProcessId", Wow64ThunkId.get_current_process_id },
        .{ "GetCurrentThreadId", Wow64ThunkId.get_current_thread_id },
        .{ "GetLastError", Wow64ThunkId.get_last_error },
        .{ "SetLastError", Wow64ThunkId.set_last_error },
        .{ "GetVersion", Wow64ThunkId.get_version },
        .{ "Sleep", Wow64ThunkId.sleep },
        .{ "GetTickCount", Wow64ThunkId.get_tick_count },
        .{ "QueryPerformanceCounter", Wow64ThunkId.query_perf_counter },
        .{ "QueryPerformanceFrequency", Wow64ThunkId.query_perf_freq },
        .{ "GetProcessHeap", Wow64ThunkId.get_process_heap },
        .{ "HeapAlloc", Wow64ThunkId.heap_alloc },
        .{ "HeapFree", Wow64ThunkId.heap_free },
        .{ "VirtualAlloc", Wow64ThunkId.virtual_alloc },
        .{ "VirtualFree", Wow64ThunkId.virtual_free },
        .{ "VirtualProtect", Wow64ThunkId.virtual_protect },
        .{ "GetCommandLineA", Wow64ThunkId.get_command_line_a },
        .{ "GetModuleHandleA", Wow64ThunkId.get_module_handle_a },
        .{ "GetModuleFileNameA", Wow64ThunkId.get_module_file_name_a },
        .{ "GetEnvironmentVariableA", Wow64ThunkId.get_env_var_a },
        .{ "TlsAlloc", Wow64ThunkId.tls_alloc },
        .{ "TlsFree", Wow64ThunkId.tls_free },
        .{ "TlsGetValue", Wow64ThunkId.tls_get_value },
        .{ "TlsSetValue", Wow64ThunkId.tls_set_value },
        .{ "InitializeCriticalSection", Wow64ThunkId.init_cs },
        .{ "EnterCriticalSection", Wow64ThunkId.enter_cs },
        .{ "LeaveCriticalSection", Wow64ThunkId.leave_cs },
        .{ "DeleteCriticalSection", Wow64ThunkId.delete_cs },
        .{ "CreateEventA", Wow64ThunkId.create_event_a },
        .{ "SetEvent", Wow64ThunkId.set_event },
        .{ "ResetEvent", Wow64ThunkId.reset_event },
        .{ "WaitForSingleObject", Wow64ThunkId.wait_single },
        .{ "MessageBoxA", Wow64ThunkId.message_box_a },
        // cdecl CRT functions (caller cleans stack -> pop_bytes = 0)
        .{ "malloc", Wow64ThunkId.crt_malloc },
        .{ "calloc", Wow64ThunkId.crt_calloc },
        .{ "free", Wow64ThunkId.crt_free },
        .{ "puts", Wow64ThunkId.crt_puts },
        .{ "exit", Wow64ThunkId.crt_exit },
        .{ "_exit", Wow64ThunkId.crt_exit },
        .{ "strlen", Wow64ThunkId.crt_strlen },
        .{ "memcpy", Wow64ThunkId.crt_memcpy },
        .{ "memset", Wow64ThunkId.crt_memset },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return .noop_ok;
}

const Wow64GateResult = extern struct {
    eax: u32,
    pop_bytes: u32,
    ret_eip32: u32,
    new_esp32: u32,
};

// Shared low-4GB WoW64 runtime context accessed by the 32<->64 mode-switch trampolines
const Wow64GateContext = extern struct {
    saved_rsp64: u64 = 0, // +0x00
    saved_rbx64: u64 = 0, // +0x08
    saved_rbp64: u64 = 0, // +0x10
    saved_r12: u64 = 0, // +0x18
    saved_r13: u64 = 0, // +0x20
    saved_r14: u64 = 0, // +0x28
    saved_r15: u64 = 0, // +0x30
    thunk_id: u32 = 0, // +0x38
    esp32: u32 = 0, // +0x3C
    exit_code: u32 = 0, // +0x40
    exited: u32 = 0, // +0x44
    dispatch_fn: u64 = 0, // +0x48
    return_to_host64: u64 = 0, // +0x50
    enter32_addr: u64 = 0, // +0x58
};

fn readArg32(esp32: u32, idx: usize) u32 {
    const ptr: *const u32 = @ptrFromInt(@as(usize, esp32) + 4 + idx * 4);
    return ptr.*;
}

// Low-4GB bump allocator for 32-bit HeapAlloc/VirtualAlloc pointers
var g_heap32_base: usize = 0;
var g_heap32_off: usize = 0;
const HEAP32_SIZE: usize = 4 * 1024 * 1024;

fn allocLow32(bytes: usize) u32 {
    if (g_heap32_base == 0) {
        const m = mmap(null, HEAP32_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_32BIT, -1, 0);
        if (m == MAP_FAILED) return 0;
        g_heap32_base = m;
        g_heap32_off = 0;
    }
    const aligned = (bytes + 15) & ~@as(usize, 15);
    if (g_heap32_off + aligned > HEAP32_SIZE) return 0;
    const addr = g_heap32_base + g_heap32_off;
    g_heap32_off += aligned;
    return @intCast(addr);
}

fn wow64DispatchFromGate(ctx: *Wow64GateContext) callconv(.c) u64 {
    const id: Wow64ThunkId = @enumFromInt(ctx.thunk_id);
    const esp = ctx.esp32;
    const ret_eip: u32 = @as(*const u32, @ptrFromInt(@as(usize, esp))).*;

    var eax: u32 = 0;
    var pop_bytes: u32 = 0;

    switch (id) {
        .exit_process => {
            ctx.exit_code = readArg32(esp, 0);
            ctx.exited = 1;
            return 0; // signal exit back to 64-bit host
        },
        .get_std_handle => {
            const h = os_thunks.thunkGetStdHandle(readArg32(esp, 0));
            eax = @truncate(h);
            pop_bytes = 4;
        },
        .write_file => {
            const h: usize = readArg32(esp, 0);
            const buf_addr: usize = readArg32(esp, 1);
            const len: u32 = readArg32(esp, 2);
            const written_addr: usize = readArg32(esp, 3);
            const buf_p: ?[*]const u8 = if (buf_addr != 0) @ptrFromInt(buf_addr) else null;
            const wr_p: ?*u32 = if (written_addr != 0) @ptrFromInt(written_addr) else null;
            eax = @bitCast(os_thunks.thunkWriteFile(h, buf_p, len, wr_p, null));
            pop_bytes = 20;
        },
        .read_file => {
            const h: usize = readArg32(esp, 0);
            const buf_addr: usize = readArg32(esp, 1);
            const len: u32 = readArg32(esp, 2);
            const read_addr: usize = readArg32(esp, 3);
            const buf_p: ?[*]u8 = if (buf_addr != 0) @ptrFromInt(buf_addr) else null;
            const rd_p: ?*u32 = if (read_addr != 0) @ptrFromInt(read_addr) else null;
            eax = @bitCast(os_thunks.thunkReadFile(h, buf_p, len, rd_p, null));
            pop_bytes = 20;
        },
        .create_file_a => {
            const name_addr: usize = readArg32(esp, 0);
            const access: u32 = readArg32(esp, 1);
            const share: u32 = readArg32(esp, 2);
            const disp: u32 = readArg32(esp, 4);
            const flags: u32 = readArg32(esp, 5);
            const name_p: ?[*:0]const u8 = if (name_addr != 0) @ptrFromInt(name_addr) else null;
            eax = @truncate(os_thunks.thunkCreateFileA(name_p, access, share, null, disp, flags, 0));
            pop_bytes = 28;
        },
        .close_handle => {
            eax = @bitCast(os_thunks.thunkCloseHandle(readArg32(esp, 0)));
            pop_bytes = 4;
        },
        .delete_file_a => {
            const name_addr: usize = readArg32(esp, 0);
            const name_p: ?[*:0]const u8 = if (name_addr != 0) @ptrFromInt(name_addr) else null;
            eax = @bitCast(os_thunks.thunkDeleteFileA(name_p));
            pop_bytes = 4;
        },
        .get_current_process_id => {
            eax = os_thunks.thunkGetCurrentProcessId();
            pop_bytes = 0;
        },
        .get_current_thread_id => {
            eax = os_thunks.thunkGetCurrentThreadId();
            pop_bytes = 0;
        },
        .get_last_error => {
            eax = os_thunks.thunkGetLastError();
            pop_bytes = 0;
        },
        .set_last_error => {
            os_thunks.thunkSetLastError(readArg32(esp, 0));
            pop_bytes = 4;
        },
        .get_version => {
            eax = os_thunks.thunkGetVersion();
            pop_bytes = 0;
        },
        .sleep => {
            os_thunks.thunkSleep(readArg32(esp, 0));
            pop_bytes = 4;
        },
        .get_process_heap => {
            eax = 0x1000;
            pop_bytes = 0;
        },
        .heap_alloc => {
            const bytes = readArg32(esp, 2);
            eax = allocLow32(@max(bytes, 16));
            pop_bytes = 12;
        },
        .heap_free => {
            eax = 1;
            pop_bytes = 12;
        },
        .virtual_alloc => {
            const bytes = readArg32(esp, 1);
            eax = allocLow32(@max(bytes, 4096));
            pop_bytes = 16;
        },
        .virtual_free => {
            eax = 1;
            pop_bytes = 12;
        },
        .get_command_line_a => {
            const s = std.mem.span(os_thunks.thunkGetCommandLineA());
            const p32 = allocLow32(s.len + 1);
            if (p32 != 0) {
                const dst: [*]u8 = @ptrFromInt(p32);
                @memcpy(dst[0..s.len], s);
                dst[s.len] = 0;
            }
            eax = p32;
            pop_bytes = 0;
        },
        .create_file_w => {
            const name_addr: usize = readArg32(esp, 0);
            const name_p: ?[*:0]const u16 = if (name_addr != 0) @ptrFromInt(name_addr) else null;
            eax = @truncate(os_thunks.thunkCreateFileW(name_p, readArg32(esp, 1), readArg32(esp, 2), null, readArg32(esp, 4), readArg32(esp, 5), 0));
            pop_bytes = 28;
        },
        .set_file_pointer => {
            eax = os_thunks.thunkSetFilePointer(readArg32(esp, 0), @bitCast(readArg32(esp, 1)), null, readArg32(esp, 3));
            pop_bytes = 16;
        },
        .get_file_size => {
            const hi_addr: usize = readArg32(esp, 1);
            const hi_p: ?*u32 = if (hi_addr != 0) @ptrFromInt(hi_addr) else null;
            eax = win32_deep.thunkGetFileSize(readArg32(esp, 0), hi_p);
            pop_bytes = 8;
        },
        .get_file_attributes_a => {
            const p: ?[*:0]const u8 = if (readArg32(esp, 0) != 0) @ptrFromInt(readArg32(esp, 0)) else null;
            eax = os_thunks.thunkGetFileAttributesA(p);
            pop_bytes = 4;
        },
        .create_directory_a => {
            const p: ?[*:0]const u8 = if (readArg32(esp, 0) != 0) @ptrFromInt(readArg32(esp, 0)) else null;
            eax = @bitCast(os_thunks.thunkCreateDirectoryA(p, null));
            pop_bytes = 8;
        },
        .get_tick_count => {
            eax = win32_deep.thunkGetTickCount();
            pop_bytes = 0;
        },
        .query_perf_counter => {
            const out_addr: usize = readArg32(esp, 0);
            if (out_addr != 0) {
                var c: i64 = 0;
                _ = syscall.ntQueryPerformanceCounter(&c, null);
                const p: *align(1) i64 = @ptrFromInt(out_addr);
                p.* = c;
                eax = 1;
            }
            pop_bytes = 4;
        },
        .query_perf_freq => {
            const out_addr: usize = readArg32(esp, 0);
            if (out_addr != 0) {
                const p: *align(1) i64 = @ptrFromInt(out_addr);
                p.* = syscall.TICKS_PER_SEC;
                eax = 1;
            }
            pop_bytes = 4;
        },
        .get_module_handle_a => {
            eax = 0x0040_0000;
            pop_bytes = 4;
        },
        .get_module_file_name_a => {
            const buf_addr: usize = readArg32(esp, 1);
            const buf_p: ?[*]u8 = if (buf_addr != 0) @ptrFromInt(buf_addr) else null;
            eax = win32_deep.thunkGetModuleFileNameA(readArg32(esp, 0), buf_p, readArg32(esp, 2));
            pop_bytes = 12;
        },
        .get_env_var_a => {
            const np: ?[*:0]const u8 = if (readArg32(esp, 0) != 0) @ptrFromInt(readArg32(esp, 0)) else null;
            const bp: ?[*]u8 = if (readArg32(esp, 1) != 0) @ptrFromInt(readArg32(esp, 1)) else null;
            eax = os_thunks.thunkGetEnvironmentVariableA(np, bp, readArg32(esp, 2));
            pop_bytes = 12;
        },
        .tls_alloc => {
            eax = win32_deep.thunkTlsAlloc();
            pop_bytes = 0;
        },
        .tls_free => {
            eax = @bitCast(win32_deep.thunkTlsFree(readArg32(esp, 0)));
            pop_bytes = 4;
        },
        .tls_get_value => {
            const v = win32_deep.thunkTlsGetValue(readArg32(esp, 0));
            eax = @truncate(@intFromPtr(v));
            pop_bytes = 4;
        },
        .tls_set_value => {
            const val_u = readArg32(esp, 1);
            const ptr: ?*anyopaque = if (val_u != 0) @ptrFromInt(val_u) else null;
            eax = @bitCast(win32_deep.thunkTlsSetValue(readArg32(esp, 0), ptr));
            pop_bytes = 8;
        },
        .init_cs, .enter_cs, .leave_cs, .delete_cs => {
            eax = 0;
            pop_bytes = 4;
        },
        .create_event_a => {
            const np: ?[*:0]const u8 = if (readArg32(esp, 3) != 0) @ptrFromInt(readArg32(esp, 3)) else null;
            eax = @truncate(os_thunks.thunkCreateEventA(null, @bitCast(readArg32(esp, 1)), @bitCast(readArg32(esp, 2)), np));
            pop_bytes = 16;
        },
        .set_event => {
            eax = @bitCast(os_thunks.thunkSetEvent(readArg32(esp, 0)));
            pop_bytes = 4;
        },
        .reset_event => {
            eax = @bitCast(os_thunks.thunkResetEvent(readArg32(esp, 0)));
            pop_bytes = 4;
        },
        .wait_single => {
            eax = os_thunks.thunkWaitForSingleObject(readArg32(esp, 0), readArg32(esp, 1));
            pop_bytes = 8;
        },
        .virtual_protect => {
            const old_addr: usize = readArg32(esp, 3);
            if (old_addr != 0) @as(*u32, @ptrFromInt(old_addr)).* = 0x40;
            eax = 1;
            pop_bytes = 16;
        },
        .message_box_a => {
            _ = gui_thunks.thunkMessageBox(0, null, null, 0);
            eax = 1;
            pop_bytes = 16;
        },
        // cdecl CRT functions (pop_bytes = 0)
        .crt_malloc => {
            eax = allocLow32(@max(readArg32(esp, 0), 16));
            pop_bytes = 0;
        },
        .crt_calloc => {
            const total = @as(usize, readArg32(esp, 0)) * @as(usize, readArg32(esp, 1));
            const p32 = allocLow32(@max(total, 16));
            if (p32 != 0 and total > 0) @memset(@as([*]u8, @ptrFromInt(p32))[0..total], 0);
            eax = p32;
            pop_bytes = 0;
        },
        .crt_free => {
            eax = 0;
            pop_bytes = 0;
        },
        .crt_puts => {
            const p: ?[*:0]const u8 = if (readArg32(esp, 0) != 0) @ptrFromInt(readArg32(esp, 0)) else null;
            eax = @bitCast(win32_deep.thunkCrtPuts(p));
            pop_bytes = 0;
        },
        .crt_exit => {
            ctx.exit_code = readArg32(esp, 0);
            ctx.exited = 1;
            return 0;
        },
        .crt_strlen => {
            const p: ?[*:0]const u8 = if (readArg32(esp, 0) != 0) @ptrFromInt(readArg32(esp, 0)) else null;
            eax = @truncate(win32_deep.thunkStrlen(p));
            pop_bytes = 0;
        },
        .crt_memcpy => {
            const dst_u = readArg32(esp, 0);
            const src_u = readArg32(esp, 1);
            const n = readArg32(esp, 2);
            if (dst_u != 0 and src_u != 0 and n > 0) {
                @memcpy(@as([*]u8, @ptrFromInt(dst_u))[0..n], @as([*]const u8, @ptrFromInt(src_u))[0..n]);
            }
            eax = dst_u;
            pop_bytes = 0;
        },
        .crt_memset => {
            const dst_u = readArg32(esp, 0);
            const val: u8 = @truncate(readArg32(esp, 1));
            const n = readArg32(esp, 2);
            if (dst_u != 0 and n > 0) @memset(@as([*]u8, @ptrFromInt(dst_u))[0..n], val);
            eax = dst_u;
            pop_bytes = 0;
        },
        .noop_ok => {
            eax = 0;
            pop_bytes = 0;
        },
    }

    // Store return state back into ctx for trampoline resume into CS=0x23
    ctx.exit_code = eax;
    ctx.esp32 = esp + 4 + pop_bytes;
    return ret_eip;
}

/// Execute a real 32-bit x86 Windows PE32 (.exe) image natively on Linux x86_64 via CS=0x23 WoW64!
pub fn executePe32Image(allocator: std.mem.Allocator, raw: []const u8) !u32 {
    if (builtin.cpu.arch != .x86_64 or (builtin.os.tag != .linux and builtin.os.tag != .freebsd)) return error.UnsupportedArchitecture;

    const info = try pe.parsePeHeaders(raw);
    if (info.is_64bit or info.machine != pe.MACHINE_I386) return error.NotPe32Image;

    // 1. Map PE32 image into low 4 GiB executable memory (MAP_32BIT)
    const img_size = std.mem.alignForward(usize, info.size_of_image, 4096);
    const img_base = mmap(null, img_size, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS | MAP_32BIT, -1, 0);
    if (img_base == MAP_FAILED or img_base >= 0xFFFF_0000) return error.OutOfMemory;
    defer _ = munmap(@ptrFromInt(img_base), img_size);

    const mapped: []u8 = @as([*]u8, @ptrFromInt(img_base))[0..info.size_of_image];
    @memset(mapped, 0);
    const hdr_copy = @min(@as(usize, info.size_of_headers), @min(raw.len, mapped.len));
    @memcpy(mapped[0..hdr_copy], raw[0..hdr_copy]);

    for (0..info.section_count) |i| {
        const sec = try pe.getSection(raw, &info, i);
        if (sec.size_of_raw_data == 0) continue;
        const dst_off: usize = sec.virtual_address;
        const src_off: usize = sec.pointer_to_raw_data;
        if (src_off >= raw.len or dst_off >= mapped.len) continue;
        const copy_len = @min(@as(usize, sec.size_of_raw_data), @min(raw.len - src_off, mapped.len - dst_off));
        @memcpy(mapped[dst_off .. dst_off + copy_len], raw[src_off .. src_off + copy_len]);
    }

    const base32: u32 = @intCast(img_base);
    _ = try pe.applyBaseRelocations(mapped, &info, base32);

    // 2. Allocate 128 KiB low-4GB WoW64 trampoline + 32-bit stack + TEB32/PEB32 arena
    _ = @import("kuser_shared_data.zig").ensureMapped(4);
    const arena_size: usize = 128 * 1024;
    const arena_base = mmap(null, arena_size, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS | MAP_32BIT, -1, 0);
    if (arena_base == MAP_FAILED) return error.OutOfMemory;
    defer _ = munmap(@ptrFromInt(arena_base), arena_size);
    const arena: []u8 = @as([*]u8, @ptrFromInt(arena_base))[0..arena_size];
    @memset(arena, 0);

    // Layout inside arena:
    //   0x0000..0x0100: Wow64GateContext
    //   0x0100..0x0200: Teb32 + Peb32
    //   0x0200..0x0300: 64-bit host entry trampoline (enter64_to_32)
    //   0x0300..0x0400: 32-bit exit trampoline (exit32_to_64)
    //   0x0400..0x0500: 32-bit call-gate trampoline (gate32_to_64)
    //   0x0500..0x0600: 64-bit call-gate bridge (bridge64_thunk)
    //   0x0600..0x0700: 64-bit return-to-host epilog (ret64_to_host)
    //   0x1000..0x4000: Per-import 32-bit stubs (16 bytes each -> up to 768 imports)
    //   0x4000..0x20000: 32-bit stack (112 KiB)
    const ctx_addr: u32 = @intCast(arena_base);
    const ctx: *Wow64GateContext = @ptrFromInt(arena_base);
    const teb32: *Teb32 = @ptrFromInt(arena_base + 0x100);
    const peb32: *Peb32 = @ptrFromInt(arena_base + 0x1C0);
    peb32.image_base_address = base32;
    teb32.tib.self = @intCast(arena_base + 0x100);
    teb32.tib.stack_base = @intCast(arena_base + arena_size - 16);
    teb32.tib.stack_limit = @intCast(arena_base + 0x4000);
    teb32.peb = @intCast(arena_base + 0x1C0);

    const enter64_addr: usize = arena_base + 0x200;
    const exit32_addr: u32 = @intCast(arena_base + 0x300);
    const gate32_addr: u32 = @intCast(arena_base + 0x400);
    const bridge64_addr: u32 = @intCast(arena_base + 0x500);
    const ret64_addr: u32 = @intCast(arena_base + 0x600);

    ctx.dispatch_fn = @intFromPtr(&wow64DispatchFromGate);
    ctx.return_to_host64 = ret64_addr;
    ctx.enter32_addr = enter64_addr;

    // Emit ret64_to_host (64-bit): restores saved host callee-saved regs + rsp64, returns eax=ctx.exit_code
    {
        var p: usize = 0x600;
        const emit = struct {
            fn b(buf: []u8, pos: *usize, bytes: []const u8) void {
                @memcpy(buf[pos.* .. pos.* + bytes.len], bytes);
                pos.* += bytes.len;
            }
            fn u32le(buf: []u8, pos: *usize, v: u32) void {
                std.mem.writeInt(u32, buf[pos.*..][0..4], v, .little);
                pos.* += 4;
            }
        };
        // mov edi, ctx_addr (zero-extends to rdi)
        emit.b(arena, &p, &.{0xBF});
        emit.u32le(arena, &p, ctx_addr);
        // mov eax, [rdi + 0x40] (ctx.exit_code)
        emit.b(arena, &p, &.{ 0x8B, 0x47, 0x40 });
        // restore rbx, rbp, r12..r15, rsp
        emit.b(arena, &p, &.{ 0x48, 0x8B, 0x5F, 0x08 }); // mov rbx, [rdi+0x08]
        emit.b(arena, &p, &.{ 0x48, 0x8B, 0x6F, 0x10 }); // mov rbp, [rdi+0x10]
        emit.b(arena, &p, &.{ 0x4C, 0x8B, 0x67, 0x18 }); // mov r12, [rdi+0x18]
        emit.b(arena, &p, &.{ 0x4C, 0x8B, 0x6F, 0x20 }); // mov r13, [rdi+0x20]
        emit.b(arena, &p, &.{ 0x4C, 0x8B, 0x77, 0x28 }); // mov r14, [rdi+0x28]
        emit.b(arena, &p, &.{ 0x4C, 0x8B, 0x7F, 0x30 }); // mov r15, [rdi+0x30]
        emit.b(arena, &p, &.{ 0x48, 0x8B, 0x27 }); // mov rsp, [rdi+0x00]
        emit.b(arena, &p, &.{0xC3}); // ret
    }

    // Emit exit32_to_64 (32-bit): saves eax -> ctx.exit_code, ljmp 0x33:ret64_addr
    {
        var p: usize = 0x300;
        // mov [ctx_addr + 0x40], eax  (A3 <u32>)
        arena[p] = 0xA3;
        p += 1;
        std.mem.writeInt(u32, arena[p..][0..4], ctx_addr + 0x40, .little);
        p += 4;
        // ljmp 0x33:ret64_addr (EA <u32> 33 00)
        arena[p] = 0xEA;
        p += 1;
        std.mem.writeInt(u32, arena[p..][0..4], ret64_addr, .little);
        p += 4;
        arena[p] = 0x33;
        arena[p + 1] = 0x00;
    }

    // Emit gate32_to_64 (32-bit): eax = thunk_id; saves eax -> ctx.thunk_id, esp -> ctx.esp32; ljmp 0x33:bridge64_addr
    {
        var p: usize = 0x400;
        // mov [ctx_addr + 0x38], eax
        arena[p] = 0xA3;
        p += 1;
        std.mem.writeInt(u32, arena[p..][0..4], ctx_addr + 0x38, .little);
        p += 4;
        // mov [ctx_addr + 0x3C], esp  (89 25 <u32>)
        arena[p] = 0x89;
        arena[p + 1] = 0x25;
        p += 2;
        std.mem.writeInt(u32, arena[p..][0..4], ctx_addr + 0x3C, .little);
        p += 4;
        // ljmp 0x33:bridge64_addr
        arena[p] = 0xEA;
        p += 1;
        std.mem.writeInt(u32, arena[p..][0..4], bridge64_addr, .little);
        p += 4;
        arena[p] = 0x33;
        arena[p + 1] = 0x00;
    }

    // Emit bridge64_thunk (64-bit): switches to host rsp64 (aligned), calls wow64DispatchFromGate(ctx),
    // if return == 0 -> jmp ret64_addr, else loads eax=ctx.exit_code, esp=ctx.esp32, push 0x23, push rax(ret_eip), lretq!
    {
        var p: usize = 0x500;
        const w = struct {
            fn b(buf: []u8, pos: *usize, bytes: []const u8) void {
                @memcpy(buf[pos.* .. pos.* + bytes.len], bytes);
                pos.* += bytes.len;
            }
            fn u32le(buf: []u8, pos: *usize, v: u32) void {
                std.mem.writeInt(u32, buf[pos.*..][0..4], v, .little);
                pos.* += 4;
            }
        };
        // Preserve 32-bit callee-saved registers (EBX, EBP, ESI, EDI) using 64-bit-only R11/R12..R15!
        // mov r11d, ctx_addr (41 BB <u32>)
        w.b(arena, &p, &.{ 0x41, 0xBB });
        w.u32le(arena, &p, ctx_addr);
        // Save guest 32-bit rbx/rbp/rsi/rdi into r12..r15 (host SysV callee-saved!)
        w.b(arena, &p, &.{ 0x49, 0x89, 0xDC }); // mov r12, rbx
        w.b(arena, &p, &.{ 0x49, 0x89, 0xED }); // mov r13, rbp
        w.b(arena, &p, &.{ 0x49, 0x89, 0xF6 }); // mov r14, rsi
        w.b(arena, &p, &.{ 0x49, 0x89, 0xFF }); // mov r15, rdi
        // Switch to aligned host rsp64 and call wow64DispatchFromGate(rdi = ctx_addr)
        w.b(arena, &p, &.{ 0x49, 0x8B, 0x23 }); // mov rsp, [r11 + 0x00]
        w.b(arena, &p, &.{ 0x48, 0x83, 0xEC, 0x40 }); // sub rsp, 64
        w.b(arena, &p, &.{ 0x48, 0x83, 0xE4, 0xF0 }); // and rsp, -16
        w.b(arena, &p, &.{ 0x4C, 0x89, 0xDF }); // mov rdi, r11
        w.b(arena, &p, &.{ 0x41, 0xFF, 0x53, 0x48 }); // call [r11 + 0x48]
        // test rax, rax; jnz +8 (skips 5-byte mov edi + 3-byte jmp [rdi+0x50])
        w.b(arena, &p, &.{ 0x48, 0x85, 0xC0 });
        w.b(arena, &p, &.{ 0x75, 0x08 });
        // mov edi, ctx_addr; jmp [rdi + 0x50] (ret64_addr)
        w.b(arena, &p, &.{0xBF});
        w.u32le(arena, &p, ctx_addr);
        w.b(arena, &p, &.{ 0xFF, 0x67, 0x50 });
        // Resume 32-bit at ret_eip (rax) with guest EBX/EBP/ESI/EDI intact!
        w.b(arena, &p, &.{ 0x49, 0x89, 0xC2 }); // mov r10, rax (ret_eip)
        w.b(arena, &p, &.{ 0x41, 0xBB }); // mov r11d, ctx_addr
        w.u32le(arena, &p, ctx_addr);
        w.b(arena, &p, &.{ 0x4C, 0x89, 0xE3 }); // mov rbx, r12
        w.b(arena, &p, &.{ 0x4C, 0x89, 0xED }); // mov rbp, r13
        w.b(arena, &p, &.{ 0x4C, 0x89, 0xF6 }); // mov rsi, r14
        w.b(arena, &p, &.{ 0x4C, 0x89, 0xFF }); // mov rdi, r15
        w.b(arena, &p, &.{ 0x41, 0x8B, 0x43, 0x40 }); // mov eax, [r11 + 0x40] (return value)
        w.b(arena, &p, &.{ 0x41, 0x8B, 0x63, 0x3C }); // mov esp, [r11 + 0x3C] (adjusted 32-bit stack)
        // Load flat 32-bit user data segment (0x2B) into DS/ES before returning to CS=0x23
        w.b(arena, &p, &.{ 0x66, 0xBA, 0x2B, 0x00, 0x8E, 0xDA, 0x8E, 0xC2 });
        // pushq 0x23; pushq r10; lretq
        w.b(arena, &p, &.{ 0x6A, 0x23 });
        w.b(arena, &p, &.{ 0x41, 0x52 });
        w.b(arena, &p, &.{ 0x48, 0xCB });
    }

    // Emit enter64_to_32 (64-bit): fn(entry32: u64 (rdi), stack32: u64 (rsi)) callconv(.c) u32
    {
        var p: usize = 0x200;
        const w = struct {
            fn b(buf: []u8, pos: *usize, bytes: []const u8) void {
                @memcpy(buf[pos.* .. pos.* + bytes.len], bytes);
                pos.* += bytes.len;
            }
            fn u32le(buf: []u8, pos: *usize, v: u32) void {
                std.mem.writeInt(u32, buf[pos.*..][0..4], v, .little);
                pos.* += 4;
            }
        };
        // mov r10d, ctx_addr
        w.b(arena, &p, &.{ 0x41, 0xBA });
        w.u32le(arena, &p, ctx_addr);
        // save rsp, rbx, rbp, r12..r15 into ctx
        w.b(arena, &p, &.{ 0x49, 0x89, 0x22 }); // mov [r10+0x00], rsp
        w.b(arena, &p, &.{ 0x49, 0x89, 0x5A, 0x08 }); // mov [r10+0x08], rbx
        w.b(arena, &p, &.{ 0x49, 0x89, 0x6A, 0x10 }); // mov [r10+0x10], rbp
        w.b(arena, &p, &.{ 0x4D, 0x89, 0x62, 0x18 }); // mov [r10+0x18], r12
        w.b(arena, &p, &.{ 0x4D, 0x89, 0x6A, 0x20 }); // mov [r10+0x20], r13
        w.b(arena, &p, &.{ 0x4D, 0x89, 0x72, 0x28 }); // mov [r10+0x28], r14
        w.b(arena, &p, &.{ 0x4D, 0x89, 0x7A, 0x30 }); // mov [r10+0x30], r15
        // Load flat 32-bit user data segment (0x2B) into DS/ES before entering CS=0x23
        w.b(arena, &p, &.{ 0x66, 0xBA, 0x2B, 0x00, 0x8E, 0xDA, 0x8E, 0xC2 });
        // switch stack to rsi (stack32) and far-return into CS=0x23:rdi (entry32)
        w.b(arena, &p, &.{ 0x48, 0x89, 0xF4 }); // mov rsp, rsi
        w.b(arena, &p, &.{ 0x6A, 0x23 }); // push 0x23
        w.b(arena, &p, &.{0x57}); // push rdi
        w.b(arena, &p, &.{ 0x48, 0xCB }); // lretq
    }

    // 3. Bind 32-bit IAT entries to per-import 32-bit stubs at arena + 0x1000
    var stub_idx: usize = 0;
    const imp_dir = info.data_dirs[pe.DIR_IMPORT];
    if (imp_dir.virtual_address != 0 and imp_dir.size >= @sizeOf(ImportDescriptor32)) {
        var off: usize = imp_dir.virtual_address;
        while (off + @sizeOf(ImportDescriptor32) <= mapped.len) : (off += @sizeOf(ImportDescriptor32)) {
            var desc: ImportDescriptor32 = undefined;
            @memcpy(std.mem.asBytes(&desc), mapped[off .. off + @sizeOf(ImportDescriptor32)]);
            if (desc.name_rva == 0 and desc.first_thunk == 0) break;

            var ilt_rva: usize = if (desc.original_first_thunk != 0) desc.original_first_thunk else desc.first_thunk;
            var iat_rva: usize = desc.first_thunk;
            while (ilt_rva + 4 <= mapped.len and iat_rva + 4 <= mapped.len) : ({
                ilt_rva += 4;
                iat_rva += 4;
            }) {
                const thunk = std.mem.readInt(u32, mapped[ilt_rva..][0..4], .little);
                if (thunk == 0) break;
                if ((thunk & 0x80000000) != 0) continue;

                const hint_rva: usize = thunk & 0x7FFFFFFF;
                if (hint_rva + 2 >= mapped.len) return error.InvalidImport;
                const func_name = cStrAt(mapped, hint_rva + 2);
                const tid = resolveWow64ThunkId(func_name);

                if (stub_idx >= 768) return error.OutOfMemory;
                const stub_off = 0x1000 + stub_idx * 16;
                const stub_addr: u32 = @intCast(arena_base + stub_off);
                stub_idx += 1;

                // 32-bit stub: mov eax, tid (B8 <u32>); jmp rel32 gate32_addr (E9 <i32>)
                arena[stub_off] = 0xB8;
                std.mem.writeInt(u32, arena[stub_off + 1 ..][0..4], @intFromEnum(tid), .little);
                arena[stub_off + 5] = 0xE9;
                const next_ip: i64 = @intCast(stub_addr + 10);
                const rel32: i32 = @intCast(@as(i64, gate32_addr) - next_ip);
                std.mem.writeInt(i32, arena[stub_off + 6 ..][0..4], rel32, .little);

                std.mem.writeInt(u32, mapped[iat_rva..][0..4], stub_addr, .little);
            }
        }
    }

    // 4. Push exit32_addr as return address onto 32-bit stack and launch native 32-bit CS=0x23!
    const stack32_top: u32 = @intCast(arena_base + arena_size - 32);
    const sp_slot: *u32 = @ptrFromInt(@as(usize, stack32_top));
    sp_slot.* = exit32_addr;

    const entry32: u32 = base32 + info.entry_rva;
    const EnterFn = *const fn (u64, u64) callconv(.c) u32;
    const enter: EnterFn = @ptrFromInt(enter64_addr);
    _ = allocator;
    return enter(entry32, stack32_top);
}

test "WoW64 TEB32/PEB32 ABI offsets, PE32 HIGHLOW mapping, and live CS=0x23 execution" {
    try std.testing.expectEqual(@as(usize, 0x18), @offsetOf(Teb32, "tib") + @offsetOf(NtTib32, "self"));
    try std.testing.expectEqual(@as(usize, 0x30), @offsetOf(Teb32, "peb"));
    try std.testing.expectEqual(@as(usize, 0x34), @offsetOf(Teb32, "last_error_value"));
    try std.testing.expectEqual(@as(usize, 0xC0), @offsetOf(Teb32, "wow64_reserved"));
    try std.testing.expectEqual(@as(usize, 0x08), @offsetOf(Peb32, "image_base_address"));

    // Build a minimal valid 32-bit PE32 image with 32-bit machine code:
    //   mov eax, 42; ret   (B8 2A 00 00 00 C3)
    // plus a HIGHLOW relocation and execute it LIVE in hardware CS=0x23 compatibility mode!
    var raw: [0x600]u8 = @splat(0);
    std.mem.writeInt(u16, raw[0..2], pe.DOS_MAGIC, .little);
    std.mem.writeInt(u32, raw[0x3C..0x40], 0x80, .little);
    std.mem.writeInt(u32, raw[0x80..0x84], pe.PE_SIGNATURE, .little);
    std.mem.writeInt(u16, raw[0x84..0x86], pe.MACHINE_I386, .little);
    std.mem.writeInt(u16, raw[0x86..0x88], 2, .little);
    std.mem.writeInt(u16, raw[0x94..0x96], 0xE0, .little);

    const opt = 0x98;
    std.mem.writeInt(u16, raw[opt .. opt + 2], pe.PE32_MAGIC, .little);
    std.mem.writeInt(u32, raw[opt + 16 .. opt + 20], 0x1010, .little); // EntryPoint at RVA 0x1010
    std.mem.writeInt(u32, raw[opt + 28 .. opt + 32], 0x00400000, .little); // ImageBase32
    std.mem.writeInt(u32, raw[opt + 32 .. opt + 36], 0x1000, .little);
    std.mem.writeInt(u32, raw[opt + 36 .. opt + 40], 0x200, .little);
    std.mem.writeInt(u32, raw[opt + 56 .. opt + 60], 0x3000, .little);
    std.mem.writeInt(u32, raw[opt + 60 .. opt + 64], 0x200, .little);
    std.mem.writeInt(u32, raw[opt + 92 .. opt + 96], 16, .little);
    std.mem.writeInt(u32, raw[opt + 96 + 5 * 8 .. opt + 100 + 5 * 8], 0x2000, .little);
    std.mem.writeInt(u32, raw[opt + 100 + 5 * 8 .. opt + 104 + 5 * 8], 10, .little);

    const s0 = opt + 0xE0;
    @memcpy(raw[s0 .. s0 + 5], ".text");
    std.mem.writeInt(u32, raw[s0 + 8 .. s0 + 12], 0x200, .little);
    std.mem.writeInt(u32, raw[s0 + 12 .. s0 + 16], 0x1000, .little);
    std.mem.writeInt(u32, raw[s0 + 16 .. s0 + 20], 0x200, .little);
    std.mem.writeInt(u32, raw[s0 + 20 .. s0 + 24], 0x200, .little);
    std.mem.writeInt(u32, raw[0x204..0x208], 0x00401234, .little);
    // 32-bit entry at file offset 0x210 (RVA 0x1010): mov eax, 42; ret
    raw[0x210] = 0xB8;
    std.mem.writeInt(u32, raw[0x211..0x215], 42, .little);
    raw[0x215] = 0xC3;

    const s1 = s0 + @sizeOf(pe.SectionHeader);
    @memcpy(raw[s1 .. s1 + 6], ".reloc");
    std.mem.writeInt(u32, raw[s1 + 8 .. s1 + 12], 0x200, .little);
    std.mem.writeInt(u32, raw[s1 + 12 .. s1 + 16], 0x2000, .little);
    std.mem.writeInt(u32, raw[s1 + 16 .. s1 + 20], 0x200, .little);
    std.mem.writeInt(u32, raw[s1 + 20 .. s1 + 24], 0x400, .little);
    std.mem.writeInt(u32, raw[0x400..0x404], 0x1000, .little);
    std.mem.writeInt(u32, raw[0x404..0x408], 10, .little);
    std.mem.writeInt(u16, raw[0x408..0x40A], (@as(u16, pe.IMAGE_REL_BASED_HIGHLOW) << 12) | 0x004, .little);

    var mapped = try mapPe32Image(std.testing.allocator, &raw, 0x10000000, null);
    defer mapped.deinit();
    try std.testing.expectEqual(@as(usize, 1), mapped.relocs_applied);
    try std.testing.expectEqual(@as(u32, 0x10001234), std.mem.readInt(u32, mapped.buffer[0x1004..0x1008], .little));

    if ((builtin.os.tag == .linux or builtin.os.tag == .freebsd) and builtin.cpu.arch == .x86_64) {
        const rc = try executePe32Image(std.testing.allocator, &raw);
        try std.testing.expectEqual(@as(u32, 42), rc);
    }
}
