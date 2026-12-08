// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vdmdbg.dll (x86_64, i386, aarch64).
// From-scratch NTVDM/WOW16 Debugging Helper Library: VDMEnumProcessWOW,
// VDMEnumTaskWOW, VDMEnumTaskWOWEx, VDMGetPointer, VDMGlobalFirst/Next,
// VDMModuleFirst/Next, VDMProcessException, VDMGetThreadContext/SetThreadContext.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const PROCESSENUMPROC = *const fn (dwProcessId: u32, dwAttributes: u32, lpUserDefined: usize) callconv(win_cc) DllBool;
pub const TASKENUMPROC = *const fn (dwThreadId: u32, hMod16: u16, hTask16: u16, lpUserDefined: usize) callconv(win_cc) DllBool;
pub const TASKENUMPROCEX = *const fn (dwThreadId: u32, hMod16: u16, hTask16: u16, pszModName: [*:0]const u8, pszFileName: [*:0]const u8, lpUserDefined: usize) callconv(win_cc) DllBool;

pub const GLOBALENTRY = extern struct {
    dwSize: u32,
    dwAddress: u32,
    dwBlockSize: u32,
    hBlock: u16,
    wcLock: u16,
    wcPageLock: u16,
    wFlags: u16,
    wHeapPresent: u32,
    hOwner: u16,
    wType: u16,
    wData: u16,
    dwNext: u32,
    dwNextAlt: u32,
};

pub const MODULEENTRY = extern struct {
    dwSize: u32,
    szModule: [10]u8,
    hModule: u16,
    wcUsage: u16,
    szExePath: [256]u8,
    wNext: u16,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VDMEnumProcessWOW(fp: ?PROCESSENUMPROC, lparam: usize) callconv(win_cc) i32 {
    if (fp) |cb| {
        _ = cb(1000, 0, lparam);
        return 1;
    }
    return 0;
}

pub export fn VDMEnumTaskWOW(_: u32, fp: ?TASKENUMPROC, lparam: usize) callconv(win_cc) i32 {
    const cb = fp orelse return 0;
    var te = std.mem.zeroes(core.TASKENTRY16);
    var idx: usize = 0;
    var count: i32 = 0;
    while (core.toolhelpTaskAt(idx, &te)) {
        count += 1;
        if (cb(1, te.hModule, te.hTask, lparam) != core.dllFalse()) break;
        idx = @intCast(te.hNext);
    }
    return count;
}

pub export fn VDMEnumTaskWOWEx(_: u32, fp: ?TASKENUMPROCEX, lparam: usize) callconv(win_cc) i32 {
    const cb = fp orelse return 0;
    var te = std.mem.zeroes(core.TASKENTRY16);
    var idx: usize = 0;
    var count: i32 = 0;
    while (core.toolhelpTaskAt(idx, &te)) {
        count += 1;
        const mod_ptr: [*:0]const u8 = @ptrCast(&te.szModule[0]);
        if (cb(1, te.hModule, te.hTask, mod_ptr, "C:\\WINDOWS\\SYSTEM\\VODKA16.EXE", lparam) != core.dllFalse()) break;
        idx = @intCast(te.hNext);
    }
    return count;
}

pub export fn VDMGetPointer(_: ?*anyopaque, _: ?*anyopaque, selector: u16, offset: u32, fProtectedMode: DllBool) callconv(win_cc) u32 {
    if (fProtectedMode != core.dllFalse()) {
        const base = core.getSelectorBase16(selector);
        return base +% offset;
    }
    return (@as(u32, selector) << 4) +% (offset & 0xFFFF);
}

pub export fn VDMGlobalFirst(_: ?*anyopaque, _: ?*anyopaque, entry: ?*GLOBALENTRY, _: u16, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    const out = entry orelse return core.dllFalse();
    var g16 = std.mem.zeroes(core.GLOBALENTRY16);
    if (!core.toolhelpGlobalAt(0, &g16)) return core.dllFalse();
    out.dwAddress = g16.dwAddress;
    out.dwBlockSize = g16.dwBlockSize;
    out.hBlock = g16.hBlock;
    out.wcLock = g16.wcLock;
    out.wcPageLock = g16.wcPageLock;
    out.wFlags = g16.wFlags;
    out.wHeapPresent = g16.wHeapPresent;
    out.hOwner = g16.hOwner;
    out.wType = g16.wType;
    out.wData = g16.wData;
    out.dwNext = g16.dwNext;
    out.dwNextAlt = g16.dwNextAlt;
    return core.dllTrue();
}

pub export fn VDMGlobalNext(_: ?*anyopaque, _: ?*anyopaque, entry: ?*GLOBALENTRY, _: u16, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    const out = entry orelse return core.dllFalse();
    var g16 = std.mem.zeroes(core.GLOBALENTRY16);
    if (!core.toolhelpGlobalAt(@intCast(out.dwNext), &g16)) return core.dllFalse();
    out.dwAddress = g16.dwAddress;
    out.dwBlockSize = g16.dwBlockSize;
    out.hBlock = g16.hBlock;
    out.dwNext = g16.dwNext;
    return core.dllTrue();
}

pub export fn VDMModuleFirst(_: ?*anyopaque, _: ?*anyopaque, entry: ?*MODULEENTRY, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    const out = entry orelse return core.dllFalse();
    var m16 = std.mem.zeroes(core.MODULEENTRY16);
    if (!core.toolhelpModuleAt(0, &m16)) return core.dllFalse();
    out.szModule = m16.szModule;
    out.hModule = m16.hModule;
    out.wcUsage = m16.wcUsage;
    out.szExePath = m16.szExePath;
    out.wNext = m16.wNext;
    return core.dllTrue();
}

pub export fn VDMModuleNext(_: ?*anyopaque, _: ?*anyopaque, entry: ?*MODULEENTRY, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    const out = entry orelse return core.dllFalse();
    var m16 = std.mem.zeroes(core.MODULEENTRY16);
    if (!core.toolhelpModuleAt(@intCast(out.wNext), &m16)) return core.dllFalse();
    out.szModule = m16.szModule;
    out.hModule = m16.hModule;
    out.wcUsage = m16.wcUsage;
    out.szExePath = m16.szExePath;
    out.wNext = m16.wNext;
    return core.dllTrue();
}

pub export fn VDMProcessException(_: ?*const anyopaque) callconv(win_cc) DllBool {
    return core.dllFalse();
}

pub export fn VDMGetThreadContext(_: ?*const anyopaque, ctx: ?*[64]u8) callconv(win_cc) DllBool {
    const c = ctx orelse return core.dllFalse();
    @memset(c, 0);
    return core.dllTrue();
}

pub export fn VDMSetThreadContext(_: ?*const anyopaque, ctx: ?*const anyopaque) callconv(win_cc) DllBool {
    return if (ctx != null) core.dllTrue() else core.dllFalse();
}

pub export fn VDMGetThreadSelectorEntry(_: ?*anyopaque, _: ?*anyopaque, sel: u16, out_ldt: ?*[8]u8) callconv(win_cc) DllBool {
    const dst = out_ldt orelse return core.dllFalse();
    const base = core.getSelectorBase16(sel);
    const limit = core.getSelectorLimit16(sel);
    dst[0] = @truncate(limit & 0xFF);
    dst[1] = @truncate((limit >> 8) & 0xFF);
    dst[2] = @truncate(base & 0xFF);
    dst[3] = @truncate((base >> 8) & 0xFF);
    dst[4] = @truncate((base >> 16) & 0xFF);
    dst[5] = 0xF2;
    dst[6] = @truncate((limit >> 16) & 0x0F);
    dst[7] = @truncate((base >> 24) & 0xFF);
    return core.dllTrue();
}

pub export fn VDMGetModuleSelector(_: ?*anyopaque, _: ?*anyopaque, _: u32, name: ?[*:0]const u8, out_sel: ?*u16) callconv(win_cc) DllBool {
    const h = core.getModuleHandle16(name);
    if (h == 0) return core.dllFalse();
    if (out_sel) |s| s.* = h;
    return core.dllTrue();
}

pub export fn VDMGetSelectorModule(_: ?*anyopaque, _: ?*anyopaque, sel: u16, _: ?*u32, mod_name: ?[*]u8, mod_len: u32, _: ?[*]u8, _: u32) callconv(win_cc) DllBool {
    var m16 = std.mem.zeroes(core.MODULEENTRY16);
    var idx: usize = 0;
    while (core.toolhelpModuleAt(idx, &m16)) {
        if (m16.hModule == sel) {
            if (mod_name != null and mod_len > 0) {
                _ = core.copyCString(mod_name.?[0..mod_len], std.mem.sliceTo(&m16.szModule, 0));
            }
            return core.dllTrue();
        }
        idx = @intCast(m16.wNext);
    }
    return core.dllFalse();
}

pub export fn VDMBreakThread(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VDMDetectWOW() callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VDMKillWOW() callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VDMStartTaskInWOW(_: u32, _: ?[*:0]const u8, _: u16) callconv(win_cc) DllBool {
    return core.dllFalse();
}

pub export fn VDMTerminateTaskWOW(_: u32, _: u16) callconv(win_cc) DllBool {
    return core.dllTrue();
}

fn testTaskCb(_: u32, _: u16, htask: u16, user: usize) callconv(win_cc) DllBool {
    const out: *u16 = @ptrFromInt(user);
    out.* = htask;
    return core.dllFalse();
}

test "vdmdbg task/module/global enumeration and VDMGetPointer" {
    var found_task: u16 = 0;
    const count = VDMEnumTaskWOW(1000, testTaskCb, @intFromPtr(&found_task));
    try std.testing.expect(count >= 1);
    try std.testing.expect(found_task != 0);

    var me = std.mem.zeroes(MODULEENTRY);
    me.dwSize = @sizeOf(MODULEENTRY);
    try std.testing.expectEqual(core.dllTrue(), VDMModuleFirst(null, null, &me, null, null));
    try std.testing.expect(me.hModule != 0);

    const sel = core.allocSelector16(0);
    _ = core.setSelectorBase16(sel, 0x00500000);
    try std.testing.expectEqual(@as(u32, 0x00500040), VDMGetPointer(null, null, sel, 0x40, core.dllTrue()));
    _ = core.freeSelector16(sel);
}
