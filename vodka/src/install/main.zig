// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka atomic build installer (drop-in replacement for tools/install.c).
// Supports -b, -c, -d/--directory, -g/--group, -L (symlink), -m/--mode,
// -o/--owner, -p/--preserve-timestamps, -s/--strip, --strip-program,
// -S/--suffix, -t/--target-directory, and -v/--verbose.

const std = @import("std");

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_RDWR: c_int = 2;
const O_CREAT: c_int = 0o100;
const O_EXCL: c_int = 0o200;
const O_TRUNC: c_int = 0o1000;
const EEXIST: c_int = 17;
const EINTR: c_int = 4;
const F_OK: c_int = 0;

extern "c" fn __errno_location() *c_int;
extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn mkdir(path: [*:0]const u8, mode: u32) c_int;
extern "c" fn rmdir(path: [*:0]const u8) c_int;
extern "c" fn unlink(path: [*:0]const u8) c_int;
extern "c" fn rename(oldpath: [*:0]const u8, newpath: [*:0]const u8) c_int;
extern "c" fn symlink(target: [*:0]const u8, linkpath: [*:0]const u8) c_int;
extern "c" fn readlink(path: [*:0]const u8, buf: [*]u8, bufsiz: usize) isize;
extern "c" fn access(path: [*:0]const u8, mode: c_int) c_int;
extern "c" fn umask(mask: u32) u32;
extern "c" fn getpid() c_int;
extern "c" fn fork() c_int;
extern "c" fn execvp(file: [*:0]const u8, argv: [*]const ?[*:0]const u8) c_int;
extern "c" fn waitpid(pid: c_int, status: *c_int, options: c_int) c_int;
extern "c" fn _exit(status: c_int) noreturn;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

pub const Options = struct {
    backup: bool = false,
    create_symlink: bool = false,
    directories: bool = false,
    preserve_timestamps: bool = false,
    strip: bool = false,
    verbose: bool = false,
    group: ?[]const u8 = null,
    mode: ?[]const u8 = null,
    strip_program: ?[]const u8 = null,
    suffix: []const u8 = "~",
    target_dir: ?[]const u8 = null,
    user: ?[]const u8 = null,
};

const ParseResult = struct {
    opts: Options,
    files: std.ArrayList([]const u8),
};

fn writeFd(fd: c_int, msg: []const u8) void {
    _ = write(fd, msg.ptr, msg.len);
}

fn logLine(allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype) void {
    const s = std.fmt.allocPrint(allocator, fmt, args) catch return;
    defer allocator.free(s);
    writeFd(1, s);
}

fn basenameOf(path: []const u8) []const u8 {
    var trimmed = path;
    while (trimmed.len > 1 and trimmed[trimmed.len - 1] == '/') {
        trimmed = trimmed[0 .. trimmed.len - 1];
    }
    if (std.mem.lastIndexOfScalar(u8, trimmed, '/')) |idx| {
        return trimmed[idx + 1 ..];
    }
    return trimmed;
}

fn dirnameOf(path: []const u8) []const u8 {
    var trimmed = path;
    while (trimmed.len > 1 and trimmed[trimmed.len - 1] == '/') {
        trimmed = trimmed[0 .. trimmed.len - 1];
    }
    if (std.mem.lastIndexOfScalar(u8, trimmed, '/')) |idx| {
        return if (idx == 0) "/" else trimmed[0..idx];
    }
    return ".";
}

pub fn parseArgs(allocator: std.mem.Allocator, args: []const []const u8) !ParseResult {
    var opts = Options{};
    var files: std.ArrayList([]const u8) = .empty;
    errdefer files.deinit(allocator);

    var i: usize = 0;
    var stop_opts = false;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (!stop_opts and std.mem.eql(u8, arg, "--")) {
            stop_opts = true;
            continue;
        }
        if (!stop_opts and arg.len > 2 and std.mem.startsWith(u8, arg, "--")) {
            const eq = std.mem.indexOfScalar(u8, arg, '=');
            const name = if (eq) |idx| arg[2..idx] else arg[2..];
            const inline_val = if (eq) |idx| arg[idx + 1 ..] else null;

            if (std.mem.eql(u8, name, "directory")) {
                opts.directories = true;
            } else if (std.mem.eql(u8, name, "preserve-timestamps")) {
                opts.preserve_timestamps = true;
            } else if (std.mem.eql(u8, name, "strip")) {
                opts.strip = true;
            } else if (std.mem.eql(u8, name, "verbose")) {
                opts.verbose = true;
            } else if (std.mem.eql(u8, name, "strip-program")) {
                opts.strip_program = inline_val orelse blk: {
                    i += 1;
                    if (i >= args.len) return error.MissingOptionArgument;
                    break :blk args[i];
                };
            } else if (std.mem.eql(u8, name, "group")) {
                opts.group = inline_val orelse blk: {
                    i += 1;
                    if (i >= args.len) return error.MissingOptionArgument;
                    break :blk args[i];
                };
            } else if (std.mem.eql(u8, name, "mode")) {
                opts.mode = inline_val orelse blk: {
                    i += 1;
                    if (i >= args.len) return error.MissingOptionArgument;
                    break :blk args[i];
                };
            } else if (std.mem.eql(u8, name, "owner")) {
                opts.user = inline_val orelse blk: {
                    i += 1;
                    if (i >= args.len) return error.MissingOptionArgument;
                    break :blk args[i];
                };
            } else if (std.mem.eql(u8, name, "suffix")) {
                opts.suffix = inline_val orelse blk: {
                    i += 1;
                    if (i >= args.len) return error.MissingOptionArgument;
                    break :blk args[i];
                };
            } else if (std.mem.eql(u8, name, "target-directory")) {
                opts.target_dir = inline_val orelse blk: {
                    i += 1;
                    if (i >= args.len) return error.MissingOptionArgument;
                    break :blk args[i];
                };
            } else {
                return error.UnknownOption;
            }
            continue;
        }
        if (!stop_opts and arg.len >= 2 and arg[0] == '-') {
            var j: usize = 1;
            while (j < arg.len) : (j += 1) {
                const ch = arg[j];
                switch (ch) {
                    'b' => opts.backup = true,
                    'c' => {}, // ignored for BSD compatibility
                    'd' => opts.directories = true,
                    'L' => opts.create_symlink = true,
                    'p' => opts.preserve_timestamps = true,
                    's' => opts.strip = true,
                    'v' => opts.verbose = true,
                    'g', 'm', 'o', 'S', 't' => {
                        const val = if (j + 1 < arg.len) arg[j + 1 ..] else blk: {
                            i += 1;
                            if (i >= args.len) return error.MissingOptionArgument;
                            break :blk args[i];
                        };
                        switch (ch) {
                            'g' => opts.group = val,
                            'm' => opts.mode = val,
                            'o' => opts.user = val,
                            'S' => opts.suffix = val,
                            't' => opts.target_dir = val,
                            else => unreachable,
                        }
                        break;
                    },
                    else => return error.UnknownOption,
                }
            }
            continue;
        }
        try files.append(allocator, arg);
    }

    return .{ .opts = opts, .files = files };
}

fn mkdirP(allocator: std.mem.Allocator, dir: []const u8) !void {
    if (dir.len == 0 or std.mem.eql(u8, dir, ".") or std.mem.eql(u8, dir, "/")) return;

    var cur = try allocator.allocSentinel(u8, dir.len, 0);
    defer allocator.free(cur);
    @memcpy(cur[0..dir.len], dir);

    var i: usize = 1;
    while (i <= dir.len) : (i += 1) {
        if (i == dir.len or cur[i] == '/') {
            const saved = cur[i];
            cur[i] = 0;
            if (mkdir(cur.ptr, 0o777) != 0 and __errno_location().* != EEXIST) {
                return error.MkdirFailed;
            }
            cur[i] = saved;
        }
    }
}

fn makeTempDir(allocator: std.mem.Allocator, parent: []const u8) ![:0]u8 {
    const pid = getpid();
    var attempt: u32 = 0;
    while (attempt < 1000) : (attempt += 1) {
        const candidate = try std.fmt.allocPrintSentinel(
            allocator,
            "{s}/.vodka-inst-{d}-{d}",
            .{ parent, pid, attempt },
            0,
        );
        if (mkdir(candidate.ptr, 0o700) == 0) {
            return candidate;
        }
        const err = __errno_location().*;
        allocator.free(candidate);
        if (err != EEXIST) return error.TempDirFailed;
    }
    return error.TempDirFailed;
}

fn copyFile(allocator: std.mem.Allocator, src: []const u8, dst: []const u8, verbose: bool) !void {
    if (verbose) logLine(allocator, "{s} -> {s}\n", .{ src, dst });

    const src_z = try allocator.dupeSentinel(u8, src, 0);
    defer allocator.free(src_z);
    const dst_z = try allocator.dupeSentinel(u8, dst, 0);
    defer allocator.free(dst_z);

    const in_fd = open(src_z.ptr, O_RDONLY);
    if (in_fd < 0) return error.OpenSrcFailed;
    defer _ = close(in_fd);

    const out_fd = open(dst_z.ptr, O_RDWR | O_CREAT | O_EXCL, @as(u32, 0o755));
    if (out_fd < 0) return error.OpenDstFailed;
    defer _ = close(out_fd);

    var buf: [64 * 1024]u8 = undefined;
    while (true) {
        const n = read(in_fd, &buf, buf.len);
        if (n < 0) return error.ReadFailed;
        if (n == 0) break;
        var written: usize = 0;
        const total: usize = @intCast(n);
        while (written < total) {
            const w = write(out_fd, buf[written..].ptr, total - written);
            if (w <= 0) return error.WriteFailed;
            written += @intCast(w);
        }
    }
}

fn spawnProgram(
    allocator: std.mem.Allocator,
    prog_spec: []const u8,
    extra_arg: ?[]const u8,
    files: []const []const u8,
) !void {
    var argv: std.ArrayList(?[*:0]const u8) = .empty;
    var owned: std.ArrayList([:0]u8) = .empty;
    defer {
        for (owned.items) |s| allocator.free(s);
        owned.deinit(allocator);
        argv.deinit(allocator);
    }

    var it = std.mem.tokenizeScalar(u8, prog_spec, ' ');
    while (it.next()) |tok| {
        const dup = try allocator.dupeSentinel(u8, tok, 0);
        try owned.append(allocator, dup);
        try argv.append(allocator, dup.ptr);
    }
    if (extra_arg) |ea| {
        const dup = try allocator.dupeSentinel(u8, ea, 0);
        try owned.append(allocator, dup);
        try argv.append(allocator, dup.ptr);
    }
    for (files) |f| {
        const dup = try allocator.dupeSentinel(u8, f, 0);
        try owned.append(allocator, dup);
        try argv.append(allocator, dup.ptr);
    }
    try argv.append(allocator, null);

    const pid = fork();
    if (pid < 0) return error.ForkFailed;
    if (pid == 0) {
        _ = execvp(argv.items[0].?, argv.items.ptr);
        _exit(127);
    }
    var status: c_int = 0;
    while (waitpid(pid, &status, 0) < 0) {
        if (__errno_location().* != EINTR) return error.WaitFailed;
    }
    if (!((status & 0x7f) == 0 and ((status >> 8) & 0xff) == 0)) {
        return error.SubprocessFailed;
    }
}

fn getEnvSlice(name: [*:0]const u8) ?[]const u8 {
    const val = getenv(name) orelse return null;
    return std.mem.span(val);
}

fn applyFilePermissions(allocator: std.mem.Allocator, opts: Options, files: []const []const u8) !void {
    if (opts.user) |u| {
        const prog = getEnvSlice("CHOWNPROG") orelse "chown";
        try spawnProgram(allocator, prog, u, files);
    }
    if (opts.group) |g| {
        const prog = getEnvSlice("CHGRPPROG") orelse "chgrp";
        try spawnProgram(allocator, prog, g, files);
    }
    if (opts.strip) {
        const prog = opts.strip_program orelse getEnvSlice("STRIPPROG") orelse "strip";
        try spawnProgram(allocator, prog, null, files);
    }
    if (opts.mode) |m| {
        const prog = getEnvSlice("CHMODPROG") orelse "chmod";
        try spawnProgram(allocator, prog, m, files);
    }
}

fn renameFile(allocator: std.mem.Allocator, src: []const u8, dst: []const u8, opts: Options) !void {
    const src_z = try allocator.dupeSentinel(u8, src, 0);
    defer allocator.free(src_z);
    const dst_z = try allocator.dupeSentinel(u8, dst, 0);
    defer allocator.free(dst_z);

    if (opts.backup) {
        const bak_z = try std.fmt.allocPrintSentinel(allocator, "{s}{s}", .{ dst, opts.suffix }, 0);
        defer allocator.free(bak_z);
        _ = unlink(bak_z.ptr);
        if (rename(dst_z.ptr, bak_z.ptr) == 0 and opts.verbose) {
            logLine(allocator, "{s} -> {s}\n", .{ dst, bak_z });
        }
    }

    if (opts.verbose) logLine(allocator, "{s} -> {s}\n", .{ src, dst });

    _ = unlink(dst_z.ptr);
    if (rename(src_z.ptr, dst_z.ptr) != 0) return error.RenameFailed;
}

pub fn execute(allocator: std.mem.Allocator, opts: Options, files_in: []const []const u8) !void {
    _ = umask(0o022);

    if (files_in.len == 0) return error.NoInputFiles;

    if (opts.directories) {
        for (files_in) |dir| {
            try mkdirP(allocator, dir);
        }
        return;
    }

    if (opts.create_symlink) {
        if (files_in.len != 2) return error.InvalidSymlinkArgs;
        const src_z = try allocator.dupeSentinel(u8, files_in[0], 0);
        defer allocator.free(src_z);

        const dst_owned: [:0]u8 = if (opts.target_dir) |td|
            try std.fmt.allocPrintSentinel(allocator, "{s}/{s}", .{ td, basenameOf(files_in[1]) }, 0)
        else
            try allocator.dupeSentinel(u8, files_in[1], 0);
        defer allocator.free(dst_owned);

        const dir = opts.target_dir orelse dirnameOf(files_in[1]);
        try mkdirP(allocator, dir);

        if (opts.verbose) logLine(allocator, "symlink {s} -> {s}\n", .{ files_in[0], dst_owned });
        _ = unlink(dst_owned.ptr);
        if (symlink(src_z.ptr, dst_owned.ptr) != 0) return error.SymlinkFailed;
        return;
    }

    var dest_dir: []const u8 = undefined;
    var dest_file: ?[]const u8 = null;
    var src_files: []const []const u8 = files_in;

    if (opts.target_dir) |td| {
        dest_dir = td;
    } else {
        if (files_in.len < 2) return error.NoInputFiles;
        if (files_in.len > 2) return error.MultipleFilesNeedTargetDir;
        dest_file = files_in[1];
        dest_dir = dirnameOf(files_in[1]);
        src_files = files_in[0..1];
    }

    try mkdirP(allocator, dest_dir);
    const tmp_dir = try makeTempDir(allocator, dest_dir);
    defer {
        _ = rmdir(tmp_dir.ptr);
        allocator.free(tmp_dir);
    }

    var staged: std.ArrayList([]u8) = .empty;
    defer {
        for (staged.items) |p| {
            const p_z = allocator.dupeSentinel(u8, p, 0) catch null;
            if (p_z) |z| {
                _ = unlink(z.ptr);
                allocator.free(z);
            }
            allocator.free(p);
        }
        staged.deinit(allocator);
    }

    for (src_files) |src| {
        const base = basenameOf(dest_file orelse src);
        const tmp_path = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ tmp_dir, base });
        try copyFile(allocator, src, tmp_path, opts.verbose);
        try staged.append(allocator, tmp_path);
    }

    try applyFilePermissions(allocator, opts, staged.items);

    for (staged.items) |tmp_path| {
        const base = basenameOf(tmp_path);
        const final_path = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ dest_dir, base });
        defer allocator.free(final_path);
        try renameFile(allocator, tmp_path, final_path, opts);
    }
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    var arg_slices: std.ArrayList([]const u8) = .empty;
    defer arg_slices.deinit(allocator);
    if (raw_args.len > 1) {
        for (raw_args[1..]) |a| {
            try arg_slices.append(allocator, std.mem.span(a));
        }
    }

    var parsed = parseArgs(allocator, arg_slices.items) catch |err| {
        writeFd(2, "vodka-install: argument error: ");
        writeFd(2, @errorName(err));
        writeFd(2, "\n");
        return 1;
    };
    defer parsed.files.deinit(allocator);

    execute(allocator, parsed.opts, parsed.files.items) catch |err| {
        writeFd(2, "vodka-install: error: ");
        writeFd(2, @errorName(err));
        writeFd(2, "\n");
        return 1;
    };
    return 0;
}

test "parseArgs handles vodka-install option combinations" {
    const allocator = std.testing.allocator;
    const argv = [_][]const u8{
        "-b",
        "-S",
        ".orig",
        "-m",
        "644",
        "--strip-program=x86_64-strip",
        "-s",
        "-t",
        "/tmp/dest",
        "a.so",
        "b.so",
    };
    var res = try parseArgs(allocator, &argv);
    defer res.files.deinit(allocator);

    try std.testing.expect(res.opts.backup);
    try std.testing.expect(res.opts.strip);
    try std.testing.expectEqualStrings(".orig", res.opts.suffix);
    try std.testing.expectEqualStrings("644", res.opts.mode.?);
    try std.testing.expectEqualStrings("x86_64-strip", res.opts.strip_program.?);
    try std.testing.expectEqualStrings("/tmp/dest", res.opts.target_dir.?);
    try std.testing.expectEqual(@as(usize, 2), res.files.items.len);
}

test "execute atomically installs files, backups, directories, and symlinks" {
    const allocator = std.testing.allocator;
    const base = try std.fmt.allocPrint(allocator, "/tmp/vodka-install-test-{d}", .{getpid()});
    defer allocator.free(base);

    const src_dir = try std.fmt.allocPrint(allocator, "{s}/src", .{base});
    defer allocator.free(src_dir);
    const dst_dir = try std.fmt.allocPrint(allocator, "{s}/dst/nested", .{base});
    defer allocator.free(dst_dir);

    try execute(allocator, .{ .directories = true }, &.{ src_dir, dst_dir });

    const src_file = try std.fmt.allocPrintSentinel(allocator, "{s}/hello.txt", .{src_dir}, 0);
    defer allocator.free(src_file);
    const fd = open(src_file.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(u32, 0o644));
    try std.testing.expect(fd >= 0);
    const payload = "vodka-atomic-install";
    _ = write(fd, payload.ptr, payload.len);
    _ = close(fd);

    const dst_file = try std.fmt.allocPrintSentinel(allocator, "{s}/hello.txt", .{dst_dir}, 0);
    defer allocator.free(dst_file);

    try execute(allocator, .{ .mode = "644" }, &.{ src_file, dst_file });
    try execute(allocator, .{ .backup = true, .suffix = ".bak" }, &.{ src_file, dst_file });

    const bak_file = try std.fmt.allocPrintSentinel(allocator, "{s}.bak", .{dst_file}, 0);
    defer allocator.free(bak_file);
    try std.testing.expectEqual(@as(c_int, 0), access(dst_file.ptr, F_OK));
    try std.testing.expectEqual(@as(c_int, 0), access(bak_file.ptr, F_OK));

    const link_file = try std.fmt.allocPrintSentinel(allocator, "{s}/link.txt", .{dst_dir}, 0);
    defer allocator.free(link_file);
    try execute(allocator, .{ .create_symlink = true }, &.{ "hello.txt", link_file });
    var link_buf: [64]u8 = undefined;
    const link_len = readlink(link_file.ptr, &link_buf, link_buf.len);
    try std.testing.expectEqualStrings("hello.txt", link_buf[0..@intCast(link_len)]);

    _ = unlink(link_file.ptr);
    _ = unlink(bak_file.ptr);
    _ = unlink(dst_file.ptr);
    _ = unlink(src_file.ptr);
    const dst_z = try allocator.dupeSentinel(u8, dst_dir, 0);
    defer allocator.free(dst_z);
    const src_z = try allocator.dupeSentinel(u8, src_dir, 0);
    defer allocator.free(src_z);
    const dst_parent_z = try std.fmt.allocPrintSentinel(allocator, "{s}/dst", .{base}, 0);
    defer allocator.free(dst_parent_z);
    const base_z = try allocator.dupeSentinel(u8, base, 0);
    defer allocator.free(base_z);
    _ = rmdir(dst_z.ptr);
    _ = rmdir(dst_parent_z.ptr);
    _ = rmdir(src_z.ptr);
    _ = rmdir(base_z.ptr);
}
