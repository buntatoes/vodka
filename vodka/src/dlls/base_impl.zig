// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 4: Shared clean-room Win32 base helpers used by both kernelbase.dll and kernel32.dll.

const std = @import("std");

pub const BOOL = i32;
pub const DWORD = u32;
pub const WCHAR = u16;
pub const CP_UTF8: u32 = 65001;
pub const CP_ACP: u32 = 0;

pub const ERROR_SUCCESS: DWORD = 0;
pub const ERROR_INVALID_PARAMETER: DWORD = 87;
pub const ERROR_INSUFFICIENT_BUFFER: DWORD = 122;

threadlocal var tls_last_error: DWORD = ERROR_SUCCESS;
var g_tick_counter = std.atomic.Value(usize).init(1000);

pub fn getLastError() DWORD {
    return tls_last_error;
}

pub fn setLastError(err: DWORD) void {
    tls_last_error = err;
}

pub fn getVersion() DWORD {
    return (19045 << 16) | 10;
}

pub fn getTickCount64() u64 {
    return g_tick_counter.fetchAdd(1, .monotonic);
}

pub fn getTickCount() DWORD {
    return @truncate(getTickCount64());
}

pub fn strlenA(s: ?[*:0]const u8) i32 {
    const ptr = s orelse return 0;
    var i: usize = 0;
    while (ptr[i] != 0) : (i += 1) {}
    return @intCast(i);
}

pub fn strlenW(s: ?[*:0]const WCHAR) i32 {
    const ptr = s orelse return 0;
    var i: usize = 0;
    while (ptr[i] != 0) : (i += 1) {}
    return @intCast(i);
}

pub fn strcmpA(a: [*:0]const u8, b: [*:0]const u8) i32 {
    var i: usize = 0;
    while (a[i] != 0 and a[i] == b[i]) : (i += 1) {}
    return @as(i32, a[i]) - @as(i32, b[i]);
}

pub fn strcmpW(a: [*:0]const WCHAR, b: [*:0]const WCHAR) i32 {
    var i: usize = 0;
    while (a[i] != 0 and a[i] == b[i]) : (i += 1) {}
    return @as(i32, a[i]) - @as(i32, b[i]);
}

pub fn multiByteToWideChar(
    code_page: u32,
    src_ptr: ?[*]const u8,
    src_len_in: i32,
    dst_ptr: ?[*]WCHAR,
    dst_cap_in: i32,
) i32 {
    const src = src_ptr orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    if (dst_cap_in < 0) {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }

    var src_len: usize = 0;
    if (src_len_in < 0) {
        while (src[src_len] != 0) : (src_len += 1) {}
        src_len += 1;
    } else {
        src_len = @intCast(src_len_in);
    }

    const dst_cap: usize = @intCast(dst_cap_in);
    var out_count: usize = 0;
    var i: usize = 0;

    if (code_page == CP_UTF8 or code_page == CP_ACP) {
        while (i < src_len) {
            const b0 = src[i];
            var cp: u21 = 0xFFFD;
            if (b0 < 0x80) {
                cp = b0;
                i += 1;
            } else if ((b0 & 0xE0) == 0xC0 and i + 1 < src_len) {
                cp = (@as(u21, b0 & 0x1F) << 6) | @as(u21, src[i + 1] & 0x3F);
                i += 2;
            } else if ((b0 & 0xF0) == 0xE0 and i + 2 < src_len) {
                cp = (@as(u21, b0 & 0x0F) << 12) | (@as(u21, src[i + 1] & 0x3F) << 6) | @as(u21, src[i + 2] & 0x3F);
                i += 3;
            } else if ((b0 & 0xF8) == 0xF0 and i + 3 < src_len) {
                cp = (@as(u21, b0 & 0x07) << 18) | (@as(u21, src[i + 1] & 0x3F) << 12) |
                    (@as(u21, src[i + 2] & 0x3F) << 6) | @as(u21, src[i + 3] & 0x3F);
                i += 4;
            } else {
                cp = b0;
                i += 1;
            }

            if (cp <= 0xFFFF) {
                if (dst_cap > 0) {
                    if (out_count >= dst_cap) {
                        setLastError(ERROR_INSUFFICIENT_BUFFER);
                        return 0;
                    }
                    dst_ptr.?[out_count] = @intCast(cp);
                }
                out_count += 1;
            } else {
                const adj = cp - 0x10000;
                if (dst_cap > 0) {
                    if (out_count + 2 > dst_cap) {
                        setLastError(ERROR_INSUFFICIENT_BUFFER);
                        return 0;
                    }
                    dst_ptr.?[out_count] = @intCast(0xD800 | (adj >> 10));
                    dst_ptr.?[out_count + 1] = @intCast(0xDC00 | (adj & 0x3FF));
                }
                out_count += 2;
            }
        }
    } else {
        while (i < src_len) : (i += 1) {
            if (dst_cap > 0) {
                if (out_count >= dst_cap) {
                    setLastError(ERROR_INSUFFICIENT_BUFFER);
                    return 0;
                }
                dst_ptr.?[out_count] = src[i];
            }
            out_count += 1;
        }
    }
    return @intCast(out_count);
}

pub fn wideCharToMultiByte(
    src_ptr: ?[*]const WCHAR,
    src_len_in: i32,
    dst_ptr: ?[*]u8,
    dst_cap_in: i32,
) i32 {
    const src = src_ptr orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    if (dst_cap_in < 0) {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }

    var src_len: usize = 0;
    if (src_len_in < 0) {
        while (src[src_len] != 0) : (src_len += 1) {}
        src_len += 1;
    } else {
        src_len = @intCast(src_len_in);
    }

    const dst_cap: usize = @intCast(dst_cap_in);
    var out_count: usize = 0;
    var i: usize = 0;

    while (i < src_len) {
        var cp: u21 = src[i];
        i += 1;
        if (cp >= 0xD800 and cp <= 0xDBFF and i < src_len) {
            const lo = src[i];
            if (lo >= 0xDC00 and lo <= 0xDFFF) {
                cp = 0x10000 + (((cp - 0xD800) << 10) | (lo - 0xDC00));
                i += 1;
            }
        }

        var enc: [4]u8 = undefined;
        var enc_len: usize = 0;
        if (cp < 0x80) {
            enc[0] = @intCast(cp);
            enc_len = 1;
        } else if (cp < 0x800) {
            enc[0] = @intCast(0xC0 | (cp >> 6));
            enc[1] = @intCast(0x80 | (cp & 0x3F));
            enc_len = 2;
        } else if (cp < 0x10000) {
            enc[0] = @intCast(0xE0 | (cp >> 12));
            enc[1] = @intCast(0x80 | ((cp >> 6) & 0x3F));
            enc[2] = @intCast(0x80 | (cp & 0x3F));
            enc_len = 3;
        } else {
            enc[0] = @intCast(0xF0 | (cp >> 18));
            enc[1] = @intCast(0x80 | ((cp >> 12) & 0x3F));
            enc[2] = @intCast(0x80 | ((cp >> 6) & 0x3F));
            enc[3] = @intCast(0x80 | (cp & 0x3F));
            enc_len = 4;
        }

        if (dst_cap > 0) {
            if (out_count + enc_len > dst_cap) {
                setLastError(ERROR_INSUFFICIENT_BUFFER);
                return 0;
            }
            for (0..enc_len) |k| dst_ptr.?[out_count + k] = enc[k];
        }
        out_count += enc_len;
    }
    return @intCast(out_count);
}
