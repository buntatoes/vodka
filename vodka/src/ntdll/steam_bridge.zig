// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka clean-room native Linux Steam client runtime bridge (`steam_bridge.zig`).
//
// Interfaces strictly across the local runtime boundary with the user's already-installed
// host `linux64/steamclient.so` via `dlopen`/`dlsym`, translating Win64 PE calls from
// game-bundled `steam_api64.dll` into System V AMD64 calls on the host client library.
// Bundles zero third-party SDK headers, source files, or binaries.

const std = @import("std");
const builtin = @import("builtin");
const pe = @import("pe.zig");
const path_mod = @import("path.zig");
const os_thunks = @import("os_thunks.zig");

pub const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

/// Preferred base address and image size for the in-memory `steamclient64.dll` PE64 module.
pub const STEAMCLIENT64_HMODULE: usize = 0x7FFE_57EA_0000;
pub const STEAMCLIENT64_IMAGE_SIZE: usize = 0x10000;

const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;
const F_OK: c_int = 0;
const O_RDONLY: c_int = 0;
const PROT_READ: c_int = 1;
const PROT_WRITE: c_int = 2;
const PROT_EXEC: c_int = 4;
const MAP_PRIVATE: c_int = 2;
const MAP_ANONYMOUS: c_int = os_thunks.POSIX_MAP_ANON;
const MAP_FAILED: usize = std.math.maxInt(usize);

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn access(path: [*:0]const u8, mode: c_int) c_int;
extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn lseek(fd: c_int, offset: i64, whence: c_int) i64;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn getpid() c_int;
extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: i64) usize;
extern "c" fn mprotect(addr: *anyopaque, len: usize, prot: c_int) c_int;

// ---------------------------------------------------------------------------
// Host linux64/steamclient.so function signatures (SysV C ABI)
// ---------------------------------------------------------------------------

const CreateInterfaceFn = *const fn ([*:0]const u8, ?*i32) callconv(.c) ?*anyopaque;
const SteamBGetCallbackFn = *const fn (i32, *CallbackMsg) callconv(.c) bool;
const SteamFreeLastCallbackFn = *const fn (i32) callconv(.c) void;
const SteamGetAPICallResultFn = *const fn (i32, u64, ?*anyopaque, i32, i32, ?*u8) callconv(.c) bool;
const SteamReleaseTlsFn = *const fn (i32) callconv(.c) void;
const SteamCreatePipeFn = *const fn () callconv(.c) i32;
const SteamReleasePipeFn = *const fn (i32) callconv(.c) bool;
const SteamConnectGlobalUserFn = *const fn (i32) callconv(.c) i32;
const SteamCreateGlobalUserFn = *const fn (?*i32) callconv(.c) i32;
const SteamCreateLocalUserFn = *const fn (?*i32, i32) callconv(.c) i32;
const SteamReleaseUserFn = *const fn (i32, i32) callconv(.c) void;
const SteamBConnectedFn = *const fn (i32, i32) callconv(.c) bool;
const SteamBLoggedOnFn = *const fn (i32, i32) callconv(.c) bool;
const SteamLogOnFn = *const fn (i32, i32, u64) callconv(.c) void;
const SteamLogOffFn = *const fn (i32, i32) callconv(.c) void;
const SteamRunCallbacksFn = *const fn (i32, i32) callconv(.c) void;

pub const CallbackMsg = extern struct {
    h_steam_user: i32,
    i_callback: i32,
    pub_param: ?[*]u8,
    cub_param: i32,
    _pad: i32 = 0,
};

const HostSteamLib = struct {
    dl: ?*anyopaque = null,
    create_interface: ?CreateInterfaceFn = null,
    b_get_callback: ?SteamBGetCallbackFn = null,
    free_last_callback: ?SteamFreeLastCallbackFn = null,
    get_api_call_result: ?SteamGetAPICallResultFn = null,
    release_tls: ?SteamReleaseTlsFn = null,
    create_pipe: ?SteamCreatePipeFn = null,
    release_pipe: ?SteamReleasePipeFn = null,
    connect_global_user: ?SteamConnectGlobalUserFn = null,
    create_global_user: ?SteamCreateGlobalUserFn = null,
    create_local_user: ?SteamCreateLocalUserFn = null,
    release_user: ?SteamReleaseUserFn = null,
    b_connected: ?SteamBConnectedFn = null,
    b_logged_on: ?SteamBLoggedOnFn = null,
    log_on: ?SteamLogOnFn = null,
    log_off: ?SteamLogOffFn = null,
    run_callbacks: ?SteamRunCallbacksFn = null,
};

var g_lock: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_probe_done: bool = false;
var g_avail: bool = false;
var g_so_path_buf: [512]u8 = @splat(0);
var g_so_path_len: usize = 0;
var g_loaded: bool = false;
var g_host: HostSteamLib = .{};
var g_hmodule_base: usize = 0;
var g_hmodule_size: usize = STEAMCLIENT64_IMAGE_SIZE;
var g_export_addrs: [20]usize = @splat(0);

fn lockAcquire() void {
    while (g_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}

fn lockRelease() void {
    g_lock.store(0, .release);
}

fn traceEnabled() bool {
    return getenv("VODKA_TRACE_STEAM") != null;
}

fn bridgeDisabled() bool {
    if (getenv("VODKA_NO_STEAM_BRIDGE")) |v| {
        const s = std.mem.span(v);
        if (s.len > 0 and s[0] != '0') return true;
    }
    if (getenv("PISCO_NO_HOST_STEAM_RUNTIME")) |v| {
        const s = std.mem.span(v);
        if (s.len > 0 and s[0] != '0') return true;
    }
    return false;
}

fn probeHostPathLocked() void {
    if (g_probe_done) return;
    g_probe_done = true;
    g_avail = false;
    if (builtin.cpu.arch != .x86_64) return;
    if (bridgeDisabled()) return;

    // 1. Explicit STEAM_COMPAT_CLIENT_INSTALL_PATH
    if (getenv("STEAM_COMPAT_CLIENT_INSTALL_PATH")) |sc_c| {
        const sc = std.mem.span(sc_c);
        if (sc.len > 0) {
            if (tryCandidatePath(sc, "linux64/steamclient.so")) return;
        }
    }

    // 2. Standard local Linux Steam installation directories under HOME
    if (getenv("HOME")) |home_c| {
        const home = std.mem.span(home_c);
        if (home.len > 0) {
            const rels = [_][]const u8{
                ".local/share/Steam/linux64/steamclient.so",
                ".steam/root/linux64/steamclient.so",
                ".steam/steam/linux64/steamclient.so",
                ".var/app/com.valvesoftware.Steam/.local/share/Steam/linux64/steamclient.so",
            };
            for (rels) |rel| {
                if (tryCandidatePath(home, rel)) return;
            }
        }
    }
}

fn tryCandidatePath(base: []const u8, rel: []const u8) bool {
    var tmp: [512]u8 = undefined;
    const s = std.fmt.bufPrintSentinel(&tmp, "{s}/{s}", .{ base, rel }, 0) catch return false;
    if (access(s.ptr, F_OK) == 0) {
        @memcpy(g_so_path_buf[0 .. s.len + 1], tmp[0 .. s.len + 1]);
        g_so_path_len = s.len;
        g_avail = true;
        return true;
    }
    return false;
}

/// Returns true if a local host `linux64/steamclient.so` exists and bridging is enabled.
pub fn isAvailable() bool {
    lockAcquire();
    defer lockRelease();
    probeHostPathLocked();
    return g_avail;
}

/// Returns true if `name` refers to `steamclient64.dll` (with or without path/extension).
pub fn isSteamClientDllName(name: []const u8) bool {
    if (name.len == 0) return false;
    const base = if (std.mem.lastIndexOfAny(u8, name, "\\/")) |sep|
        name[sep + 1 ..]
    else
        name;
    if (std.ascii.eqlIgnoreCase(base, "steamclient64.dll")) return true;
    if (std.ascii.eqlIgnoreCase(base, "steamclient64")) return true;
    return false;
}

fn loadSym(comptime T: type, dl: *anyopaque, sym: [*:0]const u8) ?T {
    const p = dlsym(dl, sym) orelse return null;
    return @ptrCast(@alignCast(p));
}

/// Lazily `dlopen`s the user's local `linux64/steamclient.so` and binds its C exports.
pub fn ensureLoaded() bool {
    lockAcquire();
    defer lockRelease();
    if (g_loaded) return g_host.dl != null;
    probeHostPathLocked();
    if (!g_avail or g_so_path_len == 0) return false;
    g_loaded = true;

    const path_z: [*:0]const u8 = @ptrCast(&g_so_path_buf);
    const dl = dlopen(path_z, RTLD_NOW | RTLD_LOCAL) orelse {
        if (traceEnabled()) std.debug.print("vodka-steam: dlopen failed\n", .{});
        return false;
    };

    g_host = .{
        .dl = dl,
        .create_interface = loadSym(CreateInterfaceFn, dl, "CreateInterface"),
        .b_get_callback = loadSym(SteamBGetCallbackFn, dl, "Steam_BGetCallback"),
        .free_last_callback = loadSym(SteamFreeLastCallbackFn, dl, "Steam_FreeLastCallback"),
        .get_api_call_result = loadSym(SteamGetAPICallResultFn, dl, "Steam_GetAPICallResult"),
        .release_tls = loadSym(SteamReleaseTlsFn, dl, "Steam_ReleaseThreadLocalMemory"),
        .create_pipe = loadSym(SteamCreatePipeFn, dl, "Steam_CreateSteamPipe"),
        .release_pipe = loadSym(SteamReleasePipeFn, dl, "Steam_BReleaseSteamPipe"),
        .connect_global_user = loadSym(SteamConnectGlobalUserFn, dl, "Steam_ConnectToGlobalUser"),
        .create_global_user = loadSym(SteamCreateGlobalUserFn, dl, "Steam_CreateGlobalUser"),
        .create_local_user = loadSym(SteamCreateLocalUserFn, dl, "Steam_CreateLocalUser"),
        .release_user = loadSym(SteamReleaseUserFn, dl, "Steam_ReleaseUser"),
        .b_connected = loadSym(SteamBConnectedFn, dl, "Steam_BConnected"),
        .b_logged_on = loadSym(SteamBLoggedOnFn, dl, "Steam_BLoggedOn"),
        .log_on = loadSym(SteamLogOnFn, dl, "Steam_LogOn"),
        .log_off = loadSym(SteamLogOffFn, dl, "Steam_LogOff"),
        .run_callbacks = loadSym(SteamRunCallbacksFn, dl, "Steam_RunCallbacks"),
    };

    if (g_host.create_interface != null) {
        _ = ensureSyntheticPeImageLocked();
    }
    if (traceEnabled()) {
        std.debug.print("vodka-steam: loaded host steamclient.so CreateInterface={} hmod=0x{x}\n", .{
            g_host.create_interface != null,
            g_hmodule_base,
        });
    }
    return g_host.create_interface != null;
}

pub fn getModuleHandle() usize {
    return if (g_hmodule_base != 0) g_hmodule_base else STEAMCLIENT64_HMODULE;
}

pub fn isModuleHandle(h: usize) bool {
    if (h == 0) return false;
    if (g_hmodule_base != 0 and h == g_hmodule_base) return true;
    return h == STEAMCLIENT64_HMODULE;
}

pub fn containsImageAddress(addr: usize) bool {
    if (g_hmodule_base == 0) return false;
    return addr >= g_hmodule_base and addr < g_hmodule_base + g_hmodule_size;
}

/// Returns the PID reported for `HKCU\Software\Valve\Steam\ActiveProcess\pid`.
pub fn activeProcessPid() u32 {
    return @intCast(@max(getpid(), 1));
}

// ---------------------------------------------------------------------------
// Interface classification & ProxyObject cache
// ---------------------------------------------------------------------------

pub const InterfaceKind = enum(u32) {
    generic = 0,
    client_v17 = 1,
    client_v18plus = 2,
    user = 3,
    friends = 4,
    matchmaking = 5,
    apps = 6,
    user_stats = 7,
    utils_v9 = 8,
    utils_v10 = 9,
    game_server = 10,
};

pub const ProxyObject = extern struct {
    vtable: [*]const ?*const anyopaque,
    real_obj: *anyopaque,
    kind: u32,
    version: u32,
};

const MAX_PROXIES: usize = 256;
var g_proxy_lock: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_proxies: [MAX_PROXIES]ProxyObject = undefined;
var g_proxy_count: usize = 0;

fn proxyLock() void {
    while (g_proxy_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}

fn proxyUnlock() void {
    g_proxy_lock.store(0, .release);
}

fn parseTrailingVersion(name: []const u8) u32 {
    var i: usize = name.len;
    while (i > 0 and name[i - 1] >= '0' and name[i - 1] <= '9') : (i -= 1) {}
    if (i == name.len) return 0;
    return std.fmt.parseInt(u32, name[i..], 10) catch 0;
}

pub fn detectInterfaceKind(name: []const u8) struct { kind: InterfaceKind, version: u32 } {
    const ver = parseTrailingVersion(name);
    if (std.mem.startsWith(u8, name, "SteamClient")) {
        return .{ .kind = if (ver > 0 and ver <= 17) .client_v17 else .client_v18plus, .version = ver };
    }
    if (std.mem.startsWith(u8, name, "SteamUser")) {
        return .{ .kind = .user, .version = ver };
    }
    if (std.mem.startsWith(u8, name, "SteamFriends")) {
        return .{ .kind = .friends, .version = ver };
    }
    if (std.mem.startsWith(u8, name, "SteamMatchMakingServers")) {
        return .{ .kind = .generic, .version = ver };
    }
    if (std.mem.startsWith(u8, name, "SteamMatchMaking")) {
        return .{ .kind = .matchmaking, .version = ver };
    }
    if (std.mem.startsWith(u8, name, "STEAMAPPS_INTERFACE_VERSION")) {
        return .{ .kind = .apps, .version = ver };
    }
    if (std.mem.startsWith(u8, name, "STEAMUSERSTATS_INTERFACE_VERSION")) {
        return .{ .kind = .user_stats, .version = ver };
    }
    if (std.mem.startsWith(u8, name, "SteamUtils")) {
        return .{ .kind = if (ver >= 10) .utils_v10 else .utils_v9, .version = ver };
    }
    if (std.mem.startsWith(u8, name, "SteamGameServerStats")) {
        return .{ .kind = .generic, .version = ver };
    }
    if (std.mem.startsWith(u8, name, "SteamGameServer")) {
        return .{ .kind = .game_server, .version = ver };
    }
    return .{ .kind = .generic, .version = ver };
}

fn vtableForKind(kind: InterfaceKind) [*]const ?*const anyopaque {
    return switch (kind) {
        .generic => &g_vtable_generic,
        .client_v17 => &g_vtable_client_v17,
        .client_v18plus => &g_vtable_client_v18plus,
        .user => &g_vtable_user,
        .friends => &g_vtable_friends,
        .matchmaking => &g_vtable_matchmaking,
        .apps => &g_vtable_apps,
        .user_stats => &g_vtable_user_stats,
        .utils_v9 => &g_vtable_utils_v9,
        .utils_v10 => &g_vtable_utils_v10,
        .game_server => &g_vtable_game_server,
    };
}

fn wrapInterface(real_ptr: ?*anyopaque, name: []const u8) ?*anyopaque {
    const real = real_ptr orelse return null;
    const det = detectInterfaceKind(name);
    const vt = vtableForKind(det.kind);

    proxyLock();
    defer proxyUnlock();

    for (0..g_proxy_count) |i| {
        if (g_proxies[i].real_obj == real and g_proxies[i].kind == @intFromEnum(det.kind)) {
            return @ptrCast(&g_proxies[i]);
        }
    }
    if (g_proxy_count < MAX_PROXIES) {
        const idx = g_proxy_count;
        g_proxy_count += 1;
        g_proxies[idx] = .{
            .vtable = vt,
            .real_obj = real,
            .kind = @intFromEnum(det.kind),
            .version = det.version,
        };
        return @ptrCast(&g_proxies[idx]);
    }
    // Overflow fallback: heap allocate
    const p = std.heap.c_allocator.create(ProxyObject) catch return null;
    p.* = .{
        .vtable = vt,
        .real_obj = real,
        .kind = @intFromEnum(det.kind),
        .version = det.version,
    };
    return @ptrCast(p);
}

// ---------------------------------------------------------------------------
// x86-64 Assembly Win64 -> SysV C++ Vtable Trampolines
// ---------------------------------------------------------------------------

const MAX_SLOTS: usize = 128;

/// Generic Win64 -> SysV C++ virtual call trampoline.
/// On entry:
///   rax = target Linux vtable slot index
///   rcx = *ProxyObject ([rcx+8] = real_this)
///   rdx, r8, r9, [rsp+40..] = Win64 args 1..11
/// Preserves Win64 callee-saved registers (rdi, rsi, rbp, xmm6..xmm15) and
/// maintains 16-byte stack alignment for the SysV callee.
fn trampolineStd() callconv(.naked) void {
    if (builtin.cpu.arch == .x86_64) {
        asm volatile (
            \\ pushq %%rbp
            \\ movq %%rsp, %%rbp
            \\ pushq %%rdi
            \\ pushq %%rsi
            \\ subq $208, %%rsp
            \\ movdqu %%xmm6,  48(%%rsp)
            \\ movdqu %%xmm7,  64(%%rsp)
            \\ movdqu %%xmm8,  80(%%rsp)
            \\ movdqu %%xmm9,  96(%%rsp)
            \\ movdqu %%xmm10, 112(%%rsp)
            \\ movdqu %%xmm11, 128(%%rsp)
            \\ movdqu %%xmm12, 144(%%rsp)
            \\ movdqu %%xmm13, 160(%%rsp)
            \\ movdqu %%xmm14, 176(%%rsp)
            \\ movdqu %%xmm15, 192(%%rsp)
            \\ movq 8(%%rcx), %%rdi
            \\ movq (%%rdi), %%r10
            \\ movq (%%r10, %%rax, 8), %%r11
            \\ movq %%rdx, %%rsi
            \\ movq %%r8,  %%rdx
            \\ movq %%r9,  %%rcx
            \\ movq 48(%%rbp), %%r8
            \\ movq 56(%%rbp), %%r9
            \\ movq 64(%%rbp), %%rax
            \\ movq %%rax, 0(%%rsp)
            \\ movq 72(%%rbp), %%rax
            \\ movq %%rax, 8(%%rsp)
            \\ movq 80(%%rbp), %%rax
            \\ movq %%rax, 16(%%rsp)
            \\ movq 88(%%rbp), %%rax
            \\ movq %%rax, 24(%%rsp)
            \\ movq 96(%%rbp), %%rax
            \\ movq %%rax, 32(%%rsp)
            \\ movq 104(%%rbp), %%rax
            \\ movq %%rax, 40(%%rsp)
            \\ callq *%%r11
            \\ movdqu 48(%%rsp),  %%xmm6
            \\ movdqu 64(%%rsp),  %%xmm7
            \\ movdqu 80(%%rsp),  %%xmm8
            \\ movdqu 96(%%rsp),  %%xmm9
            \\ movdqu 112(%%rsp), %%xmm10
            \\ movdqu 128(%%rsp), %%xmm11
            \\ movdqu 144(%%rsp), %%xmm12
            \\ movdqu 160(%%rsp), %%xmm13
            \\ movdqu 176(%%rsp), %%xmm14
            \\ movdqu 192(%%rsp), %%xmm15
            \\ addq $208, %%rsp
            \\ popq %%rsi
            \\ popq %%rdi
            \\ popq %%rbp
            \\ retq
        );
    } else {
        unreachable;
    }
}

/// Win64 MSVC hidden-return-pointer (8-byte struct like CSteamID / CGameID) -> SysV rax return.
/// On entry:
///   rax = target Linux vtable slot index
///   rcx = *ProxyObject
///   rdx = out_ptr (*u64 hidden return buffer)
///   r8, r9, [rsp+40..] = Win64 args 1..6
/// Stores SysV `rax` into `*out_ptr` and returns `out_ptr` in `rax`.
fn trampolineSret8() callconv(.naked) void {
    if (builtin.cpu.arch == .x86_64) {
        asm volatile (
            \\ pushq %%rbp
            \\ movq %%rsp, %%rbp
            \\ pushq %%rdi
            \\ pushq %%rsi
            \\ subq $208, %%rsp
            \\ movdqu %%xmm6,  48(%%rsp)
            \\ movdqu %%xmm7,  64(%%rsp)
            \\ movdqu %%xmm8,  80(%%rsp)
            \\ movdqu %%xmm9,  96(%%rsp)
            \\ movdqu %%xmm10, 112(%%rsp)
            \\ movdqu %%xmm11, 128(%%rsp)
            \\ movdqu %%xmm12, 144(%%rsp)
            \\ movdqu %%xmm13, 160(%%rsp)
            \\ movdqu %%xmm14, 176(%%rsp)
            \\ movdqu %%xmm15, 192(%%rsp)
            \\ movq %%rdx, 40(%%rsp)
            \\ movq 8(%%rcx), %%rdi
            \\ movq (%%rdi), %%r10
            \\ movq (%%r10, %%rax, 8), %%r11
            \\ movq %%r8,  %%rsi
            \\ movq %%r9,  %%rdx
            \\ movq 48(%%rbp), %%rcx
            \\ movq 56(%%rbp), %%r8
            \\ movq 64(%%rbp), %%r9
            \\ movq 72(%%rbp), %%rax
            \\ movq %%rax, 0(%%rsp)
            \\ movq 80(%%rbp), %%rax
            \\ movq %%rax, 8(%%rsp)
            \\ movq 88(%%rbp), %%rax
            \\ movq %%rax, 16(%%rsp)
            \\ callq *%%r11
            \\ movq 40(%%rsp), %%rcx
            \\ movq %%rax, (%%rcx)
            \\ movq %%rcx, %%rax
            \\ movdqu 48(%%rsp),  %%xmm6
            \\ movdqu 64(%%rsp),  %%xmm7
            \\ movdqu 80(%%rsp),  %%xmm8
            \\ movdqu 96(%%rsp),  %%xmm9
            \\ movdqu 112(%%rsp), %%xmm10
            \\ movdqu 128(%%rsp), %%xmm11
            \\ movdqu 144(%%rsp), %%xmm12
            \\ movdqu 160(%%rsp), %%xmm13
            \\ movdqu 176(%%rsp), %%xmm14
            \\ movdqu 192(%%rsp), %%xmm15
            \\ addq $208, %%rsp
            \\ popq %%rsi
            \\ popq %%rdi
            \\ popq %%rbp
            \\ retq
        );
    } else {
        unreachable;
    }
}

fn makeStdSlotThunk(comptime linux_slot: usize) ?*const anyopaque {
    if (builtin.cpu.arch != .x86_64) return null;
    const S = struct {
        fn entry() callconv(.naked) void {
            asm volatile (std.fmt.comptimePrint("movq ${d}, %%rax\njmp %[tgt:P]\n", .{linux_slot})
                :
                : [tgt] "X" (&trampolineStd),
            );
        }
    };
    return @ptrCast(&S.entry);
}

fn makeSret8SlotThunk(comptime linux_slot: usize) ?*const anyopaque {
    if (builtin.cpu.arch != .x86_64) return null;
    const S = struct {
        fn entry() callconv(.naked) void {
            asm volatile (std.fmt.comptimePrint("movq ${d}, %%rax\njmp %[tgt:P]\n", .{linux_slot})
                :
                : [tgt] "X" (&trampolineSret8),
            );
        }
    };
    return @ptrCast(&S.entry);
}

fn buildGenericVtable() [MAX_SLOTS]?*const anyopaque {
    var vt: [MAX_SLOTS]?*const anyopaque = undefined;
    inline for (0..MAX_SLOTS) |i| {
        vt[i] = makeStdSlotThunk(i);
    }
    return vt;
}

// ---------------------------------------------------------------------------
// ISteamClient getter wrappers & WarningMessageHook callback bridge
// ---------------------------------------------------------------------------

const WinWarningHookFn = *const fn (i32, ?[*:0]const u8) callconv(win64_cc) void;
var g_win_warning_hook: ?WinWarningHookFn = null;

fn sysvWarningHookAdapter(severity: i32, msg: ?[*:0]const u8) callconv(.c) void {
    if (g_win_warning_hook) |hook| {
        hook(severity, msg);
    }
}

fn makeSetWarningHookThunk(comptime linux_slot: usize) ?*const anyopaque {
    const S = struct {
        fn thunk(proxy: *ProxyObject, hook: ?WinWarningHookFn) callconv(win64_cc) void {
            g_win_warning_hook = hook;
            const real_vt: [*]const usize = @ptrCast(@alignCast(@as(*const *const usize, @ptrCast(@alignCast(proxy.real_obj))).*));
            const SysVHook = *const fn (i32, ?[*:0]const u8) callconv(.c) void;
            const SetFn = *const fn (*anyopaque, ?SysVHook) callconv(.c) void;
            const f: SetFn = @ptrFromInt(real_vt[linux_slot]);
            f(proxy.real_obj, if (hook != null) &sysvWarningHookAdapter else null);
        }
    };
    return @ptrCast(&S.thunk);
}

fn makeClientGet3Thunk(comptime linux_slot: usize) ?*const anyopaque {
    const S = struct {
        fn thunk(proxy: *ProxyObject, h_user: i32, h_pipe: i32, ver_c: ?[*:0]const u8) callconv(win64_cc) ?*anyopaque {
            const real_vt: [*]const usize = @ptrCast(@alignCast(@as(*const *const usize, @ptrCast(@alignCast(proxy.real_obj))).*));
            const GetFn = *const fn (*anyopaque, i32, i32, ?[*:0]const u8) callconv(.c) ?*anyopaque;
            const f: GetFn = @ptrFromInt(real_vt[linux_slot]);
            const raw = f(proxy.real_obj, h_user, h_pipe, ver_c);
            const name = if (ver_c) |s| std.mem.span(s) else "";
            const wrapped = wrapInterface(raw, name);
            if (traceEnabled()) {
                std.debug.print("vodka-steam: ISteamClient[{d}](\"{s}\") -> raw=0x{x} proxy=0x{x}\n", .{
                    linux_slot,
                    name,
                    @intFromPtr(raw),
                    @intFromPtr(wrapped),
                });
            }
            return wrapped;
        }
    };
    return @ptrCast(&S.thunk);
}

fn makeClientGet2Thunk(comptime linux_slot: usize) ?*const anyopaque {
    const S = struct {
        fn thunk(proxy: *ProxyObject, h_pipe: i32, ver_c: ?[*:0]const u8) callconv(win64_cc) ?*anyopaque {
            const real_vt: [*]const usize = @ptrCast(@alignCast(@as(*const *const usize, @ptrCast(@alignCast(proxy.real_obj))).*));
            const GetFn = *const fn (*anyopaque, i32, ?[*:0]const u8) callconv(.c) ?*anyopaque;
            const f: GetFn = @ptrFromInt(real_vt[linux_slot]);
            const raw = f(proxy.real_obj, h_pipe, ver_c);
            const name = if (ver_c) |s| std.mem.span(s) else "";
            const wrapped = wrapInterface(raw, name);
            if (traceEnabled()) {
                std.debug.print("vodka-steam: ISteamClient[{d}](\"{s}\") -> raw=0x{x} proxy=0x{x}\n", .{
                    linux_slot,
                    name,
                    @intFromPtr(raw),
                    @intFromPtr(wrapped),
                });
            }
            return wrapped;
        }
    };
    return @ptrCast(&S.thunk);
}

// ---------------------------------------------------------------------------
// ISteamUserStats float/double argument thunks
// ---------------------------------------------------------------------------

fn thunkUserStatsSetStatFloat(proxy: *ProxyObject, name: ?[*:0]const u8, val: f32) callconv(win64_cc) bool {
    const real_vt: [*]const usize = @ptrCast(@alignCast(@as(*const *const usize, @ptrCast(@alignCast(proxy.real_obj))).*));
    // Linux GCC slot 4 = SetStat(const char*, float)
    const F = *const fn (*anyopaque, ?[*:0]const u8, f32) callconv(.c) bool;
    const f: F = @ptrFromInt(real_vt[4]);
    return f(proxy.real_obj, name, val);
}

fn thunkUserStatsUpdateAvgRateStat(proxy: *ProxyObject, name: ?[*:0]const u8, count: f32, session_len: f64) callconv(win64_cc) bool {
    const real_vt: [*]const usize = @ptrCast(@alignCast(@as(*const *const usize, @ptrCast(@alignCast(proxy.real_obj))).*));
    const F = *const fn (*anyopaque, ?[*:0]const u8, f32, f64) callconv(.c) bool;
    const f: F = @ptrFromInt(real_vt[5]);
    return f(proxy.real_obj, name, count, session_len);
}

// ---------------------------------------------------------------------------
// Per-interface specialized vtables
// ---------------------------------------------------------------------------

fn makeClientCreatePipeThunk() ?*const anyopaque {
    const S = struct {
        fn thunk(proxy: *ProxyObject) callconv(win64_cc) i32 {
            const real_vt: [*]const usize = @ptrCast(@alignCast(@as(*const *const usize, @ptrCast(@alignCast(proxy.real_obj))).*));
            const F = *const fn (*anyopaque) callconv(.c) i32;
            const f: F = @ptrFromInt(real_vt[0]);
            const pipe = f(proxy.real_obj);
            if (traceEnabled()) {
                std.debug.print("vodka-steam: ISteamClient::CreateSteamPipe() -> {d}\n", .{pipe});
            }
            return pipe;
        }
    };
    return @ptrCast(&S.thunk);
}

fn makeClientConnectUserThunk() ?*const anyopaque {
    const S = struct {
        fn thunk(proxy: *ProxyObject, h_pipe: i32) callconv(win64_cc) i32 {
            const real_vt: [*]const usize = @ptrCast(@alignCast(@as(*const *const usize, @ptrCast(@alignCast(proxy.real_obj))).*));
            const F = *const fn (*anyopaque, i32) callconv(.c) i32;
            const f: F = @ptrFromInt(real_vt[2]);
            const user = f(proxy.real_obj, h_pipe);
            if (traceEnabled()) {
                std.debug.print("vodka-steam: ISteamClient::ConnectToGlobalUser({d}) -> {d}\n", .{ h_pipe, user });
            }
            return user;
        }
    };
    return @ptrCast(&S.thunk);
}

fn makeClientMiscSlotThunk(comptime linux_slot: usize) ?*const anyopaque {
    const S = struct {
        fn thunk(proxy: *ProxyObject, a1: usize, a2: usize, a3: usize) callconv(win64_cc) usize {
            const real_vt: [*]const usize = @ptrCast(@alignCast(@as(*const *const usize, @ptrCast(@alignCast(proxy.real_obj))).*));
            const F = *const fn (*anyopaque, usize, usize, usize) callconv(.c) usize;
            const f: F = @ptrFromInt(real_vt[linux_slot]);
            const ret = f(proxy.real_obj, a1, a2, a3);
            if (traceEnabled()) {
                std.debug.print("vodka-steam: ISteamClient(v{d})[{d}](0x{x}, 0x{x}, 0x{x}) -> 0x{x}\n", .{
                    proxy.version,
                    linux_slot,
                    a1,
                    a2,
                    a3,
                    ret,
                });
            }
            return ret;
        }
    };
    return @ptrCast(&S.thunk);
}

fn buildClientV17Vtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    const misc_slots = [_]usize{ 1, 3, 4, 7, 19, 20, 22, 31, 32, 33, 37, 38, 39, 40 };
    inline for (misc_slots) |s| vt[s] = makeClientMiscSlotThunk(s);
    vt[0] = makeClientCreatePipeThunk();
    vt[2] = makeClientConnectUserThunk();
    const getters3 = [_]usize{ 5, 6, 8, 10, 11, 12, 13, 14, 15, 16, 17, 18, 23, 24, 25, 26, 27, 28, 29, 30, 34, 35, 36 };
    inline for (getters3) |s| vt[s] = makeClientGet3Thunk(s);
    vt[9] = makeClientGet2Thunk(9); // GetISteamUtils(pipe, ver)
    vt[21] = makeSetWarningHookThunk(21);
    return vt;
}

fn buildClientV18PlusVtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    const misc_slots = [_]usize{ 1, 3, 4, 7, 20, 21, 23, 32, 33, 34, 41, 42 };
    inline for (misc_slots) |s| vt[s] = makeClientMiscSlotThunk(s);
    vt[0] = makeClientCreatePipeThunk();
    vt[2] = makeClientConnectUserThunk();
    const getters3 = [_]usize{ 5, 6, 8, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 24, 25, 26, 27, 28, 29, 30, 31, 35, 36, 37, 38, 39, 40 };
    inline for (getters3) |s| vt[s] = makeClientGet3Thunk(s);
    vt[9] = makeClientGet2Thunk(9); // GetISteamUtils(pipe, ver)
    vt[22] = makeSetWarningHookThunk(22);
    return vt;
}

fn buildUserVtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    vt[2] = makeSret8SlotThunk(2); // GetSteamID() -> CSteamID
    return vt;
}

// ISteamFriends — THE FRIENDSHIP & INVITE TELEGRAPH SWITCHBOARD.
// On Windows x64, MSVC demands a secret hidden pointer (`rdx`) for every 8-byte `CSteamID`
// return value, whereas Linux GCC just yeets it straight back in `rax` like a frisbee.
// Wrap all `CSteamID`-returning slots in `makeSret8SlotThunk` so friend lookups, clan rosters,
// and `ActivateGameOverlayInviteDialog` / `InviteUserToGame` (standard slots) glide smoothly
// into the host Steam client without launching your friends list into orbit.
fn buildFriendsVtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    vt[4] = makeSret8SlotThunk(4); // GetFriendByIndex()
    vt[19] = makeSret8SlotThunk(19); // GetClanByIndex()
    vt[25] = makeSret8SlotThunk(25); // GetFriendFromSourceByIndex()
    vt[39] = makeSret8SlotThunk(39); // GetClanOwner()
    vt[41] = makeSret8SlotThunk(41); // GetClanOfficerByIndex()
    vt[51] = makeSret8SlotThunk(51); // GetCoplayFriend()
    vt[57] = makeSret8SlotThunk(57); // GetChatMemberByIndex()
    return vt;
}

// ISteamMatchmaking — THE MULTIPLAYER LOBBY BOUNCER & INVITE GATEKEEPER.
// Handles `CreateLobby`, `JoinLobby`, `InviteUserToLobby`, `SetLobbyData`, and lobby member
// iteration across ANY Steamworks game. The three `CSteamID`-returning slots get the deluxe
// `sret8` velvet cushion so nobody accidentally joins lobby ID `0xCCCCCCCCCCCCCCCC`.
fn buildMatchmakingVtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    vt[12] = makeSret8SlotThunk(12); // GetLobbyByIndex()
    vt[18] = makeSret8SlotThunk(18); // GetLobbyMemberByIndex()
    vt[35] = makeSret8SlotThunk(35); // GetLobbyOwner()
    return vt;
}

fn buildAppsVtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    vt[20] = makeSret8SlotThunk(20); // GetAppOwner()
    return vt;
}

fn buildUserStatsVtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    // MSVC reverses adjacent overloaded virtual methods relative to GCC/Itanium ABI:
    vt[1] = makeStdSlotThunk(2); // Win GetStat(float*) -> Linux slot 2
    vt[2] = makeStdSlotThunk(1); // Win GetStat(int32*) -> Linux slot 1
    vt[3] = @ptrCast(&thunkUserStatsSetStatFloat); // Win SetStat(float) -> Linux slot 4
    vt[4] = makeStdSlotThunk(3); // Win SetStat(int32) -> Linux slot 3
    vt[5] = @ptrCast(&thunkUserStatsUpdateAvgRateStat);
    vt[14] = makeStdSlotThunk(15); // Win GetUserStat(float*) -> Linux slot 15
    vt[15] = makeStdSlotThunk(14); // Win GetUserStat(int32*) -> Linux slot 14
    vt[31] = makeStdSlotThunk(32); // Win GetGlobalStat(double*) -> Linux slot 32
    vt[32] = makeStdSlotThunk(31); // Win GetGlobalStat(int64*) -> Linux slot 31
    vt[33] = makeStdSlotThunk(34); // Win GetGlobalStatHistory(double*) -> Linux slot 34
    vt[34] = makeStdSlotThunk(33); // Win GetGlobalStatHistory(int64*) -> Linux slot 33
    return vt;
}

fn buildUtilsV9Vtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    vt[16] = makeSetWarningHookThunk(16); // SetWarningMessageHook() in SteamUtils009
    return vt;
}

fn buildUtilsV10Vtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    vt[15] = makeSetWarningHookThunk(15); // SetWarningMessageHook() in SteamUtils010
    return vt;
}

fn buildGameServerVtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    vt[8] = makeSret8SlotThunk(8); // GetSteamID()
    return vt;
}

const g_vtable_generic: [MAX_SLOTS]?*const anyopaque = buildGenericVtable();
const g_vtable_client_v17: [MAX_SLOTS]?*const anyopaque = buildClientV17Vtable();
const g_vtable_client_v18plus: [MAX_SLOTS]?*const anyopaque = buildClientV18PlusVtable();
const g_vtable_user: [MAX_SLOTS]?*const anyopaque = buildUserVtable();
const g_vtable_friends: [MAX_SLOTS]?*const anyopaque = buildFriendsVtable();
const g_vtable_matchmaking: [MAX_SLOTS]?*const anyopaque = buildMatchmakingVtable();
const g_vtable_apps: [MAX_SLOTS]?*const anyopaque = buildAppsVtable();
const g_vtable_user_stats: [MAX_SLOTS]?*const anyopaque = buildUserStatsVtable();
const g_vtable_utils_v9: [MAX_SLOTS]?*const anyopaque = buildUtilsV9Vtable();
const g_vtable_utils_v10: [MAX_SLOTS]?*const anyopaque = buildUtilsV10Vtable();
const g_vtable_game_server: [MAX_SLOTS]?*const anyopaque = buildGameServerVtable();

// ---------------------------------------------------------------------------
// Universal Steam Invite, Lobby, P2P & Callback ABI Repacker (pack(4) -> pack(8))
// ---------------------------------------------------------------------------
//
// WELCOME TO THE INTERDIMENSIONAL STRUCT-PADDING BUREAUCRACY DEPARTMENT.
//
// On Linux x86-64, the host `steamclient.so` ships its Steamworks callback payloads
// tightly vacuum-sealed in `#pragma pack(4)` like sardines in a Soviet submarine.
// Meanwhile, Windows x64 `steam_api64.dll` expects `#pragma pack(8)` — luxurious
// 8-byte memory condos with breathing room for every 64-bit `CSteamID` and
// `SteamLeaderboard_t` to stretch its legs and drink an espresso.
//
// Without this bureaucratic customs checkpoint:
//   - A friend sends you a Steam Invite (`GameLobbyJoinRequested_t`, ID 333).
//   - Your game shouts "HOT DOG, LET'S JOIN!" and calls `JoinLobby()`.
//   - Linux replies with a 20-byte `LobbyEnter_t` (ID 504), while Windows holds
//     out a 24-byte velvet pillow and refuses to touch the 20-byte peasant scroll.
//   - Result: You stand alone in the Space Rig forever, staring at a mute jukebox
//     while your friends fight giant alien spiders without you.
//
// Below, a crack team of unpaid hexadecimal raccoons intercepts EVERY invite,
// lobby, friend, P2P, achievement, and leaderboard callback crossing the border,
// inflates the 4-byte voids with artisanal zero-bytes, adjusts `SteamAPICallCompleted_t`
// (ID 703) size receipts, and translates `Steam_GetAPICallResult` requests in reverse
// so ANY Win64 Steam game gets native cross-platform invites & lobbies for free.

threadlocal var g_repack_buf: [512]u8 = @splat(0);

/// Returns the expected Win64 `pack(8)` byte size for a Linux `pack(4)` Steamworks
/// callback payload. Unchanged callbacks pass straight through untouched like
/// law-abiding citizens at airport security.
pub fn win64CallbackSize(i_callback: i32, linux_sz: u32) u32 {
    return switch (i_callback) {
        // Tail-padded structs: Linux packs to 4 bytes, Win64 insists on 8-byte feng shui
        // so the compiler doesn't wake up in a cold sweat at 3 AM.
        304, // PersonaStateChange_t:        [u64:0][i32:8]                     (12 -> 16)
        336, // FriendRichPresenceUpdate_t:  [u64:0][u32:8]                     (12 -> 16)
        343, // GameConnectedFriendChatMsg_t:[u64:0][i32:8]                     (12 -> 16)
        1104, // LeaderboardFindResult_t:    [u64:0][u8:8]                      (12 -> 16)
        1203, // P2PSessionConnectFail_t:    [u64:0][u8:8]                      (12 -> 16)
        => if (linux_sz == 12) 16 else linux_sz,

        334, // AvatarImageLoaded_t:         [u64:0][i32:8][i32:12][i32:16]     (20 -> 24)
        504, // LobbyEnter_t (THE INVITE VIP TICKET!): [u64:0][u32:8][u8:12][u32:16] (20 -> 24)
        505, // LobbyDataUpdate_t (session gossip):    [u64:0][u64:8][u8:16]    (20 -> 24)
        512, // LobbyKicked_t (bouncer ejection slip): [u64:0][u64:8][u8:16]    (20 -> 24)
        1105, // LeaderboardScoresDownloaded_t:        [u64:0][u64:8][i32:16]   (20 -> 24)
        => if (linux_sz == 20) 24 else linux_sz,

        506, // LobbyChatUpdate_t (who entered/left the tavern): [u64*3][u32:24] (28 -> 32)
        => if (linux_sz == 28) 32 else linux_sz,

        1103, // UserAchievementStored_t (shiny digital trophy): [u64:0][u8:8][char[128]:9][u32:140][u32:144] (148 -> 152)
        => if (linux_sz == 148) 152 else linux_sz,

        // Mid-padded structs: a wild 64-bit integer appeared right after a 32-bit/8-bit field,
        // causing MSVC to insert 4 bytes of ceremonial velvet rope right in the middle.
        143, // ValidateAuthTicketResponse_t: [u64:0][u32:8][u64:12->16]        (20 -> 24)
        1101, // UserStatsReceived_t:         [u64:0][u32:8][u64:12->16]        (20 -> 24)
        => if (linux_sz == 20) 24 else linux_sz,

        344, // FriendsGetFollowerCount_t:    [u32:0][u64:4->8][i32:12->16]     (16 -> 24)
        345, // FriendsIsFollowing_t:         [u32:0][u64:4->8][u8:12->16]      (16 -> 24)
        => if (linux_sz == 16) 24 else linux_sz,

        513, // LobbyCreated_t (the sacred deed to a new multiplayer lobby): [u32:0][u64:4->8] (12 -> 16)
        => if (linux_sz == 12) 16 else linux_sz,

        1106, // LeaderboardScoreUploaded_t:  [u8:0][u64:4->8][i32:12->16][u8:16->20][i32:20->24][i32:24->28] (28 -> 32)
        => if (linux_sz == 28) 32 else linux_sz,

        else => linux_sz,
    };
}

/// Inverse customs calculator: given the Win64 `pack(8)` size that a game's
/// `steam_api64.dll` demanded in `Steam_GetAPICallResult`, returns the smaller
/// Linux `pack(4)` size that `steamclient.so` actually expects to fill.
/// Think of it as translating "one venti oat-milk lobby" back into "12 bytes, boss."
pub fn linuxCallbackSize(i_callback: i32, win64_sz: i32) i32 {
    return switch (i_callback) {
        304, 336, 343, 513, 1104, 1203 => if (win64_sz == 16) 12 else win64_sz,
        143, 334, 504, 505, 512, 1101, 1105 => if (win64_sz == 24) 20 else win64_sz,
        344, 345 => if (win64_sz == 24) 16 else win64_sz,
        506, 1106 => if (win64_sz == 32) 28 else win64_sz,
        1103 => if (win64_sz == 152) 148 else win64_sz,
        else => win64_sz,
    };
}

/// Converts Linux `pack(4)` callback payloads to Windows x64 `pack(8)` layout.
/// Returns `true` if repacked into `dst` (with the shiny new byte count in `out_len`).
/// Note: `GameLobbyJoinRequested_t` (333, 16 bytes), `LobbyInvite_t` (503, 24 bytes),
/// `LobbyGameCreated_t` (509, 24 bytes), and `GameRichPresenceJoinRequested_t` (337, 264 bytes)
/// are ALREADY naturally 8-byte aligned on both planets, so they breeze through customs
/// with zero surgical intervention — we still trace invite/lobby events when requested!
pub fn repackLinuxToWin64Callback(i_callback: i32, src: []const u8, dst: []u8, out_len: *i32) bool {
    switch (i_callback) {
        // Group A: Pure tail-padding diplomats. Every field sits at the exact same offset;
        // we just bolt 4 fresh zeroes onto the caboose so Win64's sizeof() stops crying.
        304, 336, 343, 1104, 1203 => {
            if (src.len == 12 and dst.len >= 16) {
                @memset(dst[0..16], 0);
                @memcpy(dst[0..12], src[0..12]);
                out_len.* = 16;
                return true;
            }
        },
        334, 504, 505, 512, 1105 => {
            if (src.len == 20 and dst.len >= 24) {
                @memset(dst[0..24], 0);
                @memcpy(dst[0..20], src[0..20]);
                out_len.* = 24;
                return true;
            }
        },
        506 => {
            if (src.len == 28 and dst.len >= 32) {
                @memset(dst[0..32], 0);
                @memcpy(dst[0..28], src[0..28]);
                out_len.* = 32;
                return true;
            }
        },
        1103 => {
            if (src.len == 148 and dst.len >= 152) {
                @memset(dst[0..152], 0);
                @memcpy(dst[0..148], src[0..148]);
                out_len.* = 152;
                return true;
            }
        },

        // Group B: Mid-struct tectonic shifts. We pry open the struct with a crowbar,
        // slide the 64-bit integer 4 bytes eastward into its rightful 8-byte sanctuary,
        // and pray the byte-order gods smile upon our multiplayer session.
        143, 1101 => {
            // [u64:0][u32:8][u64:12] (20) -> [u64:0][u32:8][pad:12..16][u64:16] (24)
            if (src.len == 20 and dst.len >= 24) {
                @memset(dst[0..24], 0);
                @memcpy(dst[0..12], src[0..12]);
                @memcpy(dst[16..24], src[12..20]);
                out_len.* = 24;
                return true;
            }
        },
        344, 345 => {
            // [u32:0][u64:4][i32/u8:12] (16) -> [u32:0][pad:4..8][u64:8][i32/u8:16][pad:20..24] (24)
            if (src.len == 16 and dst.len >= 24) {
                @memset(dst[0..24], 0);
                @memcpy(dst[0..4], src[0..4]);
                @memcpy(dst[8..20], src[4..16]);
                out_len.* = 24;
                return true;
            }
        },
        513 => {
            // LobbyCreated_t: [u32:0][u64:4] (12) -> [u32:0][pad:4..8][u64:8] (16)
            // Without these 4 bytes of cosmic lint, every newly forged lobby ID gets bit-shredded.
            if (src.len == 12 and dst.len >= 16) {
                @memset(dst[0..16], 0);
                @memcpy(dst[0..4], src[0..4]);
                @memcpy(dst[8..16], src[4..12]);
                out_len.* = 16;
                return true;
            }
        },
        1106 => {
            // LeaderboardScoreUploaded_t:
            // Linux: [u8:0][pad:1..4][u64:4][i32:12][u8:16][pad:17..20][i32:20][i32:24] (28)
            // Win64: [u8:0][pad:1..8][u64:8][i32:16][u8:20][pad:21..24][i32:24][i32:28] (32)
            // Literally the first 4 bytes stay put, 4 zeroes parachute in, and bytes 4..28 scoot over!
            if (src.len == 28 and dst.len >= 32) {
                @memset(dst[0..32], 0);
                @memcpy(dst[0..4], src[0..4]);
                @memcpy(dst[8..32], src[4..28]);
                out_len.* = 32;
                return true;
            }
        },

        // Group C: The Master Receipt Forger (`SteamAPICallCompleted_t`, ID 703).
        // When an async call like `JoinLobby` (504) or `CreateLobby` (513) finishes,
        // Steam hands the game a claim ticket saying "your luggage weighs 20 bytes."
        // We politely scribble "24 bytes" over it with a Sharpie before the game checks
        // its suitcase size and throws a tantrum.
        703 => {
            if (src.len == 16 and dst.len >= 16) {
                const inner_cb = std.mem.readInt(i32, src[8..12], .little);
                const inner_sz = std.mem.readInt(u32, src[12..16], .little);
                const adj = win64CallbackSize(inner_cb, inner_sz);
                if (adj != inner_sz) {
                    @memcpy(dst[0..16], src[0..16]);
                    std.mem.writeInt(u32, dst[12..16], adj, .little);
                    out_len.* = 16;
                    return true;
                }
            }
        },
        else => {},
    }
    return false;
}

// ---------------------------------------------------------------------------
// Exported Win64 thunks for synthetic `steamclient64.dll`
// ---------------------------------------------------------------------------

pub fn thunkCreateInterface(name_c: ?[*:0]const u8, ret_code: ?*i32) callconv(win64_cc) ?*anyopaque {
    if (!ensureLoaded()) {
        if (ret_code) |rc| rc.* = 1;
        return null;
    }
    const ci = g_host.create_interface orelse {
        if (ret_code) |rc| rc.* = 1;
        return null;
    };
    const n = name_c orelse return null;
    const raw = ci(n, ret_code);
    const name = std.mem.span(n);
    const wrapped = wrapInterface(raw, name);
    if (traceEnabled()) {
        const rc_val: i32 = if (ret_code) |rc| rc.* else 0;
        std.debug.print("vodka-steam: CreateInterface(\"{s}\") -> raw=0x{x} proxy=0x{x} rc={d}\n", .{
            name,
            @intFromPtr(raw),
            @intFromPtr(wrapped),
            rc_val,
        });
    }
    return wrapped;
}

pub fn thunkSteamBGetCallback(pipe: i32, msg: ?*CallbackMsg) callconv(win64_cc) bool {
    const m = msg orelse return false;
    if (!ensureLoaded()) return false;
    const f = g_host.b_get_callback orelse return false;
    const ok = f(pipe, m);
    if (ok) {
        // Carrier pigeon has landed from host `steamclient.so`! Inspect its parchment
        // (up to 512 bytes so even 264-byte Rich Presence invites fit without folding)
        // and inflate any pack(4) Linux scroll into a plump Win64 pack(8) dossier.
        if (m.pub_param) |ptr| {
            if (m.cub_param > 0 and m.cub_param <= g_repack_buf.len) {
                var new_len: i32 = m.cub_param;
                if (repackLinuxToWin64Callback(m.i_callback, ptr[0..@intCast(m.cub_param)], &g_repack_buf, &new_len)) {
                    m.pub_param = &g_repack_buf;
                    m.cub_param = new_len;
                }
            }
        }
        if (traceEnabled()) {
            // Sound the ceremonial foghorn when a Steam Invite or Lobby event arrives!
            const tag: []const u8 = switch (m.i_callback) {
                333 => " [INVITE: GameLobbyJoinRequested_t — drop everything, friends await!]",
                337 => " [INVITE: GameRichPresenceJoinRequested_t — fancy tuxedo invite!]",
                503 => " [INVITE: LobbyInvite_t — a wild lobby summons you!]",
                504 => " [LOBBY: LobbyEnter_t — kicking open the saloon doors!]",
                505 => " [LOBBY: LobbyDataUpdate_t]",
                506 => " [LOBBY: LobbyChatUpdate_t]",
                513 => " [LOBBY: LobbyCreated_t — freshly minted multiplayer hangout!]",
                else => "",
            };
            std.debug.print("vodka-steam: Steam_BGetCallback(pipe={d}) -> id={d} size={d}{s}\n", .{
                pipe,
                m.i_callback,
                m.cub_param,
                tag,
            });
        }
    }
    return ok;
}

pub fn thunkSteamFreeLastCallback(pipe: i32) callconv(win64_cc) void {
    if (!ensureLoaded()) return;
    if (g_host.free_last_callback) |f| f(pipe);
}

pub fn thunkSteamGetAPICallResult(
    pipe: i32,
    call_handle: u64,
    out_buf: ?[*]u8,
    cub_callback: i32,
    i_callback_expected: i32,
    pb_failed: ?*u8,
) callconv(win64_cc) bool {
    if (!ensureLoaded()) return false;
    const f = g_host.get_api_call_result orelse return false;

    // Ask the customs calculator how many bytes Linux `steamclient.so` actually expects.
    // If Win64 asked for a 24-byte `LobbyEnter_t` (504) or 16-byte `LobbyCreated_t` (513),
    // we politely request Linux's 20-byte / 12-byte edition into a scratch cauldron, then
    // transmute it into Win64 gold before handing it back to `steam_api64.dll`.
    const linux_sz = linuxCallbackSize(i_callback_expected, cub_callback);

    if (linux_sz != cub_callback and out_buf != null and linux_sz > 0 and linux_sz <= 512) {
        var tmp: [512]u8 = @splat(0);
        const ok = f(pipe, call_handle, &tmp, linux_sz, i_callback_expected, pb_failed);
        if (ok) {
            var new_len: i32 = cub_callback;
            _ = repackLinuxToWin64Callback(
                i_callback_expected,
                tmp[0..@intCast(linux_sz)],
                out_buf.?[0..@intCast(cub_callback)],
                &new_len,
            );
        }
        return ok;
    }

    return f(pipe, call_handle, @ptrCast(out_buf), cub_callback, i_callback_expected, pb_failed);
}

pub fn thunkSteamReleaseTls(thread_exit: i32) callconv(win64_cc) void {
    if (!ensureLoaded()) return;
    if (g_host.release_tls) |f| f(thread_exit);
}

pub fn thunkSteamCreatePipe() callconv(win64_cc) i32 {
    if (!ensureLoaded()) return 0;
    return if (g_host.create_pipe) |f| f() else 0;
}

pub fn thunkSteamReleasePipe(pipe: i32) callconv(win64_cc) bool {
    if (!ensureLoaded()) return false;
    return if (g_host.release_pipe) |f| f(pipe) else false;
}

pub fn thunkSteamConnectGlobalUser(pipe: i32) callconv(win64_cc) i32 {
    if (!ensureLoaded()) return 0;
    return if (g_host.connect_global_user) |f| f(pipe) else 0;
}

pub fn thunkSteamCreateGlobalUser(pipe: ?*i32) callconv(win64_cc) i32 {
    if (!ensureLoaded()) return 0;
    return if (g_host.create_global_user) |f| f(pipe) else 0;
}

pub fn thunkSteamCreateLocalUser(pipe: ?*i32, acct_type: i32) callconv(win64_cc) i32 {
    if (!ensureLoaded()) return 0;
    return if (g_host.create_local_user) |f| f(pipe, acct_type) else 0;
}

pub fn thunkSteamReleaseUser(pipe: i32, user: i32) callconv(win64_cc) void {
    if (!ensureLoaded()) return;
    if (g_host.release_user) |f| f(pipe, user);
}

pub fn thunkSteamBConnected(user: i32, pipe: i32) callconv(win64_cc) bool {
    if (!ensureLoaded()) return false;
    return if (g_host.b_connected) |f| f(user, pipe) else false;
}

pub fn thunkSteamBLoggedOn(user: i32, pipe: i32) callconv(win64_cc) bool {
    if (!ensureLoaded()) return false;
    return if (g_host.b_logged_on) |f| f(user, pipe) else false;
}

pub fn thunkSteamLogOn(user: i32, pipe: i32, steam_id: u64) callconv(win64_cc) void {
    if (!ensureLoaded()) return;
    if (g_host.log_on) |f| f(user, pipe, steam_id);
}

pub fn thunkSteamLogOff(user: i32, pipe: i32) callconv(win64_cc) void {
    if (!ensureLoaded()) return;
    if (g_host.log_off) |f| f(user, pipe);
}

pub fn thunkSteamRunCallbacks(pipe: i32, is_server: i32) callconv(win64_cc) void {
    if (!ensureLoaded()) return;
    if (g_host.run_callbacks) |f| f(pipe, is_server);
}

pub fn thunkBreakpadNoop() callconv(win64_cc) void {}

const ExportSpec = struct {
    name: []const u8,
    target: *const fn () callconv(.naked) void,
};

fn exportTargetAddr(idx: usize) usize {
    return switch (idx) {
        0 => @intFromPtr(&thunkBreakpadNoop),
        1 => @intFromPtr(&thunkBreakpadNoop),
        2 => @intFromPtr(&thunkBreakpadNoop),
        3 => @intFromPtr(&thunkBreakpadNoop),
        4 => @intFromPtr(&thunkCreateInterface),
        5 => @intFromPtr(&thunkSteamBConnected),
        6 => @intFromPtr(&thunkSteamBGetCallback),
        7 => @intFromPtr(&thunkSteamBLoggedOn),
        8 => @intFromPtr(&thunkSteamReleasePipe),
        9 => @intFromPtr(&thunkSteamConnectGlobalUser),
        10 => @intFromPtr(&thunkSteamCreateGlobalUser),
        11 => @intFromPtr(&thunkSteamCreateLocalUser),
        12 => @intFromPtr(&thunkSteamCreatePipe),
        13 => @intFromPtr(&thunkSteamFreeLastCallback),
        14 => @intFromPtr(&thunkSteamGetAPICallResult),
        15 => @intFromPtr(&thunkSteamLogOff),
        16 => @intFromPtr(&thunkSteamLogOn),
        17 => @intFromPtr(&thunkSteamReleaseTls),
        18 => @intFromPtr(&thunkSteamReleaseUser),
        19 => @intFromPtr(&thunkSteamRunCallbacks),
        else => @intFromPtr(&thunkBreakpadNoop),
    };
}

// Strictly sorted in ASCII order for PE binary-search export resolution.
const SORTED_EXPORT_NAMES = [_][]const u8{
    "Breakpad_SteamMiniDumpInit",
    "Breakpad_SteamSetSteamID",
    "Breakpad_SteamWriteMiniDumpSetComment",
    "Breakpad_SteamWriteMiniDumpUsingExceptionInfoWithBuildId",
    "CreateInterface",
    "Steam_BConnected",
    "Steam_BGetCallback",
    "Steam_BLoggedOn",
    "Steam_BReleaseSteamPipe",
    "Steam_ConnectToGlobalUser",
    "Steam_CreateGlobalUser",
    "Steam_CreateLocalUser",
    "Steam_CreateSteamPipe",
    "Steam_FreeLastCallback",
    "Steam_GetAPICallResult",
    "Steam_LogOff",
    "Steam_LogOn",
    "Steam_ReleaseThreadLocalMemory",
    "Steam_ReleaseUser",
    "Steam_RunCallbacks",
};

fn populateSyntheticPeImage(img: []u8, image_base: u64) void {
    @memset(img, 0);

    // 1. IMAGE_DOS_HEADER (0x00..0x40)
    std.mem.writeInt(u16, img[0x00..0x02], pe.DOS_MAGIC, .little);
    std.mem.writeInt(u32, img[0x3C..0x40], 0x80, .little);

    // 2. IMAGE_NT_HEADERS64 (0x80..)
    std.mem.writeInt(u32, img[0x80..0x84], pe.PE_SIGNATURE, .little);
    const fh = pe.FileHeader{
        .machine = pe.MACHINE_AMD64,
        .number_of_sections = 2,
        .time_date_stamp = 0x6540_0000,
        .pointer_to_symbol_table = 0,
        .number_of_symbols = 0,
        .size_of_optional_header = 0xF0,
        .characteristics = 0x2022, // EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE | DLL
    };
    @memcpy(img[0x84 .. 0x84 + @sizeOf(pe.FileHeader)], std.mem.asBytes(&fh));

    const opt_off: usize = 0x84 + @sizeOf(pe.FileHeader); // 0x98
    std.mem.writeInt(u16, img[opt_off + 0 ..][0..2], pe.PE64_MAGIC, .little);
    img[opt_off + 2] = 14; // MajorLinkerVersion
    std.mem.writeInt(u32, img[opt_off + 4 ..][0..4], 0x1000, .little); // SizeOfCode
    std.mem.writeInt(u32, img[opt_off + 8 ..][0..4], 0x1000, .little); // SizeOfInitializedData
    std.mem.writeInt(u32, img[opt_off + 16 ..][0..4], 0x1F00, .little); // AddressOfEntryPoint
    std.mem.writeInt(u32, img[opt_off + 20 ..][0..4], 0x1000, .little); // BaseOfCode
    std.mem.writeInt(u64, img[opt_off + 24 ..][0..8], image_base, .little); // ImageBase
    std.mem.writeInt(u32, img[opt_off + 32 ..][0..4], 0x1000, .little); // SectionAlignment
    std.mem.writeInt(u32, img[opt_off + 36 ..][0..4], 0x0200, .little); // FileAlignment
    std.mem.writeInt(u16, img[opt_off + 40 ..][0..2], 6, .little); // MajorOperatingSystemVersion
    std.mem.writeInt(u16, img[opt_off + 48 ..][0..2], 6, .little); // MajorSubsystemVersion
    std.mem.writeInt(u32, img[opt_off + 56 ..][0..4], @intCast(STEAMCLIENT64_IMAGE_SIZE), .little); // SizeOfImage
    std.mem.writeInt(u32, img[opt_off + 60 ..][0..4], 0x0400, .little); // SizeOfHeaders
    std.mem.writeInt(u16, img[opt_off + 68 ..][0..2], 2, .little); // Subsystem = WINDOWS_GUI
    std.mem.writeInt(u16, img[opt_off + 70 ..][0..2], 0x0160, .little); // DllCharacteristics
    std.mem.writeInt(u32, img[opt_off + 108 ..][0..4], 16, .little); // NumberOfRvaAndSizes
    // DataDirectory[0] = EXPORT (.rdata at 0x2000)
    std.mem.writeInt(u32, img[opt_off + 112 ..][0..4], 0x2000, .little);
    std.mem.writeInt(u32, img[opt_off + 116 ..][0..4], 0x0800, .little);

    // 3. Section Headers (0x188..)
    const sec_off = opt_off + 0xF0;
    const sec_text = pe.SectionHeader{
        .name = .{ '.', 't', 'e', 'x', 't', 0, 0, 0 },
        .virtual_size = 0x1000,
        .virtual_address = 0x1000,
        .size_of_raw_data = 0x1000,
        .pointer_to_raw_data = 0x1000,
        .pointer_to_relocations = 0,
        .pointer_to_linenumbers = 0,
        .number_of_relocations = 0,
        .number_of_linenumbers = 0,
        .characteristics = pe.SCN_MEM_READ | pe.SCN_MEM_EXECUTE | 0x00000020,
    };
    const sec_rdata = pe.SectionHeader{
        .name = .{ '.', 'r', 'd', 'a', 't', 'a', 0, 0 },
        .virtual_size = 0x1000,
        .virtual_address = 0x2000,
        .size_of_raw_data = 0x1000,
        .pointer_to_raw_data = 0x2000,
        .pointer_to_relocations = 0,
        .pointer_to_linenumbers = 0,
        .number_of_relocations = 0,
        .number_of_linenumbers = 0,
        .characteristics = pe.SCN_MEM_READ | 0x00000040,
    };
    @memcpy(img[sec_off .. sec_off + @sizeOf(pe.SectionHeader)], std.mem.asBytes(&sec_text));
    @memcpy(img[sec_off + @sizeOf(pe.SectionHeader) .. sec_off + 2 * @sizeOf(pe.SectionHeader)], std.mem.asBytes(&sec_rdata));

    // 4. .text (0x1000..0x2000): standard Win64 prologue tail-call stubs + DllMain
    @memset(img[0x1000..0x2000], 0xCC);
    if (builtin.cpu.arch == .x86_64) {
        for (0..SORTED_EXPORT_NAMES.len) |i| {
            const stub_off = 0x1000 + i * 32;
            const tgt: u64 = @intCast(exportTargetAddr(i));
            // sub rsp, 0x28; movabs rax, tgt; add rsp, 0x28; jmp rax
            img[stub_off + 0] = 0x48;
            img[stub_off + 1] = 0x83;
            img[stub_off + 2] = 0xEC;
            img[stub_off + 3] = 0x28;
            img[stub_off + 4] = 0x48;
            img[stub_off + 5] = 0xB8;
            std.mem.writeInt(u64, img[stub_off + 6 ..][0..8], tgt, .little);
            img[stub_off + 14] = 0x48;
            img[stub_off + 15] = 0x83;
            img[stub_off + 16] = 0xC4;
            img[stub_off + 17] = 0x28;
            img[stub_off + 18] = 0xFF;
            img[stub_off + 19] = 0xE0;
        }
        // DllMain at 0x1F00: mov eax, 1; ret
        img[0x1F00] = 0xB8;
        std.mem.writeInt(u32, img[0x1F01..0x1F05], 1, .little);
        img[0x1F05] = 0xC3;
    }

    // 5. .rdata (0x2000..0x3000): IMAGE_EXPORT_DIRECTORY
    const count: u32 = @intCast(SORTED_EXPORT_NAMES.len);
    const funcs_rva: u32 = 0x2040;
    const names_rva: u32 = 0x2100;
    const ords_rva: u32 = 0x2180;
    const dll_name_rva: u32 = 0x2200;
    const exp = pe.ExportDirectory{
        .characteristics = 0,
        .time_date_stamp = 0x6540_0000,
        .major_version = 0,
        .minor_version = 0,
        .name_rva = dll_name_rva,
        .ordinal_base = 1,
        .number_of_functions = count,
        .number_of_names = count,
        .address_of_functions = funcs_rva,
        .address_of_names = names_rva,
        .address_of_name_ordinals = ords_rva,
    };
    @memcpy(img[0x2000 .. 0x2000 + @sizeOf(pe.ExportDirectory)], std.mem.asBytes(&exp));

    const dll_str = "steamclient64.dll";
    @memcpy(img[dll_name_rva .. dll_name_rva + dll_str.len], dll_str);
    img[dll_name_rva + dll_str.len] = 0;

    var str_cursor: usize = 0x2220;
    for (SORTED_EXPORT_NAMES, 0..) |ename, i| {
        const fn_rva: u32 = @intCast(0x1000 + i * 32);
        std.mem.writeInt(u32, img[funcs_rva + i * 4 ..][0..4], fn_rva, .little);
        std.mem.writeInt(u32, img[names_rva + i * 4 ..][0..4], @intCast(str_cursor), .little);
        std.mem.writeInt(u16, img[ords_rva + i * 2 ..][0..2], @intCast(i), .little);
        @memcpy(img[str_cursor .. str_cursor + ename.len], ename);
        img[str_cursor + ename.len] = 0;
        str_cursor += ename.len + 1;
    }
}

fn writeWin64TailStub(dst: []u8, tgt: u64) void {
    if (builtin.cpu.arch != .x86_64 or dst.len < 20) return;
    dst[0] = 0x48;
    dst[1] = 0x83;
    dst[2] = 0xEC;
    dst[3] = 0x28;
    dst[4] = 0x48;
    dst[5] = 0xB8;
    std.mem.writeInt(u64, dst[6..14], tgt, .little);
    dst[14] = 0x48;
    dst[15] = 0x83;
    dst[16] = 0xC4;
    dst[17] = 0x28;
    dst[18] = 0xFF;
    dst[19] = 0xE0;
}

fn readPosixFileAlloc(alloc: std.mem.Allocator, posix_path: []const u8) ?[]u8 {
    const z = alloc.dupeSentinel(u8, posix_path, 0) catch return null;
    defer alloc.free(z);
    const fd = open(z.ptr, O_RDONLY);
    if (fd < 0) return null;
    defer _ = close(fd);
    const end = lseek(fd, 0, 2);
    if (end <= 0 or end > 128 * 1024 * 1024) return null;
    _ = lseek(fd, 0, 0);
    const sz: usize = @intCast(end);
    const buf = alloc.alloc(u8, sz) catch return null;
    var off: usize = 0;
    while (off < sz) {
        const n = read(fd, buf.ptr + off, sz - off);
        if (n <= 0) {
            alloc.free(buf);
            return null;
        }
        off += @intCast(n);
    }
    return buf;
}

fn tryMapPrefixSteamClientPeLocked() bool {
    const alloc = std.heap.c_allocator;
    var raw_opt: ?[]u8 = null;
    if (path_mod.win32ToPosixAlloc(alloc, "C:\\Program Files (x86)\\Steam\\steamclient64.dll", null)) |p| {
        defer alloc.free(p);
        raw_opt = readPosixFileAlloc(alloc, p);
    } else |_| {}
    if (raw_opt == null and g_so_path_len > "linux64/steamclient.so".len) {
        const root = g_so_path_buf[0 .. g_so_path_len - "linux64/steamclient.so".len];
        var cand: [512]u8 = undefined;
        if (std.fmt.bufPrint(&cand, "{s}legacycompat/steamclient64.dll", .{root})) |cp| {
            raw_opt = readPosixFileAlloc(alloc, cp);
        } else |_| {}
    }
    const raw = raw_opt orelse return false;
    defer alloc.free(raw);

    const info = pe.parsePeHeaders(raw) catch return false;
    if (!info.is_64bit or info.machine != pe.MACHINE_AMD64 or info.size_of_image < 0x2000) return false;

    const map_sz: usize = (info.size_of_image + 0xFFF) & ~@as(usize, 0xFFF);
    const hint: usize = if (info.image_base >= 0x10000) @intCast(info.image_base) else STEAMCLIENT64_HMODULE;
    var mapped = mmap(@ptrFromInt(hint), map_sz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (mapped == MAP_FAILED or mapped == 0) {
        mapped = mmap(@ptrFromInt(STEAMCLIENT64_HMODULE), map_sz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    }
    if (mapped == MAP_FAILED or mapped == 0) {
        mapped = mmap(null, map_sz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (mapped == MAP_FAILED or mapped == 0) return false;
    }

    const img: []u8 = @as([*]u8, @ptrFromInt(mapped))[0..map_sz];
    @memset(img, 0);
    const hdr_copy = @min(@as(usize, info.size_of_headers), @min(raw.len, img.len));
    @memcpy(img[0..hdr_copy], raw[0..hdr_copy]);

    for (0..info.section_count) |i| {
        const sec = pe.getSection(raw, &info, i) catch continue;
        if (sec.size_of_raw_data == 0) continue;
        const dst_off: usize = sec.virtual_address;
        const src_off: usize = sec.pointer_to_raw_data;
        if (src_off >= raw.len or dst_off >= img.len) continue;
        const copy_len = @min(@as(usize, sec.size_of_raw_data), @min(raw.len - src_off, img.len - dst_off));
        @memcpy(img[dst_off .. dst_off + copy_len], raw[src_off .. src_off + copy_len]);
    }

    _ = pe.applyBaseRelocations(img[0..info.size_of_image], &info, @intCast(mapped)) catch {};

    for (SORTED_EXPORT_NAMES, 0..) |ename, idx| {
        if (pe.resolveExport(img[0..info.size_of_image], &info, ename) catch null) |res| {
            switch (res) {
                .rva => |rva| {
                    if (@as(usize, rva) + 20 <= info.size_of_image) {
                        writeWin64TailStub(img[rva .. rva + 20], @intCast(exportTargetAddr(idx)));
                        g_export_addrs[idx] = mapped + rva;
                    }
                },
                .forwarder => {},
            }
        }
    }

    const hdr_pages = (@max(@as(usize, info.size_of_headers), 1) + 0xFFF) & ~@as(usize, 0xFFF);
    _ = mprotect(@ptrFromInt(mapped), @min(hdr_pages, map_sz), PROT_READ);
    for (0..info.section_count) |i| {
        const sec = pe.getSection(raw, &info, i) catch continue;
        const span = @max(sec.virtual_size, sec.size_of_raw_data);
        if (span == 0) continue;
        const page_start = (mapped + sec.virtual_address) & ~@as(usize, 0xFFF);
        const page_end = @min(mapped + map_sz, (mapped + sec.virtual_address + span + 0xFFF) & ~@as(usize, 0xFFF));
        if (page_end <= page_start) continue;
        var prot: c_int = PROT_READ;
        if ((sec.characteristics & pe.SCN_MEM_WRITE) != 0) prot |= PROT_WRITE;
        if ((sec.characteristics & pe.SCN_MEM_EXECUTE) != 0) prot |= PROT_EXEC;
        _ = mprotect(@ptrFromInt(page_start), page_end - page_start, prot);
    }

    g_hmodule_base = mapped;
    g_hmodule_size = map_sz;
    _ = os_thunks.g_vm_epoch.fetchAdd(1, .release);
    if (traceEnabled()) {
        std.debug.print("vodka-steam: mapped prefix steamclient64.dll image at 0x{x}..0x{x} (CreateInterface=0x{x})\n", .{
            mapped,
            mapped + map_sz,
            g_export_addrs[4],
        });
    }
    return true;
}

fn ensureSyntheticPeImageLocked() bool {
    if (g_hmodule_base != 0) return true;
    if (tryMapPrefixSteamClientPeLocked()) return true;
    var mapped = mmap(@ptrFromInt(STEAMCLIENT64_HMODULE), STEAMCLIENT64_IMAGE_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (mapped == MAP_FAILED or mapped == 0) {
        mapped = mmap(null, STEAMCLIENT64_IMAGE_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (mapped == MAP_FAILED or mapped == 0) return false;
    }
    const slice: []u8 = @as([*]u8, @ptrFromInt(mapped))[0..STEAMCLIENT64_IMAGE_SIZE];
    populateSyntheticPeImage(slice, @intCast(mapped));
    for (0..SORTED_EXPORT_NAMES.len) |i| {
        if (builtin.cpu.arch == .x86_64) g_export_addrs[i] = mapped + 0x1000 + i * 32;
    }
    _ = mprotect(@ptrFromInt(mapped), 0x1000, PROT_READ);
    _ = mprotect(@ptrFromInt(mapped + 0x1000), 0x1000, PROT_READ | PROT_EXEC);
    _ = mprotect(@ptrFromInt(mapped + 0x2000), STEAMCLIENT64_IMAGE_SIZE - 0x2000, PROT_READ);
    g_hmodule_base = mapped;
    g_hmodule_size = STEAMCLIENT64_IMAGE_SIZE;
    _ = os_thunks.g_vm_epoch.fetchAdd(1, .release);
    return true;
}

/// Resolves an export by name from the synthetic `steamclient64.dll` module.
pub fn resolveExport(name: []const u8) ?usize {
    for (SORTED_EXPORT_NAMES, 0..) |ename, i| {
        if (std.mem.eql(u8, name, ename)) {
            if (g_export_addrs[i] != 0) return g_export_addrs[i];
            if (g_hmodule_base != 0 and builtin.cpu.arch == .x86_64) {
                return g_hmodule_base + 0x1000 + i * 32;
            }
            return exportTargetAddr(i);
        }
    }
    if (traceEnabled()) {
        std.debug.print("vodka-steam: unresolved steamclient64 export \"{s}\"\n", .{name});
    }
    return null;
}

/// Returns true if `addr` belongs to the `steamclient64.dll` PE image, thunks, or proxy objects.
pub fn ownsAddress(addr: usize) bool {
    if (addr == 0) return false;
    if (containsImageAddress(addr)) return true;
    if (addr == STEAMCLIENT64_HMODULE) return true;
    for (0..SORTED_EXPORT_NAMES.len) |i| {
        if (addr == exportTargetAddr(i)) return true;
    }
    const proxies_start = @intFromPtr(&g_proxies);
    if (addr >= proxies_start and addr < proxies_start + @sizeOf(@TypeOf(g_proxies))) return true;
    return false;
}

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "steam_bridge DLL name matching and interface classification" {
    try std.testing.expect(isSteamClientDllName("steamclient64.dll"));
    try std.testing.expect(isSteamClientDllName("STEAMCLIENT64.DLL"));
    try std.testing.expect(isSteamClientDllName("C:\\Program Files (x86)\\Steam\\steamclient64.dll"));
    try std.testing.expect(!isSteamClientDllName("steam_api64.dll"));
    try std.testing.expect(!isSteamClientDllName("steamclient.dll"));

    try std.testing.expectEqual(InterfaceKind.client_v17, detectInterfaceKind("SteamClient017").kind);
    try std.testing.expectEqual(InterfaceKind.client_v18plus, detectInterfaceKind("SteamClient020").kind);
    try std.testing.expectEqual(InterfaceKind.user, detectInterfaceKind("SteamUser021").kind);
    try std.testing.expectEqual(InterfaceKind.friends, detectInterfaceKind("SteamFriends017").kind);
    try std.testing.expectEqual(InterfaceKind.matchmaking, detectInterfaceKind("SteamMatchMaking009").kind);
    try std.testing.expectEqual(InterfaceKind.generic, detectInterfaceKind("SteamMatchMakingServers002").kind);
    try std.testing.expectEqual(InterfaceKind.apps, detectInterfaceKind("STEAMAPPS_INTERFACE_VERSION008").kind);
    try std.testing.expectEqual(InterfaceKind.user_stats, detectInterfaceKind("STEAMUSERSTATS_INTERFACE_VERSION012").kind);
    try std.testing.expectEqual(InterfaceKind.utils_v10, detectInterfaceKind("SteamUtils010").kind);
    try std.testing.expectEqual(InterfaceKind.utils_v9, detectInterfaceKind("SteamUtils009").kind);
    try std.testing.expectEqual(InterfaceKind.game_server, detectInterfaceKind("SteamGameServer014").kind);
}

test "steam_bridge x86_64 Win64-to-SysV standard and sret8 vtable trampolines" {
    if (builtin.cpu.arch != .x86_64) return;

    const MockCpp = extern struct {
        vtable: [*]const usize,
        magic: u64,
    };

    const MockImpl = struct {
        fn sum7(self: *MockCpp, a1: u64, a2: u64, a3: u64, a4: u64, a5: u64, a6: u64, a7: u64) callconv(.c) u64 {
            return self.magic + a1 + a2 + a3 + a4 + a5 + a6 + a7;
        }
        fn getId(self: *MockCpp, idx: u32, flags: u32) callconv(.c) u64 {
            return self.magic ^ (@as(u64, idx) << 32) ^ @as(u64, flags);
        }
    };

    const real_vt = [_]usize{
        @intFromPtr(&MockImpl.sum7),
        0,
        @intFromPtr(&MockImpl.getId),
    };
    var real_obj = MockCpp{ .vtable = &real_vt, .magic = 0x1000_0000_0000_0000 };
    var proxy = ProxyObject{
        .vtable = &g_vtable_user,
        .real_obj = @ptrCast(&real_obj),
        .kind = @intFromEnum(InterfaceKind.user),
        .version = 21,
    };

    // Slot 0: standard 7-arg Win64 -> SysV call (tests register + stack arg forwarding)
    const WinSum7 = *const fn (*ProxyObject, u64, u64, u64, u64, u64, u64, u64) callconv(win64_cc) u64;
    const f_sum7: WinSum7 = @ptrCast(@alignCast(proxy.vtable[0].?));
    const got_sum = f_sum7(&proxy, 1, 2, 3, 4, 5, 6, 7);
    try std.testing.expectEqual(@as(u64, 0x1000_0000_0000_0000 + 28), got_sum);

    // Slot 2 (ISteamUser::GetSteamID): MSVC hidden out-ptr in rdx -> SysV rax return
    const WinGetId = *const fn (*ProxyObject, *u64, u32, u32) callconv(win64_cc) *u64;
    const f_get_id: WinGetId = @ptrCast(@alignCast(proxy.vtable[2].?));
    var out_id: u64 = 0;
    const ret_ptr = f_get_id(&proxy, &out_id, 0x1234, 0x5678);
    try std.testing.expectEqual(&out_id, ret_ptr);
    try std.testing.expectEqual(@as(u64, 0x1000_0000_0000_0000 ^ (@as(u64, 0x1234) << 32) ^ 0x5678), out_id);
}

test "steam_bridge callback pack(4) to pack(8) repacking" {
    // 1. LobbyCreated_t (513): pack(4) 12 bytes -> pack(8) 16 bytes
    var src12: [12]u8 = @splat(0);
    std.mem.writeInt(u32, src12[0..4], 1, .little);
    std.mem.writeInt(u64, src12[4..12], 0x1122_3344_5566_7788, .little);
    var dst16: [16]u8 = @splat(0xAA);
    var new_len: i32 = 0;
    try std.testing.expect(repackLinuxToWin64Callback(513, &src12, &dst16, &new_len));
    try std.testing.expectEqual(@as(i32, 16), new_len);
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, dst16[0..4], .little));
    try std.testing.expectEqual(@as(u64, 0x1122_3344_5566_7788), std.mem.readInt(u64, dst16[8..16], .little));
    try std.testing.expectEqual(@as(i32, 12), linuxCallbackSize(513, 16));

    // 2. LobbyEnter_t (504 — Steam Invite Join): pack(4) 20 bytes -> pack(8) 24 bytes
    var le_src: [20]u8 = @splat(0);
    std.mem.writeInt(u64, le_src[0..8], 0x0186_0000_DEAD_BEEF, .little);
    std.mem.writeInt(u32, le_src[8..12], 0xFF, .little);
    le_src[12] = 0;
    std.mem.writeInt(u32, le_src[16..20], 1, .little); // k_EChatRoomEnterResponseSuccess
    var le_dst: [24]u8 = @splat(0xCC);
    try std.testing.expect(repackLinuxToWin64Callback(504, &le_src, &le_dst, &new_len));
    try std.testing.expectEqual(@as(i32, 24), new_len);
    try std.testing.expectEqual(@as(u64, 0x0186_0000_DEAD_BEEF), std.mem.readInt(u64, le_dst[0..8], .little));
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, le_dst[16..20], .little));
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, le_dst[20..24], .little));
    try std.testing.expectEqual(@as(i32, 20), linuxCallbackSize(504, 24));

    // 3. LobbyChatUpdate_t (506): pack(4) 28 bytes -> pack(8) 32 bytes
    var lcu_src: [28]u8 = @splat(0);
    std.mem.writeInt(u64, lcu_src[0..8], 0x1001, .little);
    std.mem.writeInt(u64, lcu_src[8..16], 0x2002, .little);
    std.mem.writeInt(u64, lcu_src[16..24], 0x3003, .little);
    std.mem.writeInt(u32, lcu_src[24..28], 1, .little); // Entered
    var lcu_dst: [32]u8 = @splat(0xEE);
    try std.testing.expect(repackLinuxToWin64Callback(506, &lcu_src, &lcu_dst, &new_len));
    try std.testing.expectEqual(@as(i32, 32), new_len);
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, lcu_dst[24..28], .little));
    try std.testing.expectEqual(@as(i32, 28), linuxCallbackSize(506, 32));

    // 4. LeaderboardScoreUploaded_t (1106): pack(4) 28 bytes -> pack(8) 32 bytes (mid-struct shift)
    var lb_src: [28]u8 = @splat(0);
    lb_src[0] = 1; // bSuccess
    std.mem.writeInt(u64, lb_src[4..12], 0xABCD_EF01_2345_6789, .little);
    std.mem.writeInt(i32, lb_src[12..16], 42, .little);
    lb_src[16] = 1; // bScoreChanged
    std.mem.writeInt(i32, lb_src[20..24], 7, .little);
    std.mem.writeInt(i32, lb_src[24..28], 12, .little);
    var lb_dst: [32]u8 = @splat(0x77);
    try std.testing.expect(repackLinuxToWin64Callback(1106, &lb_src, &lb_dst, &new_len));
    try std.testing.expectEqual(@as(i32, 32), new_len);
    try std.testing.expectEqual(@as(u8, 1), lb_dst[0]);
    try std.testing.expectEqual(@as(u64, 0xABCD_EF01_2345_6789), std.mem.readInt(u64, lb_dst[8..16], .little));
    try std.testing.expectEqual(@as(i32, 42), std.mem.readInt(i32, lb_dst[16..20], .little));
    try std.testing.expectEqual(@as(i32, 7), std.mem.readInt(i32, lb_dst[24..28], .little));
    try std.testing.expectEqual(@as(i32, 12), std.mem.readInt(i32, lb_dst[28..32], .little));
    try std.testing.expectEqual(@as(i32, 28), linuxCallbackSize(1106, 32));

    // 5. SteamAPICallCompleted_t (703): rewrites LobbyEnter_t (504) claim ticket 20 -> 24 bytes
    var api_src: [16]u8 = @splat(0);
    std.mem.writeInt(u64, api_src[0..8], 0x9999, .little);
    std.mem.writeInt(i32, api_src[8..12], 504, .little);
    std.mem.writeInt(u32, api_src[12..16], 20, .little);
    var api_dst: [16]u8 = @splat(0);
    try std.testing.expect(repackLinuxToWin64Callback(703, &api_src, &api_dst, &new_len));
    try std.testing.expectEqual(@as(u32, 24), std.mem.readInt(u32, api_dst[12..16], .little));

    // 6. P2PSessionConnectFail_t (1203) & LeaderboardFindResult_t (1104): 12 -> 16
    var p2p_src: [12]u8 = @splat(0);
    std.mem.writeInt(u64, p2p_src[0..8], 0x7656_1198_0000_0001, .little);
    p2p_src[8] = 4;
    var p2p_dst: [16]u8 = @splat(0xFF);
    try std.testing.expect(repackLinuxToWin64Callback(1203, &p2p_src, &p2p_dst, &new_len));
    try std.testing.expectEqual(@as(i32, 16), new_len);
    try std.testing.expectEqual(@as(u8, 4), p2p_dst[8]);
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, p2p_dst[12..16], .little));
}
