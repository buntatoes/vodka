// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Universal Win32, GDI32, Shell32, Shlwapi, SetupAPI, UCRT, WinINet, and Winsock
// runtime thunks for libvodka_ntdll.so.

const std = @import("std");
const builtin = @import("builtin");
const os_thunks = @import("os_thunks.zig");
const gui_thunks = @import("gui_thunks.zig");
const ucrt_sys_thunks = @import("ucrt_sys_thunks.zig");
const dll_domain = @import("dll_domain.zig");
const path_mod = @import("path.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

extern "c" fn open(pathname: [*:0]const u8, flags: c_int, mode: c_uint) c_int;
extern "c" fn lseek(fd: c_int, offset: isize, whence: c_int) isize;
extern "c" fn getcwd(buf: [*]u8, size: usize) ?[*:0]u8;
extern "c" fn strtof(nptr: [*:0]const u8, endptr: ?*?[*:0]u8) f32;
extern "c" fn fgetc(stream: ?*anyopaque) c_int;
extern "c" fn ungetc(c: c_int, stream: ?*anyopaque) c_int;
extern "c" fn tmpfile() ?*anyopaque;
extern "c" fn popen(cmd: [*:0]const u8, mode: [*:0]const u8) ?*anyopaque;
extern "c" fn pclose(stream: ?*anyopaque) c_int;

const Rect = gui_thunks.Rect;
const Size = extern struct { cx: i32, cy: i32 };
const FileTime = extern struct { dwLowDateTime: u32, dwHighDateTime: u32 };

const WndClassExW = extern struct {
    cbSize: u32,
    style: u32,
    lpfnWndProc: usize,
    cbClsExtra: i32,
    cbWndExtra: i32,
    hInstance: usize,
    hIcon: usize,
    hCursor: usize,
    hbrBackground: usize,
    lpszMenuName: ?[*:0]const u16,
    lpszClassName: ?[*:0]const u16,
    hIconSm: usize,
};

const TextMetricW = extern struct {
    tmHeight: i32 = 16,
    tmAscent: i32 = 13,
    tmDescent: i32 = 3,
    tmInternalLeading: i32 = 0,
    tmExternalLeading: i32 = 0,
    tmAveCharWidth: i32 = 8,
    tmMaxCharWidth: i32 = 16,
    tmWeight: i32 = 400,
    tmOverhang: i32 = 0,
    tmDigitizedAspectX: i32 = 96,
    tmDigitizedAspectY: i32 = 96,
    tmFirstChar: u16 = 32,
    tmLastChar: u16 = 255,
    tmDefaultChar: u16 = '?',
    tmBreakChar: u16 = ' ',
    tmItalic: u8 = 0,
    tmUnderlined: u8 = 0,
    tmStruckOut: u8 = 0,
    tmPitchAndFamily: u8 = 0,
    tmCharSet: u8 = 0,
};

// ============================================================================
// GDI32 Thunks
// ============================================================================

var g_gamma_ramp: [3][256]u16 = blk: {
    var r: [3][256]u16 = undefined;
    for (0..3) |c| {
        for (0..256) |i| r[c][i] = @intCast(i * 257);
    }
    break :blk r;
};

pub fn thunkCreateDCW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*const anyopaque) callconv(win64_cc) usize {
    return 0x4200;
}

pub fn thunkGetDeviceGammaRamp(_: usize, ramp_opt: ?*anyopaque) callconv(win64_cc) i32 {
    const ramp = ramp_opt orelse return 0;
    const dst: [*]u8 = @ptrCast(ramp);
    @memcpy(dst[0..@sizeOf(@TypeOf(g_gamma_ramp))], std.mem.asBytes(&g_gamma_ramp));
    return 1;
}

pub fn thunkSetDeviceGammaRamp(_: usize, ramp_opt: ?*const anyopaque) callconv(win64_cc) i32 {
    const ramp = ramp_opt orelse return 0;
    const src: [*]const u8 = @ptrCast(ramp);
    @memcpy(std.mem.asBytes(&g_gamma_ramp), src[0..@sizeOf(@TypeOf(g_gamma_ramp))]);
    return 1;
}

pub fn thunkGetICMProfileW(_: usize, len_opt: ?*u32, _: ?[*]u16) callconv(win64_cc) i32 {
    if (len_opt) |l| l.* = 0;
    return 0;
}

pub fn thunkGetTextExtentPoint32A(_: usize, _: ?[*]const u8, count: i32, sz_opt: ?*Size) callconv(win64_cc) i32 {
    const sz = sz_opt orelse return 0;
    sz.* = .{ .cx = @max(count, 0) * 8, .cy = 16 };
    return 1;
}

pub fn thunkGetTextMetricsW(_: usize, tm_opt: ?*TextMetricW) callconv(win64_cc) i32 {
    const tm = tm_opt orelse return 0;
    tm.* = .{};
    return 1;
}

// ============================================================================
// IMM32 Thunks
// ============================================================================

pub fn thunkImmGetCandidateListW(_: usize, _: u32, _: ?*anyopaque, _: u32) callconv(win64_cc) u32 {
    return 0;
}

pub fn thunkImmGetIMEFileNameA(_: usize, buf: ?[*]u8, len: u32) callconv(win64_cc) u32 {
    if (buf) |b| {
        if (len > 0) b[0] = 0;
    }
    return 0;
}

// ============================================================================
// KERNEL32 Thunks
// ============================================================================

pub fn thunkBeep(_: u32, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkCompareStringA(
    _: u32,
    flags: u32,
    s1_opt: ?[*]const u8,
    c1: i32,
    s2_opt: ?[*]const u8,
    c2: i32,
) callconv(win64_cc) i32 {
    const s1 = s1_opt orelse return 0;
    const s2 = s2_opt orelse return 0;
    const l1: usize = if (c1 < 0) std.mem.len(@as([*:0]const u8, @ptrCast(s1))) else @intCast(c1);
    const l2: usize = if (c2 < 0) std.mem.len(@as([*:0]const u8, @ptrCast(s2))) else @intCast(c2);
    const ignore_case = (flags & 1) != 0; // NORM_IGNORECASE
    const min_l = @min(l1, l2);
    for (0..min_l) |i| {
        const a = if (ignore_case) std.ascii.toLower(s1[i]) else s1[i];
        const b = if (ignore_case) std.ascii.toLower(s2[i]) else s2[i];
        if (a < b) return 1; // CSTR_LESS_THAN
        if (a > b) return 3; // CSTR_GREATER_THAN
    }
    if (l1 < l2) return 1;
    if (l1 > l2) return 3;
    return 2; // CSTR_EQUAL
}

pub fn thunkFileTimeToLocalFileTime(src_opt: ?*const FileTime, dst_opt: ?*FileTime) callconv(win64_cc) i32 {
    const src = src_opt orelse return 0;
    const dst = dst_opt orelse return 0;
    dst.* = src.*;
    return 1;
}

pub fn thunkLocalFileTimeToFileTime(src_opt: ?*const FileTime, dst_opt: ?*FileTime) callconv(win64_cc) i32 {
    const src = src_opt orelse return 0;
    const dst = dst_opt orelse return 0;
    dst.* = src.*;
    return 1;
}

pub fn thunkGetDriveTypeA(_: ?[*:0]const u8) callconv(win64_cc) u32 {
    return 3; // DRIVE_FIXED
}

pub fn thunkGetFullPathNameA(
    name_opt: ?[*:0]const u8,
    buf_len: u32,
    buf_opt: ?[*]u8,
    file_part: ?*?[*:0]u8,
) callconv(win64_cc) u32 {
    const name_z = name_opt orelse return 0;
    const name = std.mem.span(name_z);
    var out_tmp: [1024]u8 = undefined;
    var out_len: usize = 0;

    if (name.len >= 2 and name[1] == ':') {
        out_len = @min(name.len, out_tmp.len - 1);
        for (0..out_len) |i| out_tmp[i] = if (name[i] == '/') '\\' else name[i];
    } else if (name.len > 0 and (name[0] == '/' or name[0] == '\\')) {
        const prefix = "Z:";
        @memcpy(out_tmp[0..prefix.len], prefix);
        out_len = prefix.len;
        const take = @min(name.len, out_tmp.len - 1 - out_len);
        for (0..take) |i| out_tmp[out_len + i] = if (name[i] == '/') '\\' else name[i];
        out_len += take;
    } else {
        var cwd_buf: [512]u8 = undefined;
        const cwd = if (getcwd(&cwd_buf, cwd_buf.len)) |p| std.mem.span(p) else "/";
        const prefix = "Z:";
        @memcpy(out_tmp[0..prefix.len], prefix);
        out_len = prefix.len;
        const cwd_take = @min(cwd.len, out_tmp.len - 2 - out_len);
        for (0..cwd_take) |i| out_tmp[out_len + i] = if (cwd[i] == '/') '\\' else cwd[i];
        out_len += cwd_take;
        if (out_len > 0 and out_tmp[out_len - 1] != '\\' and out_len + 1 < out_tmp.len) {
            out_tmp[out_len] = '\\';
            out_len += 1;
        }
        const n_take = @min(name.len, out_tmp.len - 1 - out_len);
        for (0..n_take) |i| out_tmp[out_len + i] = if (name[i] == '/') '\\' else name[i];
        out_len += n_take;
    }
    out_tmp[out_len] = 0;

    if (buf_opt == null or buf_len == 0 or buf_len <= out_len) {
        return @intCast(out_len + 1);
    }
    const dst = buf_opt.?;
    @memcpy(dst[0 .. out_len + 1], out_tmp[0 .. out_len + 1]);
    if (file_part) |fp| {
        if (std.mem.lastIndexOfScalar(u8, dst[0..out_len], '\\')) |sep| {
            fp.* = @ptrCast(dst + sep + 1);
        } else {
            fp.* = @ptrCast(dst);
        }
    }
    return @intCast(out_len);
}

pub fn thunkGetLocaleInfoA(_: u32, lctype: u32, buf_opt: ?[*]u8, cch: i32) callconv(win64_cc) i32 {
    const val: []const u8 = switch (lctype & 0xFFFF) {
        0x0059 => "en", // LOCALE_SISO639LANGNAME
        0x005A => "US", // LOCALE_SISO3166CTRYNAME
        0x000E => ".", // LOCALE_SDECIMAL
        0x000F => ",", // LOCALE_STHOUSAND
        0x1004 => "1252", // LOCALE_IDEFAULTANSICODEPAGE
        else => "en-US",
    };
    const need: i32 = @intCast(val.len + 1);
    if (cch == 0 or buf_opt == null) return need;
    if (cch < need) return 0;
    const dst = buf_opt.?;
    @memcpy(dst[0..val.len], val);
    dst[val.len] = 0;
    return need;
}

pub fn thunkGetNumberOfConsoleInputEvents(_: usize, out_opt: ?*u32) callconv(win64_cc) i32 {
    if (out_opt) |o| o.* = 0;
    return 1;
}

pub fn thunkGetVolumeInformationA(
    _: ?[*:0]const u8,
    vol_name: ?[*]u8,
    vol_name_sz: u32,
    serial: ?*u32,
    max_comp: ?*u32,
    fs_flags: ?*u32,
    fs_name: ?[*]u8,
    fs_name_sz: u32,
) callconv(win64_cc) i32 {
    if (vol_name) |vn| {
        const s = "Vodka";
        if (vol_name_sz > s.len) {
            @memcpy(vn[0..s.len], s);
            vn[s.len] = 0;
        } else if (vol_name_sz > 0) vn[0] = 0;
    }
    if (serial) |p| p.* = 0x564F444B;
    if (max_comp) |p| p.* = 255;
    if (fs_flags) |p| p.* = 0x00000003; // CASE_SENSITIVE_SEARCH | CASE_PRESERVED_NAMES
    if (fs_name) |fnm| {
        const s = "NTFS";
        if (fs_name_sz > s.len) {
            @memcpy(fnm[0..s.len], s);
            fnm[s.len] = 0;
        } else if (fs_name_sz > 0) fnm[0] = 0;
    }
    return 1;
}

pub fn thunkGlobalHandle(p_mem: ?*const anyopaque) callconv(win64_cc) usize {
    return if (p_mem) |p| @intFromPtr(p) else 0;
}

pub fn thunkHeapCompact(_: usize, _: u32) callconv(win64_cc) usize {
    return 0;
}

pub fn thunkHeapValidate(_: usize, _: u32, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkLockFile(_: usize, _: u32, _: u32, _: u32, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkUnlockFile(_: usize, _: u32, _: u32, _: u32, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkLockFileEx(_: usize, _: u32, _: u32, _: u32, _: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkUnlockFileEx(_: usize, _: u32, _: u32, _: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkMulDiv(n_num: i32, n_mul: i32, n_den: i32) callconv(win64_cc) i32 {
    if (n_den == 0) return -1;
    const prod: i64 = @as(i64, n_num) * @as(i64, n_mul);
    const den: i64 = @as(i64, n_den);
    const half: i64 = @divTrunc(if (den < 0) -den else den, 2);
    const same_sign = (prod >= 0 and den > 0) or (prod < 0 and den < 0);
    const rounded: i64 = if (same_sign)
        @divTrunc(prod + (if (prod >= 0) half else -half), den)
    else
        @divTrunc(prod - (if (prod >= 0) half else -half), den);
    if (rounded > std.math.maxInt(i32) or rounded < std.math.minInt(i32)) return -1;
    return @intCast(rounded);
}

pub fn thunkPeekConsoleInputA(_: usize, _: ?*anyopaque, _: u32, out_read: ?*u32) callconv(win64_cc) i32 {
    if (out_read) |r| r.* = 0;
    return 1;
}

pub fn thunkReadConsoleInput(_: usize, _: ?*anyopaque, _: u32, out_read: ?*u32) callconv(win64_cc) i32 {
    if (out_read) |r| r.* = 0;
    return 1;
}

pub fn thunkSetLocalTime(_: ?*const anyopaque) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetProcessAffinityMask(_: usize, _: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetThreadExecutionState(es_flags: u32) callconv(win64_cc) u32 {
    return if (es_flags != 0) es_flags else 0x80000000; // ES_CONTINUOUS
}

pub fn thunkLstrcpyA(dst_opt: ?[*]u8, src_opt: ?[*:0]const u8) callconv(win64_cc) ?[*:0]u8 {
    const dst = dst_opt orelse return null;
    const src = src_opt orelse {
        dst[0] = 0;
        return @ptrCast(dst);
    };
    const s = std.mem.span(src);
    @memcpy(dst[0 .. s.len + 1], src[0 .. s.len + 1]);
    return @ptrCast(dst);
}

pub fn thunkLstrcpynA(dst_opt: ?[*]u8, src_opt: ?[*:0]const u8, max_len: i32) callconv(win64_cc) ?[*:0]u8 {
    const dst = dst_opt orelse return null;
    if (max_len <= 0) return @ptrCast(dst);
    const cap: usize = @intCast(max_len);
    const src = src_opt orelse {
        dst[0] = 0;
        return @ptrCast(dst);
    };
    const s = std.mem.span(src);
    const take = @min(s.len, cap - 1);
    if (take > 0) @memcpy(dst[0..take], s[0..take]);
    dst[take] = 0;
    return @ptrCast(dst);
}

// ============================================================================
// USER32 Thunks
// ============================================================================

pub fn thunkAttachThreadInput(_: u32, _: u32, _: i32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkCopyImage(h_img: usize, _: u32, _: i32, _: i32, _: u32) callconv(win64_cc) usize {
    return if (h_img != 0) h_img else 0x3010;
}

pub fn thunkCreateIconFromResource(_: ?*const anyopaque, _: u32, _: i32, _: u32) callconv(win64_cc) usize {
    return 0x3011;
}

pub fn thunkDialogBoxIndirectParamW(_: usize, _: ?*const anyopaque, _: usize, _: ?*const anyopaque, _: isize) callconv(win64_cc) isize {
    return 1; // IDOK
}

pub fn thunkDrawTextW(_: usize, _: ?[*]const u16, _: i32, rc_opt: ?*Rect, _: u32) callconv(win64_cc) i32 {
    if (rc_opt) |r| {
        if (r.bottom <= r.top) r.bottom = r.top + 16;
        if (r.right <= r.left) r.right = r.left + 64;
    }
    return 16;
}

pub fn thunkGetClassInfoExW(_: usize, _: ?*const anyopaque, wc_opt: ?*WndClassExW) callconv(win64_cc) i32 {
    // Return 0 so SDL2 proceeds to RegisterClassExW cleanly
    _ = wc_opt;
    os_thunks.thunkSetLastError(1411); // ERROR_CLASS_DOES_NOT_EXIST
    return 0;
}

pub fn thunkGetClipboardSequenceNumber() callconv(win64_cc) u32 {
    return 1;
}

pub fn thunkGetMenu(_: usize) callconv(win64_cc) usize {
    return 0;
}

pub fn thunkGetUpdateRect(_: usize, rc_opt: ?*Rect, _: i32) callconv(win64_cc) i32 {
    if (rc_opt) |r| r.* = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
    return 0;
}

pub fn thunkIntersectRect(dst_opt: ?*Rect, r1_opt: ?*const Rect, r2_opt: ?*const Rect) callconv(win64_cc) i32 {
    const dst = dst_opt orelse return 0;
    const r1 = r1_opt orelse {
        dst.* = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        return 0;
    };
    const r2 = r2_opt orelse {
        dst.* = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        return 0;
    };
    const l = @max(r1.left, r2.left);
    const t = @max(r1.top, r2.top);
    const r = @min(r1.right, r2.right);
    const b = @min(r1.bottom, r2.bottom);
    if (l >= r or t >= b) {
        dst.* = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        return 0;
    }
    dst.* = .{ .left = l, .top = t, .right = r, .bottom = b };
    return 1;
}

pub fn thunkWsprintfA(
    dst_opt: ?[*]u8,
    fmt_opt: ?[*:0]const u8,
    a0: u64,
    a1: u64,
    a2: u64,
    a3: u64,
    a4: u64,
    a5: u64,
) callconv(win64_cc) i32 {
    const dst = dst_opt orelse return 0;
    const fmt = fmt_opt orelse {
        dst[0] = 0;
        return 0;
    };
    var args = [_]u64{ a0, a1, a2, a3, a4, a5 };
    return ucrt_sys_thunks.thunkStdioCommonVsprintf(0, dst, 1024, fmt, null, &args);
}

// ============================================================================
// SHELL32, SHLWAPI, SETUPAPI, WINMM, WS2_32 Thunks
// ============================================================================

pub fn thunkDragAcceptFiles(_: usize, _: i32) callconv(win64_cc) void {}
pub fn thunkDragFinish(_: usize) callconv(win64_cc) void {}
pub fn thunkDragQueryFileW(_: usize, _: u32, _: ?[*]u16, _: u32) callconv(win64_cc) u32 {
    return 0;
}
pub fn thunkExtractIconExW(_: ?[*:0]const u16, _: i32, _: ?*usize, _: ?*usize, _: u32) callconv(win64_cc) u32 {
    return 0;
}

pub fn thunkSHGetSpecialFolderPathW(_: usize, path_opt: ?[*]u16, csidl: i32, _: i32) callconv(win64_cc) i32 {
    const dst = path_opt orelse return 0;
    const base_csidl = csidl & 0xFF;
    const ascii: []const u8 = switch (base_csidl) {
        0x001A => "C:\\users\\steamuser\\AppData\\Roaming", // CSIDL_APPDATA
        0x001C => "C:\\users\\steamuser\\AppData\\Local", // CSIDL_LOCAL_APPDATA
        0x0005 => "C:\\users\\steamuser\\Documents", // CSIDL_PERSONAL
        0x0023 => "C:\\ProgramData", // CSIDL_COMMON_APPDATA
        else => "C:\\users\\steamuser\\AppData\\Roaming",
    };
    if (path_mod.win32ToPosixAlloc(std.heap.c_allocator, ascii, null)) |posix| {
        defer std.heap.c_allocator.free(posix);
        path_mod.ensurePosixDirTree(posix);
    } else |_| {}
    for (ascii, 0..) |ch, i| dst[i] = ch;
    dst[ascii.len] = 0;
    return 1;
}

pub fn thunkPathIsRelativeW(p_opt: ?[*:0]const u16) callconv(win64_cc) i32 {
    const p = p_opt orelse return 1;
    if (p[0] == 0) return 1;
    if (p[0] == '\\' or p[0] == '/') return 0;
    if (p[1] == ':') return 0;
    return 1;
}

pub fn thunkPathIsUNCW(p_opt: ?[*:0]const u16) callconv(win64_cc) i32 {
    const p = p_opt orelse return 0;
    return if (p[0] == '\\' and p[1] == '\\') 1 else 0;
}

pub fn thunkCMGetParent(out_parent: ?*u32, _: u32, _: u32) callconv(win64_cc) u32 {
    if (out_parent) |p| p.* = 0;
    return 13; // CR_NO_SUCH_DEVNODE
}
pub fn thunkCMGetDeviceIDA(_: u32, buf: ?[*]u8, len: u32, _: u32) callconv(win64_cc) u32 {
    if (buf) |b| {
        if (len > 0) b[0] = 0;
    }
    return 13;
}
pub fn thunkCMLocateDevNodeA(out_dn: ?*u32, _: ?[*:0]const u8, _: u32) callconv(win64_cc) u32 {
    if (out_dn) |p| p.* = 0;
    return 13;
}
pub fn thunkSetupDiGetDeviceInterfaceDetailA(_: usize, _: ?*const anyopaque, _: ?*anyopaque, _: u32, req_sz: ?*u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (req_sz) |r| r.* = 0;
    return 0;
}
pub fn thunkSetupDiGetDeviceRegistryPropertyA(_: usize, _: ?*const anyopaque, _: u32, _: ?*u32, _: ?[*]u8, _: u32, req_sz: ?*u32) callconv(win64_cc) i32 {
    if (req_sz) |r| r.* = 0;
    return 0;
}

pub fn thunkWaveInStop(_: usize) callconv(win64_cc) u32 {
    return 0;
}
pub fn thunkWaveOutGetErrorTextW(_: u32, buf_opt: ?[*]u16, cch: u32) callconv(win64_cc) u32 {
    if (buf_opt) |b| {
        if (cch > 0) b[0] = 0;
    }
    return 0;
}

pub fn thunkWSARecvFrom(_: usize, _: ?*anyopaque, _: u32, out_bytes: ?*u32, _: ?*u32, _: ?*anyopaque, _: ?*i32, _: ?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) i32 {
    if (out_bytes) |b| b.* = 0;
    return -1;
}
pub fn thunkWSASendTo(_: usize, _: ?*const anyopaque, _: u32, out_bytes: ?*u32, _: u32, _: ?*const anyopaque, _: i32, _: ?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) i32 {
    if (out_bytes) |b| b.* = 0;
    return -1;
}

// ============================================================================
// WININET, Secur32, VCRUNTIME140, MSVCP140 Thunks
// ============================================================================

pub fn thunkInternetOpenA(_: ?[*:0]const u8, _: u32, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32) callconv(win64_cc) usize {
    return 0;
}
pub fn thunkInternetConnectA(_: usize, _: ?[*:0]const u8, _: u16, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: u32, _: usize) callconv(win64_cc) usize {
    return 0;
}
pub fn thunkHttpOpenRequestA(_: usize, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?*const anyopaque, _: u32, _: usize) callconv(win64_cc) usize {
    return 0;
}
pub fn thunkHttpAddRequestHeadersA(_: usize, _: ?[*:0]const u8, _: u32, _: u32) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkHttpSendRequestA(_: usize, _: ?[*:0]const u8, _: u32, _: ?*const anyopaque, _: u32) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkHttpQueryInfoA(_: usize, _: u32, _: ?*anyopaque, _: ?*u32, _: ?*u32) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkInternetReadFile(_: usize, _: ?*anyopaque, _: u32, out_read: ?*u32) callconv(win64_cc) i32 {
    if (out_read) |r| r.* = 0;
    return 0;
}
pub fn thunkInternetSetOptionA(_: usize, _: u32, _: ?*const anyopaque, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkInternetCloseHandle(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSecur32Unsupported(_: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return @bitCast(@as(u32, 0x80090302)); // SEC_E_UNSUPPORTED_FUNCTION
}
pub fn thunkQueryContextAttributesA(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    return @bitCast(@as(u32, 0x80090302));
}

pub fn thunkDestructExceptionObject(_: ?*anyopaque, _: u8) callconv(win64_cc) void {}
pub fn thunkPurecall() callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkStdXinvalidArgument(_: ?[*:0]const u8) callconv(win64_cc) void {}
pub fn thunkStdIstreamExtractInt(self_raw: ?*anyopaque, _: ?*i32) callconv(win64_cc) ?*anyopaque {
    return self_raw;
}
pub fn thunkStdIstreamIgnore(self_raw: ?*anyopaque, _: i64, _: i32) callconv(win64_cc) ?*anyopaque {
    return self_raw;
}
pub fn thunkStdStreambufEof(_: ?*anyopaque) callconv(win64_cc) i32 {
    return -1; // EOF
}

// ============================================================================
// UCRT Thunks
// ============================================================================

pub fn thunkStrtof(nptr: ?[*:0]const u8, endptr: ?*?[*:0]u8) callconv(win64_cc) f32 {
    const p = nptr orelse {
        if (endptr) |ep| ep.* = null;
        return 0.0;
    };
    return strtof(p, endptr);
}

pub fn thunkWgetcwd(buf_opt: ?[*]u16, maxlen: i32) callconv(win64_cc) ?[*:0]u16 {
    var tmp: [1024]u8 = undefined;
    const cwd = if (getcwd(&tmp, tmp.len)) |p| std.mem.span(p) else "/";
    const prefix = "Z:";
    const total = prefix.len + cwd.len;
    const dst = buf_opt orelse return null;
    if (maxlen <= 0 or @as(usize, @intCast(maxlen)) <= total) return null;
    dst[0] = 'Z';
    dst[1] = ':';
    for (cwd, 0..) |ch, i| dst[2 + i] = if (ch == '/') '\\' else ch;
    dst[total] = 0;
    return @ptrCast(dst);
}

pub fn thunkControlfp(new_val: u32, mask: u32) callconv(win64_cc) u32 {
    _ = new_val;
    _ = mask;
    return 0x0009001F; // default x86/x64 FP control word
}

pub fn thunkSystem(_: ?[*:0]const u8) callconv(win64_cc) i32 {
    return -1;
}

pub fn thunkDifftime64(t1: i64, t0: i64) callconv(win64_cc) f64 {
    return @floatFromInt(t1 - t0);
}

fn translateOpenFlags(win_oflag: i32) c_int {
    var posix_f: c_int = win_oflag & 3; // O_RDONLY=0, O_WRONLY=1, O_RDWR=2
    if ((win_oflag & 0x0100) != 0) posix_f |= 0o100; // _O_CREAT -> O_CREAT
    if ((win_oflag & 0x0200) != 0) posix_f |= 0o1000; // _O_TRUNC -> O_TRUNC
    if ((win_oflag & 0x0400) != 0) posix_f |= 0o200; // _O_EXCL -> O_EXCL
    if ((win_oflag & 0x0008) != 0) posix_f |= 0o2000; // _O_APPEND -> O_APPEND
    return posix_f;
}

pub fn thunkCrtOpen(path_opt: ?[*:0]const u8, oflag: i32, pmode: c_uint) callconv(win64_cc) i32 {
    const p = path_opt orelse return -1;
    const p_slice = std.mem.span(p);
    const posix = path_mod.win32ToPosixAlloc(std.heap.c_allocator, p_slice, null) catch return -1;
    defer std.heap.c_allocator.free(posix);
    const z = std.heap.c_allocator.dupeSentinel(u8, posix, 0) catch return -1;
    defer std.heap.c_allocator.free(z);
    return open(z.ptr, translateOpenFlags(oflag), if (pmode != 0) pmode else 0o644);
}

pub fn thunkCrtWopen(path_opt: ?[*:0]const u16, oflag: i32, pmode: c_uint) callconv(win64_cc) i32 {
    const p = path_opt orelse return -1;
    var utf8: [1024]u8 = undefined;
    var n: usize = 0;
    while (p[n] != 0 and n + 1 < utf8.len) : (n += 1) {
        utf8[n] = if (p[n] < 128) @truncate(p[n]) else '?';
    }
    utf8[n] = 0;
    return thunkCrtOpen(@ptrCast(&utf8), oflag, pmode);
}

pub fn thunkCrtLseek(fd: i32, offset: i32, whence: i32) callconv(win64_cc) i32 {
    const res = lseek(fd, @intCast(offset), whence);
    return if (res < 0) -1 else @intCast(@min(res, std.math.maxInt(i32)));
}

pub fn thunkGetc(stream: ?*anyopaque) callconv(win64_cc) i32 {
    if (stream == null) return -1;
    return fgetc(stream);
}

pub fn thunkUngetc(c: i32, stream: ?*anyopaque) callconv(win64_cc) i32 {
    if (stream == null) return -1;
    return ungetc(c, stream);
}

pub fn thunkTmpfile() callconv(win64_cc) ?*anyopaque {
    return tmpfile();
}

var g_tmpnam_counter: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);
var g_tmpnam_buf: [64]u8 = @splat(0);

pub fn thunkTmpnam(buf_opt: ?[*]u8) callconv(win64_cc) ?[*:0]u8 {
    const n = g_tmpnam_counter.fetchAdd(1, .monotonic);
    const dst: [*]u8 = buf_opt orelse &g_tmpnam_buf;
    const s = std.fmt.bufPrint(dst[0..63], "Z:\\tmp\\vodka_{d}.tmp", .{n}) catch return null;
    dst[s.len] = 0;
    return @ptrCast(dst);
}

pub fn thunkPopen(cmd: ?[*:0]const u8, mode: ?[*:0]const u8) callconv(win64_cc) ?*anyopaque {
    return popen(cmd orelse return null, mode orelse "r");
}

pub fn thunkPclose(stream: ?*anyopaque) callconv(win64_cc) i32 {
    if (stream == null) return -1;
    return pclose(stream);
}

pub fn thunkStdioCommonVsnwprintfS(
    opts: u64,
    buf: ?[*]u16,
    buf_count: usize,
    _: usize,
    fmt: ?[*:0]const u16,
    locale: ?*anyopaque,
    arglist: ?[*]const u64,
) callconv(win64_cc) i32 {
    return ucrt_sys_thunks.thunkStdioCommonVswprintf(opts, buf, buf_count, fmt, locale, arglist);
}

pub fn thunkStdioCommonVfscanf(_: u64, _: ?*anyopaque, _: ?[*:0]const u8, _: ?*anyopaque, _: ?[*]const u64) callconv(win64_cc) i32 {
    return -1; // EOF
}

pub fn thunkStdioCommonVfwscanf(_: u64, _: ?*anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: ?[*]const u64) callconv(win64_cc) i32 {
    return -1; // EOF
}

// ============================================================================
// Resolver
// ============================================================================

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    switch (domain) {
        .gdi_dwm => {
            const map = .{
                .{ "CreateDCW", @intFromPtr(&thunkCreateDCW) },
                .{ "GetDeviceGammaRamp", @intFromPtr(&thunkGetDeviceGammaRamp) },
                .{ "SetDeviceGammaRamp", @intFromPtr(&thunkSetDeviceGammaRamp) },
                .{ "GetICMProfileW", @intFromPtr(&thunkGetICMProfileW) },
                .{ "GetTextExtentPoint32A", @intFromPtr(&thunkGetTextExtentPoint32A) },
                .{ "GetTextMetricsW", @intFromPtr(&thunkGetTextMetricsW) },
            };
            inline for (map) |e| if (std.mem.eql(u8, func_name, e[0])) return e[1];
            return null;
        },
        .user_imm_uia => {
            const map = .{
                .{ "ImmGetCandidateListW", @intFromPtr(&thunkImmGetCandidateListW) },
                .{ "ImmGetIMEFileNameA", @intFromPtr(&thunkImmGetIMEFileNameA) },
                .{ "AttachThreadInput", @intFromPtr(&thunkAttachThreadInput) },
                .{ "CopyImage", @intFromPtr(&thunkCopyImage) },
                .{ "CreateIconFromResource", @intFromPtr(&thunkCreateIconFromResource) },
                .{ "DialogBoxIndirectParamW", @intFromPtr(&thunkDialogBoxIndirectParamW) },
                .{ "DrawTextW", @intFromPtr(&thunkDrawTextW) },
                .{ "GetClassInfoExW", @intFromPtr(&thunkGetClassInfoExW) },
                .{ "GetClipboardSequenceNumber", @intFromPtr(&thunkGetClipboardSequenceNumber) },
                .{ "GetMenu", @intFromPtr(&thunkGetMenu) },
                .{ "GetUpdateRect", @intFromPtr(&thunkGetUpdateRect) },
                .{ "IntersectRect", @intFromPtr(&thunkIntersectRect) },
                .{ "wsprintfA", @intFromPtr(&thunkWsprintfA) },
            };
            inline for (map) |e| if (std.mem.eql(u8, func_name, e[0])) return e[1];
            return null;
        },
        .ole_com_shell => {
            const map = .{
                .{ "DragAcceptFiles", @intFromPtr(&thunkDragAcceptFiles) },
                .{ "DragFinish", @intFromPtr(&thunkDragFinish) },
                .{ "DragQueryFileW", @intFromPtr(&thunkDragQueryFileW) },
                .{ "ExtractIconExW", @intFromPtr(&thunkExtractIconExW) },
                .{ "SHGetSpecialFolderPathW", @intFromPtr(&thunkSHGetSpecialFolderPathW) },
                .{ "PathIsRelativeW", @intFromPtr(&thunkPathIsRelativeW) },
                .{ "PathIsUNCW", @intFromPtr(&thunkPathIsUNCW) },
            };
            inline for (map) |e| if (std.mem.eql(u8, func_name, e[0])) return e[1];
            return null;
        },
        .audio_mm => {
            if (std.mem.eql(u8, func_name, "waveInStop")) return @intFromPtr(&thunkWaveInStop);
            if (std.mem.eql(u8, func_name, "waveOutGetErrorTextW")) return @intFromPtr(&thunkWaveOutGetErrorTextW);
            return null;
        },
        .winsock_net => {
            const map = .{
                .{ "WSARecvFrom", @intFromPtr(&thunkWSARecvFrom) },
                .{ "WSASendTo", @intFromPtr(&thunkWSASendTo) },
                .{ "HttpAddRequestHeadersA", @intFromPtr(&thunkHttpAddRequestHeadersA) },
                .{ "HttpOpenRequestA", @intFromPtr(&thunkHttpOpenRequestA) },
                .{ "HttpQueryInfoA", @intFromPtr(&thunkHttpQueryInfoA) },
                .{ "HttpSendRequestA", @intFromPtr(&thunkHttpSendRequestA) },
                .{ "InternetCloseHandle", @intFromPtr(&thunkInternetCloseHandle) },
                .{ "InternetConnectA", @intFromPtr(&thunkInternetConnectA) },
                .{ "InternetOpenA", @intFromPtr(&thunkInternetOpenA) },
                .{ "InternetReadFile", @intFromPtr(&thunkInternetReadFile) },
                .{ "InternetSetOptionA", @intFromPtr(&thunkInternetSetOptionA) },
            };
            inline for (map) |e| if (std.mem.eql(u8, func_name, e[0])) return e[1];
            return null;
        },
        .kernel_advapi_sys => {
            const map = .{
                .{ "Beep", @intFromPtr(&thunkBeep) },
                .{ "CompareStringA", @intFromPtr(&thunkCompareStringA) },
                .{ "FileTimeToLocalFileTime", @intFromPtr(&thunkFileTimeToLocalFileTime) },
                .{ "LocalFileTimeToFileTime", @intFromPtr(&thunkLocalFileTimeToFileTime) },
                .{ "GetDriveTypeA", @intFromPtr(&thunkGetDriveTypeA) },
                .{ "GetFullPathNameA", @intFromPtr(&thunkGetFullPathNameA) },
                .{ "GetLocaleInfoA", @intFromPtr(&thunkGetLocaleInfoA) },
                .{ "GetNumberOfConsoleInputEvents", @intFromPtr(&thunkGetNumberOfConsoleInputEvents) },
                .{ "GetVolumeInformationA", @intFromPtr(&thunkGetVolumeInformationA) },
                .{ "GlobalHandle", @intFromPtr(&thunkGlobalHandle) },
                .{ "HeapCompact", @intFromPtr(&thunkHeapCompact) },
                .{ "HeapValidate", @intFromPtr(&thunkHeapValidate) },
                .{ "LockFile", @intFromPtr(&thunkLockFile) },
                .{ "UnlockFile", @intFromPtr(&thunkUnlockFile) },
                .{ "LockFileEx", @intFromPtr(&thunkLockFileEx) },
                .{ "UnlockFileEx", @intFromPtr(&thunkUnlockFileEx) },
                .{ "MulDiv", @intFromPtr(&thunkMulDiv) },
                .{ "PeekConsoleInputA", @intFromPtr(&thunkPeekConsoleInputA) },
                .{ "ReadConsoleInputA", @intFromPtr(&thunkReadConsoleInput) },
                .{ "ReadConsoleInputW", @intFromPtr(&thunkReadConsoleInput) },
                .{ "SetLocalTime", @intFromPtr(&thunkSetLocalTime) },
                .{ "SetProcessAffinityMask", @intFromPtr(&thunkSetProcessAffinityMask) },
                .{ "SetThreadExecutionState", @intFromPtr(&thunkSetThreadExecutionState) },
                .{ "lstrcpyA", @intFromPtr(&thunkLstrcpyA) },
                .{ "lstrcpynA", @intFromPtr(&thunkLstrcpynA) },
                .{ "CM_Get_Device_IDA", @intFromPtr(&thunkCMGetDeviceIDA) },
                .{ "CM_Get_Parent", @intFromPtr(&thunkCMGetParent) },
                .{ "CM_Locate_DevNodeA", @intFromPtr(&thunkCMLocateDevNodeA) },
                .{ "SetupDiGetDeviceInterfaceDetailA", @intFromPtr(&thunkSetupDiGetDeviceInterfaceDetailA) },
                .{ "SetupDiGetDeviceRegistryPropertyA", @intFromPtr(&thunkSetupDiGetDeviceRegistryPropertyA) },
                .{ "DecryptMessage", @intFromPtr(&thunkSecur32Unsupported) },
                .{ "EncryptMessage", @intFromPtr(&thunkSecur32Unsupported) },
                .{ "QueryContextAttributesA", @intFromPtr(&thunkQueryContextAttributesA) },
                .{ "PathIsRelativeW", @intFromPtr(&thunkPathIsRelativeW) },
                .{ "PathIsUNCW", @intFromPtr(&thunkPathIsUNCW) },
            };
            inline for (map) |e| if (std.mem.eql(u8, func_name, e[0])) return e[1];
            return null;
        },
        .crt => {
            const map = .{
                .{ "__DestructExceptionObject", @intFromPtr(&thunkDestructExceptionObject) },
                .{ "_purecall", @intFromPtr(&thunkPurecall) },
                .{ "??5?$basic_istream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@AEAH@Z", @intFromPtr(&thunkStdIstreamExtractInt) },
                .{ "?_Xinvalid_argument@std@@YAXPEBD@Z", @intFromPtr(&thunkStdXinvalidArgument) },
                .{ "?ignore@?$basic_istream@DU?$char_traits@D@std@@@std@@QEAAAEAV12@_JH@Z", @intFromPtr(&thunkStdIstreamIgnore) },
                .{ "?sbumpc@?$basic_streambuf@DU?$char_traits@D@std@@@std@@QEAAHXZ", @intFromPtr(&thunkStdStreambufEof) },
                .{ "?sgetc@?$basic_streambuf@DU?$char_traits@D@std@@@std@@QEAAHXZ", @intFromPtr(&thunkStdStreambufEof) },
                .{ "?snextc@?$basic_streambuf@DU?$char_traits@D@std@@@std@@QEAAHXZ", @intFromPtr(&thunkStdStreambufEof) },
                .{ "strtof", @intFromPtr(&thunkStrtof) },
                .{ "_wgetcwd", @intFromPtr(&thunkWgetcwd) },
                .{ "_controlfp", @intFromPtr(&thunkControlfp) },
                .{ "system", @intFromPtr(&thunkSystem) },
                .{ "_difftime64", @intFromPtr(&thunkDifftime64) },
                .{ "_open", @intFromPtr(&thunkCrtOpen) },
                .{ "_wopen", @intFromPtr(&thunkCrtWopen) },
                .{ "_lseek", @intFromPtr(&thunkCrtLseek) },
                .{ "getc", @intFromPtr(&thunkGetc) },
                .{ "ungetc", @intFromPtr(&thunkUngetc) },
                .{ "tmpfile", @intFromPtr(&thunkTmpfile) },
                .{ "tmpnam", @intFromPtr(&thunkTmpnam) },
                .{ "_popen", @intFromPtr(&thunkPopen) },
                .{ "_pclose", @intFromPtr(&thunkPclose) },
                .{ "__stdio_common_vfprintf_p", @intFromPtr(&ucrt_sys_thunks.thunkStdioCommonVfprintf) },
                .{ "__stdio_common_vfwprintf_p", @intFromPtr(&ucrt_sys_thunks.thunkStdioCommonVfwprintf) },
                .{ "__stdio_common_vfwprintf_s", @intFromPtr(&ucrt_sys_thunks.thunkStdioCommonVfwprintf) },
                .{ "__stdio_common_vsprintf_p", @intFromPtr(&ucrt_sys_thunks.thunkStdioCommonVsprintf) },
                .{ "__stdio_common_vswprintf_p", @intFromPtr(&ucrt_sys_thunks.thunkStdioCommonVswprintf) },
                .{ "__stdio_common_vsnwprintf_s", @intFromPtr(&thunkStdioCommonVsnwprintfS) },
                .{ "__stdio_common_vfscanf", @intFromPtr(&thunkStdioCommonVfscanf) },
                .{ "__stdio_common_vfwscanf", @intFromPtr(&thunkStdioCommonVfwscanf) },
            };
            inline for (map) |e| if (std.mem.eql(u8, func_name, e[0])) return e[1];
            return null;
        },
        else => return null,
    }
}

pub fn resolveSdlCrtThunk(func_name: []const u8) ?usize {
    const domains = [_]dll_domain.DllDomain{
        .gdi_dwm,
        .user_imm_uia,
        .ole_com_shell,
        .audio_mm,
        .winsock_net,
        .kernel_advapi_sys,
        .crt,
    };
    inline for (domains) |d| {
        if (resolveForDomain(d, func_name)) |addr| return addr;
    }
    return null;
}

test "win32_legacy_crt_thunks MulDiv, IntersectRect, CompareStringA, path helpers, and resolver" {
    try std.testing.expectEqual(@as(i32, 3), thunkMulDiv(5, 3, 5));
    try std.testing.expectEqual(@as(i32, 2), thunkMulDiv(3, 1, 2));
    try std.testing.expectEqual(@as(i32, -1), thunkMulDiv(10, 2, 0));

    try std.testing.expectEqual(@as(i32, 2), thunkCompareStringA(0, 1, "Balatro", -1, "BALATRO", -1));
    try std.testing.expectEqual(@as(i32, 1), thunkCompareStringA(0, 0, "abc", 3, "abd", 3));

    var out_rc: Rect = undefined;
    const r1 = Rect{ .left = 0, .top = 0, .right = 100, .bottom = 100 };
    const r2 = Rect{ .left = 50, .top = 25, .right = 150, .bottom = 75 };
    try std.testing.expectEqual(@as(i32, 1), thunkIntersectRect(&out_rc, &r1, &r2));
    try std.testing.expectEqual(@as(i32, 50), out_rc.left);
    try std.testing.expectEqual(@as(i32, 75), out_rc.bottom);

    const rel = [_:0]u16{ 's', 'a', 'v', 'e' };
    const abs = [_:0]u16{ 'C', ':', '\\', 'a' };
    try std.testing.expectEqual(@as(i32, 1), thunkPathIsRelativeW(&rel));
    try std.testing.expectEqual(@as(i32, 0), thunkPathIsRelativeW(&abs));

    try std.testing.expectApproxEqAbs(@as(f32, 3.5), thunkStrtof("3.5", null), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f64, 42.0), thunkDifftime64(142, 100), 1e-9);

    try std.testing.expect(resolveSdlCrtThunk("MulDiv") != null);
    try std.testing.expect(resolveSdlCrtThunk("SHGetSpecialFolderPathW") != null);
    try std.testing.expect(resolveSdlCrtThunk("__stdio_common_vsprintf_p") != null);
}
