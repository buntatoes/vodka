// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-gcc: Native pure-Zig Windows PE & Unix compiler/linker driver.
// From-scratch multi-stage orchestrator targeting `zig cc`/`zig c++`, `vodka-rc`, and `vodka-build`.

const std = @import("std");
pub const args = @import("args.zig");
pub const planner = @import("planner.zig");

extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn fork() c_int;
extern "c" fn execvp(file: [*:0]const u8, argv: [*:null]const ?[*:0]const u8) c_int;
extern "c" fn waitpid(pid: c_int, status: *c_int, options: c_int) c_int;
extern "c" fn unlink(path: [*:0]const u8) c_int;
extern "c" fn _exit(status: c_int) noreturn;

fn writeFd(fd: c_int, s: []const u8) void {
    _ = write(fd, s.ptr, s.len);
}

fn printUsage(fd: c_int) void {
    writeFd(fd,
        \\Usage: vodka-gcc [options] <inputs...>
        \\
        \\Native Zig Windows PE & Unix cross-compiler driver for Vodka.
        \\
        \\Options:
        \\  -c, -S, -E              Compile, assemble, or preprocess only
        \\  -o <file>               Output binary, DLL, or object file
        \\  -shared, -mdll          Build a Windows PE DLL (or Unix shared library)
        \\  -mwindows, -mconsole    Select Windows GUI or Console subsystem
        \\  -municode               Define UNICODE and _UNICODE
        \\  -m32, -m64, -marm64     Select target architecture (i386, x86_64, aarch64)
        \\  --target=<triple>       Override target triple (e.g. x86_64-windows-gnu)
        \\  --unix, --pe            Select Unix ELF or Windows PE output mode
        \\  -I<dir>, -D<mac>, -L<d> Include dirs, preprocessor macros, library dirs
        \\  -l<lib>                 Link library
        \\  -Wl,<flag>              Pass flag to linker
        \\  -Wb,<flag>              Pass flag to vodka-build (.spec -> .def)
        \\  -Wr,<flag>              Pass flag to vodka-rc (.rc -> .res)
        \\  --vodka-dir=<dir>       Locate sibling vodka-rc / vodka-build tools
        \\  --cc=<cmd>              Override underlying C/C++ compiler
        \\  -###, --dry-run         Print planned commands without executing
        \\  -v, --verbose           Print each stage before execution
        \\  -h, --help              Show this help message
        \\  --version               Show version information
        \\
    );
}

fn formatCommandLine(allocator: std.mem.Allocator, argv: []const []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    for (argv, 0..) |a, idx| {
        if (idx > 0) try out.append(allocator, ' ');
        try out.appendSlice(allocator, a);
    }
    try out.append(allocator, '\n');
    return out.toOwnedSlice(allocator);
}

fn spawnAndWait(allocator: std.mem.Allocator, argv: []const []const u8) !u8 {
    if (argv.len == 0) return 1;

    var c_strings = try allocator.alloc([:0]u8, argv.len);
    var allocated: usize = 0;
    defer {
        for (c_strings[0..allocated]) |s| allocator.free(s);
        allocator.free(c_strings);
    }
    for (argv, 0..) |a, i| {
        c_strings[i] = try allocator.dupeSentinel(u8, a, 0);
        allocated = i + 1;
    }

    var ptrs = try allocator.alloc(?[*:0]const u8, argv.len + 1);
    defer allocator.free(ptrs);
    for (c_strings, 0..) |s, i| ptrs[i] = s.ptr;
    ptrs[argv.len] = null;

    const pid = fork();
    if (pid < 0) return error.ForkFailed;
    if (pid == 0) {
        _ = execvp(c_strings[0].ptr, @ptrCast(ptrs.ptr));
        _exit(127);
    }

    var status: c_int = 0;
    _ = waitpid(pid, &status, 0);
    if ((status & 0x7f) == 0) {
        return @intCast((status >> 8) & 0xff);
    }
    return 1;
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;
    const argv0 = if (raw_args.len > 0) std.mem.span(raw_args[0]) else "vodka-gcc";

    var arg_list: std.ArrayList([]const u8) = .empty;
    defer arg_list.deinit(allocator);
    if (raw_args.len > 1) {
        for (raw_args[1..]) |a| try arg_list.append(allocator, std.mem.span(a));
    }

    var opts = args.parseArgs(allocator, argv0, arg_list.items) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-gcc: option error: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 1;
    };
    defer opts.deinit(allocator);

    if (opts.show_help) {
        printUsage(1);
        return 0;
    }
    if (opts.show_version) {
        writeFd(1, "vodka-gcc 0.1.0 (Vodka Zig PE/Unix compiler driver)\n");
        return 0;
    }

    var plan = planner.buildPlan(allocator, &opts) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-gcc: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 1;
    };
    defer {
        if (!opts.dry_run) {
            for (plan.temp_files.items) |tf| {
                const z = allocator.dupeSentinel(u8, tf, 0) catch continue;
                defer allocator.free(z);
                _ = unlink(z.ptr);
            }
        }
        plan.deinit(allocator);
    }

    for (plan.commands.items) |cmd| {
        if (opts.dry_run or opts.verbose) {
            const line = try formatCommandLine(allocator, cmd.argv.items);
            defer allocator.free(line);
            writeFd(if (opts.dry_run) 1 else 2, line);
        }
        if (!opts.dry_run) {
            const rc = try spawnAndWait(allocator, cmd.argv.items);
            if (rc != 0) return rc;
        }
    }

    return 0;
}

test "import vodka-gcc sub-modules" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(args);
    std.testing.refAllDecls(planner);
}
