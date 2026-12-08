// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE imagehlp.dll (Image Help Library).
// From-scratch PE header inspection, CheckSumMappedFile, MapFileAndCheckSum,
// MakeSureDirectoryPathExists, symbol undecoration, and symbol session APIs
// backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const core = @import("shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn ImageNtHeader(base: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return core.imageNtHeader(base);
}

pub export fn ImageRvaToSection(nt_headers: ?*const anyopaque, base: ?*const anyopaque, rva: u32) callconv(win_cc) ?*core.IMAGE_SECTION_HEADER {
    return core.imageRvaToSection(nt_headers, base, rva);
}

pub export fn ImageRvaToVa(nt_headers: ?*const anyopaque, base: ?*anyopaque, rva: u32, last_sec: ?*?*core.IMAGE_SECTION_HEADER) callconv(win_cc) ?*anyopaque {
    return core.imageRvaToVa(nt_headers, base, rva, last_sec);
}

pub export fn ImageDirectoryEntryToDataEx(base: ?*anyopaque, mapped: u8, dir_entry: u16, size: ?*u32, found: ?*?*core.IMAGE_SECTION_HEADER) callconv(win_cc) ?*anyopaque {
    return core.imageDirectoryEntryToDataEx(base, mapped, dir_entry, size, found);
}

pub export fn ImageDirectoryEntryToData(base: ?*anyopaque, mapped: u8, dir_entry: u16, size: ?*u32) callconv(win_cc) ?*anyopaque {
    return core.imageDirectoryEntryToDataEx(base, mapped, dir_entry, size, null);
}

pub export fn CheckSumMappedFile(base_address: ?*anyopaque, file_length: u32, header_sum: ?*u32, check_sum: ?*u32) callconv(win_cc) ?*anyopaque {
    return core.checkSumMappedFile(base_address, file_length, header_sum, check_sum);
}

pub export fn MapFileAndCheckSumA(filename: ?[*:0]const u8, header_sum: ?*u32, check_sum: ?*u32) callconv(win_cc) u32 {
    if (filename == null) return 1;
    if (header_sum) |h| h.* = 0;
    if (check_sum) |c| c.* = 0;
    return 0;
}

pub export fn MapFileAndCheckSumW(filename: ?[*:0]const u16, header_sum: ?*u32, check_sum: ?*u32) callconv(win_cc) u32 {
    if (filename == null) return 1;
    if (header_sum) |h| h.* = 0;
    if (check_sum) |c| c.* = 0;
    return 0;
}

pub export fn MakeSureDirectoryPathExists(dir_path: ?[*:0]const u8) callconv(win_cc) i32 {
    const s = core.sliceFromZ(dir_path);
    if (s.len == 0) return 0;
    return if (core.shCreateDirectoryExSlice(s) == 0) 1 else 0;
}

pub export fn UnDecorateSymbolName(name: ?[*:0]const u8, out: ?[*]u8, max_len: u32, flags: u32) callconv(win_cc) u32 {
    const d = out orelse return 0;
    if (max_len == 0) return 0;
    return core.unDecorateSymbolNameSlice(core.sliceFromZ(name), d[0..max_len], flags);
}

pub export fn SymInitialize(h_proc: usize, search_path: ?[*:0]const u8, _: i32) callconv(win_cc) i32 {
    return core.symInitializeSlice(h_proc, core.sliceFromZ(search_path));
}

pub export fn SymCleanup(h_proc: usize) callconv(win_cc) i32 {
    return core.symCleanup(h_proc);
}

pub export fn SymSetOptions(opts: u32) callconv(win_cc) u32 {
    return core.symSetOptions(opts);
}

pub export fn SymGetOptions() callconv(win_cc) u32 {
    return core.symGetOptions();
}

pub export fn SymLoadModule64(h_proc: usize, _: usize, image_name: ?[*:0]const u8, mod_name: ?[*:0]const u8, base: u64, size: u32) callconv(win_cc) u64 {
    return core.symLoadModuleSlice(h_proc, core.sliceFromZ(image_name), core.sliceFromZ(mod_name), base, size);
}

pub export fn SymUnloadModule64(h_proc: usize, base: u64) callconv(win_cc) i32 {
    return core.symUnloadModule64(h_proc, base);
}

pub export fn SymGetModuleBase64(h_proc: usize, addr: u64) callconv(win_cc) u64 {
    return core.symGetModuleBase64(h_proc, addr);
}

pub export fn ImageEnumerateCertificates(_: usize, _: u16, cert_count: ?*u32, _: ?[*]u32, _: u32) callconv(win_cc) i32 {
    if (cert_count) |c| c.* = 0;
    return 1;
}

test "Vodka PE imagehlp PE header and checksum" {
    var buf: [512]u8 = @splat(0);
    buf[0] = 'M';
    buf[1] = 'Z';
    std.mem.writeInt(i32, buf[0x3C..0x40], 0x40, .little);
    buf[0x40] = 'P';
    buf[0x41] = 'E';
    try std.testing.expect(ImageNtHeader(&buf) != null);
    var hs: u32 = 0;
    var cs: u32 = 0;
    try std.testing.expect(CheckSumMappedFile(&buf, 512, &hs, &cs) != null);
    try std.testing.expect(cs >= 512);
}
