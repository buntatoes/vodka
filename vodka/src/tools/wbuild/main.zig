// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Build Tool (vodka-build) — CLI entry point and integration tests.

const std = @import("std");

pub const spec_parser = @import("spec_parser.zig");
pub const def_gen = @import("def_gen.zig");
pub const implib = @import("implib.zig");
pub const relay = @import("relay.zig");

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
    var chunk: [4096]u8 = undefined;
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

pub const Action = enum {
    none,
    def,
    version_script,
    implib,
    dll,
    exe,
};

pub const CliConfig = struct {
    action: Action = .none,
    target: spec_parser.TargetArch = .x86_64,
    spec_path: ?[]const u8 = null,
    module_name: ?[]const u8 = null,
    out_path: ?[]const u8 = null,
    show_help: bool = false,
};

pub fn parseCliArgs(args: []const []const u8) !CliConfig {
    var cfg = CliConfig{};
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            cfg.show_help = true;
            return cfg;
        } else if (std.mem.eql(u8, arg, "--def")) {
            cfg.action = .def;
        } else if (std.mem.eql(u8, arg, "--version-script")) {
            cfg.action = .version_script;
        } else if (std.mem.eql(u8, arg, "--implib")) {
            cfg.action = .implib;
        } else if (std.mem.eql(u8, arg, "--dll")) {
            cfg.action = .dll;
        } else if (std.mem.eql(u8, arg, "--exe")) {
            cfg.action = .exe;
        } else if (std.mem.eql(u8, arg, "--target")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.target = spec_parser.TargetArch.fromString(args[i]) orelse return error.UnsupportedTarget;
        } else if (std.mem.startsWith(u8, arg, "--target=")) {
            cfg.target = spec_parser.TargetArch.fromString(arg[9..]) orelse return error.UnsupportedTarget;
        } else if (std.mem.eql(u8, arg, "-m32")) {
            cfg.target = .i386;
        } else if (std.mem.eql(u8, arg, "-m64")) {
            cfg.target = .x86_64;
        } else if (std.mem.eql(u8, arg, "-o")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.out_path = args[i];
        } else if (std.mem.eql(u8, arg, "-E")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.spec_path = args[i];
        } else if (std.mem.eql(u8, arg, "-F")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.module_name = args[i];
        } else if (arg.len > 0 and arg[0] != '-') {
            cfg.spec_path = arg;
        } else {
            return error.UnknownOption;
        }
    }
    return cfg;
}

fn inferModuleNameAlloc(allocator: std.mem.Allocator, spec_path: []const u8, is_exe: bool) ![]u8 {
    const base = if (std.mem.lastIndexOfScalar(u8, spec_path, '/')) |idx| spec_path[idx + 1 ..] else spec_path;
    const stem = if (std.mem.endsWith(u8, base, ".spec")) base[0 .. base.len - 5] else base;
    if (std.mem.endsWith(u8, stem, ".dll") or std.mem.endsWith(u8, stem, ".exe")) {
        return try allocator.dupe(u8, stem);
    }
    return try std.fmt.allocPrint(allocator, "{s}.{s}", .{ stem, if (is_exe) "exe" else "dll" });
}

fn printHelp() void {
    writeFd(1,
        \\Usage: vodka-build [MODE] [OPTIONS] <input.spec>
        \\Vodka PE/COFF .spec builder (.def, import library, relay/stub/syscall generator).
        \\
        \\Modes:
        \\  --def             Generate a Windows .def module definition file
        \\  --version-script  Generate a GNU/LLD ELF linker version script
        \\  --implib          Generate a COFF/AR static import library (.a / .lib)
        \\  --dll             Generate DLL relay thunks, stubs, and syscall dispatch table
        \\  --exe             Generate EXE relay thunks, stubs, and entry scaffolding
        \\
        \\Options:
        \\  --target <arch>   Target architecture: x86_64, i386, aarch64 (default: x86_64)
        \\  -E <spec>         Input .spec file path
        \\  -F <name>         Override output DLL/EXE module name
        \\  -o <file>         Output file path (stdout if omitted)
        \\  -h, --help        Display this help message and exit
        \\
    );
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    var arg_slices: std.ArrayList([]const u8) = .empty;
    defer arg_slices.deinit(allocator);
    for (raw_args[1..]) |a| {
        try arg_slices.append(allocator, std.mem.span(a));
    }

    const cfg = parseCliArgs(arg_slices.items) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-build: argument error: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 2;
    };

    if (cfg.show_help) {
        printHelp();
        return 0;
    }

    if (cfg.action == .none) {
        writeFd(2, "vodka-build: specify one of --def, --version-script, --implib, --dll, or --exe\n");
        return 1;
    }

    const spec_path = cfg.spec_path orelse {
        writeFd(2, "vodka-build: missing input .spec file (use --help for usage)\n");
        return 1;
    };

    const spec_src = readFileAlloc(allocator, spec_path) catch {
        writeFd(2, "vodka-build: failed to read .spec file\n");
        return 1;
    };
    defer allocator.free(spec_src);

    var spec = spec_parser.parseSpec(allocator, spec_src) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-build: spec parse error: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 1;
    };
    defer spec.deinit(allocator);

    const mod_name = if (cfg.module_name) |m|
        try allocator.dupe(u8, m)
    else
        try inferModuleNameAlloc(allocator, spec_path, cfg.action == .exe);
    defer allocator.free(mod_name);

    const output: []u8 = switch (cfg.action) {
        .def => try def_gen.emitDefAlloc(allocator, &spec, mod_name, cfg.target, .{}),
        .version_script => try def_gen.emitVersionScriptAlloc(allocator, &spec, mod_name, cfg.target),
        .implib => try implib.emitImportLibAlloc(allocator, &spec, mod_name, cfg.target),
        .dll => try relay.emitRelayAlloc(allocator, &spec, mod_name, cfg.target, .dll),
        .exe => try relay.emitRelayAlloc(allocator, &spec, mod_name, cfg.target, .exe),
        .none => unreachable,
    };
    defer allocator.free(output);

    if (cfg.out_path) |op| {
        writeFile(allocator, op, output) catch {
            writeFd(2, "vodka-build: failed to write output file\n");
            return 1;
        };
    } else {
        writeFd(1, output);
    }

    return 0;
}

test {
    std.testing.refAllDecls(@This());
}

test "vodka-build CLI parsing and module name inference" {
    const argv = [_][]const u8{ "--implib", "--target", "aarch64", "-F", "user32.dll", "-o", "libuser32.a", "user32.spec" };
    const cfg = try parseCliArgs(&argv);
    try std.testing.expectEqual(Action.implib, cfg.action);
    try std.testing.expectEqual(spec_parser.TargetArch.aarch64, cfg.target);
    try std.testing.expectEqualStrings("user32.dll", cfg.module_name.?);
    try std.testing.expectEqualStrings("libuser32.a", cfg.out_path.?);
    try std.testing.expectEqualStrings("user32.spec", cfg.spec_path.?);

    const inferred_dll = try inferModuleNameAlloc(std.testing.allocator, "dlls/kernel32/kernel32.spec", false);
    defer std.testing.allocator.free(inferred_dll);
    try std.testing.expectEqualStrings("kernel32.dll", inferred_dll);

    const inferred_exe = try inferModuleNameAlloc(std.testing.allocator, "programs/cmd.spec", true);
    defer std.testing.allocator.free(inferred_exe);
    try std.testing.expectEqualStrings("cmd.exe", inferred_exe);
}
