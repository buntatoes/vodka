// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka PE64 Debug & Unwind Utility (vodka-dbg) — CLI entry point.

const std = @import("std");

pub const pe_unwind = @import("pe_unwind.zig");
pub const gdb_script = @import("gdb_script.zig");

const VERSION = "vodka-dbg 0.1.0";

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
        \\Usage: vodka-dbg <command> [options]
        \\
        \\Vodka PE64 .pdata/.xdata SEH stack unwinder & GDB/LLDB debug script generator.
        \\
        \\Commands:
        \\  pdata <pe64.exe|dll>             Dump PE64 .pdata function count & decoded .xdata ops
        \\  lookup <pe64.exe|dll> <hex_rva>  Binary-search function at RVA & print prolog unwind ops
        \\  emit-gdb [-o <out.gdb>]          Emit Vodka GDB initialization script
        \\  emit-lldb [-o <out.lldb>]        Emit Vodka LLDB initialization script
        \\  --selftest                       Run host register snapshot & synthetic PE64 unwind test
        \\  --version                        Print version information
        \\  --help                           Show this help message
        \\
    );
}

fn parseHexRva(text: []const u8) !u32 {
    const trimmed = if (std.mem.startsWith(u8, text, "0x") or std.mem.startsWith(u8, text, "0X"))
        text[2..]
    else
        text;
    return try std.fmt.parseInt(u32, trimmed, 16);
}

fn appendUnwindDetails(
    allocator: std.mem.Allocator,
    out: *std.ArrayList(u8),
    rf: pe_unwind.RuntimeFunction,
    info: *const pe_unwind.DecodedUnwindInfo,
) !void {
    const hdr = try std.fmt.allocPrint(
        allocator,
        "  RUNTIME_FUNCTION [0x{x:0>8}..0x{x:0>8}) unwind_rva=0x{x:0>8}\n" ++
            "    version={d} flags=0x{x:0>2} (EHANDLER={s} UHANDLER={s} CHAININFO={s}) prolog=0x{x:0>2} codes={d}\n",
        .{
            rf.begin_address,
            rf.end_address,
            rf.unwind_data,
            info.version,
            info.flags,
            if (info.hasExceptionHandler()) "yes" else "no",
            if (info.hasUnwindHandler()) "yes" else "no",
            if (info.isChained()) "yes" else "no",
            info.size_of_prolog,
            info.count_of_codes,
        },
    );
    defer allocator.free(hdr);
    try out.appendSlice(allocator, hdr);

    if (info.frame_register != 0) {
        const fp_line = try std.fmt.allocPrint(
            allocator,
            "    frame_register={s} frame_offset=0x{x}\n",
            .{ pe_unwind.gpRegName(info.frame_register), info.frameOffsetBytes() },
        );
        defer allocator.free(fp_line);
        try out.appendSlice(allocator, fp_line);
    }

    if (info.exception_handler_rva) |hrva| {
        const h_line = try std.fmt.allocPrint(allocator, "    exception_handler_rva=0x{x:0>8}\n", .{hrva});
        defer allocator.free(h_line);
        try out.appendSlice(allocator, h_line);
    }

    if (info.chained_function) |cf| {
        const c_line = try std.fmt.allocPrint(
            allocator,
            "    chained_function=[0x{x:0>8}..0x{x:0>8}) unwind_rva=0x{x:0>8}\n",
            .{ cf.begin_address, cf.end_address, cf.unwind_data },
        );
        defer allocator.free(c_line);
        try out.appendSlice(allocator, c_line);
    }

    for (info.ops) |op| {
        const op_str = try op.formatAlloc(allocator);
        defer allocator.free(op_str);
        try out.appendSlice(allocator, "    ");
        try out.appendSlice(allocator, op_str);
        try out.append(allocator, '\n');
    }
}

pub fn formatPdataDump(allocator: std.mem.Allocator, pe: *const pe_unwind.Pe64Image, max_samples: usize) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    const summary = try std.fmt.allocPrint(
        allocator,
        "PE64 Exception Directory (.pdata)\n" ++
            "  image_base:         0x{x:0>16}\n" ++
            "  entry_point_rva:    0x{x:0>8}\n" ++
            "  exception_dir_rva:  0x{x:0>8} (size={d} bytes)\n" ++
            "  runtime_functions:  {d}\n",
        .{
            pe.image_base,
            pe.entry_point_rva,
            pe.exception_dir_rva,
            pe.exception_dir_size,
            pe.runtime_functions.len,
        },
    );
    defer allocator.free(summary);
    try out.appendSlice(allocator, summary);

    const sample_count = @min(pe.runtime_functions.len, max_samples);
    for (pe.runtime_functions[0..sample_count]) |rf| {
        var info = pe.decodeUnwindInfo(allocator, rf) catch {
            const fallback = try std.fmt.allocPrint(
                allocator,
                "  RUNTIME_FUNCTION [0x{x:0>8}..0x{x:0>8}) unwind_rva=0x{x:0>8} (unreadable .xdata)\n",
                .{ rf.begin_address, rf.end_address, rf.unwind_data },
            );
            defer allocator.free(fallback);
            try out.appendSlice(allocator, fallback);
            continue;
        };
        defer info.deinit(allocator);
        try appendUnwindDetails(allocator, &out, rf, &info);
    }

    if (pe.runtime_functions.len > sample_count) {
        const tail = try std.fmt.allocPrint(
            allocator,
            "  ... ({d} additional RUNTIME_FUNCTION entries omitted)\n",
            .{pe.runtime_functions.len - sample_count},
        );
        defer allocator.free(tail);
        try out.appendSlice(allocator, tail);
    }

    return try out.toOwnedSlice(allocator);
}

pub fn formatLookupDump(allocator: std.mem.Allocator, pe: *const pe_unwind.Pe64Image, rva: u32) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    const rf = pe.lookupRuntimeFunction(rva) orelse {
        const msg = try std.fmt.allocPrint(
            allocator,
            "RVA 0x{x:0>8}: no enclosing RUNTIME_FUNCTION (leaf function or outside .pdata)\n",
            .{rva},
        );
        defer allocator.free(msg);
        try out.appendSlice(allocator, msg);
        return try out.toOwnedSlice(allocator);
    };

    var info = try pe.decodeUnwindInfo(allocator, rf);
    defer info.deinit(allocator);

    const hdr = try std.fmt.allocPrint(
        allocator,
        "Lookup RVA 0x{x:0>8} (offset +0x{x} into function):\n",
        .{ rva, rva - rf.begin_address },
    );
    defer allocator.free(hdr);
    try out.appendSlice(allocator, hdr);
    try appendUnwindDetails(allocator, &out, rf, &info);

    return try out.toOwnedSlice(allocator);
}

fn parseOptionalOutputFlag(raw_args: []const [*:0]const u8, start_idx: usize) !?[]const u8 {
    var out_path: ?[]const u8 = null;
    var idx = start_idx;
    while (idx < raw_args.len) : (idx += 1) {
        const arg = std.mem.span(raw_args[idx]);
        if (std.mem.eql(u8, arg, "-o") or std.mem.eql(u8, arg, "--output")) {
            idx += 1;
            if (idx >= raw_args.len) return error.MissingOutputPath;
            out_path = std.mem.span(raw_args[idx]);
        } else {
            return error.UnknownOption;
        }
    }
    return out_path;
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    if (raw_args.len < 2) {
        printHelp();
        return 1;
    }

    const cmd = std.mem.span(raw_args[1]);
    if (std.mem.eql(u8, cmd, "--help") or std.mem.eql(u8, cmd, "-h")) {
        printHelp();
        return 0;
    }
    if (std.mem.eql(u8, cmd, "--version") or std.mem.eql(u8, cmd, "-v")) {
        writeFd(1, VERSION ++ "\n");
        return 0;
    }
    if (std.mem.eql(u8, cmd, "--selftest")) {
        pe_unwind.runSelfTest(allocator) catch {
            writeFd(2, "vodka-dbg: selftest failed\n");
            return 1;
        };
        writeFd(1, "VODKA_DBG_SELFTEST_OK\n");
        return 0;
    }
    if (std.mem.eql(u8, cmd, "pdata")) {
        if (raw_args.len < 3) {
            writeFd(2, "vodka-dbg: usage: vodka-dbg pdata <pe64.exe|dll>\n");
            return 2;
        }
        const path = std.mem.span(raw_args[2]);
        const bytes = readFileAlloc(allocator, path) catch {
            writeFd(2, "vodka-dbg: failed to read PE64 file\n");
            return 1;
        };
        defer allocator.free(bytes);

        var pe = pe_unwind.Pe64Image.parse(allocator, bytes) catch {
            writeFd(2, "vodka-dbg: invalid PE64 image\n");
            return 1;
        };
        defer pe.deinit(allocator);

        const dump = try formatPdataDump(allocator, &pe, 16);
        defer allocator.free(dump);
        writeFd(1, dump);
        return 0;
    }
    if (std.mem.eql(u8, cmd, "lookup")) {
        if (raw_args.len < 4) {
            writeFd(2, "vodka-dbg: usage: vodka-dbg lookup <pe64.exe|dll> <hex_rva>\n");
            return 2;
        }
        const path = std.mem.span(raw_args[2]);
        const rva_str = std.mem.span(raw_args[3]);
        const rva = parseHexRva(rva_str) catch {
            writeFd(2, "vodka-dbg: invalid hexadecimal RVA\n");
            return 2;
        };

        const bytes = readFileAlloc(allocator, path) catch {
            writeFd(2, "vodka-dbg: failed to read PE64 file\n");
            return 1;
        };
        defer allocator.free(bytes);

        var pe = pe_unwind.Pe64Image.parse(allocator, bytes) catch {
            writeFd(2, "vodka-dbg: invalid PE64 image\n");
            return 1;
        };
        defer pe.deinit(allocator);

        const dump = try formatLookupDump(allocator, &pe, rva);
        defer allocator.free(dump);
        writeFd(1, dump);
        return 0;
    }
    if (std.mem.eql(u8, cmd, "emit-gdb")) {
        const out_path = parseOptionalOutputFlag(raw_args, 2) catch {
            writeFd(2, "vodka-dbg: usage: vodka-dbg emit-gdb [-o <out.gdb>]\n");
            return 2;
        };
        const script = try gdb_script.emitGdbInit(allocator);
        defer allocator.free(script);
        if (out_path) |p| {
            writeFile(allocator, p, script) catch {
                writeFd(2, "vodka-dbg: failed to write GDB script\n");
                return 1;
            };
        } else {
            writeFd(1, script);
        }
        return 0;
    }
    if (std.mem.eql(u8, cmd, "emit-lldb")) {
        const out_path = parseOptionalOutputFlag(raw_args, 2) catch {
            writeFd(2, "vodka-dbg: usage: vodka-dbg emit-lldb [-o <out.lldb>]\n");
            return 2;
        };
        const script = try gdb_script.emitLldbInit(allocator);
        defer allocator.free(script);
        if (out_path) |p| {
            writeFile(allocator, p, script) catch {
                writeFd(2, "vodka-dbg: failed to write LLDB script\n");
                return 1;
            };
        } else {
            writeFd(1, script);
        }
        return 0;
    }

    writeFd(2, "vodka-dbg: unknown command (try --help)\n");
    return 2;
}

test "vodka-dbg pdata and lookup formatting on synthetic PE64" {
    const allocator = std.testing.allocator;
    const bytes = try pe_unwind.buildSyntheticPe64(allocator);
    defer allocator.free(bytes);

    var pe = try pe_unwind.Pe64Image.parse(allocator, bytes);
    defer pe.deinit(allocator);

    const pdata_txt = try formatPdataDump(allocator, &pe, 8);
    defer allocator.free(pdata_txt);
    try std.testing.expect(std.mem.indexOf(u8, pdata_txt, "runtime_functions:  3") != null);
    try std.testing.expect(std.mem.indexOf(u8, pdata_txt, "UWOP_SET_FPREG") != null);
    try std.testing.expect(std.mem.indexOf(u8, pdata_txt, "chained_function=") != null);

    const lookup_txt = try formatLookupDump(allocator, &pe, 0x1010);
    defer allocator.free(lookup_txt);
    try std.testing.expect(std.mem.indexOf(u8, lookup_txt, "Lookup RVA 0x00001010") != null);
    try std.testing.expect(std.mem.indexOf(u8, lookup_txt, "exception_handler_rva=0x000010f0") != null);

    const miss_txt = try formatLookupDump(allocator, &pe, 0x9999);
    defer allocator.free(miss_txt);
    try std.testing.expect(std.mem.indexOf(u8, miss_txt, "no enclosing RUNTIME_FUNCTION") != null);

    try std.testing.expectEqual(@as(u32, 0x1020), try parseHexRva("0x1020"));
    try std.testing.expectEqual(@as(u32, 0xABCD), try parseHexRva("ABCD"));
}

test {
    _ = pe_unwind;
    _ = gdb_script;
}
