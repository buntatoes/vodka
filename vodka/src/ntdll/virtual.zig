// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka NT Virtual Memory Manager (NtAllocateVirtualMemory / NtFreeVirtualMemory /
// NtProtectVirtualMemory / NtQueryVirtualMemory) backed by Linux mmap/mprotect/munmap.
// Ope Ope no Mi: ROOM — carving out clean 64 KiB aligned virtual memory regions.

const std = @import("std");
const builtin = @import("builtin");
const os_thunks = @import("os_thunks.zig");
const vm_h = @import("vm_core_h");

pub const PAGE_SIZE: usize = 4096;
pub const ALLOC_GRANULARITY: usize = 65536;

// Win32 / NT memory allocation flags
pub const MEM_COMMIT: u32 = 0x00001000;
pub const MEM_RESERVE: u32 = 0x00002000;
pub const MEM_DECOMMIT: u32 = 0x00004000;
pub const MEM_RELEASE: u32 = 0x00008000;
pub const MEM_FREE: u32 = 0x00010000;
pub const MEM_PRIVATE: u32 = 0x00020000;
pub const MEM_TOP_DOWN: u32 = 0x00100000;

// Win32 / NT page protection flags
pub const PAGE_NOACCESS: u32 = 0x01;
pub const PAGE_READONLY: u32 = 0x02;
pub const PAGE_READWRITE: u32 = 0x04;
pub const PAGE_WRITECOPY: u32 = 0x08;
pub const PAGE_EXECUTE: u32 = 0x10;
pub const PAGE_EXECUTE_READ: u32 = 0x20;
pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;
pub const PAGE_EXECUTE_WRITECOPY: u32 = 0x80;
pub const PAGE_GUARD: u32 = 0x100;

const PROT_NONE: c_int = 0x0;
const PROT_READ: c_int = 0x1;
const PROT_WRITE: c_int = 0x2;
const PROT_EXEC: c_int = 0x4;

const MAP_PRIVATE: c_int = 0x02;
const MAP_FIXED: c_int = 0x10;
const MAP_ANONYMOUS: c_int = if (builtin.os.tag == .freebsd) 0x1000 else 0x20;
const MAP_FAILED: usize = std.math.maxInt(usize);
const MADV_DONTNEED: c_int = 4;

extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: i64) usize;
extern "c" fn mprotect(addr: *anyopaque, len: usize, prot: c_int) c_int;
extern "c" fn munmap(addr: *anyopaque, len: usize) c_int;
extern "c" fn madvise(addr: *anyopaque, len: usize, advice: c_int) c_int;

pub fn winProtectToUnix(protect: u32) !c_int {
    const prot = vm_h.vm_core_h__vm_win_protect_to_unix(protect);
    if (prot < 0) return error.InvalidPageProtection;
    return @intCast(prot);
}

pub inline fn alignUp(val: usize, alignment: usize) usize {
    return vm_h.vm_core_h__vm_align_up(val, alignment);
}

pub inline fn alignDown(val: usize, alignment: usize) usize {
    return vm_h.vm_core_h__vm_align_down(val, alignment);
}

pub const MemoryRegion = struct {
    base: usize,
    size: usize,
    state: u32, // MEM_COMMIT or MEM_RESERVE
    protect: u32,
};

const CachedBlock = struct {
    base: usize = 0,
    size: usize = 0,
};

const FREE_CACHE_CAP: usize = 64;
const FREE_CACHE_MAX_SIZE: usize = 256 * 1024;

pub const VirtualMemory = struct {
    allocator: std.mem.Allocator,
    /// Regions sorted strictly ascending by `base` for O(log N) binary-search lookup.
    regions: std.ArrayList(MemoryRegion) = .empty,
    /// Small cache of 64 KiB-aligned RW regions to avoid repeated mmap/munmap TLB shootdowns.
    free_cache: [FREE_CACHE_CAP]CachedBlock = @splat(.{}),
    free_cache_len: usize = 0,
    /// Hint for next 64 KiB-aligned anonymous mapping when caller passes NULL base.
    next_64k_hint: usize = 0,

    pub fn init(allocator: std.mem.Allocator) VirtualMemory {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *VirtualMemory) void {
        for (self.regions.items) |r| {
            _ = munmap(@ptrFromInt(r.base), r.size);
        }
        for (self.free_cache[0..self.free_cache_len]) |blk| {
            if (blk.base != 0 and blk.size != 0) {
                _ = munmap(@ptrFromInt(blk.base), blk.size);
            }
        }
        self.free_cache_len = 0;
        self.regions.deinit(self.allocator);
    }

    fn lowerBound(self: *const VirtualMemory, base: usize) usize {
        var lo: usize = 0;
        var hi: usize = self.regions.items.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (self.regions.items[mid].base < base) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        return lo;
    }

    fn findContainingIndex(self: *const VirtualMemory, addr: usize) ?usize {
        const items = self.regions.items;
        if (items.len == 0) return null;
        var lo: usize = 0;
        var hi: usize = items.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (items[mid].base <= addr) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        if (lo == 0) return null;
        const idx = lo - 1;
        const r = items[idx];
        if (addr >= r.base and addr < r.base + r.size) return idx;
        return null;
    }

    fn insertRegionSorted(self: *VirtualMemory, region: MemoryRegion) !void {
        const idx = self.lowerBound(region.base);
        try self.regions.insert(self.allocator, idx, region);
    }

    fn popCachedBlock(self: *VirtualMemory, size: usize) ?usize {
        var i: usize = self.free_cache_len;
        while (i > 0) {
            i -= 1;
            if (self.free_cache[i].size == size) {
                const base = self.free_cache[i].base;
                self.free_cache_len -= 1;
                self.free_cache[i] = self.free_cache[self.free_cache_len];
                self.free_cache[self.free_cache_len] = .{};
                return base;
            }
        }
        return null;
    }

    fn pushCachedBlock(self: *VirtualMemory, base: usize, size: usize) bool {
        if (size == 0 or size > FREE_CACHE_MAX_SIZE or (base & (ALLOC_GRANULARITY - 1)) != 0) return false;
        if (self.free_cache_len >= FREE_CACHE_CAP) return false;
        self.free_cache[self.free_cache_len] = .{ .base = base, .size = size };
        self.free_cache_len += 1;
        return true;
    }

    fn mmapAligned64k(self: *VirtualMemory, hint: ?*anyopaque, size: usize, unix_prot: c_int) !usize {
        const eff_hint: ?*anyopaque = if (hint != null)
            hint
        else if (self.next_64k_hint != 0)
            @ptrFromInt(self.next_64k_hint)
        else
            null;

        // Fast path: ask kernel with 64 KiB-aligned hint; if aligned, 1 syscall and 0 munmaps.
        const direct = mmap(eff_hint, size, unix_prot, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (direct == MAP_FAILED) return error.OutOfMemory;
        if ((direct & (ALLOC_GRANULARITY - 1)) == 0) {
            if (hint == null) self.next_64k_hint = alignUp(direct + size, ALLOC_GRANULARITY);
            return direct;
        }
        // Unaligned (4 KiB aligned): release and over-allocate by ALLOC_GRANULARITY,
        // then trim the unaligned prefix and suffix to guarantee exact 64 KiB alignment
        // required by Windows VirtualAlloc / NtAllocateVirtualMemory.
        _ = munmap(@ptrFromInt(direct), size);

        const over_size = std.math.add(usize, size, ALLOC_GRANULARITY) catch return error.OutOfMemory;
        const raw = mmap(hint, over_size, unix_prot, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (raw == MAP_FAILED) return error.OutOfMemory;

        const aligned = alignUp(raw, ALLOC_GRANULARITY);
        const prefix = aligned - raw;
        if (prefix > 0) {
            _ = munmap(@ptrFromInt(raw), prefix);
        }
        const suffix_start = aligned + size;
        const raw_end = raw + over_size;
        if (raw_end > suffix_start) {
            _ = munmap(@ptrFromInt(suffix_start), raw_end - suffix_start);
        }
        if (hint == null) self.next_64k_hint = alignUp(aligned + size, ALLOC_GRANULARITY);
        return aligned;
    }

    pub fn allocate(
        self: *VirtualMemory,
        preferred_base: usize,
        requested_size: usize,
        alloc_type: u32,
        protect: u32,
    ) !MemoryRegion {
        if (requested_size == 0) return error.InvalidParameter;
        const unix_prot = if ((alloc_type & MEM_COMMIT) != 0)
            try winProtectToUnix(protect)
        else
            PROT_NONE;

        // Case 1: MEM_COMMIT (without MEM_RESERVE) inside an already-reserved/committed region.
        if (preferred_base != 0 and (alloc_type & MEM_COMMIT) != 0 and (alloc_type & MEM_RESERVE) == 0) {
            const aligned_base = alignDown(preferred_base, PAGE_SIZE);
            const aligned_size = alignUp((preferred_base - aligned_base) + requested_size, PAGE_SIZE);
            if (self.findContainingIndex(aligned_base)) |idx| {
                const r = &self.regions.items[idx];
                if (aligned_base + aligned_size <= r.base + r.size) {
                    if (mprotect(@ptrFromInt(aligned_base), aligned_size, unix_prot) != 0) {
                        return error.OutOfMemory;
                    }
                    r.state = MEM_COMMIT;
                    r.protect = protect;
                    return MemoryRegion{
                        .base = aligned_base,
                        .size = aligned_size,
                        .state = MEM_COMMIT,
                        .protect = protect,
                    };
                }
            }
            // Fallback: if committing inside an external mapping (e.g. PE section), mprotect directly.
            if (mprotect(@ptrFromInt(aligned_base), aligned_size, unix_prot) == 0) {
                return MemoryRegion{
                    .base = aligned_base,
                    .size = aligned_size,
                    .state = MEM_COMMIT,
                    .protect = protect,
                };
            }
            return error.InvalidParameter;
        }

        // Case 2: New reservation (MEM_RESERVE or MEM_RESERVE | MEM_COMMIT or MEM_COMMIT with NULL base).
        const size = alignUp(requested_size, PAGE_SIZE);
        const is_commit = (alloc_type & MEM_COMMIT) != 0;
        const mapped = if (preferred_base == 0 and is_commit and protect == PAGE_READWRITE and size <= FREE_CACHE_MAX_SIZE) blk: {
            if (self.popCachedBlock(size)) |cached_base| {
                const dst: [*]u8 = @ptrFromInt(cached_base);
                @memset(dst[0..size], 0);
                break :blk cached_base;
            }
            break :blk try self.mmapAligned64k(null, size, unix_prot);
        } else blk: {
            const hint: ?*anyopaque = if (preferred_base != 0) @ptrFromInt(alignDown(preferred_base, ALLOC_GRANULARITY)) else null;
            break :blk try self.mmapAligned64k(hint, size, unix_prot);
        };

        const region = MemoryRegion{
            .base = mapped,
            .size = size,
            .state = if (is_commit) MEM_COMMIT else MEM_RESERVE,
            .protect = protect,
        };
        try self.insertRegionSorted(region);
        return region;
    }

    pub fn protectRegion(self: *VirtualMemory, addr: usize, requested_size: usize, new_protect: u32) !u32 {
        const unix_prot = try winProtectToUnix(new_protect);
        const aligned_base = alignDown(addr, PAGE_SIZE);
        const aligned_size = alignUp((addr - aligned_base) + requested_size, PAGE_SIZE);

        if (self.findContainingIndex(aligned_base)) |idx| {
            const r = &self.regions.items[idx];
            if (aligned_base + aligned_size <= r.base + r.size) {
                if (mprotect(@ptrFromInt(aligned_base), aligned_size, unix_prot) != 0) {
                    return error.ProtectFailed;
                }
                const old = r.protect;
                r.protect = new_protect;
                return old;
            }
        }
        // Allow VirtualProtect on PE image pages mapped outside VirtualMemory tracking.
        const prev_prot = queryExternalPageWinProtect(aligned_base) orelse PAGE_EXECUTE_READWRITE;
        if (mprotect(@ptrFromInt(aligned_base), aligned_size, unix_prot) == 0) {
            return prev_prot;
        }
        return error.RegionNotFound;
    }

    extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
    extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
    extern "c" fn close(fd: c_int) c_int;

    fn queryExternalPageWinProtect(page_addr: usize) ?u32 {
        if (builtin.os.tag == .freebsd) {
            const vma = os_thunks.queryExternalVmaFreeBSD(page_addr) orelse return null;
            const r = (vma.prot & 1) != 0;
            const w = (vma.prot & 2) != 0;
            const x = (vma.prot & 4) != 0;
            if (x and w) return PAGE_EXECUTE_READWRITE;
            if (x and r) return PAGE_EXECUTE_READ;
            if (x) return PAGE_EXECUTE;
            if (w) return PAGE_READWRITE;
            if (r) return PAGE_READONLY;
            return PAGE_NOACCESS;
        }
        const fd = open("/proc/self/maps", 0);
        if (fd < 0) return null;
        defer _ = close(fd);
        var buf: [4096]u8 = undefined;
        var line: [256]u8 = undefined;
        var line_len: usize = 0;
        while (true) {
            const n = read(fd, &buf, buf.len);
            if (n <= 0) break;
            for (buf[0..@intCast(n)]) |c| {
                if (c == '\n') {
                    const s = line[0..line_len];
                    if (std.mem.indexOfScalar(u8, s, '-')) |dash| {
                        if (std.mem.indexOfScalarPos(u8, s, dash + 1, ' ')) |sp| {
                            const start = std.fmt.parseInt(usize, s[0..dash], 16) catch 0;
                            const end = std.fmt.parseInt(usize, s[dash + 1 .. sp], 16) catch 0;
                            if (page_addr >= start and page_addr < end and sp + 4 <= s.len) {
                                const perms = s[sp + 1 .. sp + 4];
                                const r = perms[0] == 'r';
                                const w = perms[1] == 'w';
                                const x = perms[2] == 'x';
                                if (x and w) return PAGE_EXECUTE_READWRITE;
                                if (x and r) return PAGE_EXECUTE_READ;
                                if (x) return PAGE_EXECUTE;
                                if (w) return PAGE_READWRITE;
                                if (r) return PAGE_READONLY;
                                return PAGE_NOACCESS;
                            }
                        }
                    }
                    line_len = 0;
                } else if (line_len < line.len) {
                    line[line_len] = c;
                    line_len += 1;
                }
            }
        }
        return null;
    }

    pub fn freeRegion(self: *VirtualMemory, base: usize, free_type: u32) !void {
        return self.freeRegionSized(base, 0, free_type);
    }

    pub fn freeRegionSized(self: *VirtualMemory, base: usize, requested_size: usize, free_type: u32) !void {
        if ((free_type & MEM_RELEASE) != 0) {
            const idx = self.lowerBound(base);
            if (idx < self.regions.items.len and self.regions.items[idx].base == base) {
                const r = self.regions.items[idx];
                const cached = r.state == MEM_COMMIT and r.protect == PAGE_READWRITE and self.pushCachedBlock(r.base, r.size);
                if (!cached) {
                    _ = munmap(@ptrFromInt(r.base), r.size);
                }
                _ = self.regions.orderedRemove(idx);
                return;
            }
            return error.RegionNotFound;
        } else if ((free_type & MEM_DECOMMIT) != 0) {
            if (self.findContainingIndex(base)) |idx| {
                const r = &self.regions.items[idx];
                const aligned_base = alignDown(base, PAGE_SIZE);
                const decommit_len = if (requested_size == 0)
                    (r.base + r.size) - aligned_base
                else
                    @min(alignUp((base - aligned_base) + requested_size, PAGE_SIZE), (r.base + r.size) - aligned_base);
                _ = madvise(@ptrFromInt(aligned_base), decommit_len, MADV_DONTNEED);
                _ = mprotect(@ptrFromInt(aligned_base), decommit_len, PROT_NONE);
                if (aligned_base == r.base and decommit_len == r.size) {
                    r.state = MEM_RESERVE;
                }
                return;
            }
            return error.RegionNotFound;
        }
        return error.InvalidParameter;
    }

    pub fn query(self: *const VirtualMemory, addr: usize) ?MemoryRegion {
        if (self.findContainingIndex(addr)) |idx| {
            return self.regions.items[idx];
        }
        return null;
    }
};

test "VirtualMemory allocate, write, protect, query, decommit, and release" {
    const allocator = std.testing.allocator;
    var vm = VirtualMemory.init(allocator);
    defer vm.deinit();

    const reg = try vm.allocate(0, 8192, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
    try std.testing.expectEqual(@as(usize, 8192), reg.size);

    const bytes: [*]u8 = @ptrFromInt(reg.base);
    bytes[0] = 0x56; // 'V'
    bytes[4096] = 0x4B; // 'K'

    const old_prot = try vm.protectRegion(reg.base, 8192, PAGE_READONLY);
    try std.testing.expectEqual(PAGE_READWRITE, old_prot);
    try std.testing.expectEqual(@as(u8, 0x56), bytes[0]);

    const queried = vm.query(reg.base + 123).?;
    try std.testing.expectEqual(PAGE_READONLY, queried.protect);

    try vm.freeRegion(reg.base, MEM_DECOMMIT);
    try std.testing.expectEqual(MEM_RESERVE, vm.query(reg.base).?.state);

    try vm.freeRegion(reg.base, MEM_RELEASE);
    try std.testing.expect(vm.query(reg.base) == null);
}

test "VirtualMemory sorted O(log N) lookup, 64 KiB alignment, and zero-filled cache reuse" {
    const allocator = std.testing.allocator;
    var vm = VirtualMemory.init(allocator);
    defer vm.deinit();

    var regs: [128]MemoryRegion = undefined;
    for (&regs, 0..) |*slot, i| {
        const sz: usize = if ((i & 1) == 0) 65536 else 16384;
        slot.* = try vm.allocate(0, sz, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
        try std.testing.expectEqual(@as(usize, 0), slot.base & (ALLOC_GRANULARITY - 1));
        const ptr: [*]u8 = @ptrFromInt(slot.base);
        ptr[0] = @truncate(i + 1);
        ptr[sz - 1] = 0xA5;
    }

    // Verify regions remain strictly sorted ascending by base and binary search finds every region.
    for (1..vm.regions.items.len) |i| {
        try std.testing.expect(vm.regions.items[i - 1].base < vm.regions.items[i].base);
    }
    for (regs, 0..) |r, i| {
        const found = vm.query(r.base + 123).?;
        try std.testing.expectEqual(r.base, found.base);
        const ptr: [*]const u8 = @ptrFromInt(r.base);
        try std.testing.expectEqual(@as(u8, @truncate(i + 1)), ptr[0]);
    }

    // Release half into the free cache, then re-allocate and verify reused pages are strictly zeroed.
    for (0..64) |i| {
        try vm.freeRegion(regs[i].base, MEM_RELEASE);
        try std.testing.expect(vm.query(regs[i].base) == null);
    }
    for (0..64) |i| {
        const sz: usize = if ((i & 1) == 0) 65536 else 16384;
        const reused = try vm.allocate(0, sz, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
        try std.testing.expectEqual(@as(usize, 0), reused.base & (ALLOC_GRANULARITY - 1));
        const ptr: [*]const u8 = @ptrFromInt(reused.base);
        try std.testing.expectEqual(@as(u8, 0), ptr[0]);
        try std.testing.expectEqual(@as(u8, 0), ptr[sz - 1]);
    }
}
