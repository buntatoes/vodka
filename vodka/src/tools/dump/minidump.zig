// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka binary inspector: Windows Minidump (MDMP) parser.

const std = @import("std");

pub const mdmp_signature = "MDMP";

fn appendFmt(out: *std.ArrayList(u8), allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

pub fn isMinidump(data: []const u8) bool {
    return data.len >= 32 and std.mem.eql(u8, data[0..4], mdmp_signature);
}

fn streamTypeName(st: u32) []const u8 {
    return switch (st) {
        0 => "UnusedStream",
        3 => "ThreadListStream",
        4 => "ModuleListStream",
        5 => "MemoryListStream",
        6 => "ExceptionStream",
        7 => "SystemInfoStream",
        8 => "ThreadExListStream",
        9 => "Memory64ListStream",
        10 => "CommentStreamA",
        11 => "CommentStreamW",
        12 => "HandleDataStream",
        13 => "FunctionTableStream",
        14 => "UnloadedModuleListStream",
        15 => "MiscInfoStream",
        16 => "MemoryInfoListStream",
        17 => "ThreadInfoListStream",
        21 => "SystemMemoryInfoStream",
        22 => "ProcessVmCountersStream",
        else => "UnknownStream",
    };
}

fn archName(arch: u16) []const u8 {
    return switch (arch) {
        0 => "INTEL (x86)",
        5 => "ARM",
        6 => "IA64",
        9 => "AMD64 (x86_64)",
        12 => "ARM64",
        else => "UNKNOWN",
    };
}

fn exceptionCodeName(code: u32) []const u8 {
    return switch (code) {
        0xC0000005 => "EXCEPTION_ACCESS_VIOLATION",
        0xC000001D => "EXCEPTION_ILLEGAL_INSTRUCTION",
        0xC000008C => "EXCEPTION_ARRAY_BOUNDS_EXCEEDED",
        0xC000008D => "EXCEPTION_FLT_DENORMAL_OPERAND",
        0xC000008E => "EXCEPTION_FLT_DIVIDE_BY_ZERO",
        0xC0000094 => "EXCEPTION_INT_DIVIDE_BY_ZERO",
        0xC0000095 => "EXCEPTION_INT_OVERFLOW",
        0xC0000096 => "EXCEPTION_PRIV_INSTRUCTION",
        0xC00000FD => "EXCEPTION_STACK_OVERFLOW",
        0x80000003 => "EXCEPTION_BREAKPOINT",
        0x80000004 => "EXCEPTION_SINGLE_STEP",
        0xE06D7363 => "CPP_EH_EXCEPTION",
        else => "UNKNOWN_EXCEPTION",
    };
}

fn readMinidumpStringAlloc(data: []const u8, rva: u32, allocator: std.mem.Allocator) ![]u8 {
    const off: usize = rva;
    if (off == 0 or off + 4 > data.len) return try allocator.dupe(u8, "");
    const byte_len = std.mem.readInt(u32, data[off..][0..4], .little);
    const start = off + 4;
    const end = @min(start + byte_len, data.len);
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    var i: usize = start;
    while (i + 1 < end) : (i += 2) {
        const cu = std.mem.readInt(u16, data[i..][0..2], .little);
        if (cu == 0) break;
        var utf8_buf: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(@as(u21, cu), &utf8_buf) catch 0;
        if (n > 0) {
            try out.appendSlice(allocator, utf8_buf[0..n]);
        } else {
            try out.append(allocator, '?');
        }
    }
    return try out.toOwnedSlice(allocator);
}

fn dumpSystemInfo(data: []const u8, rva: u32, size: u32, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    const off: usize = rva;
    if (size < 32 or off + 32 > data.len) return;
    const arch = std.mem.readInt(u16, data[off..][0..2], .little);
    const proc_level = std.mem.readInt(u16, data[off + 2 ..][0..2], .little);
    const proc_rev = std.mem.readInt(u16, data[off + 4 ..][0..2], .little);
    const num_procs = data[off + 6];
    const prod_type = data[off + 7];
    const major = std.mem.readInt(u32, data[off + 8 ..][0..4], .little);
    const minor = std.mem.readInt(u32, data[off + 12 ..][0..4], .little);
    const build = std.mem.readInt(u32, data[off + 16 ..][0..4], .little);
    const platform = std.mem.readInt(u32, data[off + 20 ..][0..4], .little);
    const csd_rva = std.mem.readInt(u32, data[off + 24 ..][0..4], .little);

    const csd = try readMinidumpStringAlloc(data, csd_rva, allocator);
    defer allocator.free(csd);

    try appendFmt(out, allocator, "\nSystemInfoStream:\n", .{});
    try appendFmt(out, allocator, "  Architecture:  {s} ({d})\n", .{ archName(arch), arch });
    try appendFmt(out, allocator, "  Processors:    {d} (Level: {d}, Revision: 0x{X:0>4})\n", .{ num_procs, proc_level, proc_rev });
    try appendFmt(out, allocator, "  OS Version:    {d}.{d}.{d} (Platform: {d}, ProductType: {d})\n", .{
        major, minor, build, platform, prod_type,
    });
    if (csd.len > 0) {
        try appendFmt(out, allocator, "  CSDVersion:    \"{s}\"\n", .{csd});
    }
}

fn dumpModuleList(data: []const u8, rva: u32, size: u32, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    const off: usize = rva;
    if (size < 4 or off + 4 > data.len) return;
    const count = std.mem.readInt(u32, data[off..][0..4], .little);
    try appendFmt(out, allocator, "\nModuleListStream ({d} modules):\n", .{count});

    var pos = off + 4;
    for (0..count) |i| {
        if (pos + 108 > data.len) break;
        const base = std.mem.readInt(u64, data[pos..][0..8], .little);
        const img_size = std.mem.readInt(u32, data[pos + 8 ..][0..4], .little);
        const checksum = std.mem.readInt(u32, data[pos + 12 ..][0..4], .little);
        const timestamp = std.mem.readInt(u32, data[pos + 16 ..][0..4], .little);
        const name_rva = std.mem.readInt(u32, data[pos + 20 ..][0..4], .little);
        const fv_ms = std.mem.readInt(u32, data[pos + 32 ..][0..4], .little);
        const fv_ls = std.mem.readInt(u32, data[pos + 36 ..][0..4], .little);
        const cv_size = std.mem.readInt(u32, data[pos + 76 ..][0..4], .little);
        const cv_rva = std.mem.readInt(u32, data[pos + 80 ..][0..4], .little);

        const mod_name = try readMinidumpStringAlloc(data, name_rva, allocator);
        defer allocator.free(mod_name);

        try appendFmt(out, allocator, "  [{d: >2}] Base=0x{X:0>16} Size=0x{X:0>8} Ver={d}.{d}.{d}.{d} {s}\n", .{
            i, base, img_size, fv_ms >> 16, fv_ms & 0xFFFF, fv_ls >> 16, fv_ls & 0xFFFF, mod_name,
        });
        try appendFmt(out, allocator, "       TimeStamp=0x{X:0>8} CheckSum=0x{X:0>8} CvRecord=(RVA=0x{X:0>8}, Size={d})\n", .{
            timestamp, checksum, cv_rva, cv_size,
        });
        pos += 108;
    }
}

fn dumpThreadList(data: []const u8, rva: u32, size: u32, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    const off: usize = rva;
    if (size < 4 or off + 4 > data.len) return;
    const count = std.mem.readInt(u32, data[off..][0..4], .little);
    try appendFmt(out, allocator, "\nThreadListStream ({d} threads):\n", .{count});

    var pos = off + 4;
    for (0..count) |i| {
        if (pos + 48 > data.len) break;
        const tid = std.mem.readInt(u32, data[pos..][0..4], .little);
        const suspend_cnt = std.mem.readInt(u32, data[pos + 4 ..][0..4], .little);
        const prio_cls = std.mem.readInt(u32, data[pos + 8 ..][0..4], .little);
        const prio = std.mem.readInt(u32, data[pos + 12 ..][0..4], .little);
        const teb = std.mem.readInt(u64, data[pos + 16 ..][0..8], .little);
        const stack_start = std.mem.readInt(u64, data[pos + 24 ..][0..8], .little);
        const stack_size = std.mem.readInt(u32, data[pos + 32 ..][0..4], .little);
        const ctx_size = std.mem.readInt(u32, data[pos + 40 ..][0..4], .little);
        const ctx_rva = std.mem.readInt(u32, data[pos + 44 ..][0..4], .little);

        try appendFmt(out, allocator, "  [{d: >2}] TID={d} Suspend={d} Prio={d}/{d} TEB=0x{X:0>16}\n", .{
            i, tid, suspend_cnt, prio_cls, prio, teb,
        });
        try appendFmt(out, allocator, "       Stack=0x{X:0>16} ({d} bytes) Context=(RVA=0x{X:0>8}, Size={d})\n", .{
            stack_start, stack_size, ctx_rva, ctx_size,
        });
        pos += 48;
    }
}

fn dumpExceptionStream(data: []const u8, rva: u32, size: u32, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    const off: usize = rva;
    if (size < 40 or off + 40 > data.len) return;
    const tid = std.mem.readInt(u32, data[off..][0..4], .little);
    const code = std.mem.readInt(u32, data[off + 8 ..][0..4], .little);
    const flags = std.mem.readInt(u32, data[off + 12 ..][0..4], .little);
    const addr = std.mem.readInt(u64, data[off + 24 ..][0..8], .little);
    const num_params = std.mem.readInt(u32, data[off + 32 ..][0..4], .little);

    try appendFmt(out, allocator, "\nExceptionStream:\n", .{});
    try appendFmt(out, allocator, "  ThreadId:        {d}\n", .{tid});
    try appendFmt(out, allocator, "  ExceptionCode:   0x{X:0>8} ({s})\n", .{ code, exceptionCodeName(code) });
    try appendFmt(out, allocator, "  ExceptionFlags:  0x{X:0>8}\n", .{flags});
    try appendFmt(out, allocator, "  ExceptionAddr:   0x{X:0>16}\n", .{addr});
    try appendFmt(out, allocator, "  NumParameters:   {d}\n", .{num_params});
    const max_p = @min(num_params, 15);
    for (0..max_p) |p| {
        const poff = off + 40 + p * 8;
        if (poff + 8 > data.len) break;
        const val = std.mem.readInt(u64, data[poff..][0..8], .little);
        try appendFmt(out, allocator, "    Param[{d}]:      0x{X:0>16}\n", .{ p, val });
    }
}

fn dumpMemoryList(data: []const u8, rva: u32, size: u32, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    const off: usize = rva;
    if (size < 4 or off + 4 > data.len) return;
    const count = std.mem.readInt(u32, data[off..][0..4], .little);
    try appendFmt(out, allocator, "\nMemoryListStream ({d} ranges):\n", .{count});

    var pos = off + 4;
    for (0..count) |i| {
        if (pos + 16 > data.len) break;
        const start_addr = std.mem.readInt(u64, data[pos..][0..8], .little);
        const mem_size = std.mem.readInt(u32, data[pos + 8 ..][0..4], .little);
        const mem_rva = std.mem.readInt(u32, data[pos + 12 ..][0..4], .little);
        try appendFmt(out, allocator, "  [{d: >2}] Start=0x{X:0>16} Size=0x{X:0>8} ({d} bytes) FileRVA=0x{X:0>8}\n", .{
            i, start_addr, mem_size, mem_size, mem_rva,
        });
        pos += 16;
    }
}

pub fn dumpMinidump(data: []const u8, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    if (!isMinidump(data)) return error.InvalidMinidump;

    const version = std.mem.readInt(u16, data[4..6], .little);
    const impl_ver = std.mem.readInt(u16, data[6..8], .little);
    const num_streams = std.mem.readInt(u32, data[8..12], .little);
    const dir_rva = std.mem.readInt(u32, data[12..16], .little);
    const checksum = std.mem.readInt(u32, data[16..20], .little);
    const timestamp = std.mem.readInt(u32, data[20..24], .little);
    const flags = std.mem.readInt(u64, data[24..32], .little);

    try appendFmt(out, allocator, "Windows Minidump (MDMP)\n", .{});
    try appendFmt(out, allocator, "  Version:           0x{X:0>4} (Impl: 0x{X:0>4})\n", .{ version, impl_ver });
    try appendFmt(out, allocator, "  Streams:           {d} (Directory RVA: 0x{X:0>8})\n", .{ num_streams, dir_rva });
    try appendFmt(out, allocator, "  TimeDateStamp:     0x{X:0>8}  CheckSum: 0x{X:0>8}\n", .{ timestamp, checksum });
    try appendFmt(out, allocator, "  Flags:             0x{X:0>16}\n", .{flags});

    try appendFmt(out, allocator, "\nStream Directory:\n", .{});
    const StreamRef = struct { st: u32, size: u32, rva: u32 };
    var streams: std.ArrayList(StreamRef) = .empty;
    defer streams.deinit(allocator);

    for (0..num_streams) |i| {
        const entry_off = @as(usize, dir_rva) + i * 12;
        if (entry_off + 12 > data.len) break;
        const st = std.mem.readInt(u32, data[entry_off..][0..4], .little);
        const sz = std.mem.readInt(u32, data[entry_off + 4 ..][0..4], .little);
        const rva = std.mem.readInt(u32, data[entry_off + 8 ..][0..4], .little);
        try appendFmt(out, allocator, "  [{d: >2}] {s: <26} (type={d: >2}) RVA=0x{X:0>8} Size={d}\n", .{
            i, streamTypeName(st), st, rva, sz,
        });
        try streams.append(allocator, .{ .st = st, .size = sz, .rva = rva });
    }

    for (streams.items) |s| {
        switch (s.st) {
            7 => try dumpSystemInfo(data, s.rva, s.size, out, allocator),
            6 => try dumpExceptionStream(data, s.rva, s.size, out, allocator),
            4 => try dumpModuleList(data, s.rva, s.size, out, allocator),
            3 => try dumpThreadList(data, s.rva, s.size, out, allocator),
            5 => try dumpMemoryList(data, s.rva, s.size, out, allocator),
            else => {},
        }
    }
}
