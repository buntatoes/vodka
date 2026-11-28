// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Project Converter (vodka-maker) — CLI entry point and integration tests.

const std = @import("std");

pub const scanner = @import("scanner.zig");
pub const generator = @import("generator.zig");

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

fn stemWithoutExt(path: []const u8) []const u8 {
    const base = if (std.mem.lastIndexOfScalar(u8, path, '/')) |idx| path[idx + 1 ..] else path;
    if (std.mem.lastIndexOfScalar(u8, base, '.')) |dot| {
        if (dot > 0) return base[0..dot];
    }
    return base;
}

fn joinPathAlloc(allocator: std.mem.Allocator, dir: ?[]const u8, file: []const u8) ![]u8 {
    if (dir) |d| {
        if (d.len > 0) {
            const trimmed = std.mem.trimEnd(u8, d, "/");
            return try std.fmt.allocPrint(allocator, "{s}/{s}", .{ trimmed, file });
        }
    }
    return try allocator.dupe(u8, file);
}

pub const CliConfig = struct {
    input_path: ?[]const u8 = null,
    out_dir: ?[]const u8 = null,
    lower_uppercase: bool = false,
    no_backup: bool = false,
    no_msvcrt: bool = false,
    target_override: ?scanner.TargetType = null,
    emit_zig: bool = false,
    extra_libs: std.ArrayList([]const u8) = .empty,
    extra_include_dirs: std.ArrayList([]const u8) = .empty,
    extra_lib_dirs: std.ArrayList([]const u8) = .empty,
    extra_defines: std.ArrayList([]const u8) = .empty,
    show_help: bool = false,
    show_version: bool = false,

    pub fn deinit(self: *CliConfig, allocator: std.mem.Allocator) void {
        self.extra_libs.deinit(allocator);
        self.extra_include_dirs.deinit(allocator);
        self.extra_lib_dirs.deinit(allocator);
        self.extra_defines.deinit(allocator);
    }
};

pub fn parseCliArgs(allocator: std.mem.Allocator, args: []const []const u8) !CliConfig {
    var cfg = CliConfig{};
    errdefer cfg.deinit(allocator);

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
            cfg.show_help = true;
            return cfg;
        } else if (std.mem.eql(u8, arg, "--version") or std.mem.eql(u8, arg, "-v")) {
            cfg.show_version = true;
            return cfg;
        } else if (std.mem.eql(u8, arg, "--lower-uppercase")) {
            cfg.lower_uppercase = true;
        } else if (std.mem.eql(u8, arg, "--nobackup")) {
            cfg.no_backup = true;
        } else if (std.mem.eql(u8, arg, "--nomsvcrt")) {
            cfg.no_msvcrt = true;
        } else if (std.mem.eql(u8, arg, "--dll")) {
            cfg.target_override = .dll;
        } else if (std.mem.eql(u8, arg, "--guiexe")) {
            cfg.target_override = .gui_exe;
        } else if (std.mem.eql(u8, arg, "--cuiexe")) {
            cfg.target_override = .cui_exe;
        } else if (std.mem.eql(u8, arg, "--emit-zig")) {
            cfg.emit_zig = true;
        } else if (std.mem.eql(u8, arg, "-i")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            try cfg.extra_libs.append(allocator, args[i]);
        } else if (std.mem.startsWith(u8, arg, "-i") and arg.len > 2) {
            try cfg.extra_libs.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-I")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            try cfg.extra_include_dirs.append(allocator, args[i]);
        } else if (std.mem.startsWith(u8, arg, "-I") and arg.len > 2) {
            try cfg.extra_include_dirs.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-L")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            try cfg.extra_lib_dirs.append(allocator, args[i]);
        } else if (std.mem.startsWith(u8, arg, "-L") and arg.len > 2) {
            try cfg.extra_lib_dirs.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-D")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            try cfg.extra_defines.append(allocator, args[i]);
        } else if (std.mem.startsWith(u8, arg, "-D") and arg.len > 2) {
            try cfg.extra_defines.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-o")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.out_dir = args[i];
        } else if (arg.len > 0 and arg[0] != '-') {
            cfg.input_path = arg;
        } else {
            return error.UnknownOption;
        }
    }
    return cfg;
}

fn applyCliOverrides(allocator: std.mem.Allocator, cfg: *const CliConfig, spec: *scanner.ProjectSpec) !void {
    if (cfg.target_override) |t| spec.target_type = t;
    if (cfg.no_msvcrt) spec.use_msvcrt = false;
    for (cfg.extra_libs.items) |lib| {
        try scanner.ProjectSpec.addUnique(allocator, &spec.libraries, lib);
    }
    for (cfg.extra_include_dirs.items) |inc| {
        try scanner.ProjectSpec.addUnique(allocator, &spec.include_dirs, inc);
    }
    for (cfg.extra_lib_dirs.items) |ld| {
        try scanner.ProjectSpec.addUnique(allocator, &spec.lib_dirs, ld);
    }
    for (cfg.extra_defines.items) |def| {
        try scanner.ProjectSpec.addUnique(allocator, &spec.defines, def);
    }
    if (cfg.lower_uppercase) {
        const lists = [_]*std.ArrayList([]const u8){
            &spec.c_sources,
            &spec.cxx_sources,
            &spec.headers,
            &spec.rc_sources,
            &spec.idl_sources,
        };
        for (lists) |list| {
            for (list.items) |*item| {
                const lowered = try scanner.lowercaseIfAllUpper(allocator, item.*);
                allocator.free(item.*);
                item.* = lowered;
            }
        }
    }
}

fn printHelp(fd: c_int) void {
    writeFd(fd,
        \\Usage: vodka-maker [OPTIONS] <project.vcxproj|project.vcproj|project.dsp|solution.sln>
        \\Vodka Windows Project Converter (MSVC -> GNU Makefile / Zig build.zig).
        \\
        \\Options:
        \\  --lower-uppercase   Lowercase all-uppercase source and header filenames
        \\  --nobackup          Do not create backup copies when updating files
        \\  --nomsvcrt          Do not link against msvcrt runtime
        \\  --dll               Build target as a dynamic-link library (.dll)
        \\  --guiexe            Build target as a Windows GUI executable
        \\  --cuiexe            Build target as a Console executable
        \\  --emit-zig          Also generate a native Zig build.zig file
        \\  -i <lib>            Add import library (repeatable)
        \\  -I <dir>            Add include search directory (repeatable)
        \\  -L <dir>            Add library search directory (repeatable)
        \\  -D <def>            Add preprocessor definition (repeatable)
        \\  -o <dir>            Output directory for generated build files
        \\  -h, --help          Display this help message
        \\  -v, --version       Display version information
        \\
    );
}

pub fn convertProjectContent(
    allocator: std.mem.Allocator,
    path_hint: []const u8,
    content: []const u8,
    cfg: *const CliConfig,
) !struct { makefile: []u8, build_zig: ?[]u8 } {
    const fallback_name = stemWithoutExt(path_hint);
    var spec = if (scanner.endsWithIgnoreCase(path_hint, ".vcxproj"))
        try scanner.parseVcxproj(allocator, content, fallback_name)
    else if (scanner.endsWithIgnoreCase(path_hint, ".vcproj"))
        try scanner.parseVcproj(allocator, content, fallback_name)
    else if (scanner.endsWithIgnoreCase(path_hint, ".dsp"))
        try scanner.parseDsp(allocator, content, fallback_name)
    else
        return error.UnsupportedProjectFormat;
    defer spec.deinit(allocator);

    try applyCliOverrides(allocator, cfg, &spec);

    const mk = try generator.emitMakefile(allocator, &spec);
    errdefer allocator.free(mk);
    const bz: ?[]u8 = if (cfg.emit_zig) try generator.emitBuildZig(allocator, &spec) else null;

    return .{ .makefile = mk, .build_zig = bz };
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    var arg_slices: std.ArrayList([]const u8) = .empty;
    defer arg_slices.deinit(allocator);
    for (raw_args[1..]) |a| {
        try arg_slices.append(allocator, std.mem.span(a));
    }

    var cfg = parseCliArgs(allocator, arg_slices.items) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-maker: argument error: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 2;
    };
    defer cfg.deinit(allocator);

    if (cfg.show_help) {
        printHelp(1);
        return 0;
    }
    if (cfg.show_version) {
        writeFd(1, "vodka-maker 1.0.0 (Vodka Windows project converter)\n");
        return 0;
    }

    const input_path = cfg.input_path orelse {
        writeFd(2, "vodka-maker: missing input project file (use --help for usage)\n");
        return 1;
    };

    const content = readFileAlloc(allocator, input_path) catch {
        writeFd(2, "vodka-maker: failed to read input project file\n");
        return 1;
    };
    defer allocator.free(content);

    if (scanner.endsWithIgnoreCase(input_path, ".sln")) {
        var sln = try scanner.parseSln(allocator, content, stemWithoutExt(input_path));
        defer sln.deinit(allocator);

        var top_mk: std.ArrayList(u8) = .empty;
        defer top_mk.deinit(allocator);
        try top_mk.appendSlice(allocator, "# Autogenerated by vodka-maker -- Solution Makefile\n\nSUBDIRS =");
        for (sln.projects.items) |p| {
            const sub = if (std.mem.lastIndexOfScalar(u8, p.path, '/')) |sep| p.path[0..sep] else ".";
            const s = try std.fmt.allocPrint(allocator, " {s}", .{sub});
            defer allocator.free(s);
            try top_mk.appendSlice(allocator, s);
        }
        try top_mk.appendSlice(allocator,
            "\n\n.PHONY: all clean $(SUBDIRS)\n\nall: $(SUBDIRS)\n\n" ++
                "$(SUBDIRS):\n\t$(MAKE) -C $@\n\n" ++
                "clean:\n\tfor d in $(SUBDIRS); do $(MAKE) -C $$d clean; done\n",
        );

        const mk_path = try joinPathAlloc(allocator, cfg.out_dir, "Makefile");
        defer allocator.free(mk_path);
        writeFile(allocator, mk_path, top_mk.items) catch {
            writeFd(2, "vodka-maker: failed to write solution Makefile\n");
            return 1;
        };
        return 0;
    }

    const out = convertProjectContent(allocator, input_path, content, &cfg) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-maker: conversion failed: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 1;
    };
    defer allocator.free(out.makefile);
    defer if (out.build_zig) |bz| allocator.free(bz);

    const mk_path = try joinPathAlloc(allocator, cfg.out_dir, "Makefile");
    defer allocator.free(mk_path);
    writeFile(allocator, mk_path, out.makefile) catch {
        writeFd(2, "vodka-maker: failed to write Makefile\n");
        return 1;
    };

    if (out.build_zig) |bz| {
        const bz_path = try joinPathAlloc(allocator, cfg.out_dir, "build.zig");
        defer allocator.free(bz_path);
        writeFile(allocator, bz_path, bz) catch {
            writeFd(2, "vodka-maker: failed to write build.zig\n");
            return 1;
        };
    }

    return 0;
}

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(scanner);
    std.testing.refAllDecls(generator);
}

test "vodka-maker CLI parsing and end-to-end conversion (.vcxproj -> Makefile + build.zig)" {
    const allocator = std.testing.allocator;
    const argv = [_][]const u8{
        "--lower-uppercase",
        "--nobackup",
        "--nomsvcrt",
        "--dll",
        "--emit-zig",
        "-i", "ole32",
        "-I", "sdk/inc",
        "-L", "sdk/lib",
        "-D", "VODKA_BUILD=1",
        "-o", "out",
        "plugin.vcxproj",
    };
    var cfg = try parseCliArgs(allocator, &argv);
    defer cfg.deinit(allocator);

    try std.testing.expect(cfg.lower_uppercase);
    try std.testing.expect(cfg.no_backup);
    try std.testing.expect(cfg.no_msvcrt);
    try std.testing.expectEqual(@as(?scanner.TargetType, .dll), cfg.target_override);
    try std.testing.expect(cfg.emit_zig);
    try std.testing.expectEqualStrings("ole32", cfg.extra_libs.items[0]);
    try std.testing.expectEqualStrings("sdk/inc", cfg.extra_include_dirs.items[0]);
    try std.testing.expectEqualStrings("sdk/lib", cfg.extra_lib_dirs.items[0]);
    try std.testing.expectEqualStrings("VODKA_BUILD=1", cfg.extra_defines.items[0]);
    try std.testing.expectEqualStrings("out", cfg.out_dir.?);
    try std.testing.expectEqualStrings("plugin.vcxproj", cfg.input_path.?);

    const vcxproj =
        \\<Project>
        \\  <PropertyGroup><ProjectName>AudioPlugin</ProjectName></PropertyGroup>
        \\  <ItemGroup>
        \\    <ClCompile Include="MAIN.C" />
        \\    <ResourceCompile Include="PLUGIN.RC" />
        \\  </ItemGroup>
        \\</Project>
    ;
    const out = try convertProjectContent(allocator, "plugin.vcxproj", vcxproj, &cfg);
    defer allocator.free(out.makefile);
    defer allocator.free(out.build_zig.?);

    try std.testing.expect(std.mem.indexOf(u8, out.makefile, "TARGET  = AudioPlugin.dll") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.makefile, "main.c") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.makefile, "plugin.rc") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.makefile, "-mno-msvcrt") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.makefile, "-lole32") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.makefile, "-DVODKA_BUILD=1") != null);

    try std.testing.expect(std.mem.indexOf(u8, out.build_zig.?, ".linkage = .dynamic") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.build_zig.?, "\"main.c\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.build_zig.?, "\"vodka-rc\"") != null);
}
