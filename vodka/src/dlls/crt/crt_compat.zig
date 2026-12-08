// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka shared from-scratch CRT compatibility core for versioned Windows CRT DLLs
// (crtdll, msvcrt20, msvcrtd, msvcr70, msvcr71, msvcr80, msvcr90, msvcr100,
// msvcr110, msvcr120). Self-contained, freestanding (link_libc = false), and
// portable across x86_64-windows-gnu, x86-windows-gnu, aarch64-windows-gnu,
// and host `zig test`.

const std = @import("std");
const builtin = @import("builtin");

pub const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

pub fn dllTrue() DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

// ============================================================================
// CRT Version Tags & Standard Error Constants
// ============================================================================

pub const CrtVersion = struct {
    pub const MSVCRT20: u32 = 20;
    pub const CRTDLL: u32 = 40;
    pub const MSVCRTD: u32 = 60;
    pub const MSVCR70: u32 = 70;
    pub const MSVCR71: u32 = 71;
    pub const MSVCR80: u32 = 80;
    pub const MSVCR90: u32 = 90;
    pub const MSVCR100: u32 = 100;
    pub const MSVCR110: u32 = 110;
    pub const MSVCR120: u32 = 120;
};

pub const EINVAL: c_int = 22;
pub const ERANGE: c_int = 34;
pub const ENOMEM: c_int = 12;
pub const STRUNCATE: c_int = 80;

pub const DivT = extern struct {
    quot: c_int,
    rem: c_int,
};

pub const LDivT = extern struct {
    quot: c_long,
    rem: c_long,
};

pub const CmpFn = *const fn (*const anyopaque, *const anyopaque) callconv(.c) c_int;
pub const InitFn = *const fn () callconv(.c) void;
pub const InitEFn = *const fn () callconv(.c) c_int;
pub const OnExitFn = *const fn () callconv(.c) c_int;

// ============================================================================
// Thread-Safe Coalescing Slab/Block Heap (2 MiB BSS, zero syscalls)
// ============================================================================

const HEAP_BYTES: usize = 2 * 1024 * 1024;
const BLOCK_ALIGN: usize = 16;
const BLOCK_MAGIC: u32 = 0x5644_4B31; // "VDK1"
const BLOCK_FREED: u32 = 0x5644_4630; // "VDF0"

const BlockHeader = extern struct {
    magic: u32,
    in_use: u32,
    block_size: usize, // Total size of block including header (multiple of 16)
    req_size: usize, // Requested payload size (for _msize)
    debug_req_id: u32,
    debug_line: u32,
    _pad: [if (@sizeOf(usize) == 8) 0 else 8]u8 = @splat(0),
};

comptime {
    if (@sizeOf(BlockHeader) % BLOCK_ALIGN != 0) {
        @compileError("BlockHeader must be 16-byte aligned");
    }
}

var g_heap_lock: std.atomic.Value(u32) = .init(0);
var g_heap_inited: u32 = 0;
var g_heap_mem: [HEAP_BYTES]u8 align(BLOCK_ALIGN) = @splat(0);
var g_heap_alloc_count: u32 = 0;
var g_heap_alloc_bytes: usize = 0;
var g_heap_next_req_id: u32 = 1;

fn lockHeap() void {
    while (g_heap_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}

fn unlockHeap() void {
    g_heap_lock.store(0, .release);
}

fn ensureHeapInitLocked() void {
    if (g_heap_inited != 0) return;
    const first: *BlockHeader = @ptrCast(@alignCast(&g_heap_mem[0]));
    first.* = .{
        .magic = BLOCK_FREED,
        .in_use = 0,
        .block_size = HEAP_BYTES,
        .req_size = 0,
        .debug_req_id = 0,
        .debug_line = 0,
    };
    g_heap_inited = 1;
}

fn alignUp(n: usize, a: usize) usize {
    return (n + (a - 1)) & ~(a - 1);
}

fn heapBase() usize {
    return @intFromPtr(&g_heap_mem[0]);
}

fn heapEnd() usize {
    return heapBase() + HEAP_BYTES;
}

fn headerFromPayload(ptr: *const anyopaque) ?*BlockHeader {
    const addr = @intFromPtr(ptr);
    const base = heapBase();
    const end = heapEnd();
    if (addr < base + @sizeOf(BlockHeader) or addr >= end) return null;
    if ((addr - base) % BLOCK_ALIGN != 0) return null;
    const hdr: *BlockHeader = @ptrFromInt(addr - @sizeOf(BlockHeader));
    if (hdr.magic != BLOCK_MAGIC or hdr.in_use == 0) return null;
    if (hdr.block_size < @sizeOf(BlockHeader) or @intFromPtr(hdr) + hdr.block_size > end) return null;
    return hdr;
}

fn coalesceLocked() void {
    var cursor: usize = heapBase();
    const end = heapEnd();
    while (cursor < end) {
        const cur: *BlockHeader = @ptrFromInt(cursor);
        if (cur.block_size < @sizeOf(BlockHeader) or cursor + cur.block_size > end) break;
        const next_addr = cursor + cur.block_size;
        if (cur.in_use == 0 and next_addr < end) {
            const nxt: *BlockHeader = @ptrFromInt(next_addr);
            if (nxt.in_use == 0 and nxt.block_size >= @sizeOf(BlockHeader) and next_addr + nxt.block_size <= end) {
                cur.block_size += nxt.block_size;
                continue;
            }
        }
        cursor = next_addr;
    }
}

pub fn mallocDbgImpl(size_in: usize, line: u32) ?*anyopaque {
    const req: usize = if (size_in == 0) 1 else size_in;
    const payload_aligned = alignUp(req, BLOCK_ALIGN);
    const needed = @sizeOf(BlockHeader) + payload_aligned;
    if (needed > HEAP_BYTES or payload_aligned < req) {
        errnoPtrImpl().* = ENOMEM;
        return null;
    }

    lockHeap();
    defer unlockHeap();
    ensureHeapInitLocked();

    var cursor: usize = heapBase();
    const end = heapEnd();
    while (cursor < end) {
        const hdr: *BlockHeader = @ptrFromInt(cursor);
        if (hdr.block_size < @sizeOf(BlockHeader) or cursor + hdr.block_size > end) break;
        if (hdr.in_use == 0 and hdr.block_size >= needed) {
            const rem = hdr.block_size - needed;
            if (rem >= @sizeOf(BlockHeader) + BLOCK_ALIGN) {
                const split: *BlockHeader = @ptrFromInt(cursor + needed);
                split.* = .{
                    .magic = BLOCK_FREED,
                    .in_use = 0,
                    .block_size = rem,
                    .req_size = 0,
                    .debug_req_id = 0,
                    .debug_line = 0,
                };
                hdr.block_size = needed;
            }
            hdr.magic = BLOCK_MAGIC;
            hdr.in_use = 1;
            hdr.req_size = size_in;
            hdr.debug_req_id = g_heap_next_req_id;
            hdr.debug_line = line;
            g_heap_next_req_id +%= 1;
            g_heap_alloc_count += 1;
            g_heap_alloc_bytes += hdr.req_size;
            return @ptrFromInt(cursor + @sizeOf(BlockHeader));
        }
        cursor += hdr.block_size;
    }
    errnoPtrImpl().* = ENOMEM;
    return null;
}

pub fn mallocImpl(size: usize) ?*anyopaque {
    return mallocDbgImpl(size, 0);
}

pub fn callocImpl(count: usize, size: usize) ?*anyopaque {
    const total = std.math.mul(usize, count, size) catch {
        errnoPtrImpl().* = ENOMEM;
        return null;
    };
    const ptr = mallocImpl(total) orelse return null;
    const bytes: [*]u8 = @ptrCast(ptr);
    for (0..total) |i| bytes[i] = 0;
    return ptr;
}

pub fn freeImpl(ptr_opt: ?*anyopaque) void {
    const ptr = ptr_opt orelse return;
    lockHeap();
    defer unlockHeap();
    if (g_heap_inited == 0) return;
    const hdr = headerFromPayload(ptr) orelse return;
    if (g_heap_alloc_count > 0) g_heap_alloc_count -= 1;
    if (g_heap_alloc_bytes >= hdr.req_size) {
        g_heap_alloc_bytes -= hdr.req_size;
    } else {
        g_heap_alloc_bytes = 0;
    }
    hdr.magic = BLOCK_FREED;
    hdr.in_use = 0;
    hdr.req_size = 0;
    coalesceLocked();
}

pub fn msizeImpl(ptr_opt: ?*const anyopaque) usize {
    const ptr = ptr_opt orelse return 0;
    lockHeap();
    defer unlockHeap();
    if (g_heap_inited == 0) return 0;
    const hdr = headerFromPayload(ptr) orelse return 0;
    return hdr.req_size;
}

pub fn reallocImpl(ptr_opt: ?*anyopaque, new_size: usize) ?*anyopaque {
    const ptr = ptr_opt orelse return mallocImpl(new_size);
    if (new_size == 0) {
        freeImpl(ptr);
        return null;
    }
    const old_size = msizeImpl(ptr);
    if (old_size == 0) {
        // Check if valid 0-byte allocation; allocate fresh regardless
        const fresh = mallocImpl(new_size) orelse return null;
        freeImpl(ptr);
        return fresh;
    }
    const fresh = mallocImpl(new_size) orelse return null;
    const copy_n: usize = @min(old_size, new_size);
    _ = memcpyImpl(@ptrCast(fresh), @ptrCast(ptr), copy_n);
    freeImpl(ptr);
    return fresh;
}

pub fn recallocImpl(ptr_opt: ?*anyopaque, count: usize, size: usize) ?*anyopaque {
    const total = std.math.mul(usize, count, size) catch {
        errnoPtrImpl().* = ENOMEM;
        return null;
    };
    const old_size = if (ptr_opt) |p| msizeImpl(p) else 0;
    const res = reallocImpl(ptr_opt, total) orelse return null;
    if (total > old_size) {
        const bytes: [*]u8 = @ptrCast(res);
        for (old_size..total) |i| bytes[i] = 0;
    }
    return res;
}

pub fn alignedMallocImpl(size: usize, alignment_in: usize) ?*anyopaque {
    const alignment: usize = if (alignment_in < @sizeOf(usize)) @sizeOf(usize) else alignment_in;
    if ((alignment & (alignment - 1)) != 0) {
        errnoPtrImpl().* = EINVAL;
        return null;
    }
    const extra = alignment + @sizeOf(usize);
    const total = std.math.add(usize, size, extra) catch {
        errnoPtrImpl().* = ENOMEM;
        return null;
    };
    const raw = mallocImpl(total) orelse return null;
    const raw_addr = @intFromPtr(raw);
    const aligned_addr = alignUp(raw_addr + @sizeOf(usize), alignment);
    const backptr: *usize = @ptrFromInt(aligned_addr - @sizeOf(usize));
    backptr.* = raw_addr;
    return @ptrFromInt(aligned_addr);
}

pub fn alignedFreeImpl(ptr_opt: ?*anyopaque) void {
    const ptr = ptr_opt orelse return;
    const addr = @intFromPtr(ptr);
    if (addr < @sizeOf(usize)) return;
    const backptr: *const usize = @ptrFromInt(addr - @sizeOf(usize));
    const raw_addr = backptr.*;
    if (raw_addr < heapBase() or raw_addr >= heapEnd()) return;
    freeImpl(@ptrFromInt(raw_addr));
}

pub fn isValidHeapPointerImpl(ptr_opt: ?*const anyopaque) c_int {
    const ptr = ptr_opt orelse return 0;
    lockHeap();
    defer unlockHeap();
    if (g_heap_inited == 0) return 0;
    return if (headerFromPayload(ptr) != null) 1 else 0;
}

pub fn checkHeapIntegrityImpl() c_int {
    lockHeap();
    defer unlockHeap();
    if (g_heap_inited == 0) return 1;
    var cursor: usize = heapBase();
    const end = heapEnd();
    while (cursor < end) {
        const hdr: *BlockHeader = @ptrFromInt(cursor);
        if (hdr.block_size < @sizeOf(BlockHeader) or cursor + hdr.block_size > end) return 0;
        if (hdr.in_use != 0 and hdr.magic != BLOCK_MAGIC) return 0;
        if (hdr.in_use == 0 and hdr.magic != BLOCK_FREED) return 0;
        cursor += hdr.block_size;
    }
    return if (cursor == end) 1 else 0;
}

pub fn heapActiveBlocks() u32 {
    lockHeap();
    defer unlockHeap();
    return g_heap_alloc_count;
}

pub fn heapActiveBytes() usize {
    lockHeap();
    defer unlockHeap();
    return g_heap_alloc_bytes;
}

pub fn strdupImpl(s_opt: ?[*:0]const u8) ?[*:0]u8 {
    const s = s_opt orelse return null;
    const len = strlenImpl(s);
    const mem = mallocImpl(len + 1) orelse return null;
    const dst: [*]u8 = @ptrCast(mem);
    for (0..len) |i| dst[i] = s[i];
    dst[len] = 0;
    return @ptrCast(dst);
}

pub fn wcsdupImpl(s_opt: ?[*:0]const u16) ?[*:0]u16 {
    const s = s_opt orelse return null;
    const len = wcslenImpl(s);
    const bytes = std.math.mul(usize, len + 1, @sizeOf(u16)) catch return null;
    const mem = mallocImpl(bytes) orelse return null;
    const dst: [*]u16 = @ptrCast(@alignCast(mem));
    for (0..len) |i| dst[i] = s[i];
    dst[len] = 0;
    return @ptrCast(dst);
}

// ============================================================================
// Memory, String, and Wide-String Routines
// ============================================================================

pub fn memcpyImpl(dst: [*]u8, src: [*]const u8, n: usize) [*]u8 {
    for (0..n) |i| @as(*volatile u8, &dst[i]).* = src[i];
    return dst;
}

pub fn memmoveImpl(dst: [*]u8, src: [*]const u8, n: usize) [*]u8 {
    if (@intFromPtr(dst) < @intFromPtr(src)) {
        for (0..n) |i| @as(*volatile u8, &dst[i]).* = src[i];
    } else if (@intFromPtr(dst) > @intFromPtr(src)) {
        var i: usize = n;
        while (i > 0) {
            i -= 1;
            @as(*volatile u8, &dst[i]).* = src[i];
        }
    }
    return dst;
}

pub fn memsetImpl(dst: [*]u8, ch: c_int, n: usize) [*]u8 {
    const b: u8 = @truncate(@as(u32, @bitCast(ch)));
    for (0..n) |i| @as(*volatile u8, &dst[i]).* = b;
    return dst;
}

pub fn memcmpImpl(a: [*]const u8, b: [*]const u8, n: usize) c_int {
    for (0..n) |i| {
        if (a[i] != b[i]) return @as(c_int, a[i]) - @as(c_int, b[i]);
    }
    return 0;
}

pub fn memchrImpl(ptr: [*]const u8, ch: c_int, n: usize) ?[*]const u8 {
    const target: u8 = @truncate(@as(u32, @bitCast(ch)));
    for (0..n) |i| {
        if (ptr[i] == target) return ptr + i;
    }
    return null;
}

pub fn strlenImpl(s: [*:0]const u8) usize {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {}
    return i;
}

pub fn strnlenImpl(s: [*]const u8, max_len: usize) usize {
    var i: usize = 0;
    while (i < max_len and s[i] != 0) : (i += 1) {}
    return i;
}

pub fn strcpyImpl(dst: [*]u8, src: [*:0]const u8) [*]u8 {
    var i: usize = 0;
    while (true) : (i += 1) {
        dst[i] = src[i];
        if (src[i] == 0) break;
    }
    return dst;
}

pub fn strncpyImpl(dst: [*]u8, src: [*]const u8, n: usize) [*]u8 {
    var i: usize = 0;
    while (i < n and src[i] != 0) : (i += 1) dst[i] = src[i];
    while (i < n) : (i += 1) dst[i] = 0;
    return dst;
}

pub fn strcatImpl(dst: [*:0]u8, src: [*:0]const u8) [*:0]u8 {
    const dlen = strlenImpl(dst);
    var i: usize = 0;
    while (true) : (i += 1) {
        dst[dlen + i] = src[i];
        if (src[i] == 0) break;
    }
    return dst;
}

pub fn strncatImpl(dst: [*:0]u8, src: [*]const u8, n: usize) [*:0]u8 {
    const dlen = strlenImpl(dst);
    var i: usize = 0;
    while (i < n and src[i] != 0) : (i += 1) {
        dst[dlen + i] = src[i];
    }
    dst[dlen + i] = 0;
    return dst;
}

pub fn strcmpImpl(a: [*:0]const u8, b: [*:0]const u8) c_int {
    var i: usize = 0;
    while (a[i] != 0 and a[i] == b[i]) : (i += 1) {}
    return @as(c_int, a[i]) - @as(c_int, b[i]);
}

pub fn strncmpImpl(a: [*]const u8, b: [*]const u8, n: usize) c_int {
    for (0..n) |i| {
        if (a[i] != b[i] or a[i] == 0) return @as(c_int, a[i]) - @as(c_int, b[i]);
    }
    return 0;
}

fn asciiLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

fn asciiUpper(c: u8) u8 {
    return if (c >= 'a' and c <= 'z') c - 32 else c;
}

pub fn stricmpImpl(a: [*:0]const u8, b: [*:0]const u8) c_int {
    var i: usize = 0;
    while (true) : (i += 1) {
        const ca = asciiLower(a[i]);
        const cb = asciiLower(b[i]);
        if (ca != cb or ca == 0) return @as(c_int, ca) - @as(c_int, cb);
    }
}

pub fn strnicmpImpl(a: [*]const u8, b: [*]const u8, n: usize) c_int {
    for (0..n) |i| {
        const ca = asciiLower(a[i]);
        const cb = asciiLower(b[i]);
        if (ca != cb or ca == 0) return @as(c_int, ca) - @as(c_int, cb);
    }
    return 0;
}

pub fn strlwrImpl(s: [*:0]u8) [*:0]u8 {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) s[i] = asciiLower(s[i]);
    return s;
}

pub fn struprImpl(s: [*:0]u8) [*:0]u8 {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) s[i] = asciiUpper(s[i]);
    return s;
}

pub fn strrevImpl(s: [*:0]u8) [*:0]u8 {
    const len = strlenImpl(s);
    if (len < 2) return s;
    var lo: usize = 0;
    var hi: usize = len - 1;
    while (lo < hi) {
        const tmp = s[lo];
        s[lo] = s[hi];
        s[hi] = tmp;
        lo += 1;
        hi -= 1;
    }
    return s;
}

pub fn strchrImpl(s: [*:0]const u8, ch: c_int) ?[*:0]const u8 {
    const target: u8 = @truncate(@as(u32, @bitCast(ch)));
    var i: usize = 0;
    while (true) : (i += 1) {
        if (s[i] == target) return @ptrCast(s + i);
        if (s[i] == 0) return null;
    }
}

pub fn strrchrImpl(s: [*:0]const u8, ch: c_int) ?[*:0]const u8 {
    const target: u8 = @truncate(@as(u32, @bitCast(ch)));
    var last: ?[*:0]const u8 = null;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (s[i] == target) last = @ptrCast(s + i);
        if (s[i] == 0) return last;
    }
}

pub fn strstrImpl(haystack: [*:0]const u8, needle: [*:0]const u8) ?[*:0]const u8 {
    if (needle[0] == 0) return haystack;
    var i: usize = 0;
    while (haystack[i] != 0) : (i += 1) {
        var j: usize = 0;
        while (needle[j] != 0 and haystack[i + j] == needle[j]) : (j += 1) {}
        if (needle[j] == 0) return @ptrCast(haystack + i);
    }
    return null;
}

fn charInSet(ch: u8, set: [*:0]const u8) bool {
    var i: usize = 0;
    while (set[i] != 0) : (i += 1) {
        if (set[i] == ch) return true;
    }
    return false;
}

pub fn strpbrkImpl(s: [*:0]const u8, accept: [*:0]const u8) ?[*:0]const u8 {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {
        if (charInSet(s[i], accept)) return @ptrCast(s + i);
    }
    return null;
}

pub fn strspnImpl(s: [*:0]const u8, accept: [*:0]const u8) usize {
    var i: usize = 0;
    while (s[i] != 0 and charInSet(s[i], accept)) : (i += 1) {}
    return i;
}

pub fn strcspnImpl(s: [*:0]const u8, reject: [*:0]const u8) usize {
    var i: usize = 0;
    while (s[i] != 0 and !charInSet(s[i], reject)) : (i += 1) {}
    return i;
}

// Wide strings

pub fn wcslenImpl(s: [*:0]const u16) usize {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {}
    return i;
}

pub fn wcsnlenImpl(s: [*]const u16, max_len: usize) usize {
    var i: usize = 0;
    while (i < max_len and s[i] != 0) : (i += 1) {}
    return i;
}

pub fn wcscpyImpl(dst: [*]u16, src: [*:0]const u16) [*]u16 {
    var i: usize = 0;
    while (true) : (i += 1) {
        dst[i] = src[i];
        if (src[i] == 0) break;
    }
    return dst;
}

pub fn wcsncpyImpl(dst: [*]u16, src: [*]const u16, n: usize) [*]u16 {
    var i: usize = 0;
    while (i < n and src[i] != 0) : (i += 1) dst[i] = src[i];
    while (i < n) : (i += 1) dst[i] = 0;
    return dst;
}

pub fn wcscatImpl(dst: [*:0]u16, src: [*:0]const u16) [*:0]u16 {
    const dlen = wcslenImpl(dst);
    var i: usize = 0;
    while (true) : (i += 1) {
        dst[dlen + i] = src[i];
        if (src[i] == 0) break;
    }
    return dst;
}

pub fn wcscmpImpl(a: [*:0]const u16, b: [*:0]const u16) c_int {
    var i: usize = 0;
    while (a[i] != 0 and a[i] == b[i]) : (i += 1) {}
    return @as(c_int, a[i]) - @as(c_int, b[i]);
}

pub fn wcsncmpImpl(a: [*]const u16, b: [*]const u16, n: usize) c_int {
    for (0..n) |i| {
        if (a[i] != b[i] or a[i] == 0) return @as(c_int, a[i]) - @as(c_int, b[i]);
    }
    return 0;
}

fn wideLower(c: u16) u16 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

pub fn wcsicmpImpl(a: [*:0]const u16, b: [*:0]const u16) c_int {
    var i: usize = 0;
    while (true) : (i += 1) {
        const ca = wideLower(a[i]);
        const cb = wideLower(b[i]);
        if (ca != cb or ca == 0) return @as(c_int, ca) - @as(c_int, cb);
    }
}

pub fn wcschrImpl(s: [*:0]const u16, ch: u16) ?[*:0]const u16 {
    var i: usize = 0;
    while (true) : (i += 1) {
        if (s[i] == ch) return @ptrCast(s + i);
        if (s[i] == 0) return null;
    }
}

pub fn wcsrchrImpl(s: [*:0]const u16, ch: u16) ?[*:0]const u16 {
    var last: ?[*:0]const u16 = null;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (s[i] == ch) last = @ptrCast(s + i);
        if (s[i] == 0) return last;
    }
}

pub fn wcsstrImpl(haystack: [*:0]const u16, needle: [*:0]const u16) ?[*:0]const u16 {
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
// Secure (_s) String & Memory Functions (MSVCR80+)
// ============================================================================

pub fn strcpySImpl(dst_opt: ?[*]u8, dst_size: usize, src_opt: ?[*:0]const u8) c_int {
    const dst = dst_opt orelse {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    if (dst_size == 0) {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    }
    const src = src_opt orelse {
        dst[0] = 0;
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    const slen = strlenImpl(src);
    if (slen + 1 > dst_size) {
        dst[0] = 0;
        errnoPtrImpl().* = ERANGE;
        return ERANGE;
    }
    for (0..slen) |i| dst[i] = src[i];
    dst[slen] = 0;
    return 0;
}

pub fn strncpySImpl(dst_opt: ?[*]u8, dst_size: usize, src_opt: ?[*]const u8, count: usize) c_int {
    const dst = dst_opt orelse {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    if (dst_size == 0) {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    }
    const src = src_opt orelse {
        dst[0] = 0;
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    const truncate_mode = (count == std.math.maxInt(usize));
    const max_copy: usize = if (truncate_mode) dst_size - 1 else count;
    const slen = strnlenImpl(src, max_copy);
    if (slen >= dst_size) {
        if (truncate_mode) {
            for (0..dst_size - 1) |i| dst[i] = src[i];
            dst[dst_size - 1] = 0;
            return STRUNCATE;
        }
        dst[0] = 0;
        errnoPtrImpl().* = ERANGE;
        return ERANGE;
    }
    for (0..slen) |i| dst[i] = src[i];
    dst[slen] = 0;
    return 0;
}

pub fn strcatSImpl(dst_opt: ?[*]u8, dst_size: usize, src_opt: ?[*:0]const u8) c_int {
    const dst = dst_opt orelse {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    if (dst_size == 0) {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    }
    const src = src_opt orelse {
        dst[0] = 0;
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    const dlen = strnlenImpl(dst, dst_size);
    if (dlen == dst_size) {
        dst[0] = 0;
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    }
    const slen = strlenImpl(src);
    if (dlen + slen + 1 > dst_size) {
        dst[0] = 0;
        errnoPtrImpl().* = ERANGE;
        return ERANGE;
    }
    for (0..slen) |i| dst[dlen + i] = src[i];
    dst[dlen + slen] = 0;
    return 0;
}

pub fn memcpySImpl(dst_opt: ?[*]u8, dst_size: usize, src_opt: ?[*]const u8, count: usize) c_int {
    if (count == 0) return 0;
    const dst = dst_opt orelse {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    const src = src_opt orelse {
        for (0..dst_size) |i| dst[i] = 0;
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    if (count > dst_size) {
        for (0..dst_size) |i| dst[i] = 0;
        errnoPtrImpl().* = ERANGE;
        return ERANGE;
    }
    _ = memcpyImpl(dst, src, count);
    return 0;
}

pub fn memmoveSImpl(dst_opt: ?[*]u8, dst_size: usize, src_opt: ?[*]const u8, count: usize) c_int {
    if (count == 0) return 0;
    const dst = dst_opt orelse {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    const src = src_opt orelse {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    if (count > dst_size) {
        errnoPtrImpl().* = ERANGE;
        return ERANGE;
    }
    _ = memmoveImpl(dst, src, count);
    return 0;
}

pub fn wcscpySImpl(dst_opt: ?[*]u16, dst_size: usize, src_opt: ?[*:0]const u16) c_int {
    const dst = dst_opt orelse {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    if (dst_size == 0) {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    }
    const src = src_opt orelse {
        dst[0] = 0;
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    const slen = wcslenImpl(src);
    if (slen + 1 > dst_size) {
        dst[0] = 0;
        errnoPtrImpl().* = ERANGE;
        return ERANGE;
    }
    for (0..slen) |i| dst[i] = src[i];
    dst[slen] = 0;
    return 0;
}

pub fn wcsncpySImpl(dst_opt: ?[*]u16, dst_size: usize, src_opt: ?[*]const u16, count: usize) c_int {
    const dst = dst_opt orelse {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    if (dst_size == 0) {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    }
    const src = src_opt orelse {
        dst[0] = 0;
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    const truncate_mode = (count == std.math.maxInt(usize));
    const max_copy: usize = if (truncate_mode) dst_size - 1 else count;
    const slen = wcsnlenImpl(src, max_copy);
    if (slen >= dst_size) {
        if (truncate_mode) {
            for (0..dst_size - 1) |i| dst[i] = src[i];
            dst[dst_size - 1] = 0;
            return STRUNCATE;
        }
        dst[0] = 0;
        errnoPtrImpl().* = ERANGE;
        return ERANGE;
    }
    for (0..slen) |i| dst[i] = src[i];
    dst[slen] = 0;
    return 0;
}

pub fn wcscatSImpl(dst_opt: ?[*]u16, dst_size: usize, src_opt: ?[*:0]const u16) c_int {
    const dst = dst_opt orelse {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    if (dst_size == 0) {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    }
    const src = src_opt orelse {
        dst[0] = 0;
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    const dlen = wcsnlenImpl(dst, dst_size);
    if (dlen == dst_size) {
        dst[0] = 0;
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    }
    const slen = wcslenImpl(src);
    if (dlen + slen + 1 > dst_size) {
        dst[0] = 0;
        errnoPtrImpl().* = ERANGE;
        return ERANGE;
    }
    for (0..slen) |i| dst[dlen + i] = src[i];
    dst[dlen + slen] = 0;
    return 0;
}

pub fn strerrorSImpl(buf_opt: ?[*]u8, buf_size: usize, errnum: c_int) c_int {
    const buf = buf_opt orelse {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    };
    if (buf_size == 0) {
        errnoPtrImpl().* = EINVAL;
        return EINVAL;
    }
    const msg: []const u8 = switch (errnum) {
        0 => "No error",
        12 => "Not enough space",
        22 => "Invalid argument",
        34 => "Result too large",
        else => "Unknown error",
    };
    const copy_n: usize = @min(msg.len, buf_size - 1);
    for (0..copy_n) |i| buf[i] = msg[i];
    buf[copy_n] = 0;
    return 0;
}

// ============================================================================
// Numeric Parsing, Conversion, Sorting, Formatting & PRNG
// ============================================================================

fn isSpaceByte(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 0x0B or c == 0x0C;
}

fn digitVal(c: u8) ?u32 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'z') return 10 + (c - 'a');
    if (c >= 'A' and c <= 'Z') return 10 + (c - 'A');
    return null;
}

pub fn strtollImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base_in: c_int) i64 {
    var i: usize = 0;
    while (isSpaceByte(s[i])) : (i += 1) {}
    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }
    const base: u32 = if (base_in == 0) blk: {
        if (s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) {
            i += 2;
            break :blk 16;
        }
        if (s[i] == '0') break :blk 8;
        break :blk 10;
    } else @intCast(base_in);

    if (base == 16 and s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) i += 2;
    if (base < 2 or base > 36) {
        if (endptr) |ep| ep.* = s;
        errnoPtrImpl().* = EINVAL;
        return 0;
    }

    var acc: u64 = 0;
    var overflow = false;
    const start_digits = i;
    while (s[i] != 0) : (i += 1) {
        const dv = digitVal(s[i]) orelse break;
        if (dv >= base) break;
        const mul_res = @mulWithOverflow(acc, @as(u64, base));
        const add_res = @addWithOverflow(mul_res[0], @as(u64, dv));
        if (mul_res[1] != 0 or add_res[1] != 0) overflow = true;
        acc = add_res[0];
    }
    if (endptr) |ep| ep.* = if (i == start_digits) s else @ptrCast(s + i);
    const limit_neg: u64 = @as(u64, 1) << 63;
    if (neg) {
        if (overflow or acc >= limit_neg) {
            if (overflow or acc > limit_neg) errnoPtrImpl().* = ERANGE;
            return std.math.minInt(i64);
        }
        return -@as(i64, @intCast(acc));
    }
    if (overflow or acc >= limit_neg) {
        errnoPtrImpl().* = ERANGE;
        return std.math.maxInt(i64);
    }
    return @intCast(acc);
}

pub fn strtoullImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base_in: c_int) u64 {
    var i: usize = 0;
    while (isSpaceByte(s[i])) : (i += 1) {}
    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }
    const base: u32 = if (base_in == 0) blk: {
        if (s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) {
            i += 2;
            break :blk 16;
        }
        if (s[i] == '0') break :blk 8;
        break :blk 10;
    } else @intCast(base_in);

    if (base == 16 and s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) i += 2;
    if (base < 2 or base > 36) {
        if (endptr) |ep| ep.* = s;
        errnoPtrImpl().* = EINVAL;
        return 0;
    }

    var acc: u64 = 0;
    var overflow = false;
    const start_digits = i;
    while (s[i] != 0) : (i += 1) {
        const dv = digitVal(s[i]) orelse break;
        if (dv >= base) break;
        const mul_res = @mulWithOverflow(acc, @as(u64, base));
        const add_res = @addWithOverflow(mul_res[0], @as(u64, dv));
        if (mul_res[1] != 0 or add_res[1] != 0) overflow = true;
        acc = add_res[0];
    }
    if (endptr) |ep| ep.* = if (i == start_digits) s else @ptrCast(s + i);
    if (overflow) {
        errnoPtrImpl().* = ERANGE;
        return std.math.maxInt(u64);
    }
    return if (neg) 0 -% acc else acc;
}

pub fn strtolImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) c_long {
    const v = strtollImpl(s, endptr, base);
    const min_l: i64 = std.math.minInt(c_long);
    const max_l: i64 = std.math.maxInt(c_long);
    if (v < min_l) {
        errnoPtrImpl().* = ERANGE;
        return std.math.minInt(c_long);
    }
    if (v > max_l) {
        errnoPtrImpl().* = ERANGE;
        return std.math.maxInt(c_long);
    }
    return @intCast(v);
}

pub fn strtoulImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) c_ulong {
    const v = strtoullImpl(s, endptr, base);
    const max_u: u64 = std.math.maxInt(c_ulong);
    if (v > max_u) {
        errnoPtrImpl().* = ERANGE;
        return std.math.maxInt(c_ulong);
    }
    return @intCast(v);
}

pub fn atoiImpl(s: [*:0]const u8) c_int {
    const v = strtollImpl(s, null, 10);
    const clamped = @max(@as(i64, std.math.minInt(c_int)), @min(@as(i64, std.math.maxInt(c_int)), v));
    return @intCast(clamped);
}

pub fn atolImpl(s: [*:0]const u8) c_long {
    return strtolImpl(s, null, 10);
}

pub fn atollImpl(s: [*:0]const u8) i64 {
    return strtollImpl(s, null, 10);
}

pub fn strtodImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8) f64 {
    var i: usize = 0;
    while (isSpaceByte(s[i])) : (i += 1) {}
    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }

    var val: f64 = 0.0;
    var any = false;
    while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
        val = val * 10.0 + @as(f64, @floatFromInt(s[i] - '0'));
        any = true;
    }
    if (s[i] == '.') {
        i += 1;
        var scale: f64 = 0.1;
        while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
            val += @as(f64, @floatFromInt(s[i] - '0')) * scale;
            scale *= 0.1;
            any = true;
        }
    }
    if (any and (s[i] == 'e' or s[i] == 'E')) {
        i += 1;
        var eneg = false;
        if (s[i] == '-') {
            eneg = true;
            i += 1;
        } else if (s[i] == '+') {
            i += 1;
        }
        var exp: i32 = 0;
        while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
            if (exp < 1000) exp = exp * 10 + @as(i32, s[i] - '0');
        }
        if (eneg) exp = -exp;
        val *= pow10(exp);
    }
    if (endptr) |ep| ep.* = if (!any) s else @ptrCast(s + i);
    return if (neg) -val else val;
}

fn pow10(exp_in: i32) f64 {
    if (exp_in == 0) return 1.0;
    var e: i32 = if (exp_in < 0) -exp_in else exp_in;
    var base: f64 = 10.0;
    var res: f64 = 1.0;
    while (e > 0) : (e >>= 1) {
        if ((e & 1) != 0) res *= base;
        base *= base;
    }
    return if (exp_in < 0) 1.0 / res else res;
}

pub fn atofImpl(s: [*:0]const u8) f64 {
    return strtodImpl(s, null);
}

pub fn itoaImpl(val: c_int, dst: [*]u8, radix_in: c_int) [*]u8 {
    return ltoaImpl(@intCast(val), dst, radix_in);
}

pub fn ltoaImpl(val: c_long, dst: [*]u8, radix_in: c_int) [*]u8 {
    const radix: u64 = if (radix_in < 2 or radix_in > 36) 10 else @intCast(radix_in);
    var pos: usize = 0;
    var mag: u64 = undefined;
    if (val < 0 and radix == 10) {
        dst[pos] = '-';
        pos += 1;
        mag = @intCast(-@as(i128, val));
    } else {
        mag = @as(u64, @as(c_ulong, @bitCast(val)));
    }
    var tmp: [65]u8 = undefined;
    const digits = formatUintBuf(&tmp, mag, radix, false);
    for (digits) |c| {
        dst[pos] = c;
        pos += 1;
    }
    dst[pos] = 0;
    return dst;
}

pub fn ultoaImpl(val: c_ulong, dst: [*]u8, radix_in: c_int) [*]u8 {
    const radix: u64 = if (radix_in < 2 or radix_in > 36) 10 else @intCast(radix_in);
    var tmp: [65]u8 = undefined;
    const digits = formatUintBuf(&tmp, @intCast(val), radix, false);
    for (digits, 0..) |c, i| dst[i] = c;
    dst[digits.len] = 0;
    return dst;
}

fn formatUintBuf(buf: *[65]u8, val: u64, base: u64, upper: bool) []const u8 {
    const alphabet = if (upper) "0123456789ABCDEF" else "0123456789abcdef";
    if (val == 0) {
        buf[64] = '0';
        return buf[64..65];
    }
    var v = val;
    var pos: usize = 65;
    while (v > 0 and pos > 0) : (v /= base) {
        pos -= 1;
        buf[pos] = alphabet[@intCast(v % base)];
    }
    return buf[pos..65];
}

pub fn absImpl(x: c_int) c_int {
    return if (x < 0) 0 -% x else x;
}

pub fn labsImpl(x: c_long) c_long {
    return if (x < 0) 0 -% x else x;
}

pub fn divImpl(numer: c_int, denom: c_int) DivT {
    return .{ .quot = @divTrunc(numer, denom), .rem = @rem(numer, denom) };
}

pub fn ldivImpl(numer: c_long, denom: c_long) LDivT {
    return .{ .quot = @divTrunc(numer, denom), .rem = @rem(numer, denom) };
}

// Guaranteed O(n log n) in-place heapsort (zero recursion / stack overflow risk)
fn swapBytes(a: [*]u8, b: [*]u8, size: usize) void {
    for (0..size) |i| {
        const tmp = a[i];
        a[i] = b[i];
        b[i] = tmp;
    }
}

fn siftDown(base_ptr: [*]u8, root_in: usize, end: usize, size: usize, cmp: CmpFn) void {
    var root = root_in;
    while (root * 2 + 1 < end) {
        const left = root * 2 + 1;
        var swap_idx = root;
        if (cmp(base_ptr + swap_idx * size, base_ptr + left * size) < 0) swap_idx = left;
        if (left + 1 < end and cmp(base_ptr + swap_idx * size, base_ptr + (left + 1) * size) < 0) swap_idx = left + 1;
        if (swap_idx == root) return;
        swapBytes(base_ptr + root * size, base_ptr + swap_idx * size, size);
        root = swap_idx;
    }
}

pub fn qsortImpl(base_opt: ?*anyopaque, count: usize, size: usize, cmp_opt: ?CmpFn) void {
    if (count < 2 or size == 0) return;
    const base_ptr: [*]u8 = @ptrCast(base_opt orelse return);
    const cmp = cmp_opt orelse return;
    var start: usize = count / 2;
    while (start > 0) {
        start -= 1;
        siftDown(base_ptr, start, count, size, cmp);
    }
    var end: usize = count;
    while (end > 1) {
        end -= 1;
        swapBytes(base_ptr, base_ptr + end * size, size);
        siftDown(base_ptr, 0, end, size, cmp);
    }
}

pub fn bsearchImpl(key_opt: ?*const anyopaque, base_opt: ?*const anyopaque, count: usize, size: usize, cmp_opt: ?CmpFn) ?*const anyopaque {
    if (count == 0 or size == 0) return null;
    const key = key_opt orelse return null;
    const base_ptr: [*]const u8 = @ptrCast(base_opt orelse return null);
    const cmp = cmp_opt orelse return null;
    var lo: usize = 0;
    var hi: usize = count;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const elem: *const anyopaque = @ptrCast(base_ptr + mid * size);
        const c = cmp(key, elem);
        if (c == 0) return elem;
        if (c < 0) hi = mid else lo = mid + 1;
    }
    return null;
}

pub const FmtArg = union(enum) {
    int: i64,
    uint: u64,
    str: []const u8,
    char: u8,
    ptr: usize,
};

/// From-scratch printf-style formatter (%d/%i/%u/%x/%X/%s/%c/%p/%% with width & zero-padding).
pub fn snprintf_simple(dst: []u8, fmt: []const u8, args: []const FmtArg) usize {
    var out_pos: usize = 0;
    var arg_idx: usize = 0;

    const emit = struct {
        fn put(buf: []u8, pos: *usize, c: u8) void {
            if (buf.len > 0 and pos.* + 1 < buf.len) buf[pos.*] = c;
            pos.* += 1;
        }
    }.put;

    var i: usize = 0;
    while (i < fmt.len) {
        if (fmt[i] != '%') {
            emit(dst, &out_pos, fmt[i]);
            i += 1;
            continue;
        }
        i += 1;
        if (i >= fmt.len) break;
        if (fmt[i] == '%') {
            emit(dst, &out_pos, '%');
            i += 1;
            continue;
        }

        var pad_char: u8 = ' ';
        if (fmt[i] == '0') {
            pad_char = '0';
            i += 1;
        }
        var width: usize = 0;
        while (i < fmt.len and fmt[i] >= '0' and fmt[i] <= '9') : (i += 1) {
            width = width * 10 + (fmt[i] - '0');
        }
        while (i < fmt.len and (fmt[i] == 'l' or fmt[i] == 'z' or fmt[i] == 'h')) : (i += 1) {}
        if (i >= fmt.len) break;

        const spec = fmt[i];
        i += 1;
        const arg: FmtArg = if (arg_idx < args.len) blk: {
            const a = args[arg_idx];
            arg_idx += 1;
            break :blk a;
        } else .{ .uint = 0 };

        switch (spec) {
            's' => {
                const s = switch (arg) {
                    .str => |v| v,
                    else => "(null)",
                };
                if (width > s.len) {
                    for (0..width - s.len) |_| emit(dst, &out_pos, ' ');
                }
                for (s) |c| emit(dst, &out_pos, c);
            },
            'c' => {
                const ch = switch (arg) {
                    .char => |v| v,
                    .int => |v| @as(u8, @truncate(@as(u64, @bitCast(v)))),
                    else => '?',
                };
                emit(dst, &out_pos, ch);
            },
            'd', 'i' => {
                const v = switch (arg) {
                    .int => |n| n,
                    .uint => |n| @as(i64, @bitCast(n)),
                    else => 0,
                };
                var num_buf: [65]u8 = undefined;
                const neg = v < 0;
                const mag: u64 = if (neg) @intCast(-@as(i128, v)) else @intCast(v);
                const digits = formatUintBuf(&num_buf, mag, 10, false);
                const total = digits.len + @as(usize, if (neg) 1 else 0);
                if (neg and pad_char == '0') emit(dst, &out_pos, '-');
                if (width > total) {
                    for (0..width - total) |_| emit(dst, &out_pos, pad_char);
                }
                if (neg and pad_char != '0') emit(dst, &out_pos, '-');
                for (digits) |c| emit(dst, &out_pos, c);
            },
            'u', 'x', 'X', 'p' => {
                const v: u64 = switch (arg) {
                    .uint => |n| n,
                    .int => |n| @bitCast(n),
                    .ptr => |p| @intCast(p),
                    else => 0,
                };
                const base: u64 = if (spec == 'u') 10 else 16;
                var num_buf: [65]u8 = undefined;
                const digits = formatUintBuf(&num_buf, v, base, spec == 'X');
                if (spec == 'p') {
                    emit(dst, &out_pos, '0');
                    emit(dst, &out_pos, 'x');
                }
                if (width > digits.len) {
                    for (0..width - digits.len) |_| emit(dst, &out_pos, pad_char);
                }
                for (digits) |c| emit(dst, &out_pos, c);
            },
            else => emit(dst, &out_pos, spec),
        }
    }
    if (dst.len > 0) {
        const term_idx: usize = @min(out_pos, dst.len - 1);
        dst[term_idx] = 0;
    }
    return out_pos;
}

// MSVC-compatible LCG PRNG (RAND_MAX = 0x7FFF)
threadlocal var tls_rand_seed: u32 = 1;

pub fn srandImpl(seed: c_uint) void {
    tls_rand_seed = @bitCast(seed);
}

pub fn randImpl() c_int {
    tls_rand_seed = tls_rand_seed *% 214013 +% 2531011;
    return @intCast((tls_rand_seed >> 16) & 0x7FFF);
}

// ============================================================================
// Pure IEEE-754 Math Routines (100% self-contained, zero libm calls/recursion)
// ============================================================================

const PI: f64 = 3.14159265358979323846264338327950288;
const PI_2: f64 = 1.57079632679489661923132169163975144;
const PI_2_HI: f64 = 1.57079632679489655800e+00;
const PI_2_LO: f64 = 6.12323399573676603587e-17;
const INV_PI_2: f64 = 0.636619772367581343075535053490057448;
const LN2_HI: f64 = 6.93147180369123816490e-01;
const LN2_LO: f64 = 1.90821492927058770002e-10;
const LN2: f64 = 0.693147180559945309417232121458176568;
const INV_LN2: f64 = 1.44269504088896340735992468100189214;
const LOG10_E: f64 = 0.434294481903251827651128918916605082;
const SQRT3: f64 = 1.73205080756887729352744634150587237;
const SQRT1_2: f64 = 0.707106781186547524400844362104849039;

pub fn fabsImpl(x: f64) f64 {
    const bits: u64 = @bitCast(x);
    return @bitCast(bits & 0x7FFF_FFFF_FFFF_FFFF);
}

pub fn copysignImpl(x: f64, y: f64) f64 {
    const xb: u64 = @bitCast(x);
    const yb: u64 = @bitCast(y);
    return @bitCast((xb & 0x7FFF_FFFF_FFFF_FFFF) | (yb & 0x8000_0000_0000_0000));
}

pub fn copysignfImpl(x: f32, y: f32) f32 {
    const xb: u32 = @bitCast(x);
    const yb: u32 = @bitCast(y);
    return @bitCast((xb & 0x7FFF_FFFF) | (yb & 0x8000_0000));
}

pub fn isnanImpl(x: f64) c_int {
    return if (std.math.isNan(x)) 1 else 0;
}

pub fn finiteImpl(x: f64) c_int {
    return if (std.math.isFinite(x)) 1 else 0;
}

pub fn truncImpl(x: f64) f64 {
    const bits: u64 = @bitCast(x);
    const exp_raw: i32 = @as(i32, @intCast((bits >> 52) & 0x7FF)) - 1023;
    if (exp_raw < 0) return @bitCast(bits & 0x8000_0000_0000_0000);
    if (exp_raw >= 52) return x;
    const shift: u6 = @intCast(52 - exp_raw);
    const mask: u64 = ~((@as(u64, 1) << shift) - 1);
    return @bitCast(bits & mask);
}

pub fn truncfImpl(x: f32) f32 {
    const bits: u32 = @bitCast(x);
    const exp_raw: i32 = @as(i32, @intCast((bits >> 23) & 0xFF)) - 127;
    if (exp_raw < 0) return @bitCast(bits & 0x8000_0000);
    if (exp_raw >= 23) return x;
    const shift: u5 = @intCast(23 - exp_raw);
    const mask: u32 = ~((@as(u32, 1) << shift) - 1);
    return @bitCast(bits & mask);
}

pub fn floorImpl(x: f64) f64 {
    const t = truncImpl(x);
    if (x < t) return t - 1.0;
    return t;
}

pub fn ceilImpl(x: f64) f64 {
    const t = truncImpl(x);
    if (x > t) return t + 1.0;
    return t;
}

pub fn roundImpl(x: f64) f64 {
    if (!std.math.isFinite(x)) return x;
    const a = fabsImpl(x);
    const t = truncImpl(a);
    const r = if (a - t >= 0.5) t + 1.0 else t;
    return copysignImpl(r, x);
}

pub fn roundfImpl(x: f32) f32 {
    if (!std.math.isFinite(x)) return x;
    const xb: u32 = @bitCast(x);
    const a: f32 = @bitCast(xb & 0x7FFF_FFFF);
    const t = truncfImpl(a);
    const r: f32 = if (a - t >= 0.5) t + 1.0 else t;
    return copysignfImpl(r, x);
}

pub fn frexpImpl(x: f64, exp_out: ?*c_int) f64 {
    if (x == 0.0 or !std.math.isFinite(x)) {
        if (exp_out) |p| p.* = 0;
        return x;
    }
    var bits: u64 = @bitCast(x);
    var exp_biased: i32 = @intCast((bits >> 52) & 0x7FF);
    var exp_adj: i32 = 0;
    if (exp_biased == 0) {
        // Subnormal: scale up by 2^54
        const scaled = x * 18014398509481984.0;
        bits = @bitCast(scaled);
        exp_biased = @intCast((bits >> 52) & 0x7FF);
        exp_adj = -54;
    }
    if (exp_out) |p| p.* = @intCast(exp_biased - 1022 + exp_adj);
    bits = (bits & 0x800F_FFFF_FFFF_FFFF) | (@as(u64, 1022) << 52);
    return @bitCast(bits);
}

pub fn ldexpImpl(x_in: f64, exp_in: c_int) f64 {
    if (x_in == 0.0 or !std.math.isFinite(x_in) or exp_in == 0) return x_in;
    var x = x_in;
    var e: i32 = @intCast(exp_in);
    while (e > 1023) {
        x *= @as(f64, @bitCast(@as(u64, 2046) << 52)); // 2^1023
        e -= 1023;
        if (std.math.isInf(x)) return x;
    }
    while (e < -1022) {
        x *= @as(f64, @bitCast(@as(u64, 1) << 52)); // 2^-1022
        e += 1022;
        if (x == 0.0) return x;
    }
    const scale_bits: u64 = @as(u64, @intCast(e + 1023)) << 52;
    return x * @as(f64, @bitCast(scale_bits));
}

pub fn modfImpl(x: f64, ipart_out: ?*f64) f64 {
    if (std.math.isNan(x)) {
        if (ipart_out) |p| p.* = x;
        return x;
    }
    const ipart = truncImpl(x);
    if (ipart_out) |p| p.* = ipart;
    if (std.math.isInf(x)) return copysignImpl(0.0, x);
    return x - ipart;
}

pub fn fmodImpl(x: f64, y: f64) f64 {
    if (y == 0.0 or !std.math.isFinite(x) or std.math.isNan(y)) return std.math.nan(f64);
    if (std.math.isInf(y)) return x;
    const ax = fabsImpl(x);
    const ay = fabsImpl(y);
    if (ax < ay) return x;
    if (ax == ay) return copysignImpl(0.0, x);

    const ux: u64 = @bitCast(ax);
    const uy: u64 = @bitCast(ay);
    var ex: i32 = @intCast((ux >> 52) & 0x7FF);
    var ey: i32 = @intCast((uy >> 52) & 0x7FF);
    var mx: u64 = ux & 0x000F_FFFF_FFFF_FFFF;
    var my: u64 = uy & 0x000F_FFFF_FFFF_FFFF;

    if (ex == 0) {
        ex = 1;
        while ((mx & (@as(u64, 1) << 52)) == 0) {
            mx <<= 1;
            ex -= 1;
        }
    } else {
        mx |= @as(u64, 1) << 52;
    }
    if (ey == 0) {
        ey = 1;
        while ((my & (@as(u64, 1) << 52)) == 0) {
            my <<= 1;
            ey -= 1;
        }
    } else {
        my |= @as(u64, 1) << 52;
    }

    var diff: i32 = ex - ey;
    while (diff > 0) : (diff -= 1) {
        if (mx >= my) mx -= my;
        mx <<= 1;
    }
    if (mx >= my) mx -= my;
    if (mx == 0) return copysignImpl(0.0, x);

    var res_exp = ey;
    while ((mx & (@as(u64, 1) << 52)) == 0) {
        mx <<= 1;
        res_exp -= 1;
    }
    var out_bits: u64 = 0;
    if (res_exp <= 0) {
        const rshift: u6 = @intCast(@min(63, 1 - res_exp));
        out_bits = mx >> rshift;
    } else {
        out_bits = (@as(u64, @intCast(res_exp)) << 52) | (mx & 0x000F_FFFF_FFFF_FFFF);
    }
    const sign: u64 = @as(u64, @bitCast(x)) & 0x8000_0000_0000_0000;
    return @bitCast(out_bits | sign);
}

pub fn sqrtImpl(x: f64) f64 {
    if (std.math.isNan(x) or x < 0.0) return std.math.nan(f64);
    if (x == 0.0 or std.math.isInf(x)) return x;
    var e: c_int = 0;
    var m = frexpImpl(x, &e);
    if ((e & 1) != 0) {
        m *= 2.0;
        e -= 1;
    }
    var g: f64 = 0.41731 + 0.59016 * m;
    g = 0.5 * (g + m / g);
    g = 0.5 * (g + m / g);
    g = 0.5 * (g + m / g);
    g = 0.5 * (g + m / g);
    g = 0.5 * (g + m / g);
    g = 0.5 * (g + m / g);
    return ldexpImpl(g, @divExact(e, 2));
}

pub fn cbrtImpl(x: f64) f64 {
    if (x == 0.0 or !std.math.isFinite(x)) return x;
    const a = fabsImpl(x);
    var e: c_int = 0;
    var m = frexpImpl(a, &e);
    while (@mod(e, 3) != 0) {
        m *= 0.5;
        e += 1;
    }
    var g: f64 = 0.5 + 0.5 * m;
    for (0..8) |_| {
        g = (2.0 * g + m / (g * g)) / 3.0;
    }
    return copysignImpl(ldexpImpl(g, @divExact(e, 3)), x);
}

pub fn cbrtfImpl(x: f32) f32 {
    return @floatCast(cbrtImpl(@floatCast(x)));
}

pub fn hypotImpl(x: f64, y: f64) f64 {
    if (std.math.isInf(x) or std.math.isInf(y)) return std.math.inf(f64);
    if (std.math.isNan(x) or std.math.isNan(y)) return std.math.nan(f64);
    const ax = fabsImpl(x);
    const ay = fabsImpl(y);
    const hi = if (ax >= ay) ax else ay;
    const lo = if (ax >= ay) ay else ax;
    if (hi == 0.0) return 0.0;
    const r = lo / hi;
    return hi * sqrtImpl(1.0 + r * r);
}

pub fn hypotfImpl(x: f32, y: f32) f32 {
    return @floatCast(hypotImpl(@floatCast(x), @floatCast(y)));
}

pub fn expImpl(x: f64) f64 {
    if (std.math.isNan(x)) return x;
    if (x > 709.782712893384) return std.math.inf(f64);
    if (x < -745.1332191019412) return 0.0;
    const kf = roundImpl(x * INV_LN2);
    const k: c_int = @intFromFloat(kf);
    const r = (x - kf * LN2_HI) - kf * LN2_LO;
    // Degree-13 Horner Taylor polynomial on |r| <= 0.3466 (error < 1e-17)
    var p: f64 = 1.0 / 6227020800.0; // 1/13!
    p = p * r + 1.0 / 479001600.0;
    p = p * r + 1.0 / 39916800.0;
    p = p * r + 1.0 / 3628800.0;
    p = p * r + 1.0 / 362880.0;
    p = p * r + 1.0 / 40320.0;
    p = p * r + 1.0 / 5040.0;
    p = p * r + 1.0 / 720.0;
    p = p * r + 1.0 / 120.0;
    p = p * r + 1.0 / 24.0;
    p = p * r + 1.0 / 6.0;
    p = p * r + 0.5;
    p = p * r + 1.0;
    p = p * r + 1.0;
    return ldexpImpl(p, k);
}

pub fn logImpl(x: f64) f64 {
    if (std.math.isNan(x) or x < 0.0) return std.math.nan(f64);
    if (x == 0.0) return -std.math.inf(f64);
    if (std.math.isInf(x)) return std.math.inf(f64);
    var e: c_int = 0;
    var m = frexpImpl(x, &e);
    if (m < SQRT1_2) {
        m *= 2.0;
        e -= 1;
    }
    const u = (m - 1.0) / (m + 1.0);
    const usq = u * u;
    var p: f64 = 1.0 / 23.0;
    p = p * usq + 1.0 / 21.0;
    p = p * usq + 1.0 / 19.0;
    p = p * usq + 1.0 / 17.0;
    p = p * usq + 1.0 / 15.0;
    p = p * usq + 1.0 / 13.0;
    p = p * usq + 1.0 / 11.0;
    p = p * usq + 1.0 / 9.0;
    p = p * usq + 1.0 / 7.0;
    p = p * usq + 1.0 / 5.0;
    p = p * usq + 1.0 / 3.0;
    p = p * usq + 1.0;
    return 2.0 * u * p + @as(f64, @floatFromInt(e)) * LN2;
}

pub fn log10Impl(x: f64) f64 {
    return logImpl(x) * LOG10_E;
}

pub fn powImpl(x: f64, y: f64) f64 {
    if (y == 0.0) return 1.0;
    if (x == 1.0) return 1.0;
    if (std.math.isNan(x) or std.math.isNan(y)) return std.math.nan(f64);
    const y_is_int = (y == truncImpl(y)) and std.math.isFinite(y);
    if (y_is_int and fabsImpl(y) <= 1024.0) {
        const yi: i32 = @intFromFloat(y);
        var exp_abs: u32 = @intCast(if (yi < 0) -yi else yi);
        var base = x;
        var acc: f64 = 1.0;
        while (exp_abs > 0) : (exp_abs >>= 1) {
            if ((exp_abs & 1) != 0) acc *= base;
            base *= base;
        }
        return if (yi < 0) 1.0 / acc else acc;
    }
    if (x < 0.0) {
        if (!y_is_int) return std.math.nan(f64);
        const odd = (fmodImpl(fabsImpl(y), 2.0) == 1.0);
        const mag = expImpl(y * logImpl(-x));
        return if (odd) -mag else mag;
    }
    if (x == 0.0) {
        return if (y > 0.0) 0.0 else std.math.inf(f64);
    }
    return expImpl(y * logImpl(x));
}

fn sinPoly(r: f64) f64 {
    const r2 = r * r;
    var p: f64 = -1.0 / 121645100408832000.0; // -1/19!
    p = p * r2 + 1.0 / 355687428096000.0; // +1/17!
    p = p * r2 - 1.0 / 1307674368000.0; // -1/15!
    p = p * r2 + 1.0 / 6227020800.0; // +1/13!
    p = p * r2 - 1.0 / 39916800.0; // -1/11!
    p = p * r2 + 1.0 / 362880.0; // +1/9!
    p = p * r2 - 1.0 / 5040.0; // -1/7!
    p = p * r2 + 1.0 / 120.0; // +1/5!
    p = p * r2 - 1.0 / 6.0; // -1/3!
    return r + r * r2 * p;
}

fn cosPoly(r: f64) f64 {
    const r2 = r * r;
    var p: f64 = -1.0 / 6402373705728000.0; // -1/18!
    p = p * r2 + 1.0 / 20922789888000.0; // +1/16!
    p = p * r2 - 1.0 / 87178291200.0; // -1/14!
    p = p * r2 + 1.0 / 479001600.0; // +1/12!
    p = p * r2 - 1.0 / 3628800.0; // -1/10!
    p = p * r2 + 1.0 / 40320.0; // +1/8!
    p = p * r2 - 1.0 / 720.0; // -1/6!
    p = p * r2 + 1.0 / 24.0; // +1/4!
    p = p * r2 - 0.5; // -1/2!
    return 1.0 + r2 * p;
}

fn reduceTrig(x: f64) struct { r: f64, quad: u2 } {
    const qf = roundImpl(x * INV_PI_2);
    const r = (x - qf * PI_2_HI) - qf * PI_2_LO;
    const q_mod = fmodImpl(qf, 4.0);
    var qi: i32 = @intFromFloat(q_mod);
    if (qi < 0) qi += 4;
    return .{ .r = r, .quad = @intCast(qi & 3) };
}

pub fn sinImpl(x: f64) f64 {
    if (!std.math.isFinite(x)) return std.math.nan(f64);
    const red = reduceTrig(x);
    return switch (red.quad) {
        0 => sinPoly(red.r),
        1 => cosPoly(red.r),
        2 => -sinPoly(red.r),
        3 => -cosPoly(red.r),
    };
}

pub fn cosImpl(x: f64) f64 {
    if (!std.math.isFinite(x)) return std.math.nan(f64);
    const red = reduceTrig(x);
    return switch (red.quad) {
        0 => cosPoly(red.r),
        1 => -sinPoly(red.r),
        2 => -cosPoly(red.r),
        3 => sinPoly(red.r),
    };
}

pub fn tanImpl(x: f64) f64 {
    if (!std.math.isFinite(x)) return std.math.nan(f64);
    return sinImpl(x) / cosImpl(x);
}

pub fn atanImpl(x: f64) f64 {
    if (std.math.isNan(x)) return x;
    if (std.math.isInf(x)) return copysignImpl(PI_2, x);
    var ax = fabsImpl(x);
    var invert = false;
    var shifted = false;
    if (ax > 1.0) {
        ax = 1.0 / ax;
        invert = true;
    }
    if (ax > 0.2679491924311227) {
        ax = (ax * SQRT3 - 1.0) / (ax + SQRT3);
        shifted = true;
    }
    const a2 = ax * ax;
    var p: f64 = 1.0 / 25.0;
    p = -p * a2 + 1.0 / 23.0;
    p = -p * a2 + 1.0 / 21.0;
    p = -p * a2 + 1.0 / 19.0;
    p = -p * a2 + 1.0 / 17.0;
    p = -p * a2 + 1.0 / 15.0;
    p = -p * a2 + 1.0 / 13.0;
    p = -p * a2 + 1.0 / 11.0;
    p = -p * a2 + 1.0 / 9.0;
    p = -p * a2 + 1.0 / 7.0;
    p = -p * a2 + 1.0 / 5.0;
    p = -p * a2 + 1.0 / 3.0;
    p = 1.0 - p * a2;
    var res = ax * p;
    if (shifted) res += PI / 6.0;
    if (invert) res = PI_2 - res;
    return copysignImpl(res, x);
}

pub fn atan2Impl(y: f64, x: f64) f64 {
    if (std.math.isNan(x) or std.math.isNan(y)) return std.math.nan(f64);
    if (x > 0.0) return atanImpl(y / x);
    if (x < 0.0) return if (y >= 0.0) atanImpl(y / x) + PI else atanImpl(y / x) - PI;
    if (y > 0.0) return PI_2;
    if (y < 0.0) return -PI_2;
    return 0.0;
}

pub fn asinImpl(x: f64) f64 {
    if (std.math.isNan(x) or fabsImpl(x) > 1.0) return std.math.nan(f64);
    return atan2Impl(x, sqrtImpl(1.0 - x * x));
}

pub fn acosImpl(x: f64) f64 {
    if (std.math.isNan(x) or fabsImpl(x) > 1.0) return std.math.nan(f64);
    return atan2Impl(sqrtImpl(1.0 - x * x), x);
}

pub fn sinhImpl(x: f64) f64 {
    if (!std.math.isFinite(x)) return x;
    const a = fabsImpl(x);
    if (a < 1e-4) {
        const x2 = x * x;
        return x * (1.0 + x2 * (1.0 / 6.0 + x2 / 120.0));
    }
    return 0.5 * (expImpl(x) - expImpl(-x));
}

pub fn coshImpl(x: f64) f64 {
    if (std.math.isNan(x)) return x;
    if (std.math.isInf(x)) return std.math.inf(f64);
    return 0.5 * (expImpl(x) + expImpl(-x));
}

pub fn tanhImpl(x: f64) f64 {
    if (std.math.isNan(x)) return x;
    if (x > 20.0) return 1.0;
    if (x < -20.0) return -1.0;
    if (fabsImpl(x) < 1e-4) {
        const x2 = x * x;
        return x * (1.0 - x2 * (1.0 / 3.0 - 2.0 * x2 / 15.0));
    }
    const e2 = expImpl(2.0 * x);
    return (e2 - 1.0) / (e2 + 1.0);
}

pub fn fmaxImpl(x: f64, y: f64) f64 {
    if (std.math.isNan(x)) return y;
    if (std.math.isNan(y)) return x;
    return if (x >= y) x else y;
}
pub fn fmaxfImpl(x: f32, y: f32) f32 {
    if (std.math.isNan(x)) return y;
    if (std.math.isNan(y)) return x;
    return if (x >= y) x else y;
}
pub fn fminImpl(x: f64, y: f64) f64 {
    if (std.math.isNan(x)) return y;
    if (std.math.isNan(y)) return x;
    return if (x <= y) x else y;
}
pub fn fminfImpl(x: f32, y: f32) f32 {
    if (std.math.isNan(x)) return y;
    if (std.math.isNan(y)) return x;
    return if (x <= y) x else y;
}

// ============================================================================
// ctype Character Classification & Case Conversion
// ============================================================================

pub fn isalphaImpl(c: c_int) c_int {
    return if ((c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z')) 1 else 0;
}
pub fn isdigitImpl(c: c_int) c_int {
    return if (c >= '0' and c <= '9') 1 else 0;
}
pub fn isalnumImpl(c: c_int) c_int {
    return if (isalphaImpl(c) != 0 or isdigitImpl(c) != 0) 1 else 0;
}
pub fn isspaceImpl(c: c_int) c_int {
    return if (c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 0x0B or c == 0x0C) 1 else 0;
}
pub fn isupperImpl(c: c_int) c_int {
    return if (c >= 'A' and c <= 'Z') 1 else 0;
}
pub fn islowerImpl(c: c_int) c_int {
    return if (c >= 'a' and c <= 'z') 1 else 0;
}
pub fn isxdigitImpl(c: c_int) c_int {
    return if ((c >= '0' and c <= '9') or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F')) 1 else 0;
}
pub fn isprintImpl(c: c_int) c_int {
    return if (c >= 0x20 and c <= 0x7E) 1 else 0;
}
pub fn tolowerImpl(c: c_int) c_int {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}
pub fn toupperImpl(c: c_int) c_int {
    return if (c >= 'a' and c <= 'z') c - 32 else c;
}

// ============================================================================
// Errno, Lifecycle, Security, EH, and C++ Operator Helpers
// ============================================================================

threadlocal var tls_errno: c_int = 0;
threadlocal var tls_doserrno: u32 = 0;

pub fn errnoPtrImpl() *c_int {
    return &tls_errno;
}
pub fn doserrnoPtrImpl() *u32 {
    return &tls_doserrno;
}
pub fn getErrnoImpl(out_opt: ?*c_int) c_int {
    const out = out_opt orelse {
        tls_errno = EINVAL;
        return EINVAL;
    };
    out.* = tls_errno;
    return 0;
}
pub fn setErrnoImpl(val: c_int) c_int {
    tls_errno = val;
    return 0;
}
pub fn getDoserrnoImpl(out_opt: ?*u32) c_int {
    const out = out_opt orelse {
        tls_errno = EINVAL;
        return EINVAL;
    };
    out.* = tls_doserrno;
    return 0;
}
pub fn setDoserrnoImpl(val: u32) c_int {
    tls_doserrno = val;
    return 0;
}

pub fn inittermImpl(start: [*]const ?InitFn, end: [*]const ?InitFn) void {
    var p = @intFromPtr(start);
    const e = @intFromPtr(end);
    while (p < e) : (p += @sizeOf(usize)) {
        const slot: *const ?InitFn = @ptrFromInt(p);
        if (slot.*) |f| f();
    }
}

pub fn inittermEImpl(start: [*]const ?InitEFn, end: [*]const ?InitEFn) c_int {
    var p = @intFromPtr(start);
    const e = @intFromPtr(end);
    while (p < e) : (p += @sizeOf(usize)) {
        const slot: *const ?InitEFn = @ptrFromInt(p);
        if (slot.*) |f| {
            const rc = f();
            if (rc != 0) return rc;
        }
    }
    return 0;
}

const MAX_ATEXIT: usize = 256;
var g_atexit_lock: std.atomic.Value(u32) = .init(0);
var g_atexit_count: usize = 0;
var g_atexit_fns: [MAX_ATEXIT]?InitFn = @splat(null);
var g_onexit_fns: [MAX_ATEXIT]?OnExitFn = @splat(null);
var g_onexit_is_cint: [MAX_ATEXIT]bool = @splat(false);

fn lockAtexit() void {
    while (g_atexit_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}
fn unlockAtexit() void {
    g_atexit_lock.store(0, .release);
}

pub fn atexitImpl(func_opt: ?InitFn) c_int {
    const func = func_opt orelse return -1;
    lockAtexit();
    defer unlockAtexit();
    if (g_atexit_count >= MAX_ATEXIT) return -1;
    g_atexit_fns[g_atexit_count] = func;
    g_onexit_is_cint[g_atexit_count] = false;
    g_atexit_count += 1;
    return 0;
}

pub fn onexitImpl(func_opt: ?OnExitFn) ?OnExitFn {
    const func = func_opt orelse return null;
    lockAtexit();
    defer unlockAtexit();
    if (g_atexit_count >= MAX_ATEXIT) return null;
    g_onexit_fns[g_atexit_count] = func;
    g_onexit_is_cint[g_atexit_count] = true;
    g_atexit_count += 1;
    return func;
}

pub fn runAtExitHandlers() void {
    while (true) {
        var is_cint = false;
        var vfn: ?InitFn = null;
        var ofn: ?OnExitFn = null;
        lockAtexit();
        if (g_atexit_count == 0) {
            unlockAtexit();
            break;
        }
        g_atexit_count -= 1;
        is_cint = g_onexit_is_cint[g_atexit_count];
        vfn = g_atexit_fns[g_atexit_count];
        ofn = g_onexit_fns[g_atexit_count];
        g_atexit_fns[g_atexit_count] = null;
        g_onexit_fns[g_atexit_count] = null;
        unlockAtexit();

        if (is_cint) {
            if (ofn) |f| _ = f();
        } else {
            if (vfn) |f| f();
        }
    }
}

pub const DEFAULT_SECURITY_COOKIE: usize = if (@sizeOf(usize) == 8) 0x0000_2B99_2DDFA232 else 0xBB40_E64E;
const POINTER_ENCODE_KEY: usize = if (@sizeOf(usize) == 8) 0x564F_444B_4131_3337 else 0x564F_444B;

var g_security_cookie: std.atomic.Value(usize) = .init(DEFAULT_SECURITY_COOKIE);
var g_cookie_failures: std.atomic.Value(u32) = .init(0);
var g_invalid_params: std.atomic.Value(u32) = .init(0);

pub fn securityCheckCookieImpl(cookie: usize) void {
    if (cookie != g_security_cookie.load(.acquire)) {
        _ = g_cookie_failures.fetchAdd(1, .monotonic);
    }
}

pub fn securityFailureCount() u32 {
    return g_cookie_failures.load(.monotonic);
}

pub fn invalidParameterNoInfoImpl() void {
    _ = g_invalid_params.fetchAdd(1, .monotonic);
    tls_errno = EINVAL;
}

pub fn encodePointerImpl(ptr: ?*anyopaque) ?*anyopaque {
    const p = ptr orelse return null;
    return @ptrFromInt(@intFromPtr(p) ^ POINTER_ENCODE_KEY);
}

pub fn decodePointerImpl(ptr: ?*anyopaque) ?*anyopaque {
    const p = ptr orelse return null;
    return @ptrFromInt(@intFromPtr(p) ^ POINTER_ENCODE_KEY);
}

pub fn purecallImpl() c_int {
    return 0;
}

pub fn cxxFrameHandler3Impl(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) u32 {
    return 1; // ExceptionContinueSearch
}

pub fn operatorNewImpl(size: usize) ?*anyopaque {
    return mallocImpl(if (size == 0) 1 else size);
}

pub fn operatorDeleteImpl(ptr: ?*anyopaque) void {
    freeImpl(ptr);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "crt_compat slab heap malloc, calloc, realloc, msize, strdup, wcsdup, and coalescing" {
    const p1 = mallocImpl(128) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(usize, 128), msizeImpl(p1));
    try std.testing.expectEqual(@as(c_int, 1), isValidHeapPointerImpl(p1));

    const b1: [*]u8 = @ptrCast(p1);
    for (0..128) |i| b1[i] = @truncate(i);

    const p2 = reallocImpl(p1, 256) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(usize, 256), msizeImpl(p2));
    const b2: [*]const u8 = @ptrCast(p2);
    for (0..128) |i| try std.testing.expectEqual(@as(u8, @truncate(i)), b2[i]);
    freeImpl(p2);

    const z = callocImpl(16, 4) orelse return error.OutOfMemory;
    const zb: [*]const u8 = @ptrCast(z);
    for (0..64) |i| try std.testing.expectEqual(@as(u8, 0), zb[i]);
    freeImpl(z);

    const dup = strdupImpl("Vodka CRT") orelse return error.OutOfMemory;
    try std.testing.expectEqualStrings("Vodka CRT", std.mem.span(dup));
    freeImpl(@ptrCast(dup));

    const wsrc = [_:0]u16{ 'H', 'i', '!', 0 };
    const wdup = wcsdupImpl(&wsrc) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(c_int, 0), wcscmpImpl(wdup, &wsrc));
    freeImpl(@ptrCast(wdup));

    const aligned = alignedMallocImpl(64, 64) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(aligned) % 64);
    alignedFreeImpl(aligned);

    try std.testing.expectEqual(@as(c_int, 1), checkHeapIntegrityImpl());
}

test "crt_compat strings, wide strings, safe _s APIs, and ctype" {
    var buf: [32]u8 = @splat(0);
    try std.testing.expectEqual(@as(c_int, 0), strcpySImpl(&buf, buf.len, "Hello"));
    try std.testing.expectEqual(@as(c_int, 0), strcatSImpl(&buf, buf.len, " World"));
    try std.testing.expectEqualStrings("Hello World", buf[0..11]);
    try std.testing.expectEqual(@as(c_int, ERANGE), strcpySImpl(&buf, 4, "TooLong"));

    try std.testing.expectEqual(@as(c_int, 0), stricmpImpl("VoDkA", "vodka"));
    try std.testing.expectEqual(@as(c_int, 0), strnicmpImpl("Vodka120", "VODKA71", 5));
    try std.testing.expect(strstrImpl("alpha beta gamma", "beta") != null);
    try std.testing.expectEqual(@as(usize, 3), strspnImpl("123abc", "0123456789"));

    try std.testing.expectEqual(@as(c_int, 1), isalphaImpl('Z'));
    try std.testing.expectEqual(@as(c_int, 1), isdigitImpl('7'));
    try std.testing.expectEqual(@as(c_int, 1), isspaceImpl('\t'));
    try std.testing.expectEqual(@as(c_int, 'a'), tolowerImpl('A'));
    try std.testing.expectEqual(@as(c_int, 'Z'), toupperImpl('z'));
}

test "crt_compat numeric parsing, sorting, snprintf_simple, PRNG, and IEEE-754 math" {
    try std.testing.expectEqual(@as(c_int, -42), atoiImpl("  -42"));
    try std.testing.expectEqual(@as(i64, 0xBEEF), strtollImpl("0xbeef", null, 0));
    try std.testing.expectEqual(@as(u64, 4294967295), strtoullImpl("4294967295", null, 10));
    try std.testing.expectApproxEqAbs(@as(f64, 3.14159), strtodImpl("3.14159e0", null), 1e-6);

    const cmpI32 = struct {
        fn cmp(a: *const anyopaque, b: *const anyopaque) callconv(.c) c_int {
            const va: *const i32 = @ptrCast(@alignCast(a));
            const vb: *const i32 = @ptrCast(@alignCast(b));
            return if (va.* < vb.*) -1 else if (va.* > vb.*) 1 else 0;
        }
    }.cmp;
    var arr = [_]i32{ 9, -2, 44, 0, 12, -2 };
    qsortImpl(&arr, arr.len, @sizeOf(i32), cmpI32);
    try std.testing.expectEqualSlices(i32, &.{ -2, -2, 0, 9, 12, 44 }, &arr);
    const key: i32 = 12;
    try std.testing.expect(bsearchImpl(&key, &arr, arr.len, @sizeOf(i32), cmpI32) != null);

    var out: [64]u8 = @splat(0);
    const n = snprintf_simple(&out, "%s:%04X:%d", &.{ .{ .str = "CRT" }, .{ .uint = 0x78 }, .{ .int = -9 } });
    try std.testing.expectEqualStrings("CRT:0078:-9", out[0..n]);

    srandImpl(1);
    const r1 = randImpl();
    try std.testing.expectEqual(@as(c_int, 41), r1); // Classic MSVC srand(1) first output!

    try std.testing.expectApproxEqAbs(@as(f64, 0.0), sinImpl(0.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0), cosImpl(0.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0), expImpl(0.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 2.0), log10Impl(100.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 8.0), powImpl(2.0, 3.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 5.0), hypotImpl(3.0, 4.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 3.0), cbrtImpl(27.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 1.5), fmodImpl(7.5, 3.0), 1e-12);
    var exp_out: c_int = 0;
    const mant = frexpImpl(8.0, &exp_out);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), mant, 1e-12);
    try std.testing.expectEqual(@as(c_int, 4), exp_out);
    try std.testing.expectApproxEqAbs(@as(f64, 8.0), ldexpImpl(mant, exp_out), 1e-12);
    var ipart: f64 = 0.0;
    const fpart = modfImpl(3.25, &ipart);
    try std.testing.expectApproxEqAbs(@as(f64, 3.0), ipart, 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 0.25), fpart, 1e-12);
}

test "crt_compat errno, initterm, atexit LIFO, pointer encoding, and operator new/delete" {
    try std.testing.expectEqual(@as(c_int, 0), setErrnoImpl(ERANGE));
    var e: c_int = 0;
    try std.testing.expectEqual(@as(c_int, 0), getErrnoImpl(&e));
    try std.testing.expectEqual(ERANGE, e);
    errnoPtrImpl().* = 0;

    const State = struct {
        var order: [4]u8 = @splat(0);
        var idx: usize = 0;
        fn first() callconv(.c) void {
            order[idx] = 'A';
            idx += 1;
        }
        fn second() callconv(.c) void {
            order[idx] = 'B';
            idx += 1;
        }
        fn initOk() callconv(.c) c_int {
            return 0;
        }
        fn initFail() callconv(.c) c_int {
            return 7;
        }
    };
    const inits = [_]?InitEFn{ State.initOk, State.initFail };
    try std.testing.expectEqual(@as(c_int, 7), inittermEImpl(&inits, @as([*]const ?InitEFn, &inits) + inits.len));

    try std.testing.expectEqual(@as(c_int, 0), atexitImpl(State.first));
    try std.testing.expectEqual(@as(c_int, 0), atexitImpl(State.second));
    runAtExitHandlers();
    try std.testing.expectEqualStrings("BA", State.order[0..2]);

    const obj = operatorNewImpl(32) orelse return error.OutOfMemory;
    const enc = encodePointerImpl(obj);
    try std.testing.expect(enc != obj);
    try std.testing.expectEqual(obj, decodePointerImpl(enc));
    operatorDeleteImpl(obj);
}
