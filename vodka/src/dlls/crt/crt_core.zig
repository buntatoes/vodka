// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Phase 3: Clean-room C11 / MSVCRT / UCRT runtime engine.
// Portable across x86_64-windows, i386-windows, aarch64-windows (link_libc = false)
// and host `zig test` without OS syscalls or 64-bit atomics.

const std = @import("std");
const builtin = @import("builtin");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ============================================================================
// 1. Synchronization (32-bit x86 safe: strictly 32-bit atomics)
// ============================================================================

pub const SpinLock = struct {
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    pub fn lock(self: *SpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinLock) void {
        self.state.store(0, .release);
    }
};

// ============================================================================
// 2. Errno & Doserrno
// ============================================================================

pub const EPERM: c_int = 1;
pub const ENOENT: c_int = 2;
pub const ESRCH: c_int = 3;
pub const EINTR: c_int = 4;
pub const EIO: c_int = 5;
pub const ENXIO: c_int = 6;
pub const E2BIG: c_int = 7;
pub const ENOEXEC: c_int = 8;
pub const EBADF: c_int = 9;
pub const ECHILD: c_int = 10;
pub const EAGAIN: c_int = 11;
pub const ENOMEM: c_int = 12;
pub const EACCES: c_int = 13;
pub const EFAULT: c_int = 14;
pub const EBUSY: c_int = 16;
pub const EEXIST: c_int = 17;
pub const EXDEV: c_int = 18;
pub const ENODEV: c_int = 19;
pub const ENOTDIR: c_int = 20;
pub const EISDIR: c_int = 21;
pub const EINVAL: c_int = 22;
pub const ENFILE: c_int = 23;
pub const EMFILE: c_int = 24;
pub const ENOTTY: c_int = 25;
pub const EFBIG: c_int = 27;
pub const ENOSPC: c_int = 28;
pub const ESPIPE: c_int = 29;
pub const EROFS: c_int = 30;
pub const EMLINK: c_int = 31;
pub const EPIPE: c_int = 32;
pub const EDOM: c_int = 33;
pub const ERANGE: c_int = 34;
pub const EDEADLK: c_int = 36;
pub const ENAMETOOLONG: c_int = 38;
pub const ENOLCK: c_int = 39;
pub const ENOSYS: c_int = 40;
pub const ENOTEMPTY: c_int = 41;
pub const EILSEQ: c_int = 42;
pub const STRUNCATE: c_int = 80;

var g_errno: c_int = 0;
var g_doserrno: u32 = 0;

pub fn errnoPtr() *c_int {
    return &g_errno;
}

pub fn doserrnoPtr() *u32 {
    return &g_doserrno;
}

pub fn setErrno(val: c_int) c_int {
    g_errno = val;
    return 0;
}

pub fn getErrno(out: ?*c_int) c_int {
    const p = out orelse return EINVAL;
    p.* = g_errno;
    return 0;
}

pub fn setDoserrno(val: u32) c_int {
    g_doserrno = val;
    return 0;
}

pub fn getDoserrno(out: ?*u32) c_int {
    const p = out orelse return EINVAL;
    p.* = g_doserrno;
    return 0;
}

// ============================================================================
// 3. Thread-Safe 4 MiB Coalescing 16-Byte-Aligned Slab Heap Allocator
// ============================================================================

pub const HEAP_SIZE: usize = 4 * 1024 * 1024;
const BLOCK_ALIGN: usize = 16;
const HEADER_SIZE: usize = 32;
const MAGIC_ALLOC: u32 = 0x564F444B; // "VODK"
const MAGIC_FREE: u32 = 0x46524545; // "FREE"
const ALIGNED_MAGIC: usize = 0x414C4947; // "ALIG"
const INVALID_OFF: u32 = 0xFFFF_FFFF;

const BlockHeader = extern struct {
    magic: u32,
    flags: u32, // 1 = allocated, 0 = free
    size: u32, // payload bytes (multiple of 16)
    req_size: u32, // exact requested bytes for _msize
    prev_off: u32,
    next_off: u32,
    pad0: u32,
    pad1: u32,
};

comptime {
    if (@sizeOf(BlockHeader) != HEADER_SIZE) @compileError("BlockHeader must be 32 bytes");
}

// Rock and Stone: 4 MiB coalescing slab arena carved straight from bedrock.
var g_heap_arena: [HEAP_SIZE]u8 align(16) = undefined;
var g_heap_init: bool = false;
var g_heap_lock: SpinLock = .{};

fn heapBase() usize {
    return @intFromPtr(&g_heap_arena[0]);
}

fn headerAt(off: u32) *BlockHeader {
    return @ptrCast(@alignCast(&g_heap_arena[off]));
}

fn ensureHeapInitLocked() void {
    if (g_heap_init) return;
    const h = headerAt(0);
    h.* = .{
        .magic = MAGIC_FREE,
        .flags = 0,
        .size = @intCast(HEAP_SIZE - HEADER_SIZE),
        .req_size = 0,
        .prev_off = INVALID_OFF,
        .next_off = INVALID_OFF,
        .pad0 = 0,
        .pad1 = 0,
    };
    g_heap_init = true;
}

fn alignUp16(n: usize) usize {
    const min_n: usize = if (n == 0) BLOCK_ALIGN else n;
    return (min_n + (BLOCK_ALIGN - 1)) & ~@as(usize, BLOCK_ALIGN - 1);
}

fn ptrToHeaderOffset(ptr: ?*anyopaque) ?u32 {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    const base = heapBase();
    if (addr < base + HEADER_SIZE or addr >= base + HEAP_SIZE) return null;
    const off = addr - base - HEADER_SIZE;
    if ((off & (BLOCK_ALIGN - 1)) != 0) return null;
    return @intCast(off);
}

fn mallocLocked(size: usize) ?*anyopaque {
    ensureHeapInitLocked();
    if (size > HEAP_SIZE - HEADER_SIZE) {
        g_errno = ENOMEM;
        return null;
    }
    const aligned_size_usize = alignUp16(size);
    if (aligned_size_usize > HEAP_SIZE - HEADER_SIZE) {
        g_errno = ENOMEM;
        return null;
    }
    const need: u32 = @intCast(aligned_size_usize);

    var cur_off: u32 = 0;
    while (cur_off != INVALID_OFF) {
        const h = headerAt(cur_off);
        if (h.flags == 0 and h.magic == MAGIC_FREE and h.size >= need) {
            const rem = h.size - need;
            if (rem >= HEADER_SIZE + BLOCK_ALIGN) {
                const new_off: u32 = cur_off + @as(u32, HEADER_SIZE) + need;
                const next_h = headerAt(new_off);
                next_h.* = .{
                    .magic = MAGIC_FREE,
                    .flags = 0,
                    .size = rem - @as(u32, HEADER_SIZE),
                    .req_size = 0,
                    .prev_off = cur_off,
                    .next_off = h.next_off,
                    .pad0 = 0,
                    .pad1 = 0,
                };
                if (h.next_off != INVALID_OFF) {
                    headerAt(h.next_off).prev_off = new_off;
                }
                h.next_off = new_off;
                h.size = need;
            }
            h.magic = MAGIC_ALLOC;
            h.flags = 1;
            h.req_size = @intCast(size);
            return @ptrCast(&g_heap_arena[cur_off + HEADER_SIZE]);
        }
        cur_off = h.next_off;
    }
    g_errno = ENOMEM;
    return null;
}

fn freeLocked(ptr: ?*anyopaque) void {
    const off = ptrToHeaderOffset(ptr) orelse return;
    ensureHeapInitLocked();
    var cur_off = off;
    var h = headerAt(cur_off);
    if (h.magic != MAGIC_ALLOC or h.flags != 1) return;

    h.magic = MAGIC_FREE;
    h.flags = 0;
    h.req_size = 0;

    // Coalesce with next physical block if free
    if (h.next_off != INVALID_OFF) {
        const next_h = headerAt(h.next_off);
        if (next_h.flags == 0 and next_h.magic == MAGIC_FREE) {
            h.size += @as(u32, HEADER_SIZE) + next_h.size;
            h.next_off = next_h.next_off;
            if (h.next_off != INVALID_OFF) {
                headerAt(h.next_off).prev_off = cur_off;
            }
        }
    }

    // Coalesce with previous physical block if free
    if (h.prev_off != INVALID_OFF) {
        const prev_off = h.prev_off;
        const prev_h = headerAt(prev_off);
        if (prev_h.flags == 0 and prev_h.magic == MAGIC_FREE) {
            prev_h.size += @as(u32, HEADER_SIZE) + h.size;
            prev_h.next_off = h.next_off;
            if (prev_h.next_off != INVALID_OFF) {
                headerAt(prev_h.next_off).prev_off = prev_off;
            }
            cur_off = prev_off;
        }
    }
}

fn expandLocked(ptr: ?*anyopaque, new_size: usize) ?*anyopaque {
    const off = ptrToHeaderOffset(ptr) orelse {
        g_errno = EINVAL;
        return null;
    };
    ensureHeapInitLocked();
    const h = headerAt(off);
    if (h.magic != MAGIC_ALLOC or h.flags != 1) {
        g_errno = EINVAL;
        return null;
    }
    if (new_size > HEAP_SIZE - HEADER_SIZE) {
        g_errno = ENOMEM;
        return null;
    }
    const need: u32 = @intCast(alignUp16(new_size));

    if (need <= h.size) {
        const rem = h.size - need;
        if (rem >= HEADER_SIZE + BLOCK_ALIGN) {
            const split_off: u32 = off + @as(u32, HEADER_SIZE) + need;
            const split_h = headerAt(split_off);
            split_h.* = .{
                .magic = MAGIC_FREE,
                .flags = 0,
                .size = rem - @as(u32, HEADER_SIZE),
                .req_size = 0,
                .prev_off = off,
                .next_off = h.next_off,
                .pad0 = 0,
                .pad1 = 0,
            };
            if (h.next_off != INVALID_OFF) {
                const next_h = headerAt(h.next_off);
                if (next_h.flags == 0 and next_h.magic == MAGIC_FREE) {
                    split_h.size += @as(u32, HEADER_SIZE) + next_h.size;
                    split_h.next_off = next_h.next_off;
                    if (split_h.next_off != INVALID_OFF) {
                        headerAt(split_h.next_off).prev_off = split_off;
                    }
                } else {
                    next_h.prev_off = split_off;
                }
            }
            h.next_off = split_off;
            h.size = need;
        }
        h.req_size = @intCast(new_size);
        return ptr;
    }

    // Try expanding into adjacent free block
    if (h.next_off != INVALID_OFF) {
        const next_h = headerAt(h.next_off);
        if (next_h.flags == 0 and next_h.magic == MAGIC_FREE) {
            const combined = h.size + @as(u32, HEADER_SIZE) + next_h.size;
            if (combined >= need) {
                h.size = combined;
                h.next_off = next_h.next_off;
                if (h.next_off != INVALID_OFF) {
                    headerAt(h.next_off).prev_off = off;
                }
                const rem = h.size - need;
                if (rem >= HEADER_SIZE + BLOCK_ALIGN) {
                    const split_off: u32 = off + @as(u32, HEADER_SIZE) + need;
                    const split_h = headerAt(split_off);
                    split_h.* = .{
                        .magic = MAGIC_FREE,
                        .flags = 0,
                        .size = rem - @as(u32, HEADER_SIZE),
                        .req_size = 0,
                        .prev_off = off,
                        .next_off = h.next_off,
                        .pad0 = 0,
                        .pad1 = 0,
                    };
                    if (h.next_off != INVALID_OFF) {
                        headerAt(h.next_off).prev_off = split_off;
                    }
                    h.next_off = split_off;
                    h.size = need;
                }
                h.req_size = @intCast(new_size);
                return ptr;
            }
        }
    }

    g_errno = ENOMEM;
    return null;
}

pub fn mallocImpl(size: usize) ?*anyopaque {
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    return mallocLocked(size);
}

pub fn callocImpl(nmemb: usize, size: usize) ?*anyopaque {
    const total = std.math.mul(usize, nmemb, size) catch {
        g_errno = ENOMEM;
        return null;
    };
    const p = mallocImpl(total) orelse return null;
    if (total > 0) {
        _ = memsetImpl(@ptrCast(p), 0, total);
    }
    return p;
}

pub fn freeImpl(ptr: ?*anyopaque) void {
    if (ptr == null) return;
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    freeLocked(ptr);
}

pub fn msizeImpl(ptr: ?*anyopaque) usize {
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    const off = ptrToHeaderOffset(ptr) orelse {
        g_errno = EINVAL;
        return 0;
    };
    ensureHeapInitLocked();
    const h = headerAt(off);
    if (h.magic != MAGIC_ALLOC or h.flags != 1) {
        g_errno = EINVAL;
        return 0;
    }
    return h.req_size;
}

pub fn expandImpl(ptr: ?*anyopaque, new_size: usize) ?*anyopaque {
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    return expandLocked(ptr, new_size);
}

pub fn reallocImpl(ptr: ?*anyopaque, new_size: usize) ?*anyopaque {
    if (ptr == null) return mallocImpl(new_size);
    if (new_size == 0) {
        freeImpl(ptr);
        return null;
    }
    g_heap_lock.lock();
    defer g_heap_lock.unlock();

    const off = ptrToHeaderOffset(ptr) orelse {
        g_errno = EINVAL;
        return null;
    };
    const h = headerAt(off);
    if (h.magic != MAGIC_ALLOC or h.flags != 1) {
        g_errno = EINVAL;
        return null;
    }
    const old_req: usize = h.req_size;

    if (expandLocked(ptr, new_size)) |same| {
        return same;
    }

    const new_p = mallocLocked(new_size) orelse return null;
    const copy_n: usize = @min(old_req, new_size);
    _ = memcpyImpl(@ptrCast(new_p), @ptrCast(ptr.?), copy_n);
    freeLocked(ptr);
    return new_p;
}

const AlignedMeta = extern struct {
    magic: usize,
    raw_ptr: usize,
    req_size: usize,
    alignment: usize,
};

pub fn alignedMallocImpl(size: usize, alignment: usize) ?*anyopaque {
    const eff_align: usize = if (alignment < @alignOf(AlignedMeta)) @alignOf(AlignedMeta) else alignment;
    if ((eff_align & (eff_align - 1)) != 0) {
        g_errno = EINVAL;
        return null;
    }
    const extra = std.math.add(usize, eff_align, @sizeOf(AlignedMeta)) catch {
        g_errno = ENOMEM;
        return null;
    };
    const total = std.math.add(usize, size, extra) catch {
        g_errno = ENOMEM;
        return null;
    };
    const raw = mallocImpl(total) orelse return null;
    const raw_addr = @intFromPtr(raw);
    const min_aligned = raw_addr + @sizeOf(AlignedMeta);
    const aligned_addr = (min_aligned + (eff_align - 1)) & ~(eff_align - 1);
    const meta: *AlignedMeta = @ptrFromInt(aligned_addr - @sizeOf(AlignedMeta));
    meta.* = .{
        .magic = ALIGNED_MAGIC,
        .raw_ptr = raw_addr,
        .req_size = size,
        .alignment = eff_align,
    };
    return @ptrFromInt(aligned_addr);
}

pub fn alignedFreeImpl(memblock: ?*anyopaque) void {
    const p = memblock orelse return;
    const addr = @intFromPtr(p);
    if (addr < heapBase() + HEADER_SIZE + @sizeOf(AlignedMeta) or addr >= heapBase() + HEAP_SIZE) return;
    const meta: *const AlignedMeta = @ptrFromInt(addr - @sizeOf(AlignedMeta));
    if (meta.magic != ALIGNED_MAGIC) return;
    freeImpl(@ptrFromInt(meta.raw_ptr));
}

pub fn alignedReallocImpl(memblock: ?*anyopaque, size: usize, alignment: usize) ?*anyopaque {
    if (memblock == null) return alignedMallocImpl(size, alignment);
    if (size == 0) {
        alignedFreeImpl(memblock);
        return null;
    }
    const addr = @intFromPtr(memblock.?);
    if (addr < heapBase() + HEADER_SIZE + @sizeOf(AlignedMeta) or addr >= heapBase() + HEAP_SIZE) {
        g_errno = EINVAL;
        return null;
    }
    const meta: *const AlignedMeta = @ptrFromInt(addr - @sizeOf(AlignedMeta));
    if (meta.magic != ALIGNED_MAGIC) {
        g_errno = EINVAL;
        return null;
    }
    const old_size = meta.req_size;
    const new_p = alignedMallocImpl(size, alignment) orelse return null;
    const copy_n: usize = @min(old_size, size);
    _ = memcpyImpl(@ptrCast(new_p), @ptrCast(memblock.?), copy_n);
    alignedFreeImpl(memblock);
    return new_p;
}

pub fn strdupImpl(s: ?[*:0]const u8) ?[*:0]u8 {
    const src = s orelse return null;
    const len = strlenImpl(src);
    const p: [*]u8 = @ptrCast(mallocImpl(len + 1) orelse return null);
    _ = memcpyImpl(p, @ptrCast(src), len + 1);
    return @ptrCast(p);
}

pub fn wcsdupImpl(s: ?[*:0]const u16) ?[*:0]u16 {
    const src = s orelse return null;
    const len = wcslenImpl(src);
    const bytes = (len + 1) * @sizeOf(u16);
    const p: [*]u16 = @ptrCast(@alignCast(mallocImpl(bytes) orelse return null));
    _ = memcpyImpl(@ptrCast(p), @ptrCast(src), bytes);
    return @ptrCast(p);
}

// ============================================================================
// 4. Memory & String Operations (Narrow, Wide, _s Safe, MB/WC)
// ============================================================================

pub fn memcpyImpl(dst: [*]u8, src: [*]const u8, n: usize) [*]u8 {
    // Volatile writes prevent LLVM loop-idiom pass from emitting recursive memcpy calls.
    const vdst: [*]volatile u8 = @ptrCast(dst);
    for (0..n) |i| {
        vdst[i] = src[i];
    }
    return dst;
}

pub fn memcpySImpl(dst: ?[*]u8, dstsz: usize, src: ?[*]const u8, count: usize) c_int {
    if (count == 0) return 0;
    const d = dst orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    if (src == null or count > dstsz) {
        _ = memsetImpl(d, 0, dstsz);
        const err: c_int = if (src == null) EINVAL else ERANGE;
        g_errno = err;
        return err;
    }
    _ = memcpyImpl(d, src.?, count);
    return 0;
}

pub fn memmoveImpl(dst: [*]u8, src: [*]const u8, n: usize) [*]u8 {
    const vdst: [*]volatile u8 = @ptrCast(dst);
    const d_addr = @intFromPtr(dst);
    const s_addr = @intFromPtr(src);
    if (d_addr < s_addr) {
        for (0..n) |i| vdst[i] = src[i];
    } else if (d_addr > s_addr) {
        var i: usize = n;
        while (i > 0) {
            i -= 1;
            vdst[i] = src[i];
        }
    }
    return dst;
}

pub fn memmoveSImpl(dst: ?[*]u8, dstsz: usize, src: ?[*]const u8, count: usize) c_int {
    if (count == 0) return 0;
    const d = dst orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    const s = src orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    if (count > dstsz) {
        g_errno = ERANGE;
        return ERANGE;
    }
    _ = memmoveImpl(d, s, count);
    return 0;
}

pub fn memsetImpl(dst: [*]u8, ch: c_int, n: usize) [*]u8 {
    const vdst: [*]volatile u8 = @ptrCast(dst);
    const b: u8 = @truncate(@as(u32, @bitCast(ch)));
    for (0..n) |i| {
        vdst[i] = b;
    }
    return dst;
}

pub fn memcmpImpl(a: [*]const u8, b: [*]const u8, n: usize) c_int {
    for (0..n) |i| {
        if (a[i] != b[i]) return @as(c_int, a[i]) - @as(c_int, b[i]);
    }
    return 0;
}

pub fn memchrImpl(s: [*]const u8, ch: c_int, n: usize) ?[*]const u8 {
    const target: u8 = @truncate(@as(u32, @bitCast(ch)));
    for (0..n) |i| {
        if (s[i] == target) return s + i;
    }
    return null;
}

pub fn memccpyImpl(dst: [*]u8, src: [*]const u8, ch: c_int, n: usize) ?[*]u8 {
    const target: u8 = @truncate(@as(u32, @bitCast(ch)));
    for (0..n) |i| {
        dst[i] = src[i];
        if (src[i] == target) return dst + i + 1;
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

pub fn strcpySImpl(dst: ?[*]u8, dstsz: usize, src: ?[*:0]const u8) c_int {
    const d = dst orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    if (dstsz == 0) {
        g_errno = EINVAL;
        return EINVAL;
    }
    const s = src orelse {
        d[0] = 0;
        g_errno = EINVAL;
        return EINVAL;
    };
    const len = strlenImpl(s);
    if (len + 1 > dstsz) {
        d[0] = 0;
        g_errno = ERANGE;
        return ERANGE;
    }
    _ = memcpyImpl(d, @ptrCast(s), len + 1);
    return 0;
}

pub fn strncpyImpl(dst: [*]u8, src: [*]const u8, n: usize) [*]u8 {
    var i: usize = 0;
    while (i < n and src[i] != 0) : (i += 1) dst[i] = src[i];
    while (i < n) : (i += 1) dst[i] = 0;
    return dst;
}

pub fn strncpySImpl(dst: ?[*]u8, dstsz: usize, src: ?[*]const u8, count: usize) c_int {
    const d = dst orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    if (dstsz == 0) {
        g_errno = EINVAL;
        return EINVAL;
    }
    if (count == 0) {
        d[0] = 0;
        return 0;
    }
    const s = src orelse {
        d[0] = 0;
        g_errno = EINVAL;
        return EINVAL;
    };
    const truncate_mode = (count == std.math.maxInt(usize));
    const max_copy: usize = if (truncate_mode) dstsz - 1 else count;
    var i: usize = 0;
    while (i < max_copy and i < dstsz - 1 and s[i] != 0) : (i += 1) {
        d[i] = s[i];
    }
    if (i < max_copy and s[i] != 0) {
        if (truncate_mode) {
            d[dstsz - 1] = 0;
            return STRUNCATE;
        }
        d[0] = 0;
        g_errno = ERANGE;
        return ERANGE;
    }
    d[i] = 0;
    return 0;
}

pub fn strcatImpl(dst: [*:0]u8, src: [*:0]const u8) [*:0]u8 {
    const d_len = strlenImpl(dst);
    _ = strcpyImpl(@as([*]u8, @ptrCast(dst)) + d_len, src);
    return dst;
}

pub fn strcatSImpl(dst: ?[*]u8, dstsz: usize, src: ?[*:0]const u8) c_int {
    const d = dst orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    if (dstsz == 0) {
        g_errno = EINVAL;
        return EINVAL;
    }
    const s = src orelse {
        d[0] = 0;
        g_errno = EINVAL;
        return EINVAL;
    };
    const d_len = strnlenImpl(d, dstsz);
    if (d_len >= dstsz) {
        d[0] = 0;
        g_errno = EINVAL;
        return EINVAL;
    }
    const s_len = strlenImpl(s);
    if (d_len + s_len + 1 > dstsz) {
        d[0] = 0;
        g_errno = ERANGE;
        return ERANGE;
    }
    _ = memcpyImpl(d + d_len, @ptrCast(s), s_len + 1);
    return 0;
}

pub fn strncatImpl(dst: [*:0]u8, src: [*]const u8, n: usize) [*:0]u8 {
    const d_len = strlenImpl(dst);
    var i: usize = 0;
    while (i < n and src[i] != 0) : (i += 1) {
        dst[d_len + i] = src[i];
    }
    dst[d_len + i] = 0;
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
    const nlen = strlenImpl(needle);
    var i: usize = 0;
    while (haystack[i] != 0) : (i += 1) {
        if (haystack[i] == needle[0]) {
            var j: usize = 1;
            while (j < nlen and haystack[i + j] == needle[j]) : (j += 1) {}
            if (j == nlen) return @ptrCast(haystack + i);
        }
    }
    return null;
}

pub fn strspnImpl(s: [*:0]const u8, accept: [*:0]const u8) usize {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {
        if (strchrImpl(accept, s[i]) == null) break;
    }
    return i;
}

pub fn strcspnImpl(s: [*:0]const u8, reject: [*:0]const u8) usize {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {
        if (strchrImpl(reject, s[i]) != null) break;
    }
    return i;
}

pub fn strpbrkImpl(s: [*:0]const u8, accept: [*:0]const u8) ?[*:0]const u8 {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {
        if (strchrImpl(accept, s[i]) != null) return @ptrCast(s + i);
    }
    return null;
}

var g_strtok_ctx: ?[*:0]u8 = null;

pub fn strtokSImpl(str: ?[*:0]u8, delim: [*:0]const u8, ctx: *?[*:0]u8) ?[*:0]u8 {
    var cur: [*:0]u8 = str orelse (ctx.* orelse return null);
    while (cur[0] != 0 and strchrImpl(delim, cur[0]) != null) {
        cur += 1;
    }
    if (cur[0] == 0) {
        ctx.* = null;
        return null;
    }
    const token_start = cur;
    while (cur[0] != 0 and strchrImpl(delim, cur[0]) == null) {
        cur += 1;
    }
    if (cur[0] != 0) {
        cur[0] = 0;
        ctx.* = cur + 1;
    } else {
        ctx.* = null;
    }
    return token_start;
}

pub fn strtokImpl(str: ?[*:0]u8, delim: [*:0]const u8) ?[*:0]u8 {
    return strtokSImpl(str, delim, &g_strtok_ctx);
}

pub fn strerrorImpl(errnum: c_int) [*:0]const u8 {
    return switch (errnum) {
        0 => "No error",
        EPERM => "Operation not permitted",
        ENOENT => "No such file or directory",
        ESRCH => "No such process",
        EINTR => "Interrupted function call",
        EIO => "Input/output error",
        ENXIO => "No such device or address",
        E2BIG => "Arg list too long",
        ENOEXEC => "Exec format error",
        EBADF => "Bad file descriptor",
        ECHILD => "No child processes",
        EAGAIN => "Resource temporarily unavailable",
        ENOMEM => "Not enough space",
        EACCES => "Permission denied",
        EFAULT => "Bad address",
        EBUSY => "Resource device",
        EEXIST => "File exists",
        EXDEV => "Improper link",
        ENODEV => "No such device",
        ENOTDIR => "Not a directory",
        EISDIR => "Is a directory",
        EINVAL => "Invalid argument",
        ENFILE => "Too many open files in system",
        EMFILE => "Too many open files",
        ENOTTY => "Inappropriate I/O control operation",
        EFBIG => "File too large",
        ENOSPC => "No space left on device",
        ESPIPE => "Invalid seek",
        EROFS => "Read-only file system",
        EMLINK => "Too many links",
        EPIPE => "Broken pipe",
        EDOM => "Domain error",
        ERANGE => "Result too large",
        EDEADLK => "Resource deadlock avoided",
        ENAMETOOLONG => "Filename too long",
        ENOLCK => "No locks available",
        ENOSYS => "Function not implemented",
        ENOTEMPTY => "Directory not empty",
        EILSEQ => "Illegal byte sequence",
        else => "Unknown error",
    };
}

// Wide strings (UTF-16LE Windows wchar_t = u16)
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

pub fn wcscpySImpl(dst: ?[*]u16, dstsz: usize, src: ?[*:0]const u16) c_int {
    const d = dst orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    if (dstsz == 0) {
        g_errno = EINVAL;
        return EINVAL;
    }
    const s = src orelse {
        d[0] = 0;
        g_errno = EINVAL;
        return EINVAL;
    };
    const len = wcslenImpl(s);
    if (len + 1 > dstsz) {
        d[0] = 0;
        g_errno = ERANGE;
        return ERANGE;
    }
    for (0..len + 1) |i| d[i] = s[i];
    return 0;
}

pub fn wcsncpyImpl(dst: [*]u16, src: [*]const u16, n: usize) [*]u16 {
    var i: usize = 0;
    while (i < n and src[i] != 0) : (i += 1) dst[i] = src[i];
    while (i < n) : (i += 1) dst[i] = 0;
    return dst;
}

pub fn wcscatImpl(dst: [*:0]u16, src: [*:0]const u16) [*:0]u16 {
    const d_len = wcslenImpl(dst);
    _ = wcscpyImpl(@as([*]u16, @ptrCast(dst)) + d_len, src);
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

fn wideUpper(c: u16) u16 {
    return if (c >= 'a' and c <= 'z') c - 32 else c;
}

pub fn wcsicmpImpl(a: [*:0]const u16, b: [*:0]const u16) c_int {
    var i: usize = 0;
    while (true) : (i += 1) {
        const ca = wideLower(a[i]);
        const cb = wideLower(b[i]);
        if (ca != cb or ca == 0) return @as(c_int, ca) - @as(c_int, cb);
    }
}

pub fn wcsnicmpImpl(a: [*]const u16, b: [*]const u16, n: usize) c_int {
    for (0..n) |i| {
        const ca = wideLower(a[i]);
        const cb = wideLower(b[i]);
        if (ca != cb or ca == 0) return @as(c_int, ca) - @as(c_int, cb);
    }
    return 0;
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
    const nlen = wcslenImpl(needle);
    var i: usize = 0;
    while (haystack[i] != 0) : (i += 1) {
        if (haystack[i] == needle[0]) {
            var j: usize = 1;
            while (j < nlen and haystack[i + j] == needle[j]) : (j += 1) {}
            if (j == nlen) return @ptrCast(haystack + i);
        }
    }
    return null;
}

pub fn wcstokSImpl(str: ?[*:0]u16, delim: [*:0]const u16, ctx: *?[*:0]u16) ?[*:0]u16 {
    var cur: [*:0]u16 = str orelse (ctx.* orelse return null);
    while (cur[0] != 0 and wcschrImpl(delim, cur[0]) != null) {
        cur += 1;
    }
    if (cur[0] == 0) {
        ctx.* = null;
        return null;
    }
    const token_start = cur;
    while (cur[0] != 0 and wcschrImpl(delim, cur[0]) == null) {
        cur += 1;
    }
    if (cur[0] != 0) {
        cur[0] = 0;
        ctx.* = cur + 1;
    } else {
        ctx.* = null;
    }
    return token_start;
}

// UTF-8 <-> UTF-16LE multibyte conversions
pub fn mbtowcImpl(pwc: ?*u16, s: ?[*]const u8, n: usize) c_int {
    const src = s orelse return 0; // stateless encoding
    if (n == 0) return -1;
    const b0 = src[0];
    if (b0 == 0) {
        if (pwc) |p| p.* = 0;
        return 0;
    }
    if (b0 < 0x80) {
        if (pwc) |p| p.* = b0;
        return 1;
    }
    if ((b0 & 0xE0) == 0xC0 and n >= 2 and (src[1] & 0xC0) == 0x80) {
        const cp: u32 = (@as(u32, b0 & 0x1F) << 6) | @as(u32, src[1] & 0x3F);
        if (pwc) |p| p.* = @truncate(cp);
        return 2;
    }
    if ((b0 & 0xF0) == 0xE0 and n >= 3 and (src[1] & 0xC0) == 0x80 and (src[2] & 0xC0) == 0x80) {
        const cp: u32 = (@as(u32, b0 & 0x0F) << 12) | (@as(u32, src[1] & 0x3F) << 6) | @as(u32, src[2] & 0x3F);
        if (pwc) |p| p.* = @truncate(cp);
        return 3;
    }
    // Single-byte fallback (Latin-1 / CP1252-compatible)
    if (pwc) |p| p.* = b0;
    return 1;
}

pub fn wctombImpl(s: ?[*]u8, wc: u16) c_int {
    const dst = s orelse return 0; // stateless encoding
    if (wc < 0x80) {
        dst[0] = @truncate(wc);
        return 1;
    } else if (wc < 0x800) {
        dst[0] = @truncate(0xC0 | (wc >> 6));
        dst[1] = @truncate(0x80 | (wc & 0x3F));
        return 2;
    } else {
        dst[0] = @truncate(0xE0 | (wc >> 12));
        dst[1] = @truncate(0x80 | ((wc >> 6) & 0x3F));
        dst[2] = @truncate(0x80 | (wc & 0x3F));
        return 3;
    }
}

pub fn mbstowcsImpl(pwcs: ?[*]u16, s: [*:0]const u8, n: usize) usize {
    var si: usize = 0;
    var di: usize = 0;
    while (s[si] != 0) {
        if (pwcs != null and di >= n) break;
        var wc: u16 = 0;
        const consumed = mbtowcImpl(&wc, @ptrCast(s + si), 4);
        if (consumed <= 0) break;
        if (pwcs) |dst| dst[di] = wc;
        di += 1;
        si += @intCast(consumed);
    }
    if (pwcs) |dst| {
        if (di < n) dst[di] = 0;
    }
    return di;
}

pub fn wcstombsImpl(s: ?[*]u8, pwcs: [*:0]const u16, n: usize) usize {
    var si: usize = 0;
    var di: usize = 0;
    while (pwcs[si] != 0) : (si += 1) {
        var tmp: [4]u8 = undefined;
        const written: usize = @intCast(wctombImpl(&tmp, pwcs[si]));
        if (s != null and di + written > n) break;
        if (s) |dst| {
            for (0..written) |k| dst[di + k] = tmp[k];
        }
        di += written;
    }
    if (s) |dst| {
        if (di < n) dst[di] = 0;
    }
    return di;
}

// ============================================================================
// 5. ctype (ASCII narrow + wide)
// ============================================================================

pub fn isalphaImpl(c: c_int) c_int {
    return if ((c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z')) 1 else 0;
}
pub fn isupperImpl(c: c_int) c_int {
    return if (c >= 'A' and c <= 'Z') 1 else 0;
}
pub fn islowerImpl(c: c_int) c_int {
    return if (c >= 'a' and c <= 'z') 1 else 0;
}
pub fn isdigitImpl(c: c_int) c_int {
    return if (c >= '0' and c <= '9') 1 else 0;
}
pub fn isxdigitImpl(c: c_int) c_int {
    return if ((c >= '0' and c <= '9') or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F')) 1 else 0;
}
pub fn isalnumImpl(c: c_int) c_int {
    return if (isalphaImpl(c) != 0 or isdigitImpl(c) != 0) 1 else 0;
}
pub fn isspaceImpl(c: c_int) c_int {
    return if (c == ' ' or (c >= 0x09 and c <= 0x0D)) 1 else 0;
}
pub fn isblankImpl(c: c_int) c_int {
    return if (c == ' ' or c == '\t') 1 else 0;
}
pub fn iscntrlImpl(c: c_int) c_int {
    return if ((c >= 0 and c <= 0x1F) or c == 0x7F) 1 else 0;
}
pub fn isprintImpl(c: c_int) c_int {
    return if (c >= 0x20 and c <= 0x7E) 1 else 0;
}
pub fn isgraphImpl(c: c_int) c_int {
    return if (c >= 0x21 and c <= 0x7E) 1 else 0;
}
pub fn ispunctImpl(c: c_int) c_int {
    return if (isgraphImpl(c) != 0 and isalnumImpl(c) == 0) 1 else 0;
}
pub fn isasciiImpl(c: c_int) c_int {
    return if (c >= 0 and c <= 0x7F) 1 else 0;
}
pub fn tolowerImpl(c: c_int) c_int {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}
pub fn toupperImpl(c: c_int) c_int {
    return if (c >= 'a' and c <= 'z') c - 32 else c;
}

pub fn iswalphaImpl(c: u16) c_int {
    return isalphaImpl(@intCast(c));
}
pub fn iswupperImpl(c: u16) c_int {
    return isupperImpl(@intCast(c));
}
pub fn iswlowerImpl(c: u16) c_int {
    return islowerImpl(@intCast(c));
}
pub fn iswdigitImpl(c: u16) c_int {
    return isdigitImpl(@intCast(c));
}
pub fn iswxdigitImpl(c: u16) c_int {
    return isxdigitImpl(@intCast(c));
}
pub fn iswalnumImpl(c: u16) c_int {
    return isalnumImpl(@intCast(c));
}
pub fn iswspaceImpl(c: u16) c_int {
    return isspaceImpl(@intCast(c));
}
pub fn iswblankImpl(c: u16) c_int {
    return isblankImpl(@intCast(c));
}
pub fn iswcntrlImpl(c: u16) c_int {
    return iscntrlImpl(@intCast(c));
}
pub fn iswprintImpl(c: u16) c_int {
    return isprintImpl(@intCast(c));
}
pub fn iswgraphImpl(c: u16) c_int {
    return isgraphImpl(@intCast(c));
}
pub fn iswpunctImpl(c: u16) c_int {
    return ispunctImpl(@intCast(c));
}
pub fn towlowerImpl(c: u16) u16 {
    return wideLower(c);
}
pub fn towupperImpl(c: u16) u16 {
    return wideUpper(c);
}

// ============================================================================
// 6. Numeric Parsing, Conversion, QSort, BSearch, Integer Math & PRNG
// ============================================================================

fn digitValue(c: u8) ?u32 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'z') return 10 + (c - 'a');
    if (c >= 'A' and c <= 'Z') return 10 + (c - 'A');
    return null;
}

fn parseUnsignedGeneric(s: [*:0]const u8, base_in: c_int) struct {
    val: u64,
    neg: bool,
    overflow: bool,
    consumed: usize,
    any_digits: bool,
} {
    var i: usize = 0;
    while (isspaceImpl(s[i]) != 0) : (i += 1) {}
    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }
    var base: u32 = if (base_in == 0) 0 else if (base_in >= 2 and base_in <= 36) @intCast(base_in) else return .{
        .val = 0,
        .neg = false,
        .overflow = false,
        .consumed = 0,
        .any_digits = false,
    };

    if (base == 0) {
        if (s[i] == '0') {
            if ((s[i + 1] == 'x' or s[i + 1] == 'X') and (digitValue(s[i + 2]) orelse 99) < 16) {
                base = 16;
                i += 2;
            } else {
                base = 8;
            }
        } else {
            base = 10;
        }
    } else if (base == 16 and s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X')) {
        if ((digitValue(s[i + 2]) orelse 99) < 16) {
            i += 2;
        }
    }

    var acc: u64 = 0;
    var overflow = false;
    var any = false;
    while (s[i] != 0) : (i += 1) {
        const d = digitValue(s[i]) orelse break;
        if (d >= base) break;
        any = true;
        if (!overflow) {
            const mul_res = @mulWithOverflow(acc, @as(u64, base));
            if (mul_res[1] != 0) {
                overflow = true;
            } else {
                const add_res = @addWithOverflow(mul_res[0], @as(u64, d));
                if (add_res[1] != 0) {
                    overflow = true;
                } else {
                    acc = add_res[0];
                }
            }
        }
    }
    return .{
        .val = acc,
        .neg = neg,
        .overflow = overflow,
        .consumed = if (any) i else 0,
        .any_digits = any,
    };
}

pub fn strtoullImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) u64 {
    const r = parseUnsignedGeneric(s, base);
    if (endptr) |ep| ep.* = @ptrCast(s + r.consumed);
    if (!r.any_digits) return 0;
    if (r.overflow) {
        g_errno = ERANGE;
        return std.math.maxInt(u64);
    }
    return if (r.neg) (0 -% r.val) else r.val;
}

pub fn strtollImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) i64 {
    const r = parseUnsignedGeneric(s, base);
    if (endptr) |ep| ep.* = @ptrCast(s + r.consumed);
    if (!r.any_digits) return 0;
    const max_pos: u64 = @intCast(std.math.maxInt(i64));
    const max_neg_mag: u64 = max_pos + 1;
    if (r.neg) {
        if (r.overflow or r.val >= max_neg_mag) {
            if (r.overflow or r.val > max_neg_mag) g_errno = ERANGE;
            return std.math.minInt(i64);
        }
        return -@as(i64, @intCast(r.val));
    } else {
        if (r.overflow or r.val > max_pos) {
            g_errno = ERANGE;
            return std.math.maxInt(i64);
        }
        return @intCast(r.val);
    }
}

pub fn strtolImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) c_long {
    const v = strtollImpl(s, endptr, base);
    if (v > std.math.maxInt(c_long)) {
        g_errno = ERANGE;
        return std.math.maxInt(c_long);
    }
    if (v < std.math.minInt(c_long)) {
        g_errno = ERANGE;
        return std.math.minInt(c_long);
    }
    return @intCast(v);
}

pub fn strtoulImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8, base: c_int) c_ulong {
    const r = parseUnsignedGeneric(s, base);
    if (endptr) |ep| ep.* = @ptrCast(s + r.consumed);
    if (!r.any_digits) return 0;
    const max_ul: u64 = std.math.maxInt(c_ulong);
    if (r.overflow or r.val > max_ul) {
        g_errno = ERANGE;
        return std.math.maxInt(c_ulong);
    }
    const truncated: c_ulong = @intCast(r.val);
    return if (r.neg) (0 -% truncated) else truncated;
}

pub fn atoiImpl(s: [*:0]const u8) c_int {
    const v = strtollImpl(s, null, 10);
    return @truncate(v);
}

pub fn atolImpl(s: [*:0]const u8) c_long {
    return strtolImpl(s, null, 10);
}

pub fn atollImpl(s: [*:0]const u8) i64 {
    return strtollImpl(s, null, 10);
}

pub fn strtodImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8) f64 {
    var i: usize = 0;
    while (isspaceImpl(s[i]) != 0) : (i += 1) {}
    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }

    // INF / INFINITY / NAN
    if (strnicmpImpl(@ptrCast(s + i), "infinity", 8) == 0) {
        if (endptr) |ep| ep.* = @ptrCast(s + i + 8);
        return if (neg) -std.math.inf(f64) else std.math.inf(f64);
    }
    if (strnicmpImpl(@ptrCast(s + i), "inf", 3) == 0) {
        if (endptr) |ep| ep.* = @ptrCast(s + i + 3);
        return if (neg) -std.math.inf(f64) else std.math.inf(f64);
    }
    if (strnicmpImpl(@ptrCast(s + i), "nan", 3) == 0) {
        if (endptr) |ep| ep.* = @ptrCast(s + i + 3);
        return std.math.nan(f64);
    }

    var mant: f64 = 0.0;
    var any_digits = false;
    while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
        any_digits = true;
        mant = mant * 10.0 + @as(f64, @floatFromInt(s[i] - '0'));
    }

    var frac_exp: i32 = 0;
    if (s[i] == '.') {
        i += 1;
        while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
            any_digits = true;
            if (frac_exp > -30) {
                mant = mant * 10.0 + @as(f64, @floatFromInt(s[i] - '0'));
                frac_exp -= 1;
            }
        }
    }

    if (!any_digits) {
        if (endptr) |ep| ep.* = s;
        return 0.0;
    }

    var exp10: i32 = frac_exp;
    if (s[i] == 'e' or s[i] == 'E') {
        const save_i = i;
        i += 1;
        var exp_neg = false;
        if (s[i] == '-') {
            exp_neg = true;
            i += 1;
        } else if (s[i] == '+') {
            i += 1;
        }
        var exp_val: i32 = 0;
        var exp_digits = false;
        while (s[i] >= '0' and s[i] <= '9') : (i += 1) {
            exp_digits = true;
            if (exp_val < 10000) exp_val = exp_val * 10 + @as(i32, s[i] - '0');
        }
        if (exp_digits) {
            exp10 += if (exp_neg) -exp_val else exp_val;
        } else {
            i = save_i;
        }
    }

    if (endptr) |ep| ep.* = @ptrCast(s + i);

    if (mant == 0.0) return if (neg) -0.0 else 0.0;

    var result = mant;
    if (exp10 > 0) {
        var e = exp10;
        var p: f64 = 10.0;
        while (e > 0) : (e >>= 1) {
            if ((e & 1) != 0) result *= p;
            p *= p;
        }
    } else if (exp10 < 0) {
        var e = -exp10;
        var p: f64 = 10.0;
        var scale: f64 = 1.0;
        while (e > 0) : (e >>= 1) {
            if ((e & 1) != 0) scale *= p;
            if (e > 1) p *= p;
        }
        result /= scale;
    }

    if (std.math.isInf(result)) g_errno = ERANGE;
    return if (neg) -result else result;
}

pub fn strtofImpl(s: [*:0]const u8, endptr: ?*?[*:0]const u8) f32 {
    return @floatCast(strtodImpl(s, endptr));
}

pub fn atofImpl(s: [*:0]const u8) f64 {
    return strtodImpl(s, null);
}

fn wideToNarrowTemp(ws: [*:0]const u16, buf: []u8) usize {
    var i: usize = 0;
    while (i + 1 < buf.len and ws[i] != 0) : (i += 1) {
        buf[i] = if (ws[i] < 128) @truncate(ws[i]) else '?';
    }
    buf[i] = 0;
    return i;
}

pub fn wcstolImpl(s: [*:0]const u16, endptr: ?*?[*:0]const u16, base: c_int) c_long {
    var tmp: [256]u8 = undefined;
    _ = wideToNarrowTemp(s, &tmp);
    var nep: ?[*:0]const u8 = null;
    const res = strtolImpl(@ptrCast(&tmp), &nep, base);
    if (endptr) |ep| {
        const off = if (nep) |p| @intFromPtr(p) - @intFromPtr(&tmp[0]) else 0;
        ep.* = @ptrCast(s + off);
    }
    return res;
}

pub fn wcstoulImpl(s: [*:0]const u16, endptr: ?*?[*:0]const u16, base: c_int) c_ulong {
    var tmp: [256]u8 = undefined;
    _ = wideToNarrowTemp(s, &tmp);
    var nep: ?[*:0]const u8 = null;
    const res = strtoulImpl(@ptrCast(&tmp), &nep, base);
    if (endptr) |ep| {
        const off = if (nep) |p| @intFromPtr(p) - @intFromPtr(&tmp[0]) else 0;
        ep.* = @ptrCast(s + off);
    }
    return res;
}

pub fn wcstodImpl(s: [*:0]const u16, endptr: ?*?[*:0]const u16) f64 {
    var tmp: [256]u8 = undefined;
    _ = wideToNarrowTemp(s, &tmp);
    var nep: ?[*:0]const u8 = null;
    const res = strtodImpl(@ptrCast(&tmp), &nep);
    if (endptr) |ep| {
        const off = if (nep) |p| @intFromPtr(p) - @intFromPtr(&tmp[0]) else 0;
        ep.* = @ptrCast(s + off);
    }
    return res;
}

// Integer to ASCII / Wide conversion
pub fn ui64toaImpl(value: u64, buf: [*]u8, radix: c_int) [*]u8 {
    if (radix < 2 or radix > 36) {
        buf[0] = 0;
        g_errno = EINVAL;
        return buf;
    }
    const r: u64 = @intCast(radix);
    const digits = "0123456789abcdefghijklmnopqrstuvwxyz";
    var tmp: [68]u8 = undefined;
    var n: usize = 0;
    var v = value;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v != 0) : (v /= r) {
            tmp[n] = digits[@intCast(v % r)];
            n += 1;
        }
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    buf[n] = 0;
    return buf;
}

pub fn i64toaImpl(value: i64, buf: [*]u8, radix: c_int) [*]u8 {
    if (radix == 10 and value < 0) {
        buf[0] = '-';
        const mag: u64 = 0 -% @as(u64, @bitCast(value));
        _ = ui64toaImpl(mag, buf + 1, 10);
        return buf;
    }
    return ui64toaImpl(@bitCast(value), buf, radix);
}

pub fn itoaImpl(value: c_int, buf: [*]u8, radix: c_int) [*]u8 {
    if (radix == 10 and value < 0) {
        buf[0] = '-';
        const mag: u32 = 0 -% @as(u32, @bitCast(value));
        _ = ui64toaImpl(mag, buf + 1, 10);
        return buf;
    }
    return ui64toaImpl(@as(u32, @bitCast(value)), buf, radix);
}

pub fn ltoaImpl(value: c_long, buf: [*]u8, radix: c_int) [*]u8 {
    if (radix == 10 and value < 0) {
        buf[0] = '-';
        const mag: c_ulong = 0 -% @as(c_ulong, @bitCast(value));
        _ = ui64toaImpl(@intCast(mag), buf + 1, 10);
        return buf;
    }
    return ui64toaImpl(@intCast(@as(c_ulong, @bitCast(value))), buf, radix);
}

pub fn itowImpl(value: c_int, buf: [*]u16, radix: c_int) [*]u16 {
    var narrow: [40]u8 = undefined;
    _ = itoaImpl(value, &narrow, radix);
    var i: usize = 0;
    while (narrow[i] != 0) : (i += 1) buf[i] = narrow[i];
    buf[i] = 0;
    return buf;
}

// QSort / BSearch (iterative heapsort + insertion sort: O(n log n) worst-case, O(1) space)
fn swapBytes(a: [*]u8, b: [*]u8, size: usize) void {
    if (a == b) return;
    for (0..size) |i| {
        const t = a[i];
        a[i] = b[i];
        b[i] = t;
    }
}

pub const QSortCmp = *const fn (?*const anyopaque, ?*const anyopaque) callconv(.c) c_int;
pub const QSortSCmp = *const fn (?*anyopaque, ?*const anyopaque, ?*const anyopaque) callconv(.c) c_int;

pub fn qsortImpl(base: ?*anyopaque, nmemb: usize, size: usize, compar: QSortCmp) void {
    if (base == null or nmemb < 2 or size == 0) return;
    const ptr: [*]u8 = @ptrCast(base.?);

    // Build max-heap
    var start: usize = nmemb / 2;
    while (start > 0) {
        start -= 1;
        var root = start;
        while (root * 2 + 1 < nmemb) {
            var child = root * 2 + 1;
            if (child + 1 < nmemb and compar(ptr + child * size, ptr + (child + 1) * size) < 0) {
                child += 1;
            }
            if (compar(ptr + root * size, ptr + child * size) < 0) {
                swapBytes(ptr + root * size, ptr + child * size, size);
                root = child;
            } else break;
        }
    }

    // Extract elements
    var end: usize = nmemb - 1;
    while (end > 0) {
        swapBytes(ptr, ptr + end * size, size);
        var root: usize = 0;
        while (root * 2 + 1 < end) {
            var child = root * 2 + 1;
            if (child + 1 < end and compar(ptr + child * size, ptr + (child + 1) * size) < 0) {
                child += 1;
            }
            if (compar(ptr + root * size, ptr + child * size) < 0) {
                swapBytes(ptr + root * size, ptr + child * size, size);
                root = child;
            } else break;
        }
        end -= 1;
    }
}

pub fn qsortSImpl(base: ?*anyopaque, nmemb: usize, size: usize, compar: QSortSCmp, ctx: ?*anyopaque) void {
    if (base == null or nmemb < 2 or size == 0) return;
    const ptr: [*]u8 = @ptrCast(base.?);

    var start: usize = nmemb / 2;
    while (start > 0) {
        start -= 1;
        var root = start;
        while (root * 2 + 1 < nmemb) {
            var child = root * 2 + 1;
            if (child + 1 < nmemb and compar(ctx, ptr + child * size, ptr + (child + 1) * size) < 0) {
                child += 1;
            }
            if (compar(ctx, ptr + root * size, ptr + child * size) < 0) {
                swapBytes(ptr + root * size, ptr + child * size, size);
                root = child;
            } else break;
        }
    }

    var end: usize = nmemb - 1;
    while (end > 0) {
        swapBytes(ptr, ptr + end * size, size);
        var root: usize = 0;
        while (root * 2 + 1 < end) {
            var child = root * 2 + 1;
            if (child + 1 < end and compar(ctx, ptr + child * size, ptr + (child + 1) * size) < 0) {
                child += 1;
            }
            if (compar(ctx, ptr + root * size, ptr + child * size) < 0) {
                swapBytes(ptr + root * size, ptr + child * size, size);
                root = child;
            } else break;
        }
        end -= 1;
    }
}

pub fn bsearchImpl(key: ?*const anyopaque, base: ?*const anyopaque, nmemb: usize, size: usize, compar: QSortCmp) ?*anyopaque {
    if (base == null or nmemb == 0 or size == 0) return null;
    const ptr: [*]const u8 = @ptrCast(base.?);
    var lo: usize = 0;
    var hi: usize = nmemb;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const elem = ptr + mid * size;
        const cmp = compar(key, elem);
        if (cmp == 0) return @constCast(@ptrCast(elem));
        if (cmp < 0) {
            hi = mid;
        } else {
            lo = mid + 1;
        }
    }
    return null;
}

pub fn bsearchSImpl(key: ?*const anyopaque, base: ?*const anyopaque, nmemb: usize, size: usize, compar: QSortSCmp, ctx: ?*anyopaque) ?*anyopaque {
    if (base == null or nmemb == 0 or size == 0) return null;
    const ptr: [*]const u8 = @ptrCast(base.?);
    var lo: usize = 0;
    var hi: usize = nmemb;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const elem = ptr + mid * size;
        const cmp = compar(ctx, key, elem);
        if (cmp == 0) return @constCast(@ptrCast(elem));
        if (cmp < 0) {
            hi = mid;
        } else {
            lo = mid + 1;
        }
    }
    return null;
}

// Integer math & PRNG
pub const DivT = extern struct { quot: c_int, rem: c_int };
pub const LDivT = extern struct { quot: c_long, rem: c_long };
pub const LLDivT = extern struct { quot: i64, rem: i64 };

pub fn absImpl(x: c_int) c_int {
    return if (x < 0) -%x else x;
}
pub fn labsImpl(x: c_long) c_long {
    return if (x < 0) -%x else x;
}
pub fn llabsImpl(x: i64) i64 {
    return if (x < 0) -%x else x;
}
pub fn divImpl(numer: c_int, denom: c_int) DivT {
    return .{ .quot = @divTrunc(numer, denom), .rem = @rem(numer, denom) };
}
pub fn ldivImpl(numer: c_long, denom: c_long) LDivT {
    return .{ .quot = @divTrunc(numer, denom), .rem = @rem(numer, denom) };
}
pub fn lldivImpl(numer: i64, denom: i64) LLDivT {
    return .{ .quot = @divTrunc(numer, denom), .rem = @rem(numer, denom) };
}

var g_rand_lock: SpinLock = .{};
var g_rand_state: u32 = 1;
var g_rands_state: u64 = 0x564F_444B_2026_1337;

pub fn srandImpl(seed: c_uint) void {
    g_rand_lock.lock();
    defer g_rand_lock.unlock();
    g_rand_state = seed;
}

pub fn randImpl() c_int {
    g_rand_lock.lock();
    defer g_rand_lock.unlock();
    g_rand_state = g_rand_state *% 214013 +% 2531011;
    return @intCast((g_rand_state >> 16) & 0x7FFF);
}

pub fn randSImpl(out: ?*c_uint) c_int {
    const p = out orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    g_rand_lock.lock();
    defer g_rand_lock.unlock();
    var z = g_rands_state +% 0x9E37_79B9_7F4A_7C15;
    g_rands_state = z;
    z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9;
    z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB;
    z = z ^ (z >> 31);
    p.* = @truncate(z);
    return 0;
}

// ============================================================================
// 7. Clean-Room IEEE-754 Math Library (f64 & f32, Zero External Libm Calls)
// ============================================================================

pub const Complex64 = extern struct {
    x: f64,
    y: f64,
};

pub const Complex32 = extern struct {
    x: f32,
    y: f32,
};

pub const FPCLASS_SNAN: c_int = 0x0001;
pub const FPCLASS_QNAN: c_int = 0x0002;
pub const FPCLASS_NINF: c_int = 0x0004;
pub const FPCLASS_NN: c_int = 0x0008;
pub const FPCLASS_ND: c_int = 0x0010;
pub const FPCLASS_NZ: c_int = 0x0020;
pub const FPCLASS_PZ: c_int = 0x0040;
pub const FPCLASS_PD: c_int = 0x0080;
pub const FPCLASS_PN: c_int = 0x0100;
pub const FPCLASS_PINF: c_int = 0x0200;

const PI: f64 = 3.14159265358979323846264338327950288;
const PIO2_HI: f64 = 1.57079632679489655800e+00; // 0x3FF921FB54442D18
const PIO2_LO: f64 = 6.12323399573676603587e-17; // 0x3C91A62633145C07
const INV_PIO2: f64 = 0.636619772367581343075535053490057448;
const LN2_HI: f64 = 6.93147180369123816490e-01; // 0x3FE62E42FEE00000
const LN2_LO: f64 = 1.90821492927058770002e-10; // 0x3DEA39EF35793C76
const LN2: f64 = 0.693147180559945309417232121458176568;
const INV_LN2: f64 = 1.442695040888963407359924681001892137;
const LOG10_E: f64 = 0.434294481903251827651128918916605082;
const SQRT2: f64 = 1.414213562373095048801688724209698079;
const SQRT1_2: f64 = 0.707106781186547524400844362104849039;
const SQRT3: f64 = 1.732050807568877293527446341505872367;
const SQRT_PI: f64 = 1.772453850905516027298167483341145183;

inline fn f64Bits(x: f64) u64 {
    return @bitCast(x);
}
inline fn f64FromBits(b: u64) f64 {
    return @bitCast(b);
}
inline fn f32Bits(x: f32) u32 {
    return @bitCast(x);
}
inline fn f32FromBits(b: u32) f32 {
    return @bitCast(b);
}

pub fn fabsImpl(x: f64) f64 {
    return f64FromBits(f64Bits(x) & 0x7FFF_FFFF_FFFF_FFFF);
}
pub fn fabsfImpl(x: f32) f32 {
    return f32FromBits(f32Bits(x) & 0x7FFF_FFFF);
}

pub fn copysignImpl(x: f64, y: f64) f64 {
    return f64FromBits((f64Bits(x) & 0x7FFF_FFFF_FFFF_FFFF) | (f64Bits(y) & 0x8000_0000_0000_0000));
}
pub fn copysignfImpl(x: f32, y: f32) f32 {
    return f32FromBits((f32Bits(x) & 0x7FFF_FFFF) | (f32Bits(y) & 0x8000_0000));
}

pub fn isnanImpl(x: f64) c_int {
    const b = f64Bits(x) & 0x7FFF_FFFF_FFFF_FFFF;
    return if (b > 0x7FF0_0000_0000_0000) 1 else 0;
}

pub fn finiteImpl(x: f64) c_int {
    const b = f64Bits(x) & 0x7FFF_FFFF_FFFF_FFFF;
    return if (b < 0x7FF0_0000_0000_0000) 1 else 0;
}

pub fn fpclassImpl(x: f64) c_int {
    const b = f64Bits(x);
    const sign = (b >> 63) != 0;
    const exp = (b >> 52) & 0x7FF;
    const frac = b & 0x000F_FFFF_FFFF_FFFF;
    if (exp == 0x7FF) {
        if (frac == 0) return if (sign) FPCLASS_NINF else FPCLASS_PINF;
        return if ((frac & 0x0008_0000_0000_0000) != 0) FPCLASS_QNAN else FPCLASS_SNAN;
    }
    if (exp == 0) {
        if (frac == 0) return if (sign) FPCLASS_NZ else FPCLASS_PZ;
        return if (sign) FPCLASS_ND else FPCLASS_PD;
    }
    return if (sign) FPCLASS_NN else FPCLASS_PN;
}

pub fn fminImpl(x: f64, y: f64) f64 {
    if (isnanImpl(x) != 0) return y;
    if (isnanImpl(y) != 0) return x;
    if (x == 0.0 and y == 0.0) return if ((f64Bits(x) >> 63) != 0) x else y;
    return if (x < y) x else y;
}
pub fn fmaxImpl(x: f64, y: f64) f64 {
    if (isnanImpl(x) != 0) return y;
    if (isnanImpl(y) != 0) return x;
    if (x == 0.0 and y == 0.0) return if ((f64Bits(x) >> 63) == 0) x else y;
    return if (x > y) x else y;
}
pub fn fdimImpl(x: f64, y: f64) f64 {
    if (isnanImpl(x) != 0 or isnanImpl(y) != 0) return std.math.nan(f64);
    return if (x > y) x - y else 0.0;
}

pub fn truncImpl(x: f64) f64 {
    const b = f64Bits(x);
    const exp: i32 = @as(i32, @intCast((b >> 52) & 0x7FF)) - 1023;
    if (exp >= 52) return x;
    if (exp < 0) return f64FromBits(b & 0x8000_0000_0000_0000);
    const mask: u64 = (@as(u64, 1) << @intCast(52 - exp)) - 1;
    return f64FromBits(b & ~mask);
}
pub fn truncfImpl(x: f32) f32 {
    return @floatCast(truncImpl(x));
}

pub fn floorImpl(x: f64) f64 {
    if (finiteImpl(x) == 0) return x;
    const t = truncImpl(x);
    if (x < t) return t - 1.0;
    return t;
}
pub fn floorfImpl(x: f32) f32 {
    return @floatCast(floorImpl(x));
}

pub fn ceilImpl(x: f64) f64 {
    if (finiteImpl(x) == 0) return x;
    const t = truncImpl(x);
    if (x > t) return t + 1.0;
    return t;
}
pub fn ceilfImpl(x: f32) f32 {
    return @floatCast(ceilImpl(x));
}

pub fn roundImpl(x: f64) f64 {
    if (finiteImpl(x) == 0) return x;
    const ax = fabsImpl(x);
    if (ax >= 4503599627370496.0) return x; // 2^52
    const t = floorImpl(ax + 0.5);
    return copysignImpl(t, x);
}
pub fn roundfImpl(x: f32) f32 {
    return @floatCast(roundImpl(x));
}

pub fn nearbyintImpl(x: f64) f64 {
    // Round half to even (IEEE-754 default rounding mode)
    if (finiteImpl(x) == 0) return x;
    const ax = fabsImpl(x);
    if (ax >= 4503599627370496.0) return x;
    const fl = floorImpl(ax);
    const diff = ax - fl;
    var r = fl;
    if (diff > 0.5) {
        r = fl + 1.0;
    } else if (diff == 0.5) {
        const fl_int: u64 = @intFromFloat(fl);
        if ((fl_int & 1) != 0) r = fl + 1.0;
    }
    return copysignImpl(r, x);
}

pub fn rintImpl(x: f64) f64 {
    return nearbyintImpl(x);
}

pub fn modfImpl(x: f64, iptr: *f64) f64 {
    if (isnanImpl(x) != 0) {
        iptr.* = x;
        return x;
    }
    if (finiteImpl(x) == 0) {
        iptr.* = x;
        return copysignImpl(0.0, x);
    }
    const i = truncImpl(x);
    iptr.* = i;
    return copysignImpl(x - i, x);
}

pub fn modffImpl(x: f32, iptr: *f32) f32 {
    var di: f64 = 0.0;
    const df = modfImpl(x, &di);
    iptr.* = @floatCast(di);
    return @floatCast(df);
}

pub fn ldexpImpl(x_in: f64, exp_in: c_int) f64 {
    if (x_in == 0.0 or finiteImpl(x_in) == 0 or exp_in == 0) return x_in;
    var x = x_in;
    var n: i32 = @intCast(exp_in);
    while (n > 1023) {
        x *= f64FromBits(0x7FE0_0000_0000_0000); // 2^1023
        n -= 1023;
        if (finiteImpl(x) == 0) return x;
    }
    while (n < -1022) {
        x *= f64FromBits(0x0010_0000_0000_0000); // 2^-1022
        n += 1022;
        if (x == 0.0) return x;
    }
    const scale_bits: u64 = @as(u64, @intCast(n + 1023)) << 52;
    return x * f64FromBits(scale_bits);
}

pub fn ldexpfImpl(x: f32, exp: c_int) f32 {
    return @floatCast(ldexpImpl(x, exp));
}

pub fn scalbnImpl(x: f64, n: c_int) f64 {
    return ldexpImpl(x, n);
}

pub fn frexpImpl(x_in: f64, exp_out: *c_int) f64 {
    if (x_in == 0.0 or finiteImpl(x_in) == 0) {
        exp_out.* = 0;
        return x_in;
    }
    var x = x_in;
    var extra_exp: i32 = 0;
    const b0 = f64Bits(x);
    if (((b0 >> 52) & 0x7FF) == 0) {
        // Subnormal: normalize by multiplying by 2^64
        x *= f64FromBits(0x43F0_0000_0000_0000);
        extra_exp = -64;
    }
    const b = f64Bits(x);
    const e: i32 = @as(i32, @intCast((b >> 52) & 0x7FF)) - 1022 + extra_exp;
    exp_out.* = @intCast(e);
    const mant_bits = (b & 0x800F_FFFF_FFFF_FFFF) | (@as(u64, 1022) << 52);
    return f64FromBits(mant_bits);
}

pub fn frexpfImpl(x: f32, exp_out: *c_int) f32 {
    return @floatCast(frexpImpl(x, exp_out));
}

pub fn ilogbImpl(x: f64) c_int {
    if (x == 0.0) return std.math.minInt(c_int);
    if (isnanImpl(x) != 0) return std.math.minInt(c_int);
    if (finiteImpl(x) == 0) return std.math.maxInt(c_int);
    var e: c_int = 0;
    _ = frexpImpl(x, &e);
    return e - 1;
}

pub fn logbImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x == 0.0) return -std.math.inf(f64);
    if (finiteImpl(x) == 0) return std.math.inf(f64);
    return @floatFromInt(ilogbImpl(x));
}

pub fn fmodImpl(x: f64, y: f64) f64 {
    if (isnanImpl(x) != 0 or isnanImpl(y) != 0 or finiteImpl(x) == 0 or y == 0.0) {
        return std.math.nan(f64);
    }
    if (finiteImpl(y) == 0) return x;
    const ax = fabsImpl(x);
    const ay = fabsImpl(y);
    if (ax < ay) return x;
    if (ax == ay) return copysignImpl(0.0, x);

    // Exact binary long-division remainder in exponent space
    var rem = ax;
    var ey: c_int = 0;
    _ = frexpImpl(ay, &ey);
    while (rem >= ay) {
        var er: c_int = 0;
        _ = frexpImpl(rem, &er);
        var shift = er - ey;
        if (shift < 0) shift = 0;
        var sub = ldexpImpl(ay, shift);
        if (sub > rem and shift > 0) {
            sub = ldexpImpl(ay, shift - 1);
        }
        rem -= sub;
    }
    return copysignImpl(rem, x);
}

pub fn fmodfImpl(x: f32, y: f32) f32 {
    return @floatCast(fmodImpl(x, y));
}

pub fn remainderImpl(x: f64, y: f64) f64 {
    if (isnanImpl(x) != 0 or isnanImpl(y) != 0 or finiteImpl(x) == 0 or y == 0.0) {
        return std.math.nan(f64);
    }
    if (finiteImpl(y) == 0) return x;
    const ay = fabsImpl(y);
    var r = fmodImpl(x, ay);
    const half = ay * 0.5;
    if (r > half or (r == half and @rem(@as(i64, @intFromFloat(floorImpl(fabsImpl(x) / ay))), 2) != 0)) {
        r -= ay;
    } else if (r < -half or (r == -half and @rem(@as(i64, @intFromFloat(floorImpl(fabsImpl(x) / ay))), 2) != 0)) {
        r += ay;
    }
    return r;
}

pub fn sqrtImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x == 0.0) return x;
    if (x < 0.0) {
        g_errno = EDOM;
        return std.math.nan(f64);
    }
    if (finiteImpl(x) == 0) return x;
    var e: c_int = 0;
    var m = frexpImpl(x, &e); // m in [0.5, 1)
    if ((e & 1) != 0) {
        m *= 2.0;
        e -= 1;
    }
    // Initial guess on [0.5, 2.0] and 6 Newton-Raphson iterations -> full 53-bit precision
    var g = 0.41731 + 0.59016 * m;
    inline for (0..6) |_| {
        g = 0.5 * (g + m / g);
    }
    return ldexpImpl(g, @divExact(e, 2));
}

pub fn sqrtfImpl(x: f32) f32 {
    return @floatCast(sqrtImpl(x));
}

pub fn cbrtImpl(x: f64) f64 {
    if (x == 0.0 or finiteImpl(x) == 0) return x;
    const neg = x < 0.0;
    const ax = fabsImpl(x);
    var e: c_int = 0;
    var m = frexpImpl(ax, &e);
    const rem3 = @mod(e, 3);
    if (rem3 == 1) {
        m *= 2.0;
        e -= 1;
    } else if (rem3 == 2) {
        m *= 4.0;
        e -= 2;
    }
    var g = 0.5 + 0.5 * m;
    inline for (0..8) |_| {
        g = (2.0 * g + m / (g * g)) / 3.0;
    }
    const res = ldexpImpl(g, @divExact(e, 3));
    return if (neg) -res else res;
}

pub fn hypotImpl(x: f64, y: f64) f64 {
    const ax = fabsImpl(x);
    const ay = fabsImpl(y);
    if (finiteImpl(ax) == 0 and isnanImpl(ax) == 0) return ax;
    if (finiteImpl(ay) == 0 and isnanImpl(ay) == 0) return ay;
    if (isnanImpl(ax) != 0 or isnanImpl(ay) != 0) return std.math.nan(f64);
    const hi = if (ax > ay) ax else ay;
    const lo = if (ax > ay) ay else ax;
    if (hi == 0.0) return 0.0;
    const r = lo / hi;
    return hi * sqrtImpl(1.0 + r * r);
}

pub fn hypotfImpl(x: f32, y: f32) f32 {
    return @floatCast(hypotImpl(x, y));
}

pub fn cabsImpl(z: Complex64) f64 {
    return hypotImpl(z.x, z.y);
}

pub fn cabsfImpl(z: Complex32) f32 {
    return hypotfImpl(z.x, z.y);
}

pub fn fmaImpl(x: f64, y: f64, z: f64) f64 {
    // Dekker split for exact product x*y = hi + lo, then sum with z
    if (finiteImpl(x) == 0 or finiteImpl(y) == 0 or finiteImpl(z) == 0) return x * y + z;
    const split: f64 = 134217729.0; // 2^27 + 1
    const p = x * y;
    if (finiteImpl(p) == 0) return p + z;
    const cx = split * x;
    const xh = cx - (cx - x);
    const xl = x - xh;
    const cy = split * y;
    const yh = cy - (cy - y);
    const yl = y - yh;
    const err = ((xh * yh - p) + xh * yl + xl * yh) + xl * yl;
    return (p + z) + err;
}

pub fn fmafImpl(x: f32, y: f32, z: f32) f32 {
    return @floatCast(@as(f64, x) * @as(f64, y) + @as(f64, z));
}

pub fn expImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x > 709.782712893384) {
        g_errno = ERANGE;
        return std.math.inf(f64);
    }
    if (x < -745.1332191019412) {
        g_errno = ERANGE;
        return 0.0;
    }
    const kf = roundImpl(x * INV_LN2);
    const k: c_int = @intFromFloat(kf);
    const r = (x - kf * LN2_HI) - kf * LN2_LO;
    // Degree-13 Taylor polynomial on [-ln2/2, ln2/2] (max error < 2e-17)
    var poly: f64 = 1.0 / 6227020800.0; // 1/13!
    poly = poly * r + 1.0 / 479001600.0;
    poly = poly * r + 1.0 / 39916800.0;
    poly = poly * r + 1.0 / 3628800.0;
    poly = poly * r + 1.0 / 362880.0;
    poly = poly * r + 1.0 / 40320.0;
    poly = poly * r + 1.0 / 5040.0;
    poly = poly * r + 1.0 / 720.0;
    poly = poly * r + 1.0 / 120.0;
    poly = poly * r + 1.0 / 24.0;
    poly = poly * r + 1.0 / 6.0;
    poly = poly * r + 0.5;
    poly = poly * r + 1.0;
    poly = poly * r + 1.0;
    return ldexpImpl(poly, k);
}

pub fn expfImpl(x: f32) f32 {
    return @floatCast(expImpl(x));
}

pub fn exp2Impl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x > 1024.0) return std.math.inf(f64);
    if (x < -1075.0) return 0.0;
    const kf = roundImpl(x);
    const k: c_int = @intFromFloat(kf);
    const frac = x - kf;
    return ldexpImpl(expImpl(frac * LN2), k);
}

pub fn expm1Impl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (fabsImpl(x) < 1e-4) {
        const x2 = x * x;
        return x + x2 * (0.5 + x * (1.0 / 6.0 + x * (1.0 / 24.0 + x * (1.0 / 120.0))));
    }
    return expImpl(x) - 1.0;
}

pub fn logImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x < 0.0) {
        g_errno = EDOM;
        return std.math.nan(f64);
    }
    if (x == 0.0) {
        g_errno = ERANGE;
        return -std.math.inf(f64);
    }
    if (finiteImpl(x) == 0) return x;

    var e: c_int = 0;
    var m = frexpImpl(x, &e); // m in [0.5, 1)
    if (m < SQRT1_2) {
        m *= 2.0;
        e -= 1;
    }
    // m in [sqrt(0.5), sqrt(2)], so |s| <= 0.17157...
    const s = (m - 1.0) / (m + 1.0);
    const s2 = s * s;
    var poly: f64 = 1.0 / 19.0;
    poly = poly * s2 + 1.0 / 17.0;
    poly = poly * s2 + 1.0 / 15.0;
    poly = poly * s2 + 1.0 / 13.0;
    poly = poly * s2 + 1.0 / 11.0;
    poly = poly * s2 + 1.0 / 9.0;
    poly = poly * s2 + 1.0 / 7.0;
    poly = poly * s2 + 1.0 / 5.0;
    poly = poly * s2 + 1.0 / 3.0;
    poly = poly * s2 + 1.0;
    const ef: f64 = @floatFromInt(e);
    return (2.0 * s * poly + ef * LN2_LO) + ef * LN2_HI;
}

pub fn logfImpl(x: f32) f32 {
    return @floatCast(logImpl(x));
}

pub fn log2Impl(x: f64) f64 {
    return logImpl(x) * INV_LN2;
}

pub fn log10Impl(x: f64) f64 {
    return logImpl(x) * LOG10_E;
}

pub fn log10fImpl(x: f32) f32 {
    return @floatCast(log10Impl(x));
}

pub fn log1pImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x < -1.0) {
        g_errno = EDOM;
        return std.math.nan(f64);
    }
    if (x == -1.0) {
        g_errno = ERANGE;
        return -std.math.inf(f64);
    }
    if (fabsImpl(x) < 1e-4) {
        const s = x / (2.0 + x);
        const s2 = s * s;
        return 2.0 * s * (1.0 + s2 * (1.0 / 3.0 + s2 * (1.0 / 5.0 + s2 * (1.0 / 7.0))));
    }
    return logImpl(1.0 + x);
}

pub fn powImpl(x: f64, y: f64) f64 {
    if (y == 0.0 or x == 1.0) return 1.0;
    if (isnanImpl(x) != 0 or isnanImpl(y) != 0) return std.math.nan(f64);

    const y_is_int = (finiteImpl(y) != 0 and truncImpl(y) == y);
    const y_is_odd = y_is_int and (fabsImpl(y) < 9007199254740992.0) and (@rem(@as(i64, @intFromFloat(y)), 2) != 0);

    if (x == -1.0 and finiteImpl(y) == 0) return 1.0;
    if (x == 0.0) {
        if (y < 0.0) return if (y_is_odd) copysignImpl(std.math.inf(f64), x) else std.math.inf(f64);
        return if (y_is_odd) x else 0.0;
    }
    if (finiteImpl(y) == 0) {
        const ax = fabsImpl(x);
        if (ax == 1.0) return 1.0;
        if (y > 0.0) return if (ax > 1.0) std.math.inf(f64) else 0.0;
        return if (ax < 1.0) std.math.inf(f64) else 0.0;
    }
    if (finiteImpl(x) == 0) {
        if (x > 0.0) return if (y > 0.0) std.math.inf(f64) else 0.0;
        if (y > 0.0) return if (y_is_odd) -std.math.inf(f64) else std.math.inf(f64);
        return if (y_is_odd) -0.0 else 0.0;
    }

    if (x < 0.0) {
        if (!y_is_int) {
            g_errno = EDOM;
            return std.math.nan(f64);
        }
        const mag = powImpl(-x, y);
        return if (y_is_odd) -mag else mag;
    }

    // Fast exact path for small integer exponents
    if (y_is_int and fabsImpl(y) <= 64.0) {
        var n: i32 = @intFromFloat(y);
        const neg_exp = n < 0;
        if (neg_exp) n = -n;
        var base = x;
        var res: f64 = 1.0;
        while (n > 0) : (n >>= 1) {
            if ((n & 1) != 0) res *= base;
            if (n > 1) base *= base;
        }
        return if (neg_exp) 1.0 / res else res;
    }

    return expImpl(y * logImpl(x));
}

pub fn powfImpl(x: f32, y: f32) f32 {
    return @floatCast(powImpl(x, y));
}

// Trigonometric core: reduce x = k*(pi/2) + r with |r| <= pi/4
fn trigKernel(x: f64) struct { r: f64, q: u2 } {
    const kf = roundImpl(x * INV_PIO2);
    const r = (x - kf * PIO2_HI) - kf * PIO2_LO;
    const ki: i64 = @intFromFloat(fmodImpl(kf, 4.0));
    const q: u2 = @intCast(@mod(ki, 4));
    return .{ .r = r, .q = q };
}

fn sinPoly(r: f64) f64 {
    const r2 = r * r;
    var p: f64 = -1.0 / 1307674368000.0; // -1/15!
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
    var p: f64 = -1.0 / 87178291200.0; // -1/14!
    p = p * r2 + 1.0 / 479001600.0; // +1/12!
    p = p * r2 - 1.0 / 3628800.0; // -1/10!
    p = p * r2 + 1.0 / 40320.0; // +1/8!
    p = p * r2 - 1.0 / 720.0; // -1/6!
    p = p * r2 + 1.0 / 24.0; // +1/4!
    p = p * r2 - 0.5; // -1/2!
    return 1.0 + r2 * p;
}

pub fn sinImpl(x: f64) f64 {
    if (finiteImpl(x) == 0) return std.math.nan(f64);
    if (x == 0.0) return x;
    const k = trigKernel(x);
    return switch (k.q) {
        0 => sinPoly(k.r),
        1 => cosPoly(k.r),
        2 => -sinPoly(k.r),
        3 => -cosPoly(k.r),
    };
}

pub fn sinfImpl(x: f32) f32 {
    return @floatCast(sinImpl(x));
}

pub fn cosImpl(x: f64) f64 {
    if (finiteImpl(x) == 0) return std.math.nan(f64);
    const k = trigKernel(x);
    return switch (k.q) {
        0 => cosPoly(k.r),
        1 => -sinPoly(k.r),
        2 => -cosPoly(k.r),
        3 => sinPoly(k.r),
    };
}

pub fn cosfImpl(x: f32) f32 {
    return @floatCast(cosImpl(x));
}

pub fn tanImpl(x: f64) f64 {
    if (finiteImpl(x) == 0) return std.math.nan(f64);
    if (x == 0.0) return x;
    const k = trigKernel(x);
    const s = sinPoly(k.r);
    const c = cosPoly(k.r);
    return if ((k.q & 1) == 0) s / c else -c / s;
}

pub fn tanfImpl(x: f32) f32 {
    return @floatCast(tanImpl(x));
}

pub fn atanImpl(x_in: f64) f64 {
    if (isnanImpl(x_in) != 0) return x_in;
    const neg = x_in < 0.0;
    var x = fabsImpl(x_in);
    if (finiteImpl(x) == 0) return if (neg) -PIO2_HI else PIO2_HI;

    var invert = false;
    var shifted = false;
    if (x > 1.0) {
        x = 1.0 / x;
        invert = true;
    }
    // tan(pi/12) = 2 - sqrt(3) ~ 0.2679491924311227
    const tan_pi12: f64 = 0.267949192431122706472553658494127633;
    if (x > tan_pi12) {
        x = (x * SQRT3 - 1.0) / (x + SQRT3);
        shifted = true;
    }

    // |x| <= 0.268 -> alternating series converges to < 1e-16 in 12 terms
    const x2 = x * x;
    var p: f64 = -1.0 / 23.0;
    p = p * x2 + 1.0 / 21.0;
    p = p * x2 - 1.0 / 19.0;
    p = p * x2 + 1.0 / 17.0;
    p = p * x2 - 1.0 / 15.0;
    p = p * x2 + 1.0 / 13.0;
    p = p * x2 - 1.0 / 11.0;
    p = p * x2 + 1.0 / 9.0;
    p = p * x2 - 1.0 / 7.0;
    p = p * x2 + 1.0 / 5.0;
    p = p * x2 - 1.0 / 3.0;
    var res = x + x * x2 * p;

    if (shifted) res += PI / 6.0;
    if (invert) res = PIO2_HI - res + PIO2_LO;
    return if (neg) -res else res;
}

pub fn atanfImpl(x: f32) f32 {
    return @floatCast(atanImpl(x));
}

pub fn atan2Impl(y: f64, x: f64) f64 {
    if (isnanImpl(x) != 0 or isnanImpl(y) != 0) return std.math.nan(f64);
    const y_neg = (f64Bits(y) >> 63) != 0;
    const x_neg = (f64Bits(x) >> 63) != 0;
    if (y == 0.0) {
        if (x_neg) return if (y_neg) -PI else PI;
        return y;
    }
    if (x == 0.0) return if (y_neg) -PIO2_HI else PIO2_HI;
    if (finiteImpl(y) == 0 and finiteImpl(x) == 0) {
        if (x_neg) return if (y_neg) -3.0 * PI / 4.0 else 3.0 * PI / 4.0;
        return if (y_neg) -PI / 4.0 else PI / 4.0;
    }
    const a = atanImpl(y / x);
    if (x > 0.0) return a;
    return if (y >= 0.0) a + PI else a - PI;
}

pub fn atan2fImpl(y: f32, x: f32) f32 {
    return @floatCast(atan2Impl(y, x));
}

pub fn asinImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x < -1.0 or x > 1.0) {
        g_errno = EDOM;
        return std.math.nan(f64);
    }
    if (x == 0.0) return x;
    return atan2Impl(x, sqrtImpl(1.0 - x * x));
}

pub fn asinfImpl(x: f32) f32 {
    return @floatCast(asinImpl(x));
}

pub fn acosImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x < -1.0 or x > 1.0) {
        g_errno = EDOM;
        return std.math.nan(f64);
    }
    return atan2Impl(sqrtImpl(1.0 - x * x), x);
}

pub fn acosfImpl(x: f32) f32 {
    return @floatCast(acosImpl(x));
}

pub fn sinhImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    const ax = fabsImpl(x);
    if (ax < 1e-4) {
        return x * (1.0 + x * x / 6.0);
    }
    if (ax > 709.78) {
        const half = expImpl(ax * 0.5);
        const r = 0.5 * half * half;
        return copysignImpl(r, x);
    }
    const t = expm1Impl(ax);
    const r = 0.5 * (t + t / (t + 1.0));
    return copysignImpl(r, x);
}

pub fn coshImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    const ax = fabsImpl(x);
    if (ax > 709.78) {
        const half = expImpl(ax * 0.5);
        return 0.5 * half * half;
    }
    const e = expImpl(ax);
    return 0.5 * (e + 1.0 / e);
}

pub fn tanhImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    const ax = fabsImpl(x);
    if (ax > 20.0) return copysignImpl(1.0, x);
    if (ax < 1e-4) return x * (1.0 - x * x / 3.0);
    const t = expm1Impl(2.0 * ax);
    return copysignImpl(t / (t + 2.0), x);
}

pub fn erfImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x == 0.0) return x;
    const ax = fabsImpl(x);
    if (ax >= 6.0) return copysignImpl(1.0, x);
    if (ax <= 2.5) {
        // Power series: erf(x) = (2/sqrt(pi)) * sum_{k=0..} (-1)^k * x^(2k+1) / (k! * (2k+1))
        var term = ax;
        var sum = ax;
        const x2 = ax * ax;
        var k: usize = 1;
        while (k < 60) : (k += 1) {
            const kf: f64 = @floatFromInt(k);
            term *= -x2 / kf;
            const add = term / (2.0 * kf + 1.0);
            sum += add;
            if (fabsImpl(add) <= 1e-16 * fabsImpl(sum)) break;
        }
        return copysignImpl(sum * (2.0 / SQRT_PI), x);
    }
    return copysignImpl(1.0 - erfcPositiveLarge(ax), x);
}

fn erfcPositiveLarge(x: f64) f64 {
    // Modified Lentz continued fraction for f = x + (1/2)/(x + 1/(x + (3/2)/...)),
    // then erfc(x) = exp(-x^2) / (sqrt(pi) * f).
    const tiny: f64 = 1e-30;
    var f: f64 = x;
    var c: f64 = x;
    var d: f64 = 0.0;
    var n: usize = 1;
    while (n < 100) : (n += 1) {
        const an: f64 = 0.5 * @as(f64, @floatFromInt(n));
        d = x + an * d;
        if (fabsImpl(d) < tiny) d = tiny;
        c = x + an / c;
        if (fabsImpl(c) < tiny) c = tiny;
        d = 1.0 / d;
        const delta = c * d;
        f *= delta;
        if (fabsImpl(delta - 1.0) < 1e-15) break;
    }
    return expImpl(-x * x) / (SQRT_PI * f);
}

pub fn erfcImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x < 0.0) return 2.0 - erfcImpl(-x);
    if (x > 27.5) return 0.0;
    if (x <= 2.5) return 1.0 - erfImpl(x);
    return erfcPositiveLarge(x);
}

const LANCZOS_G: f64 = 7.0;
const LANCZOS_COEFFS = [_]f64{
    0.99999999999980993,
    676.5203681218851,
    -1259.1392167224028,
    771.32342877765313,
    -176.61502916214059,
    12.507343278686905,
    -0.13857109526572012,
    9.9843695780195716e-6,
    1.5056327351493116e-7,
};

pub fn tgammaImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (x == 0.0) return copysignImpl(std.math.inf(f64), x);
    if (x < 0.0) {
        if (finiteImpl(x) == 0 or truncImpl(x) == x) return std.math.nan(f64);
        return PI / (sinImpl(PI * x) * tgammaImpl(1.0 - x));
    }
    if (finiteImpl(x) == 0) return x;
    if (x > 171.624) {
        g_errno = ERANGE;
        return std.math.inf(f64);
    }
    // Exact fast path for small positive integers
    if (truncImpl(x) == x and x <= 21.0) {
        const n: usize = @intFromFloat(x);
        var acc: f64 = 1.0;
        var k: usize = 2;
        while (k < n) : (k += 1) acc *= @floatFromInt(k);
        return acc;
    }
    const z = x - 1.0;
    var acc = LANCZOS_COEFFS[0];
    for (1..LANCZOS_COEFFS.len) |i| {
        acc += LANCZOS_COEFFS[i] / (z + @as(f64, @floatFromInt(i)));
    }
    const t = z + LANCZOS_G + 0.5;
    return sqrtImpl(2.0 * PI) * powImpl(t, z + 0.5) * expImpl(-t) * acc;
}

pub fn lgammaImpl(x: f64) f64 {
    if (isnanImpl(x) != 0) return x;
    if (finiteImpl(x) == 0) return std.math.inf(f64);
    if (x <= 0.0 and truncImpl(x) == x) return std.math.inf(f64);
    if (x < 0.5) {
        const s = fabsImpl(sinImpl(PI * x));
        return logImpl(PI / s) - lgammaImpl(1.0 - x);
    }
    const z = x - 1.0;
    var acc = LANCZOS_COEFFS[0];
    for (1..LANCZOS_COEFFS.len) |i| {
        acc += LANCZOS_COEFFS[i] / (z + @as(f64, @floatFromInt(i)));
    }
    const t = z + LANCZOS_G + 0.5;
    return 0.5 * logImpl(2.0 * PI) + (z + 0.5) * logImpl(t) - t + logImpl(acc);
}

// ============================================================================
// 8. Formatting & Parsing (vsnprintf_buf, vsnwprintf_buf, vsscanf_buf)
// ============================================================================

const FmtWriter = struct {
    buf: ?[*]u8,
    cap: usize,
    pos: usize = 0,

    fn put(self: *FmtWriter, ch: u8) void {
        if (self.buf) |b| {
            if (self.cap > 0 and self.pos + 1 < self.cap) {
                b[self.pos] = ch;
            }
        }
        self.pos += 1;
    }

    fn putSlice(self: *FmtWriter, s: []const u8) void {
        for (s) |ch| self.put(ch);
    }

    fn pad(self: *FmtWriter, ch: u8, count: usize) void {
        for (0..count) |_| self.put(ch);
    }

    fn finish(self: *FmtWriter) void {
        if (self.buf) |b| {
            if (self.cap > 0) {
                const term_idx: usize = @min(self.pos, self.cap - 1);
                b[term_idx] = 0;
            }
        }
    }
};

fn formatUnsignedDigits(val: u64, base: u32, upper: bool, out: *[68]u8) usize {
    const digs = if (upper) "0123456789ABCDEF" else "0123456789abcdef";
    var tmp: [68]u8 = undefined;
    var n: usize = 0;
    var v = val;
    if (v == 0) {
        out[0] = '0';
        return 1;
    }
    while (v != 0) : (v /= base) {
        tmp[n] = digs[@intCast(v % base)];
        n += 1;
    }
    for (0..n) |i| out[i] = tmp[n - 1 - i];
    return n;
}

fn formatFloatToBuf(val_in: f64, spec: u8, prec_in: i32, alt_form: bool, out: *[128]u8) usize {
    const upper = (spec == 'E' or spec == 'F' or spec == 'G');
    if (isnanImpl(val_in) != 0) {
        const s = if (upper) "NAN" else "nan";
        for (s, 0..) |c, i| out[i] = c;
        return 3;
    }
    if (finiteImpl(val_in) == 0) {
        const s = if (upper) "INF" else "inf";
        for (s, 0..) |c, i| out[i] = c;
        return 3;
    }

    const ax = fabsImpl(val_in);
    var prec: usize = if (prec_in < 0) 6 else @intCast(@min(prec_in, 18));

    var use_exp = (spec == 'e' or spec == 'E');
    var trim_zeros = false;
    var exp10: i32 = 0;

    if (ax != 0.0) {
        exp10 = @intFromFloat(floorImpl(log10Impl(ax)));
    }

    if (spec == 'g' or spec == 'G') {
        const p: i32 = if (prec == 0) 1 else @intCast(prec);
        if (exp10 < -4 or exp10 >= p) {
            use_exp = true;
            prec = @intCast(@max(p - 1, 0));
        } else {
            use_exp = false;
            prec = @intCast(@max(p - 1 - exp10, 0));
        }
        trim_zeros = !alt_form;
    }

    var idx: usize = 0;
    var scaled = ax;
    if (use_exp) {
        if (ax != 0.0) {
            scaled = ax / powImpl(10.0, @floatFromInt(exp10));
            if (scaled >= 10.0) {
                scaled /= 10.0;
                exp10 += 1;
            } else if (scaled < 1.0) {
                scaled *= 10.0;
                exp10 -= 1;
            }
        }
    }

    // Round at `prec` decimal digits
    var scale10: f64 = 1.0;
    for (0..prec) |_| scale10 *= 10.0;
    const rounded = floorImpl(scaled * scale10 + 0.5);

    var int_part_f = floorImpl(rounded / scale10);
    var frac_part_f = rounded - int_part_f * scale10;
    if (use_exp and int_part_f >= 10.0) {
        int_part_f = 1.0;
        frac_part_f = 0.0;
        exp10 += 1;
    }

    // Render integer part
    if (int_part_f < 1.8446744e19) {
        const iv: u64 = @intFromFloat(int_part_f);
        var ibuf: [68]u8 = undefined;
        const ilen = formatUnsignedDigits(iv, 10, false, &ibuf);
        for (0..ilen) |k| {
            out[idx] = ibuf[k];
            idx += 1;
        }
    } else {
        // Very large f64 in %f: fall back to scientific digits
        const e_big: i32 = @intFromFloat(floorImpl(log10Impl(int_part_f)));
        const mant = int_part_f / powImpl(10.0, @floatFromInt(e_big));
        const mv: u64 = @intFromFloat(mant * 1e15);
        var mbuf: [68]u8 = undefined;
        const mlen = formatUnsignedDigits(mv, 10, false, &mbuf);
        for (0..@min(mlen, 16)) |k| {
            out[idx] = mbuf[k];
            idx += 1;
        }
        var zc: i32 = e_big - @as(i32, @intCast(@min(mlen, 16))) + 1;
        while (zc > 0 and idx < 96) : (zc -= 1) {
            out[idx] = '0';
            idx += 1;
        }
    }

    // Render fractional part
    if (prec > 0 or alt_form) {
        var frac_digits: [24]u8 = @splat('0');
        var fv: u64 = @intFromFloat(frac_part_f);
        var k: usize = prec;
        while (k > 0) {
            k -= 1;
            frac_digits[k] = @intCast('0' + (fv % 10));
            fv /= 10;
        }
        var eff_prec = prec;
        if (trim_zeros) {
            while (eff_prec > 0 and frac_digits[eff_prec - 1] == '0') eff_prec -= 1;
        }
        if (eff_prec > 0 or alt_form) {
            out[idx] = '.';
            idx += 1;
            for (0..eff_prec) |fi| {
                out[idx] = frac_digits[fi];
                idx += 1;
            }
        }
    }

    if (use_exp) {
        out[idx] = if (upper) 'E' else 'e';
        idx += 1;
        if (exp10 < 0) {
            out[idx] = '-';
            exp10 = -exp10;
        } else {
            out[idx] = '+';
        }
        idx += 1;
        if (exp10 >= 100) {
            out[idx] = @intCast('0' + @divTrunc(exp10, 100));
            idx += 1;
            exp10 = @rem(exp10, 100);
        }
        out[idx] = @intCast('0' + @divTrunc(exp10, 10));
        idx += 1;
        out[idx] = @intCast('0' + @rem(exp10, 10));
        idx += 1;
    }

    return idx;
}

const LengthMod = enum { none, hh, h, l, ll, z };

// Zig 0.17.1 disables std.builtin.VaList on x86_64-windows with LLVM backend.
// On Win64, va_list is a flat byte pointer to 8-byte argument slots (with register
// varargs spilled into the caller-allocated 32-byte shadow space).
pub const use_win64_va = (builtin.cpu.arch == .x86_64 and builtin.os.tag == .windows);
pub const CrtVaList = if (use_win64_va) ?[*]u8 else std.builtin.VaList;

inline fn vaNext(comptime T: type, ap: *CrtVaList) T {
    if (use_win64_va) {
        var val: T = undefined;
        const dst: [*]u8 = @ptrCast(&val);
        if (ap.*) |p| {
            for (0..@sizeOf(T)) |k| dst[k] = p[k];
            ap.* = p + 8;
        } else {
            for (0..@sizeOf(T)) |k| dst[k] = 0;
        }
        return val;
    } else {
        return @cVaArg(ap, T);
    }
}

pub fn vsnprintfBuf(buf: ?[*]u8, cap: usize, fmt: [*:0]const u8, ap_in: *CrtVaList) callconv(.c) c_int {
    var w = FmtWriter{ .buf = buf, .cap = cap };
    var i: usize = 0;

    while (fmt[i] != 0) {
        if (fmt[i] != '%') {
            w.put(fmt[i]);
            i += 1;
            continue;
        }
        i += 1;
        if (fmt[i] == '%') {
            w.put('%');
            i += 1;
            continue;
        }

        // Flags
        var flag_left = false;
        var flag_plus = false;
        var flag_space = false;
        var flag_alt = false;
        var flag_zero = false;
        while (true) {
            switch (fmt[i]) {
                '-' => flag_left = true,
                '+' => flag_plus = true,
                ' ' => flag_space = true,
                '#' => flag_alt = true,
                '0' => flag_zero = true,
                else => break,
            }
            i += 1;
        }
        if (flag_left) flag_zero = false;

        // Width
        var width: usize = 0;
        if (fmt[i] == '*') {
            i += 1;
            const wv = vaNext(c_int, ap_in);
            if (wv < 0) {
                flag_left = true;
                flag_zero = false;
                width = @intCast(-wv);
            } else {
                width = @intCast(wv);
            }
        } else {
            while (fmt[i] >= '0' and fmt[i] <= '9') : (i += 1) {
                width = width * 10 + (fmt[i] - '0');
            }
        }

        // Precision
        var prec: i32 = -1;
        if (fmt[i] == '.') {
            i += 1;
            if (fmt[i] == '*') {
                i += 1;
                prec = vaNext(c_int, ap_in);
                if (prec < 0) prec = -1;
            } else {
                prec = 0;
                while (fmt[i] >= '0' and fmt[i] <= '9') : (i += 1) {
                    prec = prec * 10 + @as(i32, fmt[i] - '0');
                }
            }
        }

        // Length modifier
        var lmod: LengthMod = .none;
        if (fmt[i] == 'h') {
            i += 1;
            if (fmt[i] == 'h') {
                i += 1;
                lmod = .hh;
            } else {
                lmod = .h;
            }
        } else if (fmt[i] == 'l') {
            i += 1;
            if (fmt[i] == 'l') {
                i += 1;
                lmod = .ll;
            } else {
                lmod = .l;
            }
        } else if (fmt[i] == 'z' or fmt[i] == 't') {
            i += 1;
            lmod = .z;
        } else if (fmt[i] == 'j') {
            i += 1;
            lmod = .ll;
        } else if (fmt[i] == 'I') {
            i += 1;
            if (fmt[i] == '6' and fmt[i + 1] == '4') {
                i += 2;
                lmod = .ll;
            } else if (fmt[i] == '3' and fmt[i + 1] == '2') {
                i += 2;
                lmod = .none;
            } else {
                lmod = .z;
            }
        }

        const spec = fmt[i];
        if (spec == 0) break;
        i += 1;

        switch (spec) {
            'd', 'i' => {
                const sv: i64 = switch (lmod) {
                    .ll => vaNext(i64, ap_in),
                    .l => @intCast(vaNext(c_long, ap_in)),
                    .z => @intCast(vaNext(isize, ap_in)),
                    .hh => @as(i8, @truncate(vaNext(c_int, ap_in))),
                    .h => @as(i16, @truncate(vaNext(c_int, ap_in))),
                    .none => @intCast(vaNext(c_int, ap_in)),
                };
                var sign_ch: u8 = 0;
                var mag: u64 = 0;
                if (sv < 0) {
                    sign_ch = '-';
                    mag = 0 -% @as(u64, @bitCast(sv));
                } else {
                    mag = @intCast(sv);
                    if (flag_plus) sign_ch = '+' else if (flag_space) sign_ch = ' ';
                }
                var dbuf: [68]u8 = undefined;
                const dlen: usize = if (mag == 0 and prec == 0) 0 else formatUnsignedDigits(mag, 10, false, &dbuf);
                const prec_zeros: usize = if (prec > 0 and @as(usize, @intCast(prec)) > dlen) @as(usize, @intCast(prec)) - dlen else 0;
                const sign_len: usize = if (sign_ch != 0) 1 else 0;
                const total = sign_len + prec_zeros + dlen;
                const pad_len: usize = if (width > total) width - total else 0;
                const use_zero_pad = flag_zero and prec < 0;

                if (!flag_left and !use_zero_pad) w.pad(' ', pad_len);
                if (sign_ch != 0) w.put(sign_ch);
                if (!flag_left and use_zero_pad) w.pad('0', pad_len);
                w.pad('0', prec_zeros);
                w.putSlice(dbuf[0..dlen]);
                if (flag_left) w.pad(' ', pad_len);
            },
            'u', 'x', 'X', 'o', 'p' => {
                const is_ptr = (spec == 'p');
                const uv: u64 = if (is_ptr)
                    @intFromPtr(vaNext(?*const anyopaque, ap_in))
                else switch (lmod) {
                    .ll => vaNext(u64, ap_in),
                    .l => @intCast(vaNext(c_ulong, ap_in)),
                    .z => @intCast(vaNext(usize, ap_in)),
                    .hh => @as(u8, @truncate(vaNext(c_uint, ap_in))),
                    .h => @as(u16, @truncate(vaNext(c_uint, ap_in))),
                    .none => @intCast(vaNext(c_uint, ap_in)),
                };
                const base: u32 = switch (spec) {
                    'o' => 8,
                    'x', 'X', 'p' => 16,
                    else => 10,
                };
                const upper = (spec == 'X');
                var dbuf: [68]u8 = undefined;
                const dlen: usize = if (uv == 0 and prec == 0 and !is_ptr) 0 else formatUnsignedDigits(uv, base, upper, &dbuf);

                var prefix: []const u8 = "";
                if (is_ptr) {
                    prefix = "0x";
                } else if (flag_alt and uv != 0) {
                    if (spec == 'x') prefix = "0x" else if (spec == 'X') prefix = "0X" else if (spec == 'o') prefix = "0";
                }
                const eff_prec: usize = if (is_ptr and prec < 0) @sizeOf(usize) * 2 else if (prec > 0) @intCast(prec) else 0;
                const prec_zeros: usize = if (eff_prec > dlen) eff_prec - dlen else 0;
                const total = prefix.len + prec_zeros + dlen;
                const pad_len: usize = if (width > total) width - total else 0;
                const use_zero_pad = flag_zero and prec < 0;

                if (!flag_left and !use_zero_pad) w.pad(' ', pad_len);
                w.putSlice(prefix);
                if (!flag_left and use_zero_pad) w.pad('0', pad_len);
                w.pad('0', prec_zeros);
                w.putSlice(dbuf[0..dlen]);
                if (flag_left) w.pad(' ', pad_len);
            },
            'c' => {
                const ch: u8 = @truncate(@as(u32, @bitCast(vaNext(c_int, ap_in))));
                const pad_len: usize = if (width > 1) width - 1 else 0;
                if (!flag_left) w.pad(' ', pad_len);
                w.put(ch);
                if (flag_left) w.pad(' ', pad_len);
            },
            's' => {
                const raw = vaNext(?[*:0]const u8, ap_in);
                const s: [*:0]const u8 = raw orelse "(null)";
                const max_len: usize = if (prec >= 0) @intCast(prec) else std.math.maxInt(usize);
                const slen = strnlenImpl(@ptrCast(s), max_len);
                const pad_len: usize = if (width > slen) width - slen else 0;
                if (!flag_left) w.pad(' ', pad_len);
                for (0..slen) |k| w.put(s[k]);
                if (flag_left) w.pad(' ', pad_len);
            },
            'S' => {
                const raw = vaNext(?[*:0]const u16, ap_in);
                if (raw) |ws| {
                    const max_len: usize = if (prec >= 0) @intCast(prec) else std.math.maxInt(usize);
                    const slen = wcsnlenImpl(@ptrCast(ws), max_len);
                    const pad_len: usize = if (width > slen) width - slen else 0;
                    if (!flag_left) w.pad(' ', pad_len);
                    for (0..slen) |k| w.put(if (ws[k] < 128) @truncate(ws[k]) else '?');
                    if (flag_left) w.pad(' ', pad_len);
                } else {
                    w.putSlice("(null)");
                }
            },
            'f', 'F', 'e', 'E', 'g', 'G' => {
                const fv = vaNext(f64, ap_in);
                const is_neg = (f64Bits(fv) >> 63) != 0 and isnanImpl(fv) == 0;
                var sign_ch: u8 = 0;
                if (is_neg) sign_ch = '-' else if (flag_plus) sign_ch = '+' else if (flag_space) sign_ch = ' ';
                var fbuf: [128]u8 = undefined;
                const flen = formatFloatToBuf(fv, spec, prec, flag_alt, &fbuf);
                const sign_len: usize = if (sign_ch != 0) 1 else 0;
                const total = sign_len + flen;
                const pad_len: usize = if (width > total) width - total else 0;
                const use_zero_pad = flag_zero and finiteImpl(fv) != 0;

                if (!flag_left and !use_zero_pad) w.pad(' ', pad_len);
                if (sign_ch != 0) w.put(sign_ch);
                if (!flag_left and use_zero_pad) w.pad('0', pad_len);
                w.putSlice(fbuf[0..flen]);
                if (flag_left) w.pad(' ', pad_len);
            },
            'n' => {
                const p = vaNext(?*c_int, ap_in);
                if (p) |out| out.* = @intCast(w.pos);
            },
            else => {
                w.put('%');
                w.put(spec);
            },
        }
    }

    w.finish();
    return @intCast(w.pos);
}

pub fn vsnwprintfBuf(buf: ?[*]u16, cap: usize, fmt: [*:0]const u16, ap_in: *CrtVaList) callconv(.c) c_int {
    // Convert wide format string to narrow and format into temporary buffer;
    // handle wide %s directly by expanding %s -> %S for narrow engine.
    var nfmt: [512]u8 = undefined;
    var ni: usize = 0;
    var wi: usize = 0;
    var in_spec = false;
    while (fmt[wi] != 0 and ni + 2 < nfmt.len) : (wi += 1) {
        const wc = fmt[wi];
        var ch: u8 = if (wc < 128) @truncate(wc) else '?';
        if (!in_spec) {
            if (ch == '%') in_spec = true;
        } else {
            if (ch == '%') {
                in_spec = false;
            } else if (ch == 's') {
                ch = 'S'; // In wide printf, %s expects wide wchar_t* string!
                in_spec = false;
            } else if (ch == 'S') {
                ch = 's'; // %S in wide printf expects narrow char* string!
                in_spec = false;
            } else if ((ch >= 'a' and ch <= 'z' and ch != 'h' and ch != 'l' and ch != 'z' and ch != 't' and ch != 'j') or
                (ch >= 'A' and ch <= 'Z' and ch != 'I'))
            {
                in_spec = false;
            }
        }
        nfmt[ni] = ch;
        ni += 1;
    }
    nfmt[ni] = 0;

    var narrow_out: [1024]u8 = undefined;
    const written = vsnprintfBuf(&narrow_out, narrow_out.len, @ptrCast(&nfmt), ap_in);
    if (written < 0) return written;
    const count: usize = @intCast(written);
    if (buf) |dst| {
        if (cap > 0) {
            const copy_n: usize = @min(@min(count, narrow_out.len - 1), cap - 1);
            for (0..copy_n) |k| dst[k] = narrow_out[k];
            dst[copy_n] = 0;
        }
    }
    return written;
}

pub fn vsscanfBuf(str: [*:0]const u8, fmt: [*:0]const u8, ap_in: *CrtVaList) callconv(.c) c_int {
    var si: usize = 0;
    var fi: usize = 0;
    var assigned: c_int = 0;

    while (fmt[fi] != 0) {
        if (isspaceImpl(fmt[fi]) != 0) {
            while (isspaceImpl(fmt[fi]) != 0) : (fi += 1) {}
            while (isspaceImpl(str[si]) != 0) : (si += 1) {}
            continue;
        }
        if (fmt[fi] != '%') {
            if (str[si] != fmt[fi]) break;
            si += 1;
            fi += 1;
            continue;
        }
        fi += 1;
        if (fmt[fi] == '%') {
            if (str[si] != '%') break;
            si += 1;
            fi += 1;
            continue;
        }

        var suppress = false;
        if (fmt[fi] == '*') {
            suppress = true;
            fi += 1;
        }

        var width: usize = 0;
        while (fmt[fi] >= '0' and fmt[fi] <= '9') : (fi += 1) {
            width = width * 10 + (fmt[fi] - '0');
        }

        var lmod: LengthMod = .none;
        if (fmt[fi] == 'h') {
            fi += 1;
            if (fmt[fi] == 'h') {
                fi += 1;
                lmod = .hh;
            } else lmod = .h;
        } else if (fmt[fi] == 'l') {
            fi += 1;
            if (fmt[fi] == 'l') {
                fi += 1;
                lmod = .ll;
            } else lmod = .l;
        } else if (fmt[fi] == 'z') {
            fi += 1;
            lmod = .z;
        }

        const spec = fmt[fi];
        if (spec == 0) break;
        fi += 1;

        if (spec == 'n') {
            if (!suppress) {
                const p = vaNext(*c_int, ap_in);
                p.* = @intCast(si);
            }
            continue;
        }

        if (spec != 'c') {
            while (isspaceImpl(str[si]) != 0) : (si += 1) {}
        }
        if (str[si] == 0) {
            return if (assigned == 0) -1 else assigned;
        }

        switch (spec) {
            'd', 'i', 'u', 'x', 'X', 'o', 'p' => {
                const max_w: usize = if (width > 0) @min(width, 127) else 127;
                var tok: [128]u8 = undefined;
                var ti: usize = 0;
                while (ti < max_w and str[si + ti] != 0 and isspaceImpl(str[si + ti]) == 0) : (ti += 1) {
                    tok[ti] = str[si + ti];
                }
                tok[ti] = 0;
                const base: c_int = switch (spec) {
                    'd', 'u' => 10,
                    'x', 'X', 'p' => 16,
                    'o' => 8,
                    else => 0,
                };
                var endp: ?[*:0]const u8 = null;
                if (spec == 'd' or spec == 'i') {
                    const v = strtollImpl(@ptrCast(&tok), &endp, base);
                    const consumed = if (endp) |ep| @intFromPtr(ep) - @intFromPtr(&tok[0]) else 0;
                    if (consumed == 0) return assigned;
                    si += consumed;
                    if (!suppress) {
                        switch (lmod) {
                            .ll => (vaNext(*i64, ap_in)).* = v,
                            .l => (vaNext(*c_long, ap_in)).* = @truncate(v),
                            .z => (vaNext(*isize, ap_in)).* = @truncate(v),
                            .h => (vaNext(*i16, ap_in)).* = @truncate(v),
                            .hh => (vaNext(*i8, ap_in)).* = @truncate(v),
                            .none => (vaNext(*c_int, ap_in)).* = @truncate(v),
                        }
                        assigned += 1;
                    }
                } else {
                    const v = strtoullImpl(@ptrCast(&tok), &endp, base);
                    const consumed = if (endp) |ep| @intFromPtr(ep) - @intFromPtr(&tok[0]) else 0;
                    if (consumed == 0) return assigned;
                    si += consumed;
                    if (!suppress) {
                        if (spec == 'p') {
                            (vaNext(*?*anyopaque, ap_in)).* = @ptrFromInt(@as(usize, @truncate(v)));
                        } else switch (lmod) {
                            .ll => (vaNext(*u64, ap_in)).* = v,
                            .l => (vaNext(*c_ulong, ap_in)).* = @truncate(v),
                            .z => (vaNext(*usize, ap_in)).* = @truncate(v),
                            .h => (vaNext(*u16, ap_in)).* = @truncate(v),
                            .hh => (vaNext(*u8, ap_in)).* = @truncate(v),
                            .none => (vaNext(*c_uint, ap_in)).* = @truncate(v),
                        }
                        assigned += 1;
                    }
                }
            },
            'f', 'e', 'E', 'g', 'G' => {
                const max_w: usize = if (width > 0) @min(width, 127) else 127;
                var tok: [128]u8 = undefined;
                var ti: usize = 0;
                while (ti < max_w and str[si + ti] != 0 and isspaceImpl(str[si + ti]) == 0) : (ti += 1) {
                    tok[ti] = str[si + ti];
                }
                tok[ti] = 0;
                var endp: ?[*:0]const u8 = null;
                const v = strtodImpl(@ptrCast(&tok), &endp);
                const consumed = if (endp) |ep| @intFromPtr(ep) - @intFromPtr(&tok[0]) else 0;
                if (consumed == 0) return assigned;
                si += consumed;
                if (!suppress) {
                    if (lmod == .l or lmod == .ll) {
                        (vaNext(*f64, ap_in)).* = v;
                    } else {
                        (vaNext(*f32, ap_in)).* = @floatCast(v);
                    }
                    assigned += 1;
                }
            },
            's' => {
                const max_w: usize = if (width > 0) width else std.math.maxInt(usize);
                const dst: ?[*]u8 = if (suppress) null else vaNext([*]u8, ap_in);
                var count: usize = 0;
                while (count < max_w and str[si] != 0 and isspaceImpl(str[si]) == 0) : ({
                    si += 1;
                    count += 1;
                }) {
                    if (dst) |d| d[count] = str[si];
                }
                if (count == 0) return assigned;
                if (dst) |d| d[count] = 0;
                if (!suppress) assigned += 1;
            },
            'c' => {
                const count: usize = if (width > 0) width else 1;
                const dst: ?[*]u8 = if (suppress) null else vaNext([*]u8, ap_in);
                var k: usize = 0;
                while (k < count and str[si] != 0) : ({
                    si += 1;
                    k += 1;
                }) {
                    if (dst) |d| d[k] = str[si];
                }
                if (k < count) return assigned;
                if (!suppress) assigned += 1;
            },
            else => break,
        }
    }

    return assigned;
}

pub fn vsnprintfC(buf: ?[*]u8, cap: usize, fmt: [*:0]const u8, ap_in: CrtVaList) callconv(.c) c_int {
    var ap = ap_in;
    return vsnprintfBuf(buf, cap, fmt, &ap);
}

pub fn vsprintfC(buf: [*]u8, fmt: [*:0]const u8, ap_in: CrtVaList) callconv(.c) c_int {
    var ap = ap_in;
    return vsnprintfBuf(buf, std.math.maxInt(usize) / 2, fmt, &ap);
}

pub fn vsprintfSC(buf: ?[*]u8, cap: usize, fmt: ?[*:0]const u8, ap_in: CrtVaList) callconv(.c) c_int {
    if (buf == null or cap == 0 or fmt == null) {
        g_errno = EINVAL;
        return -1;
    }
    var ap = ap_in;
    return vsnprintfBuf(buf, cap, fmt.?, &ap);
}

pub fn vsnwprintfC(buf: ?[*]u16, cap: usize, fmt: [*:0]const u16, ap_in: CrtVaList) callconv(.c) c_int {
    var ap = ap_in;
    return vsnwprintfBuf(buf, cap, fmt, &ap);
}

pub fn vsscanfC(str: [*:0]const u8, fmt: [*:0]const u8, ap_in: CrtVaList) callconv(.c) c_int {
    var ap = ap_in;
    return vsscanfBuf(str, fmt, &ap);
}

pub fn vprintfC(fmt: [*:0]const u8, ap_in: CrtVaList) callconv(.c) c_int {
    var tmp: [1024]u8 = undefined;
    var ap = ap_in;
    const n = vsnprintfBuf(&tmp, tmp.len, fmt, &ap);
    if (n > 0) {
        const w: usize = @min(@as(usize, @intCast(n)), tmp.len - 1);
        _ = fwriteImpl(&tmp, 1, w, &g_std_files[1]);
    }
    return n;
}

pub fn vfprintfC(stream: ?*CrtFile, fmt: [*:0]const u8, ap_in: CrtVaList) callconv(.c) c_int {
    var tmp: [1024]u8 = undefined;
    var ap = ap_in;
    const n = vsnprintfBuf(&tmp, tmp.len, fmt, &ap);
    if (n > 0) {
        const w: usize = @min(@as(usize, @intCast(n)), tmp.len - 1);
        _ = fwriteImpl(&tmp, 1, w, stream);
    }
    return n;
}

// Target-portable variadic entry points (Win64 uses 3-instruction shadow-space spill tail jumps)
pub const snprintfEntry = if (use_win64_va) struct {
    fn f() callconv(.naked) void {
        asm volatile (
            \\movq %%r9, 32(%%rsp)
            \\leaq 32(%%rsp), %%r9
            \\jmp %[target:P]
            :
            : [target] "X" (&vsnprintfC),
        );
    }
}.f else struct {
    fn f(buf: ?[*]u8, cap: usize, fmt: [*:0]const u8, ...) callconv(.c) c_int {
        var ap = @cVaStart();
        defer @cVaEnd(&ap);
        return vsnprintfBuf(buf, cap, fmt, &ap);
    }
}.f;

pub const sprintfEntry = if (use_win64_va) struct {
    fn f() callconv(.naked) void {
        asm volatile (
            \\movq %%r8, 24(%%rsp)
            \\movq %%r9, 32(%%rsp)
            \\leaq 24(%%rsp), %%r8
            \\jmp %[target:P]
            :
            : [target] "X" (&vsprintfC),
        );
    }
}.f else struct {
    fn f(buf: [*]u8, fmt: [*:0]const u8, ...) callconv(.c) c_int {
        var ap = @cVaStart();
        defer @cVaEnd(&ap);
        return vsnprintfBuf(buf, std.math.maxInt(usize) / 2, fmt, &ap);
    }
}.f;

pub const sprintfSEntry = if (use_win64_va) struct {
    fn f() callconv(.naked) void {
        asm volatile (
            \\movq %%r9, 32(%%rsp)
            \\leaq 32(%%rsp), %%r9
            \\jmp %[target:P]
            :
            : [target] "X" (&vsprintfSC),
        );
    }
}.f else struct {
    fn f(buf: ?[*]u8, cap: usize, fmt: ?[*:0]const u8, ...) callconv(.c) c_int {
        if (buf == null or cap == 0 or fmt == null) {
            g_errno = EINVAL;
            return -1;
        }
        var ap = @cVaStart();
        defer @cVaEnd(&ap);
        return vsnprintfBuf(buf, cap, fmt.?, &ap);
    }
}.f;

pub const snwprintfEntry = if (use_win64_va) struct {
    fn f() callconv(.naked) void {
        asm volatile (
            \\movq %%r9, 32(%%rsp)
            \\leaq 32(%%rsp), %%r9
            \\jmp %[target:P]
            :
            : [target] "X" (&vsnwprintfC),
        );
    }
}.f else struct {
    fn f(buf: ?[*]u16, cap: usize, fmt: [*:0]const u16, ...) callconv(.c) c_int {
        var ap = @cVaStart();
        defer @cVaEnd(&ap);
        return vsnwprintfBuf(buf, cap, fmt, &ap);
    }
}.f;

pub const sscanfEntry = if (use_win64_va) struct {
    fn f() callconv(.naked) void {
        asm volatile (
            \\movq %%r8, 24(%%rsp)
            \\movq %%r9, 32(%%rsp)
            \\leaq 24(%%rsp), %%r8
            \\jmp %[target:P]
            :
            : [target] "X" (&vsscanfC),
        );
    }
}.f else struct {
    fn f(str: [*:0]const u8, fmt: [*:0]const u8, ...) callconv(.c) c_int {
        var ap = @cVaStart();
        defer @cVaEnd(&ap);
        return vsscanfBuf(str, fmt, &ap);
    }
}.f;

pub const printfEntry = if (use_win64_va) struct {
    fn f() callconv(.naked) void {
        asm volatile (
            \\movq %%rdx, 16(%%rsp)
            \\movq %%r8, 24(%%rsp)
            \\movq %%r9, 32(%%rsp)
            \\leaq 16(%%rsp), %%rdx
            \\jmp %[target:P]
            :
            : [target] "X" (&vprintfC),
        );
    }
}.f else struct {
    fn f(fmt: [*:0]const u8, ...) callconv(.c) c_int {
        var ap = @cVaStart();
        defer @cVaEnd(&ap);
        return vprintfC(fmt, ap);
    }
}.f;

pub const fprintfEntry = if (use_win64_va) struct {
    fn f() callconv(.naked) void {
        asm volatile (
            \\movq %%r8, 24(%%rsp)
            \\movq %%r9, 32(%%rsp)
            \\leaq 24(%%rsp), %%r8
            \\jmp %[target:P]
            :
            : [target] "X" (&vfprintfC),
        );
    }
}.f else struct {
    fn f(stream: ?*CrtFile, fmt: [*:0]const u8, ...) callconv(.c) c_int {
        var ap = @cVaStart();
        defer @cVaEnd(&ap);
        return vfprintfC(stream, fmt, ap);
    }
}.f;

// ============================================================================
// 9. Buffered FILE* & Low-Level POSIX/MSVC FD Table (In-Memory Virtual FS)
// ============================================================================

pub const SEEK_SET: c_int = 0;
pub const SEEK_CUR: c_int = 1;
pub const SEEK_END: c_int = 2;
pub const EOF: c_int = -1;

pub const O_RDONLY: c_int = 0x0000;
pub const O_WRONLY: c_int = 0x0001;
pub const O_RDWR: c_int = 0x0002;
pub const O_APPEND: c_int = 0x0008;
pub const O_CREAT: c_int = 0x0100;
pub const O_TRUNC: c_int = 0x0200;
pub const O_EXCL: c_int = 0x0400;
pub const O_BINARY: c_int = 0x8000;

pub const S_IFREG: u16 = 0x8000;
pub const S_IREAD: u16 = 0x0100;
pub const S_IWRITE: u16 = 0x0080;

pub const Stat64 = extern struct {
    st_dev: u32 = 0,
    st_ino: u16 = 0,
    st_mode: u16 = 0,
    st_nlink: i16 = 1,
    st_uid: i16 = 0,
    st_gid: i16 = 0,
    st_rdev: u32 = 0,
    st_size: i64 = 0,
    st_atime: i64 = 0,
    st_mtime: i64 = 0,
    st_ctime: i64 = 0,
};

pub const CrtFile = extern struct {
    ptr: ?[*]u8 = null,
    cnt: c_int = 0,
    base: ?[*]u8 = null,
    flag: c_int = 0,
    file: c_int = -1,
    charbuf: c_int = 0,
    bufsiz: c_int = 0,
    tmpfname: ?[*:0]u8 = null,
};

const FILE_FLAG_READ: c_int = 0x01;
const FILE_FLAG_WRITE: c_int = 0x02;
const FILE_FLAG_EOF: c_int = 0x10;
const FILE_FLAG_ERR: c_int = 0x20;
const FILE_FLAG_UNGET: c_int = 0x40;
const FILE_FLAG_INUSE: c_int = 0x80;
const FILE_FLAG_APPEND: c_int = 0x100;

const MAX_VFILES: usize = 32;
const MAX_FDS: usize = 64;
const MAX_FILES: usize = 48;

const VFile = struct {
    in_use: bool = false,
    is_tmp: bool = false,
    name: [260]u8 = @splat(0),
    data: ?[*]u8 = null,
    len: usize = 0,
    cap: usize = 0,
    refcount: u32 = 0,
    mtime: i64 = 1767225600,
};

const FdEntry = struct {
    in_use: bool = false,
    is_std: bool = false,
    vfile_idx: usize = 0,
    pos: i64 = 0,
    oflags: c_int = 0,
};

var g_io_lock: SpinLock = .{};
var g_vfiles: [MAX_VFILES]VFile = @splat(.{});
var g_fds: [MAX_FDS]FdEntry = initStdFds();
var g_std_files: [3]CrtFile = .{
    .{ .flag = FILE_FLAG_READ | FILE_FLAG_INUSE, .file = 0 },
    .{ .flag = FILE_FLAG_WRITE | FILE_FLAG_INUSE, .file = 1 },
    .{ .flag = FILE_FLAG_WRITE | FILE_FLAG_INUSE, .file = 2 },
};
var g_file_pool: [MAX_FILES]CrtFile = @splat(.{});
var g_stdout_ring: [1024]u8 = @splat(0);
var g_stdout_ring_pos: usize = 0;
var g_tmp_counter: u32 = 0;

fn initStdFds() [MAX_FDS]FdEntry {
    var fds: [MAX_FDS]FdEntry = @splat(.{});
    fds[0] = .{ .in_use = true, .is_std = true, .oflags = O_RDONLY };
    fds[1] = .{ .in_use = true, .is_std = true, .oflags = O_WRONLY };
    fds[2] = .{ .in_use = true, .is_std = true, .oflags = O_WRONLY };
    return fds;
}

pub fn iobFuncImpl() [*]CrtFile {
    return &g_std_files;
}

pub fn acrtIobFuncImpl(idx: c_uint) ?*CrtFile {
    if (idx >= 3) return null;
    return &g_std_files[idx];
}

fn findVFileLocked(name: [*:0]const u8) ?usize {
    for (&g_vfiles, 0..) |*vf, idx| {
        if (vf.in_use and !vf.is_tmp and strcmpImpl(@ptrCast(&vf.name), name) == 0) {
            return idx;
        }
    }
    return null;
}

fn allocVFileLocked(name: [*:0]const u8, is_tmp: bool) ?usize {
    for (&g_vfiles, 0..) |*vf, idx| {
        if (!vf.in_use) {
            vf.* = .{ .in_use = true, .is_tmp = is_tmp, .mtime = time64Impl(null) };
            const len = @min(strlenImpl(name), vf.name.len - 1);
            for (0..len) |k| vf.name[k] = name[k];
            vf.name[len] = 0;
            return idx;
        }
    }
    return null;
}

fn allocFdLocked() ?usize {
    var i: usize = 3;
    while (i < MAX_FDS) : (i += 1) {
        if (!g_fds[i].in_use) return i;
    }
    return null;
}

pub fn openImpl(path: [*:0]const u8, oflags: c_int, _: c_int) c_int {
    g_io_lock.lock();
    defer g_io_lock.unlock();

    var vf_idx = findVFileLocked(path);
    if (vf_idx != null and (oflags & O_CREAT) != 0 and (oflags & O_EXCL) != 0) {
        g_errno = EEXIST;
        return -1;
    }
    if (vf_idx == null) {
        if ((oflags & O_CREAT) == 0) {
            g_errno = ENOENT;
            return -1;
        }
        vf_idx = allocVFileLocked(path, false) orelse {
            g_errno = ENFILE;
            return -1;
        };
    }

    const fd = allocFdLocked() orelse {
        g_errno = EMFILE;
        return -1;
    };

    const vf = &g_vfiles[vf_idx.?];
    if ((oflags & O_TRUNC) != 0) {
        vf.len = 0;
        vf.mtime = time64Impl(null);
    }
    vf.refcount += 1;

    g_fds[fd] = .{
        .in_use = true,
        .is_std = false,
        .vfile_idx = vf_idx.?,
        .pos = if ((oflags & O_APPEND) != 0) @intCast(vf.len) else 0,
        .oflags = oflags,
    };
    return @intCast(fd);
}

pub fn closeImpl(fd: c_int) c_int {
    if (fd < 0 or fd >= MAX_FDS) {
        g_errno = EBADF;
        return -1;
    }
    g_io_lock.lock();
    defer g_io_lock.unlock();
    const ufd: usize = @intCast(fd);
    if (!g_fds[ufd].in_use) {
        g_errno = EBADF;
        return -1;
    }
    if (g_fds[ufd].is_std) return 0;
    const vf = &g_vfiles[g_fds[ufd].vfile_idx];
    if (vf.refcount > 0) vf.refcount -= 1;
    if (vf.is_tmp and vf.refcount == 0) {
        if (vf.data) |d| freeImpl(d);
        vf.* = .{};
    }
    g_fds[ufd] = .{};
    return 0;
}

pub fn readImpl(fd: c_int, buf: ?*anyopaque, count: c_uint) c_int {
    if (fd < 0 or fd >= MAX_FDS) {
        g_errno = EBADF;
        return -1;
    }
    const dst: [*]u8 = @ptrCast(buf orelse {
        g_errno = EINVAL;
        return -1;
    });
    g_io_lock.lock();
    defer g_io_lock.unlock();
    const ufd: usize = @intCast(fd);
    if (!g_fds[ufd].in_use) {
        g_errno = EBADF;
        return -1;
    }
    if (g_fds[ufd].is_std) return 0; // stdin EOF in headless virtual mode
    const vf = &g_vfiles[g_fds[ufd].vfile_idx];
    const pos: usize = if (g_fds[ufd].pos < 0) 0 else @intCast(g_fds[ufd].pos);
    if (pos >= vf.len) return 0;
    const avail: usize = vf.len - pos;
    const n: usize = @min(avail, @as(usize, count));
    if (n > 0) {
        if (vf.data) |src| {
            _ = memcpyImpl(dst, src + pos, n);
        }
        g_fds[ufd].pos += @intCast(n);
    }
    return @intCast(n);
}

pub fn writeImpl(fd: c_int, buf: ?*const anyopaque, count: c_uint) c_int {
    if (fd < 0 or fd >= MAX_FDS) {
        g_errno = EBADF;
        return -1;
    }
    const src: [*]const u8 = @ptrCast(buf orelse {
        g_errno = EINVAL;
        return -1;
    });
    g_io_lock.lock();
    defer g_io_lock.unlock();
    const ufd: usize = @intCast(fd);
    if (!g_fds[ufd].in_use) {
        g_errno = EBADF;
        return -1;
    }
    if (g_fds[ufd].is_std) {
        for (0..count) |k| {
            g_stdout_ring[g_stdout_ring_pos % g_stdout_ring.len] = src[k];
            g_stdout_ring_pos +%= 1;
        }
        return @intCast(count);
    }
    const vf = &g_vfiles[g_fds[ufd].vfile_idx];
    if ((g_fds[ufd].oflags & O_APPEND) != 0) {
        g_fds[ufd].pos = @intCast(vf.len);
    }
    const pos: usize = if (g_fds[ufd].pos < 0) 0 else @intCast(g_fds[ufd].pos);
    const need: usize = pos + @as(usize, count);
    if (need > vf.cap) {
        var new_cap: usize = if (vf.cap == 0) 256 else vf.cap;
        while (new_cap < need) new_cap *= 2;
        const new_ptr: ?[*]u8 = @ptrCast(reallocImpl(vf.data, new_cap));
        if (new_ptr == null) {
            g_errno = ENOSPC;
            return -1;
        }
        if (new_cap > vf.cap) {
            _ = memsetImpl(new_ptr.? + vf.cap, 0, new_cap - vf.cap);
        }
        vf.data = new_ptr;
        vf.cap = new_cap;
    }
    if (count > 0) {
        _ = memcpyImpl(vf.data.? + pos, src, count);
        g_fds[ufd].pos += @intCast(count);
        if (need > vf.len) vf.len = need;
        vf.mtime = time64Impl(null);
    }
    return @intCast(count);
}

pub fn lseek64Impl(fd: c_int, offset: i64, origin: c_int) i64 {
    if (fd < 0 or fd >= MAX_FDS) {
        g_errno = EBADF;
        return -1;
    }
    g_io_lock.lock();
    defer g_io_lock.unlock();
    const ufd: usize = @intCast(fd);
    if (!g_fds[ufd].in_use) {
        g_errno = EBADF;
        return -1;
    }
    if (g_fds[ufd].is_std) {
        g_errno = ESPIPE;
        return -1;
    }
    const vf = &g_vfiles[g_fds[ufd].vfile_idx];
    const base_pos: i64 = switch (origin) {
        SEEK_SET => 0,
        SEEK_CUR => g_fds[ufd].pos,
        SEEK_END => @intCast(vf.len),
        else => {
            g_errno = EINVAL;
            return -1;
        },
    };
    const next_pos = base_pos + offset;
    if (next_pos < 0) {
        g_errno = EINVAL;
        return -1;
    }
    g_fds[ufd].pos = next_pos;
    return next_pos;
}

pub fn lseekImpl(fd: c_int, offset: c_long, origin: c_int) c_long {
    const r = lseek64Impl(fd, @intCast(offset), origin);
    if (r < 0) return -1;
    return @intCast(r);
}

pub fn eofFdImpl(fd: c_int) c_int {
    if (fd < 0 or fd >= MAX_FDS) {
        g_errno = EBADF;
        return -1;
    }
    g_io_lock.lock();
    defer g_io_lock.unlock();
    const ufd: usize = @intCast(fd);
    if (!g_fds[ufd].in_use) {
        g_errno = EBADF;
        return -1;
    }
    if (g_fds[ufd].is_std) return 1;
    const vf = &g_vfiles[g_fds[ufd].vfile_idx];
    return if (g_fds[ufd].pos >= @as(i64, @intCast(vf.len))) 1 else 0;
}

pub fn isattyImpl(fd: c_int) c_int {
    return if (fd >= 0 and fd <= 2) 1 else 0;
}

pub fn dupImpl(fd: c_int) c_int {
    if (fd < 0 or fd >= MAX_FDS) {
        g_errno = EBADF;
        return -1;
    }
    g_io_lock.lock();
    defer g_io_lock.unlock();
    const ufd: usize = @intCast(fd);
    if (!g_fds[ufd].in_use) {
        g_errno = EBADF;
        return -1;
    }
    const new_fd = allocFdLocked() orelse {
        g_errno = EMFILE;
        return -1;
    };
    g_fds[new_fd] = g_fds[ufd];
    if (!g_fds[ufd].is_std) {
        g_vfiles[g_fds[ufd].vfile_idx].refcount += 1;
    }
    return @intCast(new_fd);
}

pub fn stat64Impl(path: [*:0]const u8, st: ?*Stat64) c_int {
    const out = st orelse {
        g_errno = EINVAL;
        return -1;
    };
    g_io_lock.lock();
    defer g_io_lock.unlock();
    const idx = findVFileLocked(path) orelse {
        g_errno = ENOENT;
        return -1;
    };
    const vf = &g_vfiles[idx];
    out.* = .{
        .st_ino = @intCast(idx + 1),
        .st_mode = S_IFREG | S_IREAD | S_IWRITE,
        .st_nlink = 1,
        .st_size = @intCast(vf.len),
        .st_atime = vf.mtime,
        .st_mtime = vf.mtime,
        .st_ctime = vf.mtime,
    };
    return 0;
}

pub fn fstat64Impl(fd: c_int, st: ?*Stat64) c_int {
    const out = st orelse {
        g_errno = EINVAL;
        return -1;
    };
    if (fd < 0 or fd >= MAX_FDS) {
        g_errno = EBADF;
        return -1;
    }
    g_io_lock.lock();
    defer g_io_lock.unlock();
    const ufd: usize = @intCast(fd);
    if (!g_fds[ufd].in_use) {
        g_errno = EBADF;
        return -1;
    }
    if (g_fds[ufd].is_std) {
        out.* = .{ .st_mode = 0x2000 | S_IREAD | S_IWRITE, .st_nlink = 1 };
        return 0;
    }
    const idx = g_fds[ufd].vfile_idx;
    const vf = &g_vfiles[idx];
    out.* = .{
        .st_ino = @intCast(idx + 1),
        .st_mode = S_IFREG | S_IREAD | S_IWRITE,
        .st_nlink = 1,
        .st_size = @intCast(vf.len),
        .st_atime = vf.mtime,
        .st_mtime = vf.mtime,
        .st_ctime = vf.mtime,
    };
    return 0;
}

fn parseModeFlags(mode: [*:0]const u8) struct { oflags: c_int, fflags: c_int, ok: bool } {
    var oflags: c_int = 0;
    var fflags: c_int = FILE_FLAG_INUSE;
    switch (mode[0]) {
        'r' => {
            oflags = O_RDONLY;
            fflags |= FILE_FLAG_READ;
        },
        'w' => {
            oflags = O_WRONLY | O_CREAT | O_TRUNC;
            fflags |= FILE_FLAG_WRITE;
        },
        'a' => {
            oflags = O_WRONLY | O_CREAT | O_APPEND;
            fflags |= FILE_FLAG_WRITE | FILE_FLAG_APPEND;
        },
        else => return .{ .oflags = 0, .fflags = 0, .ok = false },
    }
    var i: usize = 1;
    while (mode[i] != 0) : (i += 1) {
        if (mode[i] == '+') {
            oflags = (oflags & ~(O_RDONLY | O_WRONLY)) | O_RDWR;
            fflags |= FILE_FLAG_READ | FILE_FLAG_WRITE;
        } else if (mode[i] == 'b') {
            oflags |= O_BINARY;
        }
    }
    return .{ .oflags = oflags, .fflags = fflags, .ok = true };
}

fn allocFileSlot(fd: c_int, fflags: c_int) ?*CrtFile {
    g_io_lock.lock();
    defer g_io_lock.unlock();
    for (&g_file_pool) |*f| {
        if ((f.flag & FILE_FLAG_INUSE) == 0) {
            f.* = .{ .flag = fflags, .file = fd };
            return f;
        }
    }
    return null;
}

pub fn fopenImpl(path: ?[*:0]const u8, mode: ?[*:0]const u8) ?*CrtFile {
    const p = path orelse {
        g_errno = EINVAL;
        return null;
    };
    const m = mode orelse {
        g_errno = EINVAL;
        return null;
    };
    const parsed = parseModeFlags(m);
    if (!parsed.ok) {
        g_errno = EINVAL;
        return null;
    }
    const fd = openImpl(p, parsed.oflags, 0o666);
    if (fd < 0) return null;
    const f = allocFileSlot(fd, parsed.fflags) orelse {
        _ = closeImpl(fd);
        g_errno = EMFILE;
        return null;
    };
    return f;
}

pub fn fopenSImpl(out: ?*?*CrtFile, path: ?[*:0]const u8, mode: ?[*:0]const u8) c_int {
    const p_out = out orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    p_out.* = null;
    const f = fopenImpl(path, mode) orelse return if (g_errno != 0) g_errno else ENOENT;
    p_out.* = f;
    return 0;
}

pub fn wfopenImpl(path: ?[*:0]const u16, mode: ?[*:0]const u16) ?*CrtFile {
    const wp = path orelse {
        g_errno = EINVAL;
        return null;
    };
    const wm = mode orelse {
        g_errno = EINVAL;
        return null;
    };
    var np: [260]u8 = undefined;
    var nm: [32]u8 = undefined;
    _ = wideToNarrowTemp(wp, &np);
    _ = wideToNarrowTemp(wm, &nm);
    return fopenImpl(@ptrCast(&np), @ptrCast(&nm));
}

pub fn tmpfileImpl() ?*CrtFile {
    g_io_lock.lock();
    g_tmp_counter +%= 1;
    const id = g_tmp_counter;
    var name: [32]u8 = @splat(0);
    _ = strcpyImpl(&name, "__tmp_");
    _ = ui64toaImpl(id, @as([*]u8, &name) + 6, 10);
    const vf_idx = allocVFileLocked(@ptrCast(&name), true) orelse {
        g_io_lock.unlock();
        g_errno = ENFILE;
        return null;
    };
    const fd = allocFdLocked() orelse {
        g_vfiles[vf_idx] = .{};
        g_io_lock.unlock();
        g_errno = EMFILE;
        return null;
    };
    g_vfiles[vf_idx].refcount = 1;
    g_fds[fd] = .{
        .in_use = true,
        .is_std = false,
        .vfile_idx = vf_idx,
        .pos = 0,
        .oflags = O_RDWR | O_BINARY,
    };
    g_io_lock.unlock();
    return allocFileSlot(@intCast(fd), FILE_FLAG_INUSE | FILE_FLAG_READ | FILE_FLAG_WRITE);
}

pub fn fcloseImpl(stream: ?*CrtFile) c_int {
    const f = stream orelse {
        g_errno = EINVAL;
        return EOF;
    };
    if ((f.flag & FILE_FLAG_INUSE) == 0) return EOF;
    const fd = f.file;
    const rc = closeImpl(fd);
    if (fd >= 3) {
        g_io_lock.lock();
        f.* = .{};
        g_io_lock.unlock();
    }
    return if (rc == 0) 0 else EOF;
}

pub fn filenoImpl(stream: ?*CrtFile) c_int {
    const f = stream orelse {
        g_errno = EINVAL;
        return -1;
    };
    return f.file;
}

pub fn feofImpl(stream: ?*CrtFile) c_int {
    const f = stream orelse return 0;
    return if ((f.flag & FILE_FLAG_EOF) != 0) 1 else 0;
}

pub fn ferrorImpl(stream: ?*CrtFile) c_int {
    const f = stream orelse return 0;
    return if ((f.flag & FILE_FLAG_ERR) != 0) 1 else 0;
}

pub fn clearerrImpl(stream: ?*CrtFile) void {
    const f = stream orelse return;
    f.flag &= ~(FILE_FLAG_EOF | FILE_FLAG_ERR);
}

pub fn fflushImpl(stream: ?*CrtFile) c_int {
    _ = stream;
    return 0;
}

pub fn setvbufImpl(stream: ?*CrtFile, buf: ?[*]u8, mode: c_int, size: usize) c_int {
    const f = stream orelse {
        g_errno = EINVAL;
        return -1;
    };
    _ = mode;
    f.base = buf;
    f.bufsiz = @intCast(@min(size, std.math.maxInt(c_int)));
    return 0;
}

pub fn freadImpl(ptr: ?*anyopaque, size: usize, nmemb: usize, stream: ?*CrtFile) usize {
    const f = stream orelse return 0;
    if (size == 0 or nmemb == 0) return 0;
    const dst: [*]u8 = @ptrCast(ptr orelse return 0);
    const total = std.math.mul(usize, size, nmemb) catch return 0;
    var read_bytes: usize = 0;

    if ((f.flag & FILE_FLAG_UNGET) != 0) {
        dst[0] = @truncate(@as(u32, @bitCast(f.charbuf)));
        f.flag &= ~FILE_FLAG_UNGET;
        read_bytes = 1;
    }

    if (read_bytes < total) {
        const rem = total - read_bytes;
        const r = readImpl(f.file, dst + read_bytes, @intCast(@min(rem, std.math.maxInt(c_uint))));
        if (r < 0) {
            f.flag |= FILE_FLAG_ERR;
        } else {
            read_bytes += @intCast(r);
            if (read_bytes < total) f.flag |= FILE_FLAG_EOF;
        }
    }
    return read_bytes / size;
}

pub fn fwriteImpl(ptr: ?*const anyopaque, size: usize, nmemb: usize, stream: ?*CrtFile) usize {
    const f = stream orelse return 0;
    if (size == 0 or nmemb == 0) return 0;
    const src: [*]const u8 = @ptrCast(ptr orelse return 0);
    const total = std.math.mul(usize, size, nmemb) catch return 0;
    const w = writeImpl(f.file, src, @intCast(@min(total, std.math.maxInt(c_uint))));
    if (w < 0) {
        f.flag |= FILE_FLAG_ERR;
        return 0;
    }
    return @as(usize, @intCast(w)) / size;
}

pub fn fseeki64Impl(stream: ?*CrtFile, offset: i64, origin: c_int) c_int {
    const f = stream orelse {
        g_errno = EINVAL;
        return -1;
    };
    var adj = offset;
    if (origin == SEEK_CUR and (f.flag & FILE_FLAG_UNGET) != 0) {
        adj -= 1;
    }
    f.flag &= ~(FILE_FLAG_EOF | FILE_FLAG_UNGET);
    return if (lseek64Impl(f.file, adj, origin) >= 0) 0 else -1;
}

pub fn fseekImpl(stream: ?*CrtFile, offset: c_long, origin: c_int) c_int {
    return fseeki64Impl(stream, @intCast(offset), origin);
}

pub fn ftelli64Impl(stream: ?*CrtFile) i64 {
    const f = stream orelse {
        g_errno = EINVAL;
        return -1;
    };
    const pos = lseek64Impl(f.file, 0, SEEK_CUR);
    if (pos < 0) return -1;
    return if ((f.flag & FILE_FLAG_UNGET) != 0 and pos > 0) pos - 1 else pos;
}

pub fn ftellImpl(stream: ?*CrtFile) c_long {
    const r = ftelli64Impl(stream);
    if (r < 0) return -1;
    return @intCast(r);
}

pub fn rewindImpl(stream: ?*CrtFile) void {
    const f = stream orelse return;
    _ = fseeki64Impl(f, 0, SEEK_SET);
    clearerrImpl(f);
}

pub fn fgetcImpl(stream: ?*CrtFile) c_int {
    const f = stream orelse return EOF;
    if ((f.flag & FILE_FLAG_UNGET) != 0) {
        f.flag &= ~FILE_FLAG_UNGET;
        return f.charbuf & 0xFF;
    }
    var b: u8 = 0;
    if (freadImpl(&b, 1, 1, f) != 1) return EOF;
    return @intCast(b);
}

pub fn fputcImpl(ch: c_int, stream: ?*CrtFile) c_int {
    const f = stream orelse return EOF;
    const b: u8 = @truncate(@as(u32, @bitCast(ch)));
    if (fwriteImpl(&b, 1, 1, f) != 1) return EOF;
    return @intCast(b);
}

pub fn ungetcImpl(ch: c_int, stream: ?*CrtFile) c_int {
    const f = stream orelse return EOF;
    if (ch == EOF) return EOF;
    f.charbuf = ch & 0xFF;
    f.flag |= FILE_FLAG_UNGET;
    f.flag &= ~FILE_FLAG_EOF;
    return f.charbuf;
}

pub fn fgetsImpl(buf: ?[*]u8, n: c_int, stream: ?*CrtFile) ?[*]u8 {
    const dst = buf orelse return null;
    if (n <= 0) return null;
    const limit: usize = @intCast(n - 1);
    var i: usize = 0;
    while (i < limit) {
        const ch = fgetcImpl(stream);
        if (ch == EOF) {
            if (i == 0) return null;
            break;
        }
        dst[i] = @truncate(@as(u32, @bitCast(ch)));
        i += 1;
        if (ch == '\n') break;
    }
    dst[i] = 0;
    return dst;
}

pub fn fputsImpl(s: ?[*:0]const u8, stream: ?*CrtFile) c_int {
    const src = s orelse return EOF;
    const len = strlenImpl(src);
    if (len == 0) return 0;
    return if (fwriteImpl(@ptrCast(src), 1, len, stream) == len) 0 else EOF;
}

pub fn putsImpl(s: ?[*:0]const u8) c_int {
    if (fputsImpl(s, &g_std_files[1]) == EOF) return EOF;
    return if (fputcImpl('\n', &g_std_files[1]) == EOF) EOF else 0;
}

// ============================================================================
// 10. Time (Gregorian Calendar, strftime) & Locale
// ============================================================================

pub const Tm = extern struct {
    tm_sec: c_int = 0,
    tm_min: c_int = 0,
    tm_hour: c_int = 0,
    tm_mday: c_int = 1,
    tm_mon: c_int = 0,
    tm_year: c_int = 70,
    tm_wday: c_int = 4,
    tm_yday: c_int = 0,
    tm_isdst: c_int = 0,
};

var g_clock_ticks: std.atomic.Value(u32) = std.atomic.Value(u32).init(100);
var g_epoch_offset: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
const BASE_EPOCH_2026: i64 = 1767225600; // 2026-01-01 00:00:00 UTC

pub fn time64Impl(out: ?*i64) i64 {
    const off = g_epoch_offset.fetchAdd(1, .monotonic);
    const t = BASE_EPOCH_2026 + @as(i64, off);
    if (out) |p| p.* = t;
    return t;
}

pub fn clockImpl() c_long {
    const t = g_clock_ticks.fetchAdd(1, .monotonic);
    return @intCast(t);
}

pub fn difftimeImpl(t1: i64, t0: i64) f64 {
    return @floatFromInt(t1 - t0);
}

fn isLeapYear(y: i64) bool {
    return (@mod(y, 4) == 0 and @mod(y, 100) != 0) or (@mod(y, 400) == 0);
}

fn daysFromCivil(y_in: i64, m: i64, d: i64) i64 {
    const y = y_in - @as(i64, if (m <= 2) 1 else 0);
    const era = @divFloor(y, 400);
    const yoe: u64 = @intCast(y - era * 400);
    const mp: u64 = @intCast(m + (if (m > 2) @as(i64, -3) else @as(i64, 9)));
    const doy: u64 = (153 * mp + 2) / 5 + @as(u64, @intCast(d)) - 1;
    const doe: u64 = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + @as(i64, @intCast(doe)) - 719468;
}

fn civilFromDays(z_in: i64) struct { y: i64, m: i32, d: i32, yday: i32 } {
    const z = z_in + 719468;
    const era = @divFloor(z, 146097);
    const doe: u64 = @intCast(z - era * 146097);
    const yoe: u64 = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    var y: i64 = @as(i64, @intCast(yoe)) + era * 400;
    const doy: u64 = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const mp: u64 = (5 * doy + 2) / 153;
    const d: i32 = @intCast(doy - (153 * mp + 2) / 5 + 1);
    const m: i32 = @intCast(if (mp < 10) mp + 3 else mp - 9);
    if (m <= 2) y += 1;

    const jan1 = daysFromCivil(y, 1, 1);
    const yday: i32 = @intCast(z_in - jan1);
    return .{ .y = y, .m = m, .d = d, .yday = yday };
}

var g_tm_static: Tm = .{};

pub fn gmtime64SImpl(out: ?*Tm, tptr: ?*const i64) c_int {
    const tm = out orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    const tp = tptr orelse {
        g_errno = EINVAL;
        return EINVAL;
    };
    const secs = tp.*;
    const days = @divFloor(secs, 86400);
    const rem: i32 = @intCast(@mod(secs, 86400));
    const civ = civilFromDays(days);
    const wday: i32 = @intCast(@mod(days + 4, 7)); // 1970-01-01 was Thursday (4)
    tm.* = .{
        .tm_sec = @rem(rem, 60),
        .tm_min = @rem(@divTrunc(rem, 60), 60),
        .tm_hour = @divTrunc(rem, 3600),
        .tm_mday = civ.d,
        .tm_mon = civ.m - 1,
        .tm_year = @intCast(civ.y - 1900),
        .tm_wday = wday,
        .tm_yday = civ.yday,
        .tm_isdst = 0,
    };
    return 0;
}

pub fn gmtime64Impl(tptr: ?*const i64) ?*Tm {
    if (gmtime64SImpl(&g_tm_static, tptr) != 0) return null;
    return &g_tm_static;
}

pub fn localtime64SImpl(out: ?*Tm, tptr: ?*const i64) c_int {
    return gmtime64SImpl(out, tptr);
}

pub fn localtime64Impl(tptr: ?*const i64) ?*Tm {
    return gmtime64Impl(tptr);
}

pub fn mktime64Impl(tm_in: ?*Tm) i64 {
    const tm = tm_in orelse {
        g_errno = EINVAL;
        return -1;
    };
    // Normalize month overflow
    const raw_mon: i64 = tm.tm_mon;
    const year_adj = @divFloor(raw_mon, 12);
    const norm_mon = @mod(raw_mon, 12) + 1;
    const year: i64 = @as(i64, tm.tm_year) + 1900 + year_adj;

    const base_days = daysFromCivil(year, norm_mon, 1) + (@as(i64, tm.tm_mday) - 1);
    const total = base_days * 86400 +
        @as(i64, tm.tm_hour) * 3600 +
        @as(i64, tm.tm_min) * 60 +
        @as(i64, tm.tm_sec);
    _ = gmtime64SImpl(tm, &total);
    return total;
}

const WEEKDAY_SHORT = [_][]const u8{ "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" };
const WEEKDAY_LONG = [_][]const u8{ "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" };
const MONTH_SHORT = [_][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
const MONTH_LONG = [_][]const u8{
    "January",   "February", "March",    "April",
    "May",       "June",     "July",     "August",
    "September", "October",  "November", "December",
};

fn appendDecPad(dst: [*]u8, max_len: usize, pos: *usize, val: i32, digits: usize, pad_ch: u8) bool {
    var v: u32 = if (val < 0) @intCast(-val) else @intCast(val);
    var tmp: [12]u8 = @splat(pad_ch);
    var k: usize = digits;
    while (k > 0) {
        k -= 1;
        tmp[k] = @intCast('0' + (v % 10));
        v /= 10;
        if (v == 0 and pad_ch == ' ') break;
    }
    if (pos.* + digits >= max_len) return false;
    for (0..digits) |i| {
        dst[pos.*] = tmp[i];
        pos.* += 1;
    }
    return true;
}

fn appendSlice(dst: [*]u8, max_len: usize, pos: *usize, s: []const u8) bool {
    if (pos.* + s.len >= max_len) return false;
    for (s) |c| {
        dst[pos.*] = c;
        pos.* += 1;
    }
    return true;
}

pub fn strftimeImpl(dst: [*]u8, max_len: usize, fmt: [*:0]const u8, tm: *const Tm) usize {
    if (max_len == 0) return 0;
    var pos: usize = 0;
    var i: usize = 0;
    const year: i32 = tm.tm_year + 1900;
    const mon_idx: usize = @intCast(@mod(tm.tm_mon, 12));
    const wday_idx: usize = @intCast(@mod(tm.tm_wday, 7));

    while (fmt[i] != 0) : (i += 1) {
        if (fmt[i] != '%') {
            if (pos + 1 >= max_len) return 0;
            dst[pos] = fmt[i];
            pos += 1;
            continue;
        }
        i += 1;
        const spec = fmt[i];
        if (spec == 0) break;
        const ok = switch (spec) {
            '%' => appendSlice(dst, max_len, &pos, "%"),
            'n' => appendSlice(dst, max_len, &pos, "\n"),
            't' => appendSlice(dst, max_len, &pos, "\t"),
            'Y' => appendDecPad(dst, max_len, &pos, year, 4, '0'),
            'y' => appendDecPad(dst, max_len, &pos, @mod(year, 100), 2, '0'),
            'm' => appendDecPad(dst, max_len, &pos, tm.tm_mon + 1, 2, '0'),
            'd' => appendDecPad(dst, max_len, &pos, tm.tm_mday, 2, '0'),
            'e' => appendDecPad(dst, max_len, &pos, tm.tm_mday, 2, ' '),
            'H' => appendDecPad(dst, max_len, &pos, tm.tm_hour, 2, '0'),
            'I' => blk: {
                const h12 = @mod(tm.tm_hour, 12);
                break :blk appendDecPad(dst, max_len, &pos, if (h12 == 0) 12 else h12, 2, '0');
            },
            'M' => appendDecPad(dst, max_len, &pos, tm.tm_min, 2, '0'),
            'S' => appendDecPad(dst, max_len, &pos, tm.tm_sec, 2, '0'),
            'p' => appendSlice(dst, max_len, &pos, if (tm.tm_hour < 12) "AM" else "PM"),
            'a' => appendSlice(dst, max_len, &pos, WEEKDAY_SHORT[wday_idx]),
            'A' => appendSlice(dst, max_len, &pos, WEEKDAY_LONG[wday_idx]),
            'b', 'h' => appendSlice(dst, max_len, &pos, MONTH_SHORT[mon_idx]),
            'B' => appendSlice(dst, max_len, &pos, MONTH_LONG[mon_idx]),
            'j' => appendDecPad(dst, max_len, &pos, tm.tm_yday + 1, 3, '0'),
            'w' => appendDecPad(dst, max_len, &pos, @intCast(wday_idx), 1, '0'),
            'u' => appendDecPad(dst, max_len, &pos, if (wday_idx == 0) 7 else @intCast(wday_idx), 1, '0'),
            'Z' => appendSlice(dst, max_len, &pos, "UTC"),
            'z' => appendSlice(dst, max_len, &pos, "+0000"),
            'F' => appendDecPad(dst, max_len, &pos, year, 4, '0') and
                appendSlice(dst, max_len, &pos, "-") and
                appendDecPad(dst, max_len, &pos, tm.tm_mon + 1, 2, '0') and
                appendSlice(dst, max_len, &pos, "-") and
                appendDecPad(dst, max_len, &pos, tm.tm_mday, 2, '0'),
            'T', 'X' => appendDecPad(dst, max_len, &pos, tm.tm_hour, 2, '0') and
                appendSlice(dst, max_len, &pos, ":") and
                appendDecPad(dst, max_len, &pos, tm.tm_min, 2, '0') and
                appendSlice(dst, max_len, &pos, ":") and
                appendDecPad(dst, max_len, &pos, tm.tm_sec, 2, '0'),
            'R' => appendDecPad(dst, max_len, &pos, tm.tm_hour, 2, '0') and
                appendSlice(dst, max_len, &pos, ":") and
                appendDecPad(dst, max_len, &pos, tm.tm_min, 2, '0'),
            'D', 'x' => appendDecPad(dst, max_len, &pos, tm.tm_mon + 1, 2, '0') and
                appendSlice(dst, max_len, &pos, "/") and
                appendDecPad(dst, max_len, &pos, tm.tm_mday, 2, '0') and
                appendSlice(dst, max_len, &pos, "/") and
                appendDecPad(dst, max_len, &pos, @mod(year, 100), 2, '0'),
            else => true,
        };
        if (!ok) return 0;
    }
    dst[pos] = 0;
    return pos;
}

// Locale
pub const LConv = extern struct {
    decimal_point: [*:0]const u8 = ".",
    thousands_sep: [*:0]const u8 = "",
    grouping: [*:0]const u8 = "",
    int_curr_symbol: [*:0]const u8 = "",
    currency_symbol: [*:0]const u8 = "",
    mon_decimal_point: [*:0]const u8 = "",
    mon_thousands_sep: [*:0]const u8 = "",
    mon_grouping: [*:0]const u8 = "",
    positive_sign: [*:0]const u8 = "",
    negative_sign: [*:0]const u8 = "",
    int_frac_digits: i8 = 127,
    frac_digits: i8 = 127,
    p_cs_precedes: i8 = 127,
    p_sep_by_space: i8 = 127,
    n_cs_precedes: i8 = 127,
    n_sep_by_space: i8 = 127,
    p_sign_posn: i8 = 127,
    n_sign_posn: i8 = 127,
};

var g_lconv: LConv = .{};
var g_locale_buf: [64]u8 = initLocaleBuf();

fn initLocaleBuf() [64]u8 {
    var b: [64]u8 = @splat(0);
    b[0] = 'C';
    return b;
}

pub fn setlocaleImpl(category: c_int, locale: ?[*:0]const u8) ?[*:0]const u8 {
    _ = category;
    const loc = locale orelse return @ptrCast(&g_locale_buf);
    if (loc[0] == 0 or strcmpImpl(loc, "C") == 0 or strcmpImpl(loc, "POSIX") == 0) {
        g_locale_buf[0] = 'C';
        g_locale_buf[1] = 0;
        return @ptrCast(&g_locale_buf);
    }
    const len = strlenImpl(loc);
    if (len < g_locale_buf.len) {
        _ = memcpyImpl(&g_locale_buf, @ptrCast(loc), len + 1);
        return @ptrCast(&g_locale_buf);
    }
    return null;
}

pub fn localeconvImpl() *LConv {
    return &g_lconv;
}

// ============================================================================
// 11. Inline-Asm setjmp / longjmp (x86_64 Win64 & SysV, x86, aarch64)
// ============================================================================

pub const JmpBuf = extern struct {
    data: [32]u64 align(16) = @splat(0),
};

pub fn setjmpNaked() callconv(.naked) void {
    if (builtin.cpu.arch == .x86_64 and builtin.os.tag == .windows) {
        // Win64 ABI: env = rcx (optional frame in rdx ignored)
        asm volatile (
            \\movq %%rbx, 0(%%rcx)
            \\movq %%rbp, 8(%%rcx)
            \\movq %%rdi, 16(%%rcx)
            \\movq %%rsi, 24(%%rcx)
            \\movq %%r12, 32(%%rcx)
            \\movq %%r13, 40(%%rcx)
            \\movq %%r14, 48(%%rcx)
            \\movq %%r15, 56(%%rcx)
            \\leaq 8(%%rsp), %%rax
            \\movq %%rax, 64(%%rcx)
            \\movq (%%rsp), %%rax
            \\movq %%rax, 72(%%rcx)
            \\movups %%xmm6, 80(%%rcx)
            \\movups %%xmm7, 96(%%rcx)
            \\movups %%xmm8, 112(%%rcx)
            \\movups %%xmm9, 128(%%rcx)
            \\movups %%xmm10, 144(%%rcx)
            \\movups %%xmm11, 160(%%rcx)
            \\movups %%xmm12, 176(%%rcx)
            \\movups %%xmm13, 192(%%rcx)
            \\movups %%xmm14, 208(%%rcx)
            \\movups %%xmm15, 224(%%rcx)
            \\xorl %%eax, %%eax
            \\ret
        );
    } else if (builtin.cpu.arch == .x86_64) {
        // SysV x86_64 ABI: env = rdi
        asm volatile (
            \\movq %%rbx, 0(%%rdi)
            \\movq %%rbp, 8(%%rdi)
            \\movq %%r12, 16(%%rdi)
            \\movq %%r13, 24(%%rdi)
            \\movq %%r14, 32(%%rdi)
            \\movq %%r15, 40(%%rdi)
            \\leaq 8(%%rsp), %%rax
            \\movq %%rax, 48(%%rdi)
            \\movq (%%rsp), %%rax
            \\movq %%rax, 56(%%rdi)
            \\xorl %%eax, %%eax
            \\ret
        );
    } else if (builtin.cpu.arch == .x86) {
        // i386 cdecl: 4(%esp) = env
        asm volatile (
            \\movl 4(%%esp), %%ecx
            \\movl %%ebx, 0(%%ecx)
            \\movl %%ebp, 4(%%ecx)
            \\movl %%esi, 8(%%ecx)
            \\movl %%edi, 12(%%ecx)
            \\leal 4(%%esp), %%eax
            \\movl %%eax, 16(%%ecx)
            \\movl (%%esp), %%eax
            \\movl %%eax, 20(%%ecx)
            \\xorl %%eax, %%eax
            \\ret
        );
    } else if (builtin.cpu.arch == .aarch64) {
        // AAPCS64 (both Windows & Linux): x0 = env
        asm volatile (
            \\stp x19, x20, [x0, #0]
            \\stp x21, x22, [x0, #16]
            \\stp x23, x24, [x0, #32]
            \\stp x25, x26, [x0, #48]
            \\stp x27, x28, [x0, #64]
            \\stp x29, x30, [x0, #80]
            \\mov x9, sp
            \\str x9, [x0, #96]
            \\stp d8, d9, [x0, #104]
            \\stp d10, d11, [x0, #120]
            \\stp d12, d13, [x0, #136]
            \\stp d14, d15, [x0, #152]
            \\mov w0, #0
            \\ret
        );
    } else {
        @compileError("Unsupported architecture for setjmp");
    }
}

pub fn longjmpNaked() callconv(.naked) void {
    if (builtin.cpu.arch == .x86_64 and builtin.os.tag == .windows) {
        // Win64 ABI: env = rcx, val = edx
        asm volatile (
            \\movl %%edx, %%eax
            \\testl %%eax, %%eax
            \\jnz 1f
            \\movl $1, %%eax
            \\1:
            \\movq 0(%%rcx), %%rbx
            \\movq 8(%%rcx), %%rbp
            \\movq 16(%%rcx), %%rdi
            \\movq 24(%%rcx), %%rsi
            \\movq 32(%%rcx), %%r12
            \\movq 40(%%rcx), %%r13
            \\movq 48(%%rcx), %%r14
            \\movq 56(%%rcx), %%r15
            \\movups 80(%%rcx), %%xmm6
            \\movups 96(%%rcx), %%xmm7
            \\movups 112(%%rcx), %%xmm8
            \\movups 128(%%rcx), %%xmm9
            \\movups 144(%%rcx), %%xmm10
            \\movups 160(%%rcx), %%xmm11
            \\movups 176(%%rcx), %%xmm12
            \\movups 192(%%rcx), %%xmm13
            \\movups 208(%%rcx), %%xmm14
            \\movups 224(%%rcx), %%xmm15
            \\movq 64(%%rcx), %%rsp
            \\jmpq *72(%%rcx)
        );
    } else if (builtin.cpu.arch == .x86_64) {
        // SysV x86_64 ABI: env = rdi, val = esi
        asm volatile (
            \\movl %%esi, %%eax
            \\testl %%eax, %%eax
            \\jnz 1f
            \\movl $1, %%eax
            \\1:
            \\movq 0(%%rdi), %%rbx
            \\movq 8(%%rdi), %%rbp
            \\movq 16(%%rdi), %%r12
            \\movq 24(%%rdi), %%r13
            \\movq 32(%%rdi), %%r14
            \\movq 40(%%rdi), %%r15
            \\movq 48(%%rdi), %%rsp
            \\jmpq *56(%%rdi)
        );
    } else if (builtin.cpu.arch == .x86) {
        // i386 cdecl: 4(%esp) = env, 8(%esp) = val
        asm volatile (
            \\movl 4(%%esp), %%ecx
            \\movl 8(%%esp), %%eax
            \\testl %%eax, %%eax
            \\jnz 1f
            \\movl $1, %%eax
            \\1:
            \\movl 0(%%ecx), %%ebx
            \\movl 4(%%ecx), %%ebp
            \\movl 8(%%ecx), %%esi
            \\movl 12(%%ecx), %%edi
            \\movl 16(%%ecx), %%esp
            \\jmpl *20(%%ecx)
        );
    } else if (builtin.cpu.arch == .aarch64) {
        // AAPCS64: x0 = env, w1 = val
        asm volatile (
            \\mov w9, #1
            \\cmp w1, #0
            \\csel w1, w1, w9, ne
            \\ldp x19, x20, [x0, #0]
            \\ldp x21, x22, [x0, #16]
            \\ldp x23, x24, [x0, #32]
            \\ldp x25, x26, [x0, #48]
            \\ldp x27, x28, [x0, #64]
            \\ldp x29, x30, [x0, #80]
            \\ldr x9, [x0, #96]
            \\mov sp, x9
            \\ldp d8, d9, [x0, #104]
            \\ldp d10, d11, [x0, #120]
            \\ldp d12, d13, [x0, #136]
            \\ldp d14, d15, [x0, #152]
            \\mov w0, w1
            \\ret
        );
    } else {
        @compileError("Unsupported architecture for longjmp");
    }
}

pub const setjmpFn: *const fn (*JmpBuf) callconv(.c) c_int = @ptrCast(&setjmpNaked);
pub const longjmpFn: *const fn (*JmpBuf, c_int) callconv(.c) noreturn = @ptrCast(&longjmpNaked);

// ============================================================================
// 12. Runtime Control: initterm, onexit/atexit, UCRT onexit table, signal, FP, threads, argv/env
// ============================================================================

pub const InitFn = *const fn () callconv(.c) void;
pub const InitEFn = *const fn () callconv(.c) c_int;
pub const OnexitFn = *const fn () callconv(.c) c_int;
pub const AtexitFn = *const fn () callconv(.c) void;
pub const SigHandler = *const fn (c_int) callconv(.c) void;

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

const MAX_ATEXIT: usize = 64;
var g_atexit_lock: SpinLock = .{};
var g_atexit_fns: [MAX_ATEXIT]?OnexitFn = @splat(null);
var g_atexit_count: usize = 0;

pub fn onexitImpl(func: ?OnexitFn) ?OnexitFn {
    const f = func orelse return null;
    g_atexit_lock.lock();
    defer g_atexit_lock.unlock();
    if (g_atexit_count >= MAX_ATEXIT) return null;
    g_atexit_fns[g_atexit_count] = f;
    g_atexit_count += 1;
    return f;
}

var g_void_atexit_fns: [MAX_ATEXIT]?AtexitFn = @splat(null);
var g_void_atexit_count: usize = 0;

pub fn atexitImpl(func: ?AtexitFn) c_int {
    const f = func orelse return -1;
    g_atexit_lock.lock();
    defer g_atexit_lock.unlock();
    if (g_void_atexit_count >= MAX_ATEXIT) return -1;
    g_void_atexit_fns[g_void_atexit_count] = f;
    g_void_atexit_count += 1;
    return 0;
}

pub fn runRegisteredExitHandlers() void {
    while (true) {
        g_atexit_lock.lock();
        if (g_void_atexit_count == 0) {
            g_atexit_lock.unlock();
            break;
        }
        g_void_atexit_count -= 1;
        const f = g_void_atexit_fns[g_void_atexit_count];
        g_void_atexit_fns[g_void_atexit_count] = null;
        g_atexit_lock.unlock();
        if (f) |cb| cb();
    }
    while (true) {
        g_atexit_lock.lock();
        if (g_atexit_count == 0) {
            g_atexit_lock.unlock();
            break;
        }
        g_atexit_count -= 1;
        const f = g_atexit_fns[g_atexit_count];
        g_atexit_fns[g_atexit_count] = null;
        g_atexit_lock.unlock();
        if (f) |cb| _ = cb();
    }
}

// UCRT _onexit_table_t
pub const OnexitTable = extern struct {
    first: ?[*]?OnexitFn = null,
    last: ?[*]?OnexitFn = null,
    end: ?[*]?OnexitFn = null,
};

pub fn initializeOnexitTableImpl(table: ?*OnexitTable) c_int {
    const t = table orelse return -1;
    const initial_cap: usize = 32;
    const mem: [*]?OnexitFn = @ptrCast(@alignCast(callocImpl(initial_cap, @sizeOf(?OnexitFn)) orelse return -1));
    t.first = mem;
    t.last = mem;
    t.end = mem + initial_cap;
    return 0;
}

pub fn registerOnexitFunctionImpl(table: ?*OnexitTable, func: ?OnexitFn) c_int {
    const t = table orelse return -1;
    if (t.first == null or t.last == null or t.end == null) {
        if (initializeOnexitTableImpl(t) != 0) return -1;
    }
    const first_addr = @intFromPtr(t.first.?);
    const last_addr = @intFromPtr(t.last.?);
    const end_addr = @intFromPtr(t.end.?);
    const count = (last_addr - first_addr) / @sizeOf(?OnexitFn);
    const cap = (end_addr - first_addr) / @sizeOf(?OnexitFn);
    if (count >= cap) {
        const new_cap = cap * 2;
        const new_mem: [*]?OnexitFn = @ptrCast(@alignCast(reallocImpl(@ptrCast(t.first.?), new_cap * @sizeOf(?OnexitFn)) orelse return -1));
        t.first = new_mem;
        t.last = new_mem + count;
        t.end = new_mem + new_cap;
    }
    t.last.?[0] = func;
    t.last = t.last.? + 1;
    return 0;
}

pub fn executeOnexitTableImpl(table: ?*OnexitTable) c_int {
    const t = table orelse return -1;
    const first = t.first orelse return 0;
    const last = t.last orelse return 0;
    var count = (@intFromPtr(last) - @intFromPtr(first)) / @sizeOf(?OnexitFn);
    while (count > 0) {
        count -= 1;
        if (first[count]) |cb| {
            _ = cb();
        }
        first[count] = null;
    }
    freeImpl(@ptrCast(first));
    t.first = null;
    t.last = null;
    t.end = null;
    return 0;
}

// Signals
pub const SIG_DFL_VAL: usize = 0;
pub const SIG_IGN_VAL: usize = 1;
pub const SIG_ERR_VAL: usize = @bitCast(@as(isize, -1));

const MAX_SIGNALS: usize = 32;
var g_sig_lock: SpinLock = .{};
var g_sig_handlers: [MAX_SIGNALS]usize = @splat(SIG_DFL_VAL);

pub fn signalImpl(sig: c_int, handler: usize) usize {
    if (sig <= 0 or sig >= MAX_SIGNALS) {
        g_errno = EINVAL;
        return SIG_ERR_VAL;
    }
    g_sig_lock.lock();
    defer g_sig_lock.unlock();
    const idx: usize = @intCast(sig);
    const prev = g_sig_handlers[idx];
    g_sig_handlers[idx] = handler;
    return prev;
}

pub fn raiseImpl(sig: c_int) c_int {
    if (sig <= 0 or sig >= MAX_SIGNALS) {
        g_errno = EINVAL;
        return -1;
    }
    g_sig_lock.lock();
    const idx: usize = @intCast(sig);
    const h = g_sig_handlers[idx];
    if (h != SIG_DFL_VAL and h != SIG_IGN_VAL) {
        // Classic MSVC/C89 reset-to-default semantics before invoking handler
        g_sig_handlers[idx] = SIG_DFL_VAL;
    }
    g_sig_lock.unlock();

    if (h != SIG_DFL_VAL and h != SIG_IGN_VAL and h != SIG_ERR_VAL) {
        const cb: SigHandler = @ptrFromInt(h);
        cb(sig);
    }
    return 0;
}

// Floating-point control & status words
var g_fp_control: u32 = 0x0008_001F; // Default MSVC masked exceptions + round-nearest
var g_fp_status: u32 = 0;
var g_fp_lock: SpinLock = .{};

pub fn controlfpImpl(new_val: c_uint, mask: c_uint) c_uint {
    g_fp_lock.lock();
    defer g_fp_lock.unlock();
    g_fp_control = (g_fp_control & ~mask) | (new_val & mask);
    return g_fp_control;
}

pub fn controlfpSImpl(cur: ?*c_uint, new_val: c_uint, mask: c_uint) c_int {
    const updated = controlfpImpl(new_val, mask);
    if (cur) |p| p.* = updated;
    return 0;
}

pub fn clearfpImpl() c_uint {
    g_fp_lock.lock();
    defer g_fp_lock.unlock();
    const prev = g_fp_status;
    g_fp_status = 0;
    return prev;
}

pub fn statusfpImpl() c_uint {
    g_fp_lock.lock();
    defer g_fp_lock.unlock();
    return g_fp_status;
}

// Clean-room _beginthreadex / _endthreadex (no OS syscalls)
const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const ThreadStartRoutine = *const fn (?*anyopaque) callconv(win_cc) c_uint;

const CREATE_SUSPENDED: c_uint = 0x0000_0004;
var g_next_tid: std.atomic.Value(u32) = std.atomic.Value(u32).init(1000);
var g_last_thread_exit: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

pub fn beginthreadexImpl(
    _: ?*anyopaque,
    _: c_uint,
    start_address: ?ThreadStartRoutine,
    arglist: ?*anyopaque,
    initflag: c_uint,
    thrdaddr: ?*c_uint,
) usize {
    const proc = start_address orelse {
        g_errno = EINVAL;
        return 0;
    };
    const tid = g_next_tid.fetchAdd(1, .monotonic);
    if (thrdaddr) |out| out.* = tid;
    if ((initflag & CREATE_SUSPENDED) == 0) {
        const rc = proc(arglist);
        g_last_thread_exit.store(rc, .release);
    }
    return @as(usize, tid) + 0x1000;
}

pub fn endthreadexImpl(retval: c_uint) void {
    g_last_thread_exit.store(retval, .release);
}

// UCRT argv & environment state
var g_argc: c_int = 1;
var g_argv0_narrow: [*:0]const u8 = "vodka.exe";
var g_argv_narrow: [2]?[*:0]const u8 = .{ "vodka.exe", null };
const g_argv0_wide_buf = [_]u16{ 'v', 'o', 'd', 'k', 'a', '.', 'e', 'x', 'e', 0 };
var g_argv_wide: [2]?[*:0]const u16 = .{ @ptrCast(&g_argv0_wide_buf), null };
var g_env_narrow: [2]?[*:0]const u8 = .{ "VODKA_RUNTIME=1", null };
const g_env0_wide_buf = [_]u16{ 'V', 'O', 'D', 'K', 'A', '_', 'R', 'U', 'N', 'T', 'I', 'M', 'E', '=', '1', 0 };
var g_env_wide: [2]?[*:0]const u16 = .{ @ptrCast(&g_env0_wide_buf), null };

pub fn configureNarrowArgvImpl(mode: c_int) c_int {
    _ = mode;
    _ = g_argv0_narrow;
    return 0;
}

pub fn configureWideArgvImpl(mode: c_int) c_int {
    _ = mode;
    return 0;
}

pub fn getInitialNarrowEnvImpl() [*]?[*:0]const u8 {
    return &g_env_narrow;
}

pub fn getInitialWideEnvImpl() [*]?[*:0]const u16 {
    return &g_env_wide;
}

pub fn argcPtr() *c_int {
    return &g_argc;
}

pub fn argvPtr() *[*]?[*:0]const u8 {
    return @ptrCast(&g_argv_narrow_ptr);
}

pub fn wargvPtr() *[*]?[*:0]const u16 {
    return @ptrCast(&g_argv_wide_ptr);
}

var g_argv_narrow_ptr: [*]?[*:0]const u8 = &g_argv_narrow;
var g_argv_wide_ptr: [*]?[*:0]const u16 = &g_argv_wide;

// ============================================================================
// 13. Comprehensive Host Unit Tests
// ============================================================================

fn testSprintfHelper(buf: [*]u8, cap: usize, fmt: [*:0]const u8, ...) callconv(.c) c_int {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    return vsnprintfBuf(buf, cap, fmt, &ap);
}

fn testSnwprintfHelper(buf: [*]u16, cap: usize, fmt: [*:0]const u16, ...) callconv(.c) c_int {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    return vsnwprintfBuf(buf, cap, fmt, &ap);
}

fn testSscanfHelper(src: [*:0]const u8, fmt: [*:0]const u8, ...) callconv(.c) c_int {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    return vsscanfBuf(src, fmt, &ap);
}

fn cmpI32Asc(a: ?*const anyopaque, b: ?*const anyopaque) callconv(.c) c_int {
    const pa: *const i32 = @ptrCast(@alignCast(a.?));
    const pb: *const i32 = @ptrCast(@alignCast(b.?));
    if (pa.* < pb.*) return -1;
    if (pa.* > pb.*) return 1;
    return 0;
}

fn cmpI32Ctx(ctx: ?*anyopaque, a: ?*const anyopaque, b: ?*const anyopaque) callconv(.c) c_int {
    const desc: *const bool = @ptrCast(@alignCast(ctx.?));
    const r = cmpI32Asc(a, b);
    return if (desc.*) -r else r;
}

var g_test_sig_received: c_int = 0;
fn testSigHandler(sig: c_int) callconv(.c) void {
    g_test_sig_received = sig;
}

var g_test_onexit_order: [4]u8 = @splat(0);
var g_test_onexit_idx: usize = 0;
fn testOnexitA() callconv(.c) c_int {
    g_test_onexit_order[g_test_onexit_idx] = 'A';
    g_test_onexit_idx += 1;
    return 0;
}
fn testOnexitB() callconv(.c) c_int {
    g_test_onexit_order[g_test_onexit_idx] = 'B';
    g_test_onexit_idx += 1;
    return 0;
}

var g_test_jmp_buf: JmpBuf = .{};
var g_test_jmp_stage: u32 = 0;

noinline fn triggerLongjmp(code: c_int) void {
    g_test_jmp_stage = 2;
    longjmpFn(&g_test_jmp_buf, code);
}

test "crt_core heap allocator: malloc, calloc, realloc, coalescing, _msize, _expand, aligned, dup" {
    const p1 = mallocImpl(100) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p1) % 16);
    try std.testing.expectEqual(@as(usize, 100), msizeImpl(p1));
    _ = memsetImpl(@ptrCast(p1), 0xAB, 100);

    const p2 = callocImpl(16, 4) orelse return error.OutOfMemory;
    const p2_bytes: [*]const u8 = @ptrCast(p2);
    for (0..64) |k| try std.testing.expectEqual(@as(u8, 0), p2_bytes[k]);

    // Free p2, then expand p1 into p2's coalesced space
    freeImpl(p2);
    const exp_p1 = expandImpl(p1, 180);
    try std.testing.expect(exp_p1 == p1);
    try std.testing.expectEqual(@as(usize, 180), msizeImpl(p1));

    // Realloc bigger & verify data preserved
    const p3 = reallocImpl(p1, 512) orelse return error.OutOfMemory;
    const p3_bytes: [*]const u8 = @ptrCast(p3);
    for (0..100) |k| try std.testing.expectEqual(@as(u8, 0xAB), p3_bytes[k]);
    freeImpl(p3);

    // Aligned alloc & realloc (256-byte boundary)
    const ap = alignedMallocImpl(128, 256) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(ap) % 256);
    _ = memsetImpl(@ptrCast(ap), 0x5A, 128);
    const ap2 = alignedReallocImpl(ap, 300, 512) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(ap2) % 512);
    const ap2_bytes: [*]const u8 = @ptrCast(ap2);
    for (0..128) |k| try std.testing.expectEqual(@as(u8, 0x5A), ap2_bytes[k]);
    alignedFreeImpl(ap2);

    // _strdup and _wcsdup
    const dup = strdupImpl("Going Merry") orelse return error.OutOfMemory;
    defer freeImpl(@ptrCast(dup));
    try std.testing.expectEqual(@as(c_int, 0), strcmpImpl(dup, "Going Merry"));

    const wsrc = [_]u16{ 'O', 'r', 'o', 'k', 'i', 'n', 0 };
    const wdup = wcsdupImpl(@ptrCast(&wsrc)) orelse return error.OutOfMemory;
    defer freeImpl(@ptrCast(wdup));
    try std.testing.expectEqual(@as(c_int, 0), wcscmpImpl(wdup, @ptrCast(&wsrc)));
}

test "crt_core memory, narrow/wide strings, _s safe variants, and MB/WC" {
    var buf: [64]u8 = @splat(0);
    try std.testing.expectEqual(@as(c_int, 0), strcpySImpl(&buf, buf.len, "Silent Hill"));
    try std.testing.expectEqual(@as(c_int, 0), strcatSImpl(&buf, buf.len, " 2"));
    try std.testing.expectEqualStrings("Silent Hill 2", buf[0..13]);
    try std.testing.expectEqual(@as(c_int, 0), stricmpImpl(@ptrCast(&buf), "silent hill 2"));
    try std.testing.expect(strstrImpl(@ptrCast(&buf), "Hill") != null);
    try std.testing.expect(strrchrImpl(@ptrCast(&buf), 'l') != null);
    try std.testing.expectEqual(@as(usize, 6), strcspnImpl(@ptrCast(&buf), " "));
    try std.testing.expectEqual(@as(usize, 3), strspnImpl("aaabbb", "a"));

    // strtok_s
    var tok_buf: [32]u8 = @splat(0);
    _ = strcpyImpl(&tok_buf, "alpha,beta;gamma");
    var ctx: ?[*:0]u8 = null;
    const t1 = strtokSImpl(@ptrCast(&tok_buf), ",;", &ctx) orelse return error.UnexpectedNull;
    const t2 = strtokSImpl(null, ",;", &ctx) orelse return error.UnexpectedNull;
    const t3 = strtokSImpl(null, ",;", &ctx) orelse return error.UnexpectedNull;
    try std.testing.expectEqual(@as(c_int, 0), strcmpImpl(t1, "alpha"));
    try std.testing.expectEqual(@as(c_int, 0), strcmpImpl(t2, "beta"));
    try std.testing.expectEqual(@as(c_int, 0), strcmpImpl(t3, "gamma"));
    try std.testing.expect(strtokSImpl(null, ",;", &ctx) == null);

    // Wide string + mbstowcs / wcstombs roundtrip
    var wbuf: [32]u16 = @splat(0);
    const wlen = mbstowcsImpl(&wbuf, "Vodka-CRT", 32);
    try std.testing.expectEqual(@as(usize, 9), wlen);
    var nbuf: [32]u8 = @splat(0);
    const nlen = wcstombsImpl(&nbuf, @ptrCast(&wbuf), 32);
    try std.testing.expectEqual(@as(usize, 9), nlen);
    try std.testing.expectEqualStrings("Vodka-CRT", nbuf[0..9]);
}

test "crt_core formatting (vsnprintf/vsnwprintf) and parsing (vsscanf/strto*/qsort/bsearch)" {
    var out: [128]u8 = @splat(0);
    const n = testSprintfHelper(
        &out,
        out.len,
        "%+05d %-6s %#x %.2f %lld %zu %%",
        @as(c_int, 42),
        @as([*:0]const u8, "ok"),
        @as(c_uint, 0x2a),
        @as(f64, 3.14159),
        @as(i64, -9000000000),
        @as(usize, 123),
    );
    try std.testing.expect(n > 0);
    try std.testing.expectEqualStrings("+0042 ok     0x2a 3.14 -9000000000 123 %", out[0..@intCast(n)]);

    // Wide formatting
    const wfmt = [_]u16{ 'v', '=', '%', 'd', ' ', '%', 's', 0 };
    const warg = [_]u16{ 'W', 'I', 'D', 'E', 0 };
    var wout: [32]u16 = @splat(0);
    const wn = testSnwprintfHelper(&wout, wout.len, @ptrCast(&wfmt), @as(c_int, 7), @as([*:0]const u16, @ptrCast(&warg)));
    try std.testing.expectEqual(@as(c_int, 8), wn);
    try std.testing.expectEqual(@as(u16, '7'), wout[2]);
    try std.testing.expectEqual(@as(u16, 'W'), wout[4]);

    // vsscanf
    var di: c_int = 0;
    var hx: c_uint = 0;
    var df: f64 = 0.0;
    var word: [16]u8 = @splat(0);
    const sc = testSscanfHelper("  -77 0xFF 2.5e2 hello", "%d %x %lf %15s", &di, &hx, &df, &word);
    try std.testing.expectEqual(@as(c_int, 4), sc);
    try std.testing.expectEqual(@as(c_int, -77), di);
    try std.testing.expectEqual(@as(c_uint, 0xFF), hx);
    try std.testing.expectApproxEqAbs(@as(f64, 250.0), df, 1e-9);
    try std.testing.expectEqualStrings("hello", word[0..5]);

    // strtod / strtoll / _itoa
    try std.testing.expectEqual(@as(i64, 0x1A2B), strtollImpl("0x1A2B", null, 0));
    try std.testing.expectApproxEqAbs(@as(f64, -12.345), strtodImpl(" -12.345 ", null), 1e-9);
    var ibuf: [32]u8 = @splat(0);
    _ = itoaImpl(-255, &ibuf, 10);
    try std.testing.expectEqualStrings("-255", ibuf[0..4]);

    // qsort + bsearch + qsort_s
    var arr = [_]i32{ 42, -5, 17, 0, 99, 17, -100, 8 };
    qsortImpl(&arr, arr.len, @sizeOf(i32), cmpI32Asc);
    try std.testing.expectEqualSlices(i32, &[_]i32{ -100, -5, 0, 8, 17, 17, 42, 99 }, &arr);
    const key: i32 = 42;
    const found = bsearchImpl(&key, &arr, arr.len, @sizeOf(i32), cmpI32Asc) orelse return error.NotFound;
    try std.testing.expectEqual(@as(i32, 42), @as(*const i32, @ptrCast(@alignCast(found))).*);

    var desc = true;
    qsortSImpl(&arr, arr.len, @sizeOf(i32), cmpI32Ctx, &desc);
    try std.testing.expectEqual(@as(i32, 99), arr[0]);
    try std.testing.expectEqual(@as(i32, -100), arr[7]);
}

test "crt_core buffered FILE* streams and low-level FD table" {
    const f = fopenImpl("virtual_test.txt", "w+b") orelse return error.OpenFailed;
    const msg = "line1\nline2\n";
    try std.testing.expectEqual(@as(usize, msg.len), fwriteImpl(msg.ptr, 1, msg.len, f));
    try std.testing.expectEqual(@as(i64, msg.len), ftelli64Impl(f));
    rewindImpl(f);

    var line: [32]u8 = @splat(0);
    try std.testing.expect(fgetsImpl(&line, 32, f) != null);
    try std.testing.expectEqualStrings("line1\n", line[0..6]);

    // ungetc roundtrip
    try std.testing.expectEqual(@as(c_int, 'Z'), ungetcImpl('Z', f));
    try std.testing.expectEqual(@as(c_int, 'Z'), fgetcImpl(f));

    var st: Stat64 = .{};
    try std.testing.expectEqual(@as(c_int, 0), fstat64Impl(filenoImpl(f), &st));
    try std.testing.expectEqual(@as(i64, msg.len), st.st_size);
    try std.testing.expectEqual(@as(c_int, 0), fcloseImpl(f));

    // Reopen by name + _stat64
    var st2: Stat64 = .{};
    try std.testing.expectEqual(@as(c_int, 0), stat64Impl("virtual_test.txt", &st2));
    try std.testing.expectEqual(@as(i64, msg.len), st2.st_size);

    // tmpfile
    const tf = tmpfileImpl() orelse return error.TmpFailed;
    _ = fputsImpl("temp_payload", tf);
    try std.testing.expectEqual(@as(c_int, 0), fseekImpl(tf, 0, SEEK_SET));
    var rbuf: [16]u8 = @splat(0);
    const rd = freadImpl(&rbuf, 1, 12, tf);
    try std.testing.expectEqual(@as(usize, 12), rd);
    try std.testing.expectEqualStrings("temp_payload", rbuf[0..12]);
    try std.testing.expectEqual(@as(c_int, 0), fcloseImpl(tf));
}

test "crt_core IEEE-754 math suite accuracy and edge cases" {
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), sinImpl(0.0), 1e-15);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0), sinImpl(PI * 0.5), 1e-14);
    try std.testing.expectApproxEqAbs(@as(f64, -1.0), cosImpl(PI), 1e-14);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0), tanImpl(PI * 0.25), 1e-14);
    try std.testing.expectApproxEqAbs(PI * 0.5, asinImpl(1.0), 1e-14);
    try std.testing.expectApproxEqAbs(PI * 0.5, acosImpl(0.0), 1e-14);
    try std.testing.expectApproxEqAbs(PI * 0.25, atan2Impl(1.0, 1.0), 1e-14);

    try std.testing.expectApproxEqAbs(@as(f64, 2.718281828459045), expImpl(1.0), 1e-14);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0), logImpl(expImpl(1.0)), 1e-14);
    try std.testing.expectApproxEqAbs(@as(f64, 3.0), log10Impl(1000.0), 1e-14);
    try std.testing.expectApproxEqAbs(@as(f64, 10.0), log2Impl(1024.0), 1e-14);
    try std.testing.expectApproxEqAbs(@as(f64, 1e-9), expm1Impl(1e-9), 1e-17);
    try std.testing.expectApproxEqAbs(@as(f64, 1e-9), log1pImpl(1e-9), 1e-17);

    try std.testing.expectApproxEqAbs(@as(f64, 8.0), powImpl(2.0, 3.0), 1e-14);
    try std.testing.expectApproxEqAbs(@as(f64, 3.0), sqrtImpl(9.0), 1e-15);
    try std.testing.expectApproxEqAbs(@as(f64, -3.0), cbrtImpl(-27.0), 1e-14);
    try std.testing.expectApproxEqAbs(@as(f64, 5.0), hypotImpl(3.0, 4.0), 1e-14);

    try std.testing.expectApproxEqAbs(@as(f64, 0.8427007929497149), erfImpl(1.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 0.00002209049699858544), erfcImpl(3.0), 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 120.0), tgammaImpl(6.0), 1e-12);
    try std.testing.expectApproxEqAbs(SQRT_PI, tgammaImpl(0.5), 1e-12);
    try std.testing.expectApproxEqAbs(logImpl(120.0), lgammaImpl(6.0), 1e-12);

    try std.testing.expectEqual(@as(f64, 1.5), fmodImpl(5.5, 2.0));
    try std.testing.expectEqual(@as(f64, -3.0), floorImpl(-2.1));
    try std.testing.expectEqual(@as(f64, -2.0), ceilImpl(-2.1));
    try std.testing.expectEqual(@as(c_int, 1), isnanImpl(std.math.nan(f64)));
    try std.testing.expectEqual(@as(c_int, 0), finiteImpl(std.math.inf(f64)));
    try std.testing.expectEqual(FPCLASS_PINF, fpclassImpl(std.math.inf(f64)));
}

test "crt_core time, Gregorian calendar, strftime, locale, ctype, signal, onexit, and setjmp/longjmp" {
    // 2026-01-01 00:00:00 UTC = Thursday (wday 4)
    const epoch: i64 = 1767225600;
    var tm: Tm = .{};
    try std.testing.expectEqual(@as(c_int, 0), gmtime64SImpl(&tm, &epoch));
    try std.testing.expectEqual(@as(c_int, 126), tm.tm_year);
    try std.testing.expectEqual(@as(c_int, 0), tm.tm_mon);
    try std.testing.expectEqual(@as(c_int, 1), tm.tm_mday);
    try std.testing.expectEqual(@as(c_int, 4), tm.tm_wday);

    var tbuf: [64]u8 = @splat(0);
    const tlen = strftimeImpl(&tbuf, tbuf.len, "%Y-%m-%d %H:%M:%S %a %Z", &tm);
    try std.testing.expectEqualStrings("2026-01-01 00:00:00 Thu UTC", tbuf[0..tlen]);
    try std.testing.expectEqual(epoch, mktime64Impl(&tm));

    // Locale & ctype
    try std.testing.expectEqual(@as(c_int, 0), strcmpImpl(localeconvImpl().decimal_point, "."));
    try std.testing.expectEqual(@as(c_int, 1), isxdigitImpl('F'));
    try std.testing.expectEqual(@as(c_int, 'a'), tolowerImpl('A'));
    try std.testing.expectEqual(@as(u16, 'Z'), towupperImpl('z'));

    // Signals
    g_test_sig_received = 0;
    _ = signalImpl(15, @intFromPtr(&testSigHandler));
    try std.testing.expectEqual(@as(c_int, 0), raiseImpl(15));
    try std.testing.expectEqual(@as(c_int, 15), g_test_sig_received);

    // UCRT onexit table (LIFO)
    g_test_onexit_idx = 0;
    var tbl: OnexitTable = .{};
    try std.testing.expectEqual(@as(c_int, 0), initializeOnexitTableImpl(&tbl));
    try std.testing.expectEqual(@as(c_int, 0), registerOnexitFunctionImpl(&tbl, testOnexitA));
    try std.testing.expectEqual(@as(c_int, 0), registerOnexitFunctionImpl(&tbl, testOnexitB));
    try std.testing.expectEqual(@as(c_int, 0), executeOnexitTableImpl(&tbl));
    try std.testing.expectEqualStrings("BA", g_test_onexit_order[0..2]);

    // Live inline-asm setjmp / longjmp roundtrip!
    g_test_jmp_stage = 1;
    const rc = setjmpFn(&g_test_jmp_buf);
    if (rc == 0) {
        triggerLongjmp(77);
    }
    try std.testing.expectEqual(@as(c_int, 77), rc);
    try std.testing.expectEqual(@as(u32, 2), g_test_jmp_stage);
}
