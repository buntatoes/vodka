// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka CI Matrix Verifier & Workflow Generator (vodka-ci) — CLI entry point.

const std = @import("std");

pub const pipeline = @import("pipeline.zig");

const VERSION = "vodka-ci 0.1.0";

const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn unlink(path: [*:0]const u8) c_int;

fn writeFd(fd: c_int, s: []const u8) void {
    var off: usize = 0;
    while (off < s.len) {
        const n = write(fd, s.ptr + off, s.len - off);
        if (n <= 0) break;
        off += @intCast(n);
    }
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
        \\Usage: vodka-ci <command> [options]
        \\
        \\Vodka CI matrix verifier, cross-target build planner, and workflow generator.
        \\
        \\Commands:
        \\  matrix                             Print the Vodka build & cross-compile matrix
        \\  emit-workflow [-o <out.yml>]       Emit GitHub Actions CI workflow YAML
        \\  emit-containerfile [-o <file>]     Emit minimal Linux build Containerfile
        \\  sha256 <file>                      Compute SHA-256 digest for a release artifact
        \\  --selftest                         Verify matrix integrity, SHA-256, and emitters
        \\  --version                          Print version information
        \\  --help                             Show this help message
        \\
    );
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
        pipeline.runSelfTest(allocator) catch {
            writeFd(2, "vodka-ci: selftest failed\n");
            return 1;
        };
        writeFd(1, "VODKA_CI_SELFTEST_OK\n");
        return 0;
    }
    if (std.mem.eql(u8, cmd, "matrix")) {
        pipeline.verifyMatrix() catch {
            writeFd(2, "vodka-ci: matrix verification failed\n");
            return 1;
        };
        const summary = try pipeline.formatMatrixSummary(allocator);
        defer allocator.free(summary);
        writeFd(1, summary);
        return 0;
    }
    if (std.mem.eql(u8, cmd, "emit-workflow")) {
        const out_path = parseOptionalOutputFlag(raw_args, 2) catch {
            writeFd(2, "vodka-ci: usage: vodka-ci emit-workflow [-o <out.yml>]\n");
            return 2;
        };
        const yaml = try pipeline.emitGithubActionsYaml(allocator);
        defer allocator.free(yaml);
        if (out_path) |p| {
            writeFile(allocator, p, yaml) catch {
                writeFd(2, "vodka-ci: failed to write workflow file\n");
                return 1;
            };
        } else {
            writeFd(1, yaml);
        }
        return 0;
    }
    if (std.mem.eql(u8, cmd, "emit-containerfile")) {
        const out_path = parseOptionalOutputFlag(raw_args, 2) catch {
            writeFd(2, "vodka-ci: usage: vodka-ci emit-containerfile [-o <Containerfile>]\n");
            return 2;
        };
        const cf = try pipeline.emitContainerfile(allocator);
        defer allocator.free(cf);
        if (out_path) |p| {
            writeFile(allocator, p, cf) catch {
                writeFd(2, "vodka-ci: failed to write Containerfile\n");
                return 1;
            };
        } else {
            writeFd(1, cf);
        }
        return 0;
    }
    if (std.mem.eql(u8, cmd, "sha256")) {
        if (raw_args.len < 3) {
            writeFd(2, "vodka-ci: usage: vodka-ci sha256 <file>\n");
            return 2;
        }
        const path = std.mem.span(raw_args[2]);
        const hex = pipeline.sha256FileHex(allocator, path) catch {
            writeFd(2, "vodka-ci: failed to hash file\n");
            return 1;
        };
        const line = try std.fmt.allocPrint(allocator, "{s}  {s}\n", .{ &hex, path });
        defer allocator.free(line);
        writeFd(1, line);
        return 0;
    }

    writeFd(2, "vodka-ci: unknown command (try --help)\n");
    return 2;
}

test "vodka-ci sha256FileHex hashes a temporary file accurately" {
    const allocator = std.testing.allocator;
    const tmp_path = "/tmp/vodka_ci_sha256_test.bin";
    const payload = "vodka-release-payload-v1";

    try writeFile(allocator, tmp_path, payload);
    defer _ = unlink(tmp_path);
    const file_hex = try pipeline.sha256FileHex(allocator, tmp_path);
    const mem_hex = pipeline.sha256Hex(payload);
    try std.testing.expectEqualStrings(&mem_hex, &file_hex);
}

test {
    _ = pipeline;
}
