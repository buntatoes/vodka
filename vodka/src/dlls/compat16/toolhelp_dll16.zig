// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE toolhelp.dll16 (x86_64, i386, aarch64).
// From-scratch 16-bit ToolHelp library: global/local heap walking, module and
// task enumeration, memory manager info, and system heap stats.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn GlobalHandleToSel16(hmem: u16) callconv(win_cc) u16 {
    return hmem;
}

pub export fn GlobalInfo16(info: ?*core.GLOBALINFO16) callconv(win_cc) u16 {
    const out = info orelse return 0;
    const used = core.countGlobalBlocks();
    out.wcItems = @intCast(core.GLOBAL_SLOTS);
    out.wcItemsFree = @intCast(core.GLOBAL_SLOTS - used);
    out.wcItemsLRU = 0;
    return 1;
}

pub export fn GlobalFirst16(entry: ?*core.GLOBALENTRY16, _: u16) callconv(win_cc) u16 {
    const out = entry orelse return 0;
    return if (core.toolhelpGlobalAt(0, out)) 1 else 0;
}

pub export fn GlobalNext16(entry: ?*core.GLOBALENTRY16, _: u16) callconv(win_cc) u16 {
    const out = entry orelse return 0;
    return if (core.toolhelpGlobalAt(@intCast(out.dwNext), out)) 1 else 0;
}

pub export fn GlobalEntryHandle16(entry: ?*core.GLOBALENTRY16, hmem: u16) callconv(win_cc) u16 {
    const out = entry orelse return 0;
    var idx: usize = 0;
    while (core.toolhelpGlobalAt(idx, out)) {
        if (out.hBlock == hmem) return 1;
        idx = @intCast(out.dwNext);
    }
    return 0;
}

pub export fn ModuleFirst16(entry: ?*core.MODULEENTRY16) callconv(win_cc) u16 {
    const out = entry orelse return 0;
    return if (core.toolhelpModuleAt(0, out)) 1 else 0;
}

pub export fn ModuleNext16(entry: ?*core.MODULEENTRY16) callconv(win_cc) u16 {
    const out = entry orelse return 0;
    return if (core.toolhelpModuleAt(@intCast(out.wNext), out)) 1 else 0;
}

pub export fn ModuleFindName16(entry: ?*core.MODULEENTRY16, name: ?[*:0]const u8) callconv(win_cc) u16 {
    const out = entry orelse return 0;
    const q = core.cStrSlice(name);
    var idx: usize = 0;
    while (core.toolhelpModuleAt(idx, out)) {
        const mod_name = std.mem.sliceTo(&out.szModule, 0);
        if (core.eqlAsciiIgnoreCase(mod_name, q)) return out.hModule;
        idx = @intCast(out.wNext);
    }
    return 0;
}

pub export fn ModuleFindHandle16(entry: ?*core.MODULEENTRY16, hmod: u16) callconv(win_cc) u16 {
    const out = entry orelse return 0;
    var idx: usize = 0;
    while (core.toolhelpModuleAt(idx, out)) {
        if (out.hModule == hmod) return out.hModule;
        idx = @intCast(out.wNext);
    }
    return 0;
}

pub export fn TaskFirst16(entry: ?*core.TASKENTRY16) callconv(win_cc) u16 {
    const out = entry orelse return 0;
    return if (core.toolhelpTaskAt(0, out)) 1 else 0;
}

pub export fn TaskNext16(entry: ?*core.TASKENTRY16) callconv(win_cc) u16 {
    const out = entry orelse return 0;
    return if (core.toolhelpTaskAt(@intCast(out.hNext), out)) 1 else 0;
}

pub export fn TaskFindHandle16(entry: ?*core.TASKENTRY16, htask: u16) callconv(win_cc) u16 {
    const out = entry orelse return 0;
    var idx: usize = 0;
    while (core.toolhelpTaskAt(idx, out)) {
        if (out.hTask == htask) return 1;
        idx = @intCast(out.hNext);
    }
    return 0;
}

pub export fn SystemHeapInfo16(info: ?*core.SYSHEAPINFO16) callconv(win_cc) u16 {
    const out = info orelse return 0;
    out.wUserFreePercent = 85;
    out.wGDIFreePercent = 88;
    out.hUserSegment = 0x0117;
    out.hGDISegment = 0x0127;
    return 1;
}

pub export fn MemManInfo16(info: ?*core.MEMMANINFO16) callconv(win_cc) u16 {
    const out = info orelse return 0;
    out.dwLargestFreeBlock = 16 * 1024 * 1024;
    out.dwMaxPagesAvailable = 4096;
    out.dwMaxPagesLockable = 2048;
    out.dwTotalLinearSpace = 8192;
    out.dwTotalUnlockedPages = 4096;
    out.dwFreePages = 4096;
    out.dwTotalPages = 8192;
    out.dwFreeLinearSpace = 4096;
    out.dwSwapFilePages = 4096;
    out.wPageSize = 4096;
    return 1;
}

pub export fn NotifyRegister16(_: u16, _: u32, _: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn NotifyUnregister16(_: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn InterruptRegister16(_: u16, _: u32) callconv(win_cc) u16 {
    return 1;
}

pub export fn InterruptUnRegister16(_: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn TimerCount16(out_info: ?*[3]u32) callconv(win_cc) u16 {
    if (out_info) |p| {
        const ms = core.nextTickMs();
        p[1] = ms;
        p[2] = ms;
    }
    return 1;
}

test "toolhelp_dll16 module, task, and system heap enumeration" {
    var me = std.mem.zeroes(core.MODULEENTRY16);
    me.dwSize = @sizeOf(core.MODULEENTRY16);
    try std.testing.expectEqual(@as(u16, 1), ModuleFirst16(&me));
    try std.testing.expect(me.hModule != 0);
    try std.testing.expect(ModuleFindName16(&me, "KERNEL") != 0);

    var te = std.mem.zeroes(core.TASKENTRY16);
    te.dwSize = @sizeOf(core.TASKENTRY16);
    try std.testing.expectEqual(@as(u16, 1), TaskFirst16(&te));
    try std.testing.expect(te.hTask != 0);

    var shi = std.mem.zeroes(core.SYSHEAPINFO16);
    shi.dwSize = @sizeOf(core.SYSHEAPINFO16);
    try std.testing.expectEqual(@as(u16, 1), SystemHeapInfo16(&shi));
    try std.testing.expect(shi.wUserFreePercent > 0);
}
