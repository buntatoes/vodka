// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch 16-bit Windows & VxD Compatibility Core (compat16_core.zig).
// Provides LDT selector management, 16:16 segmented <-> flat linear pointer
// translation, Global/Local 16-bit heaps, atom tables, module/task descriptors,
// Win16 User/GDI/OLE/DDE/Toolhelp tables, Win32s/VDM debug helpers, and VxD
// DeviceIoControl/VxDCall dispatch engines.
// Portable across x86_64-windows, i386-windows, aarch64-windows, and host zig test
// with link_libc = false and zero 64-bit atomics.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;

pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;
pub const dllTrue = abi.dllTrue;
pub const dllFalse = abi.dllFalse;
pub const Guid = abi.Guid;

pub const S_OK: i32 = abi.S_OK;
pub const S_FALSE: i32 = abi.S_FALSE;
pub const E_NOTIMPL: i32 = abi.E_NOTIMPL;
pub const E_NOINTERFACE: i32 = abi.E_NOINTERFACE;
pub const E_POINTER: i32 = abi.E_POINTER;
pub const E_FAIL: i32 = abi.E_FAIL;
pub const E_OUTOFMEMORY: i32 = abi.E_OUTOFMEMORY;
pub const E_INVALIDARG: i32 = abi.E_INVALIDARG;
pub const CLASS_E_CLASSNOTAVAILABLE: i32 = abi.CLASS_E_CLASSNOTAVAILABLE;

pub const ERROR_SUCCESS: u32 = abi.ERROR_SUCCESS;
pub const ERROR_INVALID_FUNCTION: u32 = abi.ERROR_INVALID_FUNCTION;
pub const ERROR_FILE_NOT_FOUND: u32 = abi.ERROR_FILE_NOT_FOUND;
pub const ERROR_INVALID_HANDLE: u32 = abi.ERROR_INVALID_HANDLE;
pub const ERROR_NOT_ENOUGH_MEMORY: u32 = abi.ERROR_NOT_ENOUGH_MEMORY;
pub const ERROR_NOT_SUPPORTED: u32 = abi.ERROR_NOT_SUPPORTED;
pub const ERROR_INVALID_PARAMETER: u32 = abi.ERROR_INVALID_PARAMETER;
pub const ERROR_INSUFFICIENT_BUFFER: u32 = abi.ERROR_INSUFFICIENT_BUFFER;
pub const ERROR_NO_MORE_ITEMS: u32 = abi.ERROR_NO_MORE_ITEMS;

// ============================================================================
// Common String & Utility Helpers
// ============================================================================

pub fn copyCString(dst: []u8, src: []const u8) u16 {
    if (dst.len == 0) return 0;
    const n = @min(dst.len - 1, src.len);
    if (n > 0) @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return @intCast(n);
}

pub fn cStrSlice(ptr: ?[*:0]const u8) []const u8 {
    const p = ptr orelse return "";
    return std.mem.span(p);
}

pub fn eqlAsciiIgnoreCase(a: []const u8, b: []const u8) bool {
    return utf16.eqlAsciiIgnoreCase(a, b);
}

// ============================================================================
// 1. 16-bit LDT Selector Table & 16:16 Segmented <-> Flat Linear Mapping
// ============================================================================

pub const MAX_SELECTORS: usize = 128;
pub const SELECTOR_BASE_INDEX: u16 = 0x10; // First LDT selector = (0x10 << 3) | 7 = 0x0087
pub const LDT_TI_RPL3: u16 = 0x0007;
pub const ACCESS_DATA_RW: u16 = 0x00F2;
pub const ACCESS_CODE_RX: u16 = 0x00FA;

pub const LdtEntry = struct {
    in_use: bool = false,
    base: usize = 0,
    limit: u32 = 0xFFFF,
    access: u16 = ACCESS_DATA_RW,
    ref_count: u32 = 0,
};

var g_ldt: [MAX_SELECTORS]LdtEntry = @splat(.{});
var g_tick_counter = std.atomic.Value(u32).init(1000);
var g_last_error = std.atomic.Value(u32).init(0);

pub fn nextTickMs() u32 {
    return g_tick_counter.fetchAdd(16, .monotonic);
}

pub fn getLastError16() u32 {
    return g_last_error.load(.monotonic);
}

pub fn setLastError16(err: u32) void {
    g_last_error.store(err, .monotonic);
}

fn selectorToIndex(sel: u16) ?usize {
    if ((sel & LDT_TI_RPL3) == 0) return null;
    const raw_idx: u16 = sel >> 3;
    if (raw_idx < SELECTOR_BASE_INDEX) return null;
    const idx: usize = @intCast(raw_idx - SELECTOR_BASE_INDEX);
    if (idx >= MAX_SELECTORS) return null;
    return idx;
}

fn indexToSelector(idx: usize) u16 {
    return ((SELECTOR_BASE_INDEX + @as(u16, @intCast(idx))) << 3) | LDT_TI_RPL3;
}

pub fn allocSelectorArray16(count: u16) u16 {
    if (count == 0 or count > MAX_SELECTORS) return 0;
    const need: usize = count;
    var run_start: usize = 0;
    var run_len: usize = 0;

    for (g_ldt, 0..) |entry, i| {
        if (!entry.in_use) {
            if (run_len == 0) run_start = i;
            run_len += 1;
            if (run_len == need) {
                for (run_start..run_start + need) |j| {
                    g_ldt[j] = .{
                        .in_use = true,
                        .base = 0,
                        .limit = 0xFFFF,
                        .access = ACCESS_DATA_RW,
                        .ref_count = 1,
                    };
                }
                return indexToSelector(run_start);
            }
        } else {
            run_len = 0;
        }
    }
    return 0;
}

pub fn allocSelector16(template_sel: u16) u16 {
    const new_sel = allocSelectorArray16(1);
    if (new_sel == 0) return 0;
    if (template_sel != 0) {
        if (selectorToIndex(template_sel)) |src_idx| {
            if (g_ldt[src_idx].in_use) {
                if (selectorToIndex(new_sel)) |dst_idx| {
                    g_ldt[dst_idx].base = g_ldt[src_idx].base;
                    g_ldt[dst_idx].limit = g_ldt[src_idx].limit;
                    g_ldt[dst_idx].access = g_ldt[src_idx].access;
                }
            }
        }
    }
    return new_sel;
}

pub fn freeSelector16(sel: u16) u16 {
    const idx = selectorToIndex(sel) orelse return sel;
    if (!g_ldt[idx].in_use) return sel;
    g_ldt[idx] = .{};
    return 0;
}

pub fn prestoChangoSelector16(src_sel: u16, dst_sel: u16) u16 {
    const src_idx = selectorToIndex(src_sel) orelse return 0;
    const dst_idx = selectorToIndex(dst_sel) orelse return 0;
    if (!g_ldt[src_idx].in_use) return 0;
    g_ldt[dst_idx].in_use = true;
    g_ldt[dst_idx].base = g_ldt[src_idx].base;
    g_ldt[dst_idx].limit = g_ldt[src_idx].limit;
    g_ldt[dst_idx].access = g_ldt[src_idx].access ^ 0x0008; // Toggle code/data bit
    if (g_ldt[dst_idx].ref_count == 0) g_ldt[dst_idx].ref_count = 1;
    return dst_sel;
}

pub fn getSelectorBase16(sel: u16) u32 {
    const idx = selectorToIndex(sel) orelse return 0;
    if (!g_ldt[idx].in_use) return 0;
    return @truncate(g_ldt[idx].base);
}

pub fn getSelectorBaseFull(sel: u16) usize {
    const idx = selectorToIndex(sel) orelse return 0;
    if (!g_ldt[idx].in_use) return 0;
    return g_ldt[idx].base;
}

pub fn setSelectorBase16(sel: u16, base: u32) u16 {
    const idx = selectorToIndex(sel) orelse return 0;
    if (!g_ldt[idx].in_use) return 0;
    g_ldt[idx].base = @as(usize, base);
    return sel;
}

pub fn setSelectorBaseFull(sel: u16, base: usize) u16 {
    const idx = selectorToIndex(sel) orelse return 0;
    if (!g_ldt[idx].in_use) return 0;
    g_ldt[idx].base = base;
    return sel;
}

pub fn getSelectorLimit16(sel: u16) u32 {
    const idx = selectorToIndex(sel) orelse return 0;
    if (!g_ldt[idx].in_use) return 0;
    return g_ldt[idx].limit;
}

pub fn setSelectorLimit16(sel: u16, limit: u32) u16 {
    const idx = selectorToIndex(sel) orelse return 0;
    if (!g_ldt[idx].in_use) return 0;
    g_ldt[idx].limit = limit;
    return 0;
}

pub fn selectorAccessRights16(sel: u16, op: u16, rights: u16) u16 {
    const idx = selectorToIndex(sel) orelse return 0;
    if (!g_ldt[idx].in_use) return 0;
    if (op == 0) {
        return g_ldt[idx].access;
    }
    g_ldt[idx].access = rights;
    return 0;
}

/// Map flat linear pointer to 16:16 SEGPTR (selector in high word, offset 0 in low word).
pub fn mapLS(ptr: ?*const anyopaque) u32 {
    const p = ptr orelse return 0;
    const addr = @intFromPtr(p);
    // Reuse existing selector if base already matches
    for (&g_ldt, 0..) |*entry, i| {
        if (entry.in_use and entry.base == addr) {
            entry.ref_count += 1;
            return @as(u32, indexToSelector(i)) << 16;
        }
    }
    const sel = allocSelectorArray16(1);
    if (sel == 0) return 0;
    _ = setSelectorBaseFull(sel, addr);
    _ = setSelectorLimit16(sel, 0xFFFF);
    return @as(u32, sel) << 16;
}

pub fn unMapLS(segptr: u32) void {
    const sel: u16 = @truncate(segptr >> 16);
    const idx = selectorToIndex(sel) orelse return;
    if (!g_ldt[idx].in_use) return;
    if (g_ldt[idx].ref_count > 1) {
        g_ldt[idx].ref_count -= 1;
    } else {
        g_ldt[idx] = .{};
    }
}

/// Map 16:16 SEGPTR back to flat linear pointer.
pub fn mapSL(segptr: u32) ?*anyopaque {
    if (segptr == 0) return null;
    const sel: u16 = @truncate(segptr >> 16);
    const off: usize = @intCast(segptr & 0xFFFF);
    const idx = selectorToIndex(sel) orelse return null;
    if (!g_ldt[idx].in_use) return null;
    if (g_ldt[idx].base == 0) return null;
    if (off > g_ldt[idx].limit) return null;
    return @ptrFromInt(g_ldt[idx].base + off);
}

// ============================================================================
// 2. 16-bit Global & Local Heaps + Atom Table
// ============================================================================

pub const GMEM_FIXED: u16 = 0x0000;
pub const GMEM_MOVEABLE: u16 = 0x0002;
pub const GMEM_ZEROINIT: u16 = 0x0040;
pub const GMEM_DISCARDABLE: u16 = 0x0100;
pub const GMEM_SHARE: u16 = 0x2000;

pub const GLOBAL_SLOTS: usize = 64;
pub const GLOBAL_SLOT_CAP: usize = 4096;

pub const GlobalBlock16 = struct {
    in_use: bool = false,
    handle: u16 = 0, // Matches its LDT selector
    owner: u16 = 0x0047,
    flags: u16 = 0,
    size: u32 = 0,
    lock_count: u16 = 0,
    wire_count: u16 = 0,
    data: [GLOBAL_SLOT_CAP]u8 = @splat(0),
};

var g_global_heap: [GLOBAL_SLOTS]GlobalBlock16 = @splat(.{});

fn findGlobalBlock(hmem: u16) ?*GlobalBlock16 {
    if (hmem == 0) return null;
    for (&g_global_heap) |*blk| {
        if (blk.in_use and blk.handle == hmem) return blk;
    }
    return null;
}

pub fn globalAlloc16(flags: u16, size: u32) u16 {
    const alloc_size: u32 = if (size == 0) 16 else size;
    if (alloc_size > GLOBAL_SLOT_CAP) return 0;

    for (&g_global_heap) |*blk| {
        if (!blk.in_use) {
            const sel = allocSelectorArray16(1);
            if (sel == 0) return 0;
            blk.in_use = true;
            blk.handle = sel;
            blk.owner = getCurrentTask16();
            blk.flags = flags;
            blk.size = alloc_size;
            blk.lock_count = 0;
            blk.wire_count = 0;
            if ((flags & GMEM_ZEROINIT) != 0) {
                @memset(blk.data[0..alloc_size], 0);
            }
            _ = setSelectorBaseFull(sel, @intFromPtr(&blk.data[0]));
            _ = setSelectorLimit16(sel, alloc_size - 1);
            return sel;
        }
    }
    return 0;
}

pub fn globalReAlloc16(hmem: u16, new_size: u32, flags: u16) u16 {
    const blk = findGlobalBlock(hmem) orelse return 0;
    const sz: u32 = if (new_size == 0) 16 else new_size;
    if (sz > GLOBAL_SLOT_CAP) return 0;
    if ((flags & GMEM_ZEROINIT) != 0 and sz > blk.size) {
        @memset(blk.data[blk.size..sz], 0);
    }
    blk.size = sz;
    blk.flags = (blk.flags & ~@as(u16, 0x0100)) | (flags & 0x0100);
    _ = setSelectorLimit16(blk.handle, sz - 1);
    return blk.handle;
}

pub fn globalFree16(hmem: u16) u16 {
    const blk = findGlobalBlock(hmem) orelse return hmem;
    const sel = blk.handle;
    blk.in_use = false;
    blk.handle = 0;
    blk.size = 0;
    blk.lock_count = 0;
    blk.wire_count = 0;
    _ = freeSelector16(sel);
    return 0;
}

pub fn globalLock16(hmem: u16) u32 {
    const blk = findGlobalBlock(hmem) orelse return 0;
    if (blk.lock_count < 0xFF) blk.lock_count += 1;
    return @as(u32, blk.handle) << 16;
}

pub fn globalLockPtr16(hmem: u16) ?*anyopaque {
    const blk = findGlobalBlock(hmem) orelse return null;
    if (blk.lock_count < 0xFF) blk.lock_count += 1;
    return @ptrCast(&blk.data[0]);
}

pub fn globalUnlock16(hmem: u16) u16 {
    const blk = findGlobalBlock(hmem) orelse return 0;
    if (blk.lock_count > 0) blk.lock_count -= 1;
    return blk.lock_count;
}

pub fn globalSize16(hmem: u16) u32 {
    const blk = findGlobalBlock(hmem) orelse return 0;
    return blk.size;
}

pub fn globalHandle16(sel: u16) u32 {
    const blk = findGlobalBlock(sel) orelse return 0;
    return (@as(u32, blk.handle) << 16) | blk.handle;
}

pub fn globalFlags16(hmem: u16) u16 {
    const blk = findGlobalBlock(hmem) orelse return 0xFFFF;
    return (blk.flags & 0xFF00) | (blk.lock_count & 0x00FF);
}

pub fn globalFix16(hmem: u16) void {
    if (findGlobalBlock(hmem)) |blk| {
        if (blk.lock_count < 0xFF) blk.lock_count += 1;
    }
}

pub fn globalUnfix16(hmem: u16) u16 {
    return globalUnlock16(hmem);
}

pub fn globalWire16(hmem: u16) u32 {
    const blk = findGlobalBlock(hmem) orelse return 0;
    if (blk.wire_count < 0xFF) blk.wire_count += 1;
    return globalLock16(hmem);
}

pub fn globalUnWire16(hmem: u16) u16 {
    const blk = findGlobalBlock(hmem) orelse return 0;
    if (blk.wire_count > 0) blk.wire_count -= 1;
    return globalUnlock16(hmem);
}

pub fn globalCompact16(_: u32) u32 {
    var free_slots: u32 = 0;
    for (g_global_heap) |blk| {
        if (!blk.in_use) free_slots += 1;
    }
    return free_slots * @as(u32, GLOBAL_SLOT_CAP);
}

pub fn countGlobalBlocks() u32 {
    var n: u32 = 0;
    for (g_global_heap) |blk| {
        if (blk.in_use) n += 1;
    }
    return n;
}

// Local 16-bit Heap
pub const LOCAL_SLOTS: usize = 64;
pub const LOCAL_SLOT_CAP: usize = 512;

pub const LocalBlock16 = struct {
    in_use: bool = false,
    handle: u16 = 0,
    flags: u16 = 0,
    size: u16 = 0,
    lock_count: u16 = 0,
    data: [LOCAL_SLOT_CAP]u8 = @splat(0),
};

var g_local_heap: [LOCAL_SLOTS]LocalBlock16 = @splat(.{});

fn findLocalBlock(hmem: u16) ?*LocalBlock16 {
    if (hmem == 0) return null;
    for (&g_local_heap) |*blk| {
        if (blk.in_use and blk.handle == hmem) return blk;
    }
    return null;
}

pub fn localInit16(_: u16, _: u16, _: u16) u16 {
    return 1;
}

pub fn localAlloc16(flags: u16, bytes: u16) u16 {
    const sz: u16 = if (bytes == 0) 8 else bytes;
    if (sz > LOCAL_SLOT_CAP) return 0;
    for (&g_local_heap, 0..) |*blk, i| {
        if (!blk.in_use) {
            blk.in_use = true;
            blk.handle = 0x2000 + @as(u16, @intCast(i * 8));
            blk.flags = flags;
            blk.size = sz;
            blk.lock_count = 0;
            if ((flags & GMEM_ZEROINIT) != 0) {
                @memset(blk.data[0..sz], 0);
            }
            return blk.handle;
        }
    }
    return 0;
}

pub fn localReAlloc16(hmem: u16, bytes: u16, flags: u16) u16 {
    const blk = findLocalBlock(hmem) orelse return 0;
    const sz: u16 = if (bytes == 0) 8 else bytes;
    if (sz > LOCAL_SLOT_CAP) return 0;
    if ((flags & GMEM_ZEROINIT) != 0 and sz > blk.size) {
        @memset(blk.data[blk.size..sz], 0);
    }
    blk.size = sz;
    return blk.handle;
}

pub fn localFree16(hmem: u16) u16 {
    const blk = findLocalBlock(hmem) orelse return hmem;
    blk.in_use = false;
    blk.handle = 0;
    blk.size = 0;
    blk.lock_count = 0;
    return 0;
}

pub fn localLock16(hmem: u16) u16 {
    const blk = findLocalBlock(hmem) orelse return 0;
    if (blk.lock_count < 0xFF) blk.lock_count += 1;
    return blk.handle;
}

pub fn localUnlock16(hmem: u16) u16 {
    const blk = findLocalBlock(hmem) orelse return 0;
    if (blk.lock_count > 0) blk.lock_count -= 1;
    return if (blk.lock_count == 0) 0 else 1;
}

pub fn localSize16(hmem: u16) u16 {
    const blk = findLocalBlock(hmem) orelse return 0;
    return blk.size;
}

pub fn localFlags16(hmem: u16) u16 {
    const blk = findLocalBlock(hmem) orelse return 0xFFFF;
    return (blk.flags & 0xFF00) | (blk.lock_count & 0x00FF);
}

pub fn localCompact16(_: u16) u16 {
    var free_slots: u16 = 0;
    for (g_local_heap) |blk| {
        if (!blk.in_use) free_slots += 1;
    }
    return free_slots * @as(u16, LOCAL_SLOT_CAP);
}

pub fn localCountFree16() u16 {
    return localCompact16(0);
}

pub fn localHeapSize16() u16 {
    return @intCast(LOCAL_SLOTS * LOCAL_SLOT_CAP);
}

// 16-bit Global & Local Atom Table
pub const MAX_ATOMS: usize = 64;
pub const ATOM_BASE: u16 = 0xC000;

const AtomEntry16 = struct {
    in_use: bool = false,
    ref_count: u16 = 0,
    len: u8 = 0,
    name: [128]u8 = @splat(0),
};

var g_atoms: [MAX_ATOMS]AtomEntry16 = @splat(.{});

pub fn globalAddAtom16(name_ptr: ?[*:0]const u8) u16 {
    const raw = cStrSlice(name_ptr);
    if (raw.len == 0) return 0;
    if (raw[0] == '#') {
        const parsed = std.fmt.parseInt(u16, raw[1..], 10) catch 0;
        if (parsed != 0 and parsed < ATOM_BASE) return parsed;
    }
    const len = @min(raw.len, 127);
    const slice = raw[0..len];

    for (&g_atoms, 0..) |*a, i| {
        if (a.in_use and eqlAsciiIgnoreCase(a.name[0..a.len], slice)) {
            a.ref_count +|= 1;
            return ATOM_BASE + @as(u16, @intCast(i));
        }
    }
    for (&g_atoms, 0..) |*a, i| {
        if (!a.in_use) {
            a.in_use = true;
            a.ref_count = 1;
            a.len = @intCast(len);
            @memcpy(a.name[0..len], slice);
            a.name[len] = 0;
            return ATOM_BASE + @as(u16, @intCast(i));
        }
    }
    return 0;
}

pub fn globalFindAtom16(name_ptr: ?[*:0]const u8) u16 {
    const raw = cStrSlice(name_ptr);
    if (raw.len == 0) return 0;
    if (raw[0] == '#') {
        const parsed = std.fmt.parseInt(u16, raw[1..], 10) catch 0;
        if (parsed != 0 and parsed < ATOM_BASE) return parsed;
    }
    for (g_atoms, 0..) |a, i| {
        if (a.in_use and eqlAsciiIgnoreCase(a.name[0..a.len], raw)) {
            return ATOM_BASE + @as(u16, @intCast(i));
        }
    }
    return 0;
}

pub fn globalDeleteAtom16(atom: u16) u16 {
    if (atom < ATOM_BASE) return 0;
    const idx: usize = @intCast(atom - ATOM_BASE);
    if (idx >= MAX_ATOMS or !g_atoms[idx].in_use) return atom;
    if (g_atoms[idx].ref_count > 1) {
        g_atoms[idx].ref_count -= 1;
    } else {
        g_atoms[idx] = .{};
    }
    return 0;
}

pub fn globalGetAtomName16(atom: u16, buf: ?[*]u8, size: u16) u16 {
    const dst = buf orelse return 0;
    if (size == 0) return 0;
    if (atom < ATOM_BASE) {
        var tmp: [16]u8 = undefined;
        const formatted = std.fmt.bufPrint(&tmp, "#{d}", .{atom}) catch return 0;
        return copyCString(dst[0..size], formatted);
    }
    const idx: usize = @intCast(atom - ATOM_BASE);
    if (idx >= MAX_ATOMS or !g_atoms[idx].in_use) return 0;
    const a = &g_atoms[idx];
    return copyCString(dst[0..size], a.name[0..a.len]);
}

// ============================================================================
// 3. 16-bit Module/Task Descriptors, Version & System Info
// ============================================================================

pub const WIN16_VERSION_95: u32 = 0x07005F03; // Win 3.95 (Win95) + DOS 7.00
pub const WIN16_EXE_VERSION: u16 = 0x035F;

pub const WF_PMODE: u32 = 0x0001;
pub const WF_CPU286: u32 = 0x0002;
pub const WF_CPU386: u32 = 0x0004;
pub const WF_CPU486: u32 = 0x0008;
pub const WF_ENHANCED: u32 = 0x0020;
pub const WF_80x87: u32 = 0x0400;
pub const WF_WINNT: u32 = 0x4000;

pub const ModuleDesc16 = struct {
    in_use: bool = false,
    hmodule: u16 = 0,
    usage: u16 = 0,
    name_len: u8 = 0,
    name: [32]u8 = @splat(0),
    path_len: u8 = 0,
    path: [128]u8 = @splat(0),
};

pub const TaskDesc16 = struct {
    in_use: bool = false,
    htask: u16 = 0,
    hinst: u16 = 0,
    hmodule: u16 = 0,
    hqueue: u16 = 0,
    parent: u16 = 0,
    name_len: u8 = 0,
    name: [16]u8 = @splat(0),
};

pub const MAX_MODULES: usize = 32;
pub const MAX_TASKS: usize = 16;

var g_modules_init = std.atomic.Value(u32).init(0);
var g_modules: [MAX_MODULES]ModuleDesc16 = @splat(.{});
var g_tasks: [MAX_TASKS]TaskDesc16 = @splat(.{});
var g_win16_lock_level = std.atomic.Value(u32).init(0);

fn initBuiltinModulesAndTasks() void {
    if (g_modules_init.swap(1, .acq_rel) != 0) return;
    const builtins = [_]struct { h: u16, name: []const u8, path: []const u8 }{
        .{ .h = 0x0107, .name = "KERNEL", .path = "C:\\WINDOWS\\SYSTEM\\KRNL386.EXE" },
        .{ .h = 0x0117, .name = "USER", .path = "C:\\WINDOWS\\SYSTEM\\USER.EXE" },
        .{ .h = 0x0127, .name = "GDI", .path = "C:\\WINDOWS\\SYSTEM\\GDI.EXE" },
        .{ .h = 0x0137, .name = "SYSTEM", .path = "C:\\WINDOWS\\SYSTEM\\SYSTEM.DRV" },
        .{ .h = 0x0147, .name = "MMSYSTEM", .path = "C:\\WINDOWS\\SYSTEM\\MMSYSTEM.DLL" },
        .{ .h = 0x0157, .name = "SHELL", .path = "C:\\WINDOWS\\SYSTEM\\SHELL.DLL" },
    };
    for (builtins, 0..) |b, i| {
        g_modules[i].in_use = true;
        g_modules[i].hmodule = b.h;
        g_modules[i].usage = 1;
        g_modules[i].name_len = @intCast(copyCString(&g_modules[i].name, b.name));
        g_modules[i].path_len = @intCast(copyCString(&g_modules[i].path, b.path));
    }
    g_tasks[0].in_use = true;
    g_tasks[0].htask = 0x0047;
    g_tasks[0].hinst = 0x0107;
    g_tasks[0].hmodule = 0x0107;
    g_tasks[0].hqueue = 0x0207;
    g_tasks[0].parent = 0;
    g_tasks[0].name_len = @intCast(copyCString(&g_tasks[0].name, "VODKA16"));
}

pub fn getVersion16() u32 {
    return WIN16_VERSION_95;
}

pub fn getExeVersion16() u16 {
    return WIN16_EXE_VERSION;
}

pub fn getWinFlags16() u32 {
    return WF_PMODE | WF_CPU386 | WF_CPU486 | WF_ENHANCED | WF_80x87 | WF_WINNT;
}

pub fn getCurrentTask16() u16 {
    initBuiltinModulesAndTasks();
    return g_tasks[0].htask;
}

pub fn isTask16(htask: u16) u16 {
    initBuiltinModulesAndTasks();
    for (g_tasks) |t| {
        if (t.in_use and t.htask == htask) return 1;
    }
    return 0;
}

pub fn getNumTasks16() u16 {
    initBuiltinModulesAndTasks();
    var count: u16 = 0;
    for (g_tasks) |t| {
        if (t.in_use) count += 1;
    }
    return count;
}

pub fn getModuleHandle16(name_ptr: ?[*:0]const u8) u16 {
    initBuiltinModulesAndTasks();
    const q = cStrSlice(name_ptr);
    if (q.len == 0) return g_modules[0].hmodule;
    for (g_modules) |m| {
        if (!m.in_use) continue;
        if (eqlAsciiIgnoreCase(m.name[0..m.name_len], q) or eqlAsciiIgnoreCase(m.path[0..m.path_len], q)) {
            return m.hmodule;
        }
    }
    return 0;
}

pub fn getModuleUsage16(hmod: u16) u16 {
    initBuiltinModulesAndTasks();
    for (g_modules) |m| {
        if (m.in_use and m.hmodule == hmod) return m.usage;
    }
    return 0;
}

pub fn getModuleFileName16(hmod: u16, buf: ?[*]u8, max_len: i16) i16 {
    initBuiltinModulesAndTasks();
    const dst = buf orelse return 0;
    if (max_len <= 0) return 0;
    const cap: usize = @intCast(max_len);
    for (g_modules) |m| {
        if (m.in_use and m.hmodule == hmod) {
            return @intCast(copyCString(dst[0..cap], m.path[0..m.path_len]));
        }
    }
    return @intCast(copyCString(dst[0..cap], "C:\\WINDOWS\\SYSTEM\\VODKA16.EXE"));
}

pub fn loadLibrary16(name_ptr: ?[*:0]const u8) u16 {
    initBuiltinModulesAndTasks();
    const raw = cStrSlice(name_ptr);
    if (raw.len == 0) return 2; // File not found (< 32 = error in Win16)
    for (&g_modules) |*m| {
        if (m.in_use and (eqlAsciiIgnoreCase(m.name[0..m.name_len], raw) or eqlAsciiIgnoreCase(m.path[0..m.path_len], raw))) {
            m.usage +|= 1;
            return m.hmodule;
        }
    }
    for (&g_modules, 0..) |*m, i| {
        if (!m.in_use) {
            m.in_use = true;
            m.hmodule = 0x0107 + @as(u16, @intCast(i * 16));
            m.usage = 1;
            m.name_len = @intCast(copyCString(&m.name, raw));
            m.path_len = @intCast(copyCString(&m.path, raw));
            return m.hmodule;
        }
    }
    return 0; // Out of memory
}

pub fn freeLibrary16(hmod: u16) void {
    initBuiltinModulesAndTasks();
    for (&g_modules) |*m| {
        if (m.in_use and m.hmodule == hmod) {
            if (m.usage > 1) {
                m.usage -= 1;
            } else if (hmod >= 0x0167) {
                m.in_use = false;
                m.usage = 0;
            }
            return;
        }
    }
}

pub fn getWindowsDirectory16(buf: ?[*]u8, size: u16) u16 {
    const dst = buf orelse return 0;
    if (size == 0) return 0;
    return copyCString(dst[0..size], "C:\\WINDOWS");
}

pub fn getSystemDirectory16(buf: ?[*]u8, size: u16) u16 {
    const dst = buf orelse return 0;
    if (size == 0) return 0;
    return copyCString(dst[0..size], "C:\\WINDOWS\\SYSTEM");
}

pub fn getSystemMetrics16(index: i16) i16 {
    return switch (index) {
        0 => 1024, // SM_CXSCREEN
        1 => 768, // SM_CYSCREEN
        2 => 16, // SM_CXVSCROLL
        3 => 16, // SM_CYHSCROLL
        4 => 19, // SM_CYCAPTION
        5 => 1, // SM_CXBORDER
        6 => 1, // SM_CYBORDER
        7 => 3, // SM_CXDLGFRAME
        8 => 3, // SM_CYDLGFRAME
        9 => 16, // SM_CYVTHUMB
        10 => 16, // SM_CXHTHUMB
        11 => 32, // SM_CXICON
        12 => 32, // SM_CYICON
        13 => 32, // SM_CXCURSOR
        14 => 32, // SM_CYCURSOR
        15 => 19, // SM_CYMENU
        16 => 1024, // SM_CXFULLSCREEN
        17 => 749, // SM_CYFULLSCREEN
        19 => 1, // SM_MOUSEPRESENT
        20 => 16, // SM_CYVSCROLL
        21 => 16, // SM_CXHSCROLL
        22 => 0, // SM_DEBUG
        23 => 0, // SM_SWAPBUTTON
        28 => 112, // SM_CXMIN
        29 => 27, // SM_CYMIN
        30 => 18, // SM_CXSIZE
        31 => 18, // SM_CYSIZE
        32 => 4, // SM_CXFRAME
        33 => 4, // SM_CYFRAME
        36 => 4, // SM_CXDOUBLECLK
        37 => 4, // SM_CYDOUBLECLK
        43 => 3, // SM_CMOUSEBUTTONS
        else => 0,
    };
}

pub fn enterSysLevel() void {
    _ = g_win16_lock_level.fetchAdd(1, .acq_rel);
}

pub fn leaveSysLevel() void {
    const cur = g_win16_lock_level.load(.monotonic);
    if (cur > 0) _ = g_win16_lock_level.fetchSub(1, .acq_rel);
}

pub fn confirmWin16Lock() u32 {
    return g_win16_lock_level.load(.monotonic);
}

// ============================================================================
// 4. 16-bit User/Window/Rect & GDI16 DC/Object State
// ============================================================================

pub const RECT16 = extern struct {
    left: i16,
    top: i16,
    right: i16,
    bottom: i16,
};

pub const POINT16 = extern struct {
    x: i16,
    y: i16,
};

pub const Window16 = struct {
    in_use: bool = false,
    hwnd: u16 = 0,
    parent: u16 = 0,
    style: u32 = 0,
    visible: bool = false,
    enabled: bool = true,
    rect: RECT16 = .{ .left = 0, .top = 0, .right = 320, .bottom = 240 },
    title_len: u8 = 0,
    title: [64]u8 = @splat(0),
    class_len: u8 = 0,
    class_name: [32]u8 = @splat(0),
};

pub const MAX_WINDOWS16: usize = 32;
var g_windows16: [MAX_WINDOWS16]Window16 = @splat(.{});
var g_focus_hwnd: u16 = 0;
var g_active_hwnd: u16 = 0;
var g_capture_hwnd: u16 = 0;
var g_cursor_pos: POINT16 = .{ .x = 512, .y = 384 };
var g_dblclick_ms: u16 = 500;

pub fn createWindow16(
    class_name: ?[*:0]const u8,
    title: ?[*:0]const u8,
    style: u32,
    x: i16,
    y: i16,
    w: i16,
    h: i16,
    parent: u16,
) u16 {
    for (&g_windows16, 0..) |*win, i| {
        if (!win.in_use) {
            win.* = .{
                .in_use = true,
                .hwnd = 0x0400 + @as(u16, @intCast(i * 4)),
                .parent = parent,
                .style = style,
                .visible = (style & 0x10000000) != 0,
                .enabled = (style & 0x08000000) == 0,
                .rect = .{
                    .left = x,
                    .top = y,
                    .right = x +| @max(w, @as(i16, 0)),
                    .bottom = y +| @max(h, @as(i16, 0)),
                },
            };
            win.title_len = @intCast(copyCString(&win.title, cStrSlice(title)));
            win.class_len = @intCast(copyCString(&win.class_name, cStrSlice(class_name)));
            if (g_active_hwnd == 0) g_active_hwnd = win.hwnd;
            return win.hwnd;
        }
    }
    return 0;
}

pub fn findWindowSlot16(hwnd: u16) ?*Window16 {
    if (hwnd == 0) return null;
    for (&g_windows16) |*win| {
        if (win.in_use and win.hwnd == hwnd) return win;
    }
    return null;
}

pub fn destroyWindow16(hwnd: u16) u16 {
    const win = findWindowSlot16(hwnd) orelse return 0;
    win.in_use = false;
    if (g_focus_hwnd == hwnd) g_focus_hwnd = 0;
    if (g_active_hwnd == hwnd) g_active_hwnd = 0;
    if (g_capture_hwnd == hwnd) g_capture_hwnd = 0;
    return 1;
}

pub fn setFocus16(hwnd: u16) u16 {
    const prev = g_focus_hwnd;
    g_focus_hwnd = hwnd;
    return prev;
}

pub fn getFocus16() u16 {
    return g_focus_hwnd;
}

pub fn setActiveWindow16(hwnd: u16) u16 {
    const prev = g_active_hwnd;
    g_active_hwnd = hwnd;
    return prev;
}

pub fn getActiveWindow16() u16 {
    return g_active_hwnd;
}

pub fn setCapture16(hwnd: u16) u16 {
    const prev = g_capture_hwnd;
    g_capture_hwnd = hwnd;
    return prev;
}

pub fn releaseCapture16() u16 {
    g_capture_hwnd = 0;
    return 1;
}

pub fn getCursorPos16(pt: ?*POINT16) void {
    if (pt) |p| p.* = g_cursor_pos;
}

pub fn setCursorPos16(x: i16, y: i16) void {
    g_cursor_pos = .{ .x = x, .y = y };
}

pub fn getDoubleClickTime16() u16 {
    return g_dblclick_ms;
}

pub fn setDoubleClickTime16(ms: u16) void {
    g_dblclick_ms = if (ms == 0) 500 else ms;
}

// GDI16 DC & Object Table
pub const GdiObjType = enum(u8) {
    none = 0,
    pen = 1,
    brush = 2,
    font = 3,
    bitmap = 4,
    region = 5,
    palette = 6,
};

pub const GdiObject16 = struct {
    in_use: bool = false,
    handle: u16 = 0,
    kind: GdiObjType = .none,
    color: u32 = 0,
    width: i16 = 0,
    height: i16 = 0,
    bpp: u16 = 0,
};

pub const GdiDC16 = struct {
    in_use: bool = false,
    hdc: u16 = 0,
    bk_color: u32 = 0x00FFFFFF,
    text_color: u32 = 0x00000000,
    bk_mode: u16 = 2, // OPAQUE
    map_mode: u16 = 1, // MM_TEXT
    rop2: u16 = 13, // R2_COPYPEN
    poly_fill: u16 = 1,
    stretch_mode: u16 = 1,
    cur_x: i16 = 0,
    cur_y: i16 = 0,
    sel_pen: u16 = 0x8007,
    sel_brush: u16 = 0x8000,
    sel_font: u16 = 0x800D,
    sel_bitmap: u16 = 0,
    save_depth: i16 = 0,
};

pub const MAX_GDI_DCS: usize = 32;
pub const MAX_GDI_OBJS: usize = 64;

var g_gdi_dcs: [MAX_GDI_DCS]GdiDC16 = @splat(.{});
var g_gdi_objs: [MAX_GDI_OBJS]GdiObject16 = @splat(.{});

pub fn createDC16() u16 {
    for (&g_gdi_dcs, 0..) |*dc, i| {
        if (!dc.in_use) {
            dc.* = .{
                .in_use = true,
                .hdc = 0x0800 + @as(u16, @intCast(i * 4)),
            };
            return dc.hdc;
        }
    }
    return 0;
}

pub fn findDC16(hdc: u16) ?*GdiDC16 {
    if (hdc == 0) return null;
    for (&g_gdi_dcs) |*dc| {
        if (dc.in_use and dc.hdc == hdc) return dc;
    }
    return null;
}

pub fn deleteDC16(hdc: u16) u16 {
    const dc = findDC16(hdc) orelse return 0;
    dc.in_use = false;
    return 1;
}

pub fn createGdiObject16(kind: GdiObjType, color: u32, w: i16, h: i16, bpp: u16) u16 {
    for (&g_gdi_objs, 0..) |*obj, i| {
        if (!obj.in_use) {
            obj.* = .{
                .in_use = true,
                .handle = 0x0C00 + @as(u16, @intCast(i * 4)),
                .kind = kind,
                .color = color,
                .width = w,
                .height = h,
                .bpp = bpp,
            };
            return obj.handle;
        }
    }
    return 0;
}

pub fn findGdiObject16(hobj: u16) ?*GdiObject16 {
    if (hobj == 0) return null;
    for (&g_gdi_objs) |*obj| {
        if (obj.in_use and obj.handle == hobj) return obj;
    }
    return null;
}

pub fn deleteGdiObject16(hobj: u16) u16 {
    if (hobj >= 0x8000 and hobj <= 0x8010) return 1; // Stock object
    const obj = findGdiObject16(hobj) orelse return 0;
    obj.in_use = false;
    return 1;
}

pub fn selectObject16(hdc: u16, hobj: u16) u16 {
    const dc = findDC16(hdc) orelse return 0;
    if (hobj >= 0x8000 and hobj <= 0x8010) {
        const stock_id = hobj - 0x8000;
        if (stock_id <= 5) {
            const prev = dc.sel_brush;
            dc.sel_brush = hobj;
            return prev;
        } else if (stock_id <= 8) {
            const prev = dc.sel_pen;
            dc.sel_pen = hobj;
            return prev;
        } else {
            const prev = dc.sel_font;
            dc.sel_font = hobj;
            return prev;
        }
    }
    const obj = findGdiObject16(hobj) orelse return 0;
    return switch (obj.kind) {
        .pen => blk: {
            const p = dc.sel_pen;
            dc.sel_pen = hobj;
            break :blk p;
        },
        .brush => blk: {
            const p = dc.sel_brush;
            dc.sel_brush = hobj;
            break :blk p;
        },
        .font => blk: {
            const p = dc.sel_font;
            dc.sel_font = hobj;
            break :blk p;
        },
        .bitmap => blk: {
            const p = dc.sel_bitmap;
            dc.sel_bitmap = hobj;
            break :blk p;
        },
        else => hobj,
    };
}

pub fn getDeviceCaps16(_: u16, cap: i16) i16 {
    return switch (cap) {
        0 => 0x030A, // DRIVERVERSION
        2 => 1, // TECHNOLOGY = DT_RASDISPLAY
        4 => 320, // HORZSIZE mm
        6 => 240, // VERTSIZE mm
        8 => 1024, // HORZRES
        10 => 768, // VERTRES
        12 => 32, // BITSPIXEL
        14 => 1, // PLANES
        16 => -1, // NUMBRUSHES
        18 => -1, // NUMPENS
        24 => -1, // NUMCOLORS
        88 => 96, // LOGPIXELSX
        90 => 96, // LOGPIXELSY
        104 => 256, // SIZEPALETTE
        106 => 20, // NUMRESERVED
        108 => 24, // COLORRES
        else => 0,
    };
}

// ============================================================================
// 5. Toolhelp16 & VDM Debug (vdmdbg.dll) & Win32s (w32skrnl / w32sys)
// ============================================================================

pub const WIN32SINFO16 = extern struct {
    bMajor: u8,
    bMinor: u8,
    wBuildNumber: u16,
    fDebug: u16,
};

pub const MODULEENTRY16 = extern struct {
    dwSize: u32,
    szModule: [10]u8,
    hModule: u16,
    wcUsage: u16,
    szExePath: [256]u8,
    wNext: u16,
};

pub const TASKENTRY16 = extern struct {
    dwSize: u32,
    hTask: u16,
    hTaskParent: u16,
    hInst: u16,
    hModule: u16,
    wSS: u16,
    wSP: u16,
    wStackTop: u16,
    wStackMinimum: u16,
    wStackBottom: u16,
    wcEvents: u16,
    hQueue: u16,
    szModule: [10]u8,
    wPSPOffset: u16,
    hNext: u16,
};

pub const GLOBALENTRY16 = extern struct {
    dwSize: u32,
    dwAddress: u32,
    dwBlockSize: u32,
    hBlock: u16,
    wcLock: u16,
    wcPageLock: u16,
    wFlags: u16,
    wHeapPresent: u16,
    hOwner: u16,
    wType: u16,
    wData: u16,
    dwNext: u32,
    dwNextAlt: u32,
};

pub const GLOBALINFO16 = extern struct {
    dwSize: u32,
    wcItems: u16,
    wcItemsFree: u16,
    wcItemsLRU: u16,
};

pub const MEMMANINFO16 = extern struct {
    dwSize: u32,
    dwLargestFreeBlock: u32,
    dwMaxPagesAvailable: u32,
    dwMaxPagesLockable: u32,
    dwTotalLinearSpace: u32,
    dwTotalUnlockedPages: u32,
    dwFreePages: u32,
    dwTotalPages: u32,
    dwFreeLinearSpace: u32,
    dwSwapFilePages: u32,
    wPageSize: u16,
};

pub const SYSHEAPINFO16 = extern struct {
    dwSize: u32,
    wUserFreePercent: u16,
    wGDIFreePercent: u16,
    hUserSegment: u16,
    hGDISegment: u16,
};

pub fn toolhelpModuleAt(idx: usize, out: *MODULEENTRY16) bool {
    initBuiltinModulesAndTasks();
    var i = idx;
    while (i < MAX_MODULES) : (i += 1) {
        if (g_modules[i].in_use) {
            const m = &g_modules[i];
            out.hModule = m.hmodule;
            out.wcUsage = m.usage;
            _ = copyCString(&out.szModule, m.name[0..m.name_len]);
            _ = copyCString(&out.szExePath, m.path[0..m.path_len]);
            out.wNext = @intCast(i + 1);
            return true;
        }
    }
    return false;
}

pub fn toolhelpTaskAt(idx: usize, out: *TASKENTRY16) bool {
    initBuiltinModulesAndTasks();
    var i = idx;
    while (i < MAX_TASKS) : (i += 1) {
        if (g_tasks[i].in_use) {
            const t = &g_tasks[i];
            out.hTask = t.htask;
            out.hTaskParent = t.parent;
            out.hInst = t.hinst;
            out.hModule = t.hmodule;
            out.hQueue = t.hqueue;
            _ = copyCString(&out.szModule, t.name[0..t.name_len]);
            out.hNext = @intCast(i + 1);
            return true;
        }
    }
    return false;
}

pub fn toolhelpGlobalAt(idx: usize, out: *GLOBALENTRY16) bool {
    var i = idx;
    while (i < GLOBAL_SLOTS) : (i += 1) {
        if (g_global_heap[i].in_use) {
            const b = &g_global_heap[i];
            out.dwAddress = getSelectorBase16(b.handle);
            out.dwBlockSize = b.size;
            out.hBlock = b.handle;
            out.wcLock = b.lock_count;
            out.wcPageLock = b.wire_count;
            out.wFlags = b.flags;
            out.wHeapPresent = 1;
            out.hOwner = b.owner;
            out.wType = 1;
            out.wData = 0;
            out.dwNext = @intCast(i + 1);
            out.dwNextAlt = @intCast(i + 1);
            return true;
        }
    }
    return false;
}

pub fn getWin32sInfo(out: ?*WIN32SINFO16) u16 {
    const info = out orelse return 0;
    info.* = .{
        .bMajor = 1,
        .bMinor = 30,
        .wBuildNumber = 172,
        .fDebug = 0,
    };
    return 1;
}

pub const WIN32S_DIR: [*:0]const u8 = "C:\\WINDOWS\\SYSTEM\\WIN32S";

pub fn rtlNtStatusToDosError(status: i32) u32 {
    return switch (status) {
        abi.STATUS_SUCCESS => ERROR_SUCCESS,
        abi.STATUS_NOT_IMPLEMENTED => ERROR_INVALID_FUNCTION,
        abi.STATUS_INVALID_PARAMETER => ERROR_INVALID_PARAMETER,
        abi.STATUS_NO_MEMORY => ERROR_NOT_ENOUGH_MEMORY,
        abi.STATUS_ACCESS_DENIED => abi.ERROR_ACCESS_DENIED,
        abi.STATUS_BUFFER_TOO_SMALL => ERROR_INSUFFICIENT_BUFFER,
        abi.STATUS_OBJECT_NAME_NOT_FOUND => ERROR_FILE_NOT_FOUND,
        else => ERROR_INVALID_FUNCTION,
    };
}

// ============================================================================
// 6. VxD Virtual Device Driver Dispatch Engine (All 9 .vxd Drivers)
// ============================================================================

pub const DIOC_REGISTERS = extern struct {
    reg_EBX: u32,
    reg_EDX: u32,
    reg_ECX: u32,
    reg_EAX: u32,
    reg_EDI: u32,
    reg_ESI: u32,
    reg_Flags: u32,
};

pub const VWIN32_DIOC_GETVERSION: u32 = 0;
pub const VWIN32_DIOC_DOS_IOCTL: u32 = 1;
pub const VWIN32_DIOC_DOS_INT25: u32 = 2;
pub const VWIN32_DIOC_DOS_INT26: u32 = 3;
pub const VWIN32_DIOC_DOS_INT13: u32 = 4;
pub const VWIN32_DIOC_SIMCTRLC: u32 = 5;
pub const VWIN32_DIOC_DOS_DRIVEINFO: u32 = 6;
pub const VWIN32_DIOC_CLOSEHANDLE: u32 = 0xFFFFFFFF;

pub const VMM_GET_VERSION: u32 = 0x00010000;
pub const VMM_GET_CUR_VM_HANDLE: u32 = 0x00010001;
pub const VMM_TEST_CUR_VM_HANDLE: u32 = 0x00010002;
pub const VMM_GET_SYS_VM_HANDLE: u32 = 0x00010003;
pub const VMM_GET_SYSTEM_TIME: u32 = 0x0001003F;
pub const VMM_GET_CRIT_SECTION_STATUS: u32 = 0x00010057;

pub const VWIN32_GET_VERSION: u32 = 0x002A0000;
pub const VWIN32_INT21_DISPATCH: u32 = 0x002A0010;
pub const VWIN32_INT31_DISPATCH: u32 = 0x002A0029;
pub const VWIN32_INT41_DISPATCH: u32 = 0x002A0037;

pub const VTDAPI_GET_VERSION: u32 = 0;
pub const VTDAPI_GET_SYS_TIME: u32 = 1;
pub const VTDAPI_BEGIN_MIN_INT_PERIOD: u32 = 3;
pub const VTDAPI_END_MIN_INT_PERIOD: u32 = 4;
pub const VTDAPI_START_USER_TIMER: u32 = 5;
pub const VTDAPI_STOP_USER_TIMER: u32 = 6;
pub const VTDAPI_GET_INT_TIME: u32 = 7;

var g_vtd_min_period = std.atomic.Value(u32).init(1);
var g_vtd_next_timer = std.atomic.Value(u32).init(1);
var g_monodebg_bytes = std.atomic.Value(u32).init(0);

pub fn vmmVxDCall(service: u32, _: ?*anyopaque) u32 {
    return switch (service) {
        VMM_GET_VERSION => 0x00000400, // VMM 4.00 (Windows 95)
        VMM_GET_CUR_VM_HANDLE, VMM_GET_SYS_VM_HANDLE => 0x00000001,
        VMM_TEST_CUR_VM_HANDLE => 1,
        VMM_GET_SYSTEM_TIME => nextTickMs(),
        VMM_GET_CRIT_SECTION_STATUS => 0,
        else => 0,
    };
}

pub fn dispatchDosInt21(regs: *DIOC_REGISTERS) void {
    const ah: u8 = @truncate((regs.reg_EAX >> 8) & 0xFF);
    regs.reg_Flags &= ~@as(u32, 1); // Clear Carry Flag (success)
    switch (ah) {
        0x19 => {
            // Get Current Default Drive (0=A, 1=B, 2=C)
            regs.reg_EAX = (regs.reg_EAX & 0xFFFFFF00) | 0x02;
        },
        0x2A => {
            // Get System Date: 2026-01-01 (Thu=4)
            regs.reg_ECX = 2026;
            regs.reg_EDX = (1 << 8) | 1;
            regs.reg_EAX = (regs.reg_EAX & 0xFFFFFF00) | 4;
        },
        0x2C => {
            // Get System Time
            const t = nextTickMs();
            const secs: u32 = (t / 1000) % 60;
            const mins: u32 = (t / 60000) % 60;
            const hrs: u32 = (t / 3600000) % 24;
            regs.reg_ECX = (hrs << 8) | mins;
            regs.reg_EDX = (secs << 8) | ((t % 1000) / 10);
        },
        0x30 => {
            // Get DOS Version: 7.00 (Win95)
            regs.reg_EAX = 0x0007; // AL=7, AH=0
            regs.reg_EBX = 0xFF00;
            regs.reg_ECX = 0;
        },
        0x36 => {
            // Get Disk Free Space: 64 sectors/cluster, 512 bytes/sector, 32768 free/total
            regs.reg_EAX = 64;
            regs.reg_EBX = 32768;
            regs.reg_ECX = 512;
            regs.reg_EDX = 65535;
        },
        0x44 => {
            // IOCTL: subfunction in AL
            const al: u8 = @truncate(regs.reg_EAX & 0xFF);
            if (al == 0x08) {
                // Check if block device removable: 1 = fixed disk
                regs.reg_EAX = 1;
            } else if (al == 0x09) {
                // Check if block device remote: 0x0800 = local fixed
                regs.reg_EDX = 0x0800;
            } else {
                regs.reg_EAX = 0;
            }
        },
        else => {
            regs.reg_EAX = 0;
        },
    }
}

pub fn vwin32DeviceIoControl(
    dwIoControlCode: u32,
    lpvInBuffer: ?*const anyopaque,
    cbInBuffer: u32,
    lpvOutBuffer: ?*anyopaque,
    cbOutBuffer: u32,
    lpcbBytesReturned: ?*u32,
    _: ?*anyopaque,
) DllBool {
    if (lpcbBytesReturned) |cb| cb.* = 0;
    switch (dwIoControlCode) {
        VWIN32_DIOC_GETVERSION => {
            if (lpvOutBuffer) |out_ptr| {
                if (cbOutBuffer >= 4) {
                    const out_u32: *align(1) u32 = @ptrCast(out_ptr);
                    out_u32.* = 0x00000400; // Win95 VWIN32 4.00
                    if (lpcbBytesReturned) |cb| cb.* = 4;
                }
            }
            return dllTrue();
        },
        VWIN32_DIOC_DOS_IOCTL, VWIN32_DIOC_DOS_DRIVEINFO => {
            if (lpvInBuffer == null or cbInBuffer < @sizeOf(DIOC_REGISTERS)) return dllFalse();
            const in_regs: *align(1) const DIOC_REGISTERS = @ptrCast(lpvInBuffer.?);
            var regs: DIOC_REGISTERS = in_regs.*;
            dispatchDosInt21(&regs);
            if (lpvOutBuffer) |out_ptr| {
                if (cbOutBuffer >= @sizeOf(DIOC_REGISTERS)) {
                    const out_regs: *align(1) DIOC_REGISTERS = @ptrCast(out_ptr);
                    out_regs.* = regs;
                    if (lpcbBytesReturned) |cb| cb.* = @sizeOf(DIOC_REGISTERS);
                }
            }
            return dllTrue();
        },
        VWIN32_DIOC_DOS_INT25, VWIN32_DIOC_DOS_INT26, VWIN32_DIOC_DOS_INT13 => {
            if (lpvInBuffer == null or cbInBuffer < @sizeOf(DIOC_REGISTERS)) return dllFalse();
            const in_regs: *align(1) const DIOC_REGISTERS = @ptrCast(lpvInBuffer.?);
            var regs: DIOC_REGISTERS = in_regs.*;
            regs.reg_EAX = 0;
            regs.reg_Flags &= ~@as(u32, 1);
            if (lpvOutBuffer) |out_ptr| {
                if (cbOutBuffer >= @sizeOf(DIOC_REGISTERS)) {
                    const out_regs: *align(1) DIOC_REGISTERS = @ptrCast(out_ptr);
                    out_regs.* = regs;
                    if (lpcbBytesReturned) |cb| cb.* = @sizeOf(DIOC_REGISTERS);
                }
            }
            return dllTrue();
        },
        VWIN32_DIOC_SIMCTRLC, VWIN32_DIOC_CLOSEHANDLE => return dllTrue(),
        else => return dllFalse(),
    }
}

pub fn vwin32VxDCall(service: u32, ctx: ?*anyopaque) u32 {
    return switch (service) {
        VWIN32_GET_VERSION => 0x00000400,
        VWIN32_INT21_DISPATCH => blk: {
            if (ctx) |c| {
                const regs_ptr: *align(1) DIOC_REGISTERS = @ptrCast(c);
                var regs: DIOC_REGISTERS = regs_ptr.*;
                dispatchDosInt21(&regs);
                regs_ptr.* = regs;
                break :blk regs.reg_EAX;
            }
            break :blk 0;
        },
        VWIN32_INT31_DISPATCH => 0x0000005A, // DPMI 0.90 version
        VWIN32_INT41_DISPATCH => 0,
        else => 0,
    };
}

pub fn ifsmgrDeviceIoControl(
    dwIoControlCode: u32,
    _: ?*const anyopaque,
    _: u32,
    lpvOutBuffer: ?*anyopaque,
    cbOutBuffer: u32,
    lpcbBytesReturned: ?*u32,
    _: ?*anyopaque,
) DllBool {
    if (lpcbBytesReturned) |cb| cb.* = 0;
    if (dwIoControlCode == 0 or dwIoControlCode == 1) {
        if (lpvOutBuffer) |out_ptr| {
            if (cbOutBuffer >= 4) {
                const out_u32: *align(1) u32 = @ptrCast(out_ptr);
                out_u32.* = 0x00000400; // IFSMGR 4.00
                if (lpcbBytesReturned) |cb| cb.* = 4;
            }
        }
        return dllTrue();
    }
    if (dwIoControlCode == 0xFFFFFFFF) return dllTrue();
    return dllFalse();
}

pub fn mmdevldrDeviceIoControl(
    dwIoControlCode: u32,
    _: ?*const anyopaque,
    _: u32,
    lpvOutBuffer: ?*anyopaque,
    cbOutBuffer: u32,
    lpcbBytesReturned: ?*u32,
    _: ?*anyopaque,
) DllBool {
    if (lpcbBytesReturned) |cb| cb.* = 0;
    if (dwIoControlCode == 0 or dwIoControlCode == 0xFFFFFFFF) {
        if (dwIoControlCode == 0 and lpvOutBuffer != null and cbOutBuffer >= 4) {
            const out_u32: *align(1) u32 = @ptrCast(lpvOutBuffer.?);
            out_u32.* = 0x00000400;
            if (lpcbBytesReturned) |cb| cb.* = 4;
        }
        return dllTrue();
    }
    return dllFalse();
}

pub fn monodebgDeviceIoControl(
    dwIoControlCode: u32,
    _: ?*const anyopaque,
    cbInBuffer: u32,
    lpvOutBuffer: ?*anyopaque,
    cbOutBuffer: u32,
    lpcbBytesReturned: ?*u32,
    _: ?*anyopaque,
) DllBool {
    if (lpcbBytesReturned) |cb| cb.* = 0;
    switch (dwIoControlCode) {
        0 => {
            if (lpvOutBuffer != null and cbOutBuffer >= 4) {
                const out_u32: *align(1) u32 = @ptrCast(lpvOutBuffer.?);
                out_u32.* = 0x00000400;
                if (lpcbBytesReturned) |cb| cb.* = 4;
            }
            return dllTrue();
        },
        1 => {
            // Write debug text to monochrome debug sink
            _ = g_monodebg_bytes.fetchAdd(cbInBuffer, .monotonic);
            if (lpcbBytesReturned) |cb| cb.* = cbInBuffer;
            return dllTrue();
        },
        2 => {
            // Clear monochrome debug buffer
            g_monodebg_bytes.store(0, .monotonic);
            return dllTrue();
        },
        0xFFFFFFFF => return dllTrue(),
        else => return dllFalse(),
    }
}

pub fn vdhcpDeviceIoControl(
    dwIoControlCode: u32,
    _: ?*const anyopaque,
    _: u32,
    lpvOutBuffer: ?*anyopaque,
    cbOutBuffer: u32,
    lpcbBytesReturned: ?*u32,
    _: ?*anyopaque,
) DllBool {
    if (lpcbBytesReturned) |cb| cb.* = 0;
    switch (dwIoControlCode) {
        0, 1, 2 => {
            if (lpvOutBuffer) |out_ptr| {
                if (cbOutBuffer >= 4) {
                    const out_bytes: [*]u8 = @ptrCast(out_ptr);
                    @memset(out_bytes[0..cbOutBuffer], 0);
                    if (dwIoControlCode == 0) {
                        const out_u32: *align(1) u32 = @ptrCast(out_ptr);
                        out_u32.* = 0x00000400;
                        if (lpcbBytesReturned) |cb| cb.* = 4;
                    } else {
                        // Return virtual DHCP lease IP 127.0.0.1
                        out_bytes[0] = 127;
                        out_bytes[1] = 0;
                        out_bytes[2] = 0;
                        out_bytes[3] = 1;
                        if (lpcbBytesReturned) |cb| cb.* = @min(cbOutBuffer, 4);
                    }
                }
            }
            return dllTrue();
        },
        0xFFFFFFFF => return dllTrue(),
        else => return dllFalse(),
    }
}

pub fn vnbtDeviceIoControl(
    dwIoControlCode: u32,
    _: ?*const anyopaque,
    _: u32,
    lpvOutBuffer: ?*anyopaque,
    cbOutBuffer: u32,
    lpcbBytesReturned: ?*u32,
    _: ?*anyopaque,
) DllBool {
    if (lpcbBytesReturned) |cb| cb.* = 0;
    switch (dwIoControlCode) {
        0 => {
            if (lpvOutBuffer != null and cbOutBuffer >= 4) {
                const out_u32: *align(1) u32 = @ptrCast(lpvOutBuffer.?);
                out_u32.* = 0x00000400;
                if (lpcbBytesReturned) |cb| cb.* = 4;
            }
            return dllTrue();
        },
        1, 2, 3 => {
            if (lpvOutBuffer) |out_ptr| {
                const out_bytes: [*]u8 = @ptrCast(out_ptr);
                @memset(out_bytes[0..cbOutBuffer], 0);
                if (lpcbBytesReturned) |cb| cb.* = cbOutBuffer;
            }
            return dllTrue();
        },
        0xFFFFFFFF => return dllTrue(),
        else => return dllFalse(),
    }
}

pub fn vnetbiosDeviceIoControl(
    dwIoControlCode: u32,
    lpvInBuffer: ?*const anyopaque,
    cbInBuffer: u32,
    lpvOutBuffer: ?*anyopaque,
    cbOutBuffer: u32,
    lpcbBytesReturned: ?*u32,
    _: ?*anyopaque,
) DllBool {
    if (lpcbBytesReturned) |cb| cb.* = 0;
    switch (dwIoControlCode) {
        0 => {
            if (lpvOutBuffer != null and cbOutBuffer >= 4) {
                const out_u32: *align(1) u32 = @ptrCast(lpvOutBuffer.?);
                out_u32.* = 0x00000400;
                if (lpcbBytesReturned) |cb| cb.* = 4;
            }
            return dllTrue();
        },
        1 => {
            // Submit NetBIOS NCB block
            if (lpvInBuffer == null or cbInBuffer < 4) return dllFalse();
            if (lpvOutBuffer != null and cbOutBuffer >= 4) {
                const out_bytes: [*]u8 = @ptrCast(lpvOutBuffer.?);
                @memset(out_bytes[0..cbOutBuffer], 0); // NRC_GOODRET = 0
                if (lpcbBytesReturned) |cb| cb.* = cbOutBuffer;
            }
            return dllTrue();
        },
        0xFFFFFFFF => return dllTrue(),
        else => return dllFalse(),
    }
}

pub fn vtdapiDeviceIoControl(
    dwIoControlCode: u32,
    lpvInBuffer: ?*const anyopaque,
    cbInBuffer: u32,
    lpvOutBuffer: ?*anyopaque,
    cbOutBuffer: u32,
    lpcbBytesReturned: ?*u32,
    _: ?*anyopaque,
) DllBool {
    if (lpcbBytesReturned) |cb| cb.* = 0;
    switch (dwIoControlCode) {
        VTDAPI_GET_VERSION => {
            if (lpvOutBuffer) |out_ptr| {
                if (cbOutBuffer >= 4) {
                    const out_u32: *align(1) u32 = @ptrCast(out_ptr);
                    out_u32.* = 0x00000400;
                    if (lpcbBytesReturned) |cb| cb.* = 4;
                }
            }
            return dllTrue();
        },
        VTDAPI_GET_SYS_TIME, VTDAPI_GET_INT_TIME => {
            if (lpvOutBuffer) |out_ptr| {
                if (cbOutBuffer >= 4) {
                    const out_u32: *align(1) u32 = @ptrCast(out_ptr);
                    out_u32.* = nextTickMs();
                    if (lpcbBytesReturned) |cb| cb.* = 4;
                }
            }
            return dllTrue();
        },
        VTDAPI_BEGIN_MIN_INT_PERIOD => {
            if (lpvInBuffer != null and cbInBuffer >= 4) {
                const req: *align(1) const u32 = @ptrCast(lpvInBuffer.?);
                const p = @max(req.*, @as(u32, 1));
                g_vtd_min_period.store(p, .monotonic);
            }
            if (lpvOutBuffer != null and cbOutBuffer >= 4) {
                const out_u32: *align(1) u32 = @ptrCast(lpvOutBuffer.?);
                out_u32.* = 0; // TIMERR_NOERROR
                if (lpcbBytesReturned) |cb| cb.* = 4;
            }
            return dllTrue();
        },
        VTDAPI_END_MIN_INT_PERIOD => {
            g_vtd_min_period.store(1, .monotonic);
            if (lpvOutBuffer != null and cbOutBuffer >= 4) {
                const out_u32: *align(1) u32 = @ptrCast(lpvOutBuffer.?);
                out_u32.* = 0;
                if (lpcbBytesReturned) |cb| cb.* = 4;
            }
            return dllTrue();
        },
        VTDAPI_START_USER_TIMER => {
            const tid = g_vtd_next_timer.fetchAdd(1, .monotonic);
            if (lpvOutBuffer != null and cbOutBuffer >= 4) {
                const out_u32: *align(1) u32 = @ptrCast(lpvOutBuffer.?);
                out_u32.* = tid;
                if (lpcbBytesReturned) |cb| cb.* = 4;
            }
            return dllTrue();
        },
        VTDAPI_STOP_USER_TIMER, 0xFFFFFFFF => {
            if (lpvOutBuffer != null and cbOutBuffer >= 4) {
                const out_u32: *align(1) u32 = @ptrCast(lpvOutBuffer.?);
                out_u32.* = 0;
                if (lpcbBytesReturned) |cb| cb.* = 4;
            }
            return dllTrue();
        },
        else => return dllFalse(),
    }
}

// ============================================================================
// Unit Tests
// ============================================================================

test "compat16_core LDT selector lifecycle and MapLS/MapSL round-trip" {
    const sel = allocSelector16(0);
    try std.testing.expect(sel != 0);
    try std.testing.expectEqual(sel, setSelectorBase16(sel, 0x00401000));
    try std.testing.expectEqual(@as(u32, 0x00401000), getSelectorBase16(sel));
    try std.testing.expectEqual(@as(u16, 0), setSelectorLimit16(sel, 0x3FFF));
    try std.testing.expectEqual(@as(u32, 0x3FFF), getSelectorLimit16(sel));

    const clone = allocSelector16(sel);
    try std.testing.expect(clone != 0 and clone != sel);
    try std.testing.expectEqual(@as(u32, 0x00401000), getSelectorBase16(clone));
    try std.testing.expectEqual(@as(u16, 0), freeSelector16(clone));
    try std.testing.expectEqual(@as(u16, 0), freeSelector16(sel));

    var buf = [_]u8{ 0x11, 0x22, 0x33, 0x44 };
    const seg = mapLS(&buf);
    try std.testing.expect(seg != 0);
    const flat = mapSL(seg + 2) orelse return error.TestUnexpectedResult;
    const byte_ptr: *const u8 = @ptrCast(flat);
    try std.testing.expectEqual(@as(u8, 0x33), byte_ptr.*);
    unMapLS(seg);
}

test "compat16_core Global16/Local16 heaps and Atom16 table" {
    const h = globalAlloc16(GMEM_MOVEABLE | GMEM_ZEROINIT, 128);
    try std.testing.expect(h != 0);
    try std.testing.expectEqual(@as(u32, 128), globalSize16(h));

    const seg = globalLock16(h);
    try std.testing.expect(seg != 0);
    const ptr = mapSL(seg) orelse return error.TestUnexpectedResult;
    const bytes: [*]u8 = @ptrCast(ptr);
    bytes[0] = 0xAB;
    try std.testing.expectEqual(@as(u8, 0xAB), bytes[0]);
    try std.testing.expectEqual(@as(u16, 0), globalUnlock16(h));
    try std.testing.expectEqual(@as(u16, 0), globalFree16(h));

    const lh = localAlloc16(GMEM_ZEROINIT, 64);
    try std.testing.expect(lh != 0);
    try std.testing.expectEqual(@as(u16, 64), localSize16(lh));
    try std.testing.expectEqual(@as(u16, 0), localFree16(lh));

    const a1 = globalAddAtom16("VodkaCompatAtom");
    try std.testing.expect(a1 >= ATOM_BASE);
    try std.testing.expectEqual(a1, globalFindAtom16("VODKACOMPATATOM"));
    var name_buf: [64]u8 = undefined;
    const nlen = globalGetAtomName16(a1, &name_buf, 64);
    try std.testing.expectEqualStrings("VodkaCompatAtom", name_buf[0..nlen]);
    try std.testing.expectEqual(@as(u16, 0), globalDeleteAtom16(a1));
}

test "compat16_core Version/Task/Module and VxD dispatch engines" {
    try std.testing.expectEqual(WIN16_VERSION_95, getVersion16());
    try std.testing.expect((getWinFlags16() & WF_PMODE) != 0);
    try std.testing.expect(getCurrentTask16() != 0);
    try std.testing.expectEqual(@as(i16, 1024), getSystemMetrics16(0));

    try std.testing.expectEqual(@as(u32, 0x00000400), vmmVxDCall(VMM_GET_VERSION, null));
    try std.testing.expectEqual(@as(u32, 1), vmmVxDCall(VMM_GET_SYS_VM_HANDLE, null));

    var in_regs = std.mem.zeroes(DIOC_REGISTERS);
    in_regs.reg_EAX = 0x3000; // DOS Get Version
    var out_regs = std.mem.zeroes(DIOC_REGISTERS);
    var ret_bytes: u32 = 0;
    try std.testing.expectEqual(
        dllTrue(),
        vwin32DeviceIoControl(VWIN32_DIOC_DOS_IOCTL, &in_regs, @sizeOf(DIOC_REGISTERS), &out_regs, @sizeOf(DIOC_REGISTERS), &ret_bytes, null),
    );
    try std.testing.expectEqual(@as(u32, @sizeOf(DIOC_REGISTERS)), ret_bytes);
    try std.testing.expectEqual(@as(u32, 0x0007), out_regs.reg_EAX);

    var tick_out: u32 = 0;
    try std.testing.expectEqual(
        dllTrue(),
        vtdapiDeviceIoControl(VTDAPI_GET_SYS_TIME, null, 0, &tick_out, 4, &ret_bytes, null),
    );
    try std.testing.expect(tick_out >= 1000);
}
