// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE krnl386.exe16 (x86_64, i386, aarch64).
// From-scratch 16-bit Windows Kernel: LDT selectors, 16:16 <-> flat thunk
// mapping, Global/Local heaps, atom tables, module/task/version APIs, and
// Win16 SysLevel lock primitives.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

// Version & System Flags
pub export fn GetVersion16() callconv(win_cc) u32 {
    return core.getVersion16();
}

pub export fn GetExeVersion16() callconv(win_cc) u16 {
    return core.getExeVersion16();
}

pub export fn GetWinFlags16() callconv(win_cc) u32 {
    return core.getWinFlags16();
}

pub export fn GetWindowsDirectory16(buf: ?[*]u8, size: u16) callconv(win_cc) u16 {
    return core.getWindowsDirectory16(buf, size);
}

pub export fn GetSystemDirectory16(buf: ?[*]u8, size: u16) callconv(win_cc) u16 {
    return core.getSystemDirectory16(buf, size);
}

// LDT Selector Table & 16:16 <-> Flat Linear Mapping
pub export fn AllocSelector16(template_sel: u16) callconv(win_cc) u16 {
    return core.allocSelector16(template_sel);
}

pub export fn AllocSelectorArray16(count: u16) callconv(win_cc) u16 {
    return core.allocSelectorArray16(count);
}

pub export fn FreeSelector16(sel: u16) callconv(win_cc) u16 {
    return core.freeSelector16(sel);
}

pub export fn PrestoChangoSelector16(src_sel: u16, dst_sel: u16) callconv(win_cc) u16 {
    return core.prestoChangoSelector16(src_sel, dst_sel);
}

pub export fn GetSelectorBase(sel: u16) callconv(win_cc) u32 {
    return core.getSelectorBase16(sel);
}

pub export fn GetSelectorBase16(sel: u16) callconv(win_cc) u32 {
    return core.getSelectorBase16(sel);
}

pub export fn SetSelectorBase(sel: u16, base: u32) callconv(win_cc) u16 {
    return core.setSelectorBase16(sel, base);
}

pub export fn SetSelectorBase16(sel: u16, base: u32) callconv(win_cc) u16 {
    return core.setSelectorBase16(sel, base);
}

pub export fn GetSelectorLimit16(sel: u16) callconv(win_cc) u32 {
    return core.getSelectorLimit16(sel);
}

pub export fn SetSelectorLimit16(sel: u16, limit: u32) callconv(win_cc) u16 {
    return core.setSelectorLimit16(sel, limit);
}

pub export fn SelectorAccessRights16(sel: u16, op: u16, rights: u16) callconv(win_cc) u16 {
    return core.selectorAccessRights16(sel, op, rights);
}

pub export fn MapLS(ptr: ?*const anyopaque) callconv(win_cc) u32 {
    return core.mapLS(ptr);
}

pub export fn UnMapLS(segptr: u32) callconv(win_cc) void {
    core.unMapLS(segptr);
}

pub export fn MapSL(segptr: u32) callconv(win_cc) ?*anyopaque {
    return core.mapSL(segptr);
}

pub export fn MapSLFix(segptr: u32) callconv(win_cc) ?*anyopaque {
    return core.mapSL(segptr);
}

// 16-bit Global Heap
pub export fn GlobalAlloc16(flags: u16, size: u32) callconv(win_cc) u16 {
    return core.globalAlloc16(flags, size);
}

pub export fn GlobalReAlloc16(hmem: u16, size: u32, flags: u16) callconv(win_cc) u16 {
    return core.globalReAlloc16(hmem, size, flags);
}

pub export fn GlobalFree16(hmem: u16) callconv(win_cc) u16 {
    return core.globalFree16(hmem);
}

pub export fn GlobalLock16(hmem: u16) callconv(win_cc) u32 {
    return core.globalLock16(hmem);
}

pub export fn WIN16_GlobalLock16(hmem: u16) callconv(win_cc) u32 {
    return core.globalLock16(hmem);
}

pub export fn GlobalUnlock16(hmem: u16) callconv(win_cc) u16 {
    return core.globalUnlock16(hmem);
}

pub export fn GlobalSize16(hmem: u16) callconv(win_cc) u32 {
    return core.globalSize16(hmem);
}

pub export fn GlobalHandle16(sel: u16) callconv(win_cc) u32 {
    return core.globalHandle16(sel);
}

pub export fn GlobalFlags16(hmem: u16) callconv(win_cc) u16 {
    return core.globalFlags16(hmem);
}

pub export fn GlobalFix16(hmem: u16) callconv(win_cc) void {
    core.globalFix16(hmem);
}

pub export fn GlobalUnfix16(hmem: u16) callconv(win_cc) u16 {
    return core.globalUnfix16(hmem);
}

pub export fn GlobalWire16(hmem: u16) callconv(win_cc) u32 {
    return core.globalWire16(hmem);
}

pub export fn GlobalUnWire16(hmem: u16) callconv(win_cc) u16 {
    return core.globalUnWire16(hmem);
}

pub export fn GlobalCompact16(min_free: u32) callconv(win_cc) u32 {
    return core.globalCompact16(min_free);
}

pub export fn GlobalDOSAlloc16(size: u32) callconv(win_cc) u32 {
    const h = core.globalAlloc16(core.GMEM_FIXED | core.GMEM_ZEROINIT, size);
    if (h == 0) return 0;
    return (@as(u32, h) << 16) | h;
}

pub export fn GlobalDOSFree16(sel: u16) callconv(win_cc) u16 {
    return core.globalFree16(sel);
}

// 16-bit Local Heap
pub export fn LocalInit16(seg: u16, start: u16, end: u16) callconv(win_cc) u16 {
    return core.localInit16(seg, start, end);
}

pub export fn LocalAlloc16(flags: u16, bytes: u16) callconv(win_cc) u16 {
    return core.localAlloc16(flags, bytes);
}

pub export fn LocalReAlloc16(hmem: u16, bytes: u16, flags: u16) callconv(win_cc) u16 {
    return core.localReAlloc16(hmem, bytes, flags);
}

pub export fn LocalFree16(hmem: u16) callconv(win_cc) u16 {
    return core.localFree16(hmem);
}

pub export fn LocalLock16(hmem: u16) callconv(win_cc) u16 {
    return core.localLock16(hmem);
}

pub export fn LocalUnlock16(hmem: u16) callconv(win_cc) u16 {
    return core.localUnlock16(hmem);
}

pub export fn LocalSize16(hmem: u16) callconv(win_cc) u16 {
    return core.localSize16(hmem);
}

pub export fn LocalFlags16(hmem: u16) callconv(win_cc) u16 {
    return core.localFlags16(hmem);
}

pub export fn LocalCompact16(min_free: u16) callconv(win_cc) u16 {
    return core.localCompact16(min_free);
}

pub export fn LocalCountFree16() callconv(win_cc) u16 {
    return core.localCountFree16();
}

pub export fn LocalHeapSize16() callconv(win_cc) u16 {
    return core.localHeapSize16();
}

// 16-bit Atom Table
pub export fn InitAtomTable16(_: u16) callconv(win_cc) u16 {
    return 1;
}

pub export fn GlobalAddAtom16(name: ?[*:0]const u8) callconv(win_cc) u16 {
    return core.globalAddAtom16(name);
}

pub export fn GlobalFindAtom16(name: ?[*:0]const u8) callconv(win_cc) u16 {
    return core.globalFindAtom16(name);
}

pub export fn GlobalDeleteAtom16(atom: u16) callconv(win_cc) u16 {
    return core.globalDeleteAtom16(atom);
}

pub export fn GlobalGetAtomName16(atom: u16, buf: ?[*]u8, size: u16) callconv(win_cc) u16 {
    return core.globalGetAtomName16(atom, buf, size);
}

pub export fn AddAtom16(name: ?[*:0]const u8) callconv(win_cc) u16 {
    return core.globalAddAtom16(name);
}

pub export fn FindAtom16(name: ?[*:0]const u8) callconv(win_cc) u16 {
    return core.globalFindAtom16(name);
}

pub export fn DeleteAtom16(atom: u16) callconv(win_cc) u16 {
    return core.globalDeleteAtom16(atom);
}

pub export fn GetAtomName16(atom: u16, buf: ?[*]u8, size: u16) callconv(win_cc) u16 {
    return core.globalGetAtomName16(atom, buf, size);
}

// Tasks & Modules
pub export fn GetCurrentTask() callconv(win_cc) u16 {
    return core.getCurrentTask16();
}

pub export fn GetCurrentTask16() callconv(win_cc) u16 {
    return core.getCurrentTask16();
}

pub export fn WIN16_GetCurrentTask() callconv(win_cc) u16 {
    return core.getCurrentTask16();
}

pub export fn IsTask16(htask: u16) callconv(win_cc) u16 {
    return core.isTask16(htask);
}

pub export fn GetNumTasks16() callconv(win_cc) u16 {
    return core.getNumTasks16();
}

pub export fn GetModuleHandle16(name: ?[*:0]const u8) callconv(win_cc) u16 {
    return core.getModuleHandle16(name);
}

pub export fn GetModuleUsage16(hmod: u16) callconv(win_cc) u16 {
    return core.getModuleUsage16(hmod);
}

pub export fn GetModuleFileName16(hmod: u16, buf: ?[*]u8, max_len: i16) callconv(win_cc) i16 {
    return core.getModuleFileName16(hmod, buf, max_len);
}

pub export fn LoadLibrary16(name: ?[*:0]const u8) callconv(win_cc) u16 {
    return core.loadLibrary16(name);
}

pub export fn FreeLibrary16(hmod: u16) callconv(win_cc) void {
    core.freeLibrary16(hmod);
}

pub export fn LoadModule16(name: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) u16 {
    return core.loadLibrary16(name);
}

pub export fn FreeModule16(hmod: u16) callconv(win_cc) u16 {
    core.freeLibrary16(hmod);
    return 1;
}

pub export fn GetProcAddress16(_: u16, _: ?[*:0]const u8) callconv(win_cc) u32 {
    return 0;
}

pub export fn InitTask16(_: ?*anyopaque) callconv(win_cc) u32 {
    return core.getCurrentTask16();
}

pub export fn DOS3Call(regs: ?*core.DIOC_REGISTERS) callconv(win_cc) void {
    if (regs) |r| core.dispatchDosInt21(r);
}

// Win16 SysLevel & Thunk Helpers
pub export fn _EnterSysLevel(_: ?*anyopaque) callconv(win_cc) void {
    core.enterSysLevel();
}

pub export fn _LeaveSysLevel(_: ?*anyopaque) callconv(win_cc) void {
    core.leaveSysLevel();
}

pub export fn _ConfirmSysLevel(_: ?*anyopaque) callconv(win_cc) u32 {
    return core.confirmWin16Lock();
}

pub export fn _CheckNotSysLevel(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn _ConfirmWin16Lock() callconv(win_cc) u32 {
    return core.confirmWin16Lock();
}

pub export fn MapHModuleLS(hmod32: u32) callconv(win_cc) u16 {
    return @truncate(hmod32);
}

pub export fn MapHModuleSL(hmod16: u16) callconv(win_cc) u32 {
    return @as(u32, hmod16);
}

pub export fn VxDCall(service: u32, ctx: ?*anyopaque) callconv(win_cc) u32 {
    if ((service >> 16) == 0x0001) return core.vmmVxDCall(service, ctx);
    if ((service >> 16) == 0x002A) return core.vwin32VxDCall(service, ctx);
    return 0;
}

test "krnl386_exe16 selectors, heap, atoms, modules, and version" {
    try std.testing.expectEqual(core.WIN16_VERSION_95, GetVersion16());
    try std.testing.expectEqual(core.WIN16_EXE_VERSION, GetExeVersion16());
    try std.testing.expect((GetWinFlags16() & core.WF_PMODE) != 0);

    const h = GlobalAlloc16(core.GMEM_MOVEABLE | core.GMEM_ZEROINIT, 256);
    try std.testing.expect(h != 0);
    const seg = GlobalLock16(h);
    try std.testing.expect(MapSL(seg) != null);
    try std.testing.expectEqual(@as(u32, 256), GlobalSize16(h));
    try std.testing.expectEqual(@as(u16, 0), GlobalUnlock16(h));
    try std.testing.expectEqual(@as(u16, 0), GlobalFree16(h));

    const mod = LoadLibrary16("MYAPP16.DLL");
    try std.testing.expect(mod >= 32);
    try std.testing.expectEqual(mod, GetModuleHandle16("MYAPP16.DLL"));
    FreeLibrary16(mod);

    const task = GetCurrentTask16();
    try std.testing.expectEqual(@as(u16, 1), IsTask16(task));
}
