// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka recursive PE64 DLL loader, module table (PEB.Ldr), DllMain invoker,
// and dynamic LoadLibraryA/W + GetModuleHandleA/W + GetProcAddress resolver.
// Loading Windows DLLs natively on Linux is basically smuggling an entire raccoon family through customs inside a trench coat and praying DllMain doesn't start biting ankles.

const std = @import("std");
const builtin = @import("builtin");
const pe = @import("pe.zig");
const virtual = @import("virtual.zig");
const teb = @import("teb.zig");
const path_mod = @import("path.zig");
const os_thunks = @import("os_thunks.zig");
const proc_thunks = @import("proc_thunks.zig");
const reg_thunks = @import("reg_thunks.zig");
const vk_thunks = @import("vk_thunks.zig");
pub const gl_thunks = @import("gl_thunks.zig");
const net_input_thunks = @import("net_input_thunks.zig");
const desktop_thunks = @import("desktop_thunks.zig");
const audio_thunks = @import("audio_thunks.zig");
const kernel_rpc_thunks = @import("kernel_rpc_thunks.zig");
const dxgi_crt_thunks = @import("dxgi_crt_thunks.zig");
const crt_win32_thunks = @import("crt_win32_thunks.zig");
const win32_deep_thunks = @import("win32_deep_thunks.zig");
pub const win32_base_thunks = @import("win32_base_thunks.zig");
pub const win32_user_io_thunks = @import("win32_user_io_thunks.zig");
pub const ucrt_sys_thunks = @import("ucrt_sys_thunks.zig");
pub const msvcp_win32_thunks = @import("msvcp_win32_thunks.zig");
pub const win32_legacy_crt_thunks = @import("win32_legacy_crt_thunks.zig");
pub const dll_domain = @import("dll_domain.zig");
pub const dll_dispatch = @import("dll_dispatch.zig");
const seh = @import("seh.zig");
const unix_bridge = @import("unix_bridge.zig");
const steam_bridge = @import("steam_bridge.zig");
const game_fixes = @import("game_fixes.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const DLL_PROCESS_ATTACH: u64 = 1;
const DLL_THREAD_ATTACH: u64 = 2;
const DLL_THREAD_DETACH: u64 = 3;
const O_RDONLY: c_int = 0;

extern "c" fn open(p: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn access(p: [*:0]const u8, mode: c_int) c_int;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn opendir(name: [*:0]const u8) ?*anyopaque;
extern "c" fn readdir(dirp: *anyopaque) ?*LinuxDirent;
extern "c" fn closedir(dirp: *anyopaque) c_int;
extern "c" fn dladdr(addr: *const anyopaque, info: *DlInfo) c_int;

const DlInfo = extern struct {
    dli_fname: ?[*:0]const u8 = null,
    dli_fbase: ?*anyopaque = null,
    dli_sname: ?[*:0]const u8 = null,
    dli_saddr: ?*anyopaque = null,
};

const LinuxDirent = if (builtin.os.tag == .freebsd) extern struct {
    d_fileno: u64,
    d_off: i64,
    d_reclen: u16,
    d_type: u8,
    d_pad0: u8,
    d_namlen: u16,
    d_pad1: u16,
    d_name: [256]u8,
} else extern struct {
    d_ino: u64,
    d_off: i64,
    d_reclen: u16,
    d_type: u8,
    d_name: [256]u8,
};

const ImportDescriptor = extern struct {
    original_first_thunk: u32,
    time_date_stamp: u32,
    forwarder_chain: u32,
    name_rva: u32,
    first_thunk: u32,
};

pub const LoadedModule = struct {
    name: []u8,
    dos_path: []u8 = &.{},
    base: usize,
    size: usize,
    info: pe.PeImageInfo,
    is_dll: bool,
    initialized: bool = false,
    process_attached: bool = false,
    disable_thread_calls: bool = false,
};

pub const DllOverrideMode = enum {
    default,
    disabled,
    native_only,
    native_then_builtin,
    builtin_only,
    builtin_then_native,
};

fn normalizeDllNameForOverride(name: []const u8) []const u8 {
    var trimmed = std.mem.trim(u8, name, " \t");
    if (std.mem.lastIndexOfAny(u8, trimmed, "/\\")) |sep| {
        trimmed = trimmed[sep + 1 ..];
    }
    if (trimmed.len >= 4 and asciiEqlIgnoreCase(trimmed[trimmed.len - 4 ..], ".dll")) {
        trimmed = trimmed[0 .. trimmed.len - 4];
    }
    return trimmed;
}

fn parseOverrideModeValue(mode_raw: []const u8) ?DllOverrideMode {
    const trimmed = std.mem.trim(u8, mode_raw, " \t");
    if (trimmed.len == 0) return .disabled;

    if (std.mem.indexOfScalar(u8, trimmed, ',')) |comma| {
        const first = std.mem.trim(u8, trimmed[0..comma], " \t");
        const rest = std.mem.trim(u8, trimmed[comma + 1 ..], " \t");
        if (std.mem.indexOfScalar(u8, rest, ',') != null) return null;
        const first_n = asciiEqlIgnoreCase(first, "n") or asciiEqlIgnoreCase(first, "native");
        const first_b = asciiEqlIgnoreCase(first, "b") or asciiEqlIgnoreCase(first, "builtin");
        const first_d = asciiEqlIgnoreCase(first, "d") or asciiEqlIgnoreCase(first, "disabled");
        const second_n = asciiEqlIgnoreCase(rest, "n") or asciiEqlIgnoreCase(rest, "native");
        const second_b = asciiEqlIgnoreCase(rest, "b") or asciiEqlIgnoreCase(rest, "builtin");
        const second_d = asciiEqlIgnoreCase(rest, "d") or asciiEqlIgnoreCase(rest, "disabled");
        if (first_n and second_b) return .native_then_builtin;
        if (first_b and second_n) return .builtin_then_native;
        if (first_n and second_d) return .native_only;
        if (first_b and second_d) return .builtin_only;
        if (first_d and (second_n or second_b or second_d)) return .disabled;
        return null;
    }

    if (asciiEqlIgnoreCase(trimmed, "d") or asciiEqlIgnoreCase(trimmed, "disabled")) return .disabled;
    if (asciiEqlIgnoreCase(trimmed, "n") or asciiEqlIgnoreCase(trimmed, "native")) return .native_only;
    if (asciiEqlIgnoreCase(trimmed, "b") or asciiEqlIgnoreCase(trimmed, "builtin")) return .builtin_only;
    return null;
}

pub fn parseDllOverrideMode(rules_raw: []const u8, dll_name: []const u8) DllOverrideMode {
    const target_base = normalizeDllNameForOverride(dll_name);
    if (target_base.len == 0) return .default;

    var exact_match: ?DllOverrideMode = null;
    var wildcard_match: ?DllOverrideMode = null;

    var rules = std.mem.tokenizeScalar(u8, rules_raw, ';');
    while (rules.next()) |rule| {
        const eq = std.mem.indexOfScalar(u8, rule, '=') orelse continue;
        const names_part = rule[0..eq];
        const parsed_mode = parseOverrideModeValue(rule[eq + 1 ..]) orelse continue;

        var names = std.mem.tokenizeScalar(u8, names_part, ',');
        while (names.next()) |n_raw| {
            const n_base = normalizeDllNameForOverride(n_raw);
            if (n_base.len == 0) continue;
            if (std.mem.eql(u8, n_base, "*")) {
                wildcard_match = parsed_mode;
            } else if (asciiEqlIgnoreCase(n_base, target_base)) {
                exact_match = parsed_mode;
            }
        }
    }

    return exact_match orelse wildcard_match orelse .default;
}

pub fn getDllOverrideMode(dll_name: []const u8) DllOverrideMode {
    const env_c = getenv("VODKADLLOVERRIDES") orelse getenv("PROTON_DLL_OVERRIDES") orelse return .default;
    return parseDllOverrideMode(std.mem.span(env_c), dll_name);
}

pub const GuiResolverFn = *const fn (func_name: []const u8) ?usize;
pub const OrdinalResolverFn = *const fn (dll_name: []const u8, ordinal: u16) ?usize;

var g_active_loader: ?*ModuleLoader = null;
var g_gui_resolver: ?GuiResolverFn = null;
var g_ordinal_resolver: ?OrdinalResolverFn = null;

pub fn registerGuiResolver(resolver: GuiResolverFn) void {
    g_gui_resolver = resolver;
}

pub fn registerOrdinalResolver(resolver: OrdinalResolverFn) void {
    g_ordinal_resolver = resolver;
}

pub fn findModuleBaseContaining(addr: usize) ?usize {
    if (steam_bridge.containsImageAddress(addr)) return steam_bridge.getModuleHandle();
    const ldr = g_active_loader orelse return null;
    for (ldr.modules.items) |m| {
        if (addr >= m.base and addr < m.base + m.size) return m.base;
    }
    return null;
}

pub fn describeAddress(addr: usize, out_buf: []u8) []const u8 {
    if (addr == 0 or out_buf.len == 0) return "null";
    if (steam_bridge.containsImageAddress(addr)) {
        const rva = addr - steam_bridge.getModuleHandle();
        return std.fmt.bufPrint(out_buf, "steamclient64.dll+0x{x}", .{rva}) catch "?";
    }
    if (g_active_loader) |ldr| {
        for (ldr.modules.items) |m| {
            if (addr >= m.base and addr < m.base + m.size) {
                const base_only = if (std.mem.lastIndexOfAny(u8, m.name, "\\/")) |sep| m.name[sep + 1 ..] else m.name;
                return std.fmt.bufPrint(out_buf, "{s}+0x{x}", .{ base_only, addr - m.base }) catch "?";
            }
        }
    }
    return std.fmt.bufPrint(out_buf, "0x{x}", .{addr}) catch "?";
}

pub fn addActiveSearchDir(dir: []const u8) void {
    const ldr = g_active_loader orelse return;
    ldr.addSearchDir(dir) catch {};
}

fn thunkOrdinalStub() callconv(win64_cc) usize {
    return 0;
}

fn cStrAt(buf: []const u8, rva: usize) []const u8 {
    if (rva >= buf.len) return "";
    var end = rva;
    while (end < buf.len and buf[end] != 0) : (end += 1) {}
    return buf[rva..end];
}

fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

fn sectionWinProtect(chars: u32) u32 {
    const r = (chars & pe.SCN_MEM_READ) != 0;
    const w = (chars & pe.SCN_MEM_WRITE) != 0;
    const x = (chars & pe.SCN_MEM_EXECUTE) != 0;
    if (x and w) return virtual.PAGE_EXECUTE_READWRITE;
    if (x) return virtual.PAGE_EXECUTE_READ;
    if (w) return virtual.PAGE_READWRITE;
    if (r) return virtual.PAGE_READONLY;
    return virtual.PAGE_READWRITE;
}

fn resolvePathCaseInsensitive(allocator: std.mem.Allocator, p: []const u8) ?[:0]u8 {
    if (p.len == 0) return null;
    const sep = std.mem.lastIndexOfScalar(u8, p, '/');
    const dir_part: []const u8 = if (sep) |idx| (if (idx == 0) "/" else p[0..idx]) else ".";
    const base_part: []const u8 = if (sep) |idx| p[idx + 1 ..] else p;
    if (base_part.len == 0) return null;

    // Fast fallback: parent dir exists with exact case, only filename case differs (e.g. APEXFramework_x64.dll vs ApexFramework_x64.dll).
    const dir_z = allocator.dupeSentinel(u8, dir_part, 0) catch return null;
    defer allocator.free(dir_z);
    if (opendir(dir_z.ptr)) |dp| {
        defer _ = closedir(dp);
        while (readdir(dp)) |ent| {
            const ename = std.mem.sliceTo(&ent.d_name, 0);
            if (asciiEqlIgnoreCase(ename, base_part)) {
                return if (sep != null)
                    (if (std.mem.eql(u8, dir_part, "/"))
                        std.fmt.allocPrintSentinel(allocator, "/{s}", .{ename}, 0) catch null
                    else
                        std.fmt.allocPrintSentinel(allocator, "{s}/{s}", .{ dir_part, ename }, 0) catch null)
                else
                    allocator.dupeSentinel(u8, ename, 0) catch null;
            }
        }
        return null;
    }

    // Walk component-by-component if a parent directory also differs in case.
    var cur: std.ArrayList(u8) = .empty;
    defer cur.deinit(allocator);
    var start_idx: usize = 0;
    if (p[0] == '/') {
        cur.append(allocator, '/') catch return null;
        start_idx = 1;
    }
    var it = std.mem.tokenizeScalar(u8, p[start_idx..], '/');
    while (it.next()) |comp| {
        if (std.mem.eql(u8, comp, ".") or std.mem.eql(u8, comp, "..")) {
            if (cur.items.len > 0 and cur.items[cur.items.len - 1] != '/') cur.append(allocator, '/') catch return null;
            cur.appendSlice(allocator, comp) catch return null;
            continue;
        }
        const scan_dir: []const u8 = if (cur.items.len == 0) "." else cur.items;
        const scan_z = allocator.dupeSentinel(u8, scan_dir, 0) catch return null;
        defer allocator.free(scan_z);
        const dp = opendir(scan_z.ptr) orelse return null;
        defer _ = closedir(dp);
        var matched: ?[]u8 = null;
        while (readdir(dp)) |ent| {
            const ename = std.mem.sliceTo(&ent.d_name, 0);
            if (asciiEqlIgnoreCase(ename, comp)) {
                matched = allocator.dupe(u8, ename) catch null;
                break;
            }
        }
        const m = matched orelse return null;
        defer allocator.free(m);
        if (cur.items.len > 0 and cur.items[cur.items.len - 1] != '/') cur.append(allocator, '/') catch return null;
        cur.appendSlice(allocator, m) catch return null;
    }
    if (cur.items.len == 0) return null;
    return allocator.dupeSentinel(u8, cur.items, 0) catch null;
}

fn readFileIfExists(allocator: std.mem.Allocator, p: []const u8) ?[]u8 {
    const z = allocator.dupeSentinel(u8, p, 0) catch return null;
    defer allocator.free(z);
    var fd = open(z.ptr, O_RDONLY);
    if (fd < 0) {
        if (resolvePathCaseInsensitive(allocator, p)) |ci_p| {
            defer allocator.free(ci_p);
            fd = open(ci_p.ptr, O_RDONLY);
        }
    }
    if (fd < 0) return null;
    defer _ = close(fd);

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    var buf: [64 * 1024]u8 = undefined;
    while (true) {
        const n = read(fd, &buf, buf.len);
        if (n < 0) return null;
        if (n == 0) break;
        out.appendSlice(allocator, buf[0..@intCast(n)]) catch return null;
    }
    return out.toOwnedSlice(allocator) catch null;
}

const BUILTIN_PSEUDO_BASE: usize = 0x7FFF_0000;
const BUILTIN_SYS_DLLS = [_][]const u8{
    "ntdll",            "kernel32",     "kernelbase",     "user32",
    "gdi32",            "advapi32",     "shell32",        "shlwapi",
    "ole32",            "oleaut32",     "combase",        "comctl32",
    "ws2_32",           "wsock32",      "winmm",          "version",
    "crypt32",          "bcrypt",       "dwmapi",         "imm32",
    "hid",              "setupapi",     "iphlpapi",       "winhttp",
    "uiautomationcore", "dbghelp",      "ucrtbase",       "msvcrt",
    "vcruntime140",     "vcruntime140_1", "msvcp140",     "vulkan-1",
    "shcore",           "powrprof",     "secur32",        "wininet",
    "wintrust",         "uxtheme",      "cfgmgr32",       "dsound",
    "xinput1_3",        "xinput1_4",    "xinput9_1_0",    "opengl32",
    "normaliz",         "mswsock",      "psapi",          "rpcrt4",
    "sechost",          "win32u",       "gdi32full",      "avrt",
    "ktmw32",           "msi",          "wldap32",        "dnsapi",
    "mmdevapi",         "propsys",      "bcryptprimitives", "sspicli",
};

fn traceLoadEnabled() bool {
    return getenv("VODKA_TRACE_LOAD") != null;
}

fn builtinPseudoHandle(dll_name: []const u8) ?usize {
    const mode = getDllOverrideMode(dll_name);
    if (mode == .disabled or mode == .native_only) return null;
    const mapped = ModuleLoader.mapApiSetDll(dll_name);
    const base = normalizeDllNameForOverride(mapped);
    for (BUILTIN_SYS_DLLS, 0..) |sys_name, i| {
        if (asciiEqlIgnoreCase(base, sys_name)) {
            return BUILTIN_PSEUDO_BASE + i + 1;
        }
    }
    return null;
}

fn builtinPseudoName(handle: usize) ?[]const u8 {
    if (handle <= BUILTIN_PSEUDO_BASE) return null;
    const idx = handle - BUILTIN_PSEUDO_BASE - 1;
    if (idx < BUILTIN_SYS_DLLS.len) return BUILTIN_SYS_DLLS[idx];
    return null;
}

fn trySteamBridgeHandle(name: []const u8) ?usize {
    if (!steam_bridge.isSteamClientDllName(name)) return null;
    const mode = getDllOverrideMode(name);
    if (mode == .disabled or mode == .native_only) return null;
    if (steam_bridge.ensureLoaded()) return steam_bridge.getModuleHandle();
    return null;
}

const ERROR_MOD_NOT_FOUND: u32 = 126;

// Dynamic loader Win64 thunks bound into loaded PE images.
fn thunkLoadLibraryA(name_ptr: ?[*:0]const u8) callconv(win64_cc) usize {
    const ldr = g_active_loader orelse {
        os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
        return 0;
    };
    const n = name_ptr orelse {
        os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
        return 0;
    };
    const name = std.mem.span(n);
    if (getenv("VODKA_TRACE_THUNK") != null and std.ascii.eqlIgnoreCase(name, "dbghelp.dll")) {
        const last_name: []const u8 = if (seh.g_last_thunk_name) |p| std.mem.span(p) else "<none>";
        std.debug.print("vodka-trace: dbghelp.dll loaded! last_thunk={s}\n", .{last_name});
    }
    const res: usize = trySteamBridgeHandle(name) orelse (if (ldr.loadDllByName(name)) |mod| mod.base else |_| (builtinPseudoHandle(name) orelse 0));
    if (res == 0) os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
    if (traceLoadEnabled()) std.debug.print("vodka-trace: LoadLibraryA(\"{s}\") -> 0x{x}\n", .{ name, res });
    return res;
}

fn thunkLoadLibraryW(name_ptr: ?[*:0]const u16) callconv(win64_cc) usize {
    const ldr = g_active_loader orelse {
        os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
        return 0;
    };
    const w = name_ptr orelse {
        os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
        return 0;
    };
    const utf8 = path_mod.utf16ZToUtf8Alloc(ldr.allocator, w) catch {
        os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
        return 0;
    };
    defer ldr.allocator.free(utf8);
    const res: usize = trySteamBridgeHandle(utf8) orelse (if (ldr.loadDllByName(utf8)) |mod| mod.base else |_| (builtinPseudoHandle(utf8) orelse 0));
    if (res == 0) os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
    if (traceLoadEnabled()) std.debug.print("vodka-trace: LoadLibraryW(\"{s}\") -> 0x{x}\n", .{ utf8, res });
    return res;
}

fn thunkGetModuleHandleA(name_ptr: ?[*:0]const u8) callconv(win64_cc) usize {
    const ldr = g_active_loader orelse return 0;
    if (name_ptr == null) {
        return if (ldr.modules.items.len > 0) ldr.modules.items[0].base else 0;
    }
    const name = std.mem.span(name_ptr.?);
    const res: usize = trySteamBridgeHandle(name) orelse (if (ldr.findLoaded(name)) |mod| mod.base else (builtinPseudoHandle(name) orelse 0));
    if (traceLoadEnabled()) std.debug.print("vodka-trace: GetModuleHandleA(\"{s}\") -> 0x{x}\n", .{ name, res });
    return res;
}

fn thunkGetModuleHandleW(name_ptr: ?[*:0]const u16) callconv(win64_cc) usize {
    const ldr = g_active_loader orelse return 0;
    if (name_ptr == null) {
        return if (ldr.modules.items.len > 0) ldr.modules.items[0].base else 0;
    }
    const utf8 = path_mod.utf16ZToUtf8Alloc(ldr.allocator, name_ptr.?) catch return 0;
    defer ldr.allocator.free(utf8);
    const res: usize = trySteamBridgeHandle(utf8) orelse (if (ldr.findLoaded(utf8)) |mod| mod.base else (builtinPseudoHandle(utf8) orelse 0));
    if (traceLoadEnabled()) std.debug.print("vodka-trace: GetModuleHandleW(\"{s}\") -> 0x{x}\n", .{ utf8, res });
    return res;
}

pub fn lookupExportByName(module_base: usize, name: []const u8) ?usize {
    const ldr = g_active_loader orelse return null;
    return ldr.getProcAddress(module_base, name);
}

pub fn lookupExportByOrdinal(module_base: usize, ordinal: u16) ?usize {
    const ldr = g_active_loader orelse return null;
    return ldr.getProcAddressByOrdinal(module_base, ordinal);
}

fn thunkGetProcAddress(module_base: usize, proc_ptr: ?[*:0]const u8) callconv(win64_cc) usize {
    const ldr = g_active_loader orelse return 0;
    const p = proc_ptr orelse return 0;
    if (@intFromPtr(p) < 0x10000) {
        const ordinal: u16 = @intCast(@intFromPtr(p));
        const res = ldr.getProcAddressByOrdinal(module_base, ordinal) orelse 0;
        if (traceLoadEnabled()) std.debug.print("vodka-trace: GetProcAddress(0x{x}, #{d}) -> 0x{x}\n", .{ module_base, ordinal, res });
        return res;
    }
    const name = std.mem.span(p);
    const res = ldr.getProcAddress(module_base, name) orelse 0;
    if (traceLoadEnabled()) std.debug.print("vodka-trace: GetProcAddress(0x{x}, \"{s}\") -> 0x{x}\n", .{ module_base, name, res });
    return res;
}

fn thunkLoadLibraryExA(name_ptr: ?[*:0]const u8, _: usize, _: u32) callconv(win64_cc) usize {
    return thunkLoadLibraryA(name_ptr);
}

fn thunkLoadLibraryExW(name_ptr: ?[*:0]const u16, _: usize, _: u32) callconv(win64_cc) usize {
    return thunkLoadLibraryW(name_ptr);
}

fn isBuiltinRuntimeCodeAddr(addr: usize) bool {
    if (addr < 0x10000) return false;
    var self_info: DlInfo = .{};
    if (dladdr(@ptrCast(&thunkGetModuleHandleExA), &self_info) == 0 or self_info.dli_fbase == null) return false;
    var q_info: DlInfo = .{};
    if (dladdr(@ptrFromInt(addr), &q_info) == 0 or q_info.dli_fbase == null) return false;
    return q_info.dli_fbase == self_info.dli_fbase;
}

pub fn isMainExecutableHandle(hmod: usize) bool {
    if (hmod == 0) return true;
    const ldr = g_active_loader orelse return false;
    return ldr.modules.items.len > 0 and ldr.modules.items[0].base == hmod;
}

pub fn hasActiveLoader() bool {
    const ldr = g_active_loader orelse return false;
    return ldr.modules.items.len > 0;
}

pub fn resolveModuleDosPath(hmod: usize, out_buf: []u8) ?usize {
    if (out_buf.len == 0) return null;
    if (steam_bridge.isModuleHandle(hmod)) {
        const sc_path = "C:\\Program Files (x86)\\Steam\\steamclient64.dll";
        const n = @min(sc_path.len, out_buf.len);
        @memcpy(out_buf[0..n], sc_path[0..n]);
        return n;
    }
    if (builtinPseudoName(hmod)) |sys_name| {
        const s = std.fmt.bufPrint(out_buf, "C:\\windows\\system32\\{s}.dll", .{sys_name}) catch return null;
        return s.len;
    }
    const ldr = g_active_loader orelse return null;
    ldr.lockModules();
    defer ldr.unlockModules();
    for (ldr.modules.items, 0..) |m, idx| {
        if (m.base == hmod) {
            if (idx == 0 and m.dos_path.len == 0) return null;
            if (m.dos_path.len > 0) {
                const n = @min(m.dos_path.len, out_buf.len);
                @memcpy(out_buf[0..n], m.dos_path[0..n]);
                return n;
            }
            const base_only = if (std.mem.lastIndexOfAny(u8, m.name, "\\/")) |sep| m.name[sep + 1 ..] else m.name;
            const s = std.fmt.bufPrint(out_buf, "C:\\windows\\system32\\{s}", .{base_only}) catch return null;
            return s.len;
        }
    }
    return null;
}

fn thunkGetModuleHandleExA(flags: u32, name_ptr: ?[*:0]const u8, out_mod: ?*usize) callconv(win64_cc) i32 {
    const out = out_mod orelse {
        os_thunks.thunkSetLastError(87); // ERROR_INVALID_PARAMETER
        return 0;
    };
    if ((flags & 4) != 0) { // GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS
        const addr = @intFromPtr(name_ptr);
        if (addr == 0) {
            out.* = 0;
            os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
            return 0;
        }
        if (steam_bridge.ownsAddress(addr)) {
            out.* = steam_bridge.getModuleHandle();
            if (traceLoadEnabled()) std.debug.print("vodka-trace: GetModuleHandleEx(FROM_ADDR 0x{x}) -> 0x{x}\n", .{ addr, out.* });
            return 1;
        }
        if (g_active_loader) |ldr| {
            ldr.lockModules();
            defer ldr.unlockModules();
            for (ldr.modules.items) |m| {
                if (addr >= m.base and addr < m.base + m.size) {
                    out.* = m.base;
                    if (traceLoadEnabled()) std.debug.print("vodka-trace: GetModuleHandleEx(FROM_ADDR 0x{x}) -> 0x{x}\n", .{ addr, out.* });
                    return 1;
                }
            }
        }
        if (isBuiltinRuntimeCodeAddr(addr)) {
            out.* = builtinPseudoHandle("kernel32") orelse 0;
            if (out.* != 0) {
                if (traceLoadEnabled()) std.debug.print("vodka-trace: GetModuleHandleEx(FROM_ADDR 0x{x}) -> 0x{x} (builtin)\n", .{ addr, out.* });
                return 1;
            }
        }
        out.* = 0;
        os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
        if (traceLoadEnabled()) std.debug.print("vodka-trace: GetModuleHandleEx(FROM_ADDR 0x{x}) -> NOT_FOUND\n", .{addr});
        return 0;
    }
    const h = thunkGetModuleHandleA(name_ptr);
    out.* = h;
    if (h == 0) os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
    return if (h != 0) 1 else 0;
}

fn thunkGetModuleHandleExW(flags: u32, name_ptr: ?[*:0]const u16, out_mod: ?*usize) callconv(win64_cc) i32 {
    const out = out_mod orelse return 0;
    if ((flags & 4) != 0) {
        return thunkGetModuleHandleExA(flags, @ptrCast(name_ptr), out_mod);
    }
    const h = thunkGetModuleHandleW(name_ptr);
    out.* = h;
    return if (h != 0) 1 else 0;
}

fn thunkFreeLibrary(_: usize) callconv(win64_cc) i32 {
    return 1;
}

fn thunkDisableThreadLibraryCalls(hmod: usize) callconv(win64_cc) i32 {
    const ldr = g_active_loader orelse return 1;
    ldr.lockModules();
    defer ldr.unlockModules();
    for (ldr.modules.items) |*m| {
        if (m.base == hmod) {
            m.disable_thread_calls = true;
            break;
        }
    }
    return 1;
}

// ---- Win32 PE .rsrc Resource Table Lookup (FindResource/LoadResource/LockResource/SizeofResource) ----
const ResHandleEntry = struct {
    data_ptr: ?*anyopaque = null,
    size: u32 = 0,
};
const RES_HANDLE_BASE: usize = 0x7F00_0000;
var g_res_handles: [128]ResHandleEntry = @splat(.{});
var g_res_next: std.atomic.Value(usize) = std.atomic.Value(usize).init(0);

const ResKey = union(enum) {
    id: u16,
    utf16: []const u16,
    ascii: []const u8,
};

fn parseResKeyW(raw: ?*const anyopaque) ?ResKey {
    const p = raw orelse return null;
    const addr = @intFromPtr(p);
    if (addr < 0x10000) return .{ .id = @intCast(addr) };
    const ws: [*:0]const u16 = @ptrCast(@alignCast(p));
    var n: usize = 0;
    while (ws[n] != 0 and n < 256) : (n += 1) {}
    if (n >= 2 and ws[0] == '#') {
        var val: u32 = 0;
        var ok = true;
        for (ws[1..n]) |ch| {
            if (ch < '0' or ch > '9') {
                ok = false;
                break;
            }
            val = val * 10 + (ch - '0');
            if (val > 0xFFFF) {
                ok = false;
                break;
            }
        }
        if (ok) return .{ .id = @intCast(val) };
    }
    return .{ .utf16 = ws[0..n] };
}

fn parseResKeyA(raw: ?*const anyopaque) ?ResKey {
    const p = raw orelse return null;
    const addr = @intFromPtr(p);
    if (addr < 0x10000) return .{ .id = @intCast(addr) };
    const cs: [*:0]const u8 = @ptrCast(p);
    const s = std.mem.span(cs);
    if (s.len >= 2 and s[0] == '#') {
        if (std.fmt.parseInt(u16, s[1..], 10)) |id| return .{ .id = id } else |_| {}
    }
    return .{ .ascii = s };
}

fn matchResDirEntry(mapped: []const u8, rsrc_rva: usize, name_or_id: u32, key: ResKey) bool {
    const is_named = (name_or_id & 0x8000_0000) != 0;
    switch (key) {
        .id => |want_id| return !is_named and (name_or_id & 0xFFFF) == want_id,
        .utf16 => |want_w| {
            if (!is_named) return false;
            const str_off = rsrc_rva + @as(usize, name_or_id & 0x7FFF_FFFF);
            if (str_off + 2 > mapped.len) return false;
            const slen = std.mem.readInt(u16, mapped[str_off..][0..2], .little);
            if (slen != want_w.len or str_off + 2 + @as(usize, slen) * 2 > mapped.len) return false;
            for (0..slen) |i| {
                const c1 = std.mem.readInt(u16, mapped[str_off + 2 + i * 2 ..][0..2], .little);
                const c2 = want_w[i];
                const a1: u16 = if (c1 >= 'A' and c1 <= 'Z') c1 + 32 else c1;
                const a2: u16 = if (c2 >= 'A' and c2 <= 'Z') c2 + 32 else c2;
                if (a1 != a2) return false;
            }
            return true;
        },
        .ascii => |want_a| {
            if (!is_named) return false;
            const str_off = rsrc_rva + @as(usize, name_or_id & 0x7FFF_FFFF);
            if (str_off + 2 > mapped.len) return false;
            const slen = std.mem.readInt(u16, mapped[str_off..][0..2], .little);
            if (slen != want_a.len or str_off + 2 + @as(usize, slen) * 2 > mapped.len) return false;
            for (0..slen) |i| {
                const c1 = std.mem.readInt(u16, mapped[str_off + 2 + i * 2 ..][0..2], .little);
                if (c1 > 0x7F) return false;
                if (std.ascii.toLower(@intCast(c1)) != std.ascii.toLower(want_a[i])) return false;
            }
            return true;
        },
    }
}

fn findResSubEntry(mapped: []const u8, rsrc_rva: usize, dir_off: usize, key_opt: ?ResKey) ?u32 {
    if (dir_off + 16 > mapped.len) return null;
    const n_named = std.mem.readInt(u16, mapped[dir_off + 12 ..][0..2], .little);
    const n_id = std.mem.readInt(u16, mapped[dir_off + 14 ..][0..2], .little);
    const total: usize = @as(usize, n_named) + @as(usize, n_id);
    const entries_off = dir_off + 16;
    if (entries_off + total * 8 > mapped.len) return null;
    if (key_opt == null) {
        if (total == 0) return null;
        return std.mem.readInt(u32, mapped[entries_off + 4 ..][0..4], .little);
    }
    const key = key_opt.?;
    for (0..total) |i| {
        const eo = entries_off + i * 8;
        const name_or_id = std.mem.readInt(u32, mapped[eo..][0..4], .little);
        if (matchResDirEntry(mapped, rsrc_rva, name_or_id, key)) {
            return std.mem.readInt(u32, mapped[eo + 4 ..][0..4], .little);
        }
    }
    return null;
}

fn findResourceCommon(hmod: usize, type_key: ResKey, name_key: ResKey, lang: u16) usize {
    const ldr = g_active_loader orelse return 0;
    const mod: *const LoadedModule = if (hmod == 0)
        (if (ldr.modules.items.len > 0) &ldr.modules.items[0] else return 0)
    else
        (ldr.findByBase(hmod) orelse return 0);

    const rsrc_dir = mod.info.data_dirs[2]; // IMAGE_DIRECTORY_ENTRY_RESOURCE
    if (rsrc_dir.virtual_address == 0 or rsrc_dir.size < 16) return 0;
    const rsrc_rva: usize = rsrc_dir.virtual_address;
    if (rsrc_rva + 16 > mod.size) return 0;
    const mapped: []const u8 = @as([*]const u8, @ptrFromInt(mod.base))[0..mod.size];

    // Level 1: Type
    const l1 = findResSubEntry(mapped, rsrc_rva, rsrc_rva, type_key) orelse return 0;
    if ((l1 & 0x8000_0000) == 0) return 0;
    const l2_dir = rsrc_rva + @as(usize, l1 & 0x7FFF_FFFF);

    // Level 2: Name / ID
    const l2 = findResSubEntry(mapped, rsrc_rva, l2_dir, name_key) orelse return 0;
    if ((l2 & 0x8000_0000) == 0) return 0;
    const l3_dir = rsrc_rva + @as(usize, l2 & 0x7FFF_FFFF);

    // Level 3: Language (exact match if lang != 0, else first available)
    const l3 = (if (lang != 0) findResSubEntry(mapped, rsrc_rva, l3_dir, .{ .id = lang }) else null) orelse
        (findResSubEntry(mapped, rsrc_rva, l3_dir, null) orelse return 0);
    if ((l3 & 0x8000_0000) != 0) return 0;
    const data_entry_off = rsrc_rva + @as(usize, l3);
    if (data_entry_off + 16 > mapped.len) return 0;

    const data_rva = std.mem.readInt(u32, mapped[data_entry_off..][0..4], .little);
    const data_size = std.mem.readInt(u32, mapped[data_entry_off + 4 ..][0..4], .little);
    if (@as(usize, data_rva) + @as(usize, data_size) > mod.size) return 0;
    const ptr: *anyopaque = @ptrFromInt(mod.base + data_rva);

    for (&g_res_handles, 0..) |entry, idx| {
        if (entry.data_ptr == ptr and entry.size == data_size) {
            return RES_HANDLE_BASE + idx;
        }
    }
    const slot = g_res_next.fetchAdd(1, .monotonic) % g_res_handles.len;
    g_res_handles[slot] = .{ .data_ptr = ptr, .size = data_size };
    return RES_HANDLE_BASE + slot;
}

fn thunkFindResourceW(hmod: usize, lp_name: ?*const anyopaque, lp_type: ?*const anyopaque) callconv(win64_cc) usize {
    const tk = parseResKeyW(lp_type) orelse return 0;
    const nk = parseResKeyW(lp_name) orelse return 0;
    return findResourceCommon(hmod, tk, nk, 0);
}

fn thunkFindResourceA(hmod: usize, lp_name: ?*const anyopaque, lp_type: ?*const anyopaque) callconv(win64_cc) usize {
    const tk = parseResKeyA(lp_type) orelse return 0;
    const nk = parseResKeyA(lp_name) orelse return 0;
    return findResourceCommon(hmod, tk, nk, 0);
}

fn thunkFindResourceExW(hmod: usize, lp_type: ?*const anyopaque, lp_name: ?*const anyopaque, w_lang: u16) callconv(win64_cc) usize {
    const tk = parseResKeyW(lp_type) orelse return 0;
    const nk = parseResKeyW(lp_name) orelse return 0;
    return findResourceCommon(hmod, tk, nk, w_lang);
}

fn thunkFindResourceExA(hmod: usize, lp_type: ?*const anyopaque, lp_name: ?*const anyopaque, w_lang: u16) callconv(win64_cc) usize {
    const tk = parseResKeyA(lp_type) orelse return 0;
    const nk = parseResKeyA(lp_name) orelse return 0;
    return findResourceCommon(hmod, tk, nk, w_lang);
}

fn thunkLoadResource(_: usize, h_res_info: usize) callconv(win64_cc) usize {
    if (h_res_info < RES_HANDLE_BASE or h_res_info >= RES_HANDLE_BASE + g_res_handles.len) return 0;
    return h_res_info;
}

fn thunkLockResource(h_res_data: usize) callconv(win64_cc) ?*anyopaque {
    if (h_res_data < RES_HANDLE_BASE or h_res_data >= RES_HANDLE_BASE + g_res_handles.len) return null;
    return g_res_handles[h_res_data - RES_HANDLE_BASE].data_ptr;
}

fn thunkSizeofResource(_: usize, h_res_info: usize) callconv(win64_cc) u32 {
    if (h_res_info < RES_HANDLE_BASE or h_res_info >= RES_HANDLE_BASE + g_res_handles.len) return 0;
    return g_res_handles[h_res_info - RES_HANDLE_BASE].size;
}

pub fn resolveKernelLoaderThunk(func_name: []const u8) ?usize {
    return resolveLoaderThunk(func_name);
}

fn resolveLoaderThunk(func_name: []const u8) ?usize {
    if (std.mem.eql(u8, func_name, "LoadLibraryA")) return @intFromPtr(&thunkLoadLibraryA);
    if (std.mem.eql(u8, func_name, "LoadLibraryW")) return @intFromPtr(&thunkLoadLibraryW);
    if (std.mem.eql(u8, func_name, "LoadLibraryExA")) return @intFromPtr(&thunkLoadLibraryExA);
    if (std.mem.eql(u8, func_name, "LoadLibraryExW")) return @intFromPtr(&thunkLoadLibraryExW);
    if (std.mem.eql(u8, func_name, "GetModuleHandleA")) return @intFromPtr(&thunkGetModuleHandleA);
    if (std.mem.eql(u8, func_name, "GetModuleHandleW")) return @intFromPtr(&thunkGetModuleHandleW);
    if (std.mem.eql(u8, func_name, "GetModuleHandleExA")) return @intFromPtr(&thunkGetModuleHandleExA);
    if (std.mem.eql(u8, func_name, "GetModuleHandleExW")) return @intFromPtr(&thunkGetModuleHandleExW);
    if (std.mem.eql(u8, func_name, "GetProcAddress")) return @intFromPtr(&thunkGetProcAddress);
    if (std.mem.eql(u8, func_name, "FreeLibrary")) return @intFromPtr(&thunkFreeLibrary);
    if (std.mem.eql(u8, func_name, "DisableThreadLibraryCalls")) return @intFromPtr(&thunkDisableThreadLibraryCalls);
    if (std.mem.eql(u8, func_name, "FindResourceW")) return @intFromPtr(&thunkFindResourceW);
    if (std.mem.eql(u8, func_name, "FindResourceA")) return @intFromPtr(&thunkFindResourceA);
    if (std.mem.eql(u8, func_name, "FindResourceExW")) return @intFromPtr(&thunkFindResourceExW);
    if (std.mem.eql(u8, func_name, "FindResourceExA")) return @intFromPtr(&thunkFindResourceExA);
    if (std.mem.eql(u8, func_name, "LoadResource")) return @intFromPtr(&thunkLoadResource);
    if (std.mem.eql(u8, func_name, "LockResource")) return @intFromPtr(&thunkLockResource);
    if (std.mem.eql(u8, func_name, "SizeofResource")) return @intFromPtr(&thunkSizeofResource);
    return null;
}

pub const MAX_TLS_MODULES: usize = 256;

const TlsTemplate = struct {
    slot: u32,
    raw_start: usize,
    raw_len: usize,
    alloc_len: usize,
};

const DllNotifyEntry = struct {
    base: usize,
    entry: usize,
};

pub const ModuleLoader = struct {
    allocator: std.mem.Allocator,
    vm: virtual.VirtualMemory,
    modules: std.ArrayList(LoadedModule) = .empty,
    modules_lock: std.atomic.Mutex = .unlocked,
    search_dirs: std.ArrayList([]u8) = .empty,
    tls_slots: [MAX_TLS_MODULES]usize = @splat(0),
    tls_templates: [MAX_TLS_MODULES]?TlsTemplate = @splat(null),
    tls_blocks: std.ArrayList([]u8) = .empty,
    next_tls_index: u32 = 0,

    fn lockModules(self: *ModuleLoader) void {
        while (!self.modules_lock.tryLock()) std.atomic.spinLoopHint();
    }

    fn unlockModules(self: *ModuleLoader) void {
        self.modules_lock.unlock();
    }

    fn notifyThreadLifecycle(reason: u64, reverse: bool) void {
        const self = g_active_loader orelse return;
        var snap: [256]DllNotifyEntry = undefined;
        var count: usize = 0;

        self.lockModules();
        for (self.modules.items) |m| {
            if (m.is_dll and m.process_attached and !m.disable_thread_calls and m.info.entry_rva != 0) {
                if (count < snap.len) {
                    snap[count] = .{ .base = m.base, .entry = m.base + m.info.entry_rva };
                    count += 1;
                }
            }
        }
        self.unlockModules();

        if (reverse) {
            var i: usize = count;
            while (i > 0) {
                i -= 1;
                _ = teb.callWin64_3(snap[i].entry, @intCast(snap[i].base), reason, 0);
            }
        } else {
            for (snap[0..count]) |e| {
                _ = teb.callWin64_3(e.entry, @intCast(e.base), reason, 0);
            }
        }
    }

    pub fn notifyThreadAttach() void {
        notifyThreadLifecycle(DLL_THREAD_ATTACH, false);
    }

    pub fn notifyThreadDetach() void {
        notifyThreadLifecycle(DLL_THREAD_DETACH, true);
    }

    pub fn init(allocator: std.mem.Allocator) ModuleLoader {
        return .{
            .allocator = allocator,
            .vm = virtual.VirtualMemory.init(allocator),
        };
    }

    pub fn deinit(self: *ModuleLoader) void {
        if (g_active_loader == self) g_active_loader = null;
        for (self.tls_blocks.items) |blk| self.allocator.free(blk);
        self.tls_blocks.deinit(self.allocator);
        for (self.modules.items) |m| {
            self.allocator.free(m.name);
            if (m.dos_path.len > 0) self.allocator.free(m.dos_path);
        }
        self.modules.deinit(self.allocator);
        for (self.search_dirs.items) |d| self.allocator.free(d);
        self.search_dirs.deinit(self.allocator);
        self.vm.deinit();
    }

    pub fn tlsArrayPtr(self: *ModuleLoader) u64 {
        return @intFromPtr(&self.tls_slots[0]);
    }

    fn initModuleTls(self: *ModuleLoader, mapped: []u8, info: *const pe.PeImageInfo) !void {
        const dir = info.data_dirs[pe.DIR_TLS];
        if (dir.virtual_address == 0 or dir.virtual_address + @sizeOf(pe.TlsDirectory64) > mapped.len) return;

        var tls_desc: pe.TlsDirectory64 = undefined;
        @memcpy(std.mem.asBytes(&tls_desc), mapped[dir.virtual_address .. dir.virtual_address + @sizeOf(pe.TlsDirectory64)]);

        if (self.next_tls_index >= MAX_TLS_MODULES) return error.OutOfMemory;
        const slot = self.next_tls_index;
        self.next_tls_index += 1;

        const raw_len: usize = if (tls_desc.end_address_of_raw_data > tls_desc.start_address_of_raw_data)
            @intCast(tls_desc.end_address_of_raw_data - tls_desc.start_address_of_raw_data)
        else
            0;
        const zero_len: usize = tls_desc.size_of_zero_fill;
        const alloc_len: usize = @max(@as(usize, 64), raw_len + zero_len);

        const tls_blk = try self.allocator.alloc(u8, alloc_len);
        @memset(tls_blk, 0);
        if (raw_len > 0 and tls_desc.start_address_of_raw_data != 0) {
            const src_ptr: [*]const u8 = @ptrFromInt(@as(usize, @intCast(tls_desc.start_address_of_raw_data)));
            @memcpy(tls_blk[0..raw_len], src_ptr[0..raw_len]);
        }
        try self.tls_blocks.append(self.allocator, tls_blk);
        self.tls_slots[slot] = @intFromPtr(tls_blk.ptr);
        self.tls_templates[slot] = .{
            .slot = slot,
            .raw_start = if (raw_len > 0) @as(usize, @intCast(tls_desc.start_address_of_raw_data)) else 0,
            .raw_len = raw_len,
            .alloc_len = alloc_len,
        };

        if (tls_desc.address_of_index != 0) {
            const idx_ptr: *u32 = @ptrFromInt(@as(usize, @intCast(tls_desc.address_of_index)));
            idx_ptr.* = slot;
        }
    }

    pub fn allocPerThreadTlsArray() ?u64 {
        const self = g_active_loader orelse return null;
        const arr = std.heap.c_allocator.create([MAX_TLS_MODULES]usize) catch return null;
        arr.* = @splat(0);
        const count = @min(self.next_tls_index, MAX_TLS_MODULES);
        for (0..count) |i| {
            const tmpl = self.tls_templates[i] orelse continue;
            const blk = std.heap.c_allocator.alloc(u8, tmpl.alloc_len) catch continue;
            @memset(blk, 0);
            if (tmpl.raw_len > 0 and tmpl.raw_start != 0) {
                const src: [*]const u8 = @ptrFromInt(tmpl.raw_start);
                @memcpy(blk[0..tmpl.raw_len], src[0..tmpl.raw_len]);
            }
            arr[tmpl.slot] = @intFromPtr(blk.ptr);
        }
        return @intFromPtr(&arr[0]);
    }

    pub fn addSearchDir(self: *ModuleLoader, dir: []const u8) !void {
        if (dir.len == 0) return;
        try self.search_dirs.append(self.allocator, try self.allocator.dupe(u8, dir));
    }

    pub fn findLoaded(self: *const ModuleLoader, name: []const u8) ?*const LoadedModule {
        const target = normalizeDllNameForOverride(name);
        for (self.modules.items) |*m| {
            if (asciiEqlIgnoreCase(m.name, name)) return m;
            if (m.is_dll and target.len > 0 and asciiEqlIgnoreCase(normalizeDllNameForOverride(m.name), target)) return m;
        }
        return null;
    }

    pub fn findByBase(self: *const ModuleLoader, base: usize) ?*const LoadedModule {
        for (self.modules.items) |*m| {
            if (m.base == base) return m;
        }
        return null;
    }

    pub fn findLoadedImageBase(addr: usize) ?usize {
        if (steam_bridge.containsImageAddress(addr)) return steam_bridge.getModuleHandle();
        const self = g_active_loader orelse return null;
        for (self.modules.items) |m| {
            if (addr >= m.base and addr < m.base + m.size) return m.base;
        }
        return null;
    }

    fn resolveBuiltinDllExport(dll_name: []const u8, func_name: []const u8) ?usize {
        return dll_dispatch.resolveDllExport(dll_name, func_name);
    }

    fn resolveBuiltinOrdinal(dll_name: []const u8, ordinal: u16) ?usize {
        if (g_ordinal_resolver) |r| {
            if (r(dll_name, ordinal)) |addr| return addr;
        }
        return dll_dispatch.resolveDllOrdinal(dll_name, ordinal, @intFromPtr(&thunkOrdinalStub));
    }

    fn resolvePeExportByOrdinal(mapped: []const u8, info: *const pe.PeImageInfo, ordinal: u16) ?pe.ExportResolution {
        const dir = info.data_dirs[pe.DIR_EXPORT];
        if (dir.virtual_address == 0 or dir.size < @sizeOf(pe.ExportDirectory)) return null;
        const exp_off: usize = dir.virtual_address;
        if (exp_off + @sizeOf(pe.ExportDirectory) > mapped.len) return null;

        var exp: pe.ExportDirectory = undefined;
        @memcpy(std.mem.asBytes(&exp), mapped[exp_off .. exp_off + @sizeOf(pe.ExportDirectory)]);

        if (@as(u32, ordinal) < exp.ordinal_base) return null;
        const idx: usize = @intCast(@as(u32, ordinal) - exp.ordinal_base);
        if (idx >= exp.number_of_functions) return null;

        const func_rva_off = @as(usize, exp.address_of_functions) + idx * 4;
        if (func_rva_off + 4 > mapped.len) return null;
        const func_rva = std.mem.readInt(u32, mapped[func_rva_off..][0..4], .little);
        if (func_rva == 0) return null;

        if (func_rva >= dir.virtual_address and func_rva < dir.virtual_address + dir.size and func_rva < mapped.len) {
            var fwd_end: usize = func_rva;
            while (fwd_end < mapped.len and mapped[fwd_end] != 0) : (fwd_end += 1) {}
            return .{ .forwarder = mapped[func_rva..fwd_end] };
        }
        return .{ .rva = func_rva };
    }

    fn resolveModuleExportByOrdinal(self: *ModuleLoader, mod: *const LoadedModule, ordinal: u16) ?usize {
        const mapped: []const u8 = @as([*]const u8, @ptrFromInt(mod.base))[0..mod.size];
        if (resolvePeExportByOrdinal(mapped, &mod.info, ordinal)) |res| {
            switch (res) {
                .rva => |rva| return mod.base + rva,
                .forwarder => |fwd| {
                    if (std.mem.indexOfScalar(u8, fwd, '.')) |dot| {
                        const tgt_dll = fwd[0..dot];
                        const tgt_sym = fwd[dot + 1 ..];
                        if (tgt_sym.len > 1 and tgt_sym[0] == '#') {
                            if (std.fmt.parseInt(u16, tgt_sym[1..], 10)) |fwd_ord| {
                                if (self.resolveOrdinalImport(tgt_dll, fwd_ord)) |addr| return addr else |_| {}
                            } else |_| {}
                        } else {
                            if (self.resolveSingleImport(tgt_dll, tgt_sym)) |addr| return addr else |_| {}
                        }
                    }
                },
            }
        }
        return null;
    }

    fn resolveNativeOrdinalImport(self: *ModuleLoader, effective_dll: []const u8, ordinal: u16) ?usize {
        if (self.loadDllByName(effective_dll)) |mod| {
            return self.resolveModuleExportByOrdinal(mod, ordinal);
        } else |_| {}
        return null;
    }

    fn resolveModuleExport(self: *ModuleLoader, mod: *const LoadedModule, proc_name: []const u8) ?usize {
        const mapped: []const u8 = @as([*]const u8, @ptrFromInt(mod.base))[0..mod.size];
        if (pe.resolveExport(mapped, &mod.info, proc_name) catch null) |res| {
            switch (res) {
                .rva => |rva| return mod.base + rva,
                .forwarder => |fwd| {
                    if (std.mem.indexOfScalar(u8, fwd, '.')) |dot| {
                        const tgt_dll = fwd[0..dot];
                        const tgt_sym = fwd[dot + 1 ..];
                        if (self.resolveSingleImport(tgt_dll, tgt_sym)) |addr| return addr else |_| {}
                    }
                },
            }
        }
        return null;
    }

    fn resolveNativeImport(self: *ModuleLoader, effective_dll: []const u8, func_name: []const u8) ?usize {
        if (traceLoadEnabled()) std.debug.print("vodka-trace: native import {s}!{s}\n", .{ effective_dll, func_name });
        if (self.loadDllByName(effective_dll)) |mod| {
            return self.resolveModuleExport(mod, func_name);
        } else |_| {}
        return null;
    }

    pub fn getProcAddress(self: *const ModuleLoader, base: usize, proc_name: []const u8) ?usize {
        if (base == 0) return null;
        if (steam_bridge.isModuleHandle(base)) {
            return steam_bridge.resolveExport(proc_name);
        }
        if (builtinPseudoName(base)) |sys_name| {
            if (game_fixes.resolveThunkOverride(sys_name, proc_name)) |addr| return addr;
            return resolveBuiltinDllExport(sys_name, proc_name);
        }
        if (self.findByBase(base)) |mod| {
            if (game_fixes.resolveThunkOverride(mod.name, proc_name)) |addr| return addr;
            if (!mod.is_dll or dll_domain.classifyDll(mod.name) == .unknown) {
                return @constCast(self).resolveModuleExport(mod, proc_name);
            }
            const mode = getDllOverrideMode(mod.name);
            switch (mode) {
                .disabled => return null,
                .native_only => return @constCast(self).resolveModuleExport(mod, proc_name),
                .native_then_builtin => {
                    if (@constCast(self).resolveModuleExport(mod, proc_name)) |addr| return addr;
                    return resolveBuiltinDllExport(mod.name, proc_name);
                },
                .builtin_only => return resolveBuiltinDllExport(mod.name, proc_name),
                .default, .builtin_then_native => {
                    if (resolveBuiltinDllExport(mod.name, proc_name)) |addr| return addr;
                    return @constCast(self).resolveModuleExport(mod, proc_name);
                },
            }
        }
        return game_fixes.resolveThunkOverride("", proc_name);
    }

    fn standardWindowsOrdinalName(dll_name: []const u8, ordinal: u16) ?[]const u8 {
        const base = normalizeDllNameForOverride(dll_name);
        if (std.ascii.eqlIgnoreCase(base, "d3d12")) {
            return switch (ordinal) {
                101 => "D3D12CreateDevice",
                102 => "D3D12GetDebugInterface",
                103 => "D3D12SerializeRootSignature",
                104 => "D3D12CreateRootSignatureDeserializer",
                105 => "D3D12SerializeVersionedRootSignature",
                106 => "D3D12CreateVersionedRootSignatureDeserializer",
                else => null,
            };
        }
        return null;
    }

    pub fn getProcAddressByOrdinal(self: *const ModuleLoader, base: usize, ordinal: u16) ?usize {
        if (builtinPseudoName(base)) |sys_name| {
            return resolveBuiltinOrdinal(sys_name, ordinal);
        }
        if (self.findByBase(base)) |mod| {
            const mode = getDllOverrideMode(mod.name);
            switch (mode) {
                .disabled => return null,
                .native_only => {
                    if (@constCast(self).resolveModuleExportByOrdinal(mod, ordinal)) |addr| return addr;
                    if (standardWindowsOrdinalName(mod.name, ordinal)) |sym| {
                        return @constCast(self).resolveModuleExport(mod, sym);
                    }
                    return null;
                },
                .native_then_builtin => {
                    if (@constCast(self).resolveModuleExportByOrdinal(mod, ordinal)) |addr| return addr;
                    if (standardWindowsOrdinalName(mod.name, ordinal)) |sym| {
                        if (@constCast(self).resolveModuleExport(mod, sym)) |addr| return addr;
                    }
                    return resolveBuiltinOrdinal(mod.name, ordinal);
                },
                .builtin_only => return resolveBuiltinOrdinal(mod.name, ordinal),
                .default, .builtin_then_native => {
                    if (@constCast(self).resolveModuleExportByOrdinal(mod, ordinal)) |addr| return addr;
                    if (standardWindowsOrdinalName(mod.name, ordinal)) |sym| {
                        if (@constCast(self).resolveModuleExport(mod, sym)) |addr| return addr;
                    }
                    return resolveBuiltinOrdinal(mod.name, ordinal);
                },
            }
        }
        return null;
    }

    fn isDllDisabledByOverride(dll_name: []const u8) bool {
        return getDllOverrideMode(dll_name) == .disabled;
    }

    const LocatedDll = struct {
        bytes: []u8,
        posix_path: []u8,
    };

    fn tryLoadFromDirWithPath(self: *const ModuleLoader, dir: []const u8, orig: []const u8, lower: []const u8) ?LocatedDll {
        const has_ext = std.mem.indexOfScalar(u8, lower, '.') != null;
        if (std.fmt.allocPrint(self.allocator, "{s}/{s}", .{ dir, lower }) catch null) |p| {
            if (readFileIfExists(self.allocator, p)) |bytes| return .{ .bytes = bytes, .posix_path = p };
            self.allocator.free(p);
        }
        if (!std.mem.eql(u8, orig, lower)) {
            if (std.fmt.allocPrint(self.allocator, "{s}/{s}", .{ dir, orig }) catch null) |p| {
                if (readFileIfExists(self.allocator, p)) |bytes| return .{ .bytes = bytes, .posix_path = p };
                self.allocator.free(p);
            }
        }
        if (!has_ext) {
            if (std.fmt.allocPrint(self.allocator, "{s}/{s}.dll", .{ dir, lower }) catch null) |p| {
                if (readFileIfExists(self.allocator, p)) |bytes| return .{ .bytes = bytes, .posix_path = p };
                self.allocator.free(p);
            }
        }
        return null;
    }

pub fn isCoreKnownDll(lower_name: []const u8) bool {
    return std.mem.eql(u8, lower_name, "ntdll.dll") or std.mem.eql(u8, lower_name, "ntdll");
}

pub fn isWindowsSystemDir(dir: []const u8) bool {
    var end = dir.len;
    while (end > 0 and (dir[end - 1] == '/' or dir[end - 1] == '\\')) : (end -= 1) {}
    const trimmed = dir[0..end];
    const suffixes = [_][]const u8{
        "/windows/system32",
        "/windows/syswow64",
        "\\windows\\system32",
        "\\windows\\syswow64",
    };
    for (suffixes) |suf| {
        if (trimmed.len >= suf.len and std.ascii.eqlIgnoreCase(trimmed[trimmed.len - suf.len ..], suf)) {
            return true;
        }
    }
    return false;
}

pub fn isForeignRuntimeBuiltinPe(bytes: []const u8) bool {
    if (bytes.len < 0x40 + 16) return false;
    const tag = bytes[0x40..@min(bytes.len, 0x40 + 24)];
    return std.mem.startsWith(u8, tag, "Wine builtin DLL") or
        std.mem.startsWith(u8, tag, "Wine placeholder DLL");
}

    fn tryLoadFromVodkaDllPath(self: *const ModuleLoader, base_only: []const u8, lower: []const u8) ?LocatedDll {
        if (getenv("VODKADLLPATH")) |env_c| {
            var it = std.mem.tokenizeScalar(u8, std.mem.span(env_c), ':');
            while (it.next()) |dir| {
                if (std.fmt.allocPrint(self.allocator, "{s}/x86_64-windows", .{dir}) catch null) |sd| {
                    defer self.allocator.free(sd);
                    if (self.tryLoadFromDirWithPath(sd, base_only, lower)) |loc| return loc;
                }
                if (self.tryLoadFromDirWithPath(dir, base_only, lower)) |loc| return loc;
            }
        }
        return null;
    }

    fn acceptLocatedDll(self: *const ModuleLoader, lower: []const u8, loc: LocatedDll) ?LocatedDll {
        if (isCoreKnownDll(lower) and isForeignRuntimeBuiltinPe(loc.bytes)) {
            self.allocator.free(loc.bytes);
            self.allocator.free(loc.posix_path);
            return null;
        }
        return loc;
    }

    fn locateDllWithPath(self: *const ModuleLoader, dll_name: []const u8) ?LocatedDll {
        if (isDllDisabledByOverride(dll_name)) return null;

        const base_only = if (std.mem.lastIndexOfAny(u8, dll_name, "\\/")) |sep|
            dll_name[sep + 1 ..]
        else
            dll_name;

        var lower_buf: [256]u8 = undefined;
        const lower_len = @min(base_only.len, lower_buf.len);
        for (0..lower_len) |i| lower_buf[i] = std.ascii.toLower(base_only[i]);
        const lower = lower_buf[0..lower_len];

        if (std.mem.indexOfAny(u8, dll_name, "\\/:") != null) {
            if (path_mod.win32ToPosixAlloc(self.allocator, dll_name, null)) |posix_p| {
                if (readFileIfExists(self.allocator, posix_p)) |bytes| {
                    if (self.acceptLocatedDll(lower, .{ .bytes = bytes, .posix_path = posix_p })) |loc| return loc;
                } else {
                    self.allocator.free(posix_p);
                }
            } else |_| {}
            if (readFileIfExists(self.allocator, dll_name)) |bytes| {
                if (self.allocator.dupe(u8, dll_name) catch null) |dup_p| {
                    if (self.acceptLocatedDll(lower, .{ .bytes = bytes, .posix_path = dup_p })) |loc| return loc;
                } else {
                    self.allocator.free(bytes);
                    return null;
                }
            }
        }

        const prefer_runtime_first = isCoreKnownDll(lower) or
            (self.search_dirs.items.len > 0 and isWindowsSystemDir(self.search_dirs.items[0]));

        if (prefer_runtime_first) {
            if (self.tryLoadFromVodkaDllPath(base_only, lower)) |loc| {
                if (self.acceptLocatedDll(lower, loc)) |ok| return ok;
            }
            for (self.search_dirs.items) |dir| {
                if (self.tryLoadFromDirWithPath(dir, base_only, lower)) |loc| {
                    if (self.acceptLocatedDll(lower, loc)) |ok| return ok;
                }
            }
        } else {
            if (self.search_dirs.items.len > 0) {
                if (self.tryLoadFromDirWithPath(self.search_dirs.items[0], base_only, lower)) |loc| {
                    if (self.acceptLocatedDll(lower, loc)) |ok| return ok;
                }
            }

            if (self.tryLoadFromVodkaDllPath(base_only, lower)) |loc| {
                if (self.acceptLocatedDll(lower, loc)) |ok| return ok;
            }

            if (self.search_dirs.items.len > 1) {
                for (self.search_dirs.items[1..]) |dir| {
                    if (self.tryLoadFromDirWithPath(dir, base_only, lower)) |loc| {
                        if (self.acceptLocatedDll(lower, loc)) |ok| return ok;
                    }
                }
            }
        }

        {
            const pfx = @import("path.zig").getPrefixDir();
            if (pfx.len > 0) {
                if (std.fmt.allocPrint(self.allocator, "{s}/drive_c/windows/system32", .{pfx}) catch null) |d| {
                    defer self.allocator.free(d);
                    if (self.tryLoadFromDirWithPath(d, base_only, lower)) |loc| {
                        if (self.acceptLocatedDll(lower, loc)) |ok| return ok;
                    }
                }
            }
        }
        return null;
    }

pub const LoadError = pe.PeError || error{
    DllNotFound,
    UnsupportedPeArch,
    InvalidImport,
    UnresolvedImport,
    InvalidParameter,
    InvalidPageProtection,
    OutOfMemory,
};

    pub fn loadDllByName(self: *ModuleLoader, dll_name: []const u8) LoadError!*const LoadedModule {
        if (getDllOverrideMode(dll_name) == .disabled) return error.DllNotFound;
        if (self.findLoaded(dll_name)) |existing| return existing;

        const loc = self.locateDllWithPath(dll_name) orelse return error.DllNotFound;
        defer self.allocator.free(loc.bytes);
        defer self.allocator.free(loc.posix_path);
        return try self.mapPeImageWithPosixPath(dll_name, loc.posix_path, loc.bytes, true);
    }

    pub fn mapPeImage(self: *ModuleLoader, name: []const u8, raw: []const u8, is_dll: bool) LoadError!*const LoadedModule {
        return self.mapPeImageWithPosixPath(name, "", raw, is_dll);
    }

    pub fn mapPeImageWithPosixPath(self: *ModuleLoader, name: []const u8, posix_path: []const u8, raw: []const u8, is_dll: bool) LoadError!*const LoadedModule {
        const info = try pe.parsePeHeaders(raw);
        if (!info.is_64bit or info.machine != pe.MACHINE_AMD64) return error.UnsupportedPeArch;

        const region = try self.vm.allocate(0, info.size_of_image, virtual.MEM_RESERVE | virtual.MEM_COMMIT, virtual.PAGE_READWRITE);
        const mapped: []u8 = @as([*]u8, @ptrFromInt(region.base))[0..info.size_of_image];
        @memset(mapped, 0);

        const hdr_copy = @min(@as(usize, info.size_of_headers), @min(raw.len, mapped.len));
        @memcpy(mapped[0..hdr_copy], raw[0..hdr_copy]);

        for (0..info.section_count) |i| {
            const sec = try pe.getSection(raw, &info, i);
            if (sec.size_of_raw_data == 0) continue;
            const dst_off: usize = sec.virtual_address;
            const src_off: usize = sec.pointer_to_raw_data;
            if (src_off >= raw.len or dst_off >= mapped.len) continue;
            const copy_len = @min(@as(usize, sec.size_of_raw_data), @min(raw.len - src_off, mapped.len - dst_off));
            @memcpy(mapped[dst_off .. dst_off + copy_len], raw[src_off .. src_off + copy_len]);
        }

        _ = try pe.applyBaseRelocations(mapped, &info, @intCast(region.base));

        const computed_dos_path: []u8 = blk: {
            if (posix_path.len > 0) {
                if (path_mod.posixToWin32Alloc(self.allocator, posix_path, null)) |wp| break :blk wp else |_| {}
            }
            if (name.len >= 2 and name[1] == ':') {
                if (self.allocator.dupe(u8, name)) |dup_n| {
                    for (dup_n) |*ch| {
                        if (ch.* == '/') ch.* = '\\';
                    }
                    break :blk dup_n;
                } else |_| {}
            } else if (name.len > 0 and name[0] == '/') {
                if (path_mod.posixToWin32Alloc(self.allocator, name, null)) |wp| break :blk wp else |_| {}
            }
            break :blk &.{};
        };

        self.lockModules();
        const mod_idx = self.modules.items.len;
        const dup_name = self.allocator.dupe(u8, name) catch |err| {
            self.unlockModules();
            if (computed_dos_path.len > 0) self.allocator.free(computed_dos_path);
            return err;
        };
        self.modules.append(self.allocator, .{
            .name = dup_name,
            .dos_path = computed_dos_path,
            .base = region.base,
            .size = info.size_of_image,
            .info = info,
            .is_dll = is_dll,
        }) catch |err| {
            self.unlockModules();
            self.allocator.free(dup_name);
            if (computed_dos_path.len > 0) self.allocator.free(computed_dos_path);
            return err;
        };
        self.unlockModules();
        errdefer {
            self.lockModules();
            const failed = self.modules.pop().?;
            self.unlockModules();
            self.allocator.free(failed.name);
            if (failed.dos_path.len > 0) self.allocator.free(failed.dos_path);
        }

        try self.resolveImageImports(mapped, &info);
        try self.initModuleTls(mapped, &info);
        const exc_dir = info.data_dirs[pe.DIR_EXCEPTION];
        if (exc_dir.virtual_address != 0 and exc_dir.size != 0) {
            seh.registerModuleExceptionTable(region.base, info.size_of_image, exc_dir.virtual_address, exc_dir.size);
        }

        for (0..info.section_count) |i| {
            const sec = try pe.getSection(raw, &info, i);
            const span = @max(sec.virtual_size, sec.size_of_raw_data);
            if (span == 0) continue;
            _ = self.vm.protectRegion(region.base + sec.virtual_address, span, sectionWinProtect(sec.characteristics)) catch {};
        }

        if (traceLoadEnabled()) {
            std.debug.print("vodka-trace: mapped \"{s}\" at 0x{x}..0x{x} entry=0x{x}\n", .{
                name, region.base, region.base + info.size_of_image, if (info.entry_rva != 0) region.base + info.entry_rva else 0,
            });
        }
        if (is_dll and info.entry_rva != 0) {
            self.lockModules();
            for (self.modules.items) |*m| {
                if (m.base == region.base) {
                    m.initialized = true;
                    break;
                }
            }
            self.unlockModules();
            _ = teb.callWin64_3(region.base + info.entry_rva, @intCast(region.base), DLL_PROCESS_ATTACH, 0);
            self.lockModules();
            for (self.modules.items) |*m| {
                if (m.base == region.base) {
                    m.process_attached = true;
                    break;
                }
            }
            self.unlockModules();
        }

        return self.findByBase(region.base) orelse &self.modules.items[mod_idx];
    }

    fn mapApiSetDll(dll_name: []const u8) []const u8 {
        return dll_domain.mapApiSetDll(dll_name);
    }

    var g_trace_pool: ?[*]u8 = null;
    var g_trace_pool_used: usize = 0;
    const TRACE_POOL_SIZE: usize = 256 * 1024;

    fn wrapTraceThunk(self: *ModuleLoader, func_name: []const u8, target: usize) usize {
        const trace_env = getenv("VODKA_TRACE_THUNK") orelse return target;
        if (builtin.cpu.arch != .x86_64) return target;
        if (std.mem.eql(u8, std.mem.span(trace_env), "2")) {
            if (std.mem.eql(u8, func_name, "WriteFile") or
                std.mem.eql(u8, func_name, "EnterCriticalSection") or
                std.mem.eql(u8, func_name, "LeaveCriticalSection") or
                std.mem.eql(u8, func_name, "GetCurrentThreadId") or
                std.mem.eql(u8, func_name, "TlsGetValue") or
                std.mem.eql(u8, func_name, "GetLastError") or
                std.mem.eql(u8, func_name, "SetLastError") or
                std.mem.eql(u8, func_name, "HeapAlloc") or
                std.mem.eql(u8, func_name, "HeapFree") or
                std.mem.eql(u8, func_name, "QueryPerformanceCounter") or
                std.mem.eql(u8, func_name, "AcquireSRWLockExclusive") or
                std.mem.eql(u8, func_name, "ReleaseSRWLockExclusive") or
                std.mem.eql(u8, func_name, "AcquireSRWLockShared") or
                std.mem.eql(u8, func_name, "ReleaseSRWLockShared") or
                std.mem.eql(u8, func_name, "LoadLibraryA") or
                std.mem.eql(u8, func_name, "GetProcAddress")) return target;
        }
        if (g_trace_pool == null) {
            const reg = self.vm.allocate(0, TRACE_POOL_SIZE, virtual.MEM_RESERVE | virtual.MEM_COMMIT, virtual.PAGE_EXECUTE_READWRITE) catch return target;
            g_trace_pool = @ptrFromInt(reg.base);
            g_trace_pool_used = 0;
        }
        if (g_trace_pool_used + 40 > TRACE_POOL_SIZE) return target;
        const name_z = std.heap.c_allocator.dupeSentinel(u8, func_name, 0) catch return target;
        const stub = g_trace_pool.? + g_trace_pool_used;
        g_trace_pool_used += 40;

        // 49 BA <imm64 &seh.g_last_thunk_name>  ; movabs r10, &g_last_thunk_name
        // 49 BB <imm64 name_z.ptr>              ; movabs r11, name_z
        // 4D 89 1A                              ; mov [r10], r11
        // 49 BA <imm64 target>                  ; movabs r10, target
        // 41 FF E2                              ; jmp r10
        stub[0] = 0x49;
        stub[1] = 0xBA;
        std.mem.writeInt(u64, stub[2..10], @intFromPtr(&seh.g_last_thunk_name), .little);
        stub[10] = 0x49;
        stub[11] = 0xBB;
        std.mem.writeInt(u64, stub[12..20], @intFromPtr(name_z.ptr), .little);
        stub[20] = 0x4D;
        stub[21] = 0x89;
        stub[22] = 0x1A;
        stub[23] = 0x49;
        stub[24] = 0xBA;
        std.mem.writeInt(u64, stub[25..33], target, .little);
        stub[33] = 0x41;
        stub[34] = 0xFF;
        stub[35] = 0xE2;
        return @intFromPtr(stub);
    }

    fn hasAppLocalNativeDll(self: *const ModuleLoader, dll_name: []const u8) bool {
        if (builtinPseudoHandle(dll_name) != null) return false;
        if (self.search_dirs.items.len == 0) return false;
        const base_only = if (std.mem.lastIndexOfAny(u8, dll_name, "\\/")) |sep|
            dll_name[sep + 1 ..]
        else
            dll_name;
        var lower_buf: [256]u8 = undefined;
        const lower_len = @min(base_only.len, lower_buf.len);
        for (0..lower_len) |i| lower_buf[i] = std.ascii.toLower(base_only[i]);
        const lower = lower_buf[0..lower_len];
        const dir = self.search_dirs.items[0];
        var path_buf: [1024]u8 = undefined;
        if (std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "{s}/{s}", .{ dir, lower })) |p| {
            path_buf[p.len] = 0;
            if (access(@ptrCast(&path_buf), 0) == 0) return true;
        } else |_| {}
        if (!std.mem.eql(u8, base_only, lower)) {
            if (std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "{s}/{s}", .{ dir, base_only })) |p| {
                path_buf[p.len] = 0;
                if (access(@ptrCast(&path_buf), 0) == 0) return true;
            } else |_| {}
        }
        return false;
    }

    fn resolveSingleImport(self: *ModuleLoader, dll_name: []const u8, func_name: []const u8) !usize {
        const mode = getDllOverrideMode(dll_name);
        if (mode == .disabled) return error.UnresolvedImport;

        // Map Windows API-set forwarder DLL names to their backing Vodka PE64 DLLs.
        const effective_dll = mapApiSetDll(dll_name);

        // Tier 3/2 direct core hook override (bound exclusively for the active game/engine).
        if (game_fixes.resolveThunkOverride(effective_dll, func_name)) |addr| {
            return self.wrapTraceThunk(func_name, addr);
        }

        // Non-system / third-party DLLs (love.dll, SDL2.dll, UnityPlayer.dll, GameAssembly.dll, etc.)
        // resolve strictly against their native PE export directory and never bind to builtin thunks.
        if (dll_domain.classifyDll(effective_dll) == .unknown) {
            if (mode == .builtin_only) return error.UnresolvedImport;
            if (self.resolveNativeImport(effective_dll, func_name)) |addr| return self.wrapTraceThunk(func_name, addr);
            return error.UnresolvedImport;
        }

        switch (mode) {
            .disabled => return error.UnresolvedImport,
            .native_only => {
                if (self.resolveNativeImport(effective_dll, func_name)) |addr| return self.wrapTraceThunk(func_name, addr);
                return error.UnresolvedImport;
            },
            .native_then_builtin => {
                if (self.resolveNativeImport(effective_dll, func_name)) |addr| return self.wrapTraceThunk(func_name, addr);
                if (resolveBuiltinDllExport(effective_dll, func_name)) |addr| return self.wrapTraceThunk(func_name, addr);
                return error.UnresolvedImport;
            },
            .builtin_only => {
                if (resolveBuiltinDllExport(effective_dll, func_name)) |addr| return self.wrapTraceThunk(func_name, addr);
                return error.UnresolvedImport;
            },
            .default => {
                // App-local non-core DLLs (e.g. game-shipped MSVCP120.dll / MSVCR120.dll)
                // resolve against their own native exports first so their C++ ABI and CRT heap stay intact.
                if (self.hasAppLocalNativeDll(effective_dll)) {
                    if (self.resolveNativeImport(effective_dll, func_name)) |addr| return addr;
                }
                if (resolveBuiltinDllExport(effective_dll, func_name)) |addr| return self.wrapTraceThunk(func_name, addr);
                if (self.resolveNativeImport(effective_dll, func_name)) |addr| return addr;
                return error.UnresolvedImport;
            },
            .builtin_then_native => {
                if (resolveBuiltinDllExport(effective_dll, func_name)) |addr| return self.wrapTraceThunk(func_name, addr);
                if (self.resolveNativeImport(effective_dll, func_name)) |addr| return addr;
                return error.UnresolvedImport;
            },
        }
    }

    fn resolveOrdinalImport(self: *ModuleLoader, dll_name: []const u8, ordinal: u16) !usize {
        const mode = getDllOverrideMode(dll_name);
        if (mode == .disabled) return error.UnresolvedImport;

        const effective_dll = mapApiSetDll(dll_name);

        // If a native module is already loaded, check its PE export directory by ordinal base first.
        if (mode != .builtin_only) {
            if (self.findLoaded(effective_dll)) |mod| {
                if (self.resolveModuleExportByOrdinal(mod, ordinal)) |addr| return addr;
            }
        }

        switch (mode) {
            .disabled => return error.UnresolvedImport,
            .native_only => {
                if (self.resolveNativeOrdinalImport(effective_dll, ordinal)) |addr| return addr;
                return error.UnresolvedImport;
            },
            .native_then_builtin => {
                if (self.resolveNativeOrdinalImport(effective_dll, ordinal)) |addr| return addr;
                if (resolveBuiltinOrdinal(effective_dll, ordinal)) |addr| return addr;
                return error.UnresolvedImport;
            },
            .builtin_only => {
                if (resolveBuiltinOrdinal(effective_dll, ordinal)) |addr| return addr;
                return error.UnresolvedImport;
            },
            .default, .builtin_then_native => {
                if (resolveBuiltinOrdinal(effective_dll, ordinal)) |addr| return addr;
                if (self.resolveNativeOrdinalImport(effective_dll, ordinal)) |addr| return addr;
                return error.UnresolvedImport;
            },
        }
    }

    fn resolveImageImports(self: *ModuleLoader, mapped: []u8, info: *const pe.PeImageInfo) !void {
        const dir = info.data_dirs[pe.DIR_IMPORT];
        if (dir.virtual_address == 0 or dir.size < @sizeOf(ImportDescriptor)) return;

        var off: usize = dir.virtual_address;
        while (off + @sizeOf(ImportDescriptor) <= mapped.len) : (off += @sizeOf(ImportDescriptor)) {
            var desc: ImportDescriptor = undefined;
            @memcpy(std.mem.asBytes(&desc), mapped[off .. off + @sizeOf(ImportDescriptor)]);
            if (desc.name_rva == 0 and desc.first_thunk == 0) break;

            const dll_name = cStrAt(mapped, desc.name_rva);
            var ilt_rva: usize = if (desc.original_first_thunk != 0) desc.original_first_thunk else desc.first_thunk;
            var iat_rva: usize = desc.first_thunk;

            while (ilt_rva + 8 <= mapped.len and iat_rva + 8 <= mapped.len) : ({
                ilt_rva += 8;
                iat_rva += 8;
            }) {
                const thunk = std.mem.readInt(u64, mapped[ilt_rva..][0..8], .little);
                if (thunk == 0) break;
                if ((thunk & (@as(u64, 1) << 63)) != 0) {
                    const ordinal: u16 = @truncate(thunk & 0xFFFF);
                    const target = self.resolveOrdinalImport(dll_name, ordinal) catch |err| {
                        if (err == error.UnresolvedImport) {
                            std.debug.print("vodka-ntdll: unresolved ordinal import {s}!#{d}\n", .{ dll_name, ordinal });
                        }
                        return err;
                    };
                    std.mem.writeInt(u64, mapped[iat_rva..][0..8], @intCast(target), .little);
                    continue;
                }

                const hint_name_rva: usize = @intCast(thunk & 0x7fffffff);
                if (hint_name_rva + 2 >= mapped.len) return error.InvalidImport;
                const func_name = cStrAt(mapped, hint_name_rva + 2);

                const target = self.resolveSingleImport(dll_name, func_name) catch |err| {
                    if (err == error.UnresolvedImport) {
                        std.debug.print("vodka-ntdll: unresolved import {s}!{s}\n", .{ dll_name, func_name });
                    }
                    return err;
                };
                std.mem.writeInt(u64, mapped[iat_rva..][0..8], @intCast(target), .little);
            }
        }
    }

    pub fn activate(self: *ModuleLoader) void {
        g_active_loader = self;
    }
};

test "ModuleLoader resolves per-DLL thunks and case-insensitive names" {
    std.testing.refAllDecls(win32_base_thunks);
    std.testing.refAllDecls(win32_user_io_thunks);
    std.testing.refAllDecls(ucrt_sys_thunks);
    std.testing.refAllDecls(msvcp_win32_thunks);
    std.testing.refAllDecls(gl_thunks);
    std.testing.refAllDecls(win32_legacy_crt_thunks);
    std.testing.refAllDecls(dll_domain);
    std.testing.refAllDecls(dll_dispatch);
    std.testing.refAllDecls(steam_bridge);
    try std.testing.expect(resolveLoaderThunk("LoadLibraryA") != null);
    try std.testing.expect(resolveLoaderThunk("GetProcAddress") != null);
    try std.testing.expect(asciiEqlIgnoreCase("KERNEL32.DLL", "kernel32.dll"));
    try std.testing.expect(ModuleLoader.resolveBuiltinDllExport("kernel32.dll", "FindFirstFileW") != null);
    try std.testing.expect(ModuleLoader.resolveBuiltinDllExport("combase.dll", "WindowsCreateString") != null);
    try std.testing.expect(ModuleLoader.resolveBuiltinDllExport("shell32.dll", "CommandLineToArgvW") != null);
    try std.testing.expectEqual(@intFromPtr(&win32_base_thunks.thunkFindClose), ModuleLoader.resolveBuiltinDllExport("kernel32.dll", "FindClose").?);
}

test "ModuleLoader ordinal import and API-set resolution" {
    try std.testing.expectEqualStrings("combase.dll", ModuleLoader.mapApiSetDll("api-ms-win-core-winrt-string-l1-1-0.dll"));
    try std.testing.expectEqualStrings("advapi32.dll", ModuleLoader.mapApiSetDll("api-ms-win-eventing-provider-l1-1-0.dll"));
    try std.testing.expectEqualStrings("shell32.dll", ModuleLoader.mapApiSetDll("api-ms-win-shcore-scaling-l1-1-1.dll"));
    try std.testing.expectEqualStrings("ucrtbase.dll", ModuleLoader.mapApiSetDll("api-ms-win-crt-runtime-l1-1-0.dll"));

    // Built-in oleaut32 & ws2_32 ordinals
    try std.testing.expectEqual(@intFromPtr(&win32_base_thunks.thunkSysAllocString), ModuleLoader.resolveBuiltinOrdinal("oleaut32.dll", 2).?);
    try std.testing.expectEqual(@intFromPtr(&win32_base_thunks.thunkSysFreeString), ModuleLoader.resolveBuiltinOrdinal("OLEAUT32.DLL", 6).?);
    try std.testing.expectEqual(@intFromPtr(&net_input_thunks.thunkWSAStartup), ModuleLoader.resolveBuiltinOrdinal("ws2_32.dll", 115).?);
    try std.testing.expect(ModuleLoader.resolveBuiltinOrdinal("comctl32.dll", 410) != null);

    // PE export table lookup by ordinal base
    var mapped: [0x300]u8 = @splat(0);
    const exp = pe.ExportDirectory{
        .characteristics = 0,
        .time_date_stamp = 0,
        .major_version = 0,
        .minor_version = 0,
        .name_rva = 0,
        .ordinal_base = 10,
        .number_of_functions = 3,
        .number_of_names = 0,
        .address_of_functions = 0x140,
        .address_of_names = 0,
        .address_of_name_ordinals = 0,
    };
    @memcpy(mapped[0x100 .. 0x100 + @sizeOf(pe.ExportDirectory)], std.mem.asBytes(&exp));
    std.mem.writeInt(u32, mapped[0x140..0x144], 0x2010, .little); // ordinal 10
    std.mem.writeInt(u32, mapped[0x144..0x148], 0x2020, .little); // ordinal 11
    std.mem.writeInt(u32, mapped[0x148..0x14C], 0x2030, .little); // ordinal 12
    var info = std.mem.zeroes(pe.PeImageInfo);
    info.data_dirs[pe.DIR_EXPORT] = .{ .virtual_address = 0x100, .size = 0x80 };

    const res11 = ModuleLoader.resolvePeExportByOrdinal(&mapped, &info, 11).?;
    try std.testing.expectEqual(@as(u32, 0x2020), res11.rva);
    try std.testing.expect(ModuleLoader.resolvePeExportByOrdinal(&mapped, &info, 9) == null);
    try std.testing.expect(ModuleLoader.resolvePeExportByOrdinal(&mapped, &info, 13) == null);
}

test "parseDllOverrideMode parses all override modes and forms" {
    try std.testing.expectEqual(DllOverrideMode.default, parseDllOverrideMode("", "dxgi.dll"));
    try std.testing.expectEqual(DllOverrideMode.default, parseDllOverrideMode("d3d11=n", "dxgi.dll"));

    try std.testing.expectEqual(DllOverrideMode.disabled, parseDllOverrideMode("dxgi=", "dxgi.dll"));
    try std.testing.expectEqual(DllOverrideMode.disabled, parseDllOverrideMode("dxgi=d", "dxgi"));
    try std.testing.expectEqual(DllOverrideMode.disabled, parseDllOverrideMode("dxgi=disabled", "DXGI.DLL"));

    try std.testing.expectEqual(DllOverrideMode.native_only, parseDllOverrideMode("dxgi=n", "dxgi.dll"));
    try std.testing.expectEqual(DllOverrideMode.native_only, parseDllOverrideMode("dxgi=native", "dxgi"));

    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode("dxgi=n,b", "dxgi.dll"));
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode("dxgi=native,builtin", "dxgi"));
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode("dxgi = N , Builtin ", "DXGI.dll"));

    try std.testing.expectEqual(DllOverrideMode.builtin_only, parseDllOverrideMode("dxgi=b", "dxgi.dll"));
    try std.testing.expectEqual(DllOverrideMode.builtin_only, parseDllOverrideMode("dxgi=builtin", "dxgi"));

    try std.testing.expectEqual(DllOverrideMode.builtin_then_native, parseDllOverrideMode("dxgi=b,n", "dxgi.dll"));
    try std.testing.expectEqual(DllOverrideMode.builtin_then_native, parseDllOverrideMode("dxgi=builtin,native", "dxgi"));
}

test "parseDllOverrideMode handles comma lists, .dll stripping, case-insensitivity, paths" {
    const rules = "dxgi,d3d11.dll,D3D10CORE.DLL,d3d9,d3d8,d3d12=n,b;kernel32=b";
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode(rules, "dxgi"));
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode(rules, "DXGI.DLL"));
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode(rules, "d3d11"));
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode(rules, "d3d10core.dll"));
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode(rules, "D3D9.Dll"));
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode(rules, "d3d8.dll"));
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode(rules, "C:\\Windows\\System32\\d3d12.dll"));
    try std.testing.expectEqual(DllOverrideMode.builtin_only, parseDllOverrideMode(rules, "kernel32.dll"));
    try std.testing.expectEqual(DllOverrideMode.default, parseDllOverrideMode(rules, "user32.dll"));
}

test "parseDllOverrideMode wildcard precedence and last-rule-wins" {
    // Wildcard applies to unmatched DLLs; exact match always beats wildcard regardless of order.
    try std.testing.expectEqual(DllOverrideMode.native_only, parseDllOverrideMode("*=b;dxgi=n", "dxgi.dll"));
    try std.testing.expectEqual(DllOverrideMode.builtin_only, parseDllOverrideMode("*=b;dxgi=n", "d3d11.dll"));

    try std.testing.expectEqual(DllOverrideMode.native_only, parseDllOverrideMode("dxgi=n;*=b", "dxgi.dll"));
    try std.testing.expectEqual(DllOverrideMode.builtin_only, parseDllOverrideMode("dxgi=n;*=b", "d3d11.dll"));

    // Last matching exact rule wins.
    try std.testing.expectEqual(DllOverrideMode.native_only, parseDllOverrideMode("dxgi=b;dxgi.dll=n", "dxgi"));
    try std.testing.expectEqual(DllOverrideMode.disabled, parseDllOverrideMode("dxgi,d3d11=n,b;d3d11=d", "d3d11.dll"));
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode("dxgi,d3d11=n,b;d3d11=d", "dxgi.dll"));

    // Last matching wildcard wins.
    try std.testing.expectEqual(DllOverrideMode.native_then_builtin, parseDllOverrideMode("*=b;*=n,b", "d3d11.dll"));

    // Malformed entries are ignored without clobbering valid matches.
    try std.testing.expectEqual(DllOverrideMode.native_only, parseDllOverrideMode("dxgi=n;broken_rule;dxgi=unknown", "dxgi.dll"));
    try std.testing.expectEqual(DllOverrideMode.default, parseDllOverrideMode("*=n", ""));
}
