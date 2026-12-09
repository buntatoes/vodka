// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows TEB64 / PEB64 ABI structures and architecture-specific inline
// assembly bridges (GS/FS TEB access + System V -> Microsoft x64 ABI trampolines).

const std = @import("std");
const builtin = @import("builtin");

pub const NtTib64 = extern struct {
    exception_list: u64 = 0, // 0x00
    stack_base: u64 = 0, // 0x08
    stack_limit: u64 = 0, // 0x10
    sub_system_tib: u64 = 0, // 0x18
    fiber_data: u64 = 0, // 0x20
    arbitrary_user_pointer: u64 = 0, // 0x28
    self: u64 = 0, // 0x30
};

pub const ClientId64 = extern struct {
    unique_process: u64 = 0,
    unique_thread: u64 = 0,
};

pub const UnicodeString64 = extern struct {
    length: u16 = 0,
    maximum_length: u16 = 0,
    _pad: u32 = 0,
    buffer: u64 = 0,
};

pub const ListEntry64 = extern struct {
    flink: u64 = 0,
    blink: u64 = 0,
};

pub const PebLdrData64 = extern struct {
    length: u32 = @sizeOf(PebLdrData64),
    initialized: u8 = 1,
    _pad: [3]u8 = @splat(0),
    ss_handle: u64 = 0,
    in_load_order_module_list: ListEntry64 = .{},
    in_memory_order_module_list: ListEntry64 = .{},
    in_initialization_order_module_list: ListEntry64 = .{},
};

pub const RtlUserProcessParameters64 = extern struct {
    maximum_length: u32 = @sizeOf(RtlUserProcessParameters64), // 0x00
    length: u32 = @sizeOf(RtlUserProcessParameters64), // 0x04
    flags: u32 = 1, // 0x08 (RTL_USER_PROCESS_PARAMETERS_NORMALIZED)
    debug_flags: u32 = 0, // 0x0C
    console_handle: u64 = 0, // 0x10
    console_flags: u32 = 0, // 0x18
    _pad0: u32 = 0, // 0x1C
    standard_input: u64 = 0x100, // 0x20
    standard_output: u64 = 0x101, // 0x28
    standard_error: u64 = 0x102, // 0x30
    current_directory_path: UnicodeString64 = .{}, // 0x38
    current_directory_handle: u64 = 0, // 0x48
    dll_path: UnicodeString64 = .{}, // 0x50
    image_path_name: UnicodeString64 = .{}, // 0x60
    command_line: UnicodeString64 = .{}, // 0x70
    environment: u64 = 0, // 0x80
    starting_x: u32 = 0, // 0x88
    starting_y: u32 = 0, // 0x8C
    count_x: u32 = 0, // 0x90
    count_y: u32 = 0, // 0x94
    count_chars_x: u32 = 80, // 0x98
    count_chars_y: u32 = 25, // 0x9C
    fill_attribute: u32 = 0, // 0xA0
    window_flags: u32 = 0, // 0xA4
    show_window_flags: u32 = 1, // 0xA8
    _pad1: u32 = 0, // 0xAC
    window_title: UnicodeString64 = .{}, // 0xB0
    desktop_info: UnicodeString64 = .{}, // 0xC0
    shell_info: UnicodeString64 = .{}, // 0xD0
    runtime_data: UnicodeString64 = .{}, // 0xE0
    environment_size: u64 = 0, // 0xF0
};

pub const RtlCriticalSection64 = extern struct {
    debug_info: u64 = 0, // 0x00
    lock_count: i32 = -1, // 0x08
    recursion_count: i32 = 0, // 0x0C
    owning_thread: u64 = 0, // 0x10
    lock_semaphore: u64 = 0, // 0x18
    spin_count: u64 = 0, // 0x20
};

pub const HEAP_GROWABLE: u32 = 0x00000002;
pub const HEAP_SEGMENT_SIGNATURE: u32 = 0xFFEEFFEE;
pub const HEAP_SIGNATURE: u32 = 0xEEFFEEFF;

/// Windows x64 NT heap header (`_HEAP`, Vista/7/8/10/11 layout) backing
/// `PEB.ProcessHeap`, `GetProcessHeap`, and `HeapCreate`.
pub const NtHeap64 = extern struct {
    entry: [16]u8 = @splat(0), // 0x00
    segment_signature: u32 = HEAP_SEGMENT_SIGNATURE, // 0x10
    segment_flags: u32 = 0, // 0x14
    segment_list_flink: u64 = 0, // 0x18
    segment_list_blink: u64 = 0, // 0x20
    heap_self: u64 = 0, // 0x28
    base_address: u64 = 0, // 0x30
    number_of_pages: u32 = 16, // 0x38
    _pad_to_flags: [0x70 - 0x3C]u8 = @splat(0),
    flags: u32 = HEAP_GROWABLE, // 0x70
    force_flags: u32 = 0, // 0x74
    compatibility_flags: u32 = 0, // 0x78
    encode_flag_mask: u32 = 0, // 0x7C
    encoding: [16]u8 = @splat(0), // 0x80
    interceptor: u32 = 0, // 0x90
    virtual_memory_threshold: u32 = 0xFE00, // 0x94
    signature: u32 = HEAP_SIGNATURE, // 0x98
    _tail: [0x400 - 0x9C]u8 = @splat(0),
};

var g_default_process_heap: NtHeap64 align(16) = .{};
var g_default_process_heaps: [1]u64 = .{0};
var g_default_process_heap_ready = std.atomic.Value(bool).init(false);

pub fn defaultProcessHeapHandle() usize {
    const addr = @intFromPtr(&g_default_process_heap);
    if (!g_default_process_heap_ready.load(.acquire)) {
        const list_addr = @intFromPtr(&g_default_process_heap.segment_list_flink);
        g_default_process_heap.segment_list_flink = list_addr;
        g_default_process_heap.segment_list_blink = list_addr;
        g_default_process_heap.heap_self = addr;
        g_default_process_heap.base_address = addr;
        g_default_process_heap.flags = HEAP_GROWABLE;
        g_default_process_heap.force_flags = 0;
        g_default_process_heap.signature = HEAP_SIGNATURE;
        g_default_process_heaps[0] = addr;
        g_default_process_heap_ready.store(true, .release);
    }
    return addr;
}

pub fn defaultProcessHeapsPtr() u64 {
    _ = defaultProcessHeapHandle();
    return @intFromPtr(&g_default_process_heaps);
}

pub const Peb64 = extern struct {
    inherited_address_space: u8 = 0, // 0x00
    read_image_file_exec_options: u8 = 0, // 0x01
    being_debugged: u8 = 0, // 0x02
    bit_field: u8 = 0, // 0x03
    _pad0: u32 = 0, // 0x04
    mutant: u64 = 0, // 0x08
    image_base_address: u64 = 0, // 0x10
    ldr: u64 = 0, // 0x18
    process_parameters: u64 = 0, // 0x20
    sub_system_data: u64 = 0, // 0x28
    process_heap: u64 = 0, // 0x30
    fast_peb_lock: u64 = 0, // 0x38
    _pad_to_procs: [0xB8 - 0x40]u8 = @splat(0),
    number_of_processors: u32 = 4, // 0xB8
    nt_global_flag: u32 = 0, // 0xBC
    _pad_to_heaps: [0xE8 - 0xC0]u8 = @splat(0),
    number_of_heaps: u32 = 1, // 0xE8
    maximum_number_of_heaps: u32 = 16, // 0xEC
    process_heaps: u64 = 0, // 0xF0
    _pad_to_osver: [0x118 - 0xF8]u8 = @splat(0),
    os_major_version: u32 = 10, // 0x118
    os_minor_version: u32 = 0, // 0x11C
    os_build_number: u16 = 19045, // 0x120
    os_csd_version: u16 = 0, // 0x122
    os_platform_id: u32 = 2, // 0x124 (VER_PLATFORM_WIN32_NT)
};

/// Windows x64 Thread Environment Block prefix with exact NT field offsets.
pub const Teb64 = extern struct {
    tib: NtTib64 = .{}, // 0x00 .. 0x38
    environment_pointer: u64 = 0, // 0x38
    client_id: ClientId64 = .{}, // 0x40 .. 0x50
    active_rpc_handle: u64 = 0, // 0x50
    thread_local_storage_pointer: u64 = 0, // 0x58
    peb: u64 = 0, // 0x60
    last_error_value: u32 = 0, // 0x68
    count_of_owned_critical_sections: u32 = 0, // 0x6C
    _reserved: [0x2f0 - 0x70]u8 = @splat(0),
    vodka_thread_data: [256]u8 = @splat(0), // 0x2f0 (matches NT GdiTebBatch area)
};

comptime {
    if (@offsetOf(NtTib64, "self") != 0x30) @compileError("NT_TIB64.Self must be at offset 0x30");
    if (@offsetOf(Teb64, "client_id") != 0x40) @compileError("TEB64.ClientId must be at offset 0x40");
    if (@offsetOf(Teb64, "peb") != 0x60) @compileError("TEB64.ProcessEnvironmentBlock must be at offset 0x60");
    if (@offsetOf(Teb64, "last_error_value") != 0x68) @compileError("TEB64.LastErrorValue must be at offset 0x68");
    if (@offsetOf(Teb64, "vodka_thread_data") != 0x2f0) @compileError("TEB64.vodka_thread_data must be at offset 0x2f0");
    if (@offsetOf(RtlUserProcessParameters64, "standard_output") != 0x28) @compileError("ProcessParameters.StandardOutput must be at 0x28");
    if (@offsetOf(RtlUserProcessParameters64, "image_path_name") != 0x60) @compileError("ProcessParameters.ImagePathName must be at 0x60");
    if (@offsetOf(RtlUserProcessParameters64, "command_line") != 0x70) @compileError("ProcessParameters.CommandLine must be at 0x70");
    if (@offsetOf(RtlUserProcessParameters64, "environment") != 0x80) @compileError("ProcessParameters.Environment must be at 0x80");
    if (@offsetOf(Peb64, "process_parameters") != 0x20) @compileError("PEB64.ProcessParameters must be at 0x20");
    if (@offsetOf(Peb64, "process_heap") != 0x30) @compileError("PEB64.ProcessHeap must be at 0x30");
    if (@offsetOf(Peb64, "fast_peb_lock") != 0x38) @compileError("PEB64.FastPebLock must be at 0x38");
    if (@offsetOf(Peb64, "nt_global_flag") != 0xBC) @compileError("PEB64.NtGlobalFlag must be at 0xBC");
    if (@offsetOf(Peb64, "number_of_heaps") != 0xE8) @compileError("PEB64.NumberOfHeaps must be at 0xE8");
    if (@offsetOf(Peb64, "process_heaps") != 0xF0) @compileError("PEB64.ProcessHeaps must be at 0xF0");
    if (@offsetOf(Peb64, "os_major_version") != 0x118) @compileError("PEB64.OSMajorVersion must be at 0x118");
    if (@offsetOf(NtHeap64, "flags") != 0x70) @compileError("NtHeap64.Flags must be at 0x70");
    if (@offsetOf(NtHeap64, "force_flags") != 0x74) @compileError("NtHeap64.ForceFlags must be at 0x74");
    if (@offsetOf(NtHeap64, "signature") != 0x98) @compileError("NtHeap64.Signature must be at 0x98");
}

extern "c" fn sysarch(number: c_int, args: ?*anyopaque) c_int;

/// Set the x86_64 user GS base register to point to a TEB64.
pub fn setUserGsBase(teb: *Teb64) bool {
    if (builtin.cpu.arch != .x86_64) return false;
    if (builtin.os.tag == .freebsd) {
        var val: usize = @intFromPtr(teb);
        return sysarch(131, &val) == 0; // AMD64_SET_GSBASE
    }
    if (builtin.os.tag != .linux) return false;
    const ARCH_SET_GS: usize = 0x1001;
    const SYS_arch_prctl: usize = 158;
    const ret = asm volatile ("syscall"
        : [ret] "={rax}" (-> usize),
        : [nr] "{rax}" (SYS_arch_prctl),
          [code] "{rdi}" (ARCH_SET_GS),
          [addr] "{rsi}" (@intFromPtr(teb)),
        : .{ .rcx = true, .r11 = true, .memory = true });
    return ret == 0;
}

/// Read current TEB self-pointer directly from hardware segment/TLS register.
pub inline fn readCurrentTebSelf() u64 {
    return switch (builtin.cpu.arch) {
        .x86_64 => asm volatile ("movq %%gs:0x30, %[out]"
            : [out] "=r" (-> u64),
        ),
        .x86 => @as(u64, asm volatile ("movl %%fs:0x18, %[out]"
            : [out] "=r" (-> u32),
        )),
        .aarch64 => asm volatile ("mrs %[out], tpidr_el0"
            : [out] "=r" (-> u64),
        ),
        else => 0,
    };
}

/// Call a 1-argument Microsoft x64 ABI (win64) function pointer from System V x86_64 Unix code.
pub fn callWin64_1(func_addr: usize, arg1: u64) u64 {
    if (builtin.cpu.arch == .x86_64) {
        return asm volatile (
            \\ pushq %%rbx
            \\ movq %%rsp, %%rbx
            \\ andq $-16, %%rsp
            \\ subq $32, %%rsp
            \\ callq *%%r11
            \\ movq %%rbx, %%rsp
            \\ popq %%rbx
            : [ret] "={rax}" (-> u64),
            : [fn_ptr] "{r11}" (func_addr),
              [a1] "{rcx}" (arg1),
            : .{ .rdx = true, .r8 = true, .r9 = true, .r10 = true, .memory = true });
    }
    const Fn = *const fn (u64) callconv(.c) u64;
    const f: Fn = @ptrFromInt(func_addr);
    return f(arg1);
}

/// Call a 2-argument Microsoft x64 ABI (win64) function pointer from System V x86_64 Unix code
/// using explicit inline assembly (rcx/rdx argument setup, 32-byte shadow space, 16-byte stack alignment).
pub fn callWin64_2(func_addr: usize, arg1: u64, arg2: u64) u64 {
    if (builtin.cpu.arch == .x86_64) {
        return asm volatile (
            \\ pushq %%rbx
            \\ movq %%rsp, %%rbx
            \\ andq $-16, %%rsp
            \\ subq $32, %%rsp
            \\ callq *%%r11
            \\ movq %%rbx, %%rsp
            \\ popq %%rbx
            : [ret] "={rax}" (-> u64),
            : [fn_ptr] "{r11}" (func_addr),
              [a1] "{rcx}" (arg1),
              [a2] "{rdx}" (arg2),
            : .{ .r8 = true, .r9 = true, .r10 = true, .memory = true });
    }
    const Fn = *const fn (u64, u64) callconv(.c) u64;
    const f: Fn = @ptrFromInt(func_addr);
    return f(arg1, arg2);
}

/// Call a 3-argument Microsoft x64 ABI (win64) function pointer (e.g. DllMain) from System V x86_64.
pub fn callWin64_3(func_addr: usize, arg1: u64, arg2: u64, arg3: u64) u64 {
    if (builtin.cpu.arch == .x86_64) {
        return asm volatile (
            \\ pushq %%rbx
            \\ movq %%rsp, %%rbx
            \\ andq $-16, %%rsp
            \\ subq $32, %%rsp
            \\ callq *%%r11
            \\ movq %%rbx, %%rsp
            \\ popq %%rbx
            : [ret] "={rax}" (-> u64),
            : [fn_ptr] "{r11}" (func_addr),
              [a1] "{rcx}" (arg1),
              [a2] "{rdx}" (arg2),
              [a3] "{r8}" (arg3),
            : .{ .r9 = true, .r10 = true, .memory = true });
    }
    const Fn = *const fn (u64, u64, u64) callconv(.c) u64;
    const f: Fn = @ptrFromInt(func_addr);
    return f(arg1, arg2, arg3);
}

fn testWin64Add(a: u64, b: u64) callconv(.{ .x86_64_win = .{} }) u64 {
    return a * 10 + b;
}

test "TEB64 offsets, GS-base hardware read, and SysV -> Win64 inline-asm bridge" {
    try std.testing.expectEqual(@as(usize, 0x30), @offsetOf(NtTib64, "self"));
    try std.testing.expectEqual(@as(usize, 0x60), @offsetOf(Teb64, "peb"));

    const res = callWin64_2(@intFromPtr(&testWin64Add), 4, 2);
    try std.testing.expectEqual(@as(u64, 42), res);

    if (builtin.cpu.arch == .x86_64 and (builtin.os.tag == .linux or builtin.os.tag == .freebsd)) {
        var teb = Teb64{};
        teb.tib.self = @intFromPtr(&teb);
        if (setUserGsBase(&teb)) {
            try std.testing.expectEqual(@intFromPtr(&teb), readCurrentTebSelf());
        }
    }
}
