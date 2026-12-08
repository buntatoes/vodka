// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka 64-bit native runtime loader (`vodka64`).
// Compiled as a 64-bit PIE executable with `-rdynamic` linking libc + pthread.
// Exports vodka_r_debug / vodka_main_preload_info for vodka-preloader / vodka64-preloader,
// probes 64-bit CPU features via inline assembly, locates libvodka_ntdll.so
// across VODKADLLPATH / executable dir / sibling ../lib / ntdll.so fallback,
// and transfers execution to vodka_main(argc, argv).
// Gear Fifth bootstrap: stretches straight from preloader handoff into 64-bit userland.

const std = @import("std");
const builtin = @import("builtin");

pub const PreloadInfo = extern struct {
    addr: ?*anyopaque,
    size: usize,
};

// Exported global ABI symbols patched in-place by vodka-preloader / vodka64-preloader
// via DT_GNU_HASH / DT_HASH lookup before ld.so transfers control to main.
pub export var vodka_r_debug: ?*anyopaque = null;
pub export var vodka_main_preload_info: ?*const PreloadInfo = null;

const RTLD_NOW: c_int = 2;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn dlerror() ?[*:0]const u8;
extern "c" fn realpath(path: [*:0]const u8, resolved_path: ?[*]u8) ?[*:0]u8;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn pthread_self() usize;
extern "c" fn pthread_detach(thread: usize) c_int;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

const VodkaMainFn = *const fn (argc: c_int, argv: [*]const [*:0]const u8) callconv(.c) void;

// ============================================================================
// Inline assembly 64-bit CPU capability probe
// ============================================================================

pub const Cpu64Info = struct {
    arch_name: []const u8,
    vendor: [12]u8 = @splat(0),
    vendor_len: usize = 0,
    long_mode: bool = false,
    has_sse: bool = false,
    has_sse2: bool = false,
    has_avx: bool = false,
    has_aes: bool = false,
    has_neon: bool = false,
    max_basic_leaf: u32 = 0,
    midr_el1: u64 = 0,

    pub fn vendorSlice(self: *const Cpu64Info) []const u8 {
        return self.vendor[0..self.vendor_len];
    }
};

const CpuidRegs = struct {
    eax: u32,
    ebx: u32,
    ecx: u32,
    edx: u32,
};

fn cpuid64(leaf: u32, subleaf: u32) CpuidRegs {
    if (comptime builtin.cpu.arch != .x86_64) unreachable;
    var eax: u32 = undefined;
    var ebx: u32 = undefined;
    var ecx: u32 = undefined;
    var edx: u32 = undefined;
    asm volatile ("cpuid"
        : [out_a] "={eax}" (eax),
          [out_b] "={ebx}" (ebx),
          [out_c] "={ecx}" (ecx),
          [out_d] "={edx}" (edx),
        : [in_a] "{eax}" (leaf),
          [in_c] "{ecx}" (subleaf),
    );
    return .{ .eax = eax, .ebx = ebx, .ecx = ecx, .edx = edx };
}

pub fn probeCpu64() Cpu64Info {
    var info = Cpu64Info{
        .arch_name = @tagName(builtin.cpu.arch),
    };

    switch (builtin.cpu.arch) {
        .x86_64 => {
            const leaf0 = cpuid64(0, 0);
            info.max_basic_leaf = leaf0.eax;
            std.mem.writeInt(u32, info.vendor[0..4], leaf0.ebx, .little);
            std.mem.writeInt(u32, info.vendor[4..8], leaf0.edx, .little);
            std.mem.writeInt(u32, info.vendor[8..12], leaf0.ecx, .little);
            info.vendor_len = 12;

            if (leaf0.eax >= 1) {
                const leaf1 = cpuid64(1, 0);
                info.has_sse = (leaf1.edx & (@as(u32, 1) << 25)) != 0;
                info.has_sse2 = (leaf1.edx & (@as(u32, 1) << 26)) != 0;
                info.has_aes = (leaf1.ecx & (@as(u32, 1) << 25)) != 0;
                info.has_avx = (leaf1.ecx & (@as(u32, 1) << 28)) != 0;
            }

            const ext0 = cpuid64(0x80000000, 0);
            if (ext0.eax >= 0x80000001) {
                const ext1 = cpuid64(0x80000001, 0);
                info.long_mode = (ext1.edx & (@as(u32, 1) << 29)) != 0;
            }
        },
        .aarch64 => {
            const midr = asm volatile ("mrs %[val], midr_el1"
                : [val] "=r" (-> u64),
            );
            const isar0 = asm volatile ("mrs %[val], id_aa64isar0_el1"
                : [val] "=r" (-> u64),
            );
            const tag = "ARM64";
            @memcpy(info.vendor[0..tag.len], tag);
            info.vendor_len = tag.len;
            info.long_mode = true;
            info.has_neon = true;
            info.has_aes = ((isar0 >> 4) & 0xf) >= 1;
            info.midr_el1 = midr;
        },
        else => {
            const tag = "Generic";
            @memcpy(info.vendor[0..tag.len], tag);
            info.vendor_len = tag.len;
            info.long_mode = (@sizeOf(usize) == 8);
        },
    }

    return info;
}

// ============================================================================
// Path resolution and multi-layout libvodka_ntdll.so discovery
// ============================================================================

pub fn removeTail(allocator: std.mem.Allocator, str: []const u8, tail: []const u8) !?[]u8 {
    if (str.len < tail.len) return null;
    if (!std.mem.endsWith(u8, str, tail)) return null;
    return try allocator.dupe(u8, str[0 .. str.len - tail.len]);
}

pub fn buildPathZ(allocator: std.mem.Allocator, dir: []const u8, name: []const u8) ![:0]u8 {
    if (dir.len == 0) {
        return try allocator.dupeSentinel(u8, name, 0);
    }
    const need_slash = dir[dir.len - 1] != '/';
    const total = dir.len + @as(usize, if (need_slash) 1 else 0) + name.len;
    var buf = try allocator.allocSentinel(u8, total, 0);
    @memcpy(buf[0..dir.len], dir);
    var pos: usize = dir.len;
    if (need_slash) {
        buf[pos] = '/';
        pos += 1;
    }
    @memcpy(buf[pos .. pos + name.len], name);
    return buf;
}

/// Resolve the 64-bit unix library directory from an executable path.
/// Automatically remaps `i386-unix/vodka64*` to `x86_64-unix`.
pub fn resolveDir64FromFullpath(allocator: std.mem.Allocator, fullpath: []const u8) ![]u8 {
    const remap_tails = [_][]const u8{
        "i386-unix/vodka64-preloader",
        "i386-unix/vodka64",
    };
    for (remap_tails) |tail| {
        if (try removeTail(allocator, fullpath, tail)) |prefix| {
            defer allocator.free(prefix);
            const joined = try buildPathZ(allocator, prefix, "x86_64-unix");
            defer allocator.free(joined);
            return try allocator.dupe(u8, joined);
        }
    }

    if (std.mem.lastIndexOfScalar(u8, fullpath, '/')) |idx| {
        const end = if (idx == 0) 1 else idx;
        return try allocator.dupe(u8, fullpath[0..end]);
    }
    return try allocator.dupe(u8, ".");
}

/// Compute sibling `../lib/<lib_name>` path from an executable directory
/// (e.g. `zig-out/bin` -> `zig-out/lib/libvodka_ntdll.so`, `bin` -> `lib/libvodka_ntdll.so`).
pub fn computeSiblingLibPath(allocator: std.mem.Allocator, dir: []const u8, lib_name: []const u8) ![:0]u8 {
    const trimmed = std.mem.trimEnd(u8, dir, "/");
    if (trimmed.len == 0) {
        return try buildPathZ(allocator, "/lib", lib_name);
    }
    if (std.mem.lastIndexOfScalar(u8, trimmed, '/')) |idx| {
        const parent = if (idx == 0) "/" else trimmed[0..idx];
        const lib_dir = try buildPathZ(allocator, parent, "lib");
        defer allocator.free(lib_dir);
        return try buildPathZ(allocator, lib_dir, lib_name);
    }
    return try buildPathZ(allocator, "lib", lib_name);
}

/// Compute fallback `ntdll.so` path for in-tree or installed layouts.
pub fn computeFallbackNtdllPath(allocator: std.mem.Allocator, dir: []const u8) ![:0]u8 {
    if (try removeTail(allocator, dir, "/loader64")) |parent| {
        defer allocator.free(parent);
        return try buildPathZ(allocator, parent, "dlls/ntdll/ntdll.so");
    }
    if (try removeTail(allocator, dir, "/loader")) |parent| {
        defer allocator.free(parent);
        return try buildPathZ(allocator, parent, "dlls/ntdll/ntdll.so");
    }
    return try buildPathZ(allocator, dir, "ntdll.so");
}

/// Split a colon-separated `VODKADLLPATH` string into candidate `<dir>/<lib_name>` paths.
pub fn collectDllPathCandidates(
    allocator: std.mem.Allocator,
    dll_path_env: []const u8,
    lib_name: []const u8,
) !std.ArrayList([:0]u8) {
    var out: std.ArrayList([:0]u8) = .empty;
    errdefer {
        for (out.items) |item| allocator.free(item);
        out.deinit(allocator);
    }
    var it = std.mem.splitScalar(u8, dll_path_env, ':');
    while (it.next()) |dir| {
        if (dir.len == 0) continue;
        const candidate = try buildPathZ(allocator, dir, lib_name);
        try out.append(allocator, candidate);
    }
    return out;
}

fn realpathDirname64(allocator: std.mem.Allocator, name: [*:0]const u8) !?[]u8 {
    const resolved_c = realpath(name, null) orelse return null;
    defer free(@ptrCast(resolved_c));
    const fullpath = std.mem.span(resolved_c);
    return try resolveDir64FromFullpath(allocator, fullpath);
}

fn tryDlopenFromVodkaDllPath(allocator: std.mem.Allocator, lib_name: []const u8) ?*anyopaque {
    const env_c = getenv("VODKADLLPATH") orelse return null;
    var candidates = collectDllPathCandidates(allocator, std.mem.span(env_c), lib_name) catch return null;
    defer {
        for (candidates.items) |item| allocator.free(item);
        candidates.deinit(allocator);
    }
    for (candidates.items) |candidate| {
        if (dlopen(candidate.ptr, RTLD_NOW)) |h| return h;
    }
    return null;
}

fn tryDlopenInExecDir(allocator: std.mem.Allocator, path_z: ?[*:0]const u8, lib_name: []const u8) ?*anyopaque {
    const p = path_z orelse return null;
    const dir = (realpathDirname64(allocator, p) catch return null) orelse return null;
    defer allocator.free(dir);
    const full_path = buildPathZ(allocator, dir, lib_name) catch return null;
    defer allocator.free(full_path);
    return dlopen(full_path.ptr, RTLD_NOW);
}

fn tryDlopenSiblingLib(allocator: std.mem.Allocator, path_z: ?[*:0]const u8, lib_name: []const u8) ?*anyopaque {
    const p = path_z orelse return null;
    const dir = (realpathDirname64(allocator, p) catch return null) orelse return null;
    defer allocator.free(dir);
    const sib_path = computeSiblingLibPath(allocator, dir, lib_name) catch return null;
    defer allocator.free(sib_path);
    return dlopen(sib_path.ptr, RTLD_NOW);
}

fn tryDlopenFallbackNtdll(allocator: std.mem.Allocator, path_z: ?[*:0]const u8) ?*anyopaque {
    const p = path_z orelse return null;
    const dir = (realpathDirname64(allocator, p) catch return null) orelse return null;
    defer allocator.free(dir);
    const ntdll_path = computeFallbackNtdllPath(allocator, dir) catch return null;
    defer allocator.free(ntdll_path);
    return dlopen(ntdll_path.ptr, RTLD_NOW);
}

fn getSelfExe() ?[*:0]const u8 {
    return switch (builtin.os.tag) {
        .linux, .netbsd => "/proc/self/exe",
        else => null,
    };
}

pub fn countPreloadRanges(info_ptr: ?*const PreloadInfo) usize {
    const base = info_ptr orelse return 0;
    const items: [*]const PreloadInfo = @ptrCast(base);
    var count: usize = 0;
    while (items[count].size != 0) : (count += 1) {}
    return count;
}

fn writeFd(fd: c_int, msg: []const u8) void {
    _ = write(fd, msg.ptr, msg.len);
}

fn printLoader64Info() void {
    const cpu = probeCpu64();
    const preload_ptr = vodka_main_preload_info;
    const range_count = countPreloadRanges(preload_ptr);
    const r_debug_injected = (vodka_r_debug != null);

    var buf: [512]u8 = undefined;
    const line = std.fmt.bufPrint(
        &buf,
        "vodka64: arch={s} bits={d} vendor={s} lm={} sse={} sse2={} avx={} aes={} neon={} preload_injected={} preload_ranges={d} r_debug_injected={}\n",
        .{
            cpu.arch_name,
            @sizeOf(usize) * 8,
            cpu.vendorSlice(),
            cpu.long_mode,
            cpu.has_sse,
            cpu.has_sse2,
            cpu.has_avx,
            cpu.has_aes,
            cpu.has_neon,
            preload_ptr != null,
            range_count,
            r_debug_injected,
        },
    ) catch "vodka64: info formatting error\n";
    writeFd(1, line);
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const argv_vec = init.minimal.args.vector;
    const argc: c_int = @intCast(argv_vec.len);
    const argv0: ?[*:0]const u8 = if (argv_vec.len > 0) argv_vec[0] else null;

    // Keep exported ABI globals live so the linker cannot dead-strip them.
    std.mem.doNotOptimizeAway(&vodka_r_debug);
    std.mem.doNotOptimizeAway(&vodka_main_preload_info);

    if (argv_vec.len >= 2 and std.mem.eql(u8, std.mem.span(argv_vec[1]), "--loader64-info")) {
        printLoader64Info();
        return 0;
    }

    const self_exe = getSelfExe();

    // Multi-layout libvodka_ntdll.so search order:
    // 1. VODKADLLPATH colon-separated directories
    // 2. Resolved executable directory (with i386-unix/vodka64* -> x86_64-unix remap)
    // 3. Sibling ../lib/libvodka_ntdll.so (e.g. zig-out/bin/vodka64 -> zig-out/lib/libvodka_ntdll.so)
    const vodka_handle = tryDlopenFromVodkaDllPath(allocator, "libvodka_ntdll.so") orelse
        tryDlopenInExecDir(allocator, self_exe, "libvodka_ntdll.so") orelse
        tryDlopenInExecDir(allocator, argv0, "libvodka_ntdll.so") orelse
        tryDlopenSiblingLib(allocator, self_exe, "libvodka_ntdll.so") orelse
        tryDlopenSiblingLib(allocator, argv0, "libvodka_ntdll.so");

    if (vodka_handle) |vh| {
        if (dlsym(vh, "vodka_main")) |sym| {
            const init_func: VodkaMainFn = @ptrCast(@alignCast(sym));
            init_func(argc, argv_vec.ptr);
            return 0;
        }
        writeFd(2, "vodka64: vodka_main entry symbol not found in libvodka_ntdll.so\n");
        return 1;
    }

    // 4. Fallback ntdll.so (`vodka_main`)
    const fallback_handle = tryDlopenFallbackNtdll(allocator, self_exe) orelse
        tryDlopenFallbackNtdll(allocator, argv0);
    if (fallback_handle) |fh| {
        if (dlsym(fh, "vodka_main")) |sym| {
            const init_func: VodkaMainFn = @ptrCast(@alignCast(sym));
            init_func(argc, argv_vec.ptr);
            return 0;
        }
        writeFd(2, "vodka64: entry function not found in fallback ntdll.so\n");
        return 1;
    }

    writeFd(2, "vodka64: could not load libvodka_ntdll.so / ntdll.so: ");
    if (dlerror()) |err_c| {
        writeFd(2, std.mem.span(err_c));
    } else {
        writeFd(2, "unknown error");
    }
    writeFd(2, "\n");

    // Force importing libpthread for OpenGL / Vulkan graphics drivers.
    _ = pthread_detach(pthread_self());
    return 1;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "probeCpu64 executes inline assembly capability probe cleanly" {
    const cpu = probeCpu64();
    try std.testing.expectEqualStrings(@tagName(builtin.cpu.arch), cpu.arch_name);
    try std.testing.expect(cpu.vendorSlice().len > 0);
    if (@sizeOf(usize) == 8) {
        try std.testing.expect(cpu.long_mode);
    }
    if (builtin.cpu.arch == .x86_64) {
        try std.testing.expectEqual(@as(usize, 12), cpu.vendorSlice().len);
        try std.testing.expect(cpu.has_sse);
        try std.testing.expect(cpu.has_sse2);
    }
}

test "resolveDir64FromFullpath remaps i386-unix vodka64 paths to x86_64-unix" {
    const allocator = std.testing.allocator;

    {
        const dir = try resolveDir64FromFullpath(allocator, "/opt/vodka/lib/vodka/i386-unix/vodka64");
        defer allocator.free(dir);
        try std.testing.expectEqualStrings("/opt/vodka/lib/vodka/x86_64-unix", dir);
    }
    {
        const dir = try resolveDir64FromFullpath(allocator, "/opt/vodka/lib/vodka/i386-unix/vodka64-preloader");
        defer allocator.free(dir);
        try std.testing.expectEqualStrings("/opt/vodka/lib/vodka/x86_64-unix", dir);
    }
    {
        const dir = try resolveDir64FromFullpath(allocator, "bin/vodka64");
        defer allocator.free(dir);
        try std.testing.expectEqualStrings("bin", dir);
    }
}

test "computeSiblingLibPath resolves bin/vodka64 and zig-out/bin/vodka64 to lib/libvodka_ntdll.so" {
    const allocator = std.testing.allocator;

    {
        const exec_dir = try resolveDir64FromFullpath(allocator, "bin/vodka64");
        defer allocator.free(exec_dir);
        const sib = try computeSiblingLibPath(allocator, exec_dir, "libvodka_ntdll.so");
        defer allocator.free(sib);
        try std.testing.expectEqualStrings("lib/libvodka_ntdll.so", sib);
    }
    {
        const exec_dir = try resolveDir64FromFullpath(allocator, "/opt/vodka/zig-out/bin/vodka64");
        defer allocator.free(exec_dir);
        const sib = try computeSiblingLibPath(allocator, exec_dir, "libvodka_ntdll.so");
        defer allocator.free(sib);
        try std.testing.expectEqualStrings("/opt/vodka/zig-out/lib/libvodka_ntdll.so", sib);
    }
    {
        const sib = try computeSiblingLibPath(allocator, "/bin", "libvodka_ntdll.so");
        defer allocator.free(sib);
        try std.testing.expectEqualStrings("/lib/libvodka_ntdll.so", sib);
    }
}

test "collectDllPathCandidates splits VODKADLLPATH colon-separated directories" {
    const allocator = std.testing.allocator;
    var candidates = try collectDllPathCandidates(allocator, "/opt/vodka/lib::/usr/local/lib/vodka/", "libvodka_ntdll.so");
    defer {
        for (candidates.items) |item| allocator.free(item);
        candidates.deinit(allocator);
    }
    try std.testing.expectEqual(@as(usize, 2), candidates.items.len);
    try std.testing.expectEqualStrings("/opt/vodka/lib/libvodka_ntdll.so", candidates.items[0]);
    try std.testing.expectEqualStrings("/usr/local/lib/vodka/libvodka_ntdll.so", candidates.items[1]);
}

test "exported ABI globals and preload range counting" {
    try std.testing.expect(vodka_r_debug == null);
    try std.testing.expect(vodka_main_preload_info == null);
    try std.testing.expectEqual(@as(usize, 0), countPreloadRanges(null));

    const ranges = [_]PreloadInfo{
        .{ .addr = @ptrFromInt(0x10000), .size = 0x100000 },
        .{ .addr = @ptrFromInt(0x110000), .size = 0x67ef0000 },
        .{ .addr = null, .size = 0 },
    };
    try std.testing.expectEqual(@as(usize, 2), countPreloadRanges(&ranges[0]));
}
