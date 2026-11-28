// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Shared Win32 PE64 runtime helper module for Vodka native Windows programs.
// Uses only live-resolved kernel32 thunks (+ dynamic LoadLibraryA for optional DLLs)
// so every native PE64 utility compiles cleanly and runs directly under vodka-pe / vodka64.

const std = @import("std");

pub const STD_INPUT_HANDLE: u32 = 0xFFFFFFF6;
pub const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
pub const STD_ERROR_HANDLE: u32 = 0xFFFFFFF4;

pub const INVALID_HANDLE_VALUE: usize = @bitCast(@as(isize, -1));
pub const INVALID_FILE_ATTRIBUTES: u32 = 0xFFFFFFFF;
pub const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;

pub const GENERIC_READ: u32 = 0x80000000;
pub const GENERIC_WRITE: u32 = 0x40000000;
pub const FILE_SHARE_READ: u32 = 0x00000001;
pub const FILE_SHARE_WRITE: u32 = 0x00000002;
pub const CREATE_ALWAYS: u32 = 2;
pub const OPEN_EXISTING: u32 = 3;
pub const OPEN_ALWAYS: u32 = 4;
pub const FILE_ATTRIBUTE_NORMAL: u32 = 0x80;

pub const HKEY_CLASSES_ROOT: usize = 0x80000000;
pub const HKEY_CURRENT_USER: usize = 0x80000001;
pub const HKEY_LOCAL_MACHINE: usize = 0x80000002;
pub const HKEY_USERS: usize = 0x80000003;
pub const KEY_READ: u32 = 0x20019;
pub const KEY_WRITE: u32 = 0x20006;
pub const KEY_ALL_ACCESS: u32 = 0xF003F;
pub const REG_SZ: u32 = 1;
pub const REG_EXPAND_SZ: u32 = 2;
pub const REG_BINARY: u32 = 3;
pub const REG_DWORD: u32 = 4;

pub const Win32FindDataA = extern struct {
    dwFileAttributes: u32,
    ftCreationTimeLow: u32,
    ftCreationTimeHigh: u32,
    ftLastAccessTimeLow: u32,
    ftLastAccessTimeHigh: u32,
    ftLastWriteTimeLow: u32,
    ftLastWriteTimeHigh: u32,
    nFileSizeHigh: u32,
    nFileSizeLow: u32,
    dwReserved0: u32,
    dwReserved1: u32,
    cFileName: [260]u8,
    cAlternateFileName: [14]u8,
};

pub const StartupInfoA = extern struct {
    cb: u32 = @sizeOf(StartupInfoA),
    lpReserved: ?[*:0]u8 = null,
    lpDesktop: ?[*:0]u8 = null,
    lpTitle: ?[*:0]u8 = null,
    dwX: u32 = 0,
    dwY: u32 = 0,
    dwXSize: u32 = 0,
    dwYSize: u32 = 0,
    dwXCountChars: u32 = 0,
    dwYCountChars: u32 = 0,
    dwFillAttribute: u32 = 0,
    dwFlags: u32 = 0,
    wShowWindow: u16 = 0,
    cbReserved2: u16 = 0,
    lpReserved2: ?*u8 = null,
    hStdInput: usize = 0,
    hStdOutput: usize = 0,
    hStdError: usize = 0,
};

pub const ProcessInformation = extern struct {
    hProcess: usize = 0,
    hThread: usize = 0,
    dwProcessId: u32 = 0,
    dwThreadId: u32 = 0,
};

pub extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
pub extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
pub extern "kernel32" fn ReadFile(h: usize, buf: [*]u8, len: u32, read_out: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
pub extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
pub extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;
pub extern "kernel32" fn CreateFileA(path: [*:0]const u8, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: usize) callconv(.winapi) usize;
pub extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
pub extern "kernel32" fn GetFileAttributesA(path: [*:0]const u8) callconv(.winapi) u32;
pub extern "kernel32" fn CreateDirectoryA(path: [*:0]const u8, sa: ?*anyopaque) callconv(.winapi) i32;
pub extern "kernel32" fn DeleteFileA(path: [*:0]const u8) callconv(.winapi) i32;
pub extern "kernel32" fn FindFirstFileA(pattern: [*:0]const u8, data: *Win32FindDataA) callconv(.winapi) usize;
pub extern "kernel32" fn FindNextFileA(h: usize, data: *Win32FindDataA) callconv(.winapi) i32;
pub extern "kernel32" fn FindClose(h: usize) callconv(.winapi) i32;
pub extern "kernel32" fn GetEnvironmentVariableA(name: [*:0]const u8, buf: [*]u8, size: u32) callconv(.winapi) u32;
pub extern "kernel32" fn SetEnvironmentVariableA(name: [*:0]const u8, val: ?[*:0]const u8) callconv(.winapi) i32;
pub extern "kernel32" fn GetCurrentDirectoryA(len: u32, buf: [*]u8) callconv(.winapi) u32;
pub extern "kernel32" fn SetCurrentDirectoryA(path: [*:0]const u8) callconv(.winapi) i32;
pub extern "kernel32" fn GetComputerNameA(buf: [*]u8, size: *u32) callconv(.winapi) i32;
pub extern "kernel32" fn GetCurrentProcessId() callconv(.winapi) u32;
pub extern "kernel32" fn GetVersion() callconv(.winapi) u32;
pub extern "kernel32" fn Sleep(ms: u32) callconv(.winapi) void;
pub extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
pub extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
pub extern "kernel32" fn CreateProcessA(
    app: ?[*:0]const u8,
    cmd: ?[*:0]u8,
    pa: ?*anyopaque,
    ta: ?*anyopaque,
    inherit: i32,
    flags: u32,
    env: ?*anyopaque,
    cwd: ?[*:0]const u8,
    si: *StartupInfoA,
    pi: *ProcessInformation,
) callconv(.winapi) i32;
pub extern "kernel32" fn WaitForSingleObject(h: usize, ms: u32) callconv(.winapi) u32;
pub extern "kernel32" fn GetExitCodeProcess(h: usize, code: *u32) callconv(.winapi) i32;

pub fn writeHandle(h: usize, data: []const u8) void {
    var written: u32 = 0;
    if (data.len > 0) _ = WriteFile(h, data.ptr, @intCast(data.len), &written, null);
}

pub fn print(s: []const u8) void {
    writeHandle(GetStdHandle(STD_OUTPUT_HANDLE), s);
}

pub fn println(s: []const u8) void {
    const h = GetStdHandle(STD_OUTPUT_HANDLE);
    writeHandle(h, s);
    writeHandle(h, "\r\n");
}

pub fn eprint(s: []const u8) void {
    writeHandle(GetStdHandle(STD_ERROR_HANDLE), s);
}

pub fn eprintln(s: []const u8) void {
    const h = GetStdHandle(STD_ERROR_HANDLE);
    writeHandle(h, s);
    writeHandle(h, "\r\n");
}

pub fn printU64(val: u64) void {
    var buf: [32]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "{d}", .{val}) catch return;
    print(s);
}

pub fn printHex(val: u64) void {
    var buf: [32]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "0x{x}", .{val}) catch return;
    print(s);
}

pub fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

pub fn startsWithIgnoreCase(hay: []const u8, prefix: []const u8) bool {
    if (hay.len < prefix.len) return false;
    return eqlIgnoreCase(hay[0..prefix.len], prefix);
}

pub fn containsIgnoreCase(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (hay.len < needle.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (eqlIgnoreCase(hay[i .. i + needle.len], needle)) return true;
    }
    return false;
}

pub fn parseU64(s: []const u8) ?u64 {
    if (s.len == 0) return null;
    if (s.len > 2 and s[0] == '0' and (s[1] == 'x' or s[1] == 'X')) {
        return std.fmt.parseInt(u64, s[2..], 16) catch null;
    }
    return std.fmt.parseInt(u64, s, 10) catch null;
}

pub const ArgIter = struct {
    src: []const u8,
    pos: usize = 0,

    pub fn initFromCmdLine() ArgIter {
        var it = ArgIter{ .src = std.mem.span(GetCommandLineA()) };
        _ = it.next(); // skip argv[0]
        return it;
    }

    pub fn next(self: *ArgIter) ?[]const u8 {
        while (self.pos < self.src.len and (self.src[self.pos] == ' ' or self.src[self.pos] == '\t')) {
            self.pos += 1;
        }
        if (self.pos >= self.src.len) return null;
        if (self.src[self.pos] == '"') {
            self.pos += 1;
            const start = self.pos;
            while (self.pos < self.src.len and self.src[self.pos] != '"') : (self.pos += 1) {}
            const end = self.pos;
            if (self.pos < self.src.len) self.pos += 1;
            return self.src[start..end];
        }
        const start = self.pos;
        while (self.pos < self.src.len and self.src[self.pos] != ' ' and self.src[self.pos] != '\t') : (self.pos += 1) {}
        return self.src[start..self.pos];
    }

    pub fn rest(self: *ArgIter) []const u8 {
        while (self.pos < self.src.len and (self.src[self.pos] == ' ' or self.src[self.pos] == '\t')) {
            self.pos += 1;
        }
        return self.src[self.pos..];
    }
};

pub fn copyZ(dst: []u8, src: []const u8) [*:0]const u8 {
    const n = @min(src.len, dst.len - 1);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return @ptrCast(dst.ptr);
}

pub fn readFileInto(path: []const u8, out_buf: []u8) ?[]u8 {
    var pbuf: [512]u8 = @splat(0);
    const pz = copyZ(&pbuf, path);
    const h = CreateFileA(pz, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, null, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
    if (h == INVALID_HANDLE_VALUE) return null;
    defer _ = CloseHandle(h);
    var total: usize = 0;
    while (total < out_buf.len) {
        var got: u32 = 0;
        if (ReadFile(h, out_buf[total..].ptr, @intCast(out_buf.len - total), &got, null) == 0 or got == 0) break;
        total += got;
    }
    return out_buf[0..total];
}

pub fn writeFileFrom(path: []const u8, data: []const u8) bool {
    var pbuf: [512]u8 = @splat(0);
    const pz = copyZ(&pbuf, path);
    const h = CreateFileA(pz, GENERIC_WRITE, FILE_SHARE_READ, null, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
    if (h == INVALID_HANDLE_VALUE) return false;
    defer _ = CloseHandle(h);
    var written: u32 = 0;
    return WriteFile(h, data.ptr, @intCast(data.len), &written, null) != 0 and written == data.len;
}

pub fn fileExists(path: []const u8) bool {
    var pbuf: [512]u8 = @splat(0);
    const pz = copyZ(&pbuf, path);
    return GetFileAttributesA(pz) != INVALID_FILE_ATTRIBUTES;
}

pub fn runChildProcess(cmdline: []const u8) u32 {
    var buf: [1024]u8 = @splat(0);
    const n = @min(cmdline.len, buf.len - 1);
    @memcpy(buf[0..n], cmdline[0..n]);
    buf[n] = 0;
    var si: StartupInfoA = .{};
    var pi: ProcessInformation = .{};
    if (CreateProcessA(null, @ptrCast(&buf), null, null, 1, 0, null, null, &si, &pi) == 0) {
        return 1;
    }
    _ = WaitForSingleObject(pi.hProcess, 0xFFFFFFFF);
    var exit_code: u32 = 0;
    _ = GetExitCodeProcess(pi.hProcess, &exit_code);
    _ = CloseHandle(pi.hProcess);
    _ = CloseHandle(pi.hThread);
    return exit_code;
}

const RegCreateKeyExAFn = *const fn (usize, [*:0]const u8, u32, ?[*:0]const u8, u32, u32, ?*anyopaque, *usize, ?*u32) callconv(.winapi) i32;
const RegOpenKeyExAFn = *const fn (usize, [*:0]const u8, u32, u32, *usize) callconv(.winapi) i32;
const RegSetValueExAFn = *const fn (usize, ?[*:0]const u8, u32, u32, [*]const u8, u32) callconv(.winapi) i32;
const RegQueryValueExAFn = *const fn (usize, ?[*:0]const u8, ?*u32, ?*u32, ?[*]u8, ?*u32) callconv(.winapi) i32;
const RegDeleteValueAFn = *const fn (usize, [*:0]const u8) callconv(.winapi) i32;
const RegCloseKeyFn = *const fn (usize) callconv(.winapi) i32;

pub fn regSetString(root: usize, subkey: []const u8, name: []const u8, value: []const u8) bool {
    const adv = LoadLibraryA("advapi32.dll");
    if (adv == 0) return false;
    const pCreate = GetProcAddress(adv, "RegCreateKeyExA") orelse return false;
    const pSet = GetProcAddress(adv, "RegSetValueExA") orelse return false;
    const pClose = GetProcAddress(adv, "RegCloseKey") orelse return false;
    const regCreate: RegCreateKeyExAFn = @ptrCast(@alignCast(pCreate));
    const regSet: RegSetValueExAFn = @ptrCast(@alignCast(pSet));
    const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose));

    var sk_buf: [512]u8 = @splat(0);
    var nm_buf: [256]u8 = @splat(0);
    var vl_buf: [1024]u8 = @splat(0);
    var hkey: usize = 0;
    if (regCreate(root, copyZ(&sk_buf, subkey), 0, null, 0, KEY_ALL_ACCESS, null, &hkey, null) != 0) return false;
    defer _ = regClose(hkey);
    _ = copyZ(&vl_buf, value);
    const vlen: u32 = @intCast(@min(value.len + 1, vl_buf.len));
    return regSet(hkey, copyZ(&nm_buf, name), 0, REG_SZ, &vl_buf, vlen) == 0;
}

pub fn regQueryString(root: usize, subkey: []const u8, name: []const u8, out_buf: []u8) ?[]const u8 {
    const adv = LoadLibraryA("advapi32.dll");
    if (adv == 0) return null;
    const pOpen = GetProcAddress(adv, "RegOpenKeyExA") orelse return null;
    const pQuery = GetProcAddress(adv, "RegQueryValueExA") orelse return null;
    const pClose = GetProcAddress(adv, "RegCloseKey") orelse return null;
    const regOpen: RegOpenKeyExAFn = @ptrCast(@alignCast(pOpen));
    const regQuery: RegQueryValueExAFn = @ptrCast(@alignCast(pQuery));
    const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose));

    var sk_buf: [512]u8 = @splat(0);
    var nm_buf: [256]u8 = @splat(0);
    var hkey: usize = 0;
    if (regOpen(root, copyZ(&sk_buf, subkey), 0, KEY_READ, &hkey) != 0) return null;
    defer _ = regClose(hkey);
    var sz: u32 = @intCast(out_buf.len);
    var rtype: u32 = 0;
    if (regQuery(hkey, copyZ(&nm_buf, name), null, &rtype, out_buf.ptr, &sz) != 0) return null;
    var n: usize = @min(@as(usize, sz), out_buf.len);
    while (n > 0 and out_buf[n - 1] == 0) n -= 1;
    return out_buf[0..n];
}

pub fn regDeleteValue(root: usize, subkey: []const u8, name: []const u8) bool {
    const adv = LoadLibraryA("advapi32.dll");
    if (adv == 0) return false;
    const pOpen = GetProcAddress(adv, "RegOpenKeyExA") orelse return false;
    const pDel = GetProcAddress(adv, "RegDeleteValueA") orelse return false;
    const pClose = GetProcAddress(adv, "RegCloseKey") orelse return false;
    const regOpen: RegOpenKeyExAFn = @ptrCast(@alignCast(pOpen));
    const regDel: RegDeleteValueAFn = @ptrCast(@alignCast(pDel));
    const regClose: RegCloseKeyFn = @ptrCast(@alignCast(pClose));

    var sk_buf: [512]u8 = @splat(0);
    var nm_buf: [256]u8 = @splat(0);
    var hkey: usize = 0;
    if (regOpen(root, copyZ(&sk_buf, subkey), 0, KEY_WRITE, &hkey) != 0) return false;
    defer _ = regClose(hkey);
    return regDel(hkey, copyZ(&nm_buf, name)) == 0;
}

const CreateWindowExWFn = *const fn (u32, ?[*:0]const u16, ?[*:0]const u16, u32, i32, i32, i32, i32, usize, usize, usize, ?*anyopaque) callconv(.winapi) usize;
const ShowWindowFn = *const fn (usize, i32) callconv(.winapi) i32;
const DestroyWindowFn = *const fn (usize) callconv(.winapi) i32;

/// Creates and briefly presents a native Win32/Wayland window when running in interactive GUI mode.
pub fn presentGuiWindow(title_ascii: []const u8, width: i32, height: i32) bool {
    const u32_mod = LoadLibraryA("user32.dll");
    if (u32_mod == 0) return false;
    const pCreate = GetProcAddress(u32_mod, "CreateWindowExW") orelse return false;
    const pShow = GetProcAddress(u32_mod, "ShowWindow") orelse return false;
    const pDestroy = GetProcAddress(u32_mod, "DestroyWindow") orelse return false;
    const createWin: CreateWindowExWFn = @ptrCast(@alignCast(pCreate));
    const showWin: ShowWindowFn = @ptrCast(@alignCast(pShow));
    const destroyWin: DestroyWindowFn = @ptrCast(@alignCast(pDestroy));

    var title_w: [128]u16 = @splat(0);
    const n = @min(title_ascii.len, title_w.len - 1);
    for (0..n) |i| title_w[i] = title_ascii[i];
    const hwnd = createWin(0, null, @ptrCast(&title_w), 0x10CF0000, 100, 100, width, height, 0, 0, 0, null);
    if (hwnd == 0) return false;
    _ = showWin(hwnd, 1);
    _ = destroyWin(hwnd);
    return true;
}
