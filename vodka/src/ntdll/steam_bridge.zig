// SPDX-License-Identifier: Apache-2.0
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

pub const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

/// Synthetic HMODULE handle returned for `steamclient64.dll` when the local
/// host Steam client library is available.
pub const STEAMCLIENT64_HMODULE: usize = 0x7FFE_57EA_0000;

const RTLD_NOW: c_int = 2;
const RTLD_LOCAL: c_int = 0;
const F_OK: c_int = 0;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn access(path: [*:0]const u8, mode: c_int) c_int;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn getpid() c_int;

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

    if (traceEnabled()) {
        std.debug.print("vodka-steam: loaded host steamclient.so CreateInterface={}\n", .{g_host.create_interface != null});
    }
    return g_host.create_interface != null;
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

fn buildClientV17Vtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
    const getters3 = [_]usize{ 5, 6, 8, 10, 11, 12, 13, 14, 15, 16, 17, 18, 23, 24, 25, 26, 27, 28, 29, 30, 34, 35, 36 };
    inline for (getters3) |s| vt[s] = makeClientGet3Thunk(s);
    vt[9] = makeClientGet2Thunk(9); // GetISteamUtils(pipe, ver)
    vt[21] = makeSetWarningHookThunk(21);
    return vt;
}

fn buildClientV18PlusVtable() [MAX_SLOTS]?*const anyopaque {
    var vt = buildGenericVtable();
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
// Callback payload pack(4) -> pack(8) repacker for known misaligned callbacks
// ---------------------------------------------------------------------------

threadlocal var g_repack_buf: [256]u8 = @splat(0);

/// Converts known Linux pack(4) callback payloads to Windows x64 pack(8) layout.
/// Returns `true` if repacked into `dst` (with new size written to `out_len`).
fn repackLinuxToWin64Callback(i_callback: i32, src: []const u8, dst: []u8, out_len: *i32) bool {
    switch (i_callback) {
        // ValidateAuthTicketResponse_t (143): [u64:0][u32:8][u64:12] (20) -> [u64:0][u32:8][pad:12][u64:16] (24)
        // UserStatsReceived_t (1101):         [u64:0][u32:8][u64:12] (20) -> [u64:0][u32:8][pad:12][u64:16] (24)
        143, 1101 => {
            if (src.len == 20 and dst.len >= 24) {
                @memset(dst[0..24], 0);
                @memcpy(dst[0..12], src[0..12]);
                @memcpy(dst[16..24], src[12..20]);
                out_len.* = 24;
                return true;
            }
        },
        // LobbyCreated_t (513): [u32:0][u64:4] (12) -> [u32:0][pad:4][u64:8] (16)
        513 => {
            if (src.len == 12 and dst.len >= 16) {
                @memset(dst[0..16], 0);
                @memcpy(dst[0..4], src[0..4]);
                @memcpy(dst[8..16], src[4..12]);
                out_len.* = 16;
                return true;
            }
        },
        // SteamAPICallCompleted_t (703): update m_cubParam if inner callback is repacked
        703 => {
            if (src.len == 16 and dst.len >= 16) {
                const inner_cb = std.mem.readInt(i32, src[8..12], .little);
                const inner_sz = std.mem.readInt(u32, src[12..16], .little);
                const adj: u32 = switch (inner_cb) {
                    143, 1101 => if (inner_sz == 20) 24 else inner_sz,
                    513 => if (inner_sz == 12) 16 else inner_sz,
                    else => inner_sz,
                };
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
        if (m.pub_param) |ptr| {
            if (m.cub_param > 0 and m.cub_param <= 256) {
                var new_len: i32 = m.cub_param;
                if (repackLinuxToWin64Callback(m.i_callback, ptr[0..@intCast(m.cub_param)], &g_repack_buf, &new_len)) {
                    m.pub_param = &g_repack_buf;
                    m.cub_param = new_len;
                }
            }
        }
        if (traceEnabled()) {
            std.debug.print("vodka-steam: Steam_BGetCallback(pipe={d}) -> id={d} size={d}\n", .{
                pipe,
                m.i_callback,
                m.cub_param,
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

    const linux_sz: i32 = switch (i_callback_expected) {
        143, 1101 => if (cub_callback == 24) 20 else cub_callback,
        513 => if (cub_callback == 16) 12 else cub_callback,
        else => cub_callback,
    };

    if (linux_sz != cub_callback and out_buf != null and linux_sz > 0 and linux_sz <= 256) {
        var tmp: [256]u8 = @splat(0);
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

/// Resolves an export by name from the synthetic `steamclient64.dll` module.
pub fn resolveExport(name: []const u8) ?usize {
    const map = .{
        .{ "CreateInterface", @intFromPtr(&thunkCreateInterface) },
        .{ "Steam_BGetCallback", @intFromPtr(&thunkSteamBGetCallback) },
        .{ "Steam_FreeLastCallback", @intFromPtr(&thunkSteamFreeLastCallback) },
        .{ "Steam_GetAPICallResult", @intFromPtr(&thunkSteamGetAPICallResult) },
        .{ "Steam_ReleaseThreadLocalMemory", @intFromPtr(&thunkSteamReleaseTls) },
        .{ "Steam_CreateSteamPipe", @intFromPtr(&thunkSteamCreatePipe) },
        .{ "Steam_BReleaseSteamPipe", @intFromPtr(&thunkSteamReleasePipe) },
        .{ "Steam_ConnectToGlobalUser", @intFromPtr(&thunkSteamConnectGlobalUser) },
        .{ "Steam_CreateGlobalUser", @intFromPtr(&thunkSteamCreateGlobalUser) },
        .{ "Steam_CreateLocalUser", @intFromPtr(&thunkSteamCreateLocalUser) },
        .{ "Steam_ReleaseUser", @intFromPtr(&thunkSteamReleaseUser) },
        .{ "Steam_BConnected", @intFromPtr(&thunkSteamBConnected) },
        .{ "Steam_BLoggedOn", @intFromPtr(&thunkSteamBLoggedOn) },
        .{ "Steam_LogOn", @intFromPtr(&thunkSteamLogOn) },
        .{ "Steam_LogOff", @intFromPtr(&thunkSteamLogOff) },
        .{ "Steam_RunCallbacks", @intFromPtr(&thunkSteamRunCallbacks) },
        .{ "Breakpad_SteamMiniDumpInit", @intFromPtr(&thunkBreakpadNoop) },
        .{ "Breakpad_SteamSetSteamID", @intFromPtr(&thunkBreakpadNoop) },
        .{ "Breakpad_SteamWriteMiniDumpSetComment", @intFromPtr(&thunkBreakpadNoop) },
        .{ "Breakpad_SteamWriteMiniDumpUsingExceptionInfoWithBuildId", @intFromPtr(&thunkBreakpadNoop) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, name, entry[0])) return entry[1];
    }
    if (traceEnabled()) {
        std.debug.print("vodka-steam: unresolved steamclient64 export \"{s}\"\n", .{name});
    }
    return null;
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
    // LobbyCreated_t (513): pack(4) 12 bytes -> pack(8) 16 bytes
    var src12: [12]u8 = @splat(0);
    std.mem.writeInt(u32, src12[0..4], 1, .little);
    std.mem.writeInt(u64, src12[4..12], 0x1122_3344_5566_7788, .little);
    var dst16: [16]u8 = @splat(0xAA);
    var new_len: i32 = 0;
    try std.testing.expect(repackLinuxToWin64Callback(513, &src12, &dst16, &new_len));
    try std.testing.expectEqual(@as(i32, 16), new_len);
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, dst16[0..4], .little));
    try std.testing.expectEqual(@as(u64, 0x1122_3344_5566_7788), std.mem.readInt(u64, dst16[8..16], .little));
}
