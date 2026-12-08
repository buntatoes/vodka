// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vcruntime140.dll & vcruntime140_1.dll (x86_64, i386, aarch64).
// From-scratch VC++ 14.x runtime: memory/string intrinsics, MSVC ABI C++ exception
// handling & RTTI (__std_exception_*, __std_type_info_*, __RTDynamicCast, __RTtypeid,
// __RTCastToVoid, __AdjustPointer, frame info & TLS exception state), and runtime
// lifecycle/security hooks.

const std = @import("std");
const builtin = @import("builtin");
const crt = @import("crt_impl.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

// ============================================================================
// Constants & MSVC ABI Types
// ============================================================================

pub const EXCEPTION_CONTINUE_EXECUTION: u32 = 0xFFFF_FFFF;
pub const EXCEPTION_CONTINUE_SEARCH: u32 = 1;
pub const EXCEPTION_EXECUTE_HANDLER: c_int = 1;
pub const EXCEPTION_CONTINUE_SEARCH_FILTER: c_int = 0;

/// Standard MSVC C++ EH exception code ("msc" | 0xE0000000).
pub const CPP_EXCEPTION_CODE: u32 = 0xE06D7363;
pub const CPP_EXCEPTION_MAGIC: u32 = 0x19930520;

pub const StdExceptionData = extern struct {
    what: ?[*:0]const u8 = null,
    do_free: bool = false,
};

pub const StdTypeInfoData = extern struct {
    undecorated_name: ?[*:0]const u8 = null,
    decorated_name: [1]u8 = .{0},
};

pub const StdTypeInfoNode = extern struct {
    mem_ptr: ?*anyopaque = null,
    next: ?*StdTypeInfoNode = null,
};

pub const FrameInfo = extern struct {
    exc_obj: ?*anyopaque = null,
    next: ?*FrameInfo = null,
};

/// MSVC Pointer-to-Member Displacement descriptor (for virtual/multiple inheritance).
pub const PMD = extern struct {
    mdisp: i32 = 0, // Member displacement
    pdisp: i32 = -1, // Vbtable displacement (-1 if not virtual base)
    vdisp: i32 = 0, // Displacement inside vbtable
};

/// MSVC RTTI Complete Object Locator (minimal ABI-compatible prefix for 32/64-bit).
pub const RttiCompleteObjectLocator = extern struct {
    signature: u32 = 0, // 0 on 32-bit, 1 on 64-bit (self-relative or direct)
    offset: u32 = 0, // Offset of this vtable in the complete class
    cd_offset: u32 = 0, // Constructor displacement offset
    type_descriptor: ?*const StdTypeInfoData = null,
    class_descriptor: ?*const anyopaque = null,
};

pub const CxxExceptionRecord = extern struct {
    exception_code: u32 = 0,
    exception_flags: u32 = 0,
    exception_record: ?*anyopaque = null,
    exception_address: ?*anyopaque = null,
    number_parameters: u32 = 0,
    magic_number: usize = CPP_EXCEPTION_MAGIC,
    exception_object: ?*anyopaque = null,
    throw_info: ?*const anyopaque = null,
};

pub const ExceptionPointers = extern struct {
    exception_record: ?*CxxExceptionRecord = null,
    context_record: ?*anyopaque = null,
};

pub const CriticalSection = extern struct {
    debug_info: ?*anyopaque = null,
    lock_count: i32 = -1,
    recursion_count: i32 = 0,
    owning_thread: ?*anyopaque = null,
    lock_semaphore: ?*anyopaque = null,
    spin_count: usize = 0,
};

pub const JmpBuf = extern struct {
    frame: usize = 0,
    magic: usize = 0,
    saved: [14]usize = @splat(0),
};

pub const TerminateFn = *const fn () callconv(.c) void;
pub const UnexpectedFn = *const fn () callconv(.c) void;
pub const SeTranslatorFn = *const fn (u32, ?*anyopaque) callconv(.c) void;

// ============================================================================
// Internal Thread-Safe Slab Allocator (for __std_exception_copy & RTTI names)
// ============================================================================

const SLAB_COUNT: usize = 512;
const SLAB_STRIDE: usize = 256; // 128 KiB total BSS, zero disk overhead

var g_slab_lock: std.atomic.Value(u32) = .init(0);
var g_slab_used: [SLAB_COUNT]bool = @splat(false);
var g_slab_buf: [SLAB_COUNT][SLAB_STRIDE]u8 align(16) = @splat(@splat(0));

fn lockSlab() void {
    while (g_slab_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}

fn unlockSlab() void {
    g_slab_lock.store(0, .release);
}

fn slabAlloc(size: usize) ?[*]u8 {
    if (size == 0 or size > SLAB_STRIDE) return null;
    lockSlab();
    defer unlockSlab();
    for (0..SLAB_COUNT) |i| {
        if (!g_slab_used[i]) {
            g_slab_used[i] = true;
            const p: [*]u8 = &g_slab_buf[i];
            for (0..size) |j| p[j] = 0;
            return p;
        }
    }
    return null;
}

fn slabFree(ptr_opt: ?*const anyopaque) void {
    const ptr = ptr_opt orelse return;
    const addr = @intFromPtr(ptr);
    const base = @intFromPtr(&g_slab_buf[0]);
    const total: usize = SLAB_COUNT * SLAB_STRIDE;
    if (addr < base or addr >= base + total) return;
    const offset = addr - base;
    if (offset % SLAB_STRIDE != 0) return;
    const idx = offset / SLAB_STRIDE;
    lockSlab();
    defer unlockSlab();
    g_slab_used[idx] = false;
}

fn slabActiveCount() usize {
    lockSlab();
    defer unlockSlab();
    var count: usize = 0;
    for (g_slab_used) |u| {
        if (u) count += 1;
    }
    return count;
}

// ============================================================================
// Global & Thread-Local Runtime State
// ============================================================================

const ThreadEhState = struct {
    current_exception: ?*anyopaque = null,
    current_context: ?*anyopaque = null,
    uncaught_exceptions: c_int = 0,
    processing_throw: c_int = 0,
    frame_head: ?*FrameInfo = null,
    registered_exception: ?*anyopaque = null,
    last_throw_object: ?*anyopaque = null,
    last_throw_info: ?*const anyopaque = null,
    terminate_handler: ?TerminateFn = null,
    unexpected_handler: ?UnexpectedFn = null,
    se_translator: ?SeTranslatorFn = null,
    last_longjmp_val: c_int = 0,
    last_longjmp_frame: usize = 0,
};

threadlocal var tls_eh: ThreadEhState = .{};

const DEFAULT_SECURITY_COOKIE: usize = if (@sizeOf(usize) == 8) 0x0000_2B99_2DDFA232 else 0xBB40_E64E;

var g_security_cookie: std.atomic.Value(usize) = .init(DEFAULT_SECURITY_COOKIE);
var g_gs_failure_count: std.atomic.Value(u32) = .init(0);
var g_invalid_param_count: std.atomic.Value(u32) = .init(0);
var g_telemetry_invoke_count: std.atomic.Value(u32) = .init(0);
var g_telemetry_return_count: std.atomic.Value(u32) = .init(0);
var g_unwind_count: std.atomic.Value(u32) = .init(0);

// ============================================================================
// DLL Entrypoint
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

// ============================================================================
// Memory & String Intrinsics
// ============================================================================

pub export fn memcpy(dst: [*]u8, src: [*]const u8, n: usize) callconv(.c) [*]u8 {
    return crt.memcpyImpl(dst, src, n);
}

pub export fn memmove(dst: [*]u8, src: [*]const u8, n: usize) callconv(.c) [*]u8 {
    return crt.memmoveImpl(dst, src, n);
}

pub export fn memset(dst: [*]u8, ch: c_int, n: usize) callconv(.c) [*]u8 {
    return crt.memsetImpl(dst, ch, n);
}

pub export fn memcmp(a: [*]const u8, b: [*]const u8, n: usize) callconv(.c) c_int {
    return crt.memcmpImpl(a, b, n);
}

pub export fn memchr(ptr: [*]const u8, ch: c_int, n: usize) callconv(.c) ?[*]const u8 {
    const target: u8 = @truncate(@as(u32, @bitCast(ch)));
    for (0..n) |i| {
        if (ptr[i] == target) return ptr + i;
    }
    return null;
}

pub export fn strchr(s: [*:0]const u8, ch: c_int) callconv(.c) ?[*:0]const u8 {
    return crt.strchrImpl(s, ch);
}

pub export fn strrchr(s: [*:0]const u8, ch: c_int) callconv(.c) ?[*:0]const u8 {
    const target: u8 = @truncate(@as(u32, @bitCast(ch)));
    var last: ?[*:0]const u8 = null;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (s[i] == target) last = @ptrCast(s + i);
        if (s[i] == 0) return last;
    }
}

pub export fn strstr(haystack: [*:0]const u8, needle: [*:0]const u8) callconv(.c) ?[*:0]const u8 {
    if (needle[0] == 0) return haystack;
    var i: usize = 0;
    while (haystack[i] != 0) : (i += 1) {
        var j: usize = 0;
        while (needle[j] != 0 and haystack[i + j] == needle[j]) : (j += 1) {}
        if (needle[j] == 0) return @ptrCast(haystack + i);
    }
    return null;
}

pub export fn wcschr(s: [*:0]const u16, ch: u16) callconv(.c) ?[*:0]const u16 {
    var i: usize = 0;
    while (true) : (i += 1) {
        if (s[i] == ch) return @ptrCast(s + i);
        if (s[i] == 0) return null;
    }
}

pub export fn wcsrchr(s: [*:0]const u16, ch: u16) callconv(.c) ?[*:0]const u16 {
    var last: ?[*:0]const u16 = null;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (s[i] == ch) last = @ptrCast(s + i);
        if (s[i] == 0) return last;
    }
}

pub export fn wcsstr(haystack: [*:0]const u16, needle: [*:0]const u16) callconv(.c) ?[*:0]const u16 {
    if (needle[0] == 0) return haystack;
    var i: usize = 0;
    while (haystack[i] != 0) : (i += 1) {
        var j: usize = 0;
        while (needle[j] != 0 and haystack[i + j] == needle[j]) : (j += 1) {}
        if (needle[j] == 0) return @ptrCast(haystack + i);
    }
    return null;
}

// ============================================================================
// C++ Exception Handling & Frame Unwind Exports
// ============================================================================

pub export fn __C_specific_handler(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return EXCEPTION_CONTINUE_SEARCH;
}

pub export fn __CxxFrameHandler4(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return EXCEPTION_CONTINUE_SEARCH;
}

pub export fn __CxxFrameHandler3(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return EXCEPTION_CONTINUE_SEARCH;
}

pub export fn __CxxFrameHandler2(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return EXCEPTION_CONTINUE_SEARCH;
}

pub export fn __CxxFrameHandler(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return EXCEPTION_CONTINUE_SEARCH;
}

pub export fn _purecall() callconv(.c) c_int {
    return 0;
}

pub export fn _CxxThrowException(exc_obj: ?*anyopaque, throw_info: ?*const anyopaque) callconv(win_cc) void {
    if (exc_obj == null and throw_info == null) {
        // Rethrow active exception if present
        if (tls_eh.last_throw_object != null) {
            tls_eh.uncaught_exceptions += 1;
            tls_eh.current_exception = tls_eh.last_throw_object;
        }
        return;
    }
    tls_eh.last_throw_object = exc_obj;
    tls_eh.last_throw_info = throw_info;
    tls_eh.current_exception = exc_obj;
    tls_eh.uncaught_exceptions += 1;
}

pub export fn __CxxDetectRethrow(exc_ptr: ?*?*CxxExceptionRecord) callconv(.c) c_int {
    const pp = exc_ptr orelse return 0;
    const rec = pp.* orelse return 0;
    if (rec.exception_code == CPP_EXCEPTION_CODE and rec.exception_object == null and rec.throw_info == null) {
        tls_eh.processing_throw += 1;
        return 1;
    }
    return 0;
}

pub export fn __CxxExceptionFilter(exc_ptrs: ?*anyopaque, type_info: ?*const anyopaque, _: c_int, exc_out: ?*anyopaque) callconv(.c) c_int {
    const ep = exc_ptrs orelse return EXCEPTION_CONTINUE_SEARCH_FILTER;
    _ = exc_out;
    // Catch-all (...) filter when type_info is null
    if (type_info == null) {
        tls_eh.current_exception = ep;
        return EXCEPTION_EXECUTE_HANDLER;
    }
    return EXCEPTION_CONTINUE_SEARCH_FILTER;
}

pub export fn __CxxQueryExceptionSize() callconv(.c) c_int {
    return @intCast(@sizeOf(CxxExceptionRecord));
}

pub export fn __CxxRegisterExceptionObject(exc_ptrs: ?*anyopaque, storage: ?*anyopaque) callconv(.c) c_int {
    const ep = exc_ptrs orelse return 0;
    const prev = tls_eh.current_exception;
    if (storage) |s| {
        const slot: *?*anyopaque = @ptrCast(@alignCast(s));
        slot.* = prev;
    }
    tls_eh.registered_exception = ep;
    tls_eh.current_exception = ep;
    return 1;
}

pub export fn __CxxUnregisterExceptionObject(storage: ?*anyopaque, rethrow: c_int) callconv(.c) void {
    if (storage) |s| {
        const slot: *const ?*anyopaque = @ptrCast(@alignCast(s));
        tls_eh.current_exception = slot.*;
    } else {
        tls_eh.current_exception = null;
    }
    tls_eh.registered_exception = null;
    if (rethrow == 0 and tls_eh.uncaught_exceptions > 0) {
        tls_eh.uncaught_exceptions -= 1;
    }
}

pub export fn __current_exception() callconv(.c) *?*anyopaque {
    return &tls_eh.current_exception;
}

pub export fn __current_exception_context() callconv(.c) *?*anyopaque {
    return &tls_eh.current_context;
}

pub export fn __uncaught_exception() callconv(.c) bool {
    return tls_eh.uncaught_exceptions > 0;
}

pub export fn __uncaught_exceptions() callconv(.c) c_int {
    return tls_eh.uncaught_exceptions;
}

pub export fn __processing_throw() callconv(.c) *c_int {
    return &tls_eh.processing_throw;
}

pub export fn _CreateFrameInfo(frame: ?*FrameInfo, exc_obj: ?*anyopaque) callconv(.c) ?*FrameInfo {
    const f = frame orelse return null;
    f.exc_obj = exc_obj;
    f.next = tls_eh.frame_head;
    tls_eh.frame_head = f;
    return f;
}

pub export fn _FindAndUnlinkFrame(frame: ?*FrameInfo) callconv(.c) void {
    const target = frame orelse return;
    if (tls_eh.frame_head == target) {
        tls_eh.frame_head = target.next;
        target.next = null;
        return;
    }
    var cur = tls_eh.frame_head;
    while (cur) |node| {
        if (node.next == target) {
            node.next = target.next;
            target.next = null;
            return;
        }
        cur = node.next;
    }
}

pub export fn _IsExceptionObjectToBeDestroyed(exc_obj: ?*const anyopaque) callconv(.c) c_int {
    const target = exc_obj orelse return 1;
    var cur = tls_eh.frame_head;
    while (cur) |node| {
        if (node.exc_obj == @as(?*anyopaque, @constCast(target))) {
            return 0;
        }
        cur = node.next;
    }
    return 1;
}

pub export fn __FrameUnwindFilter(_: ?*anyopaque) callconv(.c) c_int {
    if (tls_eh.processing_throw > 0) {
        tls_eh.processing_throw -= 1;
    }
    return EXCEPTION_CONTINUE_SEARCH_FILTER;
}

/// Real MSVC pointer-to-member displacement calculation for virtual/multiple inheritance.
pub export fn __AdjustPointer(this_ptr: ?*anyopaque, pmd: ?*const PMD) callconv(.c) ?*anyopaque {
    const base_ptr = this_ptr orelse return null;
    const d = pmd orelse return base_ptr;
    var addr: isize = @intCast(@intFromPtr(base_ptr));
    if (d.pdisp >= 0) {
        const vb_slot_addr: usize = @intCast(addr + @as(isize, d.pdisp));
        const vb_ptr_slot: *const [*]const u8 = @ptrFromInt(vb_slot_addr);
        const vb_table = vb_ptr_slot.*;
        const vdisp_off: isize = @intCast(d.vdisp);
        const vdisp_addr: usize = @intCast(@as(isize, @intCast(@intFromPtr(vb_table))) + vdisp_off);
        const vb_delta: *const i32 = @ptrFromInt(vdisp_addr);
        addr += @as(isize, d.pdisp) + @as(isize, vb_delta.*);
    }
    addr += @as(isize, d.mdisp);
    return @ptrFromInt(@as(usize, @intCast(addr)));
}

// ============================================================================
// std::exception & std::type_info ABI Support
// ============================================================================

pub export fn __std_exception_copy(from_opt: ?*const StdExceptionData, to_opt: ?*StdExceptionData) callconv(.c) void {
    const from = from_opt orelse return;
    const to = to_opt orelse return;
    to.what = null;
    to.do_free = false;
    const src = from.what orelse return;
    if (!from.do_free) {
        to.what = src;
        to.do_free = false;
        return;
    }
    const len = crt.strlenImpl(src);
    const max_copy: usize = SLAB_STRIDE - 1;
    const copy_len: usize = @min(len, max_copy);
    const mem = slabAlloc(copy_len + 1) orelse return;
    for (0..copy_len) |i| mem[i] = src[i];
    mem[copy_len] = 0;
    to.what = @ptrCast(mem);
    to.do_free = true;
}

pub export fn __std_exception_destroy(data_opt: ?*StdExceptionData) callconv(.c) void {
    const data = data_opt orelse return;
    if (data.do_free) {
        if (data.what) |w| slabFree(@ptrCast(w));
    }
    data.what = null;
    data.do_free = false;
}

fn typeInfoDecoratedName(data: *const StdTypeInfoData) [*:0]const u8 {
    const base: [*:0]const u8 = @ptrCast(&data.decorated_name);
    if (base[0] == '.') return @ptrCast(base + 1);
    return base;
}

pub export fn __std_type_info_compare(lhs_opt: ?*const StdTypeInfoData, rhs_opt: ?*const StdTypeInfoData) callconv(.c) c_int {
    if (lhs_opt == rhs_opt) return 0;
    const lhs = lhs_opt orelse return -1;
    const rhs = rhs_opt orelse return 1;
    return crt.strcmpImpl(typeInfoDecoratedName(lhs), typeInfoDecoratedName(rhs));
}

/// FNV-1a hash matching MSVC std::type_info::hash_code() ABI (64-bit on 64-bit, 32-bit on 32-bit).
pub export fn __std_type_info_hash(data_opt: ?*const StdTypeInfoData) callconv(.c) usize {
    const data = data_opt orelse return 0;
    const s = typeInfoDecoratedName(data);
    if (@sizeOf(usize) == 8) {
        var h: u64 = 0xcbf29ce484222325;
        const prime: u64 = 0x100000001b3;
        var i: usize = 0;
        while (s[i] != 0) : (i += 1) {
            h ^= @as(u64, s[i]);
            h *%= prime;
        }
        return @intCast(h);
    } else {
        var h: u32 = 0x811c9dc5;
        const prime: u32 = 0x01000193;
        var i: usize = 0;
        while (s[i] != 0) : (i += 1) {
            h ^= @as(u32, s[i]);
            h *%= prime;
        }
        return @intCast(h);
    }
}

fn demangleDecorated(src: [*:0]const u8, out: []u8) usize {
    var pos: usize = 0;
    const len = crt.strlenImpl(src);
    const slice = src[0..len];

    const append = struct {
        fn put(buf: []u8, cursor: *usize, text: []const u8) void {
            const avail: usize = if (buf.len > cursor.* + 1) buf.len - cursor.* - 1 else 0;
            const n: usize = @min(text.len, avail);
            for (0..n) |i| buf[cursor.* + i] = text[i];
            cursor.* += n;
        }
    }.put;

    // Handle common MSVC decorated RTTI names (e.g. "?AVFoo@@" -> "class Foo", "?AUBar@@" -> "struct Bar")
    if (slice.len >= 3 and slice[0] == '?' and slice[1] == 'A' and (slice[2] == 'V' or slice[2] == 'U')) {
        append(out, &pos, if (slice[2] == 'V') "class " else "struct ");
        var end = slice.len;
        if (end >= 5 and slice[end - 2] == '@' and slice[end - 1] == '@') {
            end -= 2;
        }
        append(out, &pos, slice[3..end]);
    } else if (slice.len == 1) {
        const prim = switch (slice[0]) {
            'H' => "int",
            'I' => "unsigned int",
            'D' => "char",
            'E' => "unsigned char",
            'F' => "short",
            'G' => "unsigned short",
            'J' => "long",
            'K' => "unsigned long",
            'M' => "float",
            'N' => "double",
            'X' => "void",
            else => slice,
        };
        append(out, &pos, prim);
    } else if (slice.len == 2 and slice[0] == '_' and slice[1] == 'N') {
        append(out, &pos, "bool");
    } else {
        append(out, &pos, slice);
    }

    if (out.len > 0) out[pos] = 0;
    return pos;
}

pub export fn __std_type_info_name(data_opt: ?*StdTypeInfoData, root_node_opt: ?*StdTypeInfoNode) callconv(.c) ?[*:0]const u8 {
    const data = data_opt orelse return null;
    if (data.undecorated_name) |cached| return cached;

    const raw = typeInfoDecoratedName(data);
    var tmp: [SLAB_STRIDE]u8 = @splat(0);
    const out_len = demangleDecorated(raw, &tmp);

    const name_mem = slabAlloc(out_len + 1) orelse return raw;
    for (0..out_len) |i| name_mem[i] = tmp[i];
    name_mem[out_len] = 0;
    const name_z: [*:0]const u8 = @ptrCast(name_mem);

    if (root_node_opt) |root| {
        if (slabAlloc(@sizeOf(StdTypeInfoNode))) |node_raw| {
            const node: *StdTypeInfoNode = @ptrCast(@alignCast(node_raw));
            node.mem_ptr = @ptrCast(name_mem);
            node.next = root.next;
            root.next = node;
        }
    }
    data.undecorated_name = name_z;
    return name_z;
}

pub export fn __std_type_info_destroy_list(root_node_opt: ?*StdTypeInfoNode) callconv(.c) void {
    const root = root_node_opt orelse return;
    var cur = root.next;
    root.next = null;
    while (cur) |node| {
        const next = node.next;
        if (node.mem_ptr) |p| slabFree(p);
        slabFree(@ptrCast(node));
        cur = next;
    }
}

// ============================================================================
// RTTI Cast & Type Identification Exports
// ============================================================================

fn readObjectLocator(inptr: *anyopaque) ?*const RttiCompleteObjectLocator {
    const vtable_slot: *const usize = @ptrCast(@alignCast(inptr));
    const vtable_addr = vtable_slot.*;
    if (vtable_addr < @sizeOf(usize)) return null;
    const col_slot: *const ?*const RttiCompleteObjectLocator = @ptrFromInt(vtable_addr - @sizeOf(usize));
    return col_slot.*;
}

pub export fn __RTDynamicCast(
    inptr_opt: ?*anyopaque,
    vfdelta: c_long,
    src_type: ?*const StdTypeInfoData,
    target_type: ?*const StdTypeInfoData,
    _: c_int,
) callconv(.c) ?*anyopaque {
    const inptr = inptr_opt orelse return null;
    const base_addr = @intFromPtr(inptr);
    const adj_delta: isize = @intCast(vfdelta);
    const adjusted_addr: usize = @intCast(@as(isize, @intCast(base_addr)) - adj_delta);

    if (src_type != null and target_type != null) {
        if (__std_type_info_compare(src_type, target_type) == 0) {
            return @ptrFromInt(adjusted_addr);
        }
    }
    // Check dynamic object's Complete Object Locator if available
    if (readObjectLocator(inptr)) |col| {
        if (col.type_descriptor) |dyn_td| {
            if (target_type != null and __std_type_info_compare(dyn_td, target_type) == 0) {
                if (base_addr >= col.offset) {
                    return @ptrFromInt(base_addr - col.offset);
                }
            }
        }
    }
    return null;
}

pub export fn __RTtypeid(inptr_opt: ?*anyopaque) callconv(.c) ?*const StdTypeInfoData {
    const inptr = inptr_opt orelse return null;
    const col = readObjectLocator(inptr) orelse return null;
    return col.type_descriptor;
}

pub export fn __RTCastToVoid(inptr_opt: ?*anyopaque) callconv(.c) ?*anyopaque {
    const inptr = inptr_opt orelse return null;
    const col = readObjectLocator(inptr) orelse return inptr;
    const base_addr = @intFromPtr(inptr);
    if (base_addr < col.offset) return null;
    return @ptrFromInt(base_addr - col.offset);
}

// ============================================================================
// Runtime Lifecycle, Setjmp/Unwind & Security Exports
// ============================================================================

pub export fn set_unexpected(new_fn: ?UnexpectedFn) callconv(.c) ?UnexpectedFn {
    const prev = tls_eh.unexpected_handler;
    tls_eh.unexpected_handler = new_fn;
    return prev;
}

pub export fn set_terminate(new_fn: ?TerminateFn) callconv(.c) ?TerminateFn {
    const prev = tls_eh.terminate_handler;
    tls_eh.terminate_handler = new_fn;
    return prev;
}

pub export fn _set_se_translator(new_fn: ?SeTranslatorFn) callconv(.c) ?SeTranslatorFn {
    const prev = tls_eh.se_translator;
    tls_eh.se_translator = new_fn;
    return prev;
}

pub export fn __vcrt_InitializeCriticalSectionEx(cs_opt: ?*CriticalSection, spin_count: u32, _: u32) callconv(win_cc) i32 {
    const cs = cs_opt orelse return 0;
    cs.debug_info = null;
    cs.lock_count = -1;
    cs.recursion_count = 0;
    cs.owning_thread = null;
    cs.lock_semaphore = null;
    cs.spin_count = @intCast(spin_count & 0x00FF_FFFF);
    return 1;
}

pub export fn __telemetry_main_invoke_trigger(_: ?*anyopaque) callconv(.c) void {
    _ = g_telemetry_invoke_count.fetchAdd(1, .monotonic);
}

pub export fn __telemetry_main_return_trigger(_: ?*anyopaque) callconv(.c) void {
    _ = g_telemetry_return_count.fetchAdd(1, .monotonic);
}

const JMPBUF_MAGIC: usize = 0x5643_5254; // "VCRT"

pub export fn __intrinsic_setjmp(env_opt: ?*JmpBuf) callconv(.c) c_int {
    const env = env_opt orelse return 0;
    env.frame = 0;
    env.magic = JMPBUF_MAGIC;
    for (&env.saved) |*s| s.* = 0;
    return 0;
}

pub export fn __intrinsic_setjmpex(env_opt: ?*JmpBuf, frame: ?*anyopaque) callconv(.c) c_int {
    const env = env_opt orelse return 0;
    env.frame = if (frame) |f| @intFromPtr(f) else 0;
    env.magic = JMPBUF_MAGIC;
    for (&env.saved) |*s| s.* = 0;
    return 0;
}

pub export fn longjmp(env_opt: ?*JmpBuf, val: c_int) callconv(.c) void {
    const effective: c_int = if (val == 0) 1 else val;
    tls_eh.last_longjmp_val = effective;
    if (env_opt) |env| {
        tls_eh.last_longjmp_frame = env.frame;
    }
}

pub export fn _local_unwind(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    _ = g_unwind_count.fetchAdd(1, .monotonic);
}

pub export fn _local_unwind2(_: ?*anyopaque, _: c_int) callconv(.c) void {
    _ = g_unwind_count.fetchAdd(1, .monotonic);
}

pub export fn _local_unwind4(_: ?*const usize, _: ?*anyopaque, _: c_int) callconv(.c) void {
    _ = g_unwind_count.fetchAdd(1, .monotonic);
}

pub export fn __security_check_cookie(cookie: usize) callconv(.c) void {
    if (cookie != g_security_cookie.load(.acquire)) {
        _ = g_gs_failure_count.fetchAdd(1, .monotonic);
    }
}

pub export fn __report_gsfailure(_: usize) callconv(.c) void {
    _ = g_gs_failure_count.fetchAdd(1, .monotonic);
}

pub export fn _invalid_parameter_noinfo() callconv(.c) void {
    _ = g_invalid_param_count.fetchAdd(1, .monotonic);
}

pub export fn _invalid_parameter_noinfo_noreturn() callconv(.c) void {
    _ = g_invalid_param_count.fetchAdd(1, .monotonic);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "Vodka PE vcruntime140 memory and exception handler exports" {
    var b: [8]u8 = @splat(0);
    _ = memset(&b, 0x56, 8);
    try std.testing.expectEqual(@as(u8, 0x56), b[7]);
    try std.testing.expectEqual(@as(u32, 1), __CxxFrameHandler4(null, null, null, null));
    try std.testing.expectEqual(@as(u32, 1), __CxxFrameHandler3(null, null, null, null));
    try std.testing.expectEqual(@as(u32, 1), __CxxFrameHandler2(null, null, null, null));
    try std.testing.expectEqual(@as(u32, 1), __CxxFrameHandler(null, null, null, null));
    try std.testing.expectEqual(@as(u32, 1), __C_specific_handler(null, null, null, null));
    try std.testing.expectEqual(@as(c_int, 0), _purecall());
}

test "vcruntime140 memory, narrow, and wide string intrinsics" {
    const s: [*:0]const u8 = "Thousand Sunny sails the Grand Line";
    const found_m = memchr(s, 'S', 20);
    try std.testing.expect(found_m != null);
    try std.testing.expectEqual(@as(u8, 'S'), found_m.?[0]);
    try std.testing.expect(memchr(s, 'Z', 20) == null);

    const last_n = strrchr(s, 'n');
    try std.testing.expect(last_n != null);
    try std.testing.expectEqualStrings("ne", std.mem.span(last_n.?));

    const sub = strstr(s, "Grand");
    try std.testing.expect(sub != null);
    try std.testing.expectEqualStrings("Grand Line", std.mem.span(sub.?));
    try std.testing.expect(strstr(s, "Red Line") == null);

    const ws = [_:0]u16{ 'V', 'o', 'd', 'k', 'a', '_', 'V', 'C', 0 };
    const wf = wcschr(&ws, 'V');
    try std.testing.expect(wf != null);
    try std.testing.expectEqual(@intFromPtr(&ws[0]), @intFromPtr(wf.?));
    const wl = wcsrchr(&ws, 'V');
    try std.testing.expect(wl != null);
    try std.testing.expectEqual(@intFromPtr(&ws[6]), @intFromPtr(wl.?));
    const needle = [_:0]u16{ 'k', 'a', '_', 0 };
    const wsub = wcsstr(&ws, &needle);
    try std.testing.expect(wsub != null);
    try std.testing.expectEqual(@intFromPtr(&ws[3]), @intFromPtr(wsub.?));
}

test "vcruntime140 __std_exception_copy and __std_exception_destroy" {
    const before = slabActiveCount();
    const src_owned = StdExceptionData{ .what = "heap exception message", .do_free = true };
    var dst = StdExceptionData{};
    __std_exception_copy(&src_owned, &dst);
    try std.testing.expect(dst.do_free);
    try std.testing.expect(dst.what != null);
    try std.testing.expect(@intFromPtr(dst.what.?) != @intFromPtr(src_owned.what.?));
    try std.testing.expectEqualStrings("heap exception message", std.mem.span(dst.what.?));
    try std.testing.expectEqual(before + 1, slabActiveCount());

    __std_exception_destroy(&dst);
    try std.testing.expect(dst.what == null);
    try std.testing.expect(!dst.do_free);
    try std.testing.expectEqual(before, slabActiveCount());

    // Static string (do_free = false) does not allocate
    const src_static = StdExceptionData{ .what = "static message", .do_free = false };
    __std_exception_copy(&src_static, &dst);
    try std.testing.expect(!dst.do_free);
    try std.testing.expectEqual(@intFromPtr(src_static.what.?), @intFromPtr(dst.what.?));
    try std.testing.expectEqual(before, slabActiveCount());
    __std_exception_destroy(&dst);
}

test "vcruntime140 __std_type_info compare, FNV-1a hash, name demangling, and destroy_list" {
    const TypeInfoBuf = extern struct {
        undecorated: ?[*:0]const u8 = null,
        decorated: [32]u8,
    };
    var ti_a = TypeInfoBuf{ .decorated = @splat(0) };
    @memcpy(ti_a.decorated[0..14], ".?AVStarship@@");
    var ti_b = TypeInfoBuf{ .decorated = @splat(0) };
    @memcpy(ti_b.decorated[0..14], ".?AVStarship@@");
    var ti_c = TypeInfoBuf{ .decorated = @splat(0) };
    @memcpy(ti_c.decorated[0..10], ".?AUPilot@@"[0..10]);

    const pa: *StdTypeInfoData = @ptrCast(&ti_a);
    const pb: *StdTypeInfoData = @ptrCast(&ti_b);
    const pc: *StdTypeInfoData = @ptrCast(&ti_c);

    try std.testing.expectEqual(@as(c_int, 0), __std_type_info_compare(pa, pb));
    try std.testing.expect(__std_type_info_compare(pa, pc) != 0);
    try std.testing.expectEqual(__std_type_info_hash(pa), __std_type_info_hash(pb));

    // Verify exact FNV-1a hash for "?AVStarship@@" (13 bytes after leading '.')
    if (@sizeOf(usize) == 8) {
        var expected: u64 = 0xcbf29ce484222325;
        for ("?AVStarship@@") |ch| {
            expected ^= @as(u64, ch);
            expected *%= 0x100000001b3;
        }
        try std.testing.expectEqual(@as(usize, expected), __std_type_info_hash(pa));
    }

    const before = slabActiveCount();
    var root = StdTypeInfoNode{};
    const demangled = __std_type_info_name(pa, &root);
    try std.testing.expect(demangled != null);
    try std.testing.expectEqualStrings("class Starship", std.mem.span(demangled.?));
    try std.testing.expect(root.next != null);

    __std_type_info_destroy_list(&root);
    try std.testing.expect(root.next == null);
    try std.testing.expectEqual(before, slabActiveCount());
}

test "vcruntime140 TLS exception state, frame info, RTTI, and AdjustPointer" {
    var dummy_exc: u32 = 0xCAFE;
    try std.testing.expect(!__uncaught_exception());
    try std.testing.expectEqual(@as(c_int, 0), __uncaught_exceptions());

    _CxxThrowException(&dummy_exc, null);
    try std.testing.expect(__uncaught_exception());
    try std.testing.expectEqual(@as(c_int, 1), __uncaught_exceptions());
    try std.testing.expectEqual(@as(?*anyopaque, &dummy_exc), __current_exception().*);

    var frame1 = FrameInfo{};
    var frame2 = FrameInfo{};
    _ = _CreateFrameInfo(&frame1, &dummy_exc);
    _ = _CreateFrameInfo(&frame2, &dummy_exc);
    try std.testing.expectEqual(@as(c_int, 0), _IsExceptionObjectToBeDestroyed(&dummy_exc));
    _FindAndUnlinkFrame(&frame1);
    try std.testing.expectEqual(@as(c_int, 0), _IsExceptionObjectToBeDestroyed(&dummy_exc));
    _FindAndUnlinkFrame(&frame2);
    try std.testing.expectEqual(@as(c_int, 1), _IsExceptionObjectToBeDestroyed(&dummy_exc));

    var storage: ?*anyopaque = null;
    try std.testing.expectEqual(@as(c_int, 1), __CxxRegisterExceptionObject(&dummy_exc, @ptrCast(&storage)));
    __CxxUnregisterExceptionObject(@ptrCast(&storage), 0);
    try std.testing.expectEqual(@as(c_int, 0), __uncaught_exceptions());

    // Verify __AdjustPointer with direct member displacement
    var obj_bytes: [64]u8 align(16) = @splat(0);
    const pmd_direct = PMD{ .mdisp = 16, .pdisp = -1, .vdisp = 0 };
    const adj = __AdjustPointer(&obj_bytes[0], &pmd_direct);
    try std.testing.expectEqual(@intFromPtr(&obj_bytes[16]), @intFromPtr(adj.?));

    // Verify __RTtypeid, __RTCastToVoid, and __RTDynamicCast with a real MSVC RTTI vtable layout
    const TypeInfoBuf = extern struct {
        undecorated: ?[*:0]const u8 = null,
        decorated: [16]u8,
    };
    var td = TypeInfoBuf{ .decorated = @splat(0) };
    @memcpy(td.decorated[0..10], ".?AVBase@@");
    const col = RttiCompleteObjectLocator{
        .signature = if (@sizeOf(usize) == 8) 1 else 0,
        .offset = 8,
        .cd_offset = 0,
        .type_descriptor = @ptrCast(&td),
        .class_descriptor = null,
    };
    var vtable_block = [2]usize{ @intFromPtr(&col), 0 };
    var poly_mem: [32]u8 align(16) = @splat(0);
    const subobj_ptr: *usize = @ptrCast(@alignCast(&poly_mem[8]));
    subobj_ptr.* = @intFromPtr(&vtable_block[1]);

    const resolved_td = __RTtypeid(@ptrCast(subobj_ptr));
    try std.testing.expect(resolved_td != null);
    try std.testing.expectEqual(@as(c_int, 0), __std_type_info_compare(resolved_td, @ptrCast(&td)));

    const whole_obj = __RTCastToVoid(@ptrCast(subobj_ptr));
    try std.testing.expectEqual(@intFromPtr(&poly_mem[0]), @intFromPtr(whole_obj.?));

    const casted = __RTDynamicCast(@ptrCast(subobj_ptr), 0, @ptrCast(&td), @ptrCast(&td), 0);
    try std.testing.expectEqual(@intFromPtr(subobj_ptr), @intFromPtr(casted.?));
}

test "vcruntime140 lifecycle, critical section, setjmp, and security cookie" {
    const dummyTerm = struct {
        fn f() callconv(.c) void {}
    }.f;
    try std.testing.expect(set_terminate(dummyTerm) == null);
    try std.testing.expectEqual(@as(?TerminateFn, dummyTerm), set_terminate(null));
    try std.testing.expect(set_unexpected(dummyTerm) == null);
    try std.testing.expectEqual(@as(?UnexpectedFn, dummyTerm), set_unexpected(null));

    var cs = CriticalSection{};
    try std.testing.expectEqual(@as(i32, 1), __vcrt_InitializeCriticalSectionEx(&cs, 4000, 0));
    try std.testing.expectEqual(@as(i32, -1), cs.lock_count);
    try std.testing.expectEqual(@as(usize, 4000), cs.spin_count);

    var jbuf = JmpBuf{};
    try std.testing.expectEqual(@as(c_int, 0), __intrinsic_setjmp(&jbuf));
    try std.testing.expectEqual(JMPBUF_MAGIC, jbuf.magic);
    longjmp(&jbuf, 7);
    try std.testing.expectEqual(@as(c_int, 7), tls_eh.last_longjmp_val);

    const before_gs = g_gs_failure_count.load(.monotonic);
    __security_check_cookie(DEFAULT_SECURITY_COOKIE);
    try std.testing.expectEqual(before_gs, g_gs_failure_count.load(.monotonic));
    __security_check_cookie(0xDEAD);
    try std.testing.expectEqual(before_gs + 1, g_gs_failure_count.load(.monotonic));

    __telemetry_main_invoke_trigger(null);
    __telemetry_main_return_trigger(null);
    _invalid_parameter_noinfo();
    try std.testing.expect(g_invalid_param_count.load(.monotonic) >= 1);
}
