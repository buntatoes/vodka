// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-gcc: CLI option parser and input classifier for the native Zig
// Windows/PE cross-compiler & linker driver (replaces legacy compiler wrapper).

const std = @import("std");

pub const Language = enum {
    c,
    cxx,
    assembler,
    resource,
    spec,
    def,
    object,
    archive,
    shared_lib,
    unknown,
};

pub const Subsystem = enum {
    console,
    windows,
    native,
    dll,
};

pub const Arch = enum {
    x86_64,
    x86,
    aarch64,
    arm,

    pub fn toZigTriple(self: Arch, pe_target: bool) []const u8 {
        if (pe_target) {
            return switch (self) {
                .x86_64 => "x86_64-windows-gnu",
                .x86 => "x86-windows-gnu",
                .aarch64 => "aarch64-windows-gnu",
                .arm => "thumb-windows-gnu",
            };
        }
        return switch (self) {
            .x86_64 => "x86_64-linux-gnu",
            .x86 => "x86-linux-gnu",
            .aarch64 => "aarch64-linux-gnu",
            .arm => "arm-linux-gnueabihf",
        };
    }

    pub fn fromFlag(s: []const u8) ?Arch {
        if (std.mem.eql(u8, s, "x86_64") or std.mem.eql(u8, s, "amd64") or std.mem.eql(u8, s, "64")) return .x86_64;
        if (std.mem.eql(u8, s, "i386") or std.mem.eql(u8, s, "i686") or std.mem.eql(u8, s, "x86") or std.mem.eql(u8, s, "32")) return .x86;
        if (std.mem.eql(u8, s, "aarch64") or std.mem.eql(u8, s, "arm64")) return .aarch64;
        if (std.mem.eql(u8, s, "arm") or std.mem.eql(u8, s, "armv7")) return .arm;
        return null;
    }
};

pub const InputFile = struct {
    path: []const u8,
    lang: Language,
};

pub const DriverOptions = struct {
    cpp_mode: bool = false,
    compile_only: bool = false,
    preprocess_only: bool = false,
    assemble_only: bool = false,
    shared: bool = false,
    unicode: bool = false,
    pe_target: bool = true,
    verbose: bool = false,
    dry_run: bool = false,
    show_help: bool = false,
    show_version: bool = false,
    nostdlib: bool = false,
    nostdinc: bool = false,
    nodefaultlibs: bool = false,
    debug_info: bool = false,
    arch: Arch = .x86_64,
    subsystem: Subsystem = .console,
    output: ?[]const u8 = null,
    entry_point: ?[]const u8 = null,
    image_base: ?[]const u8 = null,
    sysroot: ?[]const u8 = null,
    vodka_dir: ?[]const u8 = null,
    compiler_override: ?[]const u8 = null,
    opt_level: ?[]const u8 = null,
    std_version: ?[]const u8 = null,

    inputs: std.ArrayList(InputFile) = .empty,
    include_dirs: std.ArrayList([]const u8) = .empty,
    defines: std.ArrayList([]const u8) = .empty,
    undefines: std.ArrayList([]const u8) = .empty,
    lib_dirs: std.ArrayList([]const u8) = .empty,
    libs: std.ArrayList([]const u8) = .empty,
    delay_libs: std.ArrayList([]const u8) = .empty,
    linker_flags: std.ArrayList([]const u8) = .empty,
    builder_flags: std.ArrayList([]const u8) = .empty,
    rc_flags: std.ArrayList([]const u8) = .empty,
    extra_cc_flags: std.ArrayList([]const u8) = .empty,

    pub fn deinit(self: *DriverOptions, allocator: std.mem.Allocator) void {
        self.inputs.deinit(allocator);
        self.include_dirs.deinit(allocator);
        self.defines.deinit(allocator);
        self.undefines.deinit(allocator);
        self.lib_dirs.deinit(allocator);
        self.libs.deinit(allocator);
        self.delay_libs.deinit(allocator);
        self.linker_flags.deinit(allocator);
        self.builder_flags.deinit(allocator);
        self.rc_flags.deinit(allocator);
        self.extra_cc_flags.deinit(allocator);
    }
};

pub fn classifyPath(path: []const u8) Language {
    if (endsWithIgnoreCase(path, ".c")) return .c;
    if (endsWithIgnoreCase(path, ".cc") or
        endsWithIgnoreCase(path, ".cpp") or
        endsWithIgnoreCase(path, ".cxx") or
        endsWithIgnoreCase(path, ".c++")) return .cxx;
    if (endsWithIgnoreCase(path, ".s") or endsWithIgnoreCase(path, ".asm")) return .assembler;
    if (endsWithIgnoreCase(path, ".rc")) return .resource;
    if (endsWithIgnoreCase(path, ".spec")) return .spec;
    if (endsWithIgnoreCase(path, ".def")) return .def;
    if (endsWithIgnoreCase(path, ".o") or endsWithIgnoreCase(path, ".obj") or endsWithIgnoreCase(path, ".res")) return .object;
    if (endsWithIgnoreCase(path, ".a") or endsWithIgnoreCase(path, ".lib")) return .archive;
    if (endsWithIgnoreCase(path, ".so") or endsWithIgnoreCase(path, ".dll")) return .shared_lib;
    return .unknown;
}

pub fn endsWithIgnoreCase(haystack: []const u8, suffix: []const u8) bool {
    if (haystack.len < suffix.len) return false;
    const tail = haystack[haystack.len - suffix.len ..];
    for (tail, suffix) |a, b| {
        if (std.ascii.toLower(a) != std.ascii.toLower(b)) return false;
    }
    return true;
}

pub fn parseArgs(allocator: std.mem.Allocator, argv0: []const u8, args: []const []const u8) !DriverOptions {
    var opts = DriverOptions{};
    errdefer opts.deinit(allocator);

    if (endsWithIgnoreCase(argv0, "g++") or endsWithIgnoreCase(argv0, "c++") or endsWithIgnoreCase(argv0, "cpp")) {
        opts.cpp_mode = true;
    }

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (arg.len == 0) continue;

        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            opts.show_help = true;
        } else if (std.mem.eql(u8, arg, "--version")) {
            opts.show_version = true;
        } else if (std.mem.eql(u8, arg, "-v") or std.mem.eql(u8, arg, "--verbose")) {
            opts.verbose = true;
        } else if (std.mem.eql(u8, arg, "-###") or std.mem.eql(u8, arg, "--dry-run")) {
            opts.dry_run = true;
        } else if (std.mem.eql(u8, arg, "-c")) {
            opts.compile_only = true;
        } else if (std.mem.eql(u8, arg, "-E")) {
            opts.preprocess_only = true;
        } else if (std.mem.eql(u8, arg, "-S")) {
            opts.assemble_only = true;
        } else if (std.mem.eql(u8, arg, "-shared") or std.mem.eql(u8, arg, "-mdll")) {
            opts.shared = true;
            opts.subsystem = .dll;
        } else if (std.mem.eql(u8, arg, "-mwindows")) {
            opts.subsystem = .windows;
        } else if (std.mem.eql(u8, arg, "-mconsole")) {
            opts.subsystem = .console;
        } else if (std.mem.eql(u8, arg, "-mnative")) {
            opts.subsystem = .native;
        } else if (std.mem.eql(u8, arg, "-municode")) {
            opts.unicode = true;
        } else if (std.mem.eql(u8, arg, "-m32")) {
            opts.arch = .x86;
        } else if (std.mem.eql(u8, arg, "-m64")) {
            opts.arch = .x86_64;
        } else if (std.mem.eql(u8, arg, "-marm")) {
            opts.arch = .arm;
        } else if (std.mem.eql(u8, arg, "-marm64") or std.mem.eql(u8, arg, "-maarch64")) {
            opts.arch = .aarch64;
        } else if (std.mem.eql(u8, arg, "--unix") or std.mem.eql(u8, arg, "-munix")) {
            opts.pe_target = false;
        } else if (std.mem.eql(u8, arg, "--pe") or std.mem.eql(u8, arg, "-mpe")) {
            opts.pe_target = true;
        } else if (std.mem.eql(u8, arg, "-nostdlib")) {
            opts.nostdlib = true;
        } else if (std.mem.eql(u8, arg, "-nostdinc")) {
            opts.nostdinc = true;
        } else if (std.mem.eql(u8, arg, "-nodefaultlibs")) {
            opts.nodefaultlibs = true;
        } else if (std.mem.eql(u8, arg, "-g") or std.mem.startsWith(u8, arg, "-g")) {
            opts.debug_info = true;
            try opts.extra_cc_flags.append(allocator, arg);
        } else if (std.mem.startsWith(u8, arg, "-O")) {
            opts.opt_level = arg;
        } else if (std.mem.startsWith(u8, arg, "-std=")) {
            opts.std_version = arg;
        } else if (std.mem.eql(u8, arg, "-o")) {
            if (i + 1 >= args.len) return error.MissingOutputArgument;
            i += 1;
            opts.output = args[i];
        } else if (std.mem.startsWith(u8, arg, "-o") and arg.len > 2) {
            opts.output = arg[2..];
        } else if (std.mem.eql(u8, arg, "-I")) {
            if (i + 1 >= args.len) return error.MissingIncludeDir;
            i += 1;
            try opts.include_dirs.append(allocator, args[i]);
        } else if (std.mem.startsWith(u8, arg, "-I") and arg.len > 2) {
            try opts.include_dirs.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-D")) {
            if (i + 1 >= args.len) return error.MissingDefine;
            i += 1;
            try opts.defines.append(allocator, args[i]);
        } else if (std.mem.startsWith(u8, arg, "-D") and arg.len > 2) {
            try opts.defines.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-U")) {
            if (i + 1 >= args.len) return error.MissingUndefine;
            i += 1;
            try opts.undefines.append(allocator, args[i]);
        } else if (std.mem.startsWith(u8, arg, "-U") and arg.len > 2) {
            try opts.undefines.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-L")) {
            if (i + 1 >= args.len) return error.MissingLibDir;
            i += 1;
            try opts.lib_dirs.append(allocator, args[i]);
        } else if (std.mem.startsWith(u8, arg, "-L") and arg.len > 2) {
            try opts.lib_dirs.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-l")) {
            if (i + 1 >= args.len) return error.MissingLibName;
            i += 1;
            try opts.libs.append(allocator, args[i]);
        } else if (std.mem.startsWith(u8, arg, "-l") and arg.len > 2) {
            try opts.libs.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-e") or std.mem.eql(u8, arg, "--entry")) {
            if (i + 1 >= args.len) return error.MissingEntryPoint;
            i += 1;
            opts.entry_point = args[i];
        } else if (std.mem.startsWith(u8, arg, "--entry=")) {
            opts.entry_point = arg["--entry=".len..];
        } else if (std.mem.startsWith(u8, arg, "--image-base=")) {
            opts.image_base = arg["--image-base=".len..];
        } else if (std.mem.startsWith(u8, arg, "--sysroot=")) {
            opts.sysroot = arg["--sysroot=".len..];
        } else if (std.mem.startsWith(u8, arg, "--vodka-dir=")) {
            opts.vodka_dir = arg["--vodka-dir=".len..];
        } else if (std.mem.startsWith(u8, arg, "--cc=")) {
            opts.compiler_override = arg["--cc=".len..];
        } else if (std.mem.eql(u8, arg, "-b") or std.mem.eql(u8, arg, "-target") or std.mem.eql(u8, arg, "--target")) {
            if (i + 1 >= args.len) return error.MissingTarget;
            i += 1;
            try parseTargetString(&opts, args[i]);
        } else if (std.mem.startsWith(u8, arg, "--target=")) {
            try parseTargetString(&opts, arg["--target=".len..]);
        } else if (std.mem.startsWith(u8, arg, "-Wl,")) {
            var it = std.mem.splitScalar(u8, arg[4..], ',');
            while (it.next()) |tok| {
                if (tok.len > 0) try opts.linker_flags.append(allocator, tok);
            }
        } else if (std.mem.startsWith(u8, arg, "-Wb,")) {
            var it = std.mem.splitScalar(u8, arg[4..], ',');
            while (it.next()) |tok| {
                if (tok.len > 0) try opts.builder_flags.append(allocator, tok);
            }
        } else if (std.mem.startsWith(u8, arg, "-Wr,")) {
            var it = std.mem.splitScalar(u8, arg[4..], ',');
            while (it.next()) |tok| {
                if (tok.len > 0) try opts.rc_flags.append(allocator, tok);
            }
        } else if (std.mem.startsWith(u8, arg, "-Wb-d") or std.mem.eql(u8, arg, "-d")) {
            if (i + 1 < args.len) {
                i += 1;
                try opts.delay_libs.append(allocator, args[i]);
            }
        } else if (arg[0] == '-') {
            try opts.extra_cc_flags.append(allocator, arg);
        } else {
            try opts.inputs.append(allocator, .{
                .path = arg,
                .lang = classifyPath(arg),
            });
        }
    }

    return opts;
}

fn parseTargetString(opts: *DriverOptions, target_str: []const u8) !void {
    var it = std.mem.splitScalar(u8, target_str, '-');
    if (it.next()) |cpu| {
        if (Arch.fromFlag(cpu)) |a| opts.arch = a;
    }
    if (std.mem.indexOf(u8, target_str, "linux") != null or
        std.mem.indexOf(u8, target_str, "unix") != null)
    {
        opts.pe_target = false;
    } else if (std.mem.indexOf(u8, target_str, "windows") != null or
        std.mem.indexOf(u8, target_str, "mingw") != null)
    {
        opts.pe_target = true;
    }
}

test "parseArgs handles PE DLL flags, arch, defines, and pass-throughs" {
    const alloc = std.testing.allocator;
    const raw = [_][]const u8{
        "-shared",
        "-m32",
        "-municode",
        "-O2",
        "-I",
        "include",
        "-DWIN32_LEAN_AND_MEAN",
        "-Llib",
        "-lkernel32",
        "-Wl,--nxcompat,--dynamicbase",
        "-Wb,--dll",
        "foo.spec",
        "foo.c",
        "foo.rc",
        "-o",
        "foo.dll",
    };
    var opts = try parseArgs(alloc, "vodka-gcc", &raw);
    defer opts.deinit(alloc);

    try std.testing.expect(opts.shared);
    try std.testing.expectEqual(Arch.x86, opts.arch);
    try std.testing.expect(opts.unicode);
    try std.testing.expectEqualStrings("foo.dll", opts.output.?);
    try std.testing.expectEqual(@as(usize, 3), opts.inputs.items.len);
    try std.testing.expectEqual(Language.spec, opts.inputs.items[0].lang);
    try std.testing.expectEqual(Language.c, opts.inputs.items[1].lang);
    try std.testing.expectEqual(Language.resource, opts.inputs.items[2].lang);
    try std.testing.expectEqual(@as(usize, 2), opts.linker_flags.items.len);
    try std.testing.expectEqualStrings("--nxcompat", opts.linker_flags.items[0]);
    try std.testing.expectEqual(@as(usize, 1), opts.builder_flags.items.len);
    try std.testing.expectEqualStrings("--dll", opts.builder_flags.items[0]);
}

test "parseArgs detects C++ mode and target triple overrides" {
    const alloc = std.testing.allocator;
    const raw = [_][]const u8{ "--target=aarch64-linux-gnu", "-c", "app.cpp", "-o", "app.o" };
    var opts = try parseArgs(alloc, "vodka-g++", &raw);
    defer opts.deinit(alloc);

    try std.testing.expect(opts.cpp_mode);
    try std.testing.expect(opts.compile_only);
    try std.testing.expect(!opts.pe_target);
    try std.testing.expectEqual(Arch.aarch64, opts.arch);
    try std.testing.expectEqualStrings("aarch64-linux-gnu", opts.arch.toZigTriple(opts.pe_target));
}
