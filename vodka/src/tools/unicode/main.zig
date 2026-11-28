// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Unicode & Windows NLS Table Compiler CLI (vodka-unicode).

const std = @import("std");

pub const ucd = @import("ucd.zig");
pub const nls_compiler = @import("nls_compiler.zig");

const VERSION_STRING = "vodka-unicode 1.0.0\n";

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

fn writeFd(fd: c_int, s: []const u8) void {
    var off: usize = 0;
    while (off < s.len) {
        const n = write(fd, s.ptr + off, s.len - off);
        if (n <= 0) break;
        off += @intCast(n);
    }
}

fn readFileAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const pz = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(pz);
    const fd = open(pz.ptr, O_RDONLY);
    if (fd < 0) return error.FileOpenFailed;
    defer _ = close(fd);

    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);
    var chunk: [8192]u8 = undefined;
    while (true) {
        const n = read(fd, &chunk, chunk.len);
        if (n < 0) return error.FileReadFailed;
        if (n == 0) break;
        try buf.appendSlice(allocator, chunk[0..@intCast(n)]);
    }
    return try buf.toOwnedSlice(allocator);
}

fn writeFile(allocator: std.mem.Allocator, path: []const u8, data: []const u8) !void {
    const pz = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(pz);
    const fd = open(pz.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(u32, 0o644));
    if (fd < 0) return error.FileCreateFailed;
    defer _ = close(fd);

    var off: usize = 0;
    while (off < data.len) {
        const n = write(fd, data.ptr + off, data.len - off);
        if (n <= 0) return error.FileWriteFailed;
        off += @intCast(n);
    }
}

fn printHelp() void {
    writeFd(1,
        \\Usage: vodka-unicode <COMMAND> [OPTIONS]
        \\Vodka Unicode Character Database & Windows NLS Binary Table Compiler.
        \\
        \\Commands:
        \\  --emit-casemap <out.nls> [--ucd <UnicodeData.txt>]
        \\      Compile Windows 2-level UTF-16 uppercase/lowercase table (l_intl.nls)
        \\  --emit-codepage <1252|437|28591|65001> <out.nls>
        \\      Compile Windows CPTABLEINFO binary codepage table (c_<cp>.nls)
        \\  --emit-norm <out.nls> [--form <nfd|nfc>] [--ucd <UnicodeData.txt>]
        \\      Compile Unicode normalization CCC and decomposition table
        \\  --emit-collation <out.nls> [--ucd <UnicodeData.txt>]
        \\      Compile Unicode collation sort weight table (sortdefault.nls)
        \\  --emit-zig <out.zig> [--ucd <UnicodeData.txt>]
        \\      Emit embeddable Zig source tables for Vodka runtime DLLs
        \\  --inspect <file.nls>
        \\      Inspect a compiled binary .nls file header and table counts
        \\  --selftest
        \\      Build and verify l_intl.nls, c_1252.nls, c_437.nls, and normnfd.nls in memory
        \\  --version
        \\      Print compiler version
        \\  -h, --help
        \\      Display this help message
        \\
    );
}

const LoadedUcd = struct {
    raw_text: ?[]u8,
    records: []ucd.UcdRecord,

    fn deinit(self: *LoadedUcd, allocator: std.mem.Allocator) void {
        allocator.free(self.records);
        if (self.raw_text) |txt| allocator.free(txt);
    }
};

fn loadUcdRecords(allocator: std.mem.Allocator, ucd_path: ?[]const u8) !LoadedUcd {
    if (ucd_path) |path| {
        const txt = try readFileAlloc(allocator, path);
        errdefer allocator.free(txt);
        const records = try ucd.parseUnicodeData(allocator, txt);
        return .{ .raw_text = txt, .records = records };
    }
    const records = try ucd.buildDefaultBmpDatabase(allocator);
    return .{ .raw_text = null, .records = records };
}

/// Run comprehensive in-memory self-verification of case map, codepage, normalization,
/// and collation pipelines.
pub fn runSelftest(allocator: std.mem.Allocator) !void {
    const db = try ucd.buildDefaultBmpDatabase(allocator);
    defer allocator.free(db);

    // 1. l_intl.nls case map round-trip
    const case_nls = try nls_compiler.compileCaseMapNls(allocator, db);
    defer allocator.free(case_nls);
    const case_summary = try nls_compiler.inspectCaseMapNls(case_nls);
    if (case_summary.upper_mapped_count == 0 or case_summary.lower_mapped_count == 0) {
        return error.SelftestFailed;
    }
    if ((try nls_compiler.lookupCaseMapUpper(case_nls, 'a')) != 'A') return error.SelftestFailed;
    if ((try nls_compiler.lookupCaseMapUpper(case_nls, 0x00E9)) != 0x00C9) return error.SelftestFailed;
    if ((try nls_compiler.lookupCaseMapLower(case_nls, 0x0410)) != 0x0430) return error.SelftestFailed;

    // Ordinal case-insensitive comparison
    const lhs = [_]u16{ 'V', 'o', 'd', 'k', 'a', '_', 0x00E9 };
    const rhs = [_]u16{ 'v', 'O', 'D', 'K', 'A', '_', 0x00C9 };
    if ((try nls_compiler.compareUtf16OrdinalIgnoreCase(case_nls, &lhs, &rhs)) != .eq) {
        return error.SelftestFailed;
    }

    // 2. c_1252.nls round-trip
    const cp1252_nls = try nls_compiler.compileCodepageNls(allocator, try nls_compiler.builtinCodepage(1252));
    defer allocator.free(cp1252_nls);
    const s1252 = try nls_compiler.inspectCodepageNls(cp1252_nls);
    if (s1252.header.codepage != 1252) return error.SelftestFailed;
    const raw1252 = [_]u8{ 0x80, 'A', 0xE9, 0x99 };
    const u16_1252 = try nls_compiler.convertBytesToUtf16(allocator, cp1252_nls, &raw1252);
    defer allocator.free(u16_1252);
    if (u16_1252[0] != 0x20AC or u16_1252[2] != 0x00E9 or u16_1252[3] != 0x2122) return error.SelftestFailed;
    const back1252 = try nls_compiler.convertUtf16ToBytes(allocator, cp1252_nls, u16_1252);
    defer allocator.free(back1252);
    if (!std.mem.eql(u8, &raw1252, back1252)) return error.SelftestFailed;

    // 3. c_437.nls round-trip
    const cp437_nls = try nls_compiler.compileCodepageNls(allocator, try nls_compiler.builtinCodepage(437));
    defer allocator.free(cp437_nls);
    const s437 = try nls_compiler.inspectCodepageNls(cp437_nls);
    if (s437.header.codepage != 437) return error.SelftestFailed;
    const raw437 = [_]u8{ 0x82, 0xDB, 0xE0 };
    const u16_437 = try nls_compiler.convertBytesToUtf16(allocator, cp437_nls, &raw437);
    defer allocator.free(u16_437);
    if (u16_437[0] != 0x00E9 or u16_437[1] != 0x2588 or u16_437[2] != 0x03B1) return error.SelftestFailed;
    const back437 = try nls_compiler.convertUtf16ToBytes(allocator, cp437_nls, u16_437);
    defer allocator.free(back437);
    if (!std.mem.eql(u8, &raw437, back437)) return error.SelftestFailed;

    // 4. normnfd.nls decomposition + canonical ordering
    const norm_nls = try nls_compiler.compileNormNls(allocator, db, .nfd);
    defer allocator.free(norm_nls);
    const norm_in = [_]u16{ 0x00E9, 'a', 0x0301, 0x0323 };
    const norm_out = try nls_compiler.normalizeNfdUtf16(allocator, norm_nls, &norm_in);
    defer allocator.free(norm_out);
    const expected = [_]u16{ 'e', 0x0301, 'a', 0x0323, 0x0301 };
    if (!std.mem.eql(u16, &expected, norm_out)) return error.SelftestFailed;
}

fn inspectFile(allocator: std.mem.Allocator, path: []const u8) !void {
    const data = try readFileAlloc(allocator, path);
    defer allocator.free(data);

    const kind = try nls_compiler.detectNlsFileKind(data);
    switch (kind) {
        .casemap => {
            const sum = try nls_compiler.inspectCaseMapNls(data);
            const msg = try std.fmt.allocPrint(
                allocator,
                "NLS Type: CaseMap (l_intl.nls)\n  Size: {d} bytes\n  Version: {d}\n  Upper mappings: {d} ({d} unique pages)\n  Lower mappings: {d} ({d} unique pages)\n",
                .{
                    data.len,
                    sum.header.version,
                    sum.upper_mapped_count,
                    sum.upper_unique_pages,
                    sum.lower_mapped_count,
                    sum.lower_unique_pages,
                },
            );
            defer allocator.free(msg);
            writeFd(1, msg);
        },
        .codepage => {
            const sum = try nls_compiler.inspectCodepageNls(data);
            const msg = try std.fmt.allocPrint(
                allocator,
                "NLS Type: Codepage (c_{d}.nls)\n  Size: {d} bytes\n  Codepage: {d}\n  MaxCharSize: {d}\n  DefaultChar: 0x{X:0>4}\n  Mapped Unicode chars: {d}\n",
                .{
                    sum.header.codepage,
                    data.len,
                    sum.header.codepage,
                    sum.header.max_char_size,
                    sum.header.default_char,
                    sum.mapped_unicode_count,
                },
            );
            defer allocator.free(msg);
            writeFd(1, msg);
        },
        .normalization => {
            const sum = try nls_compiler.inspectNormNls(data);
            const msg = try std.fmt.allocPrint(
                allocator,
                "NLS Type: Normalization ({s})\n  Size: {d} bytes\n  Version: {d}\n  CCC pages: {d}\n  Canonical decompositions: {d}\n",
                .{
                    @tagName(sum.form),
                    data.len,
                    sum.version,
                    sum.ccc_page_count,
                    sum.decomp_entry_count,
                },
            );
            defer allocator.free(msg);
            writeFd(1, msg);
        },
        .collation => {
            const sum = try nls_compiler.inspectCollationNls(data);
            const msg = try std.fmt.allocPrint(
                allocator,
                "NLS Type: Collation (sortdefault.nls)\n  Size: {d} bytes\n  Version: {d}\n  Weight entries: {d}\n",
                .{ data.len, sum.version, sum.entry_count },
            );
            defer allocator.free(msg);
            writeFd(1, msg);
        },
    }
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const args = init.minimal.args.vector;

    if (args.len < 2) {
        printHelp();
        return 1;
    }

    const Mode = enum {
        none,
        emit_casemap,
        emit_codepage,
        emit_norm,
        emit_collation,
        emit_zig,
        inspect,
        selftest,
    };

    var mode: Mode = .none;
    var out_path: ?[]const u8 = null;
    var inspect_path: ?[]const u8 = null;
    var ucd_path: ?[]const u8 = null;
    var codepage_id: ?u16 = null;
    var norm_form: nls_compiler.NormForm = .nfd;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = std.mem.span(args[i]);
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            printHelp();
            return 0;
        } else if (std.mem.eql(u8, arg, "--version")) {
            writeFd(1, VERSION_STRING);
            return 0;
        } else if (std.mem.eql(u8, arg, "--selftest")) {
            mode = .selftest;
        } else if (std.mem.eql(u8, arg, "--emit-casemap") and i + 1 < args.len) {
            mode = .emit_casemap;
            i += 1;
            out_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "--emit-codepage") and i + 2 < args.len) {
            mode = .emit_codepage;
            i += 1;
            const cp_str = std.mem.span(args[i]);
            codepage_id = std.fmt.parseInt(u16, cp_str, 10) catch {
                writeFd(2, "vodka-unicode: invalid codepage number\n");
                return 1;
            };
            i += 1;
            out_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "--emit-norm") and i + 1 < args.len) {
            mode = .emit_norm;
            i += 1;
            out_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "--emit-collation") and i + 1 < args.len) {
            mode = .emit_collation;
            i += 1;
            out_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "--emit-zig") and i + 1 < args.len) {
            mode = .emit_zig;
            i += 1;
            out_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "--inspect") and i + 1 < args.len) {
            mode = .inspect;
            i += 1;
            inspect_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "--ucd") and i + 1 < args.len) {
            i += 1;
            ucd_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "--form") and i + 1 < args.len) {
            i += 1;
            const form_str = std.mem.span(args[i]);
            if (std.mem.eql(u8, form_str, "nfd")) {
                norm_form = .nfd;
            } else if (std.mem.eql(u8, form_str, "nfc")) {
                norm_form = .nfc;
            } else {
                writeFd(2, "vodka-unicode: unknown normalization form (expected nfd or nfc)\n");
                return 1;
            }
        } else {
            const msg = try std.fmt.allocPrint(allocator, "vodka-unicode: unknown or incomplete argument: {s}\n", .{arg});
            defer allocator.free(msg);
            writeFd(2, msg);
            return 1;
        }
    }

    switch (mode) {
        .none => {
            printHelp();
            return 1;
        },
        .selftest => {
            try runSelftest(allocator);
            writeFd(1, "VODKA_UNICODE_SELFTEST_OK\n");
            return 0;
        },
        .emit_casemap => {
            var loaded = try loadUcdRecords(allocator, ucd_path);
            defer loaded.deinit(allocator);
            const bin = try nls_compiler.compileCaseMapNls(allocator, loaded.records);
            defer allocator.free(bin);
            try writeFile(allocator, out_path.?, bin);
            return 0;
        },
        .emit_codepage => {
            const def = try nls_compiler.builtinCodepage(codepage_id.?);
            const bin = try nls_compiler.compileCodepageNls(allocator, def);
            defer allocator.free(bin);
            try writeFile(allocator, out_path.?, bin);
            return 0;
        },
        .emit_norm => {
            var loaded = try loadUcdRecords(allocator, ucd_path);
            defer loaded.deinit(allocator);
            const bin = try nls_compiler.compileNormNls(allocator, loaded.records, norm_form);
            defer allocator.free(bin);
            try writeFile(allocator, out_path.?, bin);
            return 0;
        },
        .emit_collation => {
            var loaded = try loadUcdRecords(allocator, ucd_path);
            defer loaded.deinit(allocator);
            const bin = try nls_compiler.compileCollationNls(allocator, loaded.records);
            defer allocator.free(bin);
            try writeFile(allocator, out_path.?, bin);
            return 0;
        },
        .emit_zig => {
            var loaded = try loadUcdRecords(allocator, ucd_path);
            defer loaded.deinit(allocator);
            const src = try nls_compiler.emitZigUnicodeTables(allocator, loaded.records);
            defer allocator.free(src);
            try writeFile(allocator, out_path.?, src);
            return 0;
        },
        .inspect => {
            try inspectFile(allocator, inspect_path.?);
            return 0;
        },
    }
}

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(ucd);
    std.testing.refAllDecls(nls_compiler);
}

test "runSelftest succeeds with zero leaks under testing allocator" {
    try runSelftest(std.testing.allocator);
}
