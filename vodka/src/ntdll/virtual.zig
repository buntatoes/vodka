// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT Virtual Memory Manager (NtAllocateVirtualMemory / NtFreeVirtualMemory /
// NtProtectVirtualMemory / NtQueryVirtualMemory) backed by Linux mmap/mprotect/munmap.
// Ope Ope no Mi: ROOM — carving out clean 64 KiB aligned virtual memory regions.

const std = @import("std");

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
const MAP_ANONYMOUS: c_int = 0x20;
const MAP_FAILED: usize = std.math.maxInt(usize);
const MADV_DONTNEED: c_int = 4;

extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: i64) usize;
extern "c" fn mprotect(addr: *anyopaque, len: usize, prot: c_int) c_int;
extern "c" fn munmap(addr: *anyopaque, len: usize) c_int;
extern "c" fn madvise(addr: *anyopaque, len: usize, advice: c_int) c_int;

pub fn winProtectToUnix(protect: u32) !c_int {
    if ((protect & PAGE_GUARD) != 0) return PROT_NONE;
    return switch (protect & 0xff) {
        PAGE_NOACCESS => PROT_NONE,
        PAGE_READONLY => PROT_READ,
        PAGE_READWRITE, PAGE_WRITECOPY => PROT_READ | PROT_WRITE,
        PAGE_EXECUTE => PROT_EXEC,
        PAGE_EXECUTE_READ => PROT_READ | PROT_EXEC,
        PAGE_EXECUTE_READWRITE, PAGE_EXECUTE_WRITECOPY => PROT_READ | PROT_WRITE | PROT_EXEC,
        else => error.InvalidPageProtection,
    };
}

pub inline fn alignUp(val: usize, alignment: usize) usize {
    return (val + alignment - 1) & ~(alignment - 1);
}

pub inline fn alignDown(val: usize, alignment: usize) usize {
    return val & ~(alignment - 1);
}

pub const MemoryRegion = struct {
    base: usize,
    size: usize,
    state: u32, // MEM_COMMIT or MEM_RESERVE
    protect: u32,
};

pub const VirtualMemory = struct {
    allocator: std.mem.Allocator,
    regions: std.ArrayList(MemoryRegion) = .empty,

    pub fn init(allocator: std.mem.Allocator) VirtualMemory {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *VirtualMemory) void {
        for (self.regions.items) |r| {
            _ = munmap(@ptrFromInt(r.base), r.size);
        }
        self.regions.deinit(self.allocator);
    }

    fn mmapAligned64k(hint: ?*anyopaque, size: usize, unix_prot: c_int) !usize {
        // Fast path: ask kernel directly first; if already 64 KiB aligned, done!
        const direct = mmap(hint, size, unix_prot, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (direct == MAP_FAILED) return error.OutOfMemory;
        if ((direct & (ALLOC_GRANULARITY - 1)) == 0) {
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
            for (self.regions.items) |*r| {
                if (aligned_base >= r.base and aligned_base + aligned_size <= r.base + r.size) {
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
        const hint: ?*anyopaque = if (preferred_base != 0) @ptrFromInt(alignDown(preferred_base, ALLOC_GRANULARITY)) else null;
        const mapped = try mmapAligned64k(hint, size, unix_prot);

        const region = MemoryRegion{
            .base = mapped,
            .size = size,
            .state = if ((alloc_type & MEM_COMMIT) != 0) MEM_COMMIT else MEM_RESERVE,
            .protect = protect,
        };
        try self.regions.append(self.allocator, region);
        return region;
    }

    pub fn protectRegion(self: *VirtualMemory, addr: usize, requested_size: usize, new_protect: u32) !u32 {
        const unix_prot = try winProtectToUnix(new_protect);
        const aligned_base = alignDown(addr, PAGE_SIZE);
        const aligned_size = alignUp((addr - aligned_base) + requested_size, PAGE_SIZE);

        for (self.regions.items) |*r| {
            if (aligned_base >= r.base and aligned_base + aligned_size <= r.base + r.size) {
                if (mprotect(@ptrFromInt(aligned_base), aligned_size, unix_prot) != 0) {
                    return error.ProtectFailed;
                }
                const old = r.protect;
                r.protect = new_protect;
                return old;
            }
        }
        // Allow VirtualProtect on PE image pages mapped outside VirtualMemory tracking.
        if (mprotect(@ptrFromInt(aligned_base), aligned_size, unix_prot) == 0) {
            return PAGE_READWRITE;
        }
        return error.RegionNotFound;
    }

    pub fn freeRegion(self: *VirtualMemory, base: usize, free_type: u32) !void {
        return self.freeRegionSized(base, 0, free_type);
    }

    pub fn freeRegionSized(self: *VirtualMemory, base: usize, requested_size: usize, free_type: u32) !void {
        for (self.regions.items, 0..) |*r, idx| {
            if ((free_type & MEM_RELEASE) != 0) {
                if (r.base == base) {
                    _ = munmap(@ptrFromInt(r.base), r.size);
                    _ = self.regions.swapRemove(idx);
                    return;
                }
            } else if ((free_type & MEM_DECOMMIT) != 0) {
                if (base >= r.base and base < r.base + r.size) {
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
            } else {
                return error.InvalidParameter;
            }
        }
        return error.RegionNotFound;
    }

    pub fn query(self: *const VirtualMemory, addr: usize) ?MemoryRegion {
        for (self.regions.items) |r| {
            if (addr >= r.base and addr < r.base + r.size) return r;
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
