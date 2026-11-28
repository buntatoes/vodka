// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka target-triple detector and GNU/Zig triple canonicalizer (vodka-triple).
// Combines inline-assembly x86 CPUID probing with POSIX uname host detection.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("common.zig");

extern "c" fn uname(buf: *std.c.utsname) c_int;

pub const VERSION = "1.0.0";

pub const CpuProbe = struct {
    vendor_buf: [12]u8 = @splat(0),
    vendor_len: usize = 0,
    max_leaf: u32 = 0,
    long_mode: bool = false,

    pub fn vendor(self: *const CpuProbe) []const u8 {
        return self.vendor_buf[0..self.vendor_len];
    }
};

/// Execute inline-assembly CPUID leaf 0 (and extended leaf 0x80000001) on x86_64/x86 hosts.
pub fn probeCpu() CpuProbe {
    var result = CpuProbe{};
    if (builtin.cpu.arch == .x86_64) {
        var eax: u32 = 0;
        var ebx: u32 = 0;
        var ecx: u32 = 0;
        var edx: u32 = 0;
        asm volatile ("cpuid"
            : [eax] "={eax}" (eax),
              [ebx] "={ebx}" (ebx),
              [ecx] "={ecx}" (ecx),
              [edx] "={edx}" (edx),
            : [leaf] "{eax}" (@as(u32, 0)),
        );
        result.max_leaf = eax;
        std.mem.writeInt(u32, result.vendor_buf[0..4], ebx, .little);
        std.mem.writeInt(u32, result.vendor_buf[4..8], edx, .little);
        std.mem.writeInt(u32, result.vendor_buf[8..12], ecx, .little);
        result.vendor_len = 12;

        var ext_max: u32 = 0;
        var ext_ebx: u32 = 0;
        var ext_ecx: u32 = 0;
        var ext_edx: u32 = 0;
        asm volatile ("cpuid"
            : [eax] "={eax}" (ext_max),
              [ebx] "={ebx}" (ext_ebx),
              [ecx] "={ecx}" (ext_ecx),
              [edx] "={edx}" (ext_edx),
            : [leaf] "{eax}" (@as(u32, 0x80000000)),
        );
        if (ext_max >= 0x80000001) {
            var feat_eax: u32 = 0;
            var feat_ebx: u32 = 0;
            var feat_ecx: u32 = 0;
            var feat_edx: u32 = 0;
            asm volatile ("cpuid"
                : [eax] "={eax}" (feat_eax),
                  [ebx] "={ebx}" (feat_ebx),
                  [ecx] "={ecx}" (feat_ecx),
                  [edx] "={edx}" (feat_edx),
                : [leaf] "{eax}" (@as(u32, 0x80000001)),
            );
            result.long_mode = (feat_edx & (@as(u32, 1) << 29)) != 0;
        }
    }
    return result;
}

fn cStrSlice(buf: []const u8) []const u8 {
    for (buf, 0..) |ch, idx| {
        if (ch == 0) return buf[0..idx];
    }
    return buf;
}

/// Detect the host GNU target triple using POSIX uname and CPUID probing.
pub fn guessHostTriple(allocator: std.mem.Allocator) ![]u8 {
    var uts: std.c.utsname = std.mem.zeroes(std.c.utsname);
    if (uname(&uts) != 0) {
        return error.UnameFailed;
    }

    const sysname = cStrSlice(&uts.sysname);
    const machine = cStrSlice(&uts.machine);
    const cpu_info = probeCpu();

    var arch: []const u8 = machine;
    if (common.asciiEqlIgnoreCase(machine, "x86_64") or common.asciiEqlIgnoreCase(machine, "amd64")) {
        arch = "x86_64";
    } else if (common.asciiEqlIgnoreCase(machine, "arm64") or common.asciiEqlIgnoreCase(machine, "aarch64")) {
        arch = "aarch64";
    } else if (common.asciiEqlIgnoreCase(machine, "i386") or
        common.asciiEqlIgnoreCase(machine, "i486") or
        common.asciiEqlIgnoreCase(machine, "i586") or
        common.asciiEqlIgnoreCase(machine, "i686"))
    {
        arch = if (cpu_info.long_mode and @sizeOf(usize) == 8) "x86_64" else "i686";
    } else if (common.asciiStartsWithIgnoreCase(machine, "armv7")) {
        arch = "arm";
    } else if (common.asciiEqlIgnoreCase(machine, "riscv64")) {
        arch = "riscv64";
    }

    const is_x86_family = std.mem.eql(u8, arch, "x86_64") or std.mem.eql(u8, arch, "i686");
    const is_known_x86_vendor = cpu_info.vendor_len == 12 and
        (std.mem.eql(u8, cpu_info.vendor(), "GenuineIntel") or
            std.mem.eql(u8, cpu_info.vendor(), "AuthenticAMD") or
            std.mem.eql(u8, cpu_info.vendor(), "HygonGenuine") or
            std.mem.eql(u8, cpu_info.vendor(), "CentaurHauls"));

    if (common.asciiEqlIgnoreCase(sysname, "Linux")) {
        const vendor: []const u8 = if (is_x86_family or is_known_x86_vendor) "pc" else "unknown";
        const abi: []const u8 = if (builtin.abi.isMusl())
            "musl"
        else if (builtin.abi.isAndroid())
            "android"
        else if (std.mem.eql(u8, arch, "arm"))
            "gnueabihf"
        else
            "gnu";
        return try std.fmt.allocPrint(allocator, "{s}-{s}-linux-{s}", .{ arch, vendor, abi });
    } else if (common.asciiEqlIgnoreCase(sysname, "Darwin")) {
        return try std.fmt.allocPrint(allocator, "{s}-apple-darwin", .{arch});
    } else if (common.asciiEqlIgnoreCase(sysname, "FreeBSD")) {
        return try std.fmt.allocPrint(allocator, "{s}-unknown-freebsd", .{arch});
    } else if (common.asciiEqlIgnoreCase(sysname, "OpenBSD")) {
        return try std.fmt.allocPrint(allocator, "{s}-unknown-openbsd", .{arch});
    } else if (common.asciiEqlIgnoreCase(sysname, "NetBSD")) {
        return try std.fmt.allocPrint(allocator, "{s}-unknown-netbsd", .{arch});
    }

    const lower_sys = try allocator.alloc(u8, sysname.len);
    defer allocator.free(lower_sys);
    for (sysname, 0..) |ch, idx| lower_sys[idx] = std.ascii.toLower(ch);
    return try std.fmt.allocPrint(allocator, "{s}-unknown-{s}", .{ arch, lower_sys });
}

pub const CanonicalTriple = struct {
    arch: []u8,
    vendor: []u8,
    os: []u8,
    abi: []u8,
    gnu_triple: []u8,
    zig_triple: []u8,

    pub fn deinit(self: *CanonicalTriple, allocator: std.mem.Allocator) void {
        allocator.free(self.arch);
        allocator.free(self.vendor);
        allocator.free(self.os);
        allocator.free(self.abi);
        allocator.free(self.gnu_triple);
        allocator.free(self.zig_triple);
    }
};

const ArchInfo = struct {
    gnu: []const u8,
    zig: []const u8,
};

fn normalizeArch(tok: []const u8) ?ArchInfo {
    if (common.asciiEqlIgnoreCase(tok, "x86_64") or
        common.asciiEqlIgnoreCase(tok, "amd64") or
        common.asciiEqlIgnoreCase(tok, "x64") or
        common.asciiEqlIgnoreCase(tok, "x86-64"))
    {
        return .{ .gnu = "x86_64", .zig = "x86_64" };
    }
    if (common.asciiEqlIgnoreCase(tok, "i386") or
        common.asciiEqlIgnoreCase(tok, "i486") or
        common.asciiEqlIgnoreCase(tok, "i586") or
        common.asciiEqlIgnoreCase(tok, "i686") or
        common.asciiEqlIgnoreCase(tok, "x86") or
        common.asciiEqlIgnoreCase(tok, "ia32"))
    {
        return .{ .gnu = "i686", .zig = "x86" };
    }
    if (common.asciiEqlIgnoreCase(tok, "aarch64") or
        common.asciiEqlIgnoreCase(tok, "arm64"))
    {
        return .{ .gnu = "aarch64", .zig = "aarch64" };
    }
    if (common.asciiEqlIgnoreCase(tok, "arm") or
        common.asciiEqlIgnoreCase(tok, "armv7") or
        common.asciiEqlIgnoreCase(tok, "armv7a") or
        common.asciiEqlIgnoreCase(tok, "armv7l") or
        common.asciiEqlIgnoreCase(tok, "armhf"))
    {
        return .{ .gnu = "arm", .zig = "arm" };
    }
    if (common.asciiEqlIgnoreCase(tok, "riscv64")) {
        return .{ .gnu = "riscv64", .zig = "riscv64" };
    }
    if (common.asciiEqlIgnoreCase(tok, "powerpc64le") or
        common.asciiEqlIgnoreCase(tok, "ppc64le"))
    {
        return .{ .gnu = "powerpc64le", .zig = "powerpc64le" };
    }
    return null;
}

fn isKnownVendor(tok: []const u8) bool {
    return common.asciiEqlIgnoreCase(tok, "pc") or
        common.asciiEqlIgnoreCase(tok, "unknown") or
        common.asciiEqlIgnoreCase(tok, "w64") or
        common.asciiEqlIgnoreCase(tok, "apple") or
        common.asciiEqlIgnoreCase(tok, "redhat") or
        common.asciiEqlIgnoreCase(tok, "suse") or
        common.asciiEqlIgnoreCase(tok, "debian") or
        common.asciiEqlIgnoreCase(tok, "ubuntu") or
        common.asciiEqlIgnoreCase(tok, "alpine") or
        common.asciiEqlIgnoreCase(tok, "ibm");
}

fn buildCanonical(
    allocator: std.mem.Allocator,
    arch_info: ArchInfo,
    vendor_str: []const u8,
    os_str: []const u8,
    abi_str: []const u8,
    zig_os: []const u8,
    zig_abi: []const u8,
) !CanonicalTriple {
    const arch_out = try allocator.dupe(u8, arch_info.gnu);
    errdefer allocator.free(arch_out);

    const vendor_out = try allocator.dupe(u8, vendor_str);
    errdefer allocator.free(vendor_out);

    const os_out = try allocator.dupe(u8, os_str);
    errdefer allocator.free(os_out);

    const abi_out = try allocator.dupe(u8, abi_str);
    errdefer allocator.free(abi_out);

    const gnu_triple = if (std.mem.eql(u8, os_str, "mingw32"))
        try std.fmt.allocPrint(allocator, "{s}-{s}-mingw32", .{ arch_info.gnu, vendor_str })
    else if (abi_str.len > 0)
        try std.fmt.allocPrint(allocator, "{s}-{s}-{s}-{s}", .{ arch_info.gnu, vendor_str, os_str, abi_str })
    else
        try std.fmt.allocPrint(allocator, "{s}-{s}-{s}", .{ arch_info.gnu, vendor_str, os_str });
    errdefer allocator.free(gnu_triple);

    const zig_triple = if (zig_abi.len > 0)
        try std.fmt.allocPrint(allocator, "{s}-{s}-{s}", .{ arch_info.zig, zig_os, zig_abi })
    else
        try std.fmt.allocPrint(allocator, "{s}-{s}", .{ arch_info.zig, zig_os });
    errdefer allocator.free(zig_triple);

    return CanonicalTriple{
        .arch = arch_out,
        .vendor = vendor_out,
        .os = os_out,
        .abi = abi_out,
        .gnu_triple = gnu_triple,
        .zig_triple = zig_triple,
    };
}

/// Canonicalize a target specification or shorthand into normalized GNU and Zig target triples.
pub fn canonicalizeTriple(allocator: std.mem.Allocator, input: []const u8) !CanonicalTriple {
    const trimmed = common.trimWhitespace(input);
    if (trimmed.len == 0) return error.InvalidTriple;

    // Single-token shorthands
    if (common.asciiEqlIgnoreCase(trimmed, "mingw64") or common.asciiEqlIgnoreCase(trimmed, "win64")) {
        return buildCanonical(allocator, .{ .gnu = "x86_64", .zig = "x86_64" }, "w64", "mingw32", "gnu", "windows", "gnu");
    }
    if (common.asciiEqlIgnoreCase(trimmed, "mingw32") or common.asciiEqlIgnoreCase(trimmed, "win32")) {
        return buildCanonical(allocator, .{ .gnu = "i686", .zig = "x86" }, "w64", "mingw32", "gnu", "windows", "gnu");
    }
    if (common.asciiEqlIgnoreCase(trimmed, "linux") or common.asciiEqlIgnoreCase(trimmed, "linux-gnu")) {
        return buildCanonical(allocator, .{ .gnu = "x86_64", .zig = "x86_64" }, "pc", "linux", "gnu", "linux", "gnu");
    }
    if (common.asciiEqlIgnoreCase(trimmed, "linux-musl")) {
        return buildCanonical(allocator, .{ .gnu = "x86_64", .zig = "x86_64" }, "pc", "linux", "musl", "linux", "musl");
    }
    if (common.asciiEqlIgnoreCase(trimmed, "darwin") or common.asciiEqlIgnoreCase(trimmed, "macos")) {
        return buildCanonical(allocator, .{ .gnu = "x86_64", .zig = "x86_64" }, "apple", "darwin", "", "macos", "");
    }
    if (common.asciiEqlIgnoreCase(trimmed, "freebsd")) {
        return buildCanonical(allocator, .{ .gnu = "x86_64", .zig = "x86_64" }, "unknown", "freebsd", "", "freebsd", "");
    }
    if (common.asciiEqlIgnoreCase(trimmed, "android")) {
        return buildCanonical(allocator, .{ .gnu = "aarch64", .zig = "aarch64" }, "unknown", "linux", "android", "linux", "android");
    }

    var parts: [6][]const u8 = undefined;
    var count: usize = 0;
    var iter = std.mem.splitScalar(u8, trimmed, '-');
    while (iter.next()) |part| {
        if (part.len == 0) return error.InvalidTriple;
        if (count >= parts.len) return error.InvalidTriple;
        parts[count] = part;
        count += 1;
    }

    if (count < 2) return error.InvalidTriple;

    // Handle "x86-64-..." split across first two tokens
    var arch_opt: ?ArchInfo = null;
    var idx: usize = 0;
    if (count >= 3 and common.asciiEqlIgnoreCase(parts[0], "x86") and std.mem.eql(u8, parts[1], "64")) {
        arch_opt = .{ .gnu = "x86_64", .zig = "x86_64" };
        idx = 2;
    } else {
        arch_opt = normalizeArch(parts[0]);
        idx = 1;
    }

    const arch_info = arch_opt orelse return error.UnsupportedArch;
    if (idx >= count) return error.InvalidTriple;

    var vendor_opt: ?[]const u8 = null;
    if (idx + 1 < count and isKnownVendor(parts[idx])) {
        vendor_opt = parts[idx];
        idx += 1;
    }

    const os_tok = parts[idx];
    const abi_tok: ?[]const u8 = if (idx + 1 < count) parts[idx + 1] else null;
    if (idx + 2 < count) return error.InvalidTriple;

    const is_x86 = std.mem.eql(u8, arch_info.gnu, "x86_64") or std.mem.eql(u8, arch_info.gnu, "i686");

    // Windows / MinGW family
    if (common.asciiEqlIgnoreCase(os_tok, "mingw64") or common.asciiEqlIgnoreCase(os_tok, "win64")) {
        return buildCanonical(allocator, .{ .gnu = "x86_64", .zig = "x86_64" }, "w64", "mingw32", "gnu", "windows", "gnu");
    }
    if (common.asciiEqlIgnoreCase(os_tok, "mingw32") or
        common.asciiEqlIgnoreCase(os_tok, "mingw") or
        common.asciiEqlIgnoreCase(os_tok, "win32"))
    {
        return buildCanonical(allocator, arch_info, "w64", "mingw32", "gnu", "windows", "gnu");
    }
    if (common.asciiEqlIgnoreCase(os_tok, "windows")) {
        if (abi_tok) |abi_raw| {
            if (common.asciiEqlIgnoreCase(abi_raw, "msvc")) {
                return buildCanonical(allocator, arch_info, "pc", "windows", "msvc", "windows", "msvc");
            }
            if (common.asciiEqlIgnoreCase(abi_raw, "gnu") or common.asciiEqlIgnoreCase(abi_raw, "mingw")) {
                return buildCanonical(allocator, arch_info, "w64", "mingw32", "gnu", "windows", "gnu");
            }
            return error.UnsupportedAbi;
        }
        return buildCanonical(allocator, arch_info, "w64", "mingw32", "gnu", "windows", "gnu");
    }

    // Darwin / macOS
    if (common.asciiStartsWithIgnoreCase(os_tok, "darwin") or
        common.asciiStartsWithIgnoreCase(os_tok, "macos") or
        common.asciiStartsWithIgnoreCase(os_tok, "macosx"))
    {
        return buildCanonical(allocator, arch_info, "apple", "darwin", "", "macos", "");
    }

    // Linux
    if (common.asciiEqlIgnoreCase(os_tok, "linux")) {
        const vendor_str = if (vendor_opt) |v|
            (if (common.asciiEqlIgnoreCase(v, "pc")) "pc" else "unknown")
        else if (is_x86)
            "pc"
        else
            "unknown";

        if (abi_tok) |abi_raw| {
            if (common.asciiEqlIgnoreCase(abi_raw, "gnu")) {
                return buildCanonical(allocator, arch_info, vendor_str, "linux", "gnu", "linux", "gnu");
            }
            if (common.asciiEqlIgnoreCase(abi_raw, "musl")) {
                return buildCanonical(allocator, arch_info, vendor_str, "linux", "musl", "linux", "musl");
            }
            if (common.asciiEqlIgnoreCase(abi_raw, "android") or common.asciiEqlIgnoreCase(abi_raw, "androideabi")) {
                return buildCanonical(allocator, arch_info, vendor_str, "linux", "android", "linux", "android");
            }
            if (common.asciiEqlIgnoreCase(abi_raw, "gnueabihf")) {
                return buildCanonical(allocator, arch_info, vendor_str, "linux", "gnueabihf", "linux", "gnueabihf");
            }
            if (common.asciiEqlIgnoreCase(abi_raw, "gnueabi")) {
                return buildCanonical(allocator, arch_info, vendor_str, "linux", "gnueabi", "linux", "gnueabi");
            }
            return error.UnsupportedAbi;
        }
        const default_abi: []const u8 = if (std.mem.eql(u8, arch_info.gnu, "arm")) "gnueabihf" else "gnu";
        return buildCanonical(allocator, arch_info, vendor_str, "linux", default_abi, "linux", default_abi);
    }

    // Android shorthand (<arch>-android)
    if (common.asciiStartsWithIgnoreCase(os_tok, "android")) {
        return buildCanonical(allocator, arch_info, "unknown", "linux", "android", "linux", "android");
    }

    // FreeBSD / OpenBSD / NetBSD
    if (common.asciiStartsWithIgnoreCase(os_tok, "freebsd")) {
        return buildCanonical(allocator, arch_info, "unknown", "freebsd", "", "freebsd", "");
    }
    if (common.asciiStartsWithIgnoreCase(os_tok, "openbsd")) {
        return buildCanonical(allocator, arch_info, "unknown", "openbsd", "", "openbsd", "");
    }
    if (common.asciiStartsWithIgnoreCase(os_tok, "netbsd")) {
        return buildCanonical(allocator, arch_info, "unknown", "netbsd", "", "netbsd", "");
    }

    return error.UnsupportedOs;
}

fn printHelp() void {
    common.writeFd(1,
        \\Usage: vodka-triple [OPTION] [TRIPLE]
        \\Detect the host target triple or canonicalize GNU/Zig target triples.
        \\
        \\  -g, --guess           detect and print the host GNU target triple
        \\  -s, --sub <triple>    canonicalize <triple> and print GNU triple
        \\  -z, --zig <triple>    canonicalize <triple> and print Zig triple
        \\  -v, --version         display version information and exit
        \\  -h, --help            display this help message and exit
        \\
    );
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    if (raw_args.len <= 1) {
        const host = guessHostTriple(allocator) catch {
            common.writeFd(2, "vodka-triple: failed to detect host triple\n");
            return 1;
        };
        defer allocator.free(host);
        common.writeFd(1, host);
        common.writeFd(1, "\n");
        return 0;
    }

    const Mode = enum { guess, sub, zig };
    var mode: ?Mode = null;
    var target_arg: ?[]const u8 = null;

    var i: usize = 1;
    while (i < raw_args.len) : (i += 1) {
        const arg = std.mem.span(raw_args[i]);
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            printHelp();
            return 0;
        } else if (std.mem.eql(u8, arg, "-v") or std.mem.eql(u8, arg, "--version")) {
            common.writeFd(1, "vodka-triple " ++ VERSION ++ "\n");
            return 0;
        } else if (std.mem.eql(u8, arg, "-g") or std.mem.eql(u8, arg, "--guess")) {
            mode = .guess;
        } else if (std.mem.eql(u8, arg, "-s") or std.mem.eql(u8, arg, "--sub")) {
            mode = .sub;
            if (i + 1 < raw_args.len) {
                i += 1;
                target_arg = std.mem.span(raw_args[i]);
            }
        } else if (std.mem.eql(u8, arg, "-z") or std.mem.eql(u8, arg, "--zig")) {
            mode = .zig;
            if (i + 1 < raw_args.len) {
                i += 1;
                target_arg = std.mem.span(raw_args[i]);
            }
        } else if (arg.len > 0 and arg[0] != '-') {
            target_arg = arg;
            if (mode == null) mode = .sub;
        } else {
            common.writeFd(2, "vodka-triple: unknown option\n");
            return 2;
        }
    }

    const active_mode = mode orelse .guess;
    switch (active_mode) {
        .guess => {
            const host = guessHostTriple(allocator) catch {
                common.writeFd(2, "vodka-triple: failed to detect host triple\n");
                return 1;
            };
            defer allocator.free(host);
            common.writeFd(1, host);
            common.writeFd(1, "\n");
            return 0;
        },
        .sub, .zig => {
            const input = target_arg orelse {
                common.writeFd(2, "vodka-triple: missing target triple argument\n");
                return 2;
            };
            var triple = canonicalizeTriple(allocator, input) catch {
                common.writeFd(2, "vodka-triple: unsupported or invalid target triple\n");
                return 1;
            };
            defer triple.deinit(allocator);
            common.writeFd(1, if (active_mode == .sub) triple.gnu_triple else triple.zig_triple);
            common.writeFd(1, "\n");
            return 0;
        },
    }
}

test "probeCpu executes cleanly and returns valid vendor on x86_64" {
    const info = probeCpu();
    if (builtin.cpu.arch == .x86_64) {
        try std.testing.expectEqual(@as(usize, 12), info.vendor_len);
        try std.testing.expect(info.max_leaf > 0);
        try std.testing.expect(info.long_mode);
    }
}

test "guessHostTriple detects valid host triple" {
    const allocator = std.testing.allocator;
    const host = try guessHostTriple(allocator);
    defer allocator.free(host);

    try std.testing.expect(host.len > 0);
    var canonical = try canonicalizeTriple(allocator, host);
    defer canonical.deinit(allocator);
    try std.testing.expect(canonical.gnu_triple.len > 0);
    try std.testing.expect(canonical.zig_triple.len > 0);
}

test "canonicalizeTriple handles aliases across GNU and Zig formats" {
    const allocator = std.testing.allocator;

    const Case = struct {
        input: []const u8,
        gnu: []const u8,
        zig: []const u8,
    };

    const cases = [_]Case{
        .{ .input = "mingw64", .gnu = "x86_64-w64-mingw32", .zig = "x86_64-windows-gnu" },
        .{ .input = "win64", .gnu = "x86_64-w64-mingw32", .zig = "x86_64-windows-gnu" },
        .{ .input = "mingw32", .gnu = "i686-w64-mingw32", .zig = "x86-windows-gnu" },
        .{ .input = "win32", .gnu = "i686-w64-mingw32", .zig = "x86-windows-gnu" },
        .{ .input = "amd64-linux-gnu", .gnu = "x86_64-pc-linux-gnu", .zig = "x86_64-linux-gnu" },
        .{ .input = "x64-linux-musl", .gnu = "x86_64-pc-linux-musl", .zig = "x86_64-linux-musl" },
        .{ .input = "i386-pc-linux-gnu", .gnu = "i686-pc-linux-gnu", .zig = "x86-linux-gnu" },
        .{ .input = "x86-windows-gnu", .gnu = "i686-w64-mingw32", .zig = "x86-windows-gnu" },
        .{ .input = "x86_64-windows-msvc", .gnu = "x86_64-pc-windows-msvc", .zig = "x86_64-windows-msvc" },
        .{ .input = "arm64-macos", .gnu = "aarch64-apple-darwin", .zig = "aarch64-macos" },
        .{ .input = "x86_64-apple-darwin23.1", .gnu = "x86_64-apple-darwin", .zig = "x86_64-macos" },
        .{ .input = "aarch64-linux", .gnu = "aarch64-unknown-linux-gnu", .zig = "aarch64-linux-gnu" },
        .{ .input = "aarch64-android", .gnu = "aarch64-unknown-linux-android", .zig = "aarch64-linux-android" },
        .{ .input = "x86_64-freebsd14", .gnu = "x86_64-unknown-freebsd", .zig = "x86_64-freebsd" },
        .{ .input = "x86-64-linux-gnu", .gnu = "x86_64-pc-linux-gnu", .zig = "x86_64-linux-gnu" },
    };

    for (cases) |tc| {
        var res = try canonicalizeTriple(allocator, tc.input);
        defer res.deinit(allocator);
        try std.testing.expectEqualStrings(tc.gnu, res.gnu_triple);
        try std.testing.expectEqualStrings(tc.zig, res.zig_triple);
    }

    try std.testing.expectError(error.InvalidTriple, canonicalizeTriple(allocator, ""));
    try std.testing.expectError(error.UnsupportedArch, canonicalizeTriple(allocator, "sparc99-linux-gnu"));
    try std.testing.expectError(error.UnsupportedOs, canonicalizeTriple(allocator, "x86_64-plan9"));
}
