// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka multi-format Windows binary & debug inspector (vodka-dump).
// Auto-detects and inspects PE32/PE32+, COFF, ar/LIB, RES, LNK, EMF/WMF, MDMP, PDB/MSF, NE, and LE/LX.
// We're rich! Inspecting every compressed chunk of gold and nitra inside the binary.

const std = @import("std");
pub const pe_dump = @import("pe_dump.zig");
pub const coff_dump = @import("coff_dump.zig");
pub const res_dump = @import("res_dump.zig");
pub const lnk_dump = @import("lnk_dump.zig");
pub const emf_dump = @import("emf_dump.zig");
pub const minidump = @import("minidump.zig");
pub const pdb_dump = @import("pdb_dump.zig");
pub const ne_le_dump = @import("ne_le_dump.zig");

const O_RDONLY: c_int = 0;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

pub const Format = enum {
    pe,
    ne_le,
    archive,
    coff,
    res,
    lnk,
    emf,
    wmf,
    minidump,
    pdb,
    codeview,
    unknown,
};

pub const CliOptions = struct {
    pe_opts: pe_dump.DumpOptions = .{},
    headers_only: bool = false,
    hex_dump: bool = false,
};

fn writeFd(fd: c_int, s: []const u8) void {
    var written: usize = 0;
    while (written < s.len) {
        const n = write(fd, s.ptr + written, s.len - written);
        if (n <= 0) break;
        written += @intCast(n);
    }
}

fn appendFmt(out: *std.ArrayList(u8), allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

pub fn detectFormat(data: []const u8) Format {
    if (coff_dump.isArchive(data)) return .archive;
    if (minidump.isMinidump(data)) return .minidump;
    if (pdb_dump.isMsf7(data)) return .pdb;
    if (pdb_dump.isCodeView(data)) return .codeview;
    if (pe_dump.isPe(data)) return .pe;
    if (ne_le_dump.findHeaderOffset(data) != null) return .ne_le;
    if (lnk_dump.isLnk(data)) return .lnk;
    if (emf_dump.isEmf(data)) return .emf;
    if (emf_dump.isWmf(data)) return .wmf;
    if (res_dump.isRes(data)) return .res;
    if (coff_dump.isShortImportObject(data) or coff_dump.isCoffObj(data)) return .coff;
    return .unknown;
}

pub fn appendHexDump(data: []const u8, max_bytes: usize, out: *std.ArrayList(u8), allocator: std.mem.Allocator) !void {
    const limit = @min(data.len, max_bytes);
    try appendFmt(out, allocator, "\nHex Dump ({d} of {d} bytes):\n", .{ limit, data.len });
    var off: usize = 0;
    while (off < limit) : (off += 16) {
        try appendFmt(out, allocator, "  {X:0>8}  ", .{off});
        const line_end = @min(off + 16, limit);
        for (0..16) |col| {
            if (off + col < line_end) {
                try appendFmt(out, allocator, "{X:0>2} ", .{data[off + col]});
            } else {
                try out.appendSlice(allocator, "   ");
            }
            if (col == 7) try out.append(allocator, ' ');
        }
        try out.appendSlice(allocator, " |");
        for (data[off..line_end]) |b| {
            try out.append(allocator, if (b >= 0x20 and b <= 0x7E) b else '.');
        }
        try out.appendSlice(allocator, "|\n");
    }
}

pub fn inspectBufferAlloc(allocator: std.mem.Allocator, data: []const u8, opts: CliOptions) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    const fmt = detectFormat(data);
    switch (fmt) {
        .pe => try pe_dump.dumpPe(data, if (opts.headers_only) pe_dump.DumpOptions.headersOnly() else opts.pe_opts, &out, allocator),
        .ne_le => try ne_le_dump.dumpNeLe(data, &out, allocator),
        .archive => try coff_dump.dumpArchive(data, &out, allocator),
        .coff => try coff_dump.dumpCoff(data, &out, allocator),
        .res => try res_dump.dumpRes(data, &out, allocator),
        .lnk => try lnk_dump.dumpLnk(data, &out, allocator),
        .emf => try emf_dump.dumpEmf(data, &out, allocator),
        .wmf => try emf_dump.dumpWmf(data, &out, allocator),
        .minidump => try minidump.dumpMinidump(data, &out, allocator),
        .pdb, .codeview => try pdb_dump.dumpPdb(data, &out, allocator),
        .unknown => try appendFmt(&out, allocator, "Unknown binary format ({d} bytes)\n", .{data.len}),
    }

    if (opts.hex_dump) {
        try appendHexDump(data, 4096, &out, allocator);
    }

    return try out.toOwnedSlice(allocator);
}

fn applySectionFilter(opts: *pe_dump.DumpOptions, filter: []const u8) bool {
    var it = std.mem.splitScalar(u8, filter, ',');
    while (it.next()) |token| {
        if (std.mem.eql(u8, token, "all")) {
            opts.* = .{};
        } else if (std.mem.eql(u8, token, "import")) {
            opts.imports = true;
        } else if (std.mem.eql(u8, token, "export")) {
            opts.exports = true;
        } else if (std.mem.eql(u8, token, "section")) {
            opts.sections = true;
        } else if (std.mem.eql(u8, token, "reloc")) {
            opts.relocs = true;
        } else if (std.mem.eql(u8, token, "debug")) {
            opts.debug = true;
        } else if (std.mem.eql(u8, token, "resource")) {
            opts.resources = true;
        } else if (std.mem.eql(u8, token, "tls")) {
            opts.tls = true;
        } else if (std.mem.eql(u8, token, "pdata")) {
            opts.pdata = true;
        } else {
            return false;
        }
    }
    return true;
}

fn printHelp() void {
    writeFd(1,
        \\Usage: vodka-dump [OPTIONS] <file>...
        \\Vodka multi-format Windows binary & debug inspector.
        \\
        \\Supported formats: PE32/PE32+, COFF .obj, ar .lib/.a, Win32 .res,
        \\                   Shell Link .lnk, .emf/.wmf, Minidump MDMP,
        \\                   MSF 7.0 .pdb / CodeView, 16-bit NE, LE/LX.
        \\
        \\Options:
        \\  -j <mode>    Select PE sections to dump (comma-separated or repeated):
        \\               all, import, export, section, reloc, debug, resource, tls, pdata
        \\  -f           Dump file headers only
        \\  -x           Include hex dump of file contents
        \\  -h, --help   Display this help message and exit
        \\
    );
}

fn readFileAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    const fd = open(path_z.ptr, O_RDONLY);
    if (fd < 0) return error.FileOpenFailed;
    defer _ = close(fd);

    var buf: std.ArrayList(u8) = .empty;
    defer buf.deinit(allocator);
    var chunk: [8192]u8 = undefined;
    while (true) {
        const n = read(fd, &chunk, chunk.len);
        if (n < 0) return error.FileReadFailed;
        if (n == 0) break;
        try buf.appendSlice(allocator, chunk[0..@intCast(n)]);
    }
    return try buf.toOwnedSlice(allocator);
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    var opts = CliOptions{};
    var custom_j = false;
    var files: std.ArrayList([]const u8) = .empty;
    defer files.deinit(allocator);

    var i: usize = 1;
    while (i < raw_args.len) : (i += 1) {
        const arg = std.mem.span(raw_args[i]);
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            printHelp();
            return 0;
        } else if (std.mem.eql(u8, arg, "-f")) {
            opts.headers_only = true;
        } else if (std.mem.eql(u8, arg, "-x")) {
            opts.hex_dump = true;
        } else if (std.mem.eql(u8, arg, "-j")) {
            if (i + 1 >= raw_args.len) {
                writeFd(2, "vodka-dump: -j requires an argument\n");
                return 2;
            }
            i += 1;
            const mode = std.mem.span(raw_args[i]);
            if (!custom_j) {
                opts.pe_opts = pe_dump.DumpOptions.none();
                opts.pe_opts.headers = true;
                custom_j = true;
            }
            if (!applySectionFilter(&opts.pe_opts, mode)) {
                writeFd(2, "vodka-dump: unknown -j mode\n");
                return 2;
            }
        } else if (arg.len > 0 and arg[0] == '-') {
            writeFd(2, "vodka-dump: unknown option\n");
            return 2;
        } else {
            try files.append(allocator, arg);
        }
    }

    if (files.items.len == 0) {
        printHelp();
        return 1;
    }

    for (files.items) |path| {
        const bytes = readFileAlloc(allocator, path) catch {
            writeFd(2, "vodka-dump: failed to open or read input file\n");
            return 1;
        };
        defer allocator.free(bytes);

        const report = try inspectBufferAlloc(allocator, bytes, opts);
        defer allocator.free(report);
        writeFd(1, report);
    }
    return 0;
}

// ============================================================================
// Unit Tests: Synthetic valid samples of all 8 format families
// ============================================================================

fn appendU16Le(buf: *std.ArrayList(u8), allocator: std.mem.Allocator, v: u16) !void {
    var b: [2]u8 = undefined;
    std.mem.writeInt(u16, &b, v, .little);
    try buf.appendSlice(allocator, &b);
}

fn appendU32Le(buf: *std.ArrayList(u8), allocator: std.mem.Allocator, v: u32) !void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, v, .little);
    try buf.appendSlice(allocator, &b);
}

fn appendI32Le(buf: *std.ArrayList(u8), allocator: std.mem.Allocator, v: i32) !void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(i32, &b, v, .little);
    try buf.appendSlice(allocator, &b);
}

fn appendU64Le(buf: *std.ArrayList(u8), allocator: std.mem.Allocator, v: u64) !void {
    var b: [8]u8 = undefined;
    std.mem.writeInt(u64, &b, v, .little);
    try buf.appendSlice(allocator, &b);
}

fn appendUtf16Le(buf: *std.ArrayList(u8), allocator: std.mem.Allocator, s: []const u8, null_term: bool) !void {
    for (s) |c| {
        try appendU16Le(buf, allocator, c);
    }
    if (null_term) try appendU16Le(buf, allocator, 0);
}

test "1. PE64 deep inspection (Rich header, exports/forwarders, imports, relocs, RSDS debug, TLS, pdata, resources)" {
    const allocator = std.testing.allocator;
    // Build a 4096-byte synthetic PE32+ image:
    // Headers: 0x000..0x400 (DOS + Rich + PE + Opt64 + 2 sections: .text @ RVA 0x1000 raw 0x400, .rdata @ RVA 0x2000 raw 0x600)
    var img = try allocator.alloc(u8, 0x1000);
    defer allocator.free(img);
    @memset(img, 0);

    // DOS header
    img[0] = 'M';
    img[1] = 'Z';
    std.mem.writeInt(u32, img[0x3C..0x40], 0x80, .little);

    // Rich header at 0x40..0x68 with XOR key 0x12345678
    const xor_key: u32 = 0x12345678;
    std.mem.writeInt(u32, img[0x40..0x44], 0x536E6144 ^ xor_key, .little); // DanS
    std.mem.writeInt(u32, img[0x44..0x48], 0 ^ xor_key, .little);
    std.mem.writeInt(u32, img[0x48..0x4C], 0 ^ xor_key, .little);
    std.mem.writeInt(u32, img[0x4C..0x50], 0 ^ xor_key, .little);
    const comp_id: u32 = (@as(u32, 0x0104) << 16) | 30729;
    std.mem.writeInt(u32, img[0x50..0x54], comp_id ^ xor_key, .little);
    std.mem.writeInt(u32, img[0x54..0x58], 7 ^ xor_key, .little);
    @memcpy(img[0x58..0x5C], "Rich");
    std.mem.writeInt(u32, img[0x5C..0x60], xor_key, .little);

    // PE signature + COFF header at 0x80
    @memcpy(img[0x80..0x84], "PE\x00\x00");
    std.mem.writeInt(u16, img[0x84..0x86], 0x8664, .little); // AMD64
    std.mem.writeInt(u16, img[0x86..0x88], 2, .little); // 2 sections
    std.mem.writeInt(u32, img[0x88..0x8C], 0x65000001, .little);
    std.mem.writeInt(u16, img[0x94..0x96], 240, .little); // PE32+ opt header size
    std.mem.writeInt(u16, img[0x96..0x98], 0x2022, .little); // EXECUTABLE | LARGE_ADDRESS | DLL

    // Optional Header PE32+ at 0x98..0x188
    const opt: usize = 0x98;
    std.mem.writeInt(u16, img[opt..][0..2], 0x020B, .little);
    img[opt + 2] = 14;
    img[opt + 3] = 38;
    std.mem.writeInt(u32, img[opt + 16 ..][0..4], 0x1000, .little); // EntryPoint
    std.mem.writeInt(u32, img[opt + 20 ..][0..4], 0x1000, .little); // BaseOfCode
    std.mem.writeInt(u64, img[opt + 24 ..][0..8], 0x0000000180000000, .little); // ImageBase
    std.mem.writeInt(u32, img[opt + 32 ..][0..4], 0x1000, .little);
    std.mem.writeInt(u32, img[opt + 36 ..][0..4], 0x200, .little);
    std.mem.writeInt(u32, img[opt + 56 ..][0..4], 0x3000, .little); // SizeOfImage
    std.mem.writeInt(u32, img[opt + 60 ..][0..4], 0x400, .little); // SizeOfHeaders
    std.mem.writeInt(u16, img[opt + 68 ..][0..2], 3, .little); // WINDOWS_CUI
    std.mem.writeInt(u16, img[opt + 70 ..][0..2], 0x0160, .little); // HIGH_ENTROPY | DYNAMIC_BASE | NX_COMPAT
    std.mem.writeInt(u32, img[opt + 108 ..][0..4], 16, .little); // NumberOfRvaAndSizes

    // Data Directories (all stored inside .rdata at RVA 0x2000 -> file offset 0x600)
    const dd = opt + 112;
    // [0] Export: RVA 0x2000, size 0x100
    std.mem.writeInt(u32, img[dd + 0 * 8 ..][0..4], 0x2000, .little);
    std.mem.writeInt(u32, img[dd + 0 * 8 + 4 ..][0..4], 0x100, .little);
    // [1] Import: RVA 0x2100, size 0x80
    std.mem.writeInt(u32, img[dd + 1 * 8 ..][0..4], 0x2100, .little);
    std.mem.writeInt(u32, img[dd + 1 * 8 + 4 ..][0..4], 0x80, .little);
    // [2] Resource: RVA 0x2400, size 0x100
    std.mem.writeInt(u32, img[dd + 2 * 8 ..][0..4], 0x2400, .little);
    std.mem.writeInt(u32, img[dd + 2 * 8 + 4 ..][0..4], 0x100, .little);
    // [3] Exception (.pdata): RVA 0x2380, size 24 (2 entries)
    std.mem.writeInt(u32, img[dd + 3 * 8 ..][0..4], 0x2380, .little);
    std.mem.writeInt(u32, img[dd + 3 * 8 + 4 ..][0..4], 24, .little);
    // [5] BaseReloc: RVA 0x2200, size 12
    std.mem.writeInt(u32, img[dd + 5 * 8 ..][0..4], 0x2200, .little);
    std.mem.writeInt(u32, img[dd + 5 * 8 + 4 ..][0..4], 12, .little);
    // [6] Debug: RVA 0x2240, size 28
    std.mem.writeInt(u32, img[dd + 6 * 8 ..][0..4], 0x2240, .little);
    std.mem.writeInt(u32, img[dd + 6 * 8 + 4 ..][0..4], 28, .little);
    // [9] TLS: RVA 0x2300, size 40
    std.mem.writeInt(u32, img[dd + 9 * 8 ..][0..4], 0x2300, .little);
    std.mem.writeInt(u32, img[dd + 9 * 8 + 4 ..][0..4], 40, .little);

    // Section Headers at 0x188
    const sec0: usize = opt + 240;
    @memcpy(img[sec0 .. sec0 + 5], ".text");
    std.mem.writeInt(u32, img[sec0 + 8 ..][0..4], 0x200, .little);
    std.mem.writeInt(u32, img[sec0 + 12 ..][0..4], 0x1000, .little);
    std.mem.writeInt(u32, img[sec0 + 16 ..][0..4], 0x200, .little);
    std.mem.writeInt(u32, img[sec0 + 20 ..][0..4], 0x400, .little);
    std.mem.writeInt(u32, img[sec0 + 36 ..][0..4], 0x60000020, .little); // CODE | MEM_EXECUTE | MEM_READ

    const sec1: usize = sec0 + 40;
    @memcpy(img[sec1 .. sec1 + 6], ".rdata");
    std.mem.writeInt(u32, img[sec1 + 8 ..][0..4], 0x800, .little);
    std.mem.writeInt(u32, img[sec1 + 12 ..][0..4], 0x2000, .little);
    std.mem.writeInt(u32, img[sec1 + 16 ..][0..4], 0x800, .little);
    std.mem.writeInt(u32, img[sec1 + 20 ..][0..4], 0x600, .little);
    std.mem.writeInt(u32, img[sec1 + 36 ..][0..4], 0x40000040, .little); // IDATA | MEM_READ

    // Helper: .rdata file offset = 0x600 + (rva - 0x2000)
    const rbase: usize = 0x600;

    // Export Directory at RVA 0x2000 (file 0x600)
    std.mem.writeInt(u32, img[rbase + 12 ..][0..4], 0x2060, .little); // DLL name RVA
    std.mem.writeInt(u32, img[rbase + 16 ..][0..4], 1, .little); // OrdinalBase
    std.mem.writeInt(u32, img[rbase + 20 ..][0..4], 2, .little); // NumFunctions
    std.mem.writeInt(u32, img[rbase + 24 ..][0..4], 2, .little); // NumNames
    std.mem.writeInt(u32, img[rbase + 28 ..][0..4], 0x2030, .little); // AddressOfFunctions
    std.mem.writeInt(u32, img[rbase + 32 ..][0..4], 0x2040, .little); // AddressOfNames
    std.mem.writeInt(u32, img[rbase + 36 ..][0..4], 0x2050, .little); // AddressOfNameOrdinals
    // Functions: [0] = 0x1010 (normal), [1] = 0x2090 (forwarder inside export dir)
    std.mem.writeInt(u32, img[rbase + 0x30 ..][0..4], 0x1010, .little);
    std.mem.writeInt(u32, img[rbase + 0x34 ..][0..4], 0x2090, .little);
    // Names RVAs
    std.mem.writeInt(u32, img[rbase + 0x40 ..][0..4], 0x2070, .little);
    std.mem.writeInt(u32, img[rbase + 0x44 ..][0..4], 0x2080, .little);
    // Ordinals
    std.mem.writeInt(u16, img[rbase + 0x50 ..][0..2], 0, .little);
    std.mem.writeInt(u16, img[rbase + 0x52 ..][0..2], 1, .little);
    @memcpy(img[rbase + 0x60 .. rbase + 0x6A], "vodka.dll\x00");
    @memcpy(img[rbase + 0x70 .. rbase + 0x7A], "VodkaInit\x00");
    @memcpy(img[rbase + 0x80 .. rbase + 0x89], "VodkaFwd\x00");
    @memcpy(img[rbase + 0x90 .. rbase + 0xA6], "NTDLL.RtlAllocateHeap\x00");

    // Import Directory at RVA 0x2100 (file 0x700)
    const imp = rbase + 0x100;
    std.mem.writeInt(u32, img[imp + 0 ..][0..4], 0x2130, .little); // ILT
    std.mem.writeInt(u32, img[imp + 12 ..][0..4], 0x2150, .little); // DLL name
    std.mem.writeInt(u32, img[imp + 16 ..][0..4], 0x2130, .little); // IAT
    // ILT entries (64-bit): name import + ordinal #42 + null
    std.mem.writeInt(u64, img[imp + 0x30 ..][0..8], 0x2160, .little);
    std.mem.writeInt(u64, img[imp + 0x38 ..][0..8], (@as(u64, 1) << 63) | 42, .little);
    @memcpy(img[imp + 0x50 .. imp + 0x5D], "kernel32.dll\x00");
    std.mem.writeInt(u16, img[imp + 0x60 ..][0..2], 17, .little); // Hint 17
    @memcpy(img[imp + 0x62 .. imp + 0x6E], "ExitProcess\x00");

    // Base Reloc at RVA 0x2200 (file 0x800)
    const rel = rbase + 0x200;
    std.mem.writeInt(u32, img[rel..][0..4], 0x1000, .little);
    std.mem.writeInt(u32, img[rel + 4 ..][0..4], 12, .little);
    std.mem.writeInt(u16, img[rel + 8 ..][0..2], (10 << 12) | 0x040, .little); // DIR64 +0x040
    std.mem.writeInt(u16, img[rel + 10 ..][0..2], 0x0000, .little); // ABSOLUTE

    // Debug Directory at RVA 0x2240 (file 0x840) pointing to RSDS at file 0x860
    const dbg = rbase + 0x240;
    std.mem.writeInt(u32, img[dbg + 12 ..][0..4], 2, .little); // CODEVIEW
    std.mem.writeInt(u32, img[dbg + 16 ..][0..4], 34, .little); // size
    std.mem.writeInt(u32, img[dbg + 20 ..][0..4], 0x2260, .little);
    std.mem.writeInt(u32, img[dbg + 24 ..][0..4], 0x860, .little);
    @memcpy(img[dbg + 0x20 .. dbg + 0x24], "RSDS");
    std.mem.writeInt(u32, img[dbg + 0x24 ..][0..4], 0xAABBCCDD, .little);
    std.mem.writeInt(u32, img[dbg + 0x34 ..][0..4], 3, .little); // Age 3
    @memcpy(img[dbg + 0x38 .. dbg + 0x42], "vodka.pdb\x00");

    // TLS Directory at RVA 0x2300 (file 0x900)
    const tls = rbase + 0x300;
    std.mem.writeInt(u64, img[tls..][0..8], 0x180002500, .little);
    std.mem.writeInt(u64, img[tls + 8 ..][0..8], 0x180002540, .little);
    std.mem.writeInt(u64, img[tls + 16 ..][0..8], 0x180002600, .little);
    std.mem.writeInt(u64, img[tls + 24 ..][0..8], 0x180002610, .little);
    std.mem.writeInt(u32, img[tls + 32 ..][0..4], 16, .little);

    // .pdata at RVA 0x2380 (file 0x980)
    const pdata = rbase + 0x380;
    std.mem.writeInt(u32, img[pdata..][0..4], 0x1000, .little);
    std.mem.writeInt(u32, img[pdata + 4 ..][0..4], 0x1080, .little);
    std.mem.writeInt(u32, img[pdata + 8 ..][0..4], 0x23A0, .little);
    std.mem.writeInt(u32, img[pdata + 12 ..][0..4], 0x1080, .little);
    std.mem.writeInt(u32, img[pdata + 16 ..][0..4], 0x1120, .little);
    std.mem.writeInt(u32, img[pdata + 20 ..][0..4], 0x23B0, .little);

    // Resource Directory tree at RVA 0x2400 (file 0xA00): RT_VERSION (16) -> ID 1 -> Lang 0x0409 -> DataEntry
    const rsrc = rbase + 0x400;
    // Root dir (0x00): 1 ID entry -> subdir at 0x18
    std.mem.writeInt(u16, img[rsrc + 14 ..][0..2], 1, .little);
    std.mem.writeInt(u32, img[rsrc + 16 ..][0..4], 16, .little); // RT_VERSION
    std.mem.writeInt(u32, img[rsrc + 20 ..][0..4], 0x80000018, .little);
    // Level 2 dir (0x18): 1 ID entry -> subdir at 0x30
    std.mem.writeInt(u16, img[rsrc + 0x18 + 14 ..][0..2], 1, .little);
    std.mem.writeInt(u32, img[rsrc + 0x18 + 16 ..][0..4], 1, .little); // ID 1
    std.mem.writeInt(u32, img[rsrc + 0x18 + 20 ..][0..4], 0x80000030, .little);
    // Level 3 dir (0x30): 1 ID entry -> DataEntry at 0x48
    std.mem.writeInt(u16, img[rsrc + 0x30 + 14 ..][0..2], 1, .little);
    std.mem.writeInt(u32, img[rsrc + 0x30 + 16 ..][0..4], 0x0409, .little);
    std.mem.writeInt(u32, img[rsrc + 0x30 + 20 ..][0..4], 0x48, .little);
    // DataEntry (0x48)
    std.mem.writeInt(u32, img[rsrc + 0x48 ..][0..4], 0x2460, .little);
    std.mem.writeInt(u32, img[rsrc + 0x48 + 4 ..][0..4], 64, .little);
    std.mem.writeInt(u32, img[rsrc + 0x48 + 8 ..][0..4], 1252, .little);

    try std.testing.expectEqual(Format.pe, detectFormat(img));
    const report = try inspectBufferAlloc(allocator, img, .{});
    defer allocator.free(report);

    try std.testing.expect(std.mem.indexOf(u8, report, "PE32+") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "Rich Header (XOR Key: 0x12345678") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "Build=30729 Count=7") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "MEM_EXECUTE MEM_READ") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "VodkaInit") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "NTDLL.RtlAllocateHeap (forwarded)") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "ExitProcess") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "Ordinal #42") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "DIR64") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "RSDS (PDB 7.0)") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "vodka.pdb") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "TLS Directory") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "2 RUNTIME_FUNCTION entries") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "Type=16 (RT_VERSION)") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "Lang=0x0409 -> DataRVA=0x00002460 Size=64") != null);
}

test "2. COFF .obj & Unix ar .lib with COFF short import object" {
    const allocator = std.testing.allocator;

    // 2a. COFF .obj with 1 section, 1 relocation, 2 symbols (one long name + .file aux), string table
    var obj: std.ArrayList(u8) = .empty;
    defer obj.deinit(allocator);

    // Header (20 bytes): AMD64, 1 section, symtab @ 70, 3 symbol slots (sym0 + aux0 + sym1)
    try appendU16Le(&obj, allocator, 0x8664);
    try appendU16Le(&obj, allocator, 1);
    try appendU32Le(&obj, allocator, 0x65000002);
    try appendU32Le(&obj, allocator, 70); // symtab offset (20 + 40 + 10)
    try appendU32Le(&obj, allocator, 3);
    try appendU16Le(&obj, allocator, 0);
    try appendU16Le(&obj, allocator, 0);

    // Section header (40 bytes): ".text\0\0\0", 1 reloc @ 60
    try obj.appendSlice(allocator, ".text\x00\x00\x00");
    try appendU32Le(&obj, allocator, 0);
    try appendU32Le(&obj, allocator, 0);
    try appendU32Le(&obj, allocator, 0);
    try appendU32Le(&obj, allocator, 0);
    try appendU32Le(&obj, allocator, 60); // PointerToRelocations
    try appendU32Le(&obj, allocator, 0);
    try appendU16Le(&obj, allocator, 1); // NumberOfRelocations
    try appendU16Le(&obj, allocator, 0);
    try appendU32Le(&obj, allocator, 0x60000020);

    // Relocation (10 bytes) @ 60
    try appendU32Le(&obj, allocator, 0x10);
    try appendU32Le(&obj, allocator, 2);
    try appendU16Le(&obj, allocator, 0x0004); // AMD64_REL32

    // Symbol 0: ".file" with 1 aux symbol (18 bytes)
    try obj.appendSlice(allocator, ".file\x00\x00\x00");
    try appendU32Le(&obj, allocator, 0);
    try appendU16Le(&obj, allocator, @bitCast(@as(i16, -2)));
    try appendU16Le(&obj, allocator, 0);
    try obj.append(allocator, 103); // FILE
    try obj.append(allocator, 1); // 1 aux
    // Aux 0: "vodka_unit.c"
    try obj.appendSlice(allocator, "vodka_unit.c\x00\x00\x00\x00\x00\x00");

    // Symbol 2: long name at strtab offset 4
    try appendU32Le(&obj, allocator, 0);
    try appendU32Le(&obj, allocator, 4);
    try appendU32Le(&obj, allocator, 0x20);
    try appendU16Le(&obj, allocator, 1);
    try appendU16Le(&obj, allocator, 0x20);
    try obj.append(allocator, 2); // EXTERNAL
    try obj.append(allocator, 0);

    // String table
    const long_sym = "VodkaLongExternalSymbol\x00";
    try appendU32Le(&obj, allocator, @intCast(4 + long_sym.len));
    try obj.appendSlice(allocator, long_sym);

    try std.testing.expectEqual(Format.coff, detectFormat(obj.items));
    const coff_out = try inspectBufferAlloc(allocator, obj.items, .{});
    defer allocator.free(coff_out);
    try std.testing.expect(std.mem.indexOf(u8, coff_out, "AMD64_REL32") != null);
    try std.testing.expect(std.mem.indexOf(u8, coff_out, "vodka_unit.c") != null);
    try std.testing.expect(std.mem.indexOf(u8, coff_out, "VodkaLongExternalSymbol") != null);

    // 2b. Unix ar archive containing a COFF short import object (0x0000 0xFFFF)
    var imp_obj: std.ArrayList(u8) = .empty;
    defer imp_obj.deinit(allocator);
    try appendU16Le(&imp_obj, allocator, 0x0000);
    try appendU16Le(&imp_obj, allocator, 0xFFFF);
    try appendU16Le(&imp_obj, allocator, 0); // Version
    try appendU16Le(&imp_obj, allocator, 0x8664); // AMD64
    try appendU32Le(&imp_obj, allocator, 0x65000003);
    try appendU32Le(&imp_obj, allocator, 23);
    try appendU16Le(&imp_obj, allocator, 9); // Hint 9
    try appendU16Le(&imp_obj, allocator, (1 << 2) | 0); // NAME | CODE
    try imp_obj.appendSlice(allocator, "CreateFileW\x00kernel32.dll\x00");

    var ar: std.ArrayList(u8) = .empty;
    defer ar.deinit(allocator);
    try ar.appendSlice(allocator, "!<arch>\n");
    const hdr = try std.fmt.allocPrint(allocator, "{s: <16}{s: <12}{s: <6}{s: <6}{s: <8}{d: <10}`\n", .{
        "kernel32.dll/", "0", "0", "0", "100644", imp_obj.items.len,
    });
    defer allocator.free(hdr);
    try ar.appendSlice(allocator, hdr);
    try ar.appendSlice(allocator, imp_obj.items);

    try std.testing.expectEqual(Format.archive, detectFormat(ar.items));
    const ar_out = try inspectBufferAlloc(allocator, ar.items, .{});
    defer allocator.free(ar_out);
    try std.testing.expect(std.mem.indexOf(u8, ar_out, "COFF Short Import Object") != null);
    try std.testing.expect(std.mem.indexOf(u8, ar_out, "CreateFileW  ->  DLL: kernel32.dll") != null);
}

test "3. Win32 .RES with RT_VERSION VS_FIXEDFILEINFO and RT_STRING UTF-16LE" {
    const allocator = std.testing.allocator;
    var res: std.ArrayList(u8) = .empty;
    defer res.deinit(allocator);

    try res.appendSlice(allocator, &res_dump.res_empty_header);

    // Entry 1: RT_VERSION (16), Name 1, containing VS_FIXEDFILEINFO (52 bytes)
    var ver_payload: [52]u8 = @splat(0);
    std.mem.writeInt(u32, ver_payload[0..4], 0xFEEF04BD, .little);
    std.mem.writeInt(u32, ver_payload[4..8], 0x00010000, .little);
    std.mem.writeInt(u32, ver_payload[8..12], (2 << 16) | 4, .little); // 2.4
    std.mem.writeInt(u32, ver_payload[12..16], (100 << 16) | 7, .little); // .100.7
    std.mem.writeInt(u32, ver_payload[16..20], (2 << 16) | 4, .little);
    std.mem.writeInt(u32, ver_payload[20..24], (0 << 16) | 0, .little);
    std.mem.writeInt(u32, ver_payload[36..40], 2, .little); // VFT_DLL

    try appendU32Le(&res, allocator, ver_payload.len);
    try appendU32Le(&res, allocator, 32);
    try appendU16Le(&res, allocator, 0xFFFF);
    try appendU16Le(&res, allocator, 16); // RT_VERSION
    try appendU16Le(&res, allocator, 0xFFFF);
    try appendU16Le(&res, allocator, 1);
    try appendU32Le(&res, allocator, 0);
    try appendU16Le(&res, allocator, 0x0030);
    try appendU16Le(&res, allocator, 0x0409);
    try appendU32Le(&res, allocator, 0);
    try appendU32Le(&res, allocator, 0);
    try res.appendSlice(allocator, &ver_payload);

    // Entry 2: RT_STRING (6), Block ID 2 -> string IDs 16..31; populate slot 1 (ID 17)
    var str_payload: std.ArrayList(u8) = .empty;
    defer str_payload.deinit(allocator);
    try appendU16Le(&str_payload, allocator, 0); // slot 0 empty
    const greeting = "Vodka Ready";
    try appendU16Le(&str_payload, allocator, @intCast(greeting.len));
    try appendUtf16Le(&str_payload, allocator, greeting, false);
    for (2..16) |_| try appendU16Le(&str_payload, allocator, 0);

    try appendU32Le(&res, allocator, @intCast(str_payload.items.len));
    try appendU32Le(&res, allocator, 32);
    try appendU16Le(&res, allocator, 0xFFFF);
    try appendU16Le(&res, allocator, 6); // RT_STRING
    try appendU16Le(&res, allocator, 0xFFFF);
    try appendU16Le(&res, allocator, 2); // Block 2
    try appendU32Le(&res, allocator, 0);
    try appendU16Le(&res, allocator, 0x1030);
    try appendU16Le(&res, allocator, 0x0409);
    try appendU32Le(&res, allocator, 0);
    try appendU32Le(&res, allocator, 0);
    try res.appendSlice(allocator, str_payload.items);

    try std.testing.expectEqual(Format.res, detectFormat(res.items));
    const report = try inspectBufferAlloc(allocator, res.items, .{});
    defer allocator.free(report);
    try std.testing.expect(std.mem.indexOf(u8, report, "RT_VERSION") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "FileVersion:    2.4.100.7") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "VFT_DLL") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "[17] \"Vodka Ready\"") != null);
}

test "4. Windows Shell Link (.LNK) with IDList, LinkInfo, and Unicode StringData" {
    const allocator = std.testing.allocator;
    var lnk: std.ArrayList(u8) = .empty;
    defer lnk.deinit(allocator);

    // 76-byte ShellLinkHeader
    try appendU32Le(&lnk, allocator, 0x4C);
    try lnk.appendSlice(allocator, &lnk_dump.shell_link_clsid);
    // LinkFlags: HasLinkTargetIDList | HasLinkInfo | HasName | HasWorkingDir | HasArguments | IsUnicode
    const flags: u32 = 0x0001 | 0x0002 | 0x0004 | 0x0010 | 0x0020 | 0x0080;
    try appendU32Le(&lnk, allocator, flags);
    try appendU32Le(&lnk, allocator, 0x0020); // ARCHIVE
    // Creation/Access/Write FILETIME: 2026-01-01T00:00:00Z = 134117088000000000
    try appendU64Le(&lnk, allocator, 134117088000000000);
    try appendU64Le(&lnk, allocator, 0);
    try appendU64Le(&lnk, allocator, 134117088000000000);
    try appendU32Le(&lnk, allocator, 65536); // FileSize
    try appendI32Le(&lnk, allocator, 0);
    try appendU32Le(&lnk, allocator, 1); // SW_SHOWNORMAL
    try appendU16Le(&lnk, allocator, 0);
    const zeros: [10]u8 = @splat(0);
    try lnk.appendSlice(allocator, &zeros);

    // LinkTargetIDList: 1 item (size 6) + terminal 0x0000 -> total 8 bytes
    try appendU16Le(&lnk, allocator, 8);
    try appendU16Le(&lnk, allocator, 6);
    try lnk.appendSlice(allocator, &[_]u8{ 0x1F, 0x50, 0x01, 0x02 });
    try appendU16Le(&lnk, allocator, 0);

    // LinkInfo: VolumeID + LocalBasePath "C:\\Vodka\\app.exe"
    const vol_label = "SYS\x00";
    const vol_size: u32 = 16 + vol_label.len;
    const local_path = "C:\\Vodka\\app.exe\x00";
    const li_hdr_size: u32 = 28;
    const vol_off: u32 = li_hdr_size;
    const local_off: u32 = vol_off + vol_size;
    const suffix_off: u32 = local_off + local_path.len;
    const li_size: u32 = suffix_off + 1;

    try appendU32Le(&lnk, allocator, li_size);
    try appendU32Le(&lnk, allocator, li_hdr_size);
    try appendU32Le(&lnk, allocator, 0x01); // VolumeIDAndLocalBasePath
    try appendU32Le(&lnk, allocator, vol_off);
    try appendU32Le(&lnk, allocator, local_off);
    try appendU32Le(&lnk, allocator, 0);
    try appendU32Le(&lnk, allocator, suffix_off);
    // VolumeID
    try appendU32Le(&lnk, allocator, vol_size);
    try appendU32Le(&lnk, allocator, 3); // DRIVE_FIXED
    try appendU32Le(&lnk, allocator, 0x1234ABCD);
    try appendU32Le(&lnk, allocator, 16);
    try lnk.appendSlice(allocator, vol_label);
    // LocalBasePath + empty CommonPathSuffix
    try lnk.appendSlice(allocator, local_path);
    try lnk.append(allocator, 0);

    // StringData (UTF-16LE): Name, WorkingDir, Arguments
    const sd_name = "Vodka Launcher";
    try appendU16Le(&lnk, allocator, @intCast(sd_name.len));
    try appendUtf16Le(&lnk, allocator, sd_name, false);
    const sd_dir = "C:\\Vodka";
    try appendU16Le(&lnk, allocator, @intCast(sd_dir.len));
    try appendUtf16Le(&lnk, allocator, sd_dir, false);
    const sd_args = "--safe";
    try appendU16Le(&lnk, allocator, @intCast(sd_args.len));
    try appendUtf16Le(&lnk, allocator, sd_args, false);

    try std.testing.expectEqual(Format.lnk, detectFormat(lnk.items));
    const report = try inspectBufferAlloc(allocator, lnk.items, .{});
    defer allocator.free(report);
    try std.testing.expect(std.mem.indexOf(u8, report, "DRIVE_FIXED") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "C:\\Vodka\\app.exe") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "Vodka Launcher") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "--safe") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "SW_SHOWNORMAL") != null);
}

test "5. Windows EMF & WMF record parsing" {
    const allocator = std.testing.allocator;

    // 5a. EMF: EMR_HEADER (88 + 16 desc = 104 bytes) + EMR_RECTANGLE (24 bytes) + EMR_EOF (20 bytes)
    var emf: std.ArrayList(u8) = .empty;
    defer emf.deinit(allocator);
    const desc = "Vodka\x00";
    const hdr_sz: u32 = 88 + @as(u32, @intCast(desc.len * 2));
    const total_sz: u32 = hdr_sz + 24 + 20;

    try appendU32Le(&emf, allocator, 1); // EMR_HEADER
    try appendU32Le(&emf, allocator, hdr_sz);
    try appendI32Le(&emf, allocator, 0);
    try appendI32Le(&emf, allocator, 0);
    try appendI32Le(&emf, allocator, 640);
    try appendI32Le(&emf, allocator, 480);
    try appendI32Le(&emf, allocator, 0);
    try appendI32Le(&emf, allocator, 0);
    try appendI32Le(&emf, allocator, 16933);
    try appendI32Le(&emf, allocator, 12700);
    try appendU32Le(&emf, allocator, emf_dump.emf_signature);
    try appendU32Le(&emf, allocator, 0x00010000);
    try appendU32Le(&emf, allocator, total_sz);
    try appendU32Le(&emf, allocator, 3); // 3 records
    try appendU16Le(&emf, allocator, 2);
    try appendU16Le(&emf, allocator, 0);
    try appendU32Le(&emf, allocator, @intCast(desc.len));
    try appendU32Le(&emf, allocator, 88);
    try appendU32Le(&emf, allocator, 0);
    try appendI32Le(&emf, allocator, 1920);
    try appendI32Le(&emf, allocator, 1080);
    try appendI32Le(&emf, allocator, 508);
    try appendI32Le(&emf, allocator, 286);
    try appendUtf16Le(&emf, allocator, desc, false);

    // EMR_RECTANGLE (43, 24 bytes)
    try appendU32Le(&emf, allocator, 43);
    try appendU32Le(&emf, allocator, 24);
    try appendI32Le(&emf, allocator, 10);
    try appendI32Le(&emf, allocator, 10);
    try appendI32Le(&emf, allocator, 100);
    try appendI32Le(&emf, allocator, 100);

    // EMR_EOF (14, 20 bytes)
    try appendU32Le(&emf, allocator, 14);
    try appendU32Le(&emf, allocator, 20);
    try appendU32Le(&emf, allocator, 0);
    try appendU32Le(&emf, allocator, 16);
    try appendU32Le(&emf, allocator, 20);

    try std.testing.expectEqual(Format.emf, detectFormat(emf.items));
    const emf_out = try inspectBufferAlloc(allocator, emf.items, .{});
    defer allocator.free(emf_out);
    try std.testing.expect(std.mem.indexOf(u8, emf_out, "Bounds:        (0, 0) - (640, 480)") != null);
    try std.testing.expect(std.mem.indexOf(u8, emf_out, "Description:   \"Vodka\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, emf_out, "EMR_RECTANGLE") != null);
    try std.testing.expect(std.mem.indexOf(u8, emf_out, "EMR_EOF") != null);

    // 5b. Aldus Placeable WMF
    var wmf: std.ArrayList(u8) = .empty;
    defer wmf.deinit(allocator);
    try appendU32Le(&wmf, allocator, emf_dump.aldus_wmf_magic);
    try appendU16Le(&wmf, allocator, 0);
    try appendU16Le(&wmf, allocator, 0);
    try appendU16Le(&wmf, allocator, 0);
    try appendU16Le(&wmf, allocator, 200);
    try appendU16Le(&wmf, allocator, 150);
    try appendU16Le(&wmf, allocator, 96);
    try appendU32Le(&wmf, allocator, 0);
    try appendU16Le(&wmf, allocator, 0xBEEF);
    // METAHEADER (18 bytes = 9 words)
    try appendU16Le(&wmf, allocator, 1);
    try appendU16Le(&wmf, allocator, 9);
    try appendU16Le(&wmf, allocator, 0x0300);
    try appendU32Le(&wmf, allocator, 19);
    try appendU16Le(&wmf, allocator, 1);
    try appendU32Le(&wmf, allocator, 7);
    try appendU16Le(&wmf, allocator, 0);
    // META_RECTANGLE (7 words = 14 bytes)
    try appendU32Le(&wmf, allocator, 7);
    try appendU16Le(&wmf, allocator, 0x041B);
    try appendU16Le(&wmf, allocator, 100);
    try appendU16Le(&wmf, allocator, 100);
    try appendU16Le(&wmf, allocator, 0);
    try appendU16Le(&wmf, allocator, 0);
    // META_EOF (3 words = 6 bytes)
    try appendU32Le(&wmf, allocator, 3);
    try appendU16Le(&wmf, allocator, 0x0000);

    try std.testing.expectEqual(Format.wmf, detectFormat(wmf.items));
    const wmf_out = try inspectBufferAlloc(allocator, wmf.items, .{});
    defer allocator.free(wmf_out);
    try std.testing.expect(std.mem.indexOf(u8, wmf_out, "Aldus Placeable Header") != null);
    try std.testing.expect(std.mem.indexOf(u8, wmf_out, "META_RECTANGLE") != null);
    try std.testing.expect(std.mem.indexOf(u8, wmf_out, "META_EOF") != null);
}

test "6. Windows Minidump (MDMP) with SystemInfo, ModuleList, ThreadList, Exception, MemoryList" {
    const allocator = std.testing.allocator;
    var dump = try allocator.alloc(u8, 1024);
    defer allocator.free(dump);
    @memset(dump, 0);

    // MINIDUMP_HEADER @ 0x00
    @memcpy(dump[0..4], "MDMP");
    std.mem.writeInt(u16, dump[4..6], 0xA793, .little);
    std.mem.writeInt(u32, dump[8..12], 5, .little); // 5 streams
    std.mem.writeInt(u32, dump[12..16], 32, .little); // Directory @ 32

    // Stream Directory @ 32 (5 * 12 = 60 bytes -> ends at 92)
    const entries = [_]struct { st: u32, sz: u32, rva: u32 }{
        .{ .st = 7, .sz = 56, .rva = 0x80 }, // SystemInfo
        .{ .st = 4, .sz = 4 + 108, .rva = 0xC0 }, // ModuleList (1 module)
        .{ .st = 3, .sz = 4 + 48, .rva = 0x140 }, // ThreadList (1 thread)
        .{ .st = 6, .sz = 168, .rva = 0x180 }, // ExceptionStream
        .{ .st = 5, .sz = 4 + 16, .rva = 0x240 }, // MemoryList (1 range)
    };
    for (entries, 0..) |e, idx| {
        const o = 32 + idx * 12;
        std.mem.writeInt(u32, dump[o..][0..4], e.st, .little);
        std.mem.writeInt(u32, dump[o + 4 ..][0..4], e.sz, .little);
        std.mem.writeInt(u32, dump[o + 8 ..][0..4], e.rva, .little);
    }

    // SystemInfo @ 0x80
    std.mem.writeInt(u16, dump[0x80..][0..2], 9, .little); // AMD64
    dump[0x86] = 8; // 8 CPUs
    dump[0x87] = 1; // Workstation
    std.mem.writeInt(u32, dump[0x88..][0..4], 10, .little);
    std.mem.writeInt(u32, dump[0x8C..][0..4], 0, .little);
    std.mem.writeInt(u32, dump[0x90..][0..4], 19045, .little);

    // ModuleList @ 0xC0, ModuleName MINIDUMP_STRING @ 0x280
    std.mem.writeInt(u32, dump[0xC0..][0..4], 1, .little);
    std.mem.writeInt(u64, dump[0xC4..][0..8], 0x00007FF700000000, .little);
    std.mem.writeInt(u32, dump[0xCC..][0..4], 0x20000, .little);
    std.mem.writeInt(u32, dump[0xD8..][0..4], 0x280, .little); // ModuleNameRva
    std.mem.writeInt(u32, dump[0xE4..][0..4], (1 << 16) | 2, .little); // FileVersion 1.2.3.4
    std.mem.writeInt(u32, dump[0xE8..][0..4], (3 << 16) | 4, .little);

    const mod_str = "vodka_app.exe";
    std.mem.writeInt(u32, dump[0x280..][0..4], @intCast(mod_str.len * 2), .little);
    for (mod_str, 0..) |c, k| {
        std.mem.writeInt(u16, dump[0x284 + k * 2 ..][0..2], c, .little);
    }

    // ThreadList @ 0x140
    std.mem.writeInt(u32, dump[0x140..][0..4], 1, .little);
    std.mem.writeInt(u32, dump[0x144..][0..4], 4096, .little); // TID 4096
    std.mem.writeInt(u64, dump[0x154..][0..8], 0x0000000000200000, .little); // TEB

    // ExceptionStream @ 0x180
    std.mem.writeInt(u32, dump[0x180..][0..4], 4096, .little);
    std.mem.writeInt(u32, dump[0x188..][0..4], 0xC0000005, .little); // ACCESS_VIOLATION
    std.mem.writeInt(u64, dump[0x198..][0..8], 0x00007FF700001234, .little);
    std.mem.writeInt(u32, dump[0x1A0..][0..4], 1, .little);
    std.mem.writeInt(u64, dump[0x1A8..][0..8], 0x00000000DEADBEEF, .little);

    // MemoryList @ 0x240
    std.mem.writeInt(u32, dump[0x240..][0..4], 1, .little);
    std.mem.writeInt(u64, dump[0x244..][0..8], 0x000000000014F000, .little);
    std.mem.writeInt(u32, dump[0x24C..][0..4], 0x1000, .little);
    std.mem.writeInt(u32, dump[0x250..][0..4], 0x300, .little);

    try std.testing.expectEqual(Format.minidump, detectFormat(dump));
    const report = try inspectBufferAlloc(allocator, dump, .{});
    defer allocator.free(report);
    try std.testing.expect(std.mem.indexOf(u8, report, "AMD64 (x86_64)") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "10.0.19045") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "vodka_app.exe") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "Ver=1.2.3.4") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "TID=4096") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "EXCEPTION_ACCESS_VIOLATION") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "0x00000000DEADBEEF") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "Start=0x000000000014F000") != null);
}

test "7. Microsoft MSF 7.0 PDB & standalone CodeView NB10" {
    const allocator = std.testing.allocator;

    // 5 blocks * 512 bytes = 2560 bytes:
    // Block 0: Superblock
    // Block 1: Free Block Map
    // Block 2: BlockMapAddr (points to Block 3 for Stream Directory)
    // Block 3: Stream Directory (2 streams: Stream 0 size 0, Stream 1 PDB Info size 40 in Block 4)
    // Block 4: PDB Info Stream (VC70, signature, age 5, GUID, named stream "/names")
    const bs: usize = 512;
    var pdb = try allocator.alloc(u8, bs * 5);
    defer allocator.free(pdb);
    @memset(pdb, 0);

    @memcpy(pdb[0..pdb_dump.msf7_magic.len], pdb_dump.msf7_magic);
    std.mem.writeInt(u32, pdb[32..36], bs, .little);
    std.mem.writeInt(u32, pdb[36..40], 1, .little);
    std.mem.writeInt(u32, pdb[40..44], 5, .little);
    std.mem.writeInt(u32, pdb[44..48], 16, .little); // NumDirectoryBytes: 4 + 2*4 + 1*4 = 16
    std.mem.writeInt(u32, pdb[48..52], 0, .little);
    std.mem.writeInt(u32, pdb[52..56], 2, .little); // BlockMapAddr = block 2

    // Block 2: directory lives in block 3
    std.mem.writeInt(u32, pdb[2 * bs ..][0..4], 3, .little);

    // Block 3: Stream Directory
    const dir = 3 * bs;
    std.mem.writeInt(u32, pdb[dir..][0..4], 2, .little); // 2 streams
    std.mem.writeInt(u32, pdb[dir + 4 ..][0..4], 0, .little); // Stream 0 size 0
    std.mem.writeInt(u32, pdb[dir + 8 ..][0..4], 39, .little); // Stream 1 size 39
    std.mem.writeInt(u32, pdb[dir + 12 ..][0..4], 4, .little); // Stream 1 -> Block 4

    // Block 4: PDB Info Stream
    const info = 4 * bs;
    std.mem.writeInt(u32, pdb[info..][0..4], 20000404, .little); // VC70
    std.mem.writeInt(u32, pdb[info + 4 ..][0..4], 0x65001122, .little);
    std.mem.writeInt(u32, pdb[info + 8 ..][0..4], 5, .little); // Age 5
    const guid = [16]u8{
        0x78, 0x56, 0x34, 0x12, 0xCD, 0xAB, 0xEF, 0xBE,
        0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
    };
    @memcpy(pdb[info + 12 .. info + 28], &guid);
    std.mem.writeInt(u32, pdb[info + 28 ..][0..4], 7, .little);
    @memcpy(pdb[info + 32 .. info + 39], "/names\x00");

    try std.testing.expectEqual(Format.pdb, detectFormat(pdb));
    const report = try inspectBufferAlloc(allocator, pdb, .{});
    defer allocator.free(report);
    try std.testing.expect(std.mem.indexOf(u8, report, "Microsoft MSF 7.0 PDB") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "20000404 (VC70)") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "{12345678-ABCD-BEEF-0102-030405060708}") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "/names") != null);

    // Standalone NB10 CodeView record
    var nb10: std.ArrayList(u8) = .empty;
    defer nb10.deinit(allocator);
    try nb10.appendSlice(allocator, "NB10");
    try appendU32Le(&nb10, allocator, 0);
    try appendU32Le(&nb10, allocator, 0x55AA1234);
    try appendU32Le(&nb10, allocator, 2);
    try nb10.appendSlice(allocator, "legacy.pdb\x00");

    try std.testing.expectEqual(Format.codeview, detectFormat(nb10.items));
    const cv_out = try inspectBufferAlloc(allocator, nb10.items, .{});
    defer allocator.free(cv_out);
    try std.testing.expect(std.mem.indexOf(u8, cv_out, "NB10 (PDB 2.0)") != null);
    try std.testing.expect(std.mem.indexOf(u8, cv_out, "legacy.pdb") != null);
}

test "8. 16-bit NE & 32-bit Linear Executable LE parsing" {
    const allocator = std.testing.allocator;

    // 8a. 16-bit NE with 1 CODE segment, 1 RT_FONT resource, Resident Name Table, Entry Table
    var ne = try allocator.alloc(u8, 512);
    defer allocator.free(ne);
    @memset(ne, 0);

    ne[0] = 'M';
    ne[1] = 'Z';
    std.mem.writeInt(u32, ne[0x3C..0x40], 0x80, .little);

    const h: usize = 0x80;
    ne[h] = 'N';
    ne[h + 1] = 'E';
    ne[h + 2] = 5;
    ne[h + 3] = 10;
    std.mem.writeInt(u16, ne[h + 4 ..][0..2], 0x70, .little); // EntryTableOffset
    std.mem.writeInt(u16, ne[h + 6 ..][0..2], 6, .little); // EntryTableLength
    ne[h + 13] = 0x80; // DLL/Library
    std.mem.writeInt(u16, ne[h + 28 ..][0..2], 1, .little); // SegCount = 1
    std.mem.writeInt(u16, ne[h + 34 ..][0..2], 0x40, .little); // SegTableOffset
    std.mem.writeInt(u16, ne[h + 36 ..][0..2], 0x48, .little); // ResTableOffset
    std.mem.writeInt(u16, ne[h + 38 ..][0..2], 0x60, .little); // ResidNamTable
    std.mem.writeInt(u16, ne[h + 50 ..][0..2], 4, .little); // AlignShift = 4
    ne[h + 54] = 2; // Windows 16-bit
    ne[h + 62] = 10;
    ne[h + 63] = 3; // Win 3.10

    // Segment 1 @ h+0x40
    std.mem.writeInt(u16, ne[h + 0x40 ..][0..2], 0x10, .little);
    std.mem.writeInt(u16, ne[h + 0x42 ..][0..2], 0x100, .little);
    std.mem.writeInt(u16, ne[h + 0x44 ..][0..2], 0x0050, .little); // CODE | MOVABLE | PRELOAD

    // Resource Table @ h+0x48: align shift 4, RT_FONT (0x8008), 1 entry
    std.mem.writeInt(u16, ne[h + 0x48 ..][0..2], 4, .little);
    std.mem.writeInt(u16, ne[h + 0x4A ..][0..2], 0x8008, .little); // RT_FONT
    std.mem.writeInt(u16, ne[h + 0x4C ..][0..2], 1, .little);
    std.mem.writeInt(u16, ne[h + 0x52 ..][0..2], 0x20, .little); // rnOffset
    std.mem.writeInt(u16, ne[h + 0x54 ..][0..2], 0x04, .little); // rnLength
    std.mem.writeInt(u16, ne[h + 0x56 ..][0..2], 0x0C30, .little);
    std.mem.writeInt(u16, ne[h + 0x58 ..][0..2], 0x8001, .little); // ID 1

    // Resident Name Table @ h+0x60: "VODKAFON" ord 0
    ne[h + 0x60] = 8;
    @memcpy(ne[h + 0x61 .. h + 0x69], "VODKAFON");
    std.mem.writeInt(u16, ne[h + 0x69 ..][0..2], 0, .little);
    ne[h + 0x6B] = 0;

    // Entry Table @ h+0x70: 1 fixed entry in Seg 1 @ 0x0040
    ne[h + 0x70] = 1;
    ne[h + 0x71] = 1; // Fixed Seg 1
    ne[h + 0x72] = 0x03;
    std.mem.writeInt(u16, ne[h + 0x73 ..][0..2], 0x0040, .little);
    ne[h + 0x75] = 0;

    try std.testing.expectEqual(Format.ne_le, detectFormat(ne));
    const ne_out = try inspectBufferAlloc(allocator, ne, .{});
    defer allocator.free(ne_out);
    try std.testing.expect(std.mem.indexOf(u8, ne_out, "16-bit Windows New Executable (NE)") != null);
    try std.testing.expect(std.mem.indexOf(u8, ne_out, "RT_FONT") != null);
    try std.testing.expect(std.mem.indexOf(u8, ne_out, "VODKAFON") != null);
    try std.testing.expect(std.mem.indexOf(u8, ne_out, "FIXED Seg=1 Off=0x0040") != null);

    // 8b. 32-bit LE (.VxD) with Object Table & Resident Name
    var le = try allocator.alloc(u8, 512);
    defer allocator.free(le);
    @memset(le, 0);
    le[0] = 'M';
    le[1] = 'Z';
    std.mem.writeInt(u32, le[0x3C..0x40], 0x40, .little);

    const lh: usize = 0x40;
    le[lh] = 'L';
    le[lh + 1] = 'E';
    std.mem.writeInt(u16, le[lh + 8 ..][0..2], 2, .little); // Intel 80386
    std.mem.writeInt(u16, le[lh + 10 ..][0..2], 4, .little); // Windows 386
    std.mem.writeInt(u32, le[lh + 16 ..][0..4], 0x00008000, .little); // DLL/VxD
    std.mem.writeInt(u32, le[lh + 20 ..][0..4], 2, .little);
    std.mem.writeInt(u32, le[lh + 40 ..][0..4], 4096, .little);
    std.mem.writeInt(u32, le[lh + 64 ..][0..4], 0xA0, .little); // ObjectTableOffset
    std.mem.writeInt(u32, le[lh + 68 ..][0..4], 1, .little); // 1 object
    std.mem.writeInt(u32, le[lh + 92 ..][0..4], 0xC0, .little); // ResidentNameTableOffset

    // Object #1 @ lh+0xA0
    std.mem.writeInt(u32, le[lh + 0xA0 ..][0..4], 0x1000, .little);
    std.mem.writeInt(u32, le[lh + 0xA4 ..][0..4], 0x10000, .little);
    std.mem.writeInt(u32, le[lh + 0xA8 ..][0..4], 0x2005, .little); // READ | EXEC | 32BIT
    std.mem.writeInt(u32, le[lh + 0xAC ..][0..4], 1, .little);
    std.mem.writeInt(u32, le[lh + 0xB0 ..][0..4], 1, .little);

    // Resident Name @ lh+0xC0: "VODKAVXD"
    le[lh + 0xC0] = 8;
    @memcpy(le[lh + 0xC1 .. lh + 0xC9], "VODKAVXD");
    std.mem.writeInt(u16, le[lh + 0xC9 ..][0..2], 0, .little);

    try std.testing.expectEqual(Format.ne_le, detectFormat(le));
    const le_out = try inspectBufferAlloc(allocator, le, .{});
    defer allocator.free(le_out);
    try std.testing.expect(std.mem.indexOf(u8, le_out, "Linear Executable (LE)") != null);
    try std.testing.expect(std.mem.indexOf(u8, le_out, "Intel 80386 / Windows 386") != null);
    try std.testing.expect(std.mem.indexOf(u8, le_out, "READ EXEC 32BIT") != null);
    try std.testing.expect(std.mem.indexOf(u8, le_out, "VODKAVXD") != null);
}
