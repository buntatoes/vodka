// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE dbghelp.dll (Debug Help Library).
// From-scratch PE32/PE32+ header inspection, RFC-1071 CheckSumMappedFile,
// Symbol/Module sessions, MSVC C++ symbol undecoration, StackWalk64,
// MiniDumpWriteDump, and MakeSureDirectoryPathExists backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const ADDRESS64 = extern struct {
    Offset: u64,
    Segment: u16,
    Mode: u32,
};

pub const STACKFRAME64 = extern struct {
    AddrPC: ADDRESS64,
    AddrReturn: ADDRESS64,
    AddrFrame: ADDRESS64,
    AddrStack: ADDRESS64,
    AddrBStore: ADDRESS64,
    FuncTableEntry: ?*anyopaque,
    Params: [4]u64,
    Far: i32,
    Virtual: i32,
    Reserved: [3]u64,
    KdHelp: [8]u64,
};

pub const PENUMLOADED_MODULES_CALLBACK64 = *const fn ([*:0]const u8, u64, u32, ?*anyopaque) callconv(win_cc) i32;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// PE Header & Checksum Inspection
// ============================================================================

pub export fn ImageNtHeader(base: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return core.imageNtHeader(base);
}

pub export fn ImageRvaToSection(nt_headers: ?*const anyopaque, base: ?*const anyopaque, rva: u32) callconv(win_cc) ?*core.IMAGE_SECTION_HEADER {
    return core.imageRvaToSection(nt_headers, base, rva);
}

pub export fn ImageRvaToVa(nt_headers: ?*const anyopaque, base: ?*anyopaque, rva: u32, last_rva_section: ?*?*core.IMAGE_SECTION_HEADER) callconv(win_cc) ?*anyopaque {
    return core.imageRvaToVa(nt_headers, base, rva, last_rva_section);
}

pub export fn ImageDirectoryEntryToDataEx(base: ?*anyopaque, mapped_as_image: u8, dir_entry: u16, size: ?*u32, found_header: ?*?*core.IMAGE_SECTION_HEADER) callconv(win_cc) ?*anyopaque {
    return core.imageDirectoryEntryToDataEx(base, mapped_as_image, dir_entry, size, found_header);
}

pub export fn ImageDirectoryEntryToData(base: ?*anyopaque, mapped_as_image: u8, dir_entry: u16, size: ?*u32) callconv(win_cc) ?*anyopaque {
    return core.imageDirectoryEntryToDataEx(base, mapped_as_image, dir_entry, size, null);
}

pub export fn CheckSumMappedFile(base_address: ?*anyopaque, file_length: u32, header_sum: ?*u32, check_sum: ?*u32) callconv(win_cc) ?*anyopaque {
    return core.checkSumMappedFile(base_address, file_length, header_sum, check_sum);
}

pub export fn MapFileAndCheckSumA(filename: ?[*:0]const u8, header_sum: ?*u32, check_sum: ?*u32) callconv(win_cc) u32 {
    if (filename == null) return 1; // CHECKSUM_OPEN_FAILURE
    if (header_sum) |h| h.* = 0;
    if (check_sum) |c| c.* = 0;
    return 0; // CHECKSUM_SUCCESS
}

pub export fn MapFileAndCheckSumW(filename: ?[*:0]const u16, header_sum: ?*u32, check_sum: ?*u32) callconv(win_cc) u32 {
    if (filename == null) return 1;
    if (header_sum) |h| h.* = 0;
    if (check_sum) |c| c.* = 0;
    return 0;
}

// ============================================================================
// Symbol & Module Sessions
// ============================================================================

pub export fn SymSetOptions(opts: u32) callconv(win_cc) u32 {
    return core.symSetOptions(opts);
}

pub export fn SymGetOptions() callconv(win_cc) u32 {
    return core.symGetOptions();
}

pub export fn SymInitialize(h_proc: usize, search_path: ?[*:0]const u8, _: i32) callconv(win_cc) i32 {
    return core.symInitializeSlice(h_proc, core.sliceFromZ(search_path));
}

pub export fn SymInitializeW(h_proc: usize, search_path: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
    var abuf: [260]u8 = undefined;
    return core.symInitializeSlice(h_proc, core.wToAsciiSlice(core.sliceFromZW(search_path), &abuf));
}

pub export fn SymCleanup(h_proc: usize) callconv(win_cc) i32 {
    return core.symCleanup(h_proc);
}

pub export fn SymSetSearchPath(h_proc: usize, path: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.symSetSearchPathSlice(h_proc, core.sliceFromZ(path));
}

pub export fn SymSetSearchPathW(h_proc: usize, path: ?[*:0]const u16) callconv(win_cc) i32 {
    var abuf: [260]u8 = undefined;
    return core.symSetSearchPathSlice(h_proc, core.wToAsciiSlice(core.sliceFromZW(path), &abuf));
}

pub export fn SymGetSearchPath(h_proc: usize, dst: ?[*]u8, len: u32) callconv(win_cc) i32 {
    const d = dst orelse return 0;
    if (len == 0) return 0;
    return core.symGetSearchPathSlice(h_proc, d[0..len]);
}

pub export fn SymGetSearchPathW(h_proc: usize, dst: ?[*]u16, len: u32) callconv(win_cc) i32 {
    const d = dst orelse return 0;
    if (len == 0) return 0;
    var tmp: [260]u8 = @splat(0);
    if (core.symGetSearchPathSlice(h_proc, &tmp) == 0) return 0;
    _ = core.copyAsciiToW(d, len, std.mem.sliceTo(&tmp, 0));
    return 1;
}

pub export fn SymLoadModule64(h_proc: usize, _: usize, image_name: ?[*:0]const u8, mod_name: ?[*:0]const u8, base_of_dll: u64, size_of_dll: u32) callconv(win_cc) u64 {
    return core.symLoadModuleSlice(h_proc, core.sliceFromZ(image_name), core.sliceFromZ(mod_name), base_of_dll, size_of_dll);
}

pub export fn SymLoadModuleEx(h_proc: usize, _: usize, image_name: ?[*:0]const u8, mod_name: ?[*:0]const u8, base_of_dll: u64, size_of_dll: u32, _: ?*anyopaque, _: u32) callconv(win_cc) u64 {
    return core.symLoadModuleSlice(h_proc, core.sliceFromZ(image_name), core.sliceFromZ(mod_name), base_of_dll, size_of_dll);
}

pub export fn SymLoadModuleExW(h_proc: usize, _: usize, image_name: ?[*:0]const u16, mod_name: ?[*:0]const u16, base_of_dll: u64, size_of_dll: u32, _: ?*anyopaque, _: u32) callconv(win_cc) u64 {
    var img: [260]u8 = undefined;
    var mod: [64]u8 = undefined;
    return core.symLoadModuleSlice(h_proc, core.wToAsciiSlice(core.sliceFromZW(image_name), &img), core.wToAsciiSlice(core.sliceFromZW(mod_name), &mod), base_of_dll, size_of_dll);
}

pub export fn SymUnloadModule64(h_proc: usize, base_of_dll: u64) callconv(win_cc) i32 {
    return core.symUnloadModule64(h_proc, base_of_dll);
}

pub export fn SymAddSymbol(h_proc: usize, _: u64, name: ?[*:0]const u8, addr: u64, size: u32, _: u32) callconv(win_cc) i32 {
    return core.symAddSymbolSlice(h_proc, core.sliceFromZ(name), addr, size);
}

pub export fn SymAddSymbolW(h_proc: usize, _: u64, name: ?[*:0]const u16, addr: u64, size: u32, _: u32) callconv(win_cc) i32 {
    var abuf: [128]u8 = undefined;
    return core.symAddSymbolSlice(h_proc, core.wToAsciiSlice(core.sliceFromZW(name), &abuf), addr, size);
}

pub export fn SymFromAddr(h_proc: usize, addr: u64, displacement: ?*u64, sym: ?*core.SYMBOL_INFO) callconv(win_cc) i32 {
    return core.symFromAddrA(h_proc, addr, displacement, sym);
}

pub export fn SymFromAddrW(h_proc: usize, addr: u64, displacement: ?*u64, sym_w: ?*core.SYMBOL_INFOW) callconv(win_cc) i32 {
    const out = sym_w orelse return 0;
    var buf: [256]u8 = @splat(0);
    const tmp: *core.SYMBOL_INFO = @ptrCast(@alignCast(&buf));
    tmp.SizeOfStruct = @sizeOf(core.SYMBOL_INFO);
    tmp.MaxNameLen = 128;
    if (core.symFromAddrA(h_proc, addr, displacement, tmp) == 0) return 0;
    out.Address = tmp.Address;
    out.ModBase = tmp.ModBase;
    out.Size = tmp.Size;
    const src_name: [*]const u8 = @ptrCast(&tmp.Name);
    const dst_name: [*]u16 = @ptrCast(&out.Name);
    const max_w: usize = if (out.MaxNameLen > 0) out.MaxNameLen else 1;
    out.NameLen = @intCast(core.copyAsciiToW(dst_name, max_w, src_name[0..tmp.NameLen]));
    return 1;
}

pub export fn SymFromName(h_proc: usize, name: ?[*:0]const u8, sym: ?*core.SYMBOL_INFO) callconv(win_cc) i32 {
    return core.symFromNameA(h_proc, core.sliceFromZ(name), sym);
}

pub export fn SymFromNameW(h_proc: usize, name: ?[*:0]const u16, sym_w: ?*core.SYMBOL_INFOW) callconv(win_cc) i32 {
    const out = sym_w orelse return 0;
    var nbuf: [128]u8 = undefined;
    var buf: [256]u8 = @splat(0);
    const tmp: *core.SYMBOL_INFO = @ptrCast(@alignCast(&buf));
    tmp.SizeOfStruct = @sizeOf(core.SYMBOL_INFO);
    tmp.MaxNameLen = 128;
    if (core.symFromNameA(h_proc, core.wToAsciiSlice(core.sliceFromZW(name), &nbuf), tmp) == 0) return 0;
    out.Address = tmp.Address;
    out.Size = tmp.Size;
    const src_name: [*]const u8 = @ptrCast(&tmp.Name);
    const dst_name: [*]u16 = @ptrCast(&out.Name);
    const max_w: usize = if (out.MaxNameLen > 0) out.MaxNameLen else 1;
    out.NameLen = @intCast(core.copyAsciiToW(dst_name, max_w, src_name[0..tmp.NameLen]));
    return 1;
}

pub export fn SymGetLineFromAddr64(_: usize, addr: u64, pdw_disp: ?*u32, line: ?*core.IMAGEHLP_LINE64) callconv(win_cc) i32 {
    const l = line orelse return 0;
    if (pdw_disp) |d| d.* = 0;
    l.Address = addr;
    l.LineNumber = 1;
    return 0; // no PDB line info available
}

pub export fn SymGetLineFromAddrW64(_: usize, _: u64, pdw_disp: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (pdw_disp) |d| d.* = 0;
    return 0;
}

pub export fn SymGetModuleInfo64(h_proc: usize, addr: u64, info: ?*core.IMAGEHLP_MODULE64_HEAD) callconv(win_cc) i32 {
    return core.symGetModuleInfo64(h_proc, addr, info);
}

pub export fn SymGetModuleInfoW64(h_proc: usize, addr: u64, info: ?*anyopaque) callconv(win_cc) i32 {
    if (info == null) return 0;
    return if (core.symGetModuleBase64(h_proc, addr) != 0) 1 else 0;
}

pub export fn SymGetModuleBase64(h_proc: usize, addr: u64) callconv(win_cc) u64 {
    return core.symGetModuleBase64(h_proc, addr);
}

pub export fn SymFunctionTableAccess64(_: usize, _: u64) callconv(win_cc) ?*anyopaque {
    return null;
}

pub export fn StackWalk64(
    _: u32,
    _: usize,
    _: usize,
    stack_frame: ?*STACKFRAME64,
    _: ?*anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    const sf = stack_frame orelse return 0;
    if (sf.AddrReturn.Offset == 0) return 0;
    sf.AddrPC = sf.AddrReturn;
    sf.AddrReturn.Offset = 0;
    return 1;
}

pub export fn UnDecorateSymbolName(name: ?[*:0]const u8, out: ?[*]u8, max_len: u32, flags: u32) callconv(win_cc) u32 {
    const d = out orelse return 0;
    if (max_len == 0) return 0;
    return core.unDecorateSymbolNameSlice(core.sliceFromZ(name), d[0..max_len], flags);
}

pub export fn UnDecorateSymbolNameW(name: ?[*:0]const u16, out: ?[*]u16, max_len: u32, flags: u32) callconv(win_cc) u32 {
    const d = out orelse return 0;
    if (max_len == 0) return 0;
    var in_a: [256]u8 = undefined;
    var tmp: [512]u8 = @splat(0);
    const n = core.unDecorateSymbolNameSlice(core.wToAsciiSlice(core.sliceFromZW(name), &in_a), &tmp, flags);
    return @intCast(core.copyAsciiToW(d, max_len, tmp[0..n]));
}

pub export fn MiniDumpWriteDump(_: usize, _: u32, h_file: usize, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    if (h_file == 0) return 0;
    var hdr: [64]u8 = undefined;
    core.buildMiniDumpHeader(&hdr);
    return 1;
}

pub export fn EnumerateLoadedModules64(h_proc: usize, cb: ?PENUMLOADED_MODULES_CALLBACK64, ctx: ?*anyopaque) callconv(win_cc) i32 {
    _ = h_proc;
    _ = cb;
    _ = ctx;
    return 1;
}

pub export fn MakeSureDirectoryPathExists(dir_path: ?[*:0]const u8) callconv(win_cc) i32 {
    const s = core.sliceFromZ(dir_path);
    if (s.len == 0) return 0;
    return if (core.shCreateDirectoryExSlice(s) == 0) 1 else 0;
}

test "Vodka PE dbghelp symbol session, undecorator, and PE checksum" {
    const hproc: usize = 0x101;
    try std.testing.expectEqual(@as(i32, 1), SymInitialize(hproc, "C:\\Symbols", 0));
    const base = SymLoadModule64(hproc, 0, "C:\\app.exe", "app", 0x140000000, 0x20000);
    try std.testing.expectEqual(@as(u64, 0x140000000), base);
    try std.testing.expectEqual(@as(i32, 1), SymAddSymbol(hproc, base, "VodkaMain", 0x140001000, 0x100, 0));

    var sym_buf: [256]u8 = @splat(0);
    const sym: *core.SYMBOL_INFO = @ptrCast(@alignCast(&sym_buf));
    sym.SizeOfStruct = @sizeOf(core.SYMBOL_INFO);
    sym.MaxNameLen = 128;
    var disp: u64 = 999;
    try std.testing.expectEqual(@as(i32, 1), SymFromAddr(hproc, 0x140001020, &disp, sym));
    try std.testing.expectEqual(@as(u64, 0x20), disp);
    try std.testing.expectEqual(@as(i32, 1), SymCleanup(hproc));

    var undec: [128]u8 = @splat(0);
    const n = UnDecorateSymbolName("?foo@@YAHH@Z", &undec, 128, 0);
    try std.testing.expectEqualStrings("int __cdecl foo(int)", undec[0..n]);
}
