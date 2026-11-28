// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-gcc: Multi-stage build planner that transforms parsed DriverOptions
// into concrete tool invocations (vodka-rc, vodka-build, zig cc / zig c++).

const std = @import("std");
const args_mod = @import("args.zig");

pub const StageKind = enum {
    compile_rc,
    compile_spec,
    compile_cc,
    link,
};

pub const CommandSpec = struct {
    stage: StageKind,
    argv: std.ArrayList([]const u8) = .empty,
    owned_strings: std.ArrayList([]u8) = .empty,

    pub fn deinit(self: *CommandSpec, allocator: std.mem.Allocator) void {
        for (self.owned_strings.items) |s| allocator.free(s);
        self.owned_strings.deinit(allocator);
        self.argv.deinit(allocator);
    }

    pub fn pushStatic(self: *CommandSpec, allocator: std.mem.Allocator, arg: []const u8) !void {
        try self.argv.append(allocator, arg);
    }

    pub fn pushFmt(self: *CommandSpec, allocator: std.mem.Allocator, comptime fmt: []const u8, vals: anytype) !void {
        const s = try std.fmt.allocPrint(allocator, fmt, vals);
        errdefer allocator.free(s);
        try self.owned_strings.append(allocator, s);
        try self.argv.append(allocator, s);
    }
};

pub const BuildPlan = struct {
    commands: std.ArrayList(CommandSpec) = .empty,
    temp_files: std.ArrayList([]u8) = .empty,

    pub fn deinit(self: *BuildPlan, allocator: std.mem.Allocator) void {
        for (self.commands.items) |*cmd| cmd.deinit(allocator);
        self.commands.deinit(allocator);
        for (self.temp_files.items) |tf| allocator.free(tf);
        self.temp_files.deinit(allocator);
    }
};

pub fn deriveDefaultOutput(allocator: std.mem.Allocator, opts: *const args_mod.DriverOptions) ![]u8 {
    if (opts.output) |o| return allocator.dupe(u8, o);

    if (opts.compile_only or opts.assemble_only) {
        if (opts.inputs.items.len > 0) {
            const base = stripExt(basename(opts.inputs.items[0].path));
            const ext = if (opts.assemble_only) ".s" else ".o";
            return std.fmt.allocPrint(allocator, "{s}{s}", .{ base, ext });
        }
        return allocator.dupe(u8, if (opts.assemble_only) "out.s" else "out.o");
    }

    if (opts.shared) {
        return allocator.dupe(u8, if (opts.pe_target) "a.dll" else "a.so");
    }
    return allocator.dupe(u8, if (opts.pe_target) "a.exe" else "a.out");
}

pub fn buildPlan(allocator: std.mem.Allocator, opts: *const args_mod.DriverOptions) !BuildPlan {
    var plan = BuildPlan{};
    errdefer plan.deinit(allocator);

    if (opts.inputs.items.len == 0) return error.NoInputFiles;

    var link_objects: std.ArrayList([]const u8) = .empty;
    defer link_objects.deinit(allocator);

    var def_files: std.ArrayList([]const u8) = .empty;
    defer def_files.deinit(allocator);

    const is_single_stage = opts.compile_only or opts.preprocess_only or opts.assemble_only;

    // Stage 1: compile .rc resources via vodka-rc
    for (opts.inputs.items, 0..) |inp, idx| {
        if (inp.lang != .resource) continue;
        var cmd = CommandSpec{ .stage = .compile_rc };
        errdefer cmd.deinit(allocator);

        if (opts.vodka_dir) |vdir| {
            try cmd.pushFmt(allocator, "{s}/bin/vodka-rc", .{vdir});
        } else {
            try cmd.pushStatic(allocator, "vodka-rc");
        }
        for (opts.include_dirs.items) |inc| {
            try cmd.pushStatic(allocator, "-I");
            try cmd.pushStatic(allocator, inc);
        }
        for (opts.defines.items) |def| {
            try cmd.pushFmt(allocator, "-D{s}", .{def});
        }
        for (opts.rc_flags.items) |rf| {
            try cmd.pushStatic(allocator, rf);
        }

        const res_out = try std.fmt.allocPrint(allocator, "/tmp/vodka_gcc_rc_{d}.res", .{idx});
        try plan.temp_files.append(allocator, res_out);

        try cmd.pushStatic(allocator, "-o");
        try cmd.pushStatic(allocator, res_out);
        try cmd.pushStatic(allocator, inp.path);

        try plan.commands.append(allocator, cmd);
        try link_objects.append(allocator, res_out);
    }

    // Stage 2: compile .spec files via vodka-build -> .def
    for (opts.inputs.items, 0..) |inp, idx| {
        if (inp.lang != .spec) continue;
        var cmd = CommandSpec{ .stage = .compile_spec };
        errdefer cmd.deinit(allocator);

        if (opts.vodka_dir) |vdir| {
            try cmd.pushFmt(allocator, "{s}/bin/vodka-build", .{vdir});
        } else {
            try cmd.pushStatic(allocator, "vodka-build");
        }
        try cmd.pushStatic(allocator, "--def");
        for (opts.builder_flags.items) |bf| {
            try cmd.pushStatic(allocator, bf);
        }

        const def_out = try std.fmt.allocPrint(allocator, "/tmp/vodka_gcc_spec_{d}.def", .{idx});
        try plan.temp_files.append(allocator, def_out);

        try cmd.pushStatic(allocator, "-o");
        try cmd.pushStatic(allocator, def_out);
        try cmd.pushStatic(allocator, inp.path);

        try plan.commands.append(allocator, cmd);
        try def_files.append(allocator, def_out);
    }

    // Collect pre-existing .def and object inputs
    for (opts.inputs.items) |inp| {
        switch (inp.lang) {
            .def => try def_files.append(allocator, inp.path),
            .object, .archive, .shared_lib => try link_objects.append(allocator, inp.path),
            else => {},
        }
    }

    // Stage 3: compile/link via zig cc / zig c++ (or custom compiler)
    var cc = CommandSpec{ .stage = if (is_single_stage) .compile_cc else .link };
    errdefer cc.deinit(allocator);

    if (opts.compiler_override) |override| {
        try cc.pushStatic(allocator, override);
    } else {
        try cc.pushStatic(allocator, "zig");
        try cc.pushStatic(allocator, if (opts.cpp_mode) "c++" else "cc");
        try cc.pushStatic(allocator, "-target");
        try cc.pushStatic(allocator, opts.arch.toZigTriple(opts.pe_target));
    }

    if (opts.preprocess_only) try cc.pushStatic(allocator, "-E");
    if (opts.assemble_only) try cc.pushStatic(allocator, "-S");
    if (opts.compile_only) try cc.pushStatic(allocator, "-c");
    if (opts.shared and !is_single_stage) try cc.pushStatic(allocator, "-shared");
    if (opts.nostdlib) try cc.pushStatic(allocator, "-nostdlib");
    if (opts.nostdinc) try cc.pushStatic(allocator, "-nostdinc");
    if (opts.nodefaultlibs) try cc.pushStatic(allocator, "-nodefaultlibs");
    if (opts.opt_level) |opt| try cc.pushStatic(allocator, opt);
    if (opts.std_version) |sv| try cc.pushStatic(allocator, sv);

    if (opts.sysroot) |sr| {
        try cc.pushFmt(allocator, "--sysroot={s}", .{sr});
    }

    // Default Vodka Win32 macros for PE targets
    if (opts.pe_target) {
        try cc.pushStatic(allocator, "-D_WIN32=1");
        if (opts.arch == .x86_64 or opts.arch == .aarch64) {
            try cc.pushStatic(allocator, "-D_WIN64=1");
        }
        if (opts.unicode) {
            try cc.pushStatic(allocator, "-DUNICODE=1");
            try cc.pushStatic(allocator, "-D_UNICODE=1");
        }
    }

    for (opts.include_dirs.items) |inc| {
        try cc.pushFmt(allocator, "-I{s}", .{inc});
    }
    for (opts.defines.items) |def| {
        try cc.pushFmt(allocator, "-D{s}", .{def});
    }
    for (opts.undefines.items) |undef| {
        try cc.pushFmt(allocator, "-U{s}", .{undef});
    }
    for (opts.extra_cc_flags.items) |ef| {
        try cc.pushStatic(allocator, ef);
    }

    // Source files
    for (opts.inputs.items) |inp| {
        switch (inp.lang) {
            .c, .cxx, .assembler, .unknown => try cc.pushStatic(allocator, inp.path),
            else => {},
        }
    }

    // Link-stage inputs and linker flags
    if (!is_single_stage) {
        for (link_objects.items) |obj| {
            try cc.pushStatic(allocator, obj);
        }
        for (def_files.items) |df| {
            try cc.pushStatic(allocator, df);
        }
        for (opts.lib_dirs.items) |ld| {
            try cc.pushFmt(allocator, "-L{s}", .{ld});
        }
        if (opts.pe_target) {
            switch (opts.subsystem) {
                .windows => try cc.pushStatic(allocator, "-Wl,--subsystem,windows"),
                .console => try cc.pushStatic(allocator, "-Wl,--subsystem,console"),
                .native => try cc.pushStatic(allocator, "-Wl,--subsystem,native"),
                .dll => {},
            }
            if (opts.entry_point) |ep| {
                try cc.pushFmt(allocator, "-Wl,--entry,{s}", .{ep});
            }
            if (opts.image_base) |ib| {
                try cc.pushFmt(allocator, "-Wl,--image-base,{s}", .{ib});
            }
        }
        for (opts.linker_flags.items) |lf| {
            try cc.pushFmt(allocator, "-Wl,{s}", .{lf});
        }
        for (opts.libs.items) |lib| {
            try cc.pushFmt(allocator, "-l{s}", .{lib});
        }
        if (opts.pe_target and !opts.nostdlib and !opts.nodefaultlibs) {
            try cc.pushStatic(allocator, "-lkernel32");
            if (opts.subsystem == .windows) {
                try cc.pushStatic(allocator, "-luser32");
                try cc.pushStatic(allocator, "-lgdi32");
            }
        }
    }

    if (!opts.preprocess_only) {
        const out_path = try deriveDefaultOutput(allocator, opts);
        defer allocator.free(out_path);
        try cc.pushStatic(allocator, "-o");
        try cc.pushFmt(allocator, "{s}", .{out_path});
    }

    try plan.commands.append(allocator, cc);
    return plan;
}

fn basename(path: []const u8) []const u8 {
    if (std.mem.lastIndexOfScalar(u8, path, '/')) |idx| {
        return path[idx + 1 ..];
    }
    return path;
}

fn stripExt(name: []const u8) []const u8 {
    if (std.mem.lastIndexOfScalar(u8, name, '.')) |idx| {
        if (idx > 0) return name[0..idx];
    }
    return name;
}

test "buildPlan orchestrates vodka-rc, vodka-build, and zig cc for a PE DLL" {
    const alloc = std.testing.allocator;
    const raw = [_][]const u8{
        "-shared",
        "-m64",
        "-municode",
        "-Iinc",
        "demo.spec",
        "demo.rc",
        "demo.c",
        "-o",
        "demo.dll",
    };
    var opts = try args_mod.parseArgs(alloc, "vodka-gcc", &raw);
    defer opts.deinit(alloc);

    var plan = try buildPlan(alloc, &opts);
    defer plan.deinit(alloc);

    try std.testing.expectEqual(@as(usize, 3), plan.commands.items.len);
    try std.testing.expectEqual(StageKind.compile_rc, plan.commands.items[0].stage);
    try std.testing.expectEqual(StageKind.compile_spec, plan.commands.items[1].stage);
    try std.testing.expectEqual(StageKind.link, plan.commands.items[2].stage);

    const link_argv = plan.commands.items[2].argv.items;
    try std.testing.expectEqualStrings("zig", link_argv[0]);
    try std.testing.expectEqualStrings("cc", link_argv[1]);
    try std.testing.expectEqualStrings("x86_64-windows-gnu", link_argv[3]);
    try std.testing.expectEqualStrings("demo.dll", link_argv[link_argv.len - 1]);
}

test "buildPlan handles compile-only mode with default object output" {
    const alloc = std.testing.allocator;
    const raw = [_][]const u8{ "-c", "-O2", "src/math.c" };
    var opts = try args_mod.parseArgs(alloc, "vodka-gcc", &raw);
    defer opts.deinit(alloc);

    var plan = try buildPlan(alloc, &opts);
    defer plan.deinit(alloc);

    try std.testing.expectEqual(@as(usize, 1), plan.commands.items.len);
    try std.testing.expectEqual(StageKind.compile_cc, plan.commands.items[0].stage);
    const argv = plan.commands.items[0].argv.items;
    try std.testing.expectEqualStrings("math.o", argv[argv.len - 1]);
}
