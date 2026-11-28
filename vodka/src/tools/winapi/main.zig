// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-winapi: Pure-Zig Win32/NT API Static Analyzer, Signature Checker,
// Documentation Extractor, Build Log Filter, and Struct-Layout Test Generator.

const std = @import("std");

pub const types = @import("types.zig");
pub const parser = @import("parser.zig");
pub const checker = @import("checker.zig");
pub const testgen = @import("testgen.zig");

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;
const DT_DIR: u8 = 4;

const Dirent = extern struct {
    d_ino: u64,
    d_off: i64,
    d_reclen: u16,
    d_type: u8,
    d_name: [256]u8,
};

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn opendir(name: [*:0]const u8) ?*anyopaque;
extern "c" fn readdir(dirp: *anyopaque) ?*Dirent;
extern "c" fn closedir(dirp: *anyopaque) c_int;

fn writeFd(fd: c_int, s: []const u8) void {
    var off: usize = 0;
    while (off < s.len) {
        const n = write(fd, s.ptr + off, s.len - off);
        if (n <= 0) break;
        off += @intCast(n);
    }
}

fn readFdAlloc(allocator: std.mem.Allocator, fd: c_int) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);
    var chunk: [4096]u8 = undefined;
    while (true) {
        const n = read(fd, &chunk, chunk.len);
        if (n < 0) return error.FileReadFailed;
        if (n == 0) break;
        try buf.appendSlice(allocator, chunk[0..@intCast(n)]);
    }
    return try buf.toOwnedSlice(allocator);
}

fn readFileAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const pz = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(pz);
    const fd = open(pz.ptr, O_RDONLY);
    if (fd < 0) return error.FileOpenFailed;
    defer _ = close(fd);
    return try readFdAlloc(allocator, fd);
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

fn hasScanExt(name: []const u8) bool {
    return std.mem.endsWith(u8, name, ".zig") or
        std.mem.endsWith(u8, name, ".h") or
        std.mem.endsWith(u8, name, ".c") or
        std.mem.endsWith(u8, name, ".spec");
}

fn collectSourceFiles(
    allocator: std.mem.Allocator,
    path: []const u8,
    out_files: *std.ArrayList([]u8),
) !void {
    const pz = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(pz);

    if (opendir(pz.ptr)) |dirp| {
        defer _ = closedir(dirp);
        const trimmed = std.mem.trimEnd(u8, path, "/");
        while (readdir(dirp)) |ent| {
            const name_ptr: [*:0]const u8 = @ptrCast(&ent.d_name);
            const name = std.mem.span(name_ptr);
            if (std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) continue;
            if (name.len > 0 and name[0] == '.') continue;

            const child = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ trimmed, name });
            if (ent.d_type == DT_DIR) {
                defer allocator.free(child);
                try collectSourceFiles(allocator, child, out_files);
            } else if (hasScanExt(name)) {
                try out_files.append(allocator, child);
            } else {
                allocator.free(child);
            }
        }
        return;
    }

    // Not a directory; treat as a single file
    try out_files.append(allocator, try allocator.dupe(u8, path));
}

fn scanPathExports(
    allocator: std.mem.Allocator,
    path: []const u8,
    impl_out: *std.ArrayList(parser.ExportDecl),
    spec_out: *std.ArrayList(parser.ExportDecl),
) !usize {
    var files: std.ArrayList([]u8) = .empty;
    defer {
        for (files.items) |f| allocator.free(f);
        files.deinit(allocator);
    }
    try collectSourceFiles(allocator, path, &files);

    // Deterministic ordering by path
    std.mem.sort([]u8, files.items, {}, struct {
        fn lessThan(_: void, a: []u8, b: []u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lessThan);

    var scanned: usize = 0;
    for (files.items) |f| {
        const content = readFileAlloc(allocator, f) catch continue;
        defer allocator.free(content);
        scanned += 1;

        if (std.mem.endsWith(u8, f, ".zig")) {
            var parsed = try parser.parseZigExports(allocator, content, f);
            defer parsed.deinit(allocator);
            for (parsed.items) |item| try impl_out.append(allocator, item);
        } else if (std.mem.endsWith(u8, f, ".spec")) {
            var parsed = try parser.parseSpecExports(allocator, content, f);
            defer parsed.deinit(allocator);
            for (parsed.items) |item| try spec_out.append(allocator, item);
        } else if (std.mem.endsWith(u8, f, ".h") or std.mem.endsWith(u8, f, ".c")) {
            var parsed = try parser.parseCDeclarations(allocator, content, f);
            defer parsed.deinit(allocator);
            for (parsed.items) |item| try impl_out.append(allocator, item);
        }
    }
    return scanned;
}

pub const Command = enum {
    help,
    version,
    selftest,
    check,
    extract,
    gen_tests,
    filter,
};

pub const CliArgs = struct {
    cmd: Command = .help,
    target_path: ?[]const u8 = null,
    out_path: ?[]const u8 = null,
    spec_path: ?[]const u8 = null,
    title: []const u8 = "Vodka WinAPI Export Reference",
    module_filter: ?[]const u8 = null,
    strict: bool = false,
    errors_only: bool = false,
    deduplicate: bool = false,
    emit_def: bool = false,
    target_abi: types.TargetAbi = .x86_64_win64,
};

pub fn parseCliArgs(args: []const []const u8) !CliArgs {
    var cfg = CliArgs{};
    if (args.len == 0) return cfg;

    const first = args[0];
    if (std.mem.eql(u8, first, "--help") or std.mem.eql(u8, first, "-h")) {
        cfg.cmd = .help;
        return cfg;
    } else if (std.mem.eql(u8, first, "--version") or std.mem.eql(u8, first, "-v")) {
        cfg.cmd = .version;
        return cfg;
    } else if (std.mem.eql(u8, first, "--selftest")) {
        cfg.cmd = .selftest;
        return cfg;
    } else if (std.mem.eql(u8, first, "check")) {
        cfg.cmd = .check;
    } else if (std.mem.eql(u8, first, "extract")) {
        cfg.cmd = .extract;
    } else if (std.mem.eql(u8, first, "gen-tests")) {
        cfg.cmd = .gen_tests;
    } else if (std.mem.eql(u8, first, "filter")) {
        cfg.cmd = .filter;
    } else {
        return error.UnknownCommand;
    }

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "--strict")) {
            cfg.strict = true;
        } else if (std.mem.eql(u8, a, "--errors-only")) {
            cfg.errors_only = true;
        } else if (std.mem.eql(u8, a, "--dedup")) {
            cfg.deduplicate = true;
        } else if (std.mem.eql(u8, a, "--def")) {
            cfg.emit_def = true;
        } else if (std.mem.eql(u8, a, "-o") or std.mem.eql(u8, a, "--output")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.out_path = args[i];
        } else if (std.mem.eql(u8, a, "--spec")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.spec_path = args[i];
        } else if (std.mem.eql(u8, a, "--title")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.title = args[i];
        } else if (std.mem.eql(u8, a, "--module")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.module_filter = args[i];
        } else if (std.mem.eql(u8, a, "--abi")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.target_abi = types.TargetAbi.fromString(args[i]) orelse return error.InvalidAbi;
        } else if (std.mem.eql(u8, a, "-")) {
            cfg.target_path = "-";
        } else if (a.len > 0 and a[0] != '-') {
            cfg.target_path = a;
        } else {
            return error.UnknownOption;
        }
    }

    return cfg;
}

fn printUsage(fd: c_int) void {
    writeFd(fd,
        \\Usage: vodka-winapi <command> [options]
        \\
        \\Pure-Zig Win32/Win64/NT API Static Analyzer, Doc Extractor & Layout Test Generator.
        \\
        \\Commands:
        \\  check <dir|file> [--strict] [--abi x86|x64|arm64] [--spec <file.spec>]
        \\      Scan Zig/C/spec sources for ABI issues, duplicate exports & truncation hazards.
        \\  extract <dir|file> [-o <out.md>] [--title <title>]
        \\      Extract a Markdown API export catalog from parsed sources.
        \\  gen-tests [-o <out.zig>] [--def <dir|file>]
        \\      Generate Win32/Win64 @sizeOf/@offsetOf conformance tests (or .def manifest).
        \\  filter <logfile|-> [--errors-only] [--module <name>] [--dedup]
        \\      Filter compiler/linker/make build output by severity.
        \\
        \\Flags:
        \\  --selftest        Run built-in analyzer & layout verifier self-test
        \\  -v, --version     Show version information
        \\  -h, --help        Show this help message
        \\
    );
}

pub fn runSelfTest(allocator: std.mem.Allocator) !void {
    // 1. Verify all 12 core Win32 structs on 32-bit and 64-bit ABIs
    for (testgen.core_win32_structs) |spec| {
        if (!try testgen.verifyStructSpec(allocator, spec, .x86_win32)) return error.SelfTestFailed;
        if (!try testgen.verifyStructSpec(allocator, spec, .x86_64_win64)) return error.SelfTestFailed;
        if (!try testgen.verifyStructSpec(allocator, spec, .aarch64_win64)) return error.SelfTestFailed;
    }

    // 2. Verify Zig, C, and .spec parsing + cross-checking
    const zig_src =
        \\/// Retrieves the thread last error.
        \\pub export fn GetLastError() callconv(win_cc) DWORD { return 0; }
        \\pub export fn SetLastError(err: DWORD) callconv(win_cc) void {}
    ;
    const spec_src =
        \\1 stdcall GetLastError()
        \\2 stdcall SetLastError(long)
    ;
    var impls = try parser.parseZigExports(allocator, zig_src, "kernel32.zig");
    defer parser.freeExportList(allocator, &impls);
    var specs = try parser.parseSpecExports(allocator, spec_src, "kernel32.spec");
    defer parser.freeExportList(allocator, &specs);

    var report = try checker.checkExports(allocator, impls.items, .{ .strict = true });
    defer report.deinit(allocator);
    try checker.crossCheckSpec(allocator, specs.items, impls.items, &report);
    if (report.errorCount() != 0 or report.warningCount() != 0) return error.SelfTestFailed;

    // 3. Verify Markdown doc extraction and layout test generation
    const docs = try checker.extractApiDocs(allocator, impls.items, "SelfTest");
    defer allocator.free(docs);
    if (std.mem.indexOf(u8, docs, "GetLastError") == null) return error.SelfTestFailed;

    const gen = try testgen.generateLayoutTests(allocator, &testgen.core_win32_structs);
    defer allocator.free(gen);
    if (std.mem.indexOf(u8, gen, "@sizeOf(WNDCLASSEXW)") == null) return error.SelfTestFailed;
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    var arg_list: std.ArrayList([]const u8) = .empty;
    defer arg_list.deinit(allocator);
    var idx: usize = 1;
    while (idx < raw_args.len) : (idx += 1) {
        try arg_list.append(allocator, std.mem.span(raw_args[idx]));
    }

    const cfg = parseCliArgs(arg_list.items) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-winapi: argument error: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        printUsage(2);
        return 1;
    };

    switch (cfg.cmd) {
        .help => {
            printUsage(1);
            return 0;
        },
        .version => {
            writeFd(1, "vodka-winapi 0.1.0 (Vodka pure-Zig WinAPI static analyzer)\n");
            return 0;
        },
        .selftest => {
            runSelfTest(allocator) catch {
                writeFd(2, "VODKA_WINAPI_SELFTEST_FAILED\n");
                return 1;
            };
            writeFd(1, "VODKA_WINAPI_SELFTEST_OK\n");
            return 0;
        },
        .check => {
            const path = cfg.target_path orelse {
                writeFd(2, "vodka-winapi check: missing <dir|file>\n");
                return 1;
            };
            var impls: std.ArrayList(parser.ExportDecl) = .empty;
            defer parser.freeExportList(allocator, &impls);
            var specs: std.ArrayList(parser.ExportDecl) = .empty;
            defer parser.freeExportList(allocator, &specs);

            const files_scanned = try scanPathExports(allocator, path, &impls, &specs);
            if (cfg.spec_path) |sp| {
                const sp_src = readFileAlloc(allocator, sp) catch {
                    writeFd(2, "vodka-winapi check: failed to read spec file\n");
                    return 1;
                };
                defer allocator.free(sp_src);
                var extra = try parser.parseSpecExports(allocator, sp_src, sp);
                defer extra.deinit(allocator);
                for (extra.items) |item| try specs.append(allocator, item);
            }

            var report = try checker.checkExports(allocator, impls.items, .{
                .strict = cfg.strict,
                .target_abi = cfg.target_abi,
            });
            defer report.deinit(allocator);
            report.files_scanned = files_scanned;

            if (specs.items.len > 0) {
                try checker.crossCheckSpec(allocator, specs.items, impls.items, &report);
            }

            for (report.diagnostics.items) |d| {
                const line = try d.formatLine(allocator);
                defer allocator.free(line);
                writeFd(1, line);
            }

            const summary = try std.fmt.allocPrint(
                allocator,
                "vodka-winapi: checked {d} exports across {d} files ({d} errors, {d} warnings, {d} info)\n",
                .{ report.exports_checked, report.files_scanned, report.errorCount(), report.warningCount(), report.infoCount() },
            );
            defer allocator.free(summary);
            writeFd(1, summary);

            if (report.errorCount() > 0 or (cfg.strict and report.warningCount() > 0)) return 1;
            return 0;
        },
        .extract => {
            const path = cfg.target_path orelse {
                writeFd(2, "vodka-winapi extract: missing <dir|file>\n");
                return 1;
            };
            var impls: std.ArrayList(parser.ExportDecl) = .empty;
            defer parser.freeExportList(allocator, &impls);
            var specs: std.ArrayList(parser.ExportDecl) = .empty;
            defer parser.freeExportList(allocator, &specs);

            _ = try scanPathExports(allocator, path, &impls, &specs);
            const all_items = if (impls.items.len > 0) impls.items else specs.items;
            const md = try checker.extractApiDocs(allocator, all_items, cfg.title);
            defer allocator.free(md);

            if (cfg.out_path) |out_p| {
                try writeFile(allocator, out_p, md);
            } else {
                writeFd(1, md);
            }
            return 0;
        },
        .gen_tests => {
            const output = if (cfg.emit_def) blk: {
                const path = cfg.target_path orelse {
                    writeFd(2, "vodka-winapi gen-tests --def: missing <dir|file>\n");
                    return 1;
                };
                var impls: std.ArrayList(parser.ExportDecl) = .empty;
                defer parser.freeExportList(allocator, &impls);
                var specs: std.ArrayList(parser.ExportDecl) = .empty;
                defer parser.freeExportList(allocator, &specs);
                _ = try scanPathExports(allocator, path, &impls, &specs);
                const base = if (std.mem.lastIndexOfScalar(u8, path, '/')) |s| path[s + 1 ..] else path;
                break :blk try testgen.generateExportManifest(allocator, base, impls.items, .def);
            } else try testgen.generateLayoutTests(allocator, &testgen.core_win32_structs);
            defer allocator.free(output);

            if (cfg.out_path) |out_p| {
                try writeFile(allocator, out_p, output);
            } else {
                writeFd(1, output);
            }
            return 0;
        },
        .filter => {
            const src_path = cfg.target_path orelse "-";
            const log_data = if (std.mem.eql(u8, src_path, "-"))
                try readFdAlloc(allocator, 0)
            else
                readFileAlloc(allocator, src_path) catch {
                    writeFd(2, "vodka-winapi filter: failed to open log file\n");
                    return 1;
                };
            defer allocator.free(log_data);

            var filtered = try checker.filterBuildOutput(allocator, log_data, .{
                .errors_only = cfg.errors_only,
                .module_filter = cfg.module_filter,
                .deduplicate = cfg.deduplicate,
            });
            defer filtered.deinit(allocator);

            writeFd(1, filtered.output);
            return if (filtered.errors > 0) 1 else 0;
        },
    }
}

// ---------------------------------------------------------------------------
// Integration tests & submodule test aggregation
// ---------------------------------------------------------------------------

test "import vodka-winapi submodules" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(types);
    std.testing.refAllDecls(parser);
    std.testing.refAllDecls(checker);
    std.testing.refAllDecls(testgen);
}

test "parseCliArgs parses all vodka-winapi subcommands" {
    const c1 = try parseCliArgs(&.{ "check", "vodka/src/dlls", "--strict", "--abi", "x64" });
    try std.testing.expectEqual(Command.check, c1.cmd);
    try std.testing.expect(c1.strict);
    try std.testing.expectEqual(types.TargetAbi.x86_64_win64, c1.target_abi);
    try std.testing.expectEqualStrings("vodka/src/dlls", c1.target_path.?);

    const c2 = try parseCliArgs(&.{ "extract", "vodka/src/dlls", "-o", "api.md" });
    try std.testing.expectEqual(Command.extract, c2.cmd);
    try std.testing.expectEqualStrings("api.md", c2.out_path.?);

    const c3 = try parseCliArgs(&.{ "gen-tests", "-o", "layout_test.zig" });
    try std.testing.expectEqual(Command.gen_tests, c3.cmd);

    const c4 = try parseCliArgs(&.{ "filter", "-", "--errors-only", "--dedup" });
    try std.testing.expectEqual(Command.filter, c4.cmd);
    try std.testing.expect(c4.errors_only);
    try std.testing.expect(c4.deduplicate);

    const c5 = try parseCliArgs(&.{"--selftest"});
    try std.testing.expectEqual(Command.selftest, c5.cmd);
}

test "runSelfTest passes with zero leaks" {
    try runSelfTest(std.testing.allocator);
}
