// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Win16-on-Win32 Thunk Layer (wow32.dll) for Vodka.
// Implements bidirectional 16<->32 handle mapping, segmented 16:16 global memory
// blocks, VDM pointer translation, and callback/yield thunks.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const MAX_HANDLES = 256;
const MAX_MEM_SLOTS = 32;
const SLOT_BYTES = 2048;
const BASE_SELECTOR: u16 = 0x1007;
const GMEM_ZEROINIT: u16 = 0x0040;

const HandleEntry = struct {
    in_use: bool = false,
    h16: u16 = 0,
    obj_type: u32 = 0,
    h32: usize = 0,
};

const MemSlot = struct {
    in_use: bool = false,
    selector: u16 = 0,
    size: u32 = 0,
    lock_count: u32 = 0,
    data: [SLOT_BYTES]u8 = @splat(0),
};

var g_handles: [MAX_HANDLES]HandleEntry = @splat(.{});
var g_next_h16: u16 = 0x0100;
var g_mem_slots: [MAX_MEM_SLOTS]MemSlot = @splat(.{});

fn findSlotBySelector(sel: u16) ?*MemSlot {
    if (sel == 0) return null;
    for (&g_mem_slots) |*slot| {
        if (slot.in_use and slot.selector == sel) return slot;
    }
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn WOWCallback16(_: u32, _: u32) callconv(abi.win_cc) u32 {
    return 0;
}

pub export fn WOWCallback16Ex(
    vpfn16: u32,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    pdwRetCode: ?*u32,
) callconv(abi.win_cc) abi.DllBool {
    if (pdwRetCode) |ret| ret.* = 0;
    if (vpfn16 == 0) return abi.dllFalse();
    return abi.dllTrue();
}

pub export fn WOWGetVDMPointer(vp: u32, dwBytes: u32, _: abi.DllBool) callconv(abi.win_cc) ?*anyopaque {
    if (vp == 0) return null;
    const sel: u16 = @truncate(vp >> 16);
    const off: u32 = vp & 0xFFFF;
    const slot = findSlotBySelector(sel) orelse return null;
    if (off >= SLOT_BYTES or off + dwBytes > SLOT_BYTES) return null;
    return @ptrCast(&slot.data[off]);
}

pub export fn WOWGetVDMPointerFix(vp: u32, dwBytes: u32, fProtectedMode: abi.DllBool) callconv(abi.win_cc) ?*anyopaque {
    const ptr = WOWGetVDMPointer(vp, dwBytes, fProtectedMode) orelse return null;
    const sel: u16 = @truncate(vp >> 16);
    if (findSlotBySelector(sel)) |slot| {
        slot.lock_count += 1;
    }
    return ptr;
}

pub export fn WOWGetVDMPointerUnfix(vp: u32) callconv(abi.win_cc) void {
    const sel: u16 = @truncate(vp >> 16);
    if (findSlotBySelector(sel)) |slot| {
        if (slot.lock_count > 0) slot.lock_count -= 1;
    }
}

pub export fn WOWGlobalAlloc16(wFlags: u16, cb: u32) callconv(abi.win_cc) u16 {
    if (cb == 0 or cb > SLOT_BYTES) return 0;
    for (&g_mem_slots, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.selector = BASE_SELECTOR + @as(u16, @intCast(idx * 8));
            slot.size = cb;
            slot.lock_count = 0;
            if ((wFlags & GMEM_ZEROINIT) != 0) {
                @memset(slot.data[0..cb], 0);
            }
            return slot.selector;
        }
    }
    return 0;
}

pub export fn WOWGlobalFree16(hMem: u16) callconv(abi.win_cc) u16 {
    const slot = findSlotBySelector(hMem) orelse return hMem;
    slot.in_use = false;
    slot.selector = 0;
    slot.size = 0;
    slot.lock_count = 0;
    return 0;
}

pub export fn WOWGlobalLock16(hMem: u16) callconv(abi.win_cc) u32 {
    const slot = findSlotBySelector(hMem) orelse return 0;
    slot.lock_count += 1;
    return @as(u32, slot.selector) << 16;
}

pub export fn WOWGlobalUnlock16(hMem: u16) callconv(abi.win_cc) abi.DllBool {
    const slot = findSlotBySelector(hMem) orelse return abi.dllFalse();
    if (slot.lock_count > 0) slot.lock_count -= 1;
    return if (slot.lock_count > 0) abi.dllTrue() else abi.dllFalse();
}

pub export fn WOWGlobalAllocLock16(wFlags: u16, cb: u32, phMem: ?*u16) callconv(abi.win_cc) u32 {
    const h16 = WOWGlobalAlloc16(wFlags, cb);
    if (phMem) |p| p.* = h16;
    if (h16 == 0) return 0;
    return WOWGlobalLock16(h16);
}

pub export fn WOWGlobalUnlockFree16(vpMem: u32) callconv(abi.win_cc) u32 {
    if (vpMem == 0) return 0;
    const h16: u16 = @truncate(vpMem >> 16);
    _ = WOWGlobalUnlock16(h16);
    return WOWGlobalFree16(h16);
}

pub export fn WOWHandle16(h32: ?*anyopaque, objType: u32) callconv(abi.win_cc) u16 {
    const raw = if (h32) |p| @intFromPtr(p) else return 0;
    for (&g_handles) |*e| {
        if (e.in_use and e.h32 == raw and e.obj_type == objType) return e.h16;
    }
    for (&g_handles) |*e| {
        if (!e.in_use) {
            const assigned = g_next_h16;
            g_next_h16 +%= 4;
            if (g_next_h16 < 0x0100) g_next_h16 = 0x0100;
            e.* = .{ .in_use = true, .h16 = assigned, .obj_type = objType, .h32 = raw };
            return assigned;
        }
    }
    return 0;
}

pub export fn WOWHandle32(h16: u16, objType: u32) callconv(abi.win_cc) ?*anyopaque {
    if (h16 == 0) return null;
    for (&g_handles) |*e| {
        if (e.in_use and e.h16 == h16 and e.obj_type == objType) {
            return @ptrFromInt(e.h32);
        }
    }
    return null;
}

pub export fn WOWYield16() callconv(abi.win_cc) void {}

pub export fn WOWDirectedYield16(_: u16) callconv(abi.win_cc) void {}

test "wow32 16-to-32 handle mapping and segmented VDM memory" {
    var dummy_obj: usize = 0xCAFE;
    const h32: *anyopaque = @ptrCast(&dummy_obj);

    const h16_a = WOWHandle16(h32, 1);
    const h16_b = WOWHandle16(h32, 1);
    const h16_other_type = WOWHandle16(h32, 2);
    try std.testing.expect(h16_a != 0);
    try std.testing.expectEqual(h16_a, h16_b);
    try std.testing.expect(h16_a != h16_other_type);
    try std.testing.expectEqual(@intFromPtr(h32), @intFromPtr(WOWHandle32(h16_a, 1).?));
    try std.testing.expect(WOWHandle32(h16_a, 99) == null);

    var hmem: u16 = 0;
    const vp = WOWGlobalAllocLock16(GMEM_ZEROINIT, 64, &hmem);
    try std.testing.expect(vp != 0 and hmem != 0);

    const lin = WOWGetVDMPointerFix(vp, 64, abi.dllTrue()).?;
    const bytes: [*]u8 = @ptrCast(lin);
    bytes[0] = 'V';
    bytes[1] = 'K';
    const lin2: [*]u8 = @ptrCast(WOWGetVDMPointer(vp, 64, abi.dllTrue()).?);
    try std.testing.expectEqual(@as(u8, 'V'), lin2[0]);
    try std.testing.expectEqual(@as(u8, 'K'), lin2[1]);

    WOWGetVDMPointerUnfix(vp);
    try std.testing.expectEqual(@as(u32, 0), WOWGlobalUnlockFree16(vp));
    try std.testing.expect(WOWGetVDMPointer(vp, 4, abi.dllTrue()) == null);

    var ret: u32 = 99;
    try std.testing.expectEqual(abi.dllTrue(), WOWCallback16Ex(0x12340000, 0, 0, null, &ret));
    try std.testing.expectEqual(@as(u32, 0), ret);
}
