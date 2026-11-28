// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka CI matrix verifier, cross-target build planner, SHA-256 artifact
// hasher, GitHub Actions workflow emitter, and Containerfile generator.

const std = @import("std");

pub const ZIG_VERSION = "0.17.1";

const O_RDONLY: c_int = 0;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

pub const BuildCategory = enum {
    host_linux,
    linux_multiarch,
    windows_pe_dll,
    darwin_macho,
    unit_tests,

    pub fn label(self: BuildCategory) []const u8 {
        return switch (self) {
            .host_linux => "host-linux",
            .linux_multiarch => "linux-multiarch",
            .windows_pe_dll => "windows-pe-dll",
            .darwin_macho => "darwin-macho",
            .unit_tests => "unit-tests",
        };
    }
};

pub const MatrixJob = struct {
    id: []const u8,
    category: BuildCategory,
    target_triple: []const u8,
    optimize_mode: []const u8,
    build_cmd: []const u8,
    description: []const u8,
};

pub const ReleaseBundleSpec = struct {
    name: []const u8,
    target_triple: []const u8,
    archive_format: []const u8,
    checksum_file: []const u8,
    artifacts: []const []const u8,
};

pub const VODKA_CI_MATRIX = [_]MatrixJob{
    .{
        .id = "host-linux-x86_64",
        .category = .host_linux,
        .target_triple = "x86_64-linux-gnu",
        .optimize_mode = "ReleaseSafe",
        .build_cmd = "zig build -Doptimize=ReleaseSafe -Dglibc-compat=true",
        .description = "Host Linux x86_64 full Vodka runtime, CLI, and native toolchain (glibc 2.31 compat)",
    },
    .{
        .id = "linux-loader-x86_64",
        .category = .linux_multiarch,
        .target_triple = "x86_64-linux-gnu",
        .optimize_mode = "ReleaseSafe",
        .build_cmd = "zig build -Dtarget=x86_64-linux-gnu -Doptimize=ReleaseSafe -Dglibc-compat=true -Dmulti-arch=true",
        .description = "Linux x86_64 loader and freestanding preloader",
    },
    .{
        .id = "linux-loader-i386",
        .category = .linux_multiarch,
        .target_triple = "i386-linux-gnu",
        .optimize_mode = "ReleaseSafe",
        .build_cmd = "zig build -Dtarget=i386-linux-gnu -Doptimize=ReleaseSafe -Dglibc-compat=true -Dmulti-arch=true",
        .description = "Linux i386 32-bit loader and freestanding preloader",
    },
    .{
        .id = "linux-loader-aarch64",
        .category = .linux_multiarch,
        .target_triple = "aarch64-linux-gnu",
        .optimize_mode = "ReleaseSafe",
        .build_cmd = "zig build -Dtarget=aarch64-linux-gnu -Doptimize=ReleaseSafe -Dglibc-compat=true -Dmulti-arch=true",
        .description = "Linux aarch64 loader and freestanding preloader",
    },
    .{
        .id = "pe-dll-x86_64",
        .category = .windows_pe_dll,
        .target_triple = "x86_64-windows-gnu",
        .optimize_mode = "ReleaseSafe",
        .build_cmd = "zig build -Doptimize=ReleaseSafe -Dwith-pe-dlls=true",
        .description = "Windows x86_64 PE64 system DLL cross-compile suite",
    },
    .{
        .id = "pe-dll-i386",
        .category = .windows_pe_dll,
        .target_triple = "i386-windows-gnu",
        .optimize_mode = "ReleaseSafe",
        .build_cmd = "zig build -Doptimize=ReleaseSafe -Dwith-pe-dlls=true",
        .description = "Windows i386 PE32 system DLL cross-compile suite",
    },
    .{
        .id = "pe-dll-aarch64",
        .category = .windows_pe_dll,
        .target_triple = "aarch64-windows-gnu",
        .optimize_mode = "ReleaseSafe",
        .build_cmd = "zig build -Doptimize=ReleaseSafe -Dwith-pe-dlls=true",
        .description = "Windows aarch64 PE64 system DLL cross-compile suite",
    },
    .{
        .id = "darwin-macho-x86_64",
        .category = .darwin_macho,
        .target_triple = "x86_64-macos-none",
        .optimize_mode = "ReleaseSafe",
        .build_cmd = "zig build-obj -target x86_64-macos-none -OReleaseSafe vodka/src/loader/preloader_darwin.zig",
        .description = "Darwin x86_64 Mach-O preloader cross-compilation check",
    },
    .{
        .id = "darwin-macho-aarch64",
        .category = .darwin_macho,
        .target_triple = "aarch64-macos-none",
        .optimize_mode = "ReleaseSafe",
        .build_cmd = "zig build-obj -target aarch64-macos-none -OReleaseSafe vodka/src/loader/preloader_darwin.zig",
        .description = "Darwin aarch64 Mach-O preloader cross-compilation check",
    },
    .{
        .id = "unit-tests",
        .category = .unit_tests,
        .target_triple = "native",
        .optimize_mode = "Debug",
        .build_cmd = "zig build test",
        .description = "Full Vodka unit and tool integration test suite",
    },
};

const LINUX_X86_64_ARTIFACTS = [_][]const u8{
    "bin/vodka",
    "bin/vodka64",
    "bin/vodka-loader",
    "bin/vodka-preloader",
    "bin/vodka64-preloader",
    "bin/vodka-dbg",
    "bin/vodka-ci",
    "lib/vodka/x86_64-unix/",
    "lib/vodka/i386-unix/",
    "lib/vodka/aarch64-unix/",
    "lib/vodka/x86_64-windows/",
    "lib/vodka/i386-windows/",
    "lib/vodka/aarch64-windows/",
    "share/vodka/vodka.inf",
};

const LINUX_AARCH64_ARTIFACTS = [_][]const u8{
    "bin/vodka",
    "bin/vodka64",
    "bin/vodka-loader",
    "bin/vodka-preloader",
    "lib/vodka/aarch64-unix/",
    "lib/vodka/aarch64-windows/",
    "share/vodka/vodka.inf",
};

pub const VODKA_RELEASE_BUNDLES = [_]ReleaseBundleSpec{
    .{
        .name = "vodka-linux-x86_64.tar.zst",
        .target_triple = "x86_64-linux-gnu",
        .archive_format = "tar.zst",
        .checksum_file = "SHA256SUMS",
        .artifacts = &LINUX_X86_64_ARTIFACTS,
    },
    .{
        .name = "vodka-linux-aarch64.tar.zst",
        .target_triple = "aarch64-linux-gnu",
        .archive_format = "tar.zst",
        .checksum_file = "SHA256SUMS",
        .artifacts = &LINUX_AARCH64_ARTIFACTS,
    },
};

const HEX_LOWER = "0123456789abcdef";

fn digestToHex(digest: [32]u8) [64]u8 {
    var out: [64]u8 = undefined;
    for (digest, 0..) |b, idx| {
        out[idx * 2] = HEX_LOWER[b >> 4];
        out[idx * 2 + 1] = HEX_LOWER[b & 0x0F];
    }
    return out;
}

/// Computes the lowercase 64-character hexadecimal SHA-256 digest of `data`.
pub fn sha256Hex(data: []const u8) [64]u8 {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(data, &digest, .{});
    return digestToHex(digest);
}

/// Streams a file from disk via POSIX I/O and returns its lowercase SHA-256 hex digest.
pub fn sha256FileHex(allocator: std.mem.Allocator, path: []const u8) ![64]u8 {
    const pz = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(pz);

    const fd = open(pz.ptr, O_RDONLY);
    if (fd < 0) return error.FileOpenFailed;
    defer _ = close(fd);

    var hasher = std.crypto.hash.sha2.Sha256.init(.{});
    var buf: [16384]u8 = undefined;
    while (true) {
        const n = read(fd, &buf, buf.len);
        if (n < 0) return error.FileReadFailed;
        if (n == 0) break;
        hasher.update(buf[0..@intCast(n)]);
    }

    var digest: [32]u8 = undefined;
    hasher.final(&digest);
    return digestToHex(digest);
}

/// Validates that the declared CI matrix contains all required Vodka targets and test stages.
pub fn verifyMatrix() !void {
    var has_host = false;
    var has_linux_x64 = false;
    var has_linux_i386 = false;
    var has_linux_arm64 = false;
    var has_win_x64 = false;
    var has_win_i386 = false;
    var has_win_arm64 = false;
    var has_mac_x64 = false;
    var has_mac_arm64 = false;
    var has_tests = false;

    for (VODKA_CI_MATRIX) |job| {
        if (job.id.len == 0 or job.build_cmd.len == 0) return error.InvalidMatrixJob;
        if (job.category == .host_linux and std.mem.eql(u8, job.target_triple, "x86_64-linux-gnu")) has_host = true;
        if (job.category == .linux_multiarch and std.mem.eql(u8, job.target_triple, "x86_64-linux-gnu")) has_linux_x64 = true;
        if (job.category == .linux_multiarch and std.mem.eql(u8, job.target_triple, "i386-linux-gnu")) has_linux_i386 = true;
        if (job.category == .linux_multiarch and std.mem.eql(u8, job.target_triple, "aarch64-linux-gnu")) has_linux_arm64 = true;
        if (job.category == .windows_pe_dll and std.mem.eql(u8, job.target_triple, "x86_64-windows-gnu")) has_win_x64 = true;
        if (job.category == .windows_pe_dll and std.mem.eql(u8, job.target_triple, "i386-windows-gnu")) has_win_i386 = true;
        if (job.category == .windows_pe_dll and std.mem.eql(u8, job.target_triple, "aarch64-windows-gnu")) has_win_arm64 = true;
        if (job.category == .darwin_macho and std.mem.eql(u8, job.target_triple, "x86_64-macos-none")) has_mac_x64 = true;
        if (job.category == .darwin_macho and std.mem.eql(u8, job.target_triple, "aarch64-macos-none")) has_mac_arm64 = true;
        if (job.category == .unit_tests) has_tests = true;
    }

    if (!(has_host and has_linux_x64 and has_linux_i386 and has_linux_arm64 and
        has_win_x64 and has_win_i386 and has_win_arm64 and
        has_mac_x64 and has_mac_arm64 and has_tests))
    {
        return error.IncompleteCiMatrix;
    }

    if (VODKA_RELEASE_BUNDLES.len == 0) return error.MissingReleaseBundles;
}

/// Formats a human-readable summary of the full Vodka CI matrix and release bundles.
pub fn formatMatrixSummary(allocator: std.mem.Allocator) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try out.appendSlice(allocator, "Vodka CI Build & Verification Matrix (Zig " ++ ZIG_VERSION ++ ")\n");
    try out.appendSlice(allocator, "=====================================================\n");

    for (VODKA_CI_MATRIX) |job| {
        const line = try std.fmt.allocPrint(
            allocator,
            "- [{s}] {s}\n    target:   {s} ({s})\n    command:  {s}\n    purpose:  {s}\n",
            .{ job.category.label(), job.id, job.target_triple, job.optimize_mode, job.build_cmd, job.description },
        );
        defer allocator.free(line);
        try out.appendSlice(allocator, line);
    }

    try out.appendSlice(allocator, "\nRelease Bundle Manifest\n");
    try out.appendSlice(allocator, "-----------------------\n");
    for (VODKA_RELEASE_BUNDLES) |bundle| {
        const hdr = try std.fmt.allocPrint(
            allocator,
            "- {s} (target={s}, format={s}, checksums={s})\n",
            .{ bundle.name, bundle.target_triple, bundle.archive_format, bundle.checksum_file },
        );
        defer allocator.free(hdr);
        try out.appendSlice(allocator, hdr);
        for (bundle.artifacts) |art| {
            const item = try std.fmt.allocPrint(allocator, "    * {s}\n", .{art});
            defer allocator.free(item);
            try out.appendSlice(allocator, item);
        }
    }

    return try out.toOwnedSlice(allocator);
}

/// Emits an idiomatic GitHub Actions workflow YAML (`.github/workflows/ci.yml`) for Zig 0.17.1.
pub fn emitGithubActionsYaml(allocator: std.mem.Allocator) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try out.appendSlice(allocator,
        \\# Generated by vodka-ci (Zig 0.17.1 CI pipeline)
        \\name: Vodka CI
        \\
        \\on:
        \\  push:
        \\    branches: [ main ]
        \\    tags: [ 'v*' ]
        \\  pull_request:
        \\    branches: [ main ]
        \\
        \\concurrency:
        \\  group: vodka-ci-${{ github.ref }}
        \\  cancel-in-progress: true
        \\
        \\env:
        \\  ZIG_VERSION: "0.17.1"
        \\
        \\jobs:
        \\  host-build-and-test:
        \\    name: Host Linux x86_64 (ReleaseSafe + glibc-compat + tests)
        \\    runs-on: ubuntu-24.04
        \\    steps:
        \\      - uses: actions/checkout@v4
        \\      - name: Install system headers (Vulkan, Wayland, PipeWire)
        \\        run: |
        \\          sudo apt-get update
        \\          sudo apt-get install -y --no-install-recommends \
        \\            libvulkan-dev libwayland-dev wayland-protocols \
        \\            libpipewire-0.3-dev libxkbcommon-dev pkg-config zstd
        \\      - name: Install Zig 0.17.1
        \\        uses: mlugg/setup-zig@v2
        \\        with:
        \\          version: ${{ env.ZIG_VERSION }}
        \\      - name: Build Host Linux x86_64 + Multi-Arch Loaders & PE DLLs
        \\        run: |
        \\          zig build -Doptimize=ReleaseSafe -Dglibc-compat=true -Dmulti-arch=true -Dwith-pe-dlls=true
        \\      - name: Run Unit Test Suite
        \\        run: zig build test
        \\      - name: Run Native Tool Self-Tests
        \\        run: |
        \\          ./zig-out/bin/vodka-dbg --selftest
        \\          ./zig-out/bin/vodka-ci --selftest
        \\
        \\  linux-multiarch:
        \\    name: Linux Multi-Arch (${{ matrix.target }})
        \\    runs-on: ubuntu-24.04
        \\    strategy:
        \\      fail-fast: false
        \\      matrix:
        \\        target:
        \\          - x86_64-linux-gnu
        \\          - i386-linux-gnu
        \\          - aarch64-linux-gnu
        \\    steps:
        \\      - uses: actions/checkout@v4
        \\      - name: Install Zig 0.17.1
        \\        uses: mlugg/setup-zig@v2
        \\        with:
        \\          version: ${{ env.ZIG_VERSION }}
        \\      - name: Cross-Compile Linux Target
        \\        run: |
        \\          zig build -Dtarget=${{ matrix.target }} -Doptimize=ReleaseSafe -Dglibc-compat=true -Dmulti-arch=true
        \\
        \\  windows-pe-dlls:
        \\    name: Windows PE DLLs (${{ matrix.target }})
        \\    runs-on: ubuntu-24.04
        \\    strategy:
        \\      fail-fast: false
        \\      matrix:
        \\        target:
        \\          - x86_64-windows-gnu
        \\          - i386-windows-gnu
        \\          - aarch64-windows-gnu
        \\    steps:
        \\      - uses: actions/checkout@v4
        \\      - name: Install Zig 0.17.1
        \\        uses: mlugg/setup-zig@v2
        \\        with:
        \\          version: ${{ env.ZIG_VERSION }}
        \\      - name: Verify PE DLL Cross-Compilation
        \\        run: |
        \\          zig build -Doptimize=ReleaseSafe -Dwith-pe-dlls=true
        \\
        \\  darwin-macho-check:
        \\    name: Darwin Mach-O Preloader (${{ matrix.target }})
        \\    runs-on: ubuntu-24.04
        \\    strategy:
        \\      fail-fast: false
        \\      matrix:
        \\        target:
        \\          - x86_64-macos-none
        \\          - aarch64-macos-none
        \\    steps:
        \\      - uses: actions/checkout@v4
        \\      - name: Install Zig 0.17.1
        \\        uses: mlugg/setup-zig@v2
        \\        with:
        \\          version: ${{ env.ZIG_VERSION }}
        \\      - name: Cross-Check Darwin Mach-O Preloader
        \\        run: |
        \\          zig build-obj -target ${{ matrix.target }} -OReleaseSafe vodka/src/loader/preloader_darwin.zig
        \\
        \\  release-bundle:
        \\    name: Package Release Bundle & SHA-256 Manifest
        \\    needs: [ host-build-and-test, linux-multiarch, windows-pe-dlls, darwin-macho-check ]
        \\    if: startsWith(github.ref, 'refs/tags/v')
        \\    runs-on: ubuntu-24.04
        \\    steps:
        \\      - uses: actions/checkout@v4
        \\      - name: Install Zig 0.17.1
        \\        uses: mlugg/setup-zig@v2
        \\        with:
        \\          version: ${{ env.ZIG_VERSION }}
        \\      - name: Build Release Artifacts
        \\        run: |
        \\          zig build -Doptimize=ReleaseSafe -Dglibc-compat=true -Dmulti-arch=true -Dwith-pe-dlls=true
        \\      - name: Create Compressed Archive & SHA256SUMS
        \\        run: |
        \\          tar --zstd -cf vodka-linux-x86_64.tar.zst -C zig-out .
        \\          ./zig-out/bin/vodka-ci sha256 vodka-linux-x86_64.tar.zst > SHA256SUMS
        \\      - uses: actions/upload-artifact@v4
        \\        with:
        \\          name: vodka-release-linux-x86_64
        \\          path: |
        \\            vodka-linux-x86_64.tar.zst
        \\            SHA256SUMS
        \\
    );

    return try out.toOwnedSlice(allocator);
}

/// Emits a minimal reproducible Linux build Containerfile with Zig 0.17.1 and
/// Vulkan, Wayland, and PipeWire development headers.
pub fn emitContainerfile(allocator: std.mem.Allocator) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try out.appendSlice(allocator,
        \\# Generated by vodka-ci — Minimal reproducible Vodka Linux build container
        \\FROM debian:bookworm-slim
        \\
        \\ARG ZIG_VERSION=0.17.1
        \\ARG ZIG_ARCH=x86_64
        \\
        \\ENV DEBIAN_FRONTEND=noninteractive
        \\ENV PATH="/opt/zig:${PATH}"
        \\
        \\RUN apt-get update && apt-get install -y --no-install-recommends \
        \\        ca-certificates \
        \\        curl \
        \\        git \
        \\        xz-utils \
        \\        zstd \
        \\        pkg-config \
        \\        libvulkan-dev \
        \\        libwayland-dev \
        \\        wayland-protocols \
        \\        libpipewire-0.3-dev \
        \\        libxkbcommon-dev \
        \\        libdrm-dev \
        \\    && rm -rf /var/lib/apt/lists/*
        \\
        \\RUN curl -fsSL "https://ziglang.org/download/${ZIG_VERSION}/zig-linux-${ZIG_ARCH}-${ZIG_VERSION}.tar.xz" \
        \\        -o /tmp/zig.tar.xz \
        \\    && mkdir -p /opt/zig \
        \\    && tar -xJf /tmp/zig.tar.xz -C /opt/zig --strip-components=1 \
        \\    && rm -f /tmp/zig.tar.xz \
        \\    && zig version
        \\
        \\WORKDIR /src/vodka
        \\CMD ["zig", "build", "-Doptimize=ReleaseSafe", "-Dglibc-compat=true"]
        \\
    );

    return try out.toOwnedSlice(allocator);
}

/// Runs internal self-verification of matrix integrity, SHA-256 vectors, and emitters.
pub fn runSelfTest(allocator: std.mem.Allocator) !void {
    try verifyMatrix();

    // Known NIST FIPS 180-4 SHA-256 test vectors
    const empty_hash = sha256Hex("");
    if (!std.mem.eql(u8, &empty_hash, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")) {
        return error.Sha256VectorFailed;
    }
    const abc_hash = sha256Hex("abc");
    if (!std.mem.eql(u8, &abc_hash, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")) {
        return error.Sha256VectorFailed;
    }

    const wf = try emitGithubActionsYaml(allocator);
    defer allocator.free(wf);
    if (std.mem.indexOf(u8, wf, "0.17.1") == null) return error.WorkflowEmitFailed;

    const cf = try emitContainerfile(allocator);
    defer allocator.free(cf);
    if (std.mem.indexOf(u8, cf, "libpipewire-0.3-dev") == null) return error.ContainerfileEmitFailed;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "CI matrix verification covers all required Linux, Windows PE, Darwin, and test jobs" {
    try verifyMatrix();

    const allocator = std.testing.allocator;
    const summary = try formatMatrixSummary(allocator);
    defer allocator.free(summary);

    try std.testing.expect(std.mem.indexOf(u8, summary, "x86_64-linux-gnu") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "i386-linux-gnu") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "aarch64-linux-gnu") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "x86_64-windows-gnu") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "i386-windows-gnu") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "aarch64-windows-gnu") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "x86_64-macos-none") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "aarch64-macos-none") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "zig build test") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "vodka-linux-x86_64.tar.zst") != null);
}

test "emitGithubActionsYaml and emitContainerfile produce valid Zig 0.17.1 definitions" {
    const allocator = std.testing.allocator;

    const yaml = try emitGithubActionsYaml(allocator);
    defer allocator.free(yaml);
    try std.testing.expect(std.mem.indexOf(u8, yaml, "ZIG_VERSION: \"0.17.1\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, yaml, "-Dglibc-compat=true") != null);
    try std.testing.expect(std.mem.indexOf(u8, yaml, "x86_64-macos-none") != null);
    try std.testing.expect(std.mem.indexOf(u8, yaml, "aarch64-macos-none") != null);
    try std.testing.expect(std.mem.indexOf(u8, yaml, "zig build test") != null);

    const container = try emitContainerfile(allocator);
    defer allocator.free(container);
    try std.testing.expect(std.mem.indexOf(u8, container, "ARG ZIG_VERSION=0.17.1") != null);
    try std.testing.expect(std.mem.indexOf(u8, container, "libvulkan-dev") != null);
    try std.testing.expect(std.mem.indexOf(u8, container, "libwayland-dev") != null);
    try std.testing.expect(std.mem.indexOf(u8, container, "libpipewire-0.3-dev") != null);
}

test "SHA-256 test vectors and selftest pass" {
    try runSelfTest(std.testing.allocator);
}
