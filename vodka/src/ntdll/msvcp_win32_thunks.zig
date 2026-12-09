// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Universal Win32, UCRT, MSVCP140 (C++14/17/20 STL), OLEAUT32, and WLDAP32
// runtime thunks for libvodka_ntdll.so.

const std = @import("std");
const builtin = @import("builtin");
const dll_domain = @import("dll_domain.zig");
const path_mod = @import("path.zig");
const os_thunks = @import("os_thunks.zig");
const proc_thunks = @import("proc_thunks.zig");
const crt_win32_thunks = @import("crt_win32_thunks.zig");
const gui_thunks = @import("gui_thunks.zig");
const win32_base_thunks = @import("win32_base_thunks.zig");
const cpu_topology = @import("cpu_topology.zig");
const kernel_rpc_thunks = @import("kernel_rpc_thunks.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;
const linux = std.os.linux;

const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);
const ERROR_SUCCESS: u32 = 0;
const ERROR_FILE_NOT_FOUND: u32 = 2;
const ERROR_INVALID_HANDLE: u32 = 6;
const ERROR_NO_MORE_FILES: u32 = 18;
const ERROR_NOT_SUPPORTED: u32 = 50;
const ERROR_FILE_EXISTS: u32 = 80;
const ERROR_INVALID_PARAMETER: u32 = 87;
const ERROR_INSUFFICIENT_BUFFER: u32 = 122;

extern "c" fn fopen(path: [*:0]const u8, mode: [*:0]const u8) ?*anyopaque;
extern "c" fn fgetc(stream: ?*anyopaque) c_int;
extern "c" fn fputc(ch: c_int, stream: ?*anyopaque) c_int;
extern "c" fn ungetc(ch: c_int, stream: ?*anyopaque) c_int;
extern "c" fn fseeko(stream: ?*anyopaque, offset: i64, whence: c_int) c_int;
extern "c" fn ftello(stream: ?*anyopaque) i64;
extern "c" fn setvbuf(stream: ?*anyopaque, buf: ?[*]u8, mode: c_int, size: usize) c_int;
extern "c" fn fileno(stream: ?*anyopaque) c_int;
extern "c" fn strerror(errnum: c_int) ?[*:0]const u8;
extern "c" fn asctime(tm_ptr: ?*const anyopaque) ?[*:0]const u8;
extern "c" fn rename(old_path: [*:0]const u8, new_path: [*:0]const u8) c_int;
extern "c" fn msync(addr: *anyopaque, length: usize, flags: c_int) c_int;

// ============================================================================
// Helpers
// ============================================================================

fn winToPosixW(wpath: [*:0]const u16) ?[:0]u8 {
    const allocator = std.heap.c_allocator;
    const utf8 = path_mod.utf16ZToUtf8Alloc(allocator, wpath) catch return null;
    defer allocator.free(utf8);
    return path_mod.win32ToPosixAlloc(allocator, utf8, null) catch null;
}

fn winToPosixA(apath: [*:0]const u8) ?[:0]u8 {
    return path_mod.win32ToPosixAlloc(std.heap.c_allocator, std.mem.span(apath), null) catch null;
}

fn writeUtf16Ascii(dst: [*]u16, cap: usize, src: []const u8) usize {
    if (cap == 0) return 0;
    const n = @min(src.len, cap - 1);
    for (0..n) |i| dst[i] = src[i];
    dst[n] = 0;
    return n;
}

fn utf16Len(s: [*:0]const u16) usize {
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {}
    return i;
}

fn copyFilePosix(src_path: [*:0]const u8, dst_path: [*:0]const u8, fail_if_exists: bool) bool {
    const src_rc = linux.open(src_path, .{ .ACCMODE = .RDONLY }, 0);
    const src_signed: isize = @bitCast(src_rc);
    if (src_signed < 0) {
        os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
        return false;
    }
    const src_fd: i32 = @intCast(src_signed);
    defer _ = linux.close(src_fd);

    const flags: linux.O = .{
        .ACCMODE = .WRONLY,
        .CREAT = true,
        .TRUNC = !fail_if_exists,
        .EXCL = fail_if_exists,
    };
    const dst_rc = linux.open(dst_path, flags, 0o644);
    const dst_signed: isize = @bitCast(dst_rc);
    if (dst_signed < 0) {
        os_thunks.thunkSetLastError(if (fail_if_exists) ERROR_FILE_EXISTS else ERROR_FILE_NOT_FOUND);
        return false;
    }
    const dst_fd: i32 = @intCast(dst_signed);
    defer _ = linux.close(dst_fd);

    var buf: [16384]u8 = undefined;
    while (true) {
        const r = linux.read(src_fd, &buf, buf.len);
        const rs: isize = @bitCast(r);
        if (rs < 0) return false;
        if (rs == 0) break;
        var off: usize = 0;
        const total: usize = @intCast(rs);
        while (off < total) {
            const w = linux.write(dst_fd, buf[off..total].ptr, total - off);
            const ws: isize = @bitCast(w);
            if (ws <= 0) return false;
            off += @intCast(ws);
        }
    }
    os_thunks.thunkSetLastError(ERROR_SUCCESS);
    return true;
}

// ============================================================================
// USER32.dll — wsprintfW & Window/Display/Input Thunks
// ============================================================================

fn formatU64Buf(buf: *[32]u8, val_in: u64, base: u64, upper: bool) []const u8 {
    const digits = if (upper) "0123456789ABCDEF" else "0123456789abcdef";
    var v = val_in;
    var pos: usize = buf.len;
    if (v == 0) {
        pos -= 1;
        buf[pos] = '0';
        return buf[pos..];
    }
    while (v != 0 and pos > 0) {
        pos -= 1;
        buf[pos] = digits[@intCast(v % base)];
        v /= base;
    }
    return buf[pos..];
}

pub fn thunkWsprintfW(
    out_opt: ?[*]u16,
    fmt_opt: ?[*:0]const u16,
    a0: usize,
    a1: usize,
    a2: usize,
    a3: usize,
    a4: usize,
    a5: usize,
    a6: usize,
    a7: usize,
) callconv(win64_cc) i32 {
    const out = out_opt orelse return 0;
    const fmt = fmt_opt orelse {
        out[0] = 0;
        return 0;
    };
    const args = [_]usize{ a0, a1, a2, a3, a4, a5, a6, a7 };
    const max_out: usize = 1024;
    var oi: usize = 0;
    var fi: usize = 0;
    var ai: usize = 0;

    while (fmt[fi] != 0 and oi < max_out) {
        if (fmt[fi] != '%') {
            out[oi] = fmt[fi];
            oi += 1;
            fi += 1;
            continue;
        }
        fi += 1;
        if (fmt[fi] == 0) break;
        if (fmt[fi] == '%') {
            out[oi] = '%';
            oi += 1;
            fi += 1;
            continue;
        }

        var left_align = false;
        var zero_pad = false;
        while (fmt[fi] == '-' or fmt[fi] == '0' or fmt[fi] == '+' or fmt[fi] == ' ' or fmt[fi] == '#') : (fi += 1) {
            if (fmt[fi] == '-') left_align = true;
            if (fmt[fi] == '0') zero_pad = true;
        }
        var width: usize = 0;
        while (fmt[fi] >= '0' and fmt[fi] <= '9') : (fi += 1) {
            width = width *| 10 + (fmt[fi] - '0');
        }
        var has_prec = false;
        var prec: usize = 0;
        if (fmt[fi] == '.') {
            has_prec = true;
            fi += 1;
            while (fmt[fi] >= '0' and fmt[fi] <= '9') : (fi += 1) {
                prec = prec *| 10 + (fmt[fi] - '0');
            }
        }
        var is_short = false;
        var is_64 = false;
        if (fmt[fi] == 'h') {
            is_short = true;
            fi += 1;
        } else if (fmt[fi] == 'l') {
            fi += 1;
            if (fmt[fi] == 'l') {
                is_64 = true;
                fi += 1;
            }
        } else if (fmt[fi] == 'I' and fmt[fi + 1] == '6' and fmt[fi + 2] == '4') {
            is_64 = true;
            fi += 3;
        } else if (fmt[fi] == 'I' and fmt[fi + 1] == '3' and fmt[fi + 2] == '2') {
            fi += 3;
        } else if (fmt[fi] == 'z') {
            is_64 = true;
            fi += 1;
        }

        const spec = fmt[fi];
        if (spec == 0) break;
        fi += 1;

        const arg: usize = if (ai < args.len) blk: {
            const v = args[ai];
            ai += 1;
            break :blk v;
        } else 0;

        switch (spec) {
            's' => {
                if (is_short) {
                    if (arg != 0) {
                        const s: [*:0]const u8 = @ptrFromInt(arg);
                        var k: usize = 0;
                        while (s[k] != 0 and (!has_prec or k < prec) and oi < max_out) : (k += 1) {
                            out[oi] = s[k];
                            oi += 1;
                        }
                    }
                } else {
                    if (arg != 0) {
                        const ws: [*:0]const u16 = @ptrFromInt(arg);
                        var len: usize = 0;
                        while (ws[len] != 0 and (!has_prec or len < prec)) : (len += 1) {}
                        if (!left_align and width > len) {
                            var p: usize = width - len;
                            while (p > 0 and oi < max_out) : (p -= 1) {
                                out[oi] = ' ';
                                oi += 1;
                            }
                        }
                        var k: usize = 0;
                        while (k < len and oi < max_out) : (k += 1) {
                            out[oi] = ws[k];
                            oi += 1;
                        }
                        if (left_align and width > len) {
                            var p: usize = width - len;
                            while (p > 0 and oi < max_out) : (p -= 1) {
                                out[oi] = ' ';
                                oi += 1;
                            }
                        }
                    }
                }
            },
            'S' => {
                if (arg != 0) {
                    const s: [*:0]const u8 = @ptrFromInt(arg);
                    var k: usize = 0;
                    while (s[k] != 0 and (!has_prec or k < prec) and oi < max_out) : (k += 1) {
                        out[oi] = s[k];
                        oi += 1;
                    }
                }
            },
            'c', 'C' => {
                if (oi < max_out) {
                    out[oi] = @truncate(arg);
                    oi += 1;
                }
            },
            'd', 'i' => {
                const sv: i64 = if (is_64) @bitCast(@as(u64, arg)) else @as(i64, @as(i32, @bitCast(@as(u32, @truncate(arg)))));
                const neg = sv < 0;
                const mag: u64 = if (neg) @intCast(-@as(i128, sv)) else @intCast(sv);
                var tmp: [32]u8 = undefined;
                const digits = formatU64Buf(&tmp, mag, 10, false);
                const total = digits.len + @as(usize, if (neg) 1 else 0);
                const pad_ch: u16 = if (zero_pad and !left_align) '0' else ' ';
                if (neg and pad_ch == '0' and oi < max_out) {
                    out[oi] = '-';
                    oi += 1;
                }
                if (!left_align and width > total) {
                    var p = width - total;
                    while (p > 0 and oi < max_out) : (p -= 1) {
                        out[oi] = pad_ch;
                        oi += 1;
                    }
                }
                if (neg and pad_ch != '0' and oi < max_out) {
                    out[oi] = '-';
                    oi += 1;
                }
                for (digits) |ch| {
                    if (oi >= max_out) break;
                    out[oi] = ch;
                    oi += 1;
                }
                if (left_align and width > total) {
                    var p = width - total;
                    while (p > 0 and oi < max_out) : (p -= 1) {
                        out[oi] = ' ';
                        oi += 1;
                    }
                }
            },
            'u', 'x', 'X', 'p' => {
                const uv: u64 = if (is_64 or spec == 'p') @as(u64, arg) else @as(u32, @truncate(arg));
                const base: u64 = if (spec == 'u') 10 else 16;
                const upper = (spec == 'X' or spec == 'p');
                var tmp: [32]u8 = undefined;
                const digits = formatU64Buf(&tmp, uv, base, upper);
                const eff_w: usize = if (spec == 'p' and width == 0) 16 else width;
                const pad_ch: u16 = if ((zero_pad or spec == 'p') and !left_align) '0' else ' ';
                if (!left_align and eff_w > digits.len) {
                    var p = eff_w - digits.len;
                    while (p > 0 and oi < max_out) : (p -= 1) {
                        out[oi] = pad_ch;
                        oi += 1;
                    }
                }
                for (digits) |ch| {
                    if (oi >= max_out) break;
                    out[oi] = ch;
                    oi += 1;
                }
                if (left_align and eff_w > digits.len) {
                    var p = eff_w - digits.len;
                    while (p > 0 and oi < max_out) : (p -= 1) {
                        out[oi] = ' ';
                        oi += 1;
                    }
                }
            },
            else => {
                if (oi < max_out) {
                    out[oi] = spec;
                    oi += 1;
                }
            },
        }
    }
    out[oi] = 0;
    return @intCast(oi);
}

const DisplayDeviceW = extern struct {
    cb: u32,
    device_name: [32]u16,
    device_string: [128]u16,
    state_flags: u32,
    device_id: [128]u16,
    device_key: [128]u16,
};

pub fn thunkEnumDisplayDevicesW(lp_device: ?[*:0]const u16, dev_num: u32, dd_opt: ?*DisplayDeviceW, _: u32) callconv(win64_cc) i32 {
    const dd = dd_opt orelse return 0;
    const count = gui_thunks.getMonitorCount();
    const cb = dd.cb;
    @memset(std.mem.asBytes(dd), 0);
    dd.cb = cb;
    if (lp_device == null) {
        if (dev_num >= count) return 0;
        const mon = gui_thunks.getMonitorByIndex(dev_num) orelse return 0;
        var name_buf: [32]u8 = @splat(0);
        const name = std.fmt.bufPrint(&name_buf, "\\\\.\\DISPLAY{d}", .{mon.index + 1}) catch "\\\\.\\DISPLAY1";
        _ = writeUtf16Ascii(&dd.device_name, dd.device_name.len, name);
        _ = writeUtf16Ascii(&dd.device_string, dd.device_string.len, if (mon.primary) "Vodka Primary Display Adapter" else "Vodka Secondary Display Adapter");
        dd.state_flags = 0x0000_0001 | (if (mon.primary) @as(u32, 0x0000_0004) else 0); // DISPLAY_DEVICE_ATTACHED_TO_DESKTOP | DISPLAY_DEVICE_PRIMARY_DEVICE
        _ = writeUtf16Ascii(&dd.device_id, dd.device_id.len, "PCI\\VEN_1002&DEV_744C");
    } else {
        if (dev_num != 0) return 0;
        const mon_idx = gui_thunks.parseDisplayDeviceIndexW(lp_device);
        if (mon_idx >= count) return 0;
        var name_buf: [32]u8 = @splat(0);
        const name = std.fmt.bufPrint(&name_buf, "\\\\.\\DISPLAY{d}\\Monitor0", .{mon_idx + 1}) catch "\\\\.\\DISPLAY1\\Monitor0";
        _ = writeUtf16Ascii(&dd.device_name, dd.device_name.len, name);
        _ = writeUtf16Ascii(&dd.device_string, dd.device_string.len, "Generic PnP Monitor");
        dd.state_flags = 0x0000_0001 | 0x0000_0002;
        _ = writeUtf16Ascii(&dd.device_id, dd.device_id.len, "MONITOR\\VODKA001");
    }
    return 1;
}

pub fn thunkGetSystemMenu(_: usize, _: i32) callconv(win64_cc) usize {
    return 0x4D4E_0001;
}
pub fn thunkEnableMenuItem(_: usize, _: u32, _: u32) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkIsZoomed(_: usize) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkSetActiveWindow(hwnd: usize) callconv(win64_cc) usize {
    return hwnd;
}
pub fn thunkGetTopWindow(_: usize) callconv(win64_cc) usize {
    return 0;
}
pub fn thunkSetWindowPlacement(_: usize, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSetWindowRgn(_: usize, _: usize, _: i32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkGetClassLongPtrW(_: usize, _: i32) callconv(win64_cc) usize {
    return 0;
}
pub fn thunkSetClassLongPtrW(_: usize, _: i32, _: isize) callconv(win64_cc) usize {
    return 0;
}
pub fn thunkDrawStateW(_: usize, _: usize, _: ?*const anyopaque, _: usize, _: usize, _: i32, _: i32, _: i32, _: i32, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkGetProcessWindowStation() callconv(win64_cc) usize {
    return 0x5753_0001;
}
pub fn thunkGetUserObjectInformationW(_: usize, index: i32, info_opt: ?*anyopaque, len: u32, needed_opt: ?*u32) callconv(win64_cc) i32 {
    if (index == 1) { // UOI_FLAGS
        if (needed_opt) |n| n.* = 12;
        if (info_opt) |p| {
            if (len >= 12) {
                const words: [*]u32 = @ptrCast(@alignCast(p));
                words[0] = 0; // fInherit
                words[1] = 0; // fReserved
                words[2] = 1; // WSF_VISIBLE
                return 1;
            }
        }
        return 0;
    }
    if (index == 2) { // UOI_NAME
        if (needed_opt) |n| n.* = 16;
        if (info_opt) |p| {
            if (len >= 16) {
                _ = writeUtf16Ascii(@ptrCast(@alignCast(p)), len / 2, "WinSta0");
                return 1;
            }
        }
        return 0;
    }
    if (needed_opt) |n| n.* = 0;
    return 1;
}
pub fn thunkGetWindowDisplayAffinity(_: usize, aff_opt: ?*u32) callconv(win64_cc) i32 {
    if (aff_opt) |a| a.* = 0;
    return 1;
}
pub fn thunkSetWindowDisplayAffinity(_: usize, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkGetTouchInputInfo(_: usize, _: u32, _: ?*anyopaque, _: i32) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkLoadCursorFromFileW(path_w: ?[*:0]const u16) callconv(win64_cc) usize {
    const pw = path_w orelse return 0x3001;
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, pw) catch return 0x3001;
    defer std.heap.c_allocator.free(utf8);
    return gui_thunks.loadCursorFromFilePath(utf8);
}
pub fn thunkRegisterHotKey(_: usize, _: i32, _: u32, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkUnregisterHotKey(_: usize, _: i32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSendInput(count: u32, _: ?*const anyopaque, _: i32) callconv(win64_cc) u32 {
    return count;
}
pub fn thunkGetDlgItemInt(_: usize, _: i32, translated_opt: ?*i32, _: i32) callconv(win64_cc) u32 {
    if (translated_opt) |t| t.* = 0;
    return 0;
}
pub fn thunkGetProcessIdOfThread(_: usize) callconv(win64_cc) u32 {
    return os_thunks.thunkGetCurrentProcessId();
}
pub fn thunkGetSystemWindowsDirectoryW(buf_opt: ?[*]u16, size: u32) callconv(win64_cc) u32 {
    const dir = "C:\\Windows";
    if (buf_opt == null or size < dir.len + 1) return @intCast(dir.len + 1);
    return @intCast(writeUtf16Ascii(buf_opt.?, size, dir));
}
pub fn thunkGetSystemWindowsDirectoryA(buf_opt: ?[*]u8, size: u32) callconv(win64_cc) u32 {
    const dir = "C:\\Windows";
    if (buf_opt == null or size < dir.len + 1) return @intCast(dir.len + 1);
    const dst = buf_opt.?;
    @memcpy(dst[0..dir.len], dir);
    dst[dir.len] = 0;
    return @intCast(dir.len);
}

// ============================================================================
// KERNEL32.dll — File, Sync, Console, Process, Locale Thunks
// ============================================================================

pub fn thunkCopyFileA(src_a: ?[*:0]const u8, dst_a: ?[*:0]const u8, fail_if_exists: i32) callconv(win64_cc) i32 {
    const s = src_a orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const d = dst_a orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const ps = winToPosixA(s) orelse return 0;
    defer std.heap.c_allocator.free(ps);
    const pd = winToPosixA(d) orelse return 0;
    defer std.heap.c_allocator.free(pd);
    return if (copyFilePosix(ps.ptr, pd.ptr, fail_if_exists != 0)) 1 else 0;
}

pub fn thunkMoveFileW(src_w: ?[*:0]const u16, dst_w: ?[*:0]const u16) callconv(win64_cc) i32 {
    const s = src_w orelse return 0;
    const d = dst_w orelse return 0;
    const ps = winToPosixW(s) orelse return 0;
    defer std.heap.c_allocator.free(ps);
    const pd = winToPosixW(d) orelse return 0;
    defer std.heap.c_allocator.free(pd);
    if (rename(ps.ptr, pd.ptr) == 0) {
        os_thunks.thunkSetLastError(ERROR_SUCCESS);
        return 1;
    }
    if (copyFilePosix(ps.ptr, pd.ptr, false)) {
        _ = linux.unlink(ps.ptr);
        return 1;
    }
    return 0;
}

pub fn thunkCreateSemaphoreA(sec: ?*anyopaque, init_cnt: i32, max_cnt: i32, _: ?[*:0]const u8) callconv(win64_cc) usize {
    return crt_win32_thunks.thunkCreateSemaphoreW(sec, init_cnt, max_cnt, null);
}

pub fn thunkCreateWaitableTimerW(sec: ?*anyopaque, manual_reset: i32, name: ?[*:0]const u16) callconv(win64_cc) usize {
    return win32_base_thunks.thunkCreateWaitableTimerW(sec, manual_reset, name);
}

pub fn thunkFlushViewOfFile(base_opt: ?*anyopaque, num_bytes: usize) callconv(win64_cc) i32 {
    if (base_opt) |addr| {
        const len = if (num_bytes == 0) 4096 else num_bytes;
        const aligned = @intFromPtr(addr) & ~@as(usize, 4095);
        const delta = @intFromPtr(addr) - aligned;
        _ = msync(@ptrFromInt(aligned), len + delta, 4); // MS_SYNC
    }
    return 1;
}

pub fn thunkVirtualUnlock(_: ?*anyopaque, _: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkGetLargePageMinimum() callconv(win64_cc) usize {
    return 2 * 1024 * 1024;
}

pub fn thunkHeapSetInformation(_: usize, _: u32, _: ?*const anyopaque, _: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetCriticalSectionSpinCount(_: ?*anyopaque, spin_count: u32) callconv(win64_cc) u32 {
    return spin_count;
}

pub fn thunkGetHandleInformation(handle: usize, flags_opt: ?*u32) callconv(win64_cc) i32 {
    if (handle == 0 or handle == INVALID_HANDLE_VALUE) {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    }
    if (flags_opt) |f| f.* = 0;
    return 1;
}

pub fn thunkGetProcessHandleCount(_: usize, count_opt: ?*u32) callconv(win64_cc) i32 {
    if (count_opt) |c| c.* = 64;
    return 1;
}

const FileTime = extern struct { low: u32, high: u32 };

pub fn thunkGetProcessTimes(_: usize, creation: ?*FileTime, exit_t: ?*FileTime, kernel_t: ?*FileTime, user_t: ?*FileTime) callconv(win64_cc) i32 {
    var ts: linux.timespec = .{ .sec = 0, .nsec = 0 };
    _ = linux.clock_gettime(.REALTIME, &ts);
    const ft: u64 = (@as(u64, @intCast(@max(ts.sec, 0))) + 11644473600) * 10_000_000;
    if (creation) |c| c.* = .{ .low = @truncate(ft), .high = @truncate(ft >> 32) };
    if (exit_t) |e| e.* = .{ .low = 0, .high = 0 };
    if (kernel_t) |k| k.* = .{ .low = 10000, .high = 0 };
    if (user_t) |u| u.* = .{ .low = 50000, .high = 0 };
    return 1;
}

pub fn thunkQueryFullProcessImageNameW(_: usize, _: u32, out_opt: ?[*]u16, size_opt: ?*u32) callconv(win64_cc) i32 {
    const out = out_opt orelse return 0;
    const sz = size_opt orelse return 0;
    if (sz.* == 0) return 0;
    var link_buf: [512]u8 = undefined;
    const rc = linux.readlink("/proc/self/exe", &link_buf, link_buf.len - 1);
    const rs: isize = @bitCast(rc);
    if (rs <= 0) {
        const n = writeUtf16Ascii(out, sz.*, "Z:\\app.exe");
        sz.* = @intCast(n);
        return 1;
    }
    const len: usize = @intCast(rs);
    var win_buf: [520]u8 = undefined;
    win_buf[0] = 'Z';
    win_buf[1] = ':';
    const copy_n = @min(len, win_buf.len - 2);
    for (0..copy_n) |i| {
        win_buf[2 + i] = if (link_buf[i] == '/') '\\' else link_buf[i];
    }
    const total = 2 + copy_n;
    if (sz.* <= total) {
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    const written = writeUtf16Ascii(out, sz.*, win_buf[0..total]);
    sz.* = @intCast(written);
    return 1;
}

pub fn thunkReOpenFile(orig: usize, _: u32, _: u32, _: u32) callconv(win64_cc) usize {
    const fd = os_thunks.unwrapPosixFd(orig) orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return INVALID_HANDLE_VALUE;
    };
    const dup_rc = linux.dup(fd);
    const ds: isize = @bitCast(dup_rc);
    if (ds < 0) return INVALID_HANDLE_VALUE;
    return os_thunks.wrapPosixFd(@intCast(ds));
}

pub fn thunkGetDllDirectoryW(buf_len: u32, buf_opt: ?[*]u16) callconv(win64_cc) u32 {
    if (buf_opt) |b| {
        if (buf_len > 0) b[0] = 0;
    }
    return 0;
}

const ConsoleScreenBufferInfo = extern struct {
    dwSizeX: i16,
    dwSizeY: i16,
    dwCursorX: i16,
    dwCursorY: i16,
    wAttributes: u16,
    srLeft: i16,
    srTop: i16,
    srRight: i16,
    srBottom: i16,
    dwMaxX: i16,
    dwMaxY: i16,
};

pub fn thunkGetConsoleWindow() callconv(win64_cc) usize {
    return 0;
}
pub fn thunkGetConsoleScreenBufferInfo(_: usize, info_opt: ?*ConsoleScreenBufferInfo) callconv(win64_cc) i32 {
    const info = info_opt orelse return 0;
    info.* = .{
        .dwSizeX = 120,
        .dwSizeY = 40,
        .dwCursorX = 0,
        .dwCursorY = 0,
        .wAttributes = 7,
        .srLeft = 0,
        .srTop = 0,
        .srRight = 119,
        .srBottom = 39,
        .dwMaxX = 120,
        .dwMaxY = 40,
    };
    return 1;
}
pub fn thunkSetConsoleScreenBufferSize(_: usize, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSetConsoleTextAttribute(_: usize, _: u16) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSetConsoleTitleA(_: ?[*:0]const u8) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSetConsoleWindowInfo(_: usize, _: i32, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkWriteConsoleA(handle: usize, buf_opt: ?[*]const u8, len: u32, written_opt: ?*u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    const buf = buf_opt orelse return 0;
    const fd: i32 = os_thunks.unwrapPosixFd(handle) orelse 1;
    if (len > 0) _ = linux.write(fd, buf, len);
    if (written_opt) |w| w.* = len;
    return 1;
}
pub fn thunkReadConsoleA(_: usize, _: ?*anyopaque, _: u32, read_opt: ?*u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (read_opt) |r| r.* = 0;
    return 0;
}
pub fn thunkVerifyVersionInfoA(_: ?*const anyopaque, _: u32, _: u64) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkProcess32FirstW(_: usize, _: ?*anyopaque) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NO_MORE_FILES);
    return 0;
}
pub fn thunkProcess32NextW(_: usize, _: ?*anyopaque) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NO_MORE_FILES);
    return 0;
}
pub fn thunkK32EnumProcessModules(_: usize, hmods_opt: ?[*]usize, cb: u32, needed_opt: ?*u32) callconv(win64_cc) i32 {
    if (needed_opt) |n| n.* = @sizeOf(usize);
    if (hmods_opt) |h| {
        if (cb >= @sizeOf(usize)) h[0] = 0x14000_0000;
    }
    return 1;
}
pub fn thunkK32EnumProcessModulesEx(proc: usize, hmods_opt: ?[*]usize, cb: u32, needed_opt: ?*u32, _: u32) callconv(win64_cc) i32 {
    return thunkK32EnumProcessModules(proc, hmods_opt, cb, needed_opt);
}
pub fn thunkK32GetModuleFileNameExA(_: usize, h_mod: usize, out_opt: ?[*]u8, cap: u32) callconv(win64_cc) u32 {
    return @import("win32_deep_thunks.zig").thunkGetModuleFileNameA(h_mod, out_opt, cap);
}
pub fn thunkK32GetModuleFileNameExW(_: usize, h_mod: usize, out_opt: ?[*]u16, cap: u32) callconv(win64_cc) u32 {
    return @import("crt_win32_thunks.zig").thunkGetModuleFileNameW(h_mod, out_opt, cap);
}

pub fn thunkGetUserPreferredUILanguages(_: u32, num_opt: ?*u32, buf_opt: ?[*]u16, cap_opt: ?*u32) callconv(win64_cc) i32 {
    if (num_opt) |n| n.* = 1;
    const needed: u32 = 7; // "en-US\0\0"
    if (cap_opt) |c| {
        if (buf_opt == null or c.* == 0) {
            c.* = needed;
            return 1;
        }
        if (c.* < needed) {
            c.* = needed;
            os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
            return 0;
        }
        const b = buf_opt.?;
        const lang = "en-US";
        for (lang, 0..) |ch, i| b[i] = ch;
        b[5] = 0;
        b[6] = 0;
        c.* = needed;
    }
    return 1;
}

pub fn thunkResolveLocaleName(in_opt: ?[*:0]const u16, out_opt: ?[*]u16, cap: i32) callconv(win64_cc) i32 {
    if (out_opt == null or cap <= 0) return 6;
    const out = out_opt.?;
    if (in_opt) |src| {
        const len = utf16Len(src);
        if (len > 0 and len + 1 <= @as(usize, @intCast(cap))) {
            @memcpy(out[0..len], src[0..len]);
            out[len] = 0;
            return @intCast(len + 1);
        }
    }
    return @intCast(writeUtf16Ascii(out, @intCast(cap), "en-US") + 1);
}

pub fn thunkGetUserGeoID(_: i32) callconv(win64_cc) i32 {
    return 244; // United States
}

pub fn thunkGetGeoInfoW(_: i32, geo_type: u32, out_opt: ?[*]u16, cap: i32, _: u16) callconv(win64_cc) i32 {
    const val: []const u8 = if (geo_type == 4) "US" else if (geo_type == 5) "USA" else "United States";
    if (out_opt == null or cap <= 0) return @intCast(val.len + 1);
    return @intCast(writeUtf16Ascii(out_opt.?, @intCast(cap), val) + 1);
}

pub fn thunkGetNumberOrCurrencyFormatEx(_: ?[*:0]const u16, _: u32, val_opt: ?[*:0]const u16, _: ?*const anyopaque, out_opt: ?[*]u16, cap: i32) callconv(win64_cc) i32 {
    const val = val_opt orelse return 0;
    const len = utf16Len(val);
    if (out_opt == null or cap <= 0) return @intCast(len + 1);
    const n = @min(len, @as(usize, @intCast(cap)) - 1);
    @memcpy(out_opt.?[0..n], val[0..n]);
    out_opt.?[n] = 0;
    return @intCast(n + 1);
}

// ============================================================================
// ADVAPI32 / GDI32 / VCRUNTIME140
// ============================================================================

pub fn thunkCryptGetUserKey(_: usize, _: u32, out_opt: ?*usize) callconv(win64_cc) i32 {
    if (out_opt) |o| o.* = 0;
    os_thunks.thunkSetLastError(ERROR_NOT_SUPPORTED);
    return 0;
}
pub fn thunkCryptSetHashParam(_: usize, _: u32, _: ?*const u8, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkCryptSignHashW(_: usize, _: u32, _: ?[*:0]const u16, _: u32, _: ?[*]u8, len_opt: ?*u32) callconv(win64_cc) i32 {
    if (len_opt) |l| l.* = 0;
    os_thunks.thunkSetLastError(ERROR_NOT_SUPPORTED);
    return 0;
}
pub fn thunkSetTextAlign(_: usize, _: u32) callconv(win64_cc) u32 {
    return 0;
}

var g_purecall_handler: usize = 0;
pub fn thunkSetPurecallHandler(handler: usize) callconv(win64_cc) usize {
    const prev = g_purecall_handler;
    g_purecall_handler = handler;
    return prev;
}

// ============================================================================
// UCRT (api-ms-win-crt-*) Thunks
// ============================================================================

pub fn thunkWcstombsS(ret_opt: ?*usize, dst_opt: ?[*]u8, dst_cap: usize, src_opt: ?[*:0]const u16, max_count: usize) callconv(win64_cc) i32 {
    const src = src_opt orelse return 22;
    const slen = utf16Len(src);
    const to_conv = if (max_count == std.math.maxInt(usize)) slen else @min(slen, max_count);
    if (dst_opt == null) {
        if (ret_opt) |r| r.* = to_conv + 1;
        return 0;
    }
    const dst = dst_opt.?;
    if (dst_cap == 0) return 34;
    const n = @min(to_conv, dst_cap - 1);
    for (0..n) |i| {
        dst[i] = if (src[i] < 128) @truncate(src[i]) else '?';
    }
    dst[n] = 0;
    if (ret_opt) |r| r.* = n + 1;
    return 0;
}

pub fn thunkWcscatS(dst_opt: ?[*]u16, dst_cap: usize, src_opt: ?[*:0]const u16) callconv(win64_cc) i32 {
    const dst = dst_opt orelse return 22;
    const src = src_opt orelse return 22;
    var dlen: usize = 0;
    while (dlen < dst_cap and dst[dlen] != 0) : (dlen += 1) {}
    const slen = utf16Len(src);
    if (dlen + slen + 1 > dst_cap) return 34;
    @memcpy(dst[dlen .. dlen + slen], src[0..slen]);
    dst[dlen + slen] = 0;
    return 0;
}

pub fn thunkWcsncpyS(dst_opt: ?[*]u16, dst_cap: usize, src_opt: ?[*:0]const u16, count: usize) callconv(win64_cc) i32 {
    const dst = dst_opt orelse return 22;
    const src = src_opt orelse {
        if (dst_cap > 0) dst[0] = 0;
        return 22;
    };
    if (dst_cap == 0) return 22;
    const slen = utf16Len(src);
    const n = @min(@min(slen, count), dst_cap - 1);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return 0;
}

const WinStat64i32 = extern struct {
    st_dev: u32,
    st_ino: u16,
    st_mode: u16,
    st_nlink: i16,
    st_uid: i16,
    st_gid: i16,
    _pad0: u16,
    st_rdev: u32,
    st_size: i32,
    st_atime: i64,
    st_mtime: i64,
    st_ctime: i64,
};

pub fn thunkFstat64i32(fd: c_int, st_opt: ?*WinStat64i32) callconv(win64_cc) c_int {
    const st = st_opt orelse return -1;
    if (fd < 0) return -1;
    var lst = std.mem.zeroes(linux.Statx);
    const rc = linux.statx(fd, "", 0x1000, .{ .TYPE = true, .MODE = true, .NLINK = true, .UID = true, .GID = true, .ATIME = true, .MTIME = true, .CTIME = true, .INO = true, .SIZE = true }, &lst);
    if (@as(isize, @bitCast(rc)) < 0) return -1;
    st.* = .{
        .st_dev = 0,
        .st_ino = @truncate(lst.ino),
        .st_mode = lst.mode,
        .st_nlink = @truncate(@as(isize, @intCast(lst.nlink))),
        .st_uid = @truncate(@as(isize, @intCast(lst.uid))),
        .st_gid = @truncate(@as(isize, @intCast(lst.gid))),
        ._pad0 = 0,
        .st_rdev = 0,
        .st_size = @truncate(@as(i64, @intCast(lst.size))),
        .st_atime = lst.atime.sec,
        .st_mtime = lst.mtime.sec,
        .st_ctime = lst.ctime.sec,
    };
    return 0;
}

pub fn thunkLdclass(x: f64) callconv(win64_cc) i16 {
    if (std.math.isNan(x)) return 2; // _FP_NAN
    if (std.math.isInf(x)) return 1; // _FP_INFINITE
    if (x == 0.0) return 0; // _FP_ZERO
    const bits: u64 = @bitCast(x);
    if (((bits >> 52) & 0x7FF) == 0) return -2; // _FP_SUBNORMAL
    return -1; // _FP_NORMAL
}

pub fn thunkStrerrorS(buf_opt: ?[*]u8, cap: usize, errnum: c_int) callconv(win64_cc) i32 {
    const buf = buf_opt orelse return 22;
    if (cap == 0) return 22;
    const msg = if (strerror(errnum)) |p| std.mem.span(p) else "Unknown error";
    const n = @min(msg.len, cap - 1);
    @memcpy(buf[0..n], msg[0..n]);
    buf[n] = 0;
    return 0;
}

pub fn thunkGetTimezone(sec_opt: ?*i32) callconv(win64_cc) i32 {
    if (sec_opt) |s| s.* = 0;
    return 0;
}
pub fn thunkGetDstbias(sec_opt: ?*i32) callconv(win64_cc) i32 {
    if (sec_opt) |s| s.* = 0;
    return 0;
}

var g_crt_fmode: c_int = 0x4000;
pub fn thunkSetFmode(mode: c_int) callconv(win64_cc) i32 {
    g_crt_fmode = mode;
    return 0;
}
pub fn thunkGetStreamBufferPointers(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkFgetpos(stream: ?*anyopaque, pos_opt: ?*i64) callconv(win64_cc) c_int {
    const pos = pos_opt orelse return -1;
    const cur = ftello(stream);
    if (cur < 0) return -1;
    pos.* = cur;
    return 0;
}
pub fn thunkFsetpos(stream: ?*anyopaque, pos_opt: ?*const i64) callconv(win64_cc) c_int {
    const pos = pos_opt orelse return -1;
    return fseeko(stream, pos.*, 0);
}
pub fn thunkSetbuf(stream: ?*anyopaque, buf: ?[*]u8) callconv(win64_cc) void {
    if (stream == null) return;
    _ = setvbuf(stream, buf, if (buf != null) 0 else 2, 512);
}
pub fn thunkWfsopen(filename: ?[*:0]const u16, mode: ?[*:0]const u16, _: c_int) callconv(win64_cc) ?*anyopaque {
    const f = filename orelse return null;
    const m = mode orelse return null;
    const posix = winToPosixW(f) orelse return null;
    defer std.heap.c_allocator.free(posix);
    var mbuf: [16]u8 = @splat(0);
    var mi: usize = 0;
    var j: usize = 0;
    while (m[j] != 0 and mi < 15) : (j += 1) {
        const ch = m[j];
        if (ch == 'r' or ch == 'w' or ch == 'a' or ch == '+' or ch == 'b') {
            mbuf[mi] = @truncate(ch);
            mi += 1;
        }
    }
    if (mi == 0) mbuf[0] = 'r';
    return fopen(posix.ptr, @ptrCast(&mbuf));
}
pub fn thunkRegisterThreadLocalExeAtexitCallback(_: usize) callconv(win64_cc) void {}
pub fn thunkWassert(_: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win64_cc) void {
    linux.exit_group(3);
}
pub fn thunkAssert(expr: ?[*:0]const u8, file: ?[*:0]const u8, line: u32) callconv(win64_cc) void {
    _ = expr;
    _ = file;
    _ = line;
    linux.exit_group(3);
}
pub fn thunkInvokeWatson(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: usize) callconv(win64_cc) void {
    linux.exit_group(3);
}
pub fn thunkTerminate() callconv(win64_cc) void {
    linux.exit_group(3);
}

// ============================================================================
// MSVCP140.dll (MSVC C++14/17/20 STL Locale, Facet, Iostream, Errors)
// ============================================================================

const FacetVtbl = extern struct {
    dtor: *const fn (*anyopaque, u32) callconv(win64_cc) *anyopaque,
    incref: *const fn (*anyopaque) callconv(win64_cc) void,
    decref: *const fn (*anyopaque) callconv(win64_cc) ?*anyopaque,
};
fn facetDtor(this: *anyopaque, _: u32) callconv(win64_cc) *anyopaque {
    return this;
}
fn facetIncref(_: *anyopaque) callconv(win64_cc) void {}
fn facetDecref(_: *anyopaque) callconv(win64_cc) ?*anyopaque {
    return null;
}

const g_facet_vtbl = FacetVtbl{
    .dtor = facetDtor,
    .incref = facetIncref,
    .decref = facetDecref,
};

const StaticFacet = extern struct {
    vtbl: *const FacetVtbl = &g_facet_vtbl,
    refs: usize = 1,
    pad: [64]u8 = @splat(0),
};

var g_facet_codecvt_c: StaticFacet = .{};
var g_facet_codecvt_w: StaticFacet = .{};
var g_facet_ctype_c: StaticFacet = .{};
var g_facet_time_get_c: StaticFacet = .{};
var g_facet_time_put_c: StaticFacet = .{};

var g_global_locimp: [64]usize = @splat(0);
var g_classic_locale: [2]usize = .{ 0, 0 };
var g_std_cerr: [64]usize = @splat(0);
var g_std_cout: [64]usize = @splat(0);
var g_std_raise_handler: usize = 0;

// Additional KERNEL32.dll thunks (UE4 / PhysX / TBB / Steamworks / XAudio2)
pub fn thunkGetProcessHeaps(num_heaps: u32, heaps_opt: ?[*]usize) callconv(win64_cc) u32 {
    if (num_heaps >= 1) {
        if (heaps_opt) |hs| hs[0] = os_thunks.thunkGetProcessHeap();
    }
    return 1;
}

pub fn thunkCancelWaitableTimer(h_timer: usize) callconv(win64_cc) i32 {
    return win32_base_thunks.thunkCancelWaitableTimer(h_timer);
}

pub fn thunkCreateEventExA(lp_attr: ?*anyopaque, _: ?[*:0]const u8, dw_flags: u32, _: u32) callconv(win64_cc) usize {
    const manual_reset: i32 = if ((dw_flags & 0x1) != 0) 1 else 0;
    const initial_state: i32 = if ((dw_flags & 0x2) != 0) 1 else 0;
    return crt_win32_thunks.thunkCreateEventW(lp_attr, manual_reset, initial_state, null);
}

pub fn thunkFindFirstFileExA(
    lp_file_name: ?[*:0]const u8,
    _: u32,
    lp_find_file_data: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    _: u32,
) callconv(win64_cc) usize {
    return proc_thunks.thunkFindFirstFileA(lp_file_name, @ptrCast(@alignCast(lp_find_file_data)));
}

pub fn thunkGetProcessAffinityMask(_: usize, proc_mask: ?*usize, sys_mask: ?*usize) callconv(win64_cc) i32 {
    return if (cpu_topology.getProcessAffinityMask(proc_mask, sys_mask)) 1 else 0;
}

pub fn thunkGetThreadErrorMode() callconv(win64_cc) u32 {
    return 0;
}

pub fn thunkGetDiskFreeSpaceA(
    _: ?[*:0]const u8,
    sectors_per_cluster: ?*u32,
    bytes_per_sector: ?*u32,
    num_free_clusters: ?*u32,
    total_num_clusters: ?*u32,
) callconv(win64_cc) i32 {
    if (sectors_per_cluster) |p| p.* = 8;
    if (bytes_per_sector) |p| p.* = 512;
    if (num_free_clusters) |p| p.* = 64 * 1024 * 1024; // 256 GiB free
    if (total_num_clusters) |p| p.* = 128 * 1024 * 1024; // 512 GiB total
    return 1;
}

pub fn thunkGetDiskFreeSpaceW(
    _: ?[*:0]const u16,
    sectors_per_cluster: ?*u32,
    bytes_per_sector: ?*u32,
    num_free_clusters: ?*u32,
    total_num_clusters: ?*u32,
) callconv(win64_cc) i32 {
    return thunkGetDiskFreeSpaceA(null, sectors_per_cluster, bytes_per_sector, num_free_clusters, total_num_clusters);
}

pub fn thunkGetDiskFreeSpaceExA(
    _: ?[*:0]const u8,
    free_avail: ?*u64,
    total_bytes: ?*u64,
    total_free: ?*u64,
) callconv(win64_cc) i32 {
    const free_b: u64 = 256 * 1024 * 1024 * 1024;
    const total_b: u64 = 512 * 1024 * 1024 * 1024;
    if (free_avail) |p| p.* = free_b;
    if (total_bytes) |p| p.* = total_b;
    if (total_free) |p| p.* = free_b;
    return 1;
}

pub fn thunkGetLogicalProcessorInformation(buf_opt: ?[*]u8, ret_len_opt: ?*u32) callconv(win64_cc) i32 {
    const ret_len = ret_len_opt orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const topo = cpu_topology.getHostTopology();
    if (cpu_topology.writeLogicalProcessorInfo(topo, buf_opt, ret_len) == .insufficient_buffer) {
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    return 1;
}

pub fn thunkGetNumaHighestNodeNumber(highest_opt: ?*u32) callconv(win64_cc) i32 {
    if (highest_opt) |p| p.* = 0;
    return 1;
}

pub fn thunkGetThreadTimes(_: usize, create: ?*u64, exit: ?*u64, kernel: ?*u64, user: ?*u64) callconv(win64_cc) i32 {
    if (create) |p| p.* = 0;
    if (exit) |p| p.* = 0;
    if (kernel) |p| p.* = 0;
    if (user) |p| p.* = 0;
    return 1;
}

pub fn thunkQueryDepthSList(list_head: ?*const anyopaque) callconv(win64_cc) u16 {
    const p = list_head orelse return 0;
    const w: *const u64 = @ptrCast(@alignCast(p));
    return @truncate(w.*);
}

var g_next_tq_handle = std.atomic.Value(usize).init(0x7C000001);

pub fn thunkCreateTimerQueue() callconv(win64_cc) usize {
    return g_next_tq_handle.fetchAdd(1, .monotonic);
}

pub fn thunkCreateTimerQueueTimer(
    ph_new_timer: ?*usize,
    _: usize,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    _: u32,
    _: u32,
    _: u32,
) callconv(win64_cc) i32 {
    if (ph_new_timer) |out| out.* = g_next_tq_handle.fetchAdd(1, .monotonic);
    return 1;
}

pub fn thunkChangeTimerQueueTimer(_: usize, _: usize, _: u32, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkDeleteTimerQueueTimer(_: usize, _: usize, completion_event: usize) callconv(win64_cc) i32 {
    if (completion_event != 0 and completion_event != INVALID_HANDLE_VALUE) {
        _ = os_thunks.thunkSetEvent(completion_event);
    }
    return 1;
}

pub fn thunkDeleteTimerQueueEx(_: usize, completion_event: usize) callconv(win64_cc) i32 {
    if (completion_event != 0 and completion_event != INVALID_HANDLE_VALUE) {
        _ = os_thunks.thunkSetEvent(completion_event);
    }
    return 1;
}

pub fn thunkCompareStringOrdinal(
    s1_opt: ?[*]const u16,
    cch1_in: i32,
    s2_opt: ?[*]const u16,
    cch2_in: i32,
    ignore_case: i32,
) callconv(win64_cc) i32 {
    const s1 = s1_opt orelse return 0;
    const s2 = s2_opt orelse return 0;
    var len1: usize = 0;
    if (cch1_in < 0) {
        while (s1[len1] != 0) : (len1 += 1) {}
    } else {
        len1 = @intCast(cch1_in);
    }
    var len2: usize = 0;
    if (cch2_in < 0) {
        while (s2[len2] != 0) : (len2 += 1) {}
    } else {
        len2 = @intCast(cch2_in);
    }
    const min_len = @min(len1, len2);
    for (0..min_len) |i| {
        var a = s1[i];
        var b = s2[i];
        if (ignore_case != 0) {
            if (a >= 'a' and a <= 'z') a -= 32;
            if (b >= 'a' and b <= 'z') b -= 32;
        }
        if (a < b) return 1; // CSTR_LESS_THAN
        if (a > b) return 3; // CSTR_GREATER_THAN
    }
    if (len1 < len2) return 1;
    if (len1 > len2) return 3;
    return 2; // CSTR_EQUAL
}

pub fn thunkHeapDestroy(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkHeapLock(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkHeapUnlock(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetThreadContext(_: usize, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkVirtualProtectEx(
    _: usize,
    addr: ?*anyopaque,
    size: usize,
    new_prot: u32,
    old_prot: ?*u32,
) callconv(win64_cc) i32 {
    return os_thunks.thunkVirtualProtect(addr, size, new_prot, old_prot);
}

fn formatSidToBuf(psid: ?*const anyopaque, out: *[256]u8) []const u8 {
    const default_sid = "S-1-5-21-1000-1000-1000-1000";
    const raw: [*]const u8 = @ptrCast(psid orelse return default_sid);
    const rev = raw[0];
    const sub_cnt = raw[1];
    if (rev == 0 or sub_cnt > 15) return default_sid;
    var auth: u64 = 0;
    for (0..6) |i| auth = (auth << 8) | raw[2 + i];
    const head = std.fmt.bufPrint(out, "S-{d}-{d}", .{ rev, auth }) catch return default_sid;
    var pos: usize = head.len;
    for (0..sub_cnt) |i| {
        const sub = std.mem.readInt(u32, raw[8 + i * 4 ..][0..4], .little);
        const seg = std.fmt.bufPrint(out[pos..], "-{d}", .{sub}) catch return default_sid;
        pos += seg.len;
    }
    return out[0..pos];
}

pub fn thunkConvertSidToStringSidA(psid: ?*const anyopaque, out_str: ?*?[*:0]u8) callconv(win64_cc) i32 {
    const out = out_str orelse return 0;
    var tmp: [256]u8 = undefined;
    const s = formatSidToBuf(psid, &tmp);
    const mem = std.c.malloc(s.len + 1) orelse return 0;
    const dst: [*]u8 = @ptrCast(mem);
    @memcpy(dst[0..s.len], s);
    dst[s.len] = 0;
    out.* = @ptrCast(dst);
    return 1;
}

pub fn thunkConvertSidToStringSidW(psid: ?*const anyopaque, out_str: ?*?[*:0]u16) callconv(win64_cc) i32 {
    const out = out_str orelse return 0;
    var tmp: [256]u8 = undefined;
    const s = formatSidToBuf(psid, &tmp);
    const mem = std.c.malloc((s.len + 1) * 2) orelse return 0;
    const dst: [*]u16 = @ptrCast(@alignCast(mem));
    for (s, 0..) |ch, i| dst[i] = ch;
    dst[s.len] = 0;
    out.* = @ptrCast(dst);
    return 1;
}

pub fn thunkIsWow64Process(_: usize, out_wow64: ?*i32) callconv(win64_cc) i32 {
    if (out_wow64) |o| o.* = 0;
    return 1;
}

pub const PROCESS_HEAP_ENTRY_BUSY: u16 = 0x0004;

pub const ProcessHeapEntry = extern struct {
    lpData: ?*anyopaque = null,
    cbData: u32 = 0,
    cbOverhead: u8 = 0,
    iRegionIndex: u8 = 0,
    wFlags: u16 = 0,
    _union_pad: [24]u8 = @splat(0),
};

comptime {
    if (@offsetOf(ProcessHeapEntry, "lpData") != 0x00) @compileError("ProcessHeapEntry.lpData offset mismatch");
    if (@offsetOf(ProcessHeapEntry, "cbData") != 0x08) @compileError("ProcessHeapEntry.cbData offset mismatch");
    if (@offsetOf(ProcessHeapEntry, "cbOverhead") != 0x0C) @compileError("ProcessHeapEntry.cbOverhead offset mismatch");
    if (@offsetOf(ProcessHeapEntry, "iRegionIndex") != 0x0D) @compileError("ProcessHeapEntry.iRegionIndex offset mismatch");
    if (@offsetOf(ProcessHeapEntry, "wFlags") != 0x0E) @compileError("ProcessHeapEntry.wFlags offset mismatch");
    if (@sizeOf(ProcessHeapEntry) != 0x28) @compileError("ProcessHeapEntry size mismatch");
}

// Live zeroed process-heap block returned as the initial busy entry for HeapWalk enumeration.
var g_heap_walk_block: [128]u8 align(16) = @splat(0);

pub fn thunkHeapWalk(h_heap: usize, entry_opt: ?*anyopaque) callconv(win64_cc) i32 {
    if (h_heap == 0 or entry_opt == null) {
        os_thunks.thunkSetLastError(87); // ERROR_INVALID_PARAMETER
        return 0;
    }
    const entry: *ProcessHeapEntry = @ptrCast(@alignCast(entry_opt.?));
    if (entry.lpData == null) {
        entry.* = .{
            .lpData = @ptrCast(&g_heap_walk_block[0]),
            .cbData = 64,
            .cbOverhead = 16,
            .iRegionIndex = 0,
            .wFlags = PROCESS_HEAP_ENTRY_BUSY,
        };
        return 1;
    }
    os_thunks.thunkSetLastError(259); // ERROR_NO_MORE_ITEMS
    return 0;
}

// ============================================================================
// Futex-backed MSVCP140 C++11/14/17/20 Threading (_Mtx_*, _Cnd_*, _Thrd_*, _Xtime_*)
// ============================================================================

const THRD_SUCCESS: c_int = 0;
const THRD_NOMEM: c_int = 1;
const THRD_TIMEDOUT: c_int = 2;
const THRD_BUSY: c_int = 3;
const THRD_ERROR: c_int = 4;
const MTX_RECURSIVE: c_int = 0x100;

const MsvcpXtime = extern struct {
    sec: i64,
    nsec: i32,
};

// Fits inside MSVC's 80-byte _Mtx_internal_imp_t and supports constexpr zero-init.
const MsvcpMtxImp = extern struct {
    mtype: i32 = 0,
    lock_state: u32 = 0,
    owner_tid: u32 = 0,
    count: u32 = 0,
    magic: u32 = 0,
    _pad: [3]u32 = .{ 0, 0, 0 },
};

// Fits inside MSVC's 72-byte _Cnd_internal_imp_t and supports zero-init.
const MsvcpCndImp = extern struct {
    seq: u32 = 0,
    _pad: [3]u32 = .{ 0, 0, 0 },
};

fn msvcpFutexWait(addr: *const u32, expected: u32, timeout: ?*const linux.timespec) usize {
    return linux.futex_4arg(
        addr,
        .{ .cmd = .WAIT, .private = true },
        expected,
        timeout,
    );
}

fn msvcpFutexWake(addr: *const u32, count: u32) void {
    _ = linux.futex_3arg(
        addr,
        .{ .cmd = .WAKE, .private = true },
        count,
    );
}

pub fn thunkMtxInitInSitu(raw: ?*anyopaque, mtype: c_int) callconv(win64_cc) void {
    const m: *MsvcpMtxImp = @ptrCast(@alignCast(raw orelse return));
    m.* = .{
        .mtype = mtype,
        .lock_state = 0,
        .owner_tid = 0,
        .count = 0,
        .magic = 0x564D5458,
    };
}

pub fn thunkMtxInit(out_mtx: ?*?*anyopaque, mtype: c_int) callconv(win64_cc) c_int {
    const out = out_mtx orelse return THRD_ERROR;
    const mem = std.c.malloc(@sizeOf(MsvcpMtxImp)) orelse {
        out.* = null;
        return THRD_NOMEM;
    };
    thunkMtxInitInSitu(mem, mtype);
    out.* = mem;
    return THRD_SUCCESS;
}

pub fn thunkMtxDestroyInSitu(raw: ?*anyopaque) callconv(win64_cc) void {
    const m: *MsvcpMtxImp = @ptrCast(@alignCast(raw orelse return));
    m.* = .{};
}

pub fn thunkMtxDestroy(raw: ?*anyopaque) callconv(win64_cc) void {
    const p = raw orelse return;
    thunkMtxDestroyInSitu(p);
    std.c.free(p);
}

fn mtxAcquire(m: *MsvcpMtxImp, try_only: bool) c_int {
    const tid = os_thunks.thunkGetCurrentThreadId();
    const owner_ptr: *std.atomic.Value(u32) = @ptrCast(&m.owner_tid);
    const lock_ptr: *std.atomic.Value(u32) = @ptrCast(&m.lock_state);

    if (owner_ptr.load(.acquire) == tid) {
        if ((m.mtype & MTX_RECURSIVE) != 0) {
            m.count += 1;
            return THRD_SUCCESS;
        }
        return THRD_BUSY;
    }

    if (lock_ptr.cmpxchgStrong(0, 1, .acquire, .monotonic) == null) {
        owner_ptr.store(tid, .release);
        m.count = 1;
        return THRD_SUCCESS;
    }
    if (try_only) return THRD_BUSY;

    while (true) {
        if (lock_ptr.swap(2, .acquire) == 0) break;
        _ = msvcpFutexWait(&m.lock_state, 2, null);
    }
    owner_ptr.store(tid, .release);
    m.count = 1;
    return THRD_SUCCESS;
}

pub fn thunkMtxLock(raw: ?*anyopaque) callconv(win64_cc) c_int {
    const m: *MsvcpMtxImp = @ptrCast(@alignCast(raw orelse return THRD_ERROR));
    return mtxAcquire(m, false);
}

pub fn thunkMtxTrylock(raw: ?*anyopaque) callconv(win64_cc) c_int {
    const m: *MsvcpMtxImp = @ptrCast(@alignCast(raw orelse return THRD_ERROR));
    return mtxAcquire(m, true);
}

pub fn thunkMtxTimedlock(raw: ?*anyopaque, xt: ?*const MsvcpXtime) callconv(win64_cc) c_int {
    const m: *MsvcpMtxImp = @ptrCast(@alignCast(raw orelse return THRD_ERROR));
    if (mtxAcquire(m, true) == THRD_SUCCESS) return THRD_SUCCESS;
    const target = xt orelse return THRD_TIMEDOUT;
    const tid = os_thunks.thunkGetCurrentThreadId();
    const owner_ptr: *std.atomic.Value(u32) = @ptrCast(&m.owner_tid);
    const lock_ptr: *std.atomic.Value(u32) = @ptrCast(&m.lock_state);
    while (true) {
        var now: linux.timespec = undefined;
        _ = linux.clock_gettime(.REALTIME, &now);
        const now_ns: i128 = @as(i128, now.sec) * 1_000_000_000 + now.nsec;
        const tgt_ns: i128 = @as(i128, target.sec) * 1_000_000_000 + target.nsec;
        if (tgt_ns <= now_ns) return THRD_TIMEDOUT;
        const diff_ns: u64 = @intCast(@min(tgt_ns - now_ns, std.math.maxInt(i64)));
        const ts = linux.timespec{
            .sec = @intCast(diff_ns / 1_000_000_000),
            .nsec = @intCast(diff_ns % 1_000_000_000),
        };
        if (lock_ptr.swap(2, .acquire) == 0) {
            owner_ptr.store(tid, .release);
            m.count = 1;
            return THRD_SUCCESS;
        }
        const rc = msvcpFutexWait(&m.lock_state, 2, &ts);
        if (linux.errno(rc) == .TIMEDOUT) return THRD_TIMEDOUT;
    }
}

pub fn thunkMtxUnlock(raw: ?*anyopaque) callconv(win64_cc) c_int {
    const m: *MsvcpMtxImp = @ptrCast(@alignCast(raw orelse return THRD_ERROR));
    if (m.count == 0) return THRD_SUCCESS;
    m.count -= 1;
    if (m.count > 0) return THRD_SUCCESS;
    const owner_ptr: *std.atomic.Value(u32) = @ptrCast(&m.owner_tid);
    const lock_ptr: *std.atomic.Value(u32) = @ptrCast(&m.lock_state);
    owner_ptr.store(0, .release);
    if (lock_ptr.swap(0, .release) == 2) {
        msvcpFutexWake(&m.lock_state, 1);
    }
    return THRD_SUCCESS;
}

pub fn thunkMtxCurrentOwns(raw: ?*anyopaque) callconv(win64_cc) c_int {
    const m: *MsvcpMtxImp = @ptrCast(@alignCast(raw orelse return 0));
    const owner_ptr: *std.atomic.Value(u32) = @ptrCast(&m.owner_tid);
    return if (owner_ptr.load(.acquire) == os_thunks.thunkGetCurrentThreadId()) 1 else 0;
}

pub fn thunkMtxClearOwner(raw: ?*anyopaque) callconv(win64_cc) void {
    const m: *MsvcpMtxImp = @ptrCast(@alignCast(raw orelse return));
    const owner_ptr: *std.atomic.Value(u32) = @ptrCast(&m.owner_tid);
    owner_ptr.store(0, .release);
    m.count = 0;
}

pub fn thunkMtxResetOwner(raw: ?*anyopaque) callconv(win64_cc) void {
    const m: *MsvcpMtxImp = @ptrCast(@alignCast(raw orelse return));
    const owner_ptr: *std.atomic.Value(u32) = @ptrCast(&m.owner_tid);
    owner_ptr.store(os_thunks.thunkGetCurrentThreadId(), .release);
    if (m.count == 0) m.count = 1;
}

pub fn thunkCndInitInSitu(raw: ?*anyopaque) callconv(win64_cc) void {
    const c: *MsvcpCndImp = @ptrCast(@alignCast(raw orelse return));
    c.* = .{};
}

pub fn thunkCndInit(out_cnd: ?*?*anyopaque) callconv(win64_cc) c_int {
    const out = out_cnd orelse return THRD_ERROR;
    const mem = std.c.malloc(@sizeOf(MsvcpCndImp)) orelse {
        out.* = null;
        return THRD_NOMEM;
    };
    thunkCndInitInSitu(mem);
    out.* = mem;
    return THRD_SUCCESS;
}

pub fn thunkCndDestroyInSitu(_: ?*anyopaque) callconv(win64_cc) void {}

pub fn thunkCndDestroy(raw: ?*anyopaque) callconv(win64_cc) void {
    if (raw) |p| std.c.free(p);
}

pub fn thunkCndSignal(raw: ?*anyopaque) callconv(win64_cc) c_int {
    const c: *MsvcpCndImp = @ptrCast(@alignCast(raw orelse return THRD_ERROR));
    const seq_ptr: *std.atomic.Value(u32) = @ptrCast(&c.seq);
    _ = seq_ptr.fetchAdd(1, .release);
    msvcpFutexWake(&c.seq, 1);
    return THRD_SUCCESS;
}

pub fn thunkCndBroadcast(raw: ?*anyopaque) callconv(win64_cc) c_int {
    const c: *MsvcpCndImp = @ptrCast(@alignCast(raw orelse return THRD_ERROR));
    const seq_ptr: *std.atomic.Value(u32) = @ptrCast(&c.seq);
    _ = seq_ptr.fetchAdd(1, .release);
    msvcpFutexWake(&c.seq, std.math.maxInt(i32));
    return THRD_SUCCESS;
}

pub fn thunkCndWait(cnd_raw: ?*anyopaque, mtx_raw: ?*anyopaque) callconv(win64_cc) c_int {
    const c: *MsvcpCndImp = @ptrCast(@alignCast(cnd_raw orelse return THRD_ERROR));
    const seq_ptr: *std.atomic.Value(u32) = @ptrCast(&c.seq);
    const snap = seq_ptr.load(.acquire);
    _ = thunkMtxUnlock(mtx_raw);
    _ = msvcpFutexWait(&c.seq, snap, null);
    return thunkMtxLock(mtx_raw);
}

pub fn thunkCndTimedwait(cnd_raw: ?*anyopaque, mtx_raw: ?*anyopaque, xt: ?*const MsvcpXtime) callconv(win64_cc) c_int {
    const c: *MsvcpCndImp = @ptrCast(@alignCast(cnd_raw orelse return THRD_ERROR));
    const target = xt orelse return thunkCndWait(cnd_raw, mtx_raw);
    var now: linux.timespec = undefined;
    _ = linux.clock_gettime(.REALTIME, &now);
    const now_ns: i128 = @as(i128, now.sec) * 1_000_000_000 + now.nsec;
    const tgt_ns: i128 = @as(i128, target.sec) * 1_000_000_000 + target.nsec;
    if (tgt_ns <= now_ns) return THRD_TIMEDOUT;
    const diff_ns: u64 = @intCast(@min(tgt_ns - now_ns, std.math.maxInt(i64)));
    const ts = linux.timespec{
        .sec = @intCast(diff_ns / 1_000_000_000),
        .nsec = @intCast(diff_ns % 1_000_000_000),
    };
    const seq_ptr: *std.atomic.Value(u32) = @ptrCast(&c.seq);
    const snap = seq_ptr.load(.acquire);
    _ = thunkMtxUnlock(mtx_raw);
    const rc = msvcpFutexWait(&c.seq, snap, &ts);
    _ = thunkMtxLock(mtx_raw);
    return if (linux.errno(rc) == .TIMEDOUT) THRD_TIMEDOUT else THRD_SUCCESS;
}

pub fn thunkCndRegisterAtThreadExit(_: ?*anyopaque, _: ?*anyopaque, _: ?*c_int) callconv(win64_cc) void {}
pub fn thunkCndUnregisterAtThreadExit(_: ?*anyopaque) callconv(win64_cc) void {}
pub fn thunkCndDoBroadcastAtThreadExit() callconv(win64_cc) void {}

pub fn thunkThrdId() callconv(win64_cc) u32 {
    return os_thunks.thunkGetCurrentThreadId();
}

pub fn thunkThrdHardwareConcurrency() callconv(win64_cc) u32 {
    return 16;
}

pub fn thunkThrdSleep(xt: ?*const MsvcpXtime) callconv(win64_cc) void {
    const target = xt orelse return;
    var now: linux.timespec = undefined;
    _ = linux.clock_gettime(.REALTIME, &now);
    const now_ns: i128 = @as(i128, now.sec) * 1_000_000_000 + now.nsec;
    const tgt_ns: i128 = @as(i128, target.sec) * 1_000_000_000 + target.nsec;
    if (tgt_ns <= now_ns) return;
    const diff_ns: u64 = @intCast(@min(tgt_ns - now_ns, std.math.maxInt(i64)));
    const req = linux.timespec{
        .sec = @intCast(diff_ns / 1_000_000_000),
        .nsec = @intCast(diff_ns % 1_000_000_000),
    };
    _ = linux.nanosleep(&req, null);
}

pub fn thunkThrdYield() callconv(win64_cc) void {
    _ = linux.sched_yield();
}

pub fn thunkXtimeGetTicks() callconv(win64_cc) i64 {
    var now: linux.timespec = undefined;
    _ = linux.clock_gettime(.REALTIME, &now);
    return @as(i64, now.sec) * 10_000_000 + @divTrunc(@as(i64, now.nsec), 100);
}

pub fn thunkQueryPerfCounter() callconv(win64_cc) i64 {
    var now: linux.timespec = undefined;
    _ = linux.clock_gettime(.MONOTONIC, &now);
    return @as(i64, now.sec) * 1_000_000_000 + @as(i64, now.nsec);
}

pub fn thunkQueryPerfFrequency() callconv(win64_cc) i64 {
    return 1_000_000_000;
}

pub fn thunkGetQueuedCompletionStatusEx(
    completion_port: usize,
    entries_opt: ?*anyopaque,
    count: u32,
    num_removed_opt: ?*u32,
    timeout_ms: u32,
    alertable: i32,
) callconv(win64_cc) i32 {
    const typed: ?[*]kernel_rpc_thunks.OverlappedEntry = if (entries_opt) |p| @ptrCast(@alignCast(p)) else null;
    return kernel_rpc_thunks.thunkGetQueuedCompletionStatusEx(completion_port, typed, count, num_removed_opt, timeout_ms, alertable);
}

pub fn thunkLstrlenW(s_opt: ?[*:0]const u16) callconv(win64_cc) i32 {
    const s = s_opt orelse return 0;
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {}
    return @intCast(i);
}

// AVRT.dll (Multimedia Class Scheduler Service — used by XAudio2)
var g_next_avrt_handle = std.atomic.Value(usize).init(0x7A000001);

pub fn thunkAvSetMmThreadCharacteristicsA(_: ?[*:0]const u8, task_index: ?*u32) callconv(win64_cc) usize {
    if (task_index) |ti| ti.* = 0;
    return g_next_avrt_handle.fetchAdd(1, .monotonic);
}

pub fn thunkAvSetMmThreadCharacteristicsW(_: ?[*:0]const u16, task_index: ?*u32) callconv(win64_cc) usize {
    if (task_index) |ti| ti.* = 0;
    return g_next_avrt_handle.fetchAdd(1, .monotonic);
}

pub fn thunkAvSetMmThreadPriority(_: usize, _: i32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkAvRevertMmThreadCharacteristics(_: usize) callconv(win64_cc) i32 {
    return 1;
}

// ADVAPI32 / KTMW32
pub fn thunkSystemFunction036(buf_opt: ?[*]u8, len: u32) callconv(win64_cc) u8 {
    const buf = buf_opt orelse return 0;
    if (len > 0) {
        if (builtin.os.tag == .linux) {
            var filled: usize = 0;
            while (filled < len) {
                const rc = linux.getrandom(buf + filled, len - filled, 0);
                if (@as(isize, @bitCast(rc)) <= 0) break;
                filled += rc;
            }
        } else {
            @memset(buf[0..len], 0x5A);
        }
    }
    return 1;
}

pub fn thunkRegCreateKeyTransactedW(
    _: usize,
    _: ?[*:0]const u16,
    _: u32,
    _: ?[*:0]const u16,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    phk_result: ?*usize,
    lpdw_disposition: ?*u32,
    _: usize,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    if (phk_result) |r| r.* = 0;
    if (lpdw_disposition) |d| d.* = 0;
    return 5; // ERROR_ACCESS_DENIED
}

pub fn thunkCreateTransaction(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32, _: u32, _: u32, _: ?[*:0]const u16) callconv(win64_cc) usize {
    return 0x7B000001;
}

pub fn thunkCommitTransaction(_: usize) callconv(win64_cc) i32 {
    return 1;
}

// UCRT / VCRUNTIME140 (PhysX / Ogg / Vorbis)
pub fn thunkFpclass(x: f64) callconv(win64_cc) c_int {
    const bits: u64 = @bitCast(x);
    const sign = (bits >> 63) != 0;
    const exp = (bits >> 52) & 0x7FF;
    const frac = bits & 0x000F_FFFF_FFFF_FFFF;
    if (exp == 0x7FF) {
        if (frac == 0) return if (sign) 0x0004 else 0x0200; // _FPCLASS_NINF / _FPCLASS_PINF
        return if ((frac & (1 << 51)) != 0) 0x0002 else 0x0001; // _FPCLASS_QNAN / _FPCLASS_SNAN
    }
    if (exp == 0) {
        if (frac == 0) return if (sign) 0x0020 else 0x0040; // _FPCLASS_NZ / _FPCLASS_PZ
        return if (sign) 0x0010 else 0x0080; // _FPCLASS_ND / _FPCLASS_PD
    }
    return if (sign) 0x0008 else 0x0100; // _FPCLASS_NN / _FPCLASS_PN
}

pub fn thunkClearfp() callconv(win64_cc) u32 {
    return 0;
}

pub fn thunkControlfpS(current_state: ?*u32, _: u32, _: u32) callconv(win64_cc) c_int {
    if (current_state) |cs| cs.* = 0x0008001F;
    return 0;
}

pub fn thunkStrnlen(s_opt: ?[*]const u8, max_len: usize) callconv(win64_cc) usize {
    const s = s_opt orelse return 0;
    var i: usize = 0;
    while (i < max_len and s[i] != 0) : (i += 1) {}
    return i;
}

pub fn thunkTelemetryNoop(_: ?*anyopaque) callconv(win64_cc) void {}

pub fn thunkSearchPathW(
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: u32,
    _: ?[*]u16,
    _: ?*?[*]u16,
) callconv(win64_cc) u32 {
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return 0;
}

pub fn thunkSearchPathA(
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: u32,
    _: ?[*]u8,
    _: ?*?[*]u8,
) callconv(win64_cc) u32 {
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return 0;
}

// Additional UCRT thunks
var g_wgetenv_ring: [8][512]u16 = @splat(@splat(0));
var g_wgetenv_idx: std.atomic.Value(usize) = std.atomic.Value(usize).init(0);

pub fn thunkWgetenv(varname_w: ?[*:0]const u16) callconv(win64_cc) ?[*:0]const u16 {
    const vw = varname_w orelse return null;
    const allocator = std.heap.c_allocator;
    const name_u = path_mod.utf16ZToUtf8Alloc(allocator, vw) catch return null;
    defer allocator.free(name_u);
    const name_z = allocator.dupeSentinel(u8, name_u, 0) catch return null;
    defer allocator.free(name_z);
    const val_s: []const u8 = if (std.c.getenv(name_z.ptr)) |val_c|
        std.mem.span(val_c)
    else if (os_thunks.fallbackWinEnvVar(name_u)) |fb|
        fb
    else
        return null;
    const slot = g_wgetenv_idx.fetchAdd(1, .monotonic) % g_wgetenv_ring.len;
    _ = writeUtf16Ascii(&g_wgetenv_ring[slot], g_wgetenv_ring[slot].len, val_s);
    return @ptrCast(&g_wgetenv_ring[slot]);
}

pub fn thunkControl87(_: u32, _: u32) callconv(win64_cc) u32 {
    return 0x0008001F;
}

pub fn thunkCrtAtQuickExit(_: ?*const anyopaque) callconv(win64_cc) c_int {
    return 0;
}

pub fn thunkFgetwc(stream: ?*anyopaque) callconv(win64_cc) u16 {
    const s = stream orelse return 0xFFFF;
    const c = fgetc(s);
    if (c < 0) return 0xFFFF;
    return @intCast(@as(u32, @intCast(c)) & 0xFF);
}

pub fn thunkFputwc(wc: u16, stream: ?*anyopaque) callconv(win64_cc) u16 {
    const s = stream orelse return 0xFFFF;
    if (fputc(@intCast(wc & 0xFF), s) < 0) return 0xFFFF;
    return wc;
}

pub fn thunkUngetwc(wc: u16, stream: ?*anyopaque) callconv(win64_cc) u16 {
    const s = stream orelse return 0xFFFF;
    if (wc == 0xFFFF) return 0xFFFF;
    if (ungetc(@intCast(wc & 0xFF), s) < 0) return 0xFFFF;
    return wc;
}

pub fn thunkAsctime(tm_ptr: ?*const anyopaque) callconv(win64_cc) ?[*:0]const u8 {
    if (tm_ptr) |p| {
        if (asctime(p)) |s| return s;
    }
    return "Thu Jan  1 00:00:00 1970\n";
}

// Additional MSVCP140 thunks (std::call_once, exception_ptr, ostream/wide streams)
fn msvcpExecuteOnce(
    flag_raw: ?*anyopaque,
    cb_raw: ?*const anyopaque,
    param: ?*anyopaque,
) callconv(win64_cc) i32 {
    const fptr = flag_raw orelse return 0;
    const atom: *std.atomic.Value(usize) = @ptrCast(@alignCast(fptr));
    while (true) {
        const cur = atom.load(.acquire);
        if (cur == 1) return 1;
        if (cur == 0) {
            if (atom.cmpxchgWeak(0, 2, .acq_rel, .acquire) == null) {
                var ok: i32 = 1;
                if (cb_raw) |cb_p| {
                    const cb: *const fn (?*anyopaque, ?*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32 = @ptrCast(@alignCast(cb_p));
                    var ctx: ?*anyopaque = null;
                    ok = cb(fptr, param, &ctx);
                }
                atom.store(if (ok != 0) 1 else 0, .release);
                return ok;
            }
        }
        std.atomic.spinLoopHint();
    }
}

fn msvcpExcPtrZero(ptr_opt: ?*anyopaque) callconv(win64_cc) void {
    if (ptr_opt) |p| @memset(@as([*]u8, @ptrCast(p))[0..16], 0);
}

fn msvcpExcPtrCopy(dst_opt: ?*anyopaque, src_opt: ?*const anyopaque) callconv(win64_cc) void {
    const d = dst_opt orelse return;
    if (src_opt) |s| {
        @memcpy(@as([*]u8, @ptrCast(d))[0..16], @as([*]const u8, @ptrCast(s))[0..16]);
    } else {
        @memset(@as([*]u8, @ptrCast(d))[0..16], 0);
    }
}

fn msvcpExcPtrCopyException(dst_opt: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win64_cc) void {
    if (dst_opt) |d| @memset(@as([*]u8, @ptrCast(d))[0..16], 0);
}

fn msvcpExcPtrToBool(src_opt: ?*const anyopaque) callconv(win64_cc) u8 {
    const s = src_opt orelse return 0;
    const words: *const [2]usize = @ptrCast(@alignCast(s));
    return if (words[0] != 0) 1 else 0;
}

fn msvcpOstreamManip(this: ?*anyopaque, fn_ptr: ?*const anyopaque) callconv(win64_cc) ?*anyopaque {
    if (this != null and fn_ptr != null) {
        const cb: *const fn (?*anyopaque) callconv(win64_cc) ?*anyopaque = @ptrCast(@alignCast(fn_ptr.?));
        return cb(this);
    }
    return this;
}

fn msvcpOstreamFloat(this: ?*anyopaque, _: f32) callconv(win64_cc) ?*anyopaque {
    return this;
}

fn msvcpOstreamDouble(this: ?*anyopaque, _: f64) callconv(win64_cc) ?*anyopaque {
    return this;
}

fn msvcpIosFill(_: ?*anyopaque, _: i8) callconv(win64_cc) i8 {
    return ' ';
}

fn msvcpIosWiden(_: ?*anyopaque, ch: i8) callconv(win64_cc) i8 {
    return ch;
}

fn msvcpUncaughtException() callconv(win64_cc) u8 {
    return 0;
}

fn msvcpCodecvtWOut(
    _: ?*anyopaque,
    _: ?*anyopaque,
    from_opt: ?[*]const u16,
    from_end_opt: ?[*]const u16,
    from_next_opt: ?*?[*]const u16,
    to_opt: ?[*]u8,
    to_end_opt: ?[*]u8,
    to_next_opt: ?*?[*]u8,
) callconv(win64_cc) i32 {
    const from = from_opt orelse return 2;
    const from_end = from_end_opt orelse return 2;
    const to = to_opt orelse return 2;
    const to_end = to_end_opt orelse return 2;
    const src_len = (@intFromPtr(from_end) - @intFromPtr(from)) / 2;
    const dst_len = @intFromPtr(to_end) - @intFromPtr(to);
    const n = @min(src_len, dst_len);
    for (0..n) |i| to[i] = if (from[i] < 128) @intCast(from[i]) else '?';
    if (from_next_opt) |fn_p| fn_p.* = from + n;
    if (to_next_opt) |tn_p| tn_p.* = to + n;
    return if (n < src_len) 1 else 0;
}

var g_locale_id_codecvt_c: usize = 1;
var g_locale_id_codecvt_w: usize = 2;
var g_locale_id_collate_c: usize = 3;
var g_locale_id_ctype_c: usize = 4;
var g_locale_id_numpunct_c: usize = 5;
var g_locale_id_time_get_c: usize = 6;
var g_locale_id_time_put_c: usize = 7;
var g_next_locale_id: std.atomic.Value(usize) = std.atomic.Value(usize).init(16);

fn msvcpCtorThis(this: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    return this;
}
fn msvcpCtorThisArg(this: ?*anyopaque, _: usize) callconv(win64_cc) ?*anyopaque {
    return this;
}
fn msvcpCtorThisArg2(this: ?*anyopaque, _: usize, _: usize) callconv(win64_cc) ?*anyopaque {
    return this;
}
fn msvcpVoid(_: ?*anyopaque) callconv(win64_cc) void {}
fn msvcpVoidArg(_: ?*anyopaque, _: usize) callconv(win64_cc) void {}
fn msvcpVoidArg2(_: ?*anyopaque, _: usize, _: usize) callconv(win64_cc) void {}
fn msvcpRetZero(_: ?*anyopaque) callconv(win64_cc) usize {
    return 0;
}
fn msvcpRetNeg1(_: ?*anyopaque) callconv(win64_cc) i32 {
    return -1;
}
fn msvcpRetThisArg(this: ?*anyopaque, _: usize) callconv(win64_cc) ?*anyopaque {
    return this;
}
fn msvcpRetThisArg2(this: ?*anyopaque, _: usize, _: usize) callconv(win64_cc) ?*anyopaque {
    return this;
}
fn msvcpSretZero(_: ?*anyopaque, sret_opt: ?[*]u8) callconv(win64_cc) ?[*]u8 {
    if (sret_opt) |s| @memset(s[0..32], 0);
    return sret_opt;
}
fn msvcpSretLocale(_: ?*anyopaque, sret_opt: ?*usize) callconv(win64_cc) ?*usize {
    if (sret_opt) |s| s.* = @intFromPtr(&g_global_locimp);
    return sret_opt;
}
fn msvcpLocaleIdCast(this_opt: ?*usize) callconv(win64_cc) usize {
    const p = this_opt orelse return 1;
    if (p.* == 0) p.* = g_next_locale_id.fetchAdd(1, .monotonic);
    return p.*;
}
fn msvcpClassicLocale() callconv(win64_cc) *anyopaque {
    if (g_classic_locale[0] == 0) g_classic_locale[0] = @intFromPtr(&g_global_locimp);
    return @ptrCast(&g_classic_locale);
}
fn msvcpGetGlobalLocale() callconv(win64_cc) *anyopaque {
    return @ptrCast(&g_global_locimp);
}
fn msvcpInitLocale(_: bool) callconv(win64_cc) *anyopaque {
    return @ptrCast(&g_global_locimp);
}
fn msvcpGetcatCodecvtC(pp: ?*?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) usize {
    if (pp) |p| p.* = @ptrCast(&g_facet_codecvt_c);
    return 0xFFFF_FFFF;
}
fn msvcpGetcatCodecvtW(pp: ?*?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) usize {
    if (pp) |p| p.* = @ptrCast(&g_facet_codecvt_w);
    return 0xFFFF_FFFF;
}
fn msvcpGetcatCtypeC(pp: ?*?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) usize {
    if (pp) |p| p.* = @ptrCast(&g_facet_ctype_c);
    return 0xFFFF_FFFF;
}
fn msvcpGetcatTimeGetC(pp: ?*?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) usize {
    if (pp) |p| p.* = @ptrCast(&g_facet_time_get_c);
    return 0xFFFF_FFFF;
}
fn msvcpGetcatTimePutC(pp: ?*?*anyopaque, _: ?*const anyopaque) callconv(win64_cc) usize {
    if (pp) |p| p.* = @ptrCast(&g_facet_time_put_c);
    return 0xFFFF_FFFF;
}
fn msvcpAlwaysNoconv(_: ?*anyopaque) callconv(win64_cc) u8 {
    return 1;
}
fn msvcpCodecvtNoconv(_: ?*anyopaque, _: ?*anyopaque, from: ?[*]const u8, _: ?[*]const u8, from_next: ?*?[*]const u8, to: ?[*]u8, _: ?[*]u8, to_next: ?*?[*]u8) callconv(win64_cc) i32 {
    if (from_next) |fn_p| fn_p.* = from;
    if (to_next) |tn_p| tn_p.* = to;
    return 3; // codecvt_base::noconv
}
fn msvcpCodecvtUnshift(_: ?*anyopaque, _: ?*anyopaque, to: ?[*]u8, _: ?[*]u8, to_next: ?*?[*]u8) callconv(win64_cc) i32 {
    if (to_next) |tn_p| tn_p.* = to;
    return 3;
}
fn msvcpCodecvtWIn(
    _: ?*anyopaque,
    _: ?*anyopaque,
    from_opt: ?[*]const u8,
    from_end_opt: ?[*]const u8,
    from_next_opt: ?*?[*]const u8,
    to_opt: ?[*]u16,
    to_end_opt: ?[*]u16,
    to_next_opt: ?*?[*]u16,
) callconv(win64_cc) i32 {
    const from = from_opt orelse return 2;
    const from_end = from_end_opt orelse return 2;
    const to = to_opt orelse return 2;
    const to_end = to_end_opt orelse return 2;
    const src_len = @intFromPtr(from_end) - @intFromPtr(from);
    const dst_len = (@intFromPtr(to_end) - @intFromPtr(to)) / 2;
    const n = @min(src_len, dst_len);
    for (0..n) |i| to[i] = from[i];
    if (from_next_opt) |fn_p| fn_p.* = from + n;
    if (to_next_opt) |tn_p| tn_p.* = to + n;
    return if (n < src_len) 1 else 0; // partial or ok
}
fn msvcpCtypeTolowerChar(_: ?*anyopaque, ch: i8) callconv(win64_cc) i8 {
    if (ch >= 'A' and ch <= 'Z') return ch + 32;
    return ch;
}
fn msvcpCtypeTolowerRange(_: ?*anyopaque, first_opt: ?[*]u8, last_opt: ?[*]const u8) callconv(win64_cc) ?[*]const u8 {
    const first = first_opt orelse return last_opt;
    const last = last_opt orelse return last_opt;
    const n = @intFromPtr(last) - @intFromPtr(first);
    for (0..n) |i| {
        if (first[i] >= 'A' and first[i] <= 'Z') first[i] += 32;
    }
    return last;
}
fn msvcpLocinfoFalse(_: ?*anyopaque) callconv(win64_cc) [*:0]const u8 {
    return "false";
}
fn msvcpLocinfoTrue(_: ?*anyopaque) callconv(win64_cc) [*:0]const u8 {
    return "true";
}
fn msvcpSyserrorMap(_: c_int) callconv(win64_cc) [*:0]const u8 {
    return "system error";
}
fn msvcpWinerrorMap(err: c_int) callconv(win64_cc) c_int {
    return err;
}
fn msvcpAbort() callconv(win64_cc) void {
    linux.exit_group(3);
}
fn msvcpAbortArg(_: usize) callconv(win64_cc) void {
    linux.exit_group(3);
}
fn msvcpFiopenW(filename: ?[*:0]const u16, mode: c_int, _: c_int) callconv(win64_cc) ?*anyopaque {
    const f = filename orelse return null;
    const posix = winToPosixW(f) orelse return null;
    defer std.heap.c_allocator.free(posix);
    // ios_base::in=1, out=2, app=8, trunc=16, binary=32
    const is_in = (mode & 1) != 0;
    const is_out = (mode & 2) != 0;
    const is_app = (mode & 8) != 0;
    const is_trunc = (mode & 16) != 0;
    const m: [*:0]const u8 = if (is_app)
        (if (is_in) "a+b" else "ab")
    else if (is_out and is_in)
        (if (is_trunc) "w+b" else "r+b")
    else if (is_out)
        "wb"
    else
        "rb";
    return fopen(posix.ptr, m);
}
fn msvcpStreambufSputc(_: ?*anyopaque, ch: i8) callconv(win64_cc) i32 {
    return @as(u8, @bitCast(ch));
}
fn msvcpStreambufSputn(_: ?*anyopaque, _: ?[*]const u8, count: i64) callconv(win64_cc) i64 {
    return count;
}
fn msvcpStreambufXsgetn(_: ?*anyopaque, _: ?[*]u8, _: i64) callconv(win64_cc) i64 {
    return 0;
}
fn msvcpIstreamIpfx(_: ?*anyopaque, _: bool) callconv(win64_cc) u8 {
    return 0;
}
fn msvcpTimeGetPut(
    _: ?*anyopaque,
    sret_opt: ?[*]u8,
    iter_first: ?*const anyopaque,
) callconv(win64_cc) ?[*]u8 {
    if (sret_opt) |s| {
        if (iter_first) |it| {
            const src: [*]const u8 = @ptrCast(it);
            @memcpy(s[0..16], src[0..16]);
        } else {
            @memset(s[0..16], 0);
        }
    }
    return sret_opt;
}

// ============================================================================
// OLEAUT32.dll (#411 SafeArrayCreateVector) & WLDAP32.dll Ordinals
// ============================================================================

const SafeArray = extern struct {
    cDims: u16,
    fFeatures: u16,
    cbElements: u32,
    cLocks: u32,
    pvData: ?*anyopaque,
    cElements: u32,
    lLbound: i32,
};

pub fn thunkSafeArrayCreateVector(vt: u16, lbound: i32, count: u32) callconv(win64_cc) ?*SafeArray {
    const elem_size: u32 = switch (vt) {
        16, 17 => 1,
        2, 11, 18 => 2,
        3, 4, 19, 22, 23 => 4,
        5, 6, 7, 8, 9, 13, 20, 21 => 8,
        12 => 24,
        else => 8,
    };
    const sa = std.heap.c_allocator.create(SafeArray) catch return null;
    const total: usize = @max(@as(usize, count) * elem_size, 1);
    const data = std.heap.c_allocator.alloc(u8, total) catch {
        std.heap.c_allocator.destroy(sa);
        return null;
    };
    @memset(data, 0);
    sa.* = .{
        .cDims = 1,
        .fFeatures = 0,
        .cbElements = elem_size,
        .cLocks = 0,
        .pvData = data.ptr,
        .cElements = count,
        .lLbound = lbound,
    };
    return sa;
}

fn thunkLdapReturnNull() callconv(win64_cc) usize {
    return 0;
}
fn thunkLdapUnavailable() callconv(win64_cc) u32 {
    return 0x34; // LDAP_UNAVAILABLE
}

// ============================================================================
// Export Dispatch Table & Ordinal Resolver
// ============================================================================

const Entry = struct { name: []const u8, addr: usize };

fn buildTable() [311]Entry {
    return .{
        // USER32.dll
        .{ .name = "wsprintfW", .addr = @intFromPtr(&thunkWsprintfW) },
        .{ .name = "GetDlgItemInt", .addr = @intFromPtr(&thunkGetDlgItemInt) },
        .{ .name = "EnumDisplayDevicesW", .addr = @intFromPtr(&thunkEnumDisplayDevicesW) },
        .{ .name = "GetSystemMenu", .addr = @intFromPtr(&thunkGetSystemMenu) },
        .{ .name = "EnableMenuItem", .addr = @intFromPtr(&thunkEnableMenuItem) },
        .{ .name = "IsZoomed", .addr = @intFromPtr(&thunkIsZoomed) },
        .{ .name = "SetWindowPlacement", .addr = @intFromPtr(&thunkSetWindowPlacement) },
        .{ .name = "SetWindowRgn", .addr = @intFromPtr(&thunkSetWindowRgn) },
        .{ .name = "GetClassLongPtrA", .addr = @intFromPtr(&thunkGetClassLongPtrW) },
        .{ .name = "GetClassLongPtrW", .addr = @intFromPtr(&thunkGetClassLongPtrW) },
        .{ .name = "SetClassLongPtrA", .addr = @intFromPtr(&thunkSetClassLongPtrW) },
        .{ .name = "SetClassLongPtrW", .addr = @intFromPtr(&thunkSetClassLongPtrW) },
        .{ .name = "DrawStateW", .addr = @intFromPtr(&thunkDrawStateW) },
        .{ .name = "GetProcessWindowStation", .addr = @intFromPtr(&thunkGetProcessWindowStation) },
        .{ .name = "GetUserObjectInformationW", .addr = @intFromPtr(&thunkGetUserObjectInformationW) },
        .{ .name = "GetWindowDisplayAffinity", .addr = @intFromPtr(&thunkGetWindowDisplayAffinity) },
        .{ .name = "SetWindowDisplayAffinity", .addr = @intFromPtr(&thunkSetWindowDisplayAffinity) },
        .{ .name = "GetTouchInputInfo", .addr = @intFromPtr(&thunkGetTouchInputInfo) },
        .{ .name = "LoadCursorFromFileW", .addr = @intFromPtr(&thunkLoadCursorFromFileW) },
        .{ .name = "RegisterHotKey", .addr = @intFromPtr(&thunkRegisterHotKey) },
        .{ .name = "UnregisterHotKey", .addr = @intFromPtr(&thunkUnregisterHotKey) },
        .{ .name = "SendInput", .addr = @intFromPtr(&thunkSendInput) },

        // KERNEL32.dll
        .{ .name = "CopyFileA", .addr = @intFromPtr(&thunkCopyFileA) },
        .{ .name = "MoveFileW", .addr = @intFromPtr(&thunkMoveFileW) },
        .{ .name = "CreateSemaphoreA", .addr = @intFromPtr(&thunkCreateSemaphoreA) },
        .{ .name = "CreateWaitableTimerW", .addr = @intFromPtr(&thunkCreateWaitableTimerW) },
        .{ .name = "FlushViewOfFile", .addr = @intFromPtr(&thunkFlushViewOfFile) },
        .{ .name = "VirtualUnlock", .addr = @intFromPtr(&thunkVirtualUnlock) },
        .{ .name = "GetLargePageMinimum", .addr = @intFromPtr(&thunkGetLargePageMinimum) },
        .{ .name = "HeapSetInformation", .addr = @intFromPtr(&thunkHeapSetInformation) },
        .{ .name = "SetCriticalSectionSpinCount", .addr = @intFromPtr(&thunkSetCriticalSectionSpinCount) },
        .{ .name = "GetHandleInformation", .addr = @intFromPtr(&thunkGetHandleInformation) },
        .{ .name = "GetProcessHandleCount", .addr = @intFromPtr(&thunkGetProcessHandleCount) },
        .{ .name = "GetProcessTimes", .addr = @intFromPtr(&thunkGetProcessTimes) },
        .{ .name = "QueryFullProcessImageNameW", .addr = @intFromPtr(&thunkQueryFullProcessImageNameW) },
        .{ .name = "ReOpenFile", .addr = @intFromPtr(&thunkReOpenFile) },
        .{ .name = "GetDllDirectoryW", .addr = @intFromPtr(&thunkGetDllDirectoryW) },
        .{ .name = "GetConsoleWindow", .addr = @intFromPtr(&thunkGetConsoleWindow) },
        .{ .name = "GetConsoleScreenBufferInfo", .addr = @intFromPtr(&thunkGetConsoleScreenBufferInfo) },
        .{ .name = "SetConsoleScreenBufferSize", .addr = @intFromPtr(&thunkSetConsoleScreenBufferSize) },
        .{ .name = "SetConsoleTextAttribute", .addr = @intFromPtr(&thunkSetConsoleTextAttribute) },
        .{ .name = "SetConsoleTitleA", .addr = @intFromPtr(&thunkSetConsoleTitleA) },
        .{ .name = "SetConsoleWindowInfo", .addr = @intFromPtr(&thunkSetConsoleWindowInfo) },
        .{ .name = "WriteConsoleA", .addr = @intFromPtr(&thunkWriteConsoleA) },
        .{ .name = "ReadConsoleA", .addr = @intFromPtr(&thunkReadConsoleA) },
        .{ .name = "VerifyVersionInfoA", .addr = @intFromPtr(&thunkVerifyVersionInfoA) },
        .{ .name = "Process32FirstW", .addr = @intFromPtr(&thunkProcess32FirstW) },
        .{ .name = "Process32NextW", .addr = @intFromPtr(&thunkProcess32NextW) },
        .{ .name = "K32EnumProcessModules", .addr = @intFromPtr(&thunkK32EnumProcessModules) },
        .{ .name = "K32EnumProcessModulesEx", .addr = @intFromPtr(&thunkK32EnumProcessModulesEx) },
        .{ .name = "K32GetModuleFileNameExA", .addr = @intFromPtr(&thunkK32GetModuleFileNameExA) },
        .{ .name = "K32GetModuleFileNameExW", .addr = @intFromPtr(&thunkK32GetModuleFileNameExW) },
        .{ .name = "GetUserPreferredUILanguages", .addr = @intFromPtr(&thunkGetUserPreferredUILanguages) },
        .{ .name = "ResolveLocaleName", .addr = @intFromPtr(&thunkResolveLocaleName) },
        .{ .name = "GetUserGeoID", .addr = @intFromPtr(&thunkGetUserGeoID) },
        .{ .name = "GetGeoInfoW", .addr = @intFromPtr(&thunkGetGeoInfoW) },
        .{ .name = "GetCurrencyFormatEx", .addr = @intFromPtr(&thunkGetNumberOrCurrencyFormatEx) },
        .{ .name = "GetNumberFormatEx", .addr = @intFromPtr(&thunkGetNumberOrCurrencyFormatEx) },
        .{ .name = "GetProcessHeaps", .addr = @intFromPtr(&thunkGetProcessHeaps) },
        .{ .name = "CancelWaitableTimer", .addr = @intFromPtr(&thunkCancelWaitableTimer) },
        .{ .name = "CreateEventExA", .addr = @intFromPtr(&thunkCreateEventExA) },
        .{ .name = "FindFirstFileExA", .addr = @intFromPtr(&thunkFindFirstFileExA) },
        .{ .name = "GetProcessAffinityMask", .addr = @intFromPtr(&thunkGetProcessAffinityMask) },
        .{ .name = "GetThreadErrorMode", .addr = @intFromPtr(&thunkGetThreadErrorMode) },
        .{ .name = "GetDiskFreeSpaceA", .addr = @intFromPtr(&thunkGetDiskFreeSpaceA) },
        .{ .name = "GetDiskFreeSpaceW", .addr = @intFromPtr(&thunkGetDiskFreeSpaceW) },
        .{ .name = "GetDiskFreeSpaceExA", .addr = @intFromPtr(&thunkGetDiskFreeSpaceExA) },

        // ADVAPI32 / GDI32 / VCRUNTIME140
        .{ .name = "CryptGetUserKey", .addr = @intFromPtr(&thunkCryptGetUserKey) },
        .{ .name = "CryptSetHashParam", .addr = @intFromPtr(&thunkCryptSetHashParam) },
        .{ .name = "CryptSignHashW", .addr = @intFromPtr(&thunkCryptSignHashW) },
        .{ .name = "SetTextAlign", .addr = @intFromPtr(&thunkSetTextAlign) },
        .{ .name = "_set_purecall_handler", .addr = @intFromPtr(&thunkSetPurecallHandler) },

        // UCRT (api-ms-win-crt-*)
        .{ .name = "wcstombs_s", .addr = @intFromPtr(&thunkWcstombsS) },
        .{ .name = "wcscat_s", .addr = @intFromPtr(&thunkWcscatS) },
        .{ .name = "wcsncpy_s", .addr = @intFromPtr(&thunkWcsncpyS) },
        .{ .name = "_fstat64i32", .addr = @intFromPtr(&thunkFstat64i32) },
        .{ .name = "_ldclass", .addr = @intFromPtr(&thunkLdclass) },
        .{ .name = "strerror_s", .addr = @intFromPtr(&thunkStrerrorS) },
        .{ .name = "_get_timezone", .addr = @intFromPtr(&thunkGetTimezone) },
        .{ .name = "_get_dstbias", .addr = @intFromPtr(&thunkGetDstbias) },
        .{ .name = "_set_fmode", .addr = @intFromPtr(&thunkSetFmode) },
        .{ .name = "_get_stream_buffer_pointers", .addr = @intFromPtr(&thunkGetStreamBufferPointers) },
        .{ .name = "fgetpos", .addr = @intFromPtr(&thunkFgetpos) },
        .{ .name = "fsetpos", .addr = @intFromPtr(&thunkFsetpos) },
        .{ .name = "setbuf", .addr = @intFromPtr(&thunkSetbuf) },
        .{ .name = "_wfsopen", .addr = @intFromPtr(&thunkWfsopen) },
        .{ .name = "_register_thread_local_exe_atexit_callback", .addr = @intFromPtr(&thunkRegisterThreadLocalExeAtexitCallback) },
        .{ .name = "_wassert", .addr = @intFromPtr(&thunkWassert) },
        .{ .name = "_assert", .addr = @intFromPtr(&thunkAssert) },
        .{ .name = "_invoke_watson", .addr = @intFromPtr(&thunkInvokeWatson) },
        .{ .name = "terminate", .addr = @intFromPtr(&thunkTerminate) },
        .{ .name = "_wgetenv", .addr = @intFromPtr(&thunkWgetenv) },
        .{ .name = "_control87", .addr = @intFromPtr(&thunkControl87) },
        .{ .name = "_crt_at_quick_exit", .addr = @intFromPtr(&thunkCrtAtQuickExit) },
        .{ .name = "fgetwc", .addr = @intFromPtr(&thunkFgetwc) },
        .{ .name = "fputwc", .addr = @intFromPtr(&thunkFputwc) },
        .{ .name = "ungetwc", .addr = @intFromPtr(&thunkUngetwc) },
        .{ .name = "asctime", .addr = @intFromPtr(&thunkAsctime) },

        // MSVCP140.dll (Data exports)
        .{ .name = "?cerr@std@@3V?$basic_ostream@DU?$char_traits@D@std@@@1@A", .addr = @intFromPtr(&g_std_cerr) },
        .{ .name = "?_Raise_handler@std@@3P6AXAEBVexception@stdext@@@ZEA", .addr = @intFromPtr(&g_std_raise_handler) },
        .{ .name = "?id@?$codecvt@DDU_Mbstatet@@@std@@2V0locale@2@A", .addr = @intFromPtr(&g_locale_id_codecvt_c) },
        .{ .name = "?id@?$codecvt@_WDU_Mbstatet@@@std@@2V0locale@2@A", .addr = @intFromPtr(&g_locale_id_codecvt_w) },
        .{ .name = "?id@?$collate@D@std@@2V0locale@2@A", .addr = @intFromPtr(&g_locale_id_collate_c) },
        .{ .name = "?id@?$ctype@D@std@@2V0locale@2@A", .addr = @intFromPtr(&g_locale_id_ctype_c) },
        .{ .name = "?id@?$numpunct@D@std@@2V0locale@2@A", .addr = @intFromPtr(&g_locale_id_numpunct_c) },
        .{ .name = "?id@?$time_get@DV?$istreambuf_iterator@DU?$char_traits@D@std@@@std@@@std@@2V0locale@2@A", .addr = @intFromPtr(&g_locale_id_time_get_c) },
        .{ .name = "?id@?$time_put@DV?$ostreambuf_iterator@DU?$char_traits@D@std@@@std@@@std@@2V0locale@2@A", .addr = @intFromPtr(&g_locale_id_time_put_c) },

        // MSVCP140.dll (Locale, Facet, Lockit, Locinfo, Errors)
        .{ .name = "??0_Lockit@std@@QEAA@H@Z", .addr = @intFromPtr(&msvcpCtorThisArg) },
        .{ .name = "??1_Lockit@std@@QEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "??0_Locinfo@std@@QEAA@PEBD@Z", .addr = @intFromPtr(&msvcpCtorThisArg) },
        .{ .name = "??1_Locinfo@std@@QEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?_Getcoll@_Locinfo@std@@QEBA?AU_Collvec@@XZ", .addr = @intFromPtr(&msvcpSretZero) },
        .{ .name = "?_Getcvt@_Locinfo@std@@QEBA?AU_Cvtvec@@XZ", .addr = @intFromPtr(&msvcpSretZero) },
        .{ .name = "?_Getfalse@_Locinfo@std@@QEBAPEBDXZ", .addr = @intFromPtr(&msvcpLocinfoFalse) },
        .{ .name = "?_Gettrue@_Locinfo@std@@QEBAPEBDXZ", .addr = @intFromPtr(&msvcpLocinfoTrue) },
        .{ .name = "??Bid@locale@std@@QEAA_KXZ", .addr = @intFromPtr(&msvcpLocaleIdCast) },
        .{ .name = "??0facet@locale@std@@IEAA@_K@Z", .addr = @intFromPtr(&msvcpCtorThisArg) },
        .{ .name = "??1facet@locale@std@@MEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?_Incref@facet@locale@std@@UEAAXXZ", .addr = @intFromPtr(&facetIncref) },
        .{ .name = "?_Decref@facet@locale@std@@UEAAPEAV_Facet_base@3@XZ", .addr = @intFromPtr(&facetDecref) },
        .{ .name = "?classic@locale@std@@SAAEBV12@XZ", .addr = @intFromPtr(&msvcpClassicLocale) },
        .{ .name = "?_Init@locale@std@@CAPEAV_Locimp@12@_N@Z", .addr = @intFromPtr(&msvcpInitLocale) },
        .{ .name = "?_Getgloballocale@locale@std@@CAPEAV_Locimp@12@XZ", .addr = @intFromPtr(&msvcpGetGlobalLocale) },
        .{ .name = "?_Getcat@?$codecvt@DDU_Mbstatet@@@std@@SA_KPEAPEBVfacet@locale@2@PEBV42@@Z", .addr = @intFromPtr(&msvcpGetcatCodecvtC) },
        .{ .name = "?_Getcat@?$codecvt@_WDU_Mbstatet@@@std@@SA_KPEAPEBVfacet@locale@2@PEBV42@@Z", .addr = @intFromPtr(&msvcpGetcatCodecvtW) },
        .{ .name = "?_Getcat@?$ctype@D@std@@SA_KPEAPEBVfacet@locale@2@PEBV42@@Z", .addr = @intFromPtr(&msvcpGetcatCtypeC) },
        .{ .name = "?_Getcat@?$time_get@DV?$istreambuf_iterator@DU?$char_traits@D@std@@@std@@@std@@SA_KPEAPEBVfacet@locale@2@PEBV42@@Z", .addr = @intFromPtr(&msvcpGetcatTimeGetC) },
        .{ .name = "?_Getcat@?$time_put@DV?$ostreambuf_iterator@DU?$char_traits@D@std@@@std@@@std@@SA_KPEAPEBVfacet@locale@2@PEBV42@@Z", .addr = @intFromPtr(&msvcpGetcatTimePutC) },
        .{ .name = "?always_noconv@codecvt_base@std@@QEBA_NXZ", .addr = @intFromPtr(&msvcpAlwaysNoconv) },
        .{ .name = "?in@?$codecvt@DDU_Mbstatet@@@std@@QEBAHAEAU_Mbstatet@@PEBD1AEAPEBDPEAD3AEAPEAD@Z", .addr = @intFromPtr(&msvcpCodecvtNoconv) },
        .{ .name = "?out@?$codecvt@DDU_Mbstatet@@@std@@QEBAHAEAU_Mbstatet@@PEBD1AEAPEBDPEAD3AEAPEAD@Z", .addr = @intFromPtr(&msvcpCodecvtNoconv) },
        .{ .name = "?unshift@?$codecvt@DDU_Mbstatet@@@std@@QEBAHAEAU_Mbstatet@@PEAD1AEAPEAD@Z", .addr = @intFromPtr(&msvcpCodecvtUnshift) },
        .{ .name = "?in@?$codecvt@_WDU_Mbstatet@@@std@@QEBAHAEAU_Mbstatet@@PEBD1AEAPEBDPEA_W3AEAPEA_W@Z", .addr = @intFromPtr(&msvcpCodecvtWIn) },
        .{ .name = "?tolower@?$ctype@D@std@@QEBADD@Z", .addr = @intFromPtr(&msvcpCtypeTolowerChar) },
        .{ .name = "?tolower@?$ctype@D@std@@QEBAPEBDPEADPEBD@Z", .addr = @intFromPtr(&msvcpCtypeTolowerRange) },
        .{ .name = "?_Syserror_map@std@@YAPEBDH@Z", .addr = @intFromPtr(&msvcpSyserrorMap) },
        .{ .name = "?_Winerror_map@std@@YAHH@Z", .addr = @intFromPtr(&msvcpWinerrorMap) },
        .{ .name = "?_Throw_C_error@std@@YAXH@Z", .addr = @intFromPtr(&msvcpAbortArg) },
        .{ .name = "?_Throw_Cpp_error@std@@YAXH@Z", .addr = @intFromPtr(&msvcpAbortArg) },
        .{ .name = "?_Xbad_alloc@std@@YAXXZ", .addr = @intFromPtr(&msvcpAbort) },
        .{ .name = "?_Xbad_function_call@std@@YAXXZ", .addr = @intFromPtr(&msvcpAbort) },
        .{ .name = "?_Xout_of_range@std@@YAXPEBD@Z", .addr = @intFromPtr(&msvcpAbortArg) },
        .{ .name = "?_Xregex_error@std@@YAXW4error_type@regex_constants@1@@Z", .addr = @intFromPtr(&msvcpAbortArg) },
        .{ .name = "?_Fiopen@std@@YAPEAU_iobuf@@PEB_WHH@Z", .addr = @intFromPtr(&msvcpFiopenW) },

        // MSVCP140.dll (Streams: basic_streambuf, basic_ios, basic_ostream, basic_istream, basic_iostream, time_get/put)
        .{ .name = "??0?$basic_streambuf@DU?$char_traits@D@std@@@std@@IEAA@XZ", .addr = @intFromPtr(&msvcpCtorThis) },
        .{ .name = "??1?$basic_streambuf@DU?$char_traits@D@std@@@std@@UEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?_Init@?$basic_streambuf@DU?$char_traits@D@std@@@std@@IEAAXXZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?_Lock@?$basic_streambuf@DU?$char_traits@D@std@@@std@@UEAAXXZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?_Unlock@?$basic_streambuf@DU?$char_traits@D@std@@@std@@UEAAXXZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?_Gninc@?$basic_streambuf@DU?$char_traits@D@std@@@std@@IEAAPEADXZ", .addr = @intFromPtr(&msvcpRetZero) },
        .{ .name = "?_Pninc@?$basic_streambuf@DU?$char_traits@D@std@@@std@@IEAAPEADXZ", .addr = @intFromPtr(&msvcpRetZero) },
        .{ .name = "?getloc@?$basic_streambuf@DU?$char_traits@D@std@@@std@@QEBA?AVlocale@2@XZ", .addr = @intFromPtr(&msvcpSretLocale) },
        .{ .name = "?imbue@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAAXAEBVlocale@2@@Z", .addr = @intFromPtr(&msvcpVoidArg) },
        .{ .name = "?pbackfail@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAAHH@Z", .addr = @intFromPtr(&msvcpRetNeg1) },
        .{ .name = "?seekoff@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAA?AV?$fpos@U_Mbstatet@@@2@_JHH@Z", .addr = @intFromPtr(&msvcpSretZero) },
        .{ .name = "?seekpos@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAA?AV?$fpos@U_Mbstatet@@@2@V32@H@Z", .addr = @intFromPtr(&msvcpSretZero) },
        .{ .name = "?setbuf@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAAPEAV12@PEAD_J@Z", .addr = @intFromPtr(&msvcpRetThisArg2) },
        .{ .name = "?showmanyc@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAA_JXZ", .addr = @intFromPtr(&msvcpRetZero) },
        .{ .name = "?sputc@?$basic_streambuf@DU?$char_traits@D@std@@@std@@QEAAHD@Z", .addr = @intFromPtr(&msvcpStreambufSputc) },
        .{ .name = "?sputn@?$basic_streambuf@DU?$char_traits@D@std@@@std@@QEAA_JPEBD_J@Z", .addr = @intFromPtr(&msvcpStreambufSputn) },
        .{ .name = "?sync@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAAHXZ", .addr = @intFromPtr(&msvcpRetZero) },
        .{ .name = "?uflow@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAAHXZ", .addr = @intFromPtr(&msvcpRetNeg1) },
        .{ .name = "?underflow@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAAHXZ", .addr = @intFromPtr(&msvcpRetNeg1) },
        .{ .name = "?xsgetn@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAA_JPEAD_J@Z", .addr = @intFromPtr(&msvcpStreambufXsgetn) },
        .{ .name = "?xsputn@?$basic_streambuf@DU?$char_traits@D@std@@@std@@MEAA_JPEBD_J@Z", .addr = @intFromPtr(&msvcpStreambufSputn) },
        .{ .name = "??0?$basic_ios@DU?$char_traits@D@std@@@std@@IEAA@XZ", .addr = @intFromPtr(&msvcpCtorThis) },
        .{ .name = "??1?$basic_ios@DU?$char_traits@D@std@@@std@@UEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?clear@?$basic_ios@DU?$char_traits@D@std@@@std@@QEAAXH_N@Z", .addr = @intFromPtr(&msvcpVoidArg2) },
        .{ .name = "?setstate@?$basic_ios@DU?$char_traits@D@std@@@std@@QEAAXH_N@Z", .addr = @intFromPtr(&msvcpVoidArg2) },
        .{ .name = "?imbue@?$basic_ios@DU?$char_traits@D@std@@@std@@QEAA?AVlocale@2@AEBV32@@Z", .addr = @intFromPtr(&msvcpSretLocale) },
        .{ .name = "?getloc@ios_base@std@@QEBA?AVlocale@2@XZ", .addr = @intFromPtr(&msvcpSretLocale) },
        .{ .name = "??0?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAA@PEAV?$basic_streambuf@DU?$char_traits@D@std@@@1@_N@Z", .addr = @intFromPtr(&msvcpCtorThisArg2) },
        .{ .name = "??1?$basic_ostream@DU?$char_traits@D@std@@@std@@UEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "??_D?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAXXZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?_Osfx@?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAXXZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?flush@?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV12@XZ", .addr = @intFromPtr(&msvcpCtorThis) },
        .{ .name = "?write@?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV12@PEBD_J@Z", .addr = @intFromPtr(&msvcpRetThisArg2) },
        .{ .name = "?seekp@?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV12@V?$fpos@U_Mbstatet@@@2@@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "?tellp@?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAA?AV?$fpos@U_Mbstatet@@@2@XZ", .addr = @intFromPtr(&msvcpSretZero) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@H@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@I@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@_J@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@_K@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "??0?$basic_istream@DU?$char_traits@D@std@@@std@@QEAA@PEAV?$basic_streambuf@DU?$char_traits@D@std@@@1@_N@Z", .addr = @intFromPtr(&msvcpCtorThisArg2) },
        .{ .name = "??1?$basic_istream@DU?$char_traits@D@std@@@std@@UEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?_Ipfx@?$basic_istream@DU?$char_traits@D@std@@@std@@QEAA_N_N@Z", .addr = @intFromPtr(&msvcpIstreamIpfx) },
        .{ .name = "?gcount@?$basic_istream@DU?$char_traits@D@std@@@std@@QEBA_JXZ", .addr = @intFromPtr(&msvcpRetZero) },
        .{ .name = "?read@?$basic_istream@DU?$char_traits@D@std@@@std@@QEAAAEAV12@PEAD_J@Z", .addr = @intFromPtr(&msvcpRetThisArg2) },
        .{ .name = "?seekg@?$basic_istream@DU?$char_traits@D@std@@@std@@QEAAAEAV12@V?$fpos@U_Mbstatet@@@2@@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "?tellg@?$basic_istream@DU?$char_traits@D@std@@@std@@QEAA?AV?$fpos@U_Mbstatet@@@2@XZ", .addr = @intFromPtr(&msvcpSretZero) },
        .{ .name = "??5?$basic_istream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@AEAI@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "??0?$basic_iostream@DU?$char_traits@D@std@@@std@@QEAA@PEAV?$basic_streambuf@DU?$char_traits@D@std@@@1@@Z", .addr = @intFromPtr(&msvcpCtorThisArg) },
        .{ .name = "??1?$basic_iostream@DU?$char_traits@D@std@@@std@@UEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?get@?$time_get@DV?$istreambuf_iterator@DU?$char_traits@D@std@@@std@@@std@@QEBA?AV?$istreambuf_iterator@DU?$char_traits@D@std@@@2@V32@0AEAVios_base@2@AEAHPEAUtm@@PEBD4@Z", .addr = @intFromPtr(&msvcpTimeGetPut) },
        .{ .name = "?put@?$time_put@DV?$ostreambuf_iterator@DU?$char_traits@D@std@@@std@@@std@@QEBA?AV?$ostreambuf_iterator@DU?$char_traits@D@std@@@2@V32@AEAVios_base@2@DPEBUtm@@DD@Z", .addr = @intFromPtr(&msvcpTimeGetPut) },

        // MSVCP140.dll (call_once, exception_ptr, std::cout, numeric ostream, wide streams)
        .{ .name = "?cout@std@@3V?$basic_ostream@DU?$char_traits@D@std@@@1@A", .addr = @intFromPtr(&g_std_cout) },
        .{ .name = "?_Execute_once@std@@YAHAEAUonce_flag@1@P6AHPEAX1PEAPEAX@Z1@Z", .addr = @intFromPtr(&msvcpExecuteOnce) },
        .{ .name = "?_XGetLastError@std@@YAXXZ", .addr = @intFromPtr(&msvcpAbort) },
        .{ .name = "?__ExceptionPtrCreate@@YAXPEAX@Z", .addr = @intFromPtr(&msvcpExcPtrZero) },
        .{ .name = "?__ExceptionPtrDestroy@@YAXPEAX@Z", .addr = @intFromPtr(&msvcpExcPtrZero) },
        .{ .name = "?__ExceptionPtrCopy@@YAXPEAXPEBX@Z", .addr = @intFromPtr(&msvcpExcPtrCopy) },
        .{ .name = "?__ExceptionPtrAssign@@YAXPEAXPEBX@Z", .addr = @intFromPtr(&msvcpExcPtrCopy) },
        .{ .name = "?__ExceptionPtrCopyException@@YAXPEAXPEBX1@Z", .addr = @intFromPtr(&msvcpExcPtrCopyException) },
        .{ .name = "?__ExceptionPtrCurrentException@@YAXPEAX@Z", .addr = @intFromPtr(&msvcpExcPtrZero) },
        .{ .name = "?__ExceptionPtrRethrow@@YAXPEBX@Z", .addr = @intFromPtr(&msvcpAbortArg) },
        .{ .name = "?__ExceptionPtrToBool@@YA_NPEBX@Z", .addr = @intFromPtr(&msvcpExcPtrToBool) },
        .{ .name = "??4?$_Yarn@D@std@@QEAAAEAV01@PEBD@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@F@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@G@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@M@Z", .addr = @intFromPtr(&msvcpOstreamFloat) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@N@Z", .addr = @intFromPtr(&msvcpOstreamDouble) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@_N@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@P6AAEAV01@AEAV01@@Z@Z", .addr = @intFromPtr(&msvcpOstreamManip) },
        .{ .name = "??6?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV01@P6AAEAVios_base@1@AEAV21@@Z@Z", .addr = @intFromPtr(&msvcpOstreamManip) },
        .{ .name = "?put@?$basic_ostream@DU?$char_traits@D@std@@@std@@QEAAAEAV12@D@Z", .addr = @intFromPtr(&msvcpRetThisArg) },
        .{ .name = "?fill@?$basic_ios@DU?$char_traits@D@std@@@std@@QEAADD@Z", .addr = @intFromPtr(&msvcpIosFill) },
        .{ .name = "?widen@?$basic_ios@DU?$char_traits@D@std@@@std@@QEBADD@Z", .addr = @intFromPtr(&msvcpIosWiden) },
        .{ .name = "?setprecision@std@@YA?AU?$_Smanip@_J@1@_J@Z", .addr = @intFromPtr(&msvcpSretZero) },
        .{ .name = "?setw@std@@YA?AU?$_Smanip@_J@1@_J@Z", .addr = @intFromPtr(&msvcpSretZero) },
        .{ .name = "?uncaught_exception@std@@YA_NXZ", .addr = @intFromPtr(&msvcpUncaughtException) },
        .{ .name = "?_Locimp_Addfac@_Locimp@locale@std@@CAXPEAV123@PEAVfacet@23@_K@Z", .addr = @intFromPtr(&msvcpVoidArg2) },
        .{ .name = "?_New_Locimp@_Locimp@locale@std@@CAPEAV123@AEBV123@@Z", .addr = @intFromPtr(&msvcpGetGlobalLocale) },
        .{ .name = "??0?$basic_ios@_WU?$char_traits@_W@std@@@std@@IEAA@XZ", .addr = @intFromPtr(&msvcpCtorThis) },
        .{ .name = "??1?$basic_ios@_WU?$char_traits@_W@std@@@std@@UEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?setstate@?$basic_ios@_WU?$char_traits@_W@std@@@std@@QEAAXH_N@Z", .addr = @intFromPtr(&msvcpVoidArg2) },
        .{ .name = "??0?$basic_istream@_WU?$char_traits@_W@std@@@std@@QEAA@PEAV?$basic_streambuf@_WU?$char_traits@_W@std@@@1@_N@Z", .addr = @intFromPtr(&msvcpCtorThisArg2) },
        .{ .name = "??1?$basic_istream@_WU?$char_traits@_W@std@@@std@@UEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?read@?$basic_istream@_WU?$char_traits@_W@std@@@std@@QEAAAEAV12@PEA_W_J@Z", .addr = @intFromPtr(&msvcpRetThisArg2) },
        .{ .name = "?seekg@?$basic_istream@_WU?$char_traits@_W@std@@@std@@QEAAAEAV12@_JH@Z", .addr = @intFromPtr(&msvcpRetThisArg2) },
        .{ .name = "?tellg@?$basic_istream@_WU?$char_traits@_W@std@@@std@@QEAA?AV?$fpos@U_Mbstatet@@@2@XZ", .addr = @intFromPtr(&msvcpSretZero) },
        .{ .name = "??0?$basic_streambuf@_WU?$char_traits@_W@std@@@std@@IEAA@XZ", .addr = @intFromPtr(&msvcpCtorThis) },
        .{ .name = "??1?$basic_streambuf@_WU?$char_traits@_W@std@@@std@@UEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?_Init@?$basic_streambuf@_WU?$char_traits@_W@std@@@std@@IEAAXXZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?_Pninc@?$basic_streambuf@_WU?$char_traits@_W@std@@@std@@IEAAPEA_WXZ", .addr = @intFromPtr(&msvcpRetZero) },
        .{ .name = "?getloc@?$basic_streambuf@_WU?$char_traits@_W@std@@@std@@QEBA?AVlocale@2@XZ", .addr = @intFromPtr(&msvcpSretLocale) },
        .{ .name = "?showmanyc@?$basic_streambuf@_WU?$char_traits@_W@std@@@std@@MEAA_JXZ", .addr = @intFromPtr(&msvcpRetZero) },
        .{ .name = "?xsgetn@?$basic_streambuf@_WU?$char_traits@_W@std@@@std@@MEAA_JPEA_W_J@Z", .addr = @intFromPtr(&msvcpStreambufXsgetn) },
        .{ .name = "?xsputn@?$basic_streambuf@_WU?$char_traits@_W@std@@@std@@MEAA_JPEB_W_J@Z", .addr = @intFromPtr(&msvcpStreambufSputn) },
        .{ .name = "??0?$codecvt@_WDU_Mbstatet@@@std@@QEAA@_K@Z", .addr = @intFromPtr(&msvcpCtorThisArg) },
        .{ .name = "??1?$codecvt@_WDU_Mbstatet@@@std@@MEAA@XZ", .addr = @intFromPtr(&msvcpVoid) },
        .{ .name = "?out@?$codecvt@_WDU_Mbstatet@@@std@@QEBAHAEAU_Mbstatet@@PEB_W1AEAPEB_WPEAD3AEAPEAD@Z", .addr = @intFromPtr(&msvcpCodecvtWOut) },
        .{ .name = "?unshift@?$codecvt@_WDU_Mbstatet@@@std@@QEBAHAEAU_Mbstatet@@PEAD1AEAPEAD@Z", .addr = @intFromPtr(&msvcpCodecvtUnshift) },

        // Additional KERNEL32 / AVRT / ADVAPI32 / KTMW32 / CRT thunks
        .{ .name = "GetLogicalProcessorInformation", .addr = @intFromPtr(&thunkGetLogicalProcessorInformation) },
        .{ .name = "GetNumaHighestNodeNumber", .addr = @intFromPtr(&thunkGetNumaHighestNodeNumber) },
        .{ .name = "GetThreadTimes", .addr = @intFromPtr(&thunkGetThreadTimes) },
        .{ .name = "QueryDepthSList", .addr = @intFromPtr(&thunkQueryDepthSList) },
        .{ .name = "CreateTimerQueue", .addr = @intFromPtr(&thunkCreateTimerQueue) },
        .{ .name = "CreateTimerQueueTimer", .addr = @intFromPtr(&thunkCreateTimerQueueTimer) },
        .{ .name = "ChangeTimerQueueTimer", .addr = @intFromPtr(&thunkChangeTimerQueueTimer) },
        .{ .name = "DeleteTimerQueueTimer", .addr = @intFromPtr(&thunkDeleteTimerQueueTimer) },
        .{ .name = "DeleteTimerQueueEx", .addr = @intFromPtr(&thunkDeleteTimerQueueEx) },
        .{ .name = "CompareStringOrdinal", .addr = @intFromPtr(&thunkCompareStringOrdinal) },
        .{ .name = "HeapDestroy", .addr = @intFromPtr(&thunkHeapDestroy) },
        .{ .name = "HeapLock", .addr = @intFromPtr(&thunkHeapLock) },
        .{ .name = "HeapUnlock", .addr = @intFromPtr(&thunkHeapUnlock) },
        .{ .name = "SetThreadContext", .addr = @intFromPtr(&thunkSetThreadContext) },
        .{ .name = "VirtualProtectEx", .addr = @intFromPtr(&thunkVirtualProtectEx) },
        .{ .name = "ConvertSidToStringSidA", .addr = @intFromPtr(&thunkConvertSidToStringSidA) },
        .{ .name = "ConvertSidToStringSidW", .addr = @intFromPtr(&thunkConvertSidToStringSidW) },
        .{ .name = "IsWow64Process", .addr = @intFromPtr(&thunkIsWow64Process) },
        .{ .name = "HeapWalk", .addr = @intFromPtr(&thunkHeapWalk) },
        .{ .name = "_Mtx_init", .addr = @intFromPtr(&thunkMtxInit) },
        .{ .name = "_Mtx_init_in_situ", .addr = @intFromPtr(&thunkMtxInitInSitu) },
        .{ .name = "_Mtx_destroy", .addr = @intFromPtr(&thunkMtxDestroy) },
        .{ .name = "_Mtx_destroy_in_situ", .addr = @intFromPtr(&thunkMtxDestroyInSitu) },
        .{ .name = "_Mtx_lock", .addr = @intFromPtr(&thunkMtxLock) },
        .{ .name = "_Mtx_trylock", .addr = @intFromPtr(&thunkMtxTrylock) },
        .{ .name = "_Mtx_timedlock", .addr = @intFromPtr(&thunkMtxTimedlock) },
        .{ .name = "_Mtx_unlock", .addr = @intFromPtr(&thunkMtxUnlock) },
        .{ .name = "_Mtx_current_owns", .addr = @intFromPtr(&thunkMtxCurrentOwns) },
        .{ .name = "_Mtx_clear_owner", .addr = @intFromPtr(&thunkMtxClearOwner) },
        .{ .name = "_Mtx_reset_owner", .addr = @intFromPtr(&thunkMtxResetOwner) },
        .{ .name = "_Cnd_init", .addr = @intFromPtr(&thunkCndInit) },
        .{ .name = "_Cnd_init_in_situ", .addr = @intFromPtr(&thunkCndInitInSitu) },
        .{ .name = "_Cnd_destroy", .addr = @intFromPtr(&thunkCndDestroy) },
        .{ .name = "_Cnd_destroy_in_situ", .addr = @intFromPtr(&thunkCndDestroyInSitu) },
        .{ .name = "_Cnd_wait", .addr = @intFromPtr(&thunkCndWait) },
        .{ .name = "_Cnd_timedwait", .addr = @intFromPtr(&thunkCndTimedwait) },
        .{ .name = "_Cnd_signal", .addr = @intFromPtr(&thunkCndSignal) },
        .{ .name = "_Cnd_broadcast", .addr = @intFromPtr(&thunkCndBroadcast) },
        .{ .name = "_Cnd_register_at_thread_exit", .addr = @intFromPtr(&thunkCndRegisterAtThreadExit) },
        .{ .name = "_Cnd_unregister_at_thread_exit", .addr = @intFromPtr(&thunkCndUnregisterAtThreadExit) },
        .{ .name = "_Cnd_do_broadcast_at_thread_exit", .addr = @intFromPtr(&thunkCndDoBroadcastAtThreadExit) },
        .{ .name = "_Thrd_id", .addr = @intFromPtr(&thunkThrdId) },
        .{ .name = "_Thrd_hardware_concurrency", .addr = @intFromPtr(&thunkThrdHardwareConcurrency) },
        .{ .name = "_Thrd_sleep", .addr = @intFromPtr(&thunkThrdSleep) },
        .{ .name = "_Thrd_yield", .addr = @intFromPtr(&thunkThrdYield) },
        .{ .name = "_Xtime_get_ticks", .addr = @intFromPtr(&thunkXtimeGetTicks) },
        .{ .name = "_Query_perf_counter", .addr = @intFromPtr(&thunkQueryPerfCounter) },
        .{ .name = "_Query_perf_frequency", .addr = @intFromPtr(&thunkQueryPerfFrequency) },
        .{ .name = "GetQueuedCompletionStatusEx", .addr = @intFromPtr(&thunkGetQueuedCompletionStatusEx) },
        .{ .name = "lstrlenW", .addr = @intFromPtr(&thunkLstrlenW) },
        .{ .name = "AvSetMmThreadCharacteristicsA", .addr = @intFromPtr(&thunkAvSetMmThreadCharacteristicsA) },
        .{ .name = "AvSetMmThreadCharacteristicsW", .addr = @intFromPtr(&thunkAvSetMmThreadCharacteristicsW) },
        .{ .name = "AvSetMmThreadPriority", .addr = @intFromPtr(&thunkAvSetMmThreadPriority) },
        .{ .name = "AvRevertMmThreadCharacteristics", .addr = @intFromPtr(&thunkAvRevertMmThreadCharacteristics) },
        .{ .name = "SystemFunction036", .addr = @intFromPtr(&thunkSystemFunction036) },
        .{ .name = "RegCreateKeyTransactedW", .addr = @intFromPtr(&thunkRegCreateKeyTransactedW) },
        .{ .name = "CreateTransaction", .addr = @intFromPtr(&thunkCreateTransaction) },
        .{ .name = "CommitTransaction", .addr = @intFromPtr(&thunkCommitTransaction) },
        .{ .name = "_fpclass", .addr = @intFromPtr(&thunkFpclass) },
        .{ .name = "_clearfp", .addr = @intFromPtr(&thunkClearfp) },
        .{ .name = "_controlfp_s", .addr = @intFromPtr(&thunkControlfpS) },
        .{ .name = "strnlen", .addr = @intFromPtr(&thunkStrnlen) },
        .{ .name = "__telemetry_main_invoke_trigger", .addr = @intFromPtr(&thunkTelemetryNoop) },
        .{ .name = "__telemetry_main_return_trigger", .addr = @intFromPtr(&thunkTelemetryNoop) },
        .{ .name = "SearchPathW", .addr = @intFromPtr(&thunkSearchPathW) },
        .{ .name = "SearchPathA", .addr = @intFromPtr(&thunkSearchPathA) },
        .{ .name = "GetProcessIdOfThread", .addr = @intFromPtr(&thunkGetProcessIdOfThread) },
        .{ .name = "GetSystemWindowsDirectoryW", .addr = @intFromPtr(&thunkGetSystemWindowsDirectoryW) },
        .{ .name = "GetSystemWindowsDirectoryA", .addr = @intFromPtr(&thunkGetSystemWindowsDirectoryA) },
    };
}

fn searchRange(table: []const Entry, first_name: []const u8, last_name: []const u8, target: []const u8) ?usize {
    var in_range = false;
    for (table) |entry| {
        if (!in_range and std.mem.eql(u8, entry.name, first_name)) in_range = true;
        if (in_range) {
            if (std.mem.eql(u8, entry.name, target)) return entry.addr;
            if (std.mem.eql(u8, entry.name, last_name)) break;
        }
    }
    return null;
}

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    const table = buildTable();
    switch (domain) {
        .user_imm_uia => return searchRange(&table, "wsprintfW", "SendInput", func_name),
        .gdi_dwm => return if (std.mem.eql(u8, func_name, "SetTextAlign")) @intFromPtr(&thunkSetTextAlign) else null,
        .audio_mm => return searchRange(&table, "AvSetMmThreadCharacteristicsA", "AvRevertMmThreadCharacteristics", func_name),
        .crt => {
            if (searchRange(&table, "_set_purecall_handler", "?unshift@?$codecvt@_WDU_Mbstatet@@@std@@QEBAHAEAU_Mbstatet@@PEAD1AEAPEAD@Z", func_name)) |a| return a;
            if (searchRange(&table, "_Mtx_init", "_Query_perf_frequency", func_name)) |a| return a;
            if (searchRange(&table, "_fpclass", "__telemetry_main_return_trigger", func_name)) |a| return a;
            return null;
        },
        .ntdll => {
            if (std.mem.eql(u8, func_name, "strnlen")) return @intFromPtr(&thunkStrnlen);
            return null;
        },
        .kernel_advapi_sys => {
            if (searchRange(&table, "CopyFileA", "CryptSignHashW", func_name)) |a| return a;
            if (searchRange(&table, "GetLogicalProcessorInformation", "HeapWalk", func_name)) |a| return a;
            if (std.mem.eql(u8, func_name, "GetQueuedCompletionStatusEx") or std.mem.eql(u8, func_name, "lstrlenW")) return resolve(func_name);
            if (searchRange(&table, "SystemFunction036", "CommitTransaction", func_name)) |a| return a;
            if (searchRange(&table, "SearchPathW", "GetSystemWindowsDirectoryA", func_name)) |a| return a;
            return null;
        },
        else => return null,
    }
}

pub fn resolve(func_name: []const u8) ?usize {
    const table = buildTable();
    for (&table) |entry| {
        if (std.mem.eql(u8, entry.name, func_name)) return entry.addr;
    }
    return null;
}

fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

pub fn resolveOrdinal(dll_name: []const u8, ordinal: u16) ?usize {
    const stripped = if (std.mem.endsWith(u8, dll_name, ".dll") or std.mem.endsWith(u8, dll_name, ".DLL"))
        dll_name[0 .. dll_name.len - 4]
    else
        dll_name;
    if (asciiEqlIgnoreCase(stripped, "oleaut32")) {
        if (ordinal == 411) return @intFromPtr(&thunkSafeArrayCreateVector);
    }
    if (asciiEqlIgnoreCase(stripped, "wldap32")) {
        return switch (ordinal) {
            200 => @intFromPtr(&thunkLdapReturnNull), // ldap_initW
            60, 79, 143, 211, 301 => @intFromPtr(&thunkLdapUnavailable),
            else => @intFromPtr(&thunkLdapUnavailable),
        };
    }
    return null;
}

test "msvcp_win32_thunks wsprintfW, CopyFileA, MSVCP140, domain coverage, and ordinal resolution" {
    // wsprintfW formatting test
    const fmt_w = [_:0]u16{ '%', 's', '\\', 'B', 'i', 'n', '_', '%', 'd', '_', '%', '0', '4', 'X', 0 };
    const sub_w = [_:0]u16{ 'F', 'S', 'D', 0 };
    var out_w: [64]u16 = @splat(0);
    const n = thunkWsprintfW(&out_w, &fmt_w, @intFromPtr(&sub_w), 42, 0xAB, 0, 0, 0, 0, 0);
    try std.testing.expectEqual(@as(i32, 15), n); // "FSD\Bin_42_00AB"
    try std.testing.expectEqual(@as(u16, 'F'), out_w[0]);
    try std.testing.expectEqual(@as(u16, 'B'), out_w[14]);
    try std.testing.expectEqual(@as(u16, 0), out_w[15]);

    // SafeArrayCreateVector ordinal #411 & WLDAP32 ordinals
    try std.testing.expectEqual(@intFromPtr(&thunkSafeArrayCreateVector), resolveOrdinal("OLEAUT32.dll", 411).?);
    try std.testing.expect(resolveOrdinal("WLDAP32.dll", 200) != null);
    try std.testing.expect(resolveOrdinal("WLDAP32.dll", 301) != null);

    // Table lookup & per-domain reachability completeness
    const table = buildTable();
    const all_domains = [_]dll_domain.DllDomain{
        .ntdll, .kernel_advapi_sys, .user_imm_uia, .gdi_dwm, .crt, .audio_mm,
    };
    for (&table) |e| {
        try std.testing.expectEqual(e.addr, resolve(e.name).?);
        var domain_hit = false;
        for (all_domains) |d| {
            if (resolveForDomain(d, e.name)) |addr| {
                try std.testing.expectEqual(e.addr, addr);
                domain_hit = true;
                break;
            }
        }
        try std.testing.expect(domain_hit);
    }
}
