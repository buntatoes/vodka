// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Win32 Registry & Security thunks (advapi32.dll -> libvodka_ntdll.so -> vodkaserver).
// Uses live AF_UNIX binary RPC when vodkaserver is running, with automatic in-process fallback.

const std = @import("std");
const builtin = @import("builtin");
const path_mod = @import("path.zig");
const rpc = @import("rpc_client.zig");
const steam_bridge = @import("steam_bridge.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const ERROR_SUCCESS: i32 = 0;
const ERROR_FILE_NOT_FOUND: i32 = 2;
const ERROR_INVALID_HANDLE: i32 = 6;
const ERROR_INVALID_PARAMETER: i32 = 87;
const ERROR_MORE_DATA: i32 = 234;

const HKEY_CLASSES_ROOT: usize = 0x80000000;
const HKEY_CURRENT_USER: usize = 0x80000001;
const HKEY_LOCAL_MACHINE: usize = 0x80000002;
const HKEY_USERS: usize = 0x80000003;

const REG_CREATED_NEW_KEY: u32 = 1;
const REG_OPENED_EXISTING_KEY: u32 = 2;

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

const KeyEntry = struct {
    in_use: bool = false,
    path: [512]u8 = @splat(0),
    path_len: usize = 0,
};

const LocalVal = struct {
    key_path: []u8,
    val_name: []u8,
    val_type: u32,
    data: []u8,
};

var g_keys: [128]KeyEntry = @splat(.{});
var g_key_lock: std.atomic.Mutex = .unlocked;

var g_rpc_tried: bool = false;
var g_rpc_client: ?rpc.RpcClient = null;
var g_local_vals: std.ArrayList(LocalVal) = .empty;

fn getRpcClient() ?*rpc.RpcClient {
    if (!g_rpc_tried) {
        g_rpc_tried = true;
        g_rpc_client = rpc.RpcClient.tryConnect(std.heap.c_allocator);
    }
    if (g_rpc_client != null) return &g_rpc_client.?;
    return null;
}

fn rootPrefix(hkey: usize) ?[]const u8 {
    // Win64 standard HKEYs are sign-extended 32-bit values (e.g. 0xFFFFFFFF80000001),
    // while some callers pass zero-extended 0x0000000080000001. Accept both.
    const hi: u32 = if (@sizeOf(usize) == 8) @truncate(hkey >> 32) else 0;
    const lo: u32 = @truncate(hkey);
    if (hi != 0 and hi != 0xFFFF_FFFF) return null;
    return switch (lo) {
        0x80000002 => "Machine",
        0x80000001 => "User\\.Default",
        0x80000003 => "User",
        0x80000000 => "Machine\\Software\\Classes",
        0x80000005 => "Machine\\System\\CurrentControlSet\\Hardware Profiles\\Current",
        else => null,
    };
}

fn lookupKeyPath(hkey: usize, out: *[512]u8) ?[]const u8 {
    if (rootPrefix(hkey)) |root| {
        @memcpy(out[0..root.len], root);
        return out[0..root.len];
    }
    if (hkey < 0x1000) return null;
    const idx = hkey - 0x1000;
    if (idx >= g_keys.len or !g_keys[idx].in_use) return null;
    const len = g_keys[idx].path_len;
    @memcpy(out[0..len], g_keys[idx].path[0..len]);
    return out[0..len];
}

fn allocKeyHandle(full_path: []const u8) ?usize {
    if (full_path.len > 512) return null;
    while (!g_key_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_key_lock.unlock();

    for (&g_keys, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.in_use = true;
            @memcpy(slot.path[0..full_path.len], full_path);
            slot.path_len = full_path.len;
            return 0x1000 + idx;
        }
    }
    return null;
}

fn combineKeyPath(base: []const u8, subkey: []const u8, out: *[512]u8) ?[]const u8 {
    var trimmed = subkey;
    while (trimmed.len > 0 and trimmed[0] == '\\') trimmed = trimmed[1..];
    while (trimmed.len > 0 and trimmed[trimmed.len - 1] == '\\') trimmed = trimmed[0 .. trimmed.len - 1];
    if (trimmed.len == 0) {
        if (base.len > out.len) return null;
        @memcpy(out[0..base.len], base);
        return out[0..base.len];
    }
    if (base.len + 1 + trimmed.len > out.len) return null;
    @memcpy(out[0..base.len], base);
    out[base.len] = '\\';
    @memcpy(out[base.len + 1 .. base.len + 1 + trimmed.len], trimmed);
    return out[0 .. base.len + 1 + trimmed.len];
}

fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

fn localSetValue(key_path: []const u8, name: []const u8, val_type: u32, data: []const u8) bool {
    const allocator = std.heap.c_allocator;
    while (!g_key_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_key_lock.unlock();

    for (g_local_vals.items) |*v| {
        if (asciiEqlIgnoreCase(v.key_path, key_path) and asciiEqlIgnoreCase(v.val_name, name)) {
            const dup = allocator.dupe(u8, data) catch return false;
            allocator.free(v.data);
            v.val_type = val_type;
            v.data = dup;
            return true;
        }
    }
    const kp = allocator.dupe(u8, key_path) catch return false;
    const vn = allocator.dupe(u8, name) catch {
        allocator.free(kp);
        return false;
    };
    const vd = allocator.dupe(u8, data) catch {
        allocator.free(kp);
        allocator.free(vn);
        return false;
    };
    g_local_vals.append(allocator, .{ .key_path = kp, .val_name = vn, .val_type = val_type, .data = vd }) catch return false;
    return true;
}

fn localGetValue(key_path: []const u8, name: []const u8, out_type: ?*u32, out_buf: []u8) ?usize {
    while (!g_key_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_key_lock.unlock();

    for (g_local_vals.items) |*v| {
        if (asciiEqlIgnoreCase(v.key_path, key_path) and asciiEqlIgnoreCase(v.val_name, name)) {
            if (out_type) |t| t.* = v.val_type;
            const n = @min(v.data.len, out_buf.len);
            @memcpy(out_buf[0..n], v.data[0..n]);
            return v.data.len;
        }
    }
    return null;
}

fn localDeleteValue(key_path: []const u8, name: []const u8) bool {
    const allocator = std.heap.c_allocator;
    while (!g_key_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_key_lock.unlock();

    for (g_local_vals.items, 0..) |*v, idx| {
        if (asciiEqlIgnoreCase(v.key_path, key_path) and asciiEqlIgnoreCase(v.val_name, name)) {
            allocator.free(v.key_path);
            allocator.free(v.val_name);
            allocator.free(v.data);
            _ = g_local_vals.swapRemove(idx);
            return true;
        }
    }
    return false;
}

fn openOrCreateKey(hkey: usize, subkey: []const u8, result: *usize, disp: ?*u32, is_create: bool) i32 {
    var base_buf: [512]u8 = undefined;
    const base = lookupKeyPath(hkey, &base_buf) orelse return ERROR_INVALID_HANDLE;
    var full_buf: [512]u8 = undefined;
    const full = combineKeyPath(base, subkey, &full_buf) orelse return ERROR_INVALID_PARAMETER;
    const handle = allocKeyHandle(full) orelse return ERROR_INVALID_PARAMETER;
    result.* = handle;
    if (disp) |d| d.* = if (is_create) REG_CREATED_NEW_KEY else REG_OPENED_EXISTING_KEY;
    return ERROR_SUCCESS;
}

pub fn thunkRegCreateKeyExA(
    hkey: usize,
    subkey_c: ?[*:0]const u8,
    _: u32,
    _: ?[*:0]const u8,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    result: ?*usize,
    disp: ?*u32,
) callconv(win64_cc) i32 {
    const res = result orelse return ERROR_INVALID_PARAMETER;
    const sub = if (subkey_c) |s| std.mem.span(s) else "";
    return openOrCreateKey(hkey, sub, res, disp, true);
}

pub fn thunkRegCreateKeyExW(
    hkey: usize,
    subkey_w: ?[*:0]const u16,
    _: u32,
    _: ?[*:0]const u16,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    result: ?*usize,
    disp: ?*u32,
) callconv(win64_cc) i32 {
    const res = result orelse return ERROR_INVALID_PARAMETER;
    if (subkey_w) |w| {
        const u = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return ERROR_INVALID_PARAMETER;
        defer std.heap.c_allocator.free(u);
        return openOrCreateKey(hkey, u, res, disp, true);
    }
    return openOrCreateKey(hkey, "", res, disp, true);
}

pub fn thunkRegOpenKeyExA(
    hkey: usize,
    subkey_c: ?[*:0]const u8,
    _: u32,
    _: u32,
    result: ?*usize,
) callconv(win64_cc) i32 {
    const res = result orelse return ERROR_INVALID_PARAMETER;
    const sub = if (subkey_c) |s| std.mem.span(s) else "";
    return openOrCreateKey(hkey, sub, res, null, false);
}

pub fn thunkRegOpenKeyExW(
    hkey: usize,
    subkey_w: ?[*:0]const u16,
    _: u32,
    _: u32,
    result: ?*usize,
) callconv(win64_cc) i32 {
    const res = result orelse return ERROR_INVALID_PARAMETER;
    if (subkey_w) |w| {
        const u = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return ERROR_INVALID_PARAMETER;
        defer std.heap.c_allocator.free(u);
        const rc = openOrCreateKey(hkey, u, res, null, false);
        if (std.c.getenv("VODKA_TRACE_API") != null) {
            std.debug.print("vodka-api: RegOpenKeyExW(0x{x}, \"{s}\") -> {d}\n", .{ hkey, u, rc });
        }
        return rc;
    }
    return openOrCreateKey(hkey, "", res, null, false);
}

fn setValueImpl(hkey: usize, name: []const u8, val_type: u32, data: []const u8) i32 {
    var key_buf: [512]u8 = undefined;
    const key_path = lookupKeyPath(hkey, &key_buf) orelse return ERROR_INVALID_HANDLE;

    if (getRpcClient()) |client| {
        var payload: std.ArrayList(u8) = .empty;
        defer payload.deinit(std.heap.c_allocator);
        payload.appendSlice(std.heap.c_allocator, key_path) catch return ERROR_INVALID_PARAMETER;
        payload.append(std.heap.c_allocator, 0) catch return ERROR_INVALID_PARAMETER;
        payload.appendSlice(std.heap.c_allocator, name) catch return ERROR_INVALID_PARAMETER;
        payload.append(std.heap.c_allocator, 0) catch return ERROR_INVALID_PARAMETER;
        payload.appendSlice(std.heap.c_allocator, data) catch return ERROR_INVALID_PARAMETER;

        var req = rpc.GenericRequest{ .raw = @splat(0) };
        std.mem.writeInt(u32, req.raw[12..16], val_type, .little);
        var dummy: [0]u8 = .{};
        if (client.call(.reg_set_value, &req, payload.items, &dummy)) |res| {
            if (res.reply.header.@"error" == rpc.STATUS_SUCCESS) return ERROR_SUCCESS;
        }
    }

    return if (localSetValue(key_path, name, val_type, data)) ERROR_SUCCESS else ERROR_INVALID_PARAMETER;
}

pub fn thunkRegSetValueExA(
    hkey: usize,
    name_c: ?[*:0]const u8,
    _: u32,
    val_type: u32,
    data: ?[*]const u8,
    cb_data: u32,
) callconv(win64_cc) i32 {
    const name = if (name_c) |n| std.mem.span(n) else "";
    const slice: []const u8 = if (data) |d| d[0..cb_data] else "";
    return setValueImpl(hkey, name, val_type, slice);
}

pub fn thunkRegSetValueExW(
    hkey: usize,
    name_w: ?[*:0]const u16,
    _: u32,
    val_type: u32,
    data: ?[*]const u8,
    cb_data: u32,
) callconv(win64_cc) i32 {
    const slice: []const u8 = if (data) |d| d[0..cb_data] else "";
    if (name_w) |w| {
        const u = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return ERROR_INVALID_PARAMETER;
        defer std.heap.c_allocator.free(u);
        return setValueImpl(hkey, u, val_type, slice);
    }
    return setValueImpl(hkey, "", val_type, slice);
}

fn writeRegString(src: []const u8, is_wide: bool, out_buf: []u8) ?usize {
    if (is_wide) {
        const needed = (src.len + 1) * 2;
        if (needed > out_buf.len) return null;
        for (src, 0..) |ch, i| {
            std.mem.writeInt(u16, out_buf[i * 2 ..][0..2], ch, .little);
        }
        std.mem.writeInt(u16, out_buf[src.len * 2 ..][0..2], 0, .little);
        return needed;
    } else {
        const needed = src.len + 1;
        if (needed > out_buf.len) return null;
        @memcpy(out_buf[0..src.len], src);
        out_buf[src.len] = 0;
        return needed;
    }
}

fn queryVirtualSteamValue(key_path: []const u8, name: []const u8, is_wide: bool, out_type: *u32, out_buf: []u8) ?usize {
    if (!steam_bridge.isAvailable()) return null;
    if (asciiEqlIgnoreCase(key_path, "User\\.Default\\Software\\Valve\\Steam\\ActiveProcess")) {
        if (asciiEqlIgnoreCase(name, "pid")) {
            out_type.* = 4; // REG_DWORD
            std.mem.writeInt(u32, out_buf[0..4], steam_bridge.activeProcessPid(), .little);
            return 4;
        }
        if (asciiEqlIgnoreCase(name, "ActiveUser")) {
            out_type.* = 4; // REG_DWORD
            std.mem.writeInt(u32, out_buf[0..4], 1, .little);
            return 4;
        }
        if (asciiEqlIgnoreCase(name, "SteamClientDll64")) {
            out_type.* = 1; // REG_SZ
            return writeRegString("C:\\Program Files (x86)\\Steam\\steamclient64.dll", is_wide, out_buf);
        }
        if (asciiEqlIgnoreCase(name, "SteamClientDll")) {
            out_type.* = 1; // REG_SZ
            return writeRegString("C:\\Program Files (x86)\\Steam\\steamclient.dll", is_wide, out_buf);
        }
        if (asciiEqlIgnoreCase(name, "Universe")) {
            out_type.* = 1; // REG_SZ
            return writeRegString("Public", is_wide, out_buf);
        }
    } else if (asciiEqlIgnoreCase(key_path, "User\\.Default\\Software\\Valve\\Steam")) {
        if (asciiEqlIgnoreCase(name, "SteamPath")) {
            out_type.* = 1;
            return writeRegString("C:/Program Files (x86)/Steam", is_wide, out_buf);
        }
        if (asciiEqlIgnoreCase(name, "SteamExe")) {
            out_type.* = 1;
            return writeRegString("C:/Program Files (x86)/Steam/steam.exe", is_wide, out_buf);
        }
    }
    return null;
}

fn queryValueImpl(hkey: usize, name: []const u8, out_type: ?*u32, data_out: ?[*]u8, cb_data: ?*u32, is_wide: bool) i32 {
    var key_buf: [512]u8 = undefined;
    const key_path = lookupKeyPath(hkey, &key_buf) orelse return ERROR_INVALID_HANDLE;

    var tmp_buf: [4096]u8 = @splat(0);
    var actual_len: usize = 0;
    var found_type: u32 = 1;
    var found = false;

    if (getRpcClient()) |client| {
        var payload: std.ArrayList(u8) = .empty;
        defer payload.deinit(std.heap.c_allocator);
        payload.appendSlice(std.heap.c_allocator, key_path) catch return ERROR_INVALID_PARAMETER;
        payload.append(std.heap.c_allocator, 0) catch return ERROR_INVALID_PARAMETER;
        payload.appendSlice(std.heap.c_allocator, name) catch return ERROR_INVALID_PARAMETER;

        const req = rpc.GenericRequest{ .raw = @splat(0) };
        if (client.call(.reg_get_value, &req, payload.items, &tmp_buf)) |res| {
            if (res.reply.header.@"error" == rpc.STATUS_SUCCESS) {
                actual_len = res.vararg_len;
                found_type = std.mem.readInt(u32, res.reply.raw[12..16], .little);
                found = true;
            }
        }
    }

    if (!found) {
        if (localGetValue(key_path, name, &found_type, &tmp_buf)) |n| {
            actual_len = n;
            found = true;
        }
    }
    if (!found) {
        if (queryVirtualSteamValue(key_path, name, is_wide, &found_type, &tmp_buf)) |n| {
            actual_len = n;
            found = true;
        }
    }
    if (!found) {
        if (getenv("VODKA_TRACE_API") != null) {
            std.debug.print("vodka-api: RegQueryValueEx(\"{s}\", \"{s}\", wide={}) -> NOT_FOUND\n", .{ key_path, name, is_wide });
        }
        return ERROR_FILE_NOT_FOUND;
    }

    if (getenv("VODKA_TRACE_API") != null) {
        if (found_type == 4 and actual_len >= 4) {
            const dw = std.mem.readInt(u32, tmp_buf[0..4], .little);
            std.debug.print("vodka-api: RegQueryValueEx(\"{s}\", \"{s}\", wide={}) -> DWORD 0x{x} ({d})\n", .{ key_path, name, is_wide, dw, dw });
        } else {
            std.debug.print("vodka-api: RegQueryValueEx(\"{s}\", \"{s}\", wide={}) -> type={d} len={d}\n", .{ key_path, name, is_wide, found_type, actual_len });
        }
    }

    if (out_type) |t| t.* = found_type;
    if (cb_data) |cb| {
        const cap = cb.*;
        cb.* = @intCast(actual_len);
        if (data_out) |dst| {
            if (cap < actual_len) return ERROR_MORE_DATA;
            @memcpy(dst[0..actual_len], tmp_buf[0..actual_len]);
        }
    }
    return ERROR_SUCCESS;
}

pub fn thunkRegQueryValueExA(
    hkey: usize,
    name_c: ?[*:0]const u8,
    _: ?*u32,
    out_type: ?*u32,
    data_out: ?[*]u8,
    cb_data: ?*u32,
) callconv(win64_cc) i32 {
    const name = if (name_c) |n| std.mem.span(n) else "";
    return queryValueImpl(hkey, name, out_type, data_out, cb_data, false);
}

pub fn thunkRegQueryValueExW(
    hkey: usize,
    name_w: ?[*:0]const u16,
    _: ?*u32,
    out_type: ?*u32,
    data_out: ?[*]u8,
    cb_data: ?*u32,
) callconv(win64_cc) i32 {
    if (name_w) |w| {
        const u = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return ERROR_INVALID_PARAMETER;
        defer std.heap.c_allocator.free(u);
        return queryValueImpl(hkey, u, out_type, data_out, cb_data, true);
    }
    return queryValueImpl(hkey, "", out_type, data_out, cb_data, true);
}

fn deleteValueImpl(hkey: usize, name: []const u8) i32 {
    var key_buf: [512]u8 = undefined;
    const key_path = lookupKeyPath(hkey, &key_buf) orelse return ERROR_INVALID_HANDLE;

    if (getRpcClient()) |client| {
        if (client.regDeleteValue(std.heap.c_allocator, key_path, name)) return ERROR_SUCCESS;
        return ERROR_FILE_NOT_FOUND;
    }
    return if (localDeleteValue(key_path, name)) ERROR_SUCCESS else ERROR_FILE_NOT_FOUND;
}

pub fn thunkRegDeleteValueA(hkey: usize, name_c: ?[*:0]const u8) callconv(win64_cc) i32 {
    const name = if (name_c) |n| std.mem.span(n) else "";
    return deleteValueImpl(hkey, name);
}

pub fn thunkRegDeleteValueW(hkey: usize, name_w: ?[*:0]const u16) callconv(win64_cc) i32 {
    if (name_w) |w| {
        const u = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return ERROR_INVALID_PARAMETER;
        defer std.heap.c_allocator.free(u);
        return deleteValueImpl(hkey, u);
    }
    return deleteValueImpl(hkey, "");
}

pub fn thunkRegFlushKey(hkey: usize) callconv(win64_cc) i32 {
    var key_buf: [512]u8 = undefined;
    _ = lookupKeyPath(hkey, &key_buf) orelse return ERROR_INVALID_HANDLE;
    if (getRpcClient()) |client| {
        var dump: [4096]u8 = undefined;
        _ = client.flushRegistry(&dump);
    }
    return ERROR_SUCCESS;
}

pub fn thunkRegCloseKey(hkey: usize) callconv(win64_cc) i32 {
    if (rootPrefix(hkey) != null) return ERROR_SUCCESS;
    if (hkey < 0x1000) return ERROR_INVALID_HANDLE;
    const idx = hkey - 0x1000;
    while (!g_key_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_key_lock.unlock();
    if (idx >= g_keys.len or !g_keys[idx].in_use) return ERROR_INVALID_HANDLE;
    g_keys[idx].in_use = false;
    return ERROR_SUCCESS;
}

fn currentUserSlice() []const u8 {
    if (getenv("VODKA_USER")) |u| return std.mem.span(u);
    if (getenv("USER")) |u| return std.mem.span(u);
    if (getenv("LOGNAME")) |u| return std.mem.span(u);
    return "vodka";
}

pub fn thunkGetUserNameA(buf: ?[*]u8, len_ptr: ?*u32) callconv(win64_cc) i32 {
    const lptr = len_ptr orelse return 0;
    const user = currentUserSlice();
    const needed: u32 = @intCast(user.len + 1);
    if (buf == null or lptr.* < needed) {
        lptr.* = needed;
        return 0;
    }
    @memcpy(buf.?[0..user.len], user);
    buf.?[user.len] = 0;
    lptr.* = needed;
    return 1;
}

pub fn thunkGetUserNameW(buf: ?[*]u16, len_ptr: ?*u32) callconv(win64_cc) i32 {
    const lptr = len_ptr orelse return 0;
    const user = currentUserSlice();
    const needed: u32 = @intCast(user.len + 1);
    if (buf == null or lptr.* < needed) {
        lptr.* = needed;
        return 0;
    }
    for (user, 0..) |c, i| buf.?[i] = c;
    buf.?[user.len] = 0;
    lptr.* = needed;
    return 1;
}

pub fn resolveRegThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "RegCreateKeyExA", @intFromPtr(&thunkRegCreateKeyExA) },
        .{ "RegCreateKeyExW", @intFromPtr(&thunkRegCreateKeyExW) },
        .{ "RegOpenKeyExA", @intFromPtr(&thunkRegOpenKeyExA) },
        .{ "RegOpenKeyExW", @intFromPtr(&thunkRegOpenKeyExW) },
        .{ "RegSetValueExA", @intFromPtr(&thunkRegSetValueExA) },
        .{ "RegSetValueExW", @intFromPtr(&thunkRegSetValueExW) },
        .{ "RegQueryValueExA", @intFromPtr(&thunkRegQueryValueExA) },
        .{ "RegQueryValueExW", @intFromPtr(&thunkRegQueryValueExW) },
        .{ "RegDeleteValueA", @intFromPtr(&thunkRegDeleteValueA) },
        .{ "RegDeleteValueW", @intFromPtr(&thunkRegDeleteValueW) },
        .{ "RegFlushKey", @intFromPtr(&thunkRegFlushKey) },
        .{ "RegCloseKey", @intFromPtr(&thunkRegCloseKey) },
        .{ "GetUserNameA", @intFromPtr(&thunkGetUserNameA) },
        .{ "GetUserNameW", @intFromPtr(&thunkGetUserNameW) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

test "reg_thunks key create/set/query/delete round-trip" {
    g_rpc_tried = true;
    g_rpc_client = null;

    var key: usize = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, thunkRegCreateKeyExA(HKEY_LOCAL_MACHINE, "Software\\VodkaTest", 0, null, 0, 0, null, &key, null));
    const v = "Native";
    try std.testing.expectEqual(ERROR_SUCCESS, thunkRegSetValueExA(key, "Mode", 0, 1, v.ptr, v.len + 1));

    var out: [32]u8 = @splat(0);
    var out_len: u32 = out.len;
    var out_type: u32 = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, thunkRegQueryValueExA(key, "Mode", null, &out_type, &out, &out_len));
    try std.testing.expectEqual(@as(u32, 1), out_type);
    try std.testing.expectEqualStrings("Native", out[0..6]);

    try std.testing.expectEqual(ERROR_SUCCESS, thunkRegDeleteValueA(key, "Mode"));
    try std.testing.expectEqual(ERROR_FILE_NOT_FOUND, thunkRegQueryValueExA(key, "Mode", null, null, &out, &out_len));
    try std.testing.expectEqual(ERROR_SUCCESS, thunkRegCloseKey(key));
}
