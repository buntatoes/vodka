// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-makedep: Pure-Zig C/C++/RC/IDL dependency scanner & Makefile rule generator.
// Replaces legacy `tools/makedep.c` with a cycle-safe, fast native Zig CLI.

const std = @import("std");
pub const scanner = @import("scanner.zig");
pub const graph = @import("graph.zig");

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

fn writeFd(fd: c_int, s: []const u8) void {
    var off: usize = 0;
    while (off < s.len) {
        const n = write(fd, s[off..].ptr, s.len - off);
        if (n <= 0) break;
        off += @intCast(n);
    }
}

fn printUsage(fd: c_int) void {
    writeFd(fd,
        \\Usage: vodka-makedep [options] <source-files...>
        \\
        \\Pure-Zig C/C++/RC/IDL header dependency generator for Vodka builds.
        \\
        \\Options:
        \\  -I <dir>          Add header/IDL search directory
        \\  -o <file>, -MF <f> Write dependency rules to <file> (default: stdout)
        \\  -MT <target>      Override Make target name
        \\  -MP               Emit phony target for each header dependency
        \\  -M                Include system/angled headers found in -I paths
        \\  -h, --help        Display this help message
        \\  --version         Display version information
        \\
    );
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    var include_dirs: std.ArrayList([]const u8) = .empty;
    defer include_dirs.deinit(allocator);
    var inputs: std.ArrayList([]const u8) = .empty;
    defer inputs.deinit(allocator);

    var out_path: ?[]const u8 = null;
    var target_override: ?[]const u8 = null;
    var phony = false;
    var include_sys = false;

    var i: usize = 1;
    while (i < raw_args.len) : (i += 1) {
        const arg = std.mem.span(raw_args[i]);
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            printUsage(1);
            return 0;
        } else if (std.mem.eql(u8, arg, "--version")) {
            writeFd(1, "vodka-makedep 0.1.0 (Vodka Zig dependency scanner)\n");
            return 0;
        } else if (std.mem.eql(u8, arg, "-MP")) {
            phony = true;
        } else if (std.mem.eql(u8, arg, "-M")) {
            include_sys = true;
        } else if (std.mem.eql(u8, arg, "-I")) {
            if (i + 1 < raw_args.len) {
                i += 1;
                try include_dirs.append(allocator, std.mem.span(raw_args[i]));
            }
        } else if (std.mem.startsWith(u8, arg, "-I") and arg.len > 2) {
            try include_dirs.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-o") or std.mem.eql(u8, arg, "-MF")) {
            if (i + 1 < raw_args.len) {
                i += 1;
                out_path = std.mem.span(raw_args[i]);
            }
        } else if (std.mem.eql(u8, arg, "-MT")) {
            if (i + 1 < raw_args.len) {
                i += 1;
                target_override = std.mem.span(raw_args[i]);
            }
        } else if (arg.len > 0 and arg[0] != '-') {
            try inputs.append(allocator, arg);
        }
    }

    if (inputs.items.len == 0) {
        printUsage(2);
        return 1;
    }

    const cfg = graph.ResolverConfig{
        .include_dirs = include_dirs.items,
        .include_system = include_sys,
        .phony_targets = phony,
    };

    var output: std.ArrayList(u8) = .empty;
    defer output.deinit(allocator);

    for (inputs.items) |src| {
        var set = try graph.resolveDependencies(allocator, src, target_override, cfg);
        defer set.deinit(allocator);
        const rule = try graph.formatMakeRule(allocator, &set, phony);
        defer allocator.free(rule);
        try output.appendSlice(allocator, rule);
    }

    if (out_path) |path| {
        const z = try allocator.dupeSentinel(u8, path, 0);
        defer allocator.free(z);
        const fd = open(z.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(u32, 0o644));
        if (fd < 0) {
            writeFd(2, "vodka-makedep: failed to open output file\n");
            return 1;
        }
        defer _ = close(fd);
        writeFd(fd, output.items);
    } else {
        writeFd(1, output.items);
    }
    return 0;
}

test "import vodka-makedep sub-modules" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(scanner);
    std.testing.refAllDecls(graph);
}
