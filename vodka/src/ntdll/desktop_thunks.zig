// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Desktop, Crypto, COM, Shell, and PSAPI Unix boundary thunks
// (bcrypt.dll -> getrandom, ole32.dll -> CoTaskMem/CoCreateGuid, shell32.dll -> SHGetFolderPath,
// psapi.dll -> process memory info).

const std = @import("std");
const builtin = @import("builtin");
const path_mod = @import("path.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const O_RDONLY: c_int = 0;
const O_CLOEXEC: c_int = if (builtin.os.tag == .freebsd) 0x100000 else 0o2000000;

extern "c" fn getrandom(buf: [*]u8, buflen: usize, flags: c_uint) isize;
extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn malloc(size: usize) ?*anyopaque;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn access(path: [*:0]const u8, mode: c_int) c_int;
extern "c" fn symlink(target: [*:0]const u8, linkpath: [*:0]const u8) c_int;

pub const Guid = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,
};

pub const ProcessMemoryCounters = extern struct {
    cb: u32,
    PageFaultCount: u32,
    PeakWorkingSetSize: usize,
    WorkingSetSize: usize,
    QuotaPeakPagedPoolUsage: usize,
    QuotaPagedPoolUsage: usize,
    QuotaPeakNonPagedPoolUsage: usize,
    QuotaNonPagedPoolUsage: usize,
    PagefileUsage: usize,
    PeakPagefileUsage: usize,
};

fn fillRandomBytes(buf: []u8) bool {
    var off: usize = 0;
    while (off < buf.len) {
        const n = getrandom(buf.ptr + off, buf.len - off, 0);
        if (n > 0) {
            off += @intCast(n);
            continue;
        }
        const fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
        if (fd < 0) return false;
        defer _ = close(fd);
        const r = read(fd, buf.ptr + off, buf.len - off);
        if (r <= 0) return false;
        off += @intCast(r);
    }
    return true;
}

// ---- BCrypt ----
pub fn thunkBCryptGenRandom(_: ?*anyopaque, buf: ?[*]u8, len: u32, _: u32) callconv(win64_cc) i32 {
    const b = buf orelse return @bitCast(@as(u32, 0xC000000D));
    if (len == 0) return 0;
    return if (fillRandomBytes(b[0..len])) 0 else @bitCast(@as(u32, 0xC0000001));
}

// ---- OLE32 / COM ----
pub fn thunkCoInitialize(_: ?*anyopaque) callconv(win64_cc) i32 {
    return 0; // S_OK
}

pub fn thunkCoInitializeEx(_: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return 0; // S_OK
}

pub fn thunkCoUninitialize() callconv(win64_cc) void {}

pub fn thunkCoTaskMemAlloc(cb: usize) callconv(win64_cc) ?*anyopaque {
    return malloc(if (cb == 0) 1 else cb);
}

pub fn thunkCoTaskMemFree(pv: ?*anyopaque) callconv(win64_cc) void {
    if (pv != null) free(pv);
}

pub fn thunkCoCreateGuid(pguid: ?*Guid) callconv(win64_cc) i32 {
    const g = pguid orelse return @bitCast(@as(u32, 0x80070057));
    var raw: [16]u8 = undefined;
    if (!fillRandomBytes(&raw)) return @bitCast(@as(u32, 0x80004005));
    raw[7] = (raw[7] & 0x0F) | 0x40; // UUID v4 (high nibble of LE data3)
    raw[8] = (raw[8] & 0x3F) | 0x80; // RFC 4122 variant
    @memcpy(std.mem.asBytes(g), &raw);
    return 0; // S_OK
}

// ---- Shell32 ----
fn folderPathForCsidl(csidl: i32) []const u8 {
    return switch (csidl & 0xFF) {
        0x0000, 0x0010 => "C:\\users\\steamuser\\Desktop",
        0x0019 => "C:\\users\\Public\\Desktop",
        0x0005 => "C:\\users\\steamuser\\Documents",
        0x002E => "C:\\users\\Public\\Documents",
        0x001A => "C:\\users\\steamuser\\AppData\\Roaming",
        0x001C => "C:\\users\\steamuser\\AppData\\Local",
        0x0024 => "C:\\windows",
        0x0025 => "C:\\windows\\system32",
        0x0026 => "C:\\Program Files",
        0x002A => "C:\\Program Files (x86)",
        else => "C:\\users\\steamuser",
    };
}

fn ensureWinFolderExists(win_path: []const u8) void {
    const alloc = std.heap.c_allocator;
    if (std.mem.eql(u8, win_path, "C:\\users\\steamuser\\AppData\\Roaming")) {
        // Keep legacy Windows "Application Data" junction and modern "AppData\Roaming" unified
        // so Steam AutoCloud synced saves in either location resolve to the same directory.
        const roaming_p = path_mod.win32ToPosixAlloc(alloc, win_path, null) catch null;
        defer if (roaming_p) |p| alloc.free(p);
        const legacy_p = path_mod.win32ToPosixAlloc(alloc, "C:\\users\\steamuser\\Application Data", null) catch null;
        defer if (legacy_p) |p| alloc.free(p);

        if (roaming_p != null and legacy_p != null) {
            const r_z = alloc.dupeSentinel(u8, roaming_p.?, 0) catch null;
            defer if (r_z) |z| alloc.free(z);
            const l_z = alloc.dupeSentinel(u8, legacy_p.?, 0) catch null;
            defer if (l_z) |z| alloc.free(z);

            if (r_z != null and l_z != null) {
                const r_exists = access(r_z.?.ptr, 0) == 0;
                const l_exists = access(l_z.?.ptr, 0) == 0;
                if (l_exists and !r_exists) {
                    if (path_mod.win32ToPosixAlloc(alloc, "C:\\users\\steamuser\\AppData", null)) |appdata_p| {
                        defer alloc.free(appdata_p);
                        path_mod.ensurePosixDirTree(appdata_p);
                        _ = symlink("../Application Data", r_z.?.ptr);
                        return;
                    } else |_| {}
                } else if (!l_exists) {
                    path_mod.ensurePosixDirTree(roaming_p.?);
                    _ = symlink("./AppData/Roaming", l_z.?.ptr);
                    return;
                }
            }
        }
    }
    if (path_mod.win32ToPosixAlloc(alloc, win_path, null)) |posix| {
        defer alloc.free(posix);
        path_mod.ensurePosixDirTree(posix);
    } else |_| {}
}

pub fn thunkSHGetFolderPathA(_: usize, csidl: i32, _: usize, _: u32, out_path: ?[*]u8) callconv(win64_cc) i32 {
    const dst = out_path orelse return @bitCast(@as(u32, 0x80070057));
    const p = folderPathForCsidl(csidl);
    ensureWinFolderExists(p);
    @memcpy(dst[0..p.len], p);
    dst[p.len] = 0;
    return 0; // S_OK
}

pub fn thunkSHGetFolderPathW(_: usize, csidl: i32, _: usize, _: u32, out_path: ?[*]u16) callconv(win64_cc) i32 {
    const dst = out_path orelse return @bitCast(@as(u32, 0x80070057));
    const p = folderPathForCsidl(csidl);
    ensureWinFolderExists(p);
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: SHGetFolderPathW(0x{x}) -> \"{s}\"\n", .{ @as(u32, @bitCast(csidl)), p });
    }
    for (p, 0..) |c, i| dst[i] = c;
    dst[p.len] = 0;
    return 0; // S_OK
}

// ---- PSAPI ----
pub fn thunkGetProcessMemoryInfo(_: usize, counters: ?*ProcessMemoryCounters, cb: u32) callconv(win64_cc) i32 {
    const c = counters orelse return 0;
    if (cb < @sizeOf(ProcessMemoryCounters)) return 0;
    c.* = std.mem.zeroes(ProcessMemoryCounters);
    c.cb = @sizeOf(ProcessMemoryCounters);
    c.WorkingSetSize = 16 * 1024 * 1024;
    c.PeakWorkingSetSize = 16 * 1024 * 1024;
    return 1;
}

pub fn thunkGetModuleFileNameExW(_: usize, h_mod: usize, out_buf: ?[*]u16, size: u32) callconv(win64_cc) u32 {
    return @import("crt_win32_thunks.zig").thunkGetModuleFileNameW(h_mod, out_buf, size);
}

const dll_domain = @import("dll_domain.zig");

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    switch (domain) {
        .ole_com_shell => {
            const map = .{
                .{ "CoInitialize", @intFromPtr(&thunkCoInitialize) },
                .{ "CoInitializeEx", @intFromPtr(&thunkCoInitializeEx) },
                .{ "CoUninitialize", @intFromPtr(&thunkCoUninitialize) },
                .{ "CoTaskMemAlloc", @intFromPtr(&thunkCoTaskMemAlloc) },
                .{ "CoTaskMemFree", @intFromPtr(&thunkCoTaskMemFree) },
                .{ "CoCreateGuid", @intFromPtr(&thunkCoCreateGuid) },
                .{ "SHGetFolderPathA", @intFromPtr(&thunkSHGetFolderPathA) },
                .{ "SHGetFolderPathW", @intFromPtr(&thunkSHGetFolderPathW) },
            };
            inline for (map) |entry| {
                if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
            }
            return null;
        },
        .kernel_advapi_sys => {
            const map = .{
                .{ "GetProcessMemoryInfo", @intFromPtr(&thunkGetProcessMemoryInfo) },
                .{ "GetModuleFileNameExW", @intFromPtr(&thunkGetModuleFileNameExW) },
                .{ "SHGetFolderPathA", @intFromPtr(&thunkSHGetFolderPathA) },
                .{ "SHGetFolderPathW", @intFromPtr(&thunkSHGetFolderPathW) },
            };
            inline for (map) |entry| {
                if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
            }
            return null;
        },
        else => return null,
    }
}

pub fn resolveDesktopThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "CoInitialize", @intFromPtr(&thunkCoInitialize) },
        .{ "CoInitializeEx", @intFromPtr(&thunkCoInitializeEx) },
        .{ "CoUninitialize", @intFromPtr(&thunkCoUninitialize) },
        .{ "CoTaskMemAlloc", @intFromPtr(&thunkCoTaskMemAlloc) },
        .{ "CoTaskMemFree", @intFromPtr(&thunkCoTaskMemFree) },
        .{ "CoCreateGuid", @intFromPtr(&thunkCoCreateGuid) },
        .{ "SHGetFolderPathA", @intFromPtr(&thunkSHGetFolderPathA) },
        .{ "SHGetFolderPathW", @intFromPtr(&thunkSHGetFolderPathW) },
        .{ "GetProcessMemoryInfo", @intFromPtr(&thunkGetProcessMemoryInfo) },
        .{ "GetModuleFileNameExW", @intFromPtr(&thunkGetModuleFileNameExW) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

test "desktop_thunks BCryptGenRandom, CoCreateGuid, SHGetFolderPathA, PSAPI" {
    var rnd: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 0), thunkBCryptGenRandom(null, &rnd, 16, 0));

    var guid: Guid = undefined;
    try std.testing.expectEqual(@as(i32, 0), thunkCoCreateGuid(&guid));
    try std.testing.expectEqual(@as(u16, 0x4000), guid.data3 & 0xF000);

    var path_buf: [260]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 0), thunkSHGetFolderPathA(0, 0x25, 0, 0, &path_buf));
    try std.testing.expectEqualStrings("C:\\windows\\system32", std.mem.sliceTo(&path_buf, 0));

    var pmc: ProcessMemoryCounters = undefined;
    try std.testing.expectEqual(@as(i32, 1), thunkGetProcessMemoryInfo(0, &pmc, @sizeOf(ProcessMemoryCounters)));
}
