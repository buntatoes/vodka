// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka PE-to-Unix host module ABI bridge (`unix_bridge.zig`).
//
// Provides a clean, from-scratch BSD-3-Clause registry and Win64-to-SysV
// calling-convention boundary so Windows PE modules (including Vodka-native
// bridges like Campari/Potato or locally installed host compatibility modules
// resolved from VODKADLLPATH) can load a companion Linux `.so` and invoke its
// C-ABI dispatch table without embedding any third-party or LGPL code.

const std = @import("std");
const builtin = @import("builtin");

pub const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

pub const UnixModuleHandle = u64;
pub const UnixCallFn = *const fn (args: ?*anyopaque) callconv(.c) u32;
pub const LoadResult = struct {
    status: u32,
    handle: UnixModuleHandle,
};

pub const STATUS_SUCCESS: u32 = 0x00000000;
pub const STATUS_NOT_IMPLEMENTED: u32 = 0xC0000002;
pub const STATUS_INVALID_HANDLE: u32 = 0xC0000008;
pub const STATUS_INVALID_PARAMETER: u32 = 0xC000000D;
pub const STATUS_NO_MEMORY: u32 = 0xC0000017;
pub const STATUS_DLL_NOT_FOUND: u32 = 0xC0000135;
pub const STATUS_ENTRYPOINT_NOT_FOUND: u32 = 0xC0000139;

const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;
const F_OK: c_int = 0;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn dlclose(handle: ?*anyopaque) c_int;
extern "c" fn access(path: [*:0]const u8, mode: c_int) c_int;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

const MAX_MODULES: usize = 64;

const UnixBridgeSlot = struct {
    active: bool = false,
    dl_handle: ?*anyopaque = null,
    funcs: ?[*]const UnixCallFn = null,
    wow64_funcs: ?[*]const UnixCallFn = null,
    func_count: usize = 0,
    wow64_func_count: usize = 0,
    name_len: usize = 0,
    name_buf: [128]u8 = @splat(0),

    fn nameSlice(self: *const UnixBridgeSlot) []const u8 {
        return self.name_buf[0..self.name_len];
    }
};

pub const UnixBridgeRegistry = struct {
    lock_state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    slots: [MAX_MODULES]UnixBridgeSlot = @splat(.{}),

    fn acquire(self: *UnixBridgeRegistry) void {
        while (self.lock_state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    fn release(self: *UnixBridgeRegistry) void {
        self.lock_state.store(0, .release);
    }

    /// Registers an in-memory dispatch table (for built-in Zig bridges or tests).
    pub fn registerTable(
        self: *UnixBridgeRegistry,
        module_name: []const u8,
        funcs: []const UnixCallFn,
        wow64_funcs: ?[]const UnixCallFn,
    ) ?UnixModuleHandle {
        if (funcs.len == 0) return null;
        self.acquire();
        defer self.release();

        for (&self.slots, 0..) |*slot, idx| {
            if (!slot.active) {
                slot.* = .{
                    .active = true,
                    .dl_handle = null,
                    .funcs = funcs.ptr,
                    .wow64_funcs = if (wow64_funcs) |w| (if (w.len > 0) w.ptr else null) else null,
                    .func_count = funcs.len,
                    .wow64_func_count = if (wow64_funcs) |w| w.len else 0,
                };
                const n = @min(module_name.len, slot.name_buf.len);
                @memcpy(slot.name_buf[0..n], module_name[0..n]);
                slot.name_len = n;
                return @as(UnixModuleHandle, idx + 1);
            }
        }
        return null;
    }

    /// Opens a host Unix companion `.so` from `so_path` via `dlopen` and binds
    /// its C-ABI function dispatch table. Prefers Vodka's native symbol name
    /// (`vodka_unix_call_funcs`) and falls back to the standard PE-to-Unix
    /// companion table symbol (`__wine_unix_call_funcs`).
    pub fn loadFromPath(
        self: *UnixBridgeRegistry,
        so_path: [*:0]const u8,
        module_name: []const u8,
    ) LoadResult {
        const dl = dlopen(so_path, RTLD_NOW | RTLD_LOCAL) orelse {
            return .{ .status = STATUS_DLL_NOT_FOUND, .handle = 0 };
        };

        const raw_funcs = dlsym(dl, "vodka_unix_call_funcs") orelse
            dlsym(dl, "__wine_unix_call_funcs") orelse {
            _ = dlclose(dl);
            return .{ .status = STATUS_ENTRYPOINT_NOT_FOUND, .handle = 0 };
        };

        const raw_wow64 = dlsym(dl, "vodka_unix_call_wow64_funcs") orelse
            dlsym(dl, "__wine_unix_call_wow64_funcs");

        self.acquire();
        defer self.release();

        for (&self.slots, 0..) |*slot, idx| {
            if (!slot.active) {
                slot.* = .{
                    .active = true,
                    .dl_handle = dl,
                    .funcs = @ptrCast(@alignCast(raw_funcs)),
                    .wow64_funcs = if (raw_wow64) |w| @ptrCast(@alignCast(w)) else null,
                    .func_count = 0,
                    .wow64_func_count = 0,
                };
                const n = @min(module_name.len, slot.name_buf.len);
                @memcpy(slot.name_buf[0..n], module_name[0..n]);
                slot.name_len = n;
                return .{ .status = STATUS_SUCCESS, .handle = @as(UnixModuleHandle, idx + 1) };
            }
        }

        _ = dlclose(dl);
        return .{ .status = STATUS_NO_MEMORY, .handle = 0 };
    }

    /// Dispatches a PE-to-Unix call by handle and function table index.
    pub fn dispatch(
        self: *UnixBridgeRegistry,
        handle: UnixModuleHandle,
        code: u32,
        args: ?*anyopaque,
        is_wow64: bool,
    ) u32 {
        if (handle == 0 or handle > MAX_MODULES) return STATUS_INVALID_HANDLE;
        const idx: usize = @intCast(handle - 1);

        self.acquire();
        const slot = self.slots[idx];
        self.release();

        if (!slot.active) return STATUS_INVALID_HANDLE;

        const table_ptr = if (is_wow64) (slot.wow64_funcs orelse slot.funcs) else slot.funcs;
        const count = if (is_wow64 and slot.wow64_funcs != null) slot.wow64_func_count else slot.func_count;
        const funcs = table_ptr orelse return STATUS_NOT_IMPLEMENTED;
        if (count > 0 and code >= count) return STATUS_INVALID_PARAMETER;

        const func = funcs[code];
        return func(args);
    }

    /// Unloads a registered bridge module and closes its host `dlopen` handle if any.
    pub fn unload(self: *UnixBridgeRegistry, handle: UnixModuleHandle) u32 {
        if (handle == 0 or handle > MAX_MODULES) return STATUS_INVALID_HANDLE;
        const idx: usize = @intCast(handle - 1);

        self.acquire();
        if (!self.slots[idx].active) {
            self.release();
            return STATUS_INVALID_HANDLE;
        }
        const dl = self.slots[idx].dl_handle;
        self.slots[idx] = .{};
        self.release();

        if (dl) |h| _ = dlclose(h);
        return STATUS_SUCCESS;
    }
};

var g_registry: UnixBridgeRegistry = .{};

pub fn globalRegistry() *UnixBridgeRegistry {
    return &g_registry;
}

fn pathExistsZ(path: [:0]const u8) bool {
    return access(path.ptr, F_OK) == 0;
}

fn stripKnownSuffix(name: []const u8) []const u8 {
    if (name.len > 7 and std.ascii.eqlIgnoreCase(name[name.len - 7 ..], ".dll.so")) {
        return name[0 .. name.len - 7];
    }
    if (name.len > 4 and std.ascii.eqlIgnoreCase(name[name.len - 4 ..], ".dll")) {
        return name[0 .. name.len - 4];
    }
    if (name.len > 3 and std.ascii.eqlIgnoreCase(name[name.len - 3 ..], ".so")) {
        return name[0 .. name.len - 3];
    }
    return name;
}

fn unixArchSubdir() []const u8 {
    return switch (builtin.cpu.arch) {
        .x86_64 => "x86_64-unix",
        .x86 => "i386-unix",
        .aarch64 => "aarch64-unix",
        else => "x86_64-unix",
    };
}

/// Locates a companion host Unix `.so` for `module_name` across a colon-separated
/// search path (such as `VODKADLLPATH`), probing `<dir>/<arch>-unix/` and `<dir>/`
/// for `<stem>.so` and `<stem>.dll.so` (exact and lowercase).
pub fn locateUnixCompanionInSearchPath(
    allocator: std.mem.Allocator,
    search_path: []const u8,
    module_name: []const u8,
) !?[:0]u8 {
    if (search_path.len == 0 or module_name.len == 0) return null;

    const base_name = if (std.mem.lastIndexOfAny(u8, module_name, "/\\")) |sep|
        module_name[sep + 1 ..]
    else
        module_name;
    const stem = stripKnownSuffix(base_name);
    if (stem.len == 0) return null;

    var lower_buf: [128]u8 = undefined;
    const lower_len = @min(stem.len, lower_buf.len);
    for (0..lower_len) |i| lower_buf[i] = std.ascii.toLower(stem[i]);
    const lower_stem = lower_buf[0..lower_len];

    const arch_sub = unixArchSubdir();
    var it = std.mem.tokenizeScalar(u8, search_path, ':');
    while (it.next()) |dir| {
        const subdirs = [_]?[]const u8{ arch_sub, null };
        for (subdirs) |maybe_sub| {
            const stems = [_][]const u8{ stem, lower_stem };
            for (stems, 0..) |st, s_idx| {
                if (s_idx == 1 and std.mem.eql(u8, stem, lower_stem)) continue;
                const exts = [_][]const u8{ ".so", ".dll.so" };
                for (exts) |ext| {
                    const cand = if (maybe_sub) |sub|
                        try std.fmt.allocPrintSentinel(allocator, "{s}/{s}/{s}{s}", .{ dir, sub, st, ext }, 0)
                    else
                        try std.fmt.allocPrintSentinel(allocator, "{s}/{s}{s}", .{ dir, st, ext }, 0);
                    if (pathExistsZ(cand)) {
                        return cand;
                    }
                    allocator.free(cand);
                }
            }
        }
    }
    return null;
}

pub fn loadCompanionByName(allocator: std.mem.Allocator, module_name: []const u8) LoadResult {
    const dllpath_c = getenv("VODKADLLPATH") orelse return .{ .status = STATUS_DLL_NOT_FOUND, .handle = 0 };
    const found = (locateUnixCompanionInSearchPath(allocator, std.mem.span(dllpath_c), module_name) catch null) orelse {
        return .{ .status = STATUS_DLL_NOT_FOUND, .handle = 0 };
    };
    defer allocator.free(found);
    return g_registry.loadFromPath(found.ptr, module_name);
}

// ---------------------------------------------------------------------------
// Win64-callable ntdll boundary thunks
// ---------------------------------------------------------------------------

pub fn thunkVodkaUnixBridgeLoad(
    name_ptr: ?[*:0]const u8,
    out_handle: ?*UnixModuleHandle,
) callconv(win64_cc) u32 {
    const n = name_ptr orelse return STATUS_INVALID_PARAMETER;
    const out = out_handle orelse return STATUS_INVALID_PARAMETER;
    const res = loadCompanionByName(std.heap.c_allocator, std.mem.span(n));
    out.* = res.handle;
    return res.status;
}

pub fn thunkVodkaUnixBridgeCall(
    handle: UnixModuleHandle,
    code: u32,
    args: ?*anyopaque,
) callconv(win64_cc) u32 {
    return g_registry.dispatch(handle, code, args, false);
}

pub fn thunkVodkaUnixBridgeWow64Call(
    handle: UnixModuleHandle,
    code: u32,
    args: ?*anyopaque,
) callconv(win64_cc) u32 {
    return g_registry.dispatch(handle, code, args, true);
}

pub fn thunkVodkaUnixBridgeUnload(handle: UnixModuleHandle) callconv(win64_cc) u32 {
    return g_registry.unload(handle);
}

/// Resolves Vodka-native and standard PE-to-Unix bridge thunks imported from `ntdll`.
pub fn resolveUnixBridgeThunk(func_name: []const u8) ?usize {
    if (std.mem.eql(u8, func_name, "vodka_unix_bridge_load")) return @intFromPtr(&thunkVodkaUnixBridgeLoad);
    if (std.mem.eql(u8, func_name, "vodka_unix_bridge_call")) return @intFromPtr(&thunkVodkaUnixBridgeCall);
    if (std.mem.eql(u8, func_name, "vodka_unix_bridge_wow64_call")) return @intFromPtr(&thunkVodkaUnixBridgeWow64Call);
    if (std.mem.eql(u8, func_name, "vodka_unix_bridge_unload")) return @intFromPtr(&thunkVodkaUnixBridgeUnload);
    if (std.mem.eql(u8, func_name, "__wine_unix_call_dispatcher")) return @intFromPtr(&thunkVodkaUnixBridgeCall);
    if (std.mem.eql(u8, func_name, "wine_unix_call")) return @intFromPtr(&thunkVodkaUnixBridgeCall);
    return null;
}

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

const SampleArg = extern struct {
    input: u32,
    output: u32,
};

fn sampleAddFortyTwo(raw: ?*anyopaque) callconv(.c) u32 {
    const arg: *SampleArg = @ptrCast(@alignCast(raw orelse return STATUS_INVALID_PARAMETER));
    arg.output = arg.input + 42;
    return STATUS_SUCCESS;
}

test "UnixBridgeRegistry registers, dispatches, bounds-checks, and unloads" {
    var reg: UnixBridgeRegistry = .{};
    const table = [_]UnixCallFn{sampleAddFortyTwo};

    const handle = reg.registerTable("sample_bridge", &table, null) orelse return error.TestUnexpectedResult;
    try std.testing.expect(handle >= 1);

    var arg = SampleArg{ .input = 8, .output = 0 };
    try std.testing.expectEqual(STATUS_SUCCESS, reg.dispatch(handle, 0, &arg, false));
    try std.testing.expectEqual(@as(u32, 50), arg.output);

    // Out-of-bounds index rejected
    try std.testing.expectEqual(STATUS_INVALID_PARAMETER, reg.dispatch(handle, 1, &arg, false));
    // Invalid handle rejected
    try std.testing.expectEqual(STATUS_INVALID_HANDLE, reg.dispatch(0, 0, &arg, false));

    // Unload succeeds and invalidates subsequent calls
    try std.testing.expectEqual(STATUS_SUCCESS, reg.unload(handle));
    try std.testing.expectEqual(STATUS_INVALID_HANDLE, reg.dispatch(handle, 0, &arg, false));
}

test "locateUnixCompanionInSearchPath finds arch-unix companion library" {
    const allocator = std.testing.allocator;
    const tmp_root = "/tmp/vodka_test_unix_bridge";

    // Create /tmp/vodka_test_unix_bridge/<arch>-unix/samplemod.dll.so using libc-free std.fs? Use POSIX mkdir/open via c.
    const arch_dir = try std.fmt.allocPrintSentinel(allocator, "{s}/{s}", .{ tmp_root, unixArchSubdir() }, 0);
    defer allocator.free(arch_dir);
    const so_file = try std.fmt.allocPrintSentinel(allocator, "{s}/samplemod.dll.so", .{arch_dir}, 0);
    defer allocator.free(so_file);

    const c_mkdir = struct {
        extern "c" fn mkdir(path: [*:0]const u8, mode: c_uint) c_int;
        extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
        extern "c" fn close(fd: c_int) c_int;
        extern "c" fn unlink(path: [*:0]const u8) c_int;
        extern "c" fn rmdir(path: [*:0]const u8) c_int;
    };
    _ = c_mkdir.mkdir(tmp_root, 0o755);
    _ = c_mkdir.mkdir(arch_dir.ptr, 0o755);
    const fd = c_mkdir.open(so_file.ptr, 0o101, @as(c_uint, 0o644));
    try std.testing.expect(fd >= 0);
    _ = c_mkdir.close(fd);
    defer {
        _ = c_mkdir.unlink(so_file.ptr);
        _ = c_mkdir.rmdir(arch_dir.ptr);
        _ = c_mkdir.rmdir(tmp_root);
    }

    const found = (try locateUnixCompanionInSearchPath(allocator, tmp_root, "SampleMod.DLL")) orelse return error.TestUnexpectedResult;
    defer allocator.free(found);
    try std.testing.expectEqualStrings(so_file, found);
}

test "resolveUnixBridgeThunk exposes native and compatibility dispatchers" {
    try std.testing.expect(resolveUnixBridgeThunk("vodka_unix_bridge_load") != null);
    try std.testing.expect(resolveUnixBridgeThunk("vodka_unix_bridge_call") != null);
    try std.testing.expect(resolveUnixBridgeThunk("vodka_unix_bridge_wow64_call") != null);
    try std.testing.expect(resolveUnixBridgeThunk("vodka_unix_bridge_unload") != null);
    try std.testing.expect(resolveUnixBridgeThunk("__wine_unix_call_dispatcher") != null);
    try std.testing.expect(resolveUnixBridgeThunk("nonexistent_symbol") == null);
}
