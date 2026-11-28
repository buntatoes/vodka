// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Phase 2: Vodka native Windows PE ntdll.dll (cross-compiled to x86_64, i386, aarch64 Windows PE).
// Clean-room Apache-2.0 implementation of NT runtime library (Rtl*, Nt*, Zw*, Tp*, Ldr*).

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const nt = @import("core/nt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const NTSTATUS = nt.NTSTATUS;
pub const BOOL = nt.BOOL;
pub const BOOLEAN = nt.BOOLEAN;
pub const DWORD = nt.DWORD;
pub const WORD = nt.WORD;
pub const WCHAR = nt.WCHAR;
pub const LONG = nt.LONG;
pub const ULONG = nt.ULONG;
pub const PVOID = nt.PVOID;
pub const HANDLE = nt.HANDLE;
pub const SIZE_T = nt.SIZE_T;

pub const STATUS_SUCCESS = nt.STATUS_SUCCESS;
pub const STATUS_INVALID_HANDLE = nt.STATUS_INVALID_HANDLE;
pub const STATUS_INVALID_PARAMETER = nt.STATUS_INVALID_PARAMETER;
pub const STATUS_NO_MEMORY = nt.STATUS_NO_MEMORY;
pub const STATUS_ACCESS_DENIED = nt.STATUS_ACCESS_DENIED;
pub const STATUS_BUFFER_TOO_SMALL = nt.STATUS_BUFFER_TOO_SMALL;
pub const STATUS_OBJECT_NAME_NOT_FOUND = nt.STATUS_OBJECT_NAME_NOT_FOUND;
pub const STATUS_OBJECT_NAME_COLLISION = nt.STATUS_OBJECT_NAME_COLLISION;
pub const STATUS_NOT_IMPLEMENTED = nt.STATUS_NOT_IMPLEMENTED;
pub const STATUS_ACCESS_VIOLATION = nt.STATUS_ACCESS_VIOLATION;

pub const ERROR_SUCCESS = nt.ERROR_SUCCESS;
pub const ERROR_FILE_NOT_FOUND = nt.ERROR_FILE_NOT_FOUND;
pub const ERROR_ACCESS_DENIED = nt.ERROR_ACCESS_DENIED;
pub const ERROR_INVALID_HANDLE = nt.ERROR_INVALID_HANDLE;
pub const ERROR_NOT_ENOUGH_MEMORY = nt.ERROR_NOT_ENOUGH_MEMORY;
pub const ERROR_INVALID_PARAMETER = nt.ERROR_INVALID_PARAMETER;
pub const ERROR_CALL_NOT_IMPLEMENTED = nt.ERROR_CALL_NOT_IMPLEMENTED;
pub const ERROR_INSUFFICIENT_BUFFER = nt.ERROR_INSUFFICIENT_BUFFER;
pub const ERROR_ALREADY_EXISTS = nt.ERROR_ALREADY_EXISTS;
pub const ERROR_NOACCESS = nt.ERROR_NOACCESS;
pub const ERROR_MR_MID_NOT_FOUND = nt.ERROR_MR_MID_NOT_FOUND;

pub const UnicodeString = nt.UnicodeString;
pub const AnsiString = nt.AnsiString;
pub const RtlOsVersionInfoW = nt.RtlOsVersionInfoW;
pub const RtlOsVersionInfoExW = nt.RtlOsVersionInfoExW;
pub const SRWLOCK = nt.SRWLOCK;
pub const CONDITION_VARIABLE = nt.CONDITION_VARIABLE;
pub const RTL_CRITICAL_SECTION = nt.RTL_CRITICAL_SECTION;
pub const INIT_ONCE = nt.INIT_ONCE;
pub const RTL_BITMAP = nt.RTL_BITMAP;
pub const TIME_FIELDS = nt.TIME_FIELDS;
pub const CONTEXT = nt.CONTEXT;
pub const EXCEPTION_RECORD = nt.EXCEPTION_RECORD;
pub const MEMORY_BASIC_INFORMATION = nt.MEMORY_BASIC_INFORMATION;
pub const PEB = nt.PEB;

pub const SYSTEM_BASIC_INFORMATION = extern struct {
    reserved: ULONG,
    timer_resolution: ULONG,
    page_size: ULONG,
    number_of_physical_pages: ULONG,
    lowest_physical_page_number: ULONG,
    highest_physical_page_number: ULONG,
    allocation_granularity: ULONG,
    minimum_user_mode_address: usize,
    maximum_user_mode_address: usize,
    active_processors_affinity_mask: usize,
    number_of_processors: u8,
};

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

var g_loader_lock = std.atomic.Value(u32).init(0);
var g_tick_counter = std.atomic.Value(u32).init(1000);

fn ntTimeoutToMs(timeout_nt: ?*const i64) DWORD {
    const tp = timeout_nt orelse return nt.INFINITE;
    if (tp.* == 0) return 0;
    if (tp.* < 0) {
        const rel_100ns: u64 = @intCast(-tp.*);
        const ms: u64 = rel_100ns / 10_000;
        const clamped: u64 = @min(ms, @as(u64, std.math.maxInt(u32) - 1));
        return @intCast(clamped);
    }
    return 1;
}

// ============================================================================
// Entry & Core Runtime Exports
// ============================================================================

pub export fn DllMain(_: PVOID, _: u32, _: PVOID) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn VodkaGetRuntimeVersion() callconv(win_cc) [*:0]const u8 {
    return "Vodka 0.1";
}

// ============================================================================
// String & Memory Exports
// ============================================================================

pub export fn RtlInitUnicodeString(dest: *UnicodeString, source: ?[*:0]const WCHAR) callconv(win_cc) void {
    if (source) |src| {
        var len: usize = 0;
        while (src[len] != 0 and len < 32766) : (len += 1) {}
        dest.length = @intCast(len * 2);
        dest.maximum_length = @intCast((len + 1) * 2);
        dest.buffer = @constCast(src);
    } else {
        dest.length = 0;
        dest.maximum_length = 0;
        dest.buffer = null;
    }
}

pub export fn RtlInitUnicodeStringEx(dest: *UnicodeString, source: ?[*:0]const WCHAR) callconv(win_cc) NTSTATUS {
    if (source) |src| {
        var len: usize = 0;
        while (src[len] != 0) : (len += 1) {
            if (len >= 32766) return nt.STATUS_NAME_TOO_LONG;
        }
        dest.length = @intCast(len * 2);
        dest.maximum_length = @intCast((len + 1) * 2);
        dest.buffer = @constCast(src);
    } else {
        dest.length = 0;
        dest.maximum_length = 0;
        dest.buffer = null;
    }
    return STATUS_SUCCESS;
}

pub export fn RtlInitAnsiString(dest: *AnsiString, source: ?[*:0]const u8) callconv(win_cc) void {
    if (source) |src| {
        var len: usize = 0;
        while (src[len] != 0 and len < 65534) : (len += 1) {}
        dest.length = @intCast(len);
        dest.maximum_length = @intCast(len + 1);
        dest.buffer = @constCast(src);
    } else {
        dest.length = 0;
        dest.maximum_length = 0;
        dest.buffer = null;
    }
}

pub export fn RtlUpcaseUnicodeChar(ch: WCHAR) callconv(win_cc) WCHAR {
    return nt.upcaseChar(ch);
}

pub export fn RtlDowncaseUnicodeChar(ch: WCHAR) callconv(win_cc) WCHAR {
    return nt.downcaseChar(ch);
}

pub export fn RtlEqualUnicodeString(a: *const UnicodeString, b: *const UnicodeString, case_insensitive: u8) callconv(win_cc) u8 {
    if (a.length != b.length) return 0;
    const count = a.length / 2;
    if (count == 0) return 1;
    const ba = a.buffer orelse return 0;
    const bb = b.buffer orelse return 0;
    for (0..count) |i| {
        const ca = if (case_insensitive != 0) nt.downcaseChar(ba[i]) else ba[i];
        const cb = if (case_insensitive != 0) nt.downcaseChar(bb[i]) else bb[i];
        if (ca != cb) return 0;
    }
    return 1;
}

pub export fn RtlCompareUnicodeString(a: *const UnicodeString, b: *const UnicodeString, case_insensitive: u8) callconv(win_cc) LONG {
    const la: usize = a.length / 2;
    const lb: usize = b.length / 2;
    const min_len: usize = @min(la, lb);
    if (min_len > 0) {
        const ba = a.buffer orelse return -1;
        const bb = b.buffer orelse return 1;
        for (0..min_len) |i| {
            const ca = if (case_insensitive != 0) nt.upcaseChar(ba[i]) else ba[i];
            const cb = if (case_insensitive != 0) nt.upcaseChar(bb[i]) else bb[i];
            if (ca != cb) return @as(LONG, ca) - @as(LONG, cb);
        }
    }
    if (la < lb) return -1;
    if (la > lb) return 1;
    return 0;
}

pub export fn RtlPrefixUnicodeString(prefix: *const UnicodeString, str: *const UnicodeString, case_insensitive: u8) callconv(win_cc) BOOLEAN {
    if (prefix.length > str.length) return 0;
    const count = prefix.length / 2;
    if (count == 0) return 1;
    const bp = prefix.buffer orelse return 0;
    const bs = str.buffer orelse return 0;
    for (0..count) |i| {
        const cp = if (case_insensitive != 0) nt.upcaseChar(bp[i]) else bp[i];
        const cs = if (case_insensitive != 0) nt.upcaseChar(bs[i]) else bs[i];
        if (cp != cs) return 0;
    }
    return 1;
}

pub export fn RtlAppendUnicodeStringToString(dest: *UnicodeString, src: *const UnicodeString) callconv(win_cc) NTSTATUS {
    if (src.length == 0) return STATUS_SUCCESS;
    if (@as(u32, dest.length) + @as(u32, src.length) > dest.maximum_length) return STATUS_BUFFER_TOO_SMALL;
    const bd = dest.buffer orelse return STATUS_INVALID_PARAMETER;
    const bs = src.buffer orelse return STATUS_INVALID_PARAMETER;
    const d_chars: usize = dest.length / 2;
    const s_chars: usize = src.length / 2;
    for (0..s_chars) |i| bd[d_chars + i] = bs[i];
    dest.length += src.length;
    if (@as(u32, dest.length) + 2 <= dest.maximum_length) bd[d_chars + s_chars] = 0;
    return STATUS_SUCCESS;
}

pub export fn RtlAppendUnicodeToString(dest: *UnicodeString, src_opt: ?[*:0]const WCHAR) callconv(win_cc) NTSTATUS {
    const src = src_opt orelse return STATUS_SUCCESS;
    var us: UnicodeString = undefined;
    RtlInitUnicodeString(&us, src);
    return RtlAppendUnicodeStringToString(dest, &us);
}

pub export fn RtlCopyUnicodeString(dest: *UnicodeString, src_opt: ?*const UnicodeString) callconv(win_cc) void {
    const src = src_opt orelse {
        dest.length = 0;
        return;
    };
    const bd = dest.buffer orelse {
        dest.length = 0;
        return;
    };
    const bs = src.buffer orelse {
        dest.length = 0;
        return;
    };
    const copy_bytes: usize = @min(dest.maximum_length, src.length);
    const copy_chars = copy_bytes / 2;
    for (0..copy_chars) |i| bd[i] = bs[i];
    dest.length = @intCast(copy_chars * 2);
    if (@as(u32, dest.length) + 2 <= dest.maximum_length) bd[copy_chars] = 0;
}

pub export fn RtlUpcaseUnicodeString(dest: *UnicodeString, src: *const UnicodeString, alloc_dest: BOOLEAN) callconv(win_cc) NTSTATUS {
    const count: usize = src.length / 2;
    if (alloc_dest != 0) {
        const bytes: usize = (count + 1) * 2;
        const mem = nt.allocateHeap(nt.getProcessHeap(), nt.HEAP_ZERO_MEMORY, bytes) orelse return STATUS_NO_MEMORY;
        dest.buffer = @ptrCast(@alignCast(mem));
        dest.maximum_length = @intCast(bytes);
    }
    if (dest.maximum_length < src.length) return STATUS_BUFFER_TOO_SMALL;
    const bd = dest.buffer orelse return STATUS_INVALID_PARAMETER;
    const bs = src.buffer orelse {
        dest.length = 0;
        return STATUS_SUCCESS;
    };
    for (0..count) |i| bd[i] = nt.upcaseChar(bs[i]);
    dest.length = src.length;
    if (@as(u32, dest.length) + 2 <= dest.maximum_length) bd[count] = 0;
    return STATUS_SUCCESS;
}

pub export fn RtlDowncaseUnicodeString(dest: *UnicodeString, src: *const UnicodeString, alloc_dest: BOOLEAN) callconv(win_cc) NTSTATUS {
    const count: usize = src.length / 2;
    if (alloc_dest != 0) {
        const bytes: usize = (count + 1) * 2;
        const mem = nt.allocateHeap(nt.getProcessHeap(), nt.HEAP_ZERO_MEMORY, bytes) orelse return STATUS_NO_MEMORY;
        dest.buffer = @ptrCast(@alignCast(mem));
        dest.maximum_length = @intCast(bytes);
    }
    if (dest.maximum_length < src.length) return STATUS_BUFFER_TOO_SMALL;
    const bd = dest.buffer orelse return STATUS_INVALID_PARAMETER;
    const bs = src.buffer orelse {
        dest.length = 0;
        return STATUS_SUCCESS;
    };
    for (0..count) |i| bd[i] = nt.downcaseChar(bs[i]);
    dest.length = src.length;
    if (@as(u32, dest.length) + 2 <= dest.maximum_length) bd[count] = 0;
    return STATUS_SUCCESS;
}

pub export fn RtlHashUnicodeString(str: *const UnicodeString, case_insensitive: BOOLEAN, hash_alg: ULONG, hash_out: *ULONG) callconv(win_cc) NTSTATUS {
    if (hash_alg > 1) return STATUS_INVALID_PARAMETER;
    var h: u32 = 0;
    const count: usize = str.length / 2;
    if (str.buffer) |buf| {
        for (0..count) |i| {
            const ch: u32 = if (case_insensitive != 0) nt.upcaseChar(buf[i]) else buf[i];
            h = h *% 65599 +% ch;
        }
    }
    hash_out.* = h;
    return STATUS_SUCCESS;
}

pub export fn RtlFreeUnicodeString(str: *UnicodeString) callconv(win_cc) void {
    if (str.buffer) |buf| {
        _ = nt.freeHeap(nt.getProcessHeap(), 0, @ptrCast(buf));
    }
    str.buffer = null;
    str.length = 0;
    str.maximum_length = 0;
}

pub export fn RtlFreeAnsiString(str: *AnsiString) callconv(win_cc) void {
    if (str.buffer) |buf| {
        _ = nt.freeHeap(nt.getProcessHeap(), 0, @ptrCast(buf));
    }
    str.buffer = null;
    str.length = 0;
    str.maximum_length = 0;
}

pub export fn RtlAnsiStringToUnicodeString(dest: *UnicodeString, src: *const AnsiString, alloc_dest: BOOLEAN) callconv(win_cc) NTSTATUS {
    const count: usize = src.length;
    const bytes_needed: usize = (count + 1) * 2;
    if (alloc_dest != 0) {
        const mem = nt.allocateHeap(nt.getProcessHeap(), nt.HEAP_ZERO_MEMORY, bytes_needed) orelse return STATUS_NO_MEMORY;
        dest.buffer = @ptrCast(@alignCast(mem));
        dest.maximum_length = @intCast(bytes_needed);
    }
    if (dest.maximum_length < count * 2) return nt.STATUS_BUFFER_OVERFLOW;
    const bd = dest.buffer orelse return STATUS_INVALID_PARAMETER;
    if (src.buffer) |bs| {
        for (0..count) |i| bd[i] = bs[i];
    }
    dest.length = @intCast(count * 2);
    if (@as(u32, dest.length) + 2 <= dest.maximum_length) bd[count] = 0;
    return STATUS_SUCCESS;
}

pub export fn RtlUnicodeStringToAnsiString(dest: *AnsiString, src: *const UnicodeString, alloc_dest: BOOLEAN) callconv(win_cc) NTSTATUS {
    const count: usize = src.length / 2;
    const bytes_needed: usize = count + 1;
    if (alloc_dest != 0) {
        const mem = nt.allocateHeap(nt.getProcessHeap(), nt.HEAP_ZERO_MEMORY, bytes_needed) orelse return STATUS_NO_MEMORY;
        dest.buffer = @ptrCast(mem);
        dest.maximum_length = @intCast(bytes_needed);
    }
    if (dest.maximum_length < count) return nt.STATUS_BUFFER_OVERFLOW;
    const bd = dest.buffer orelse return STATUS_INVALID_PARAMETER;
    if (src.buffer) |bs| {
        for (0..count) |i| bd[i] = if (bs[i] < 0x80) @truncate(bs[i]) else '?';
    }
    dest.length = @intCast(count);
    if (@as(u32, dest.length) + 1 <= dest.maximum_length) bd[count] = 0;
    return STATUS_SUCCESS;
}

pub export fn RtlUTF8ToUnicodeN(
    dst_opt: ?[*]WCHAR,
    dst_max_bytes: ULONG,
    actual_bytes: *ULONG,
    src_opt: ?[*]const u8,
    src_bytes: ULONG,
) callconv(win_cc) NTSTATUS {
    const src = src_opt orelse return STATUS_INVALID_PARAMETER;
    const max_chars: usize = dst_max_bytes / 2;
    var out_chars: usize = 0;
    var i: usize = 0;
    var overflow = false;

    while (i < src_bytes) {
        const b0 = src[i];
        var cp: u21 = 0xFFFD;
        if (b0 < 0x80) {
            cp = b0;
            i += 1;
        } else if ((b0 & 0xE0) == 0xC0 and i + 1 < src_bytes) {
            cp = (@as(u21, b0 & 0x1F) << 6) | @as(u21, src[i + 1] & 0x3F);
            i += 2;
        } else if ((b0 & 0xF0) == 0xE0 and i + 2 < src_bytes) {
            cp = (@as(u21, b0 & 0x0F) << 12) | (@as(u21, src[i + 1] & 0x3F) << 6) | @as(u21, src[i + 2] & 0x3F);
            i += 3;
        } else if ((b0 & 0xF8) == 0xF0 and i + 3 < src_bytes) {
            cp = (@as(u21, b0 & 0x07) << 18) | (@as(u21, src[i + 1] & 0x3F) << 12) |
                (@as(u21, src[i + 2] & 0x3F) << 6) | @as(u21, src[i + 3] & 0x3F);
            i += 4;
        } else {
            i += 1;
        }

        if (cp <= 0xFFFF) {
            if (dst_opt) |dst| {
                if (out_chars < max_chars) dst[out_chars] = @intCast(cp) else overflow = true;
            }
            out_chars += 1;
        } else {
            const adj = cp - 0x10000;
            if (dst_opt) |dst| {
                if (out_chars + 2 <= max_chars) {
                    dst[out_chars] = @intCast(0xD800 | (adj >> 10));
                    dst[out_chars + 1] = @intCast(0xDC00 | (adj & 0x3FF));
                } else {
                    overflow = true;
                }
            }
            out_chars += 2;
        }
    }
    actual_bytes.* = @intCast(out_chars * 2);
    return if (overflow) nt.STATUS_BUFFER_OVERFLOW else STATUS_SUCCESS;
}

pub export fn RtlUnicodeToUTF8N(
    dst_opt: ?[*]u8,
    dst_max_bytes: ULONG,
    actual_bytes: *ULONG,
    src_opt: ?[*]const WCHAR,
    src_bytes: ULONG,
) callconv(win_cc) NTSTATUS {
    const src = src_opt orelse return STATUS_INVALID_PARAMETER;
    const src_chars: usize = src_bytes / 2;
    var out_bytes: usize = 0;
    var i: usize = 0;
    var overflow = false;

    while (i < src_chars) {
        var cp: u21 = src[i];
        i += 1;
        if (cp >= 0xD800 and cp <= 0xDBFF and i < src_chars) {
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
        if (dst_opt) |dst| {
            if (out_bytes + enc_len <= dst_max_bytes) {
                for (0..enc_len) |k| dst[out_bytes + k] = enc[k];
            } else {
                overflow = true;
            }
        }
        out_bytes += enc_len;
    }
    actual_bytes.* = @intCast(out_bytes);
    return if (overflow) nt.STATUS_BUFFER_OVERFLOW else STATUS_SUCCESS;
}

pub export fn RtlMultiByteToUnicodeN(
    dst: [*]WCHAR,
    dst_max_bytes: ULONG,
    bytes_in_unicode: ?*ULONG,
    src: [*]const u8,
    src_bytes: ULONG,
) callconv(win_cc) NTSTATUS {
    const max_chars: usize = dst_max_bytes / 2;
    const n: usize = @min(max_chars, @as(usize, src_bytes));
    for (0..n) |i| dst[i] = src[i];
    if (bytes_in_unicode) |out| out.* = @intCast(n * 2);
    return STATUS_SUCCESS;
}

pub export fn RtlUnicodeToMultiByteN(
    dst: [*]u8,
    dst_max_bytes: ULONG,
    bytes_in_mb: ?*ULONG,
    src: [*]const WCHAR,
    src_bytes: ULONG,
) callconv(win_cc) NTSTATUS {
    const src_chars: usize = src_bytes / 2;
    const n: usize = @min(@as(usize, dst_max_bytes), src_chars);
    for (0..n) |i| dst[i] = if (src[i] < 0x80) @truncate(src[i]) else '?';
    if (bytes_in_mb) |out| out.* = @intCast(n);
    return STATUS_SUCCESS;
}

pub export fn RtlIntegerToUnicodeString(value: ULONG, base_in: ULONG, str: *UnicodeString) callconv(win_cc) NTSTATUS {
    const base: u32 = if (base_in == 0) 10 else base_in;
    if (base != 2 and base != 8 and base != 10 and base != 16) return STATUS_INVALID_PARAMETER;
    const digits = "0123456789ABCDEF";
    var rev: [34]WCHAR = undefined;
    var len: usize = 0;
    var v = value;
    if (v == 0) {
        rev[0] = '0';
        len = 1;
    } else {
        while (v != 0) : (v /= base) {
            rev[len] = digits[v % base];
            len += 1;
        }
    }
    if (str.maximum_length < len * 2) return nt.STATUS_BUFFER_OVERFLOW;
    const dst = str.buffer orelse return STATUS_INVALID_PARAMETER;
    for (0..len) |i| dst[i] = rev[len - 1 - i];
    str.length = @intCast(len * 2);
    if (@as(u32, str.length) + 2 <= str.maximum_length) dst[len] = 0;
    return STATUS_SUCCESS;
}

pub export fn RtlUnicodeStringToInteger(str: *const UnicodeString, base_in: ULONG, out_val: *ULONG) callconv(win_cc) NTSTATUS {
    const buf = str.buffer orelse {
        out_val.* = 0;
        return STATUS_SUCCESS;
    };
    const count: usize = str.length / 2;
    var i: usize = 0;
    while (i < count and (buf[i] == ' ' or buf[i] == '\t')) : (i += 1) {}
    var neg = false;
    if (i < count and (buf[i] == '-' or buf[i] == '+')) {
        neg = (buf[i] == '-');
        i += 1;
    }
    var base: u32 = base_in;
    if (base == 0) {
        base = 10;
        if (i + 1 < count and buf[i] == '0') {
            const p = nt.downcaseChar(buf[i + 1]);
            if (p == 'x') {
                base = 16;
                i += 2;
            } else if (p == 'b') {
                base = 2;
                i += 2;
            } else if (p == 'o') {
                base = 8;
                i += 2;
            }
        }
    }
    if (base != 2 and base != 8 and base != 10 and base != 16) return STATUS_INVALID_PARAMETER;

    var acc: u32 = 0;
    while (i < count) : (i += 1) {
        const c = buf[i];
        const d: u32 = if (c >= '0' and c <= '9')
            c - '0'
        else if (c >= 'a' and c <= 'f')
            10 + (c - 'a')
        else if (c >= 'A' and c <= 'F')
            10 + (c - 'A')
        else
            break;
        if (d >= base) break;
        acc = acc *% base +% d;
    }
    out_val.* = if (neg) @as(u32, 0) -% acc else acc;
    return STATUS_SUCCESS;
}

pub export fn RtlCopyMemory(dst: [*]u8, src: [*]const u8, len: usize) callconv(win_cc) void {
    for (0..len) |i| dst[i] = src[i];
}

pub export fn RtlMoveMemory(dst: [*]u8, src: [*]const u8, len: usize) callconv(win_cc) void {
    const d_addr = @intFromPtr(dst);
    const s_addr = @intFromPtr(src);
    if (d_addr < s_addr or d_addr >= s_addr + len) {
        for (0..len) |i| dst[i] = src[i];
    } else {
        var i = len;
        while (i > 0) {
            i -= 1;
            dst[i] = src[i];
        }
    }
}

pub export fn RtlZeroMemory(dst: [*]u8, len: usize) callconv(win_cc) void {
    for (0..len) |i| dst[i] = 0;
}

pub export fn RtlFillMemory(dst: [*]u8, len: usize, fill: u8) callconv(win_cc) void {
    for (0..len) |i| dst[i] = fill;
}

pub export fn RtlCompareMemory(a: [*]const u8, b: [*]const u8, len: usize) callconv(win_cc) usize {
    var i: usize = 0;
    while (i < len and a[i] == b[i]) : (i += 1) {}
    return i;
}

// ============================================================================
// Status, Error & Version Exports
// ============================================================================

pub export fn RtlNtStatusToDosError(status: NTSTATUS) callconv(win_cc) DWORD {
    const dos = nt.rtlNtStatusToDosError(status);
    nt.setLastError(dos);
    return dos;
}

pub export fn RtlNtStatusToDosErrorNoTeb(status: NTSTATUS) callconv(win_cc) DWORD {
    return nt.rtlNtStatusToDosError(status);
}

pub export fn RtlSetLastWin32ErrorAndNtStatusFromNtStatus(status: NTSTATUS) callconv(win_cc) void {
    nt.setLastError(nt.rtlNtStatusToDosError(status));
}

pub export fn RtlGetLastWin32Error() callconv(win_cc) DWORD {
    return nt.getLastError();
}

pub export fn RtlSetLastWin32Error(err: DWORD) callconv(win_cc) void {
    nt.setLastError(err);
}

pub export fn RtlGetVersion(info: *RtlOsVersionInfoW) callconv(win_cc) NTSTATUS {
    if (!nt.getVersionExW(info)) return STATUS_INVALID_PARAMETER;
    return STATUS_SUCCESS;
}

pub export fn RtlGetNtVersionNumbers(major: ?*DWORD, minor: ?*DWORD, build: ?*DWORD) callconv(win_cc) void {
    if (major) |m| m.* = 10;
    if (minor) |m| m.* = 0;
    if (build) |b| b.* = 0xF0000000 | 19045;
}

pub export fn VerSetConditionMask(condition_mask: u64, type_mask: DWORD, condition: u8) callconv(win_cc) u64 {
    return nt.verSetConditionMask(condition_mask, type_mask, condition);
}

pub export fn RtlVerifyVersionInfo(ver: *const RtlOsVersionInfoExW, type_mask: DWORD, condition_mask: u64) callconv(win_cc) NTSTATUS {
    return nt.rtlVerifyVersionInfo(ver, type_mask, condition_mask);
}

pub export fn RtlGetCurrentPeb() callconv(win_cc) *PEB {
    return nt.getCurrentPeb();
}

pub export fn RtlGetCurrentProcessorNumber() callconv(win_cc) ULONG {
    return 0;
}

// ============================================================================
// Heap Exports
// ============================================================================

pub export fn RtlCreateHeap(flags: ULONG, heap_base: PVOID, reserve_size: SIZE_T, commit_size: SIZE_T, lock: PVOID, params: PVOID) callconv(win_cc) PVOID {
    return nt.createHeap(flags, heap_base, reserve_size, commit_size, lock, params);
}

pub export fn RtlDestroyHeap(heap: PVOID) callconv(win_cc) PVOID {
    return if (nt.destroyHeap(heap)) null else heap;
}

pub export fn RtlAllocateHeap(heap: PVOID, flags: ULONG, size: SIZE_T) callconv(win_cc) PVOID {
    return nt.allocateHeap(heap, flags, size);
}

pub export fn RtlReAllocateHeap(heap: PVOID, flags: ULONG, mem: PVOID, size: SIZE_T) callconv(win_cc) PVOID {
    return nt.reAllocateHeap(heap, flags, mem, size);
}

pub export fn RtlFreeHeap(heap: PVOID, flags: ULONG, mem: PVOID) callconv(win_cc) BOOLEAN {
    return if (nt.freeHeap(heap, flags, mem)) 1 else 0;
}

pub export fn RtlSizeHeap(heap: PVOID, flags: ULONG, mem: PVOID) callconv(win_cc) SIZE_T {
    return nt.sizeHeap(heap, flags, mem);
}

pub export fn RtlValidateHeap(heap: PVOID, flags: ULONG, mem: PVOID) callconv(win_cc) BOOLEAN {
    return if (nt.validateHeap(heap, flags, mem)) 1 else 0;
}

pub export fn RtlGetProcessHeaps(count: ULONG, heaps: ?[*]PVOID) callconv(win_cc) ULONG {
    return nt.getProcessHeaps(count, heaps);
}

// ============================================================================
// Synchronization Exports (SRW, CV, CS, RunOnce, WaitOnAddress)
// ============================================================================

pub export fn RtlInitializeSRWLock(lock: *SRWLOCK) callconv(win_cc) void {
    nt.initializeSRWLock(lock);
}

pub export fn RtlAcquireSRWLockExclusive(lock: *SRWLOCK) callconv(win_cc) void {
    nt.acquireSRWLockExclusive(lock);
}

pub export fn RtlReleaseSRWLockExclusive(lock: *SRWLOCK) callconv(win_cc) void {
    nt.releaseSRWLockExclusive(lock);
}

pub export fn RtlTryAcquireSRWLockExclusive(lock: *SRWLOCK) callconv(win_cc) BOOLEAN {
    return if (nt.tryAcquireSRWLockExclusive(lock)) 1 else 0;
}

pub export fn RtlAcquireSRWLockShared(lock: *SRWLOCK) callconv(win_cc) void {
    nt.acquireSRWLockShared(lock);
}

pub export fn RtlReleaseSRWLockShared(lock: *SRWLOCK) callconv(win_cc) void {
    nt.releaseSRWLockShared(lock);
}

pub export fn RtlTryAcquireSRWLockShared(lock: *SRWLOCK) callconv(win_cc) BOOLEAN {
    return if (nt.tryAcquireSRWLockShared(lock)) 1 else 0;
}

pub export fn RtlInitializeConditionVariable(cv: *CONDITION_VARIABLE) callconv(win_cc) void {
    nt.initializeConditionVariable(cv);
}

pub export fn RtlWakeConditionVariable(cv: *CONDITION_VARIABLE) callconv(win_cc) void {
    nt.wakeConditionVariable(cv);
}

pub export fn RtlWakeAllConditionVariable(cv: *CONDITION_VARIABLE) callconv(win_cc) void {
    nt.wakeAllConditionVariable(cv);
}

pub export fn RtlSleepConditionVariableSRW(cv: *CONDITION_VARIABLE, srw: *SRWLOCK, timeout: ?*const i64, flags: ULONG) callconv(win_cc) NTSTATUS {
    return if (nt.sleepConditionVariableSRW(cv, srw, ntTimeoutToMs(timeout), flags)) STATUS_SUCCESS else nt.STATUS_TIMEOUT;
}

pub export fn RtlSleepConditionVariableCS(cv: *CONDITION_VARIABLE, cs: *RTL_CRITICAL_SECTION, timeout: ?*const i64) callconv(win_cc) NTSTATUS {
    return if (nt.sleepConditionVariableCS(cv, cs, ntTimeoutToMs(timeout))) STATUS_SUCCESS else nt.STATUS_TIMEOUT;
}

pub export fn RtlInitializeCriticalSection(cs: *RTL_CRITICAL_SECTION) callconv(win_cc) NTSTATUS {
    nt.initializeCriticalSection(cs);
    return STATUS_SUCCESS;
}

pub export fn RtlInitializeCriticalSectionAndSpinCount(cs: *RTL_CRITICAL_SECTION, spin_count: ULONG) callconv(win_cc) NTSTATUS {
    _ = nt.initializeCriticalSectionAndSpinCount(cs, spin_count);
    return STATUS_SUCCESS;
}

pub export fn RtlInitializeCriticalSectionEx(cs: *RTL_CRITICAL_SECTION, spin_count: ULONG, _: ULONG) callconv(win_cc) NTSTATUS {
    _ = nt.initializeCriticalSectionAndSpinCount(cs, spin_count);
    return STATUS_SUCCESS;
}

pub export fn RtlEnterCriticalSection(cs: *RTL_CRITICAL_SECTION) callconv(win_cc) NTSTATUS {
    nt.enterCriticalSection(cs);
    return STATUS_SUCCESS;
}

pub export fn RtlTryEnterCriticalSection(cs: *RTL_CRITICAL_SECTION) callconv(win_cc) BOOLEAN {
    return if (nt.tryEnterCriticalSection(cs)) 1 else 0;
}

pub export fn RtlLeaveCriticalSection(cs: *RTL_CRITICAL_SECTION) callconv(win_cc) NTSTATUS {
    nt.leaveCriticalSection(cs);
    return STATUS_SUCCESS;
}

pub export fn RtlDeleteCriticalSection(cs: *RTL_CRITICAL_SECTION) callconv(win_cc) NTSTATUS {
    nt.deleteCriticalSection(cs);
    return STATUS_SUCCESS;
}

pub export fn RtlRunOnceInitialize(once: *INIT_ONCE) callconv(win_cc) void {
    nt.initOnceInitialize(once);
}

pub export fn RtlRunOnceBeginInitialize(once: *INIT_ONCE, flags: ULONG, context: ?*PVOID) callconv(win_cc) NTSTATUS {
    var pending: BOOL = 0;
    return nt.initOnceBeginInitialize(once, flags, &pending, context);
}

pub export fn RtlRunOnceComplete(once: *INIT_ONCE, flags: ULONG, context: PVOID) callconv(win_cc) NTSTATUS {
    return nt.initOnceComplete(once, flags, context);
}

pub export fn RtlRunOnceExecuteOnce(once: *INIT_ONCE, init_fn: nt.INIT_ONCE_FN, param: PVOID, context: ?*PVOID) callconv(win_cc) NTSTATUS {
    return if (nt.initOnceExecuteOnce(once, init_fn, param, context)) STATUS_SUCCESS else nt.STATUS_UNSUCCESSFUL;
}

pub export fn RtlWaitOnAddress(address: ?*const anyopaque, compare_address: ?*const anyopaque, address_size: SIZE_T, timeout: ?*const i64) callconv(win_cc) NTSTATUS {
    if (address == null or compare_address == null or (address_size != 1 and address_size != 2 and address_size != 4 and address_size != 8)) {
        return STATUS_INVALID_PARAMETER;
    }
    return if (nt.waitOnAddress(address, compare_address, address_size, ntTimeoutToMs(timeout))) STATUS_SUCCESS else nt.STATUS_TIMEOUT;
}

pub export fn RtlWakeAddressSingle(address: ?*const anyopaque) callconv(win_cc) void {
    nt.wakeByAddressSingle(address);
}

pub export fn RtlWakeAddressAll(address: ?*const anyopaque) callconv(win_cc) void {
    nt.wakeByAddressAll(address);
}

// ============================================================================
// ThreadPool Exports
// ============================================================================

pub export fn TpAllocWork(out_work: *PVOID, callback: ?nt.TP_WORK_CALLBACK, context: PVOID, env: PVOID) callconv(win_cc) NTSTATUS {
    return nt.tpAllocWork(out_work, callback, context, env);
}

pub export fn TpPostWork(work: PVOID) callconv(win_cc) void {
    nt.tpPostWork(work);
}

pub export fn TpWaitForWork(work: PVOID, cancel_pending: BOOLEAN) callconv(win_cc) void {
    nt.tpWaitForWork(work, cancel_pending);
}

pub export fn TpReleaseWork(work: PVOID) callconv(win_cc) void {
    nt.tpReleaseWork(work);
}

pub export fn TpAllocCleanupGroup(out_group: *PVOID) callconv(win_cc) NTSTATUS {
    return nt.tpAllocCleanupGroup(out_group);
}

pub export fn TpReleaseCleanupGroup(group: PVOID) callconv(win_cc) void {
    nt.tpReleaseCleanupGroup(group);
}

// ============================================================================
// VEH, Context, Bitmap, CRC32, PRNG, Time, Paths
// ============================================================================

pub export fn RtlAddVectoredExceptionHandler(first: ULONG, handler: ?nt.VECTORED_EXCEPTION_HANDLER) callconv(win_cc) PVOID {
    return nt.rtlAddVectoredExceptionHandler(first, handler);
}

pub export fn RtlRemoveVectoredExceptionHandler(handle: PVOID) callconv(win_cc) ULONG {
    return nt.rtlRemoveVectoredExceptionHandler(handle);
}

pub export fn RtlCaptureContext(ctx: *CONTEXT) callconv(win_cc) void {
    nt.rtlCaptureContext(ctx);
}

pub export fn RtlCaptureStackBackTrace(skip: ULONG, capture: ULONG, trace: ?[*]PVOID, hash: ?*ULONG) callconv(win_cc) WORD {
    return nt.rtlCaptureStackBackTrace(skip, capture, trace, hash);
}

pub export fn RtlUnwind(target_frame: PVOID, target_ip: PVOID, rec: ?*EXCEPTION_RECORD, ret_val: PVOID) callconv(win_cc) void {
    nt.rtlUnwind(target_frame, target_ip, rec, ret_val);
}

pub export fn RtlInitializeBitMap(bm: *RTL_BITMAP, buffer: ?[*]ULONG, size_in_bits: ULONG) callconv(win_cc) void {
    nt.initializeBitMap(bm, buffer, size_in_bits);
}

pub export fn RtlSetBits(bm: *RTL_BITMAP, start_idx: ULONG, count: ULONG) callconv(win_cc) void {
    nt.setBits(bm, start_idx, count);
}

pub export fn RtlClearBits(bm: *RTL_BITMAP, start_idx: ULONG, count: ULONG) callconv(win_cc) void {
    nt.clearBits(bm, start_idx, count);
}

pub export fn RtlAreBitsSet(bm: *const RTL_BITMAP, start_idx: ULONG, length: ULONG) callconv(win_cc) BOOLEAN {
    return nt.areBitsSet(bm, start_idx, length);
}

pub export fn RtlAreBitsClear(bm: *const RTL_BITMAP, start_idx: ULONG, length: ULONG) callconv(win_cc) BOOLEAN {
    return nt.areBitsClear(bm, start_idx, length);
}

pub export fn RtlNumberOfSetBits(bm: *const RTL_BITMAP) callconv(win_cc) ULONG {
    return nt.numberOfSetBits(bm);
}

pub export fn RtlFindClearBitsAndSet(bm: *RTL_BITMAP, count: ULONG, hint: ULONG) callconv(win_cc) ULONG {
    return nt.findClearBitsAndSet(bm, count, hint);
}

pub export fn RtlComputeCrc32(partial_crc: ULONG, buffer: ?[*]const u8, length: SIZE_T) callconv(win_cc) ULONG {
    return nt.rtlComputeCrc32(partial_crc, buffer, length);
}

pub export fn RtlRandom(seed: *ULONG) callconv(win_cc) ULONG {
    return nt.rtlUniform(seed);
}

pub export fn RtlRandomEx(seed: *ULONG) callconv(win_cc) ULONG {
    return nt.rtlRandomEx(seed);
}

pub export fn RtlUniform(seed: *ULONG) callconv(win_cc) ULONG {
    return nt.rtlUniform(seed);
}

pub export fn RtlExtendedLargeIntegerDivide(dividend: u64, divisor: u32, remainder: ?*u32) callconv(win_cc) u64 {
    return nt.rtlExtendedLargeIntegerDivide(dividend, divisor, remainder);
}

pub export fn RtlTimeToTimeFields(time: *const i64, fields: *TIME_FIELDS) callconv(win_cc) void {
    nt.rtlTimeToTimeFields(time, fields);
}

pub export fn RtlTimeFieldsToTime(fields: *const TIME_FIELDS, time: *i64) callconv(win_cc) BOOLEAN {
    return nt.rtlTimeFieldsToTime(fields, time);
}

pub export fn RtlSystemTimeToLocalTime(sys_time: *const i64, local_time: *i64) callconv(win_cc) NTSTATUS {
    local_time.* = sys_time.*;
    return STATUS_SUCCESS;
}

pub export fn RtlLocalTimeToSystemTime(local_time: *const i64, sys_time: *i64) callconv(win_cc) NTSTATUS {
    sys_time.* = local_time.*;
    return STATUS_SUCCESS;
}

pub export fn RtlQueryPerformanceCounter(counter: *i64) callconv(win_cc) BOOLEAN {
    return if (nt.queryPerformanceCounter(counter)) 1 else 0;
}

pub export fn RtlQueryPerformanceFrequency(freq: *i64) callconv(win_cc) BOOLEAN {
    return if (nt.queryPerformanceFrequency(freq)) 1 else 0;
}

pub export fn RtlDetermineDosPathNameType_U(path_opt: ?[*:0]const WCHAR) callconv(win_cc) ULONG {
    const p = path_opt orelse return nt.RTL_PATH_TYPE_UNKNOWN;
    var len: usize = 0;
    while (p[len] != 0) : (len += 1) {}
    return nt.rtlDetermineDosPathNameType(p[0..len]);
}

pub export fn RtlIsDosDeviceName_U(path_opt: ?[*:0]const WCHAR) callconv(win_cc) ULONG {
    const p = path_opt orelse return 0;
    var len: usize = 0;
    while (p[len] != 0) : (len += 1) {}
    return nt.rtlIsDosDeviceName(p[0..len]);
}

pub export fn RtlGetFullPathName_U(name_opt: ?[*:0]const WCHAR, buf_bytes: ULONG, dst_opt: ?[*]WCHAR, file_part: ?*?[*]WCHAR) callconv(win_cc) ULONG {
    const name = name_opt orelse return 0;
    var len: usize = 0;
    while (name[len] != 0) : (len += 1) {}
    const dst_chars: usize = buf_bytes / 2;
    const dst_slice: []WCHAR = if (dst_opt) |d| d[0..dst_chars] else &.{};
    return nt.rtlGetFullPathName(name[0..len], dst_slice, file_part);
}

pub export fn RtlDosPathNameToNtPathName_U(
    dos_name_opt: ?[*:0]const WCHAR,
    nt_name: *UnicodeString,
    file_part: ?*?[*]WCHAR,
    _: PVOID,
) callconv(win_cc) BOOLEAN {
    const dos = dos_name_opt orelse return 0;
    var len: usize = 0;
    while (dos[len] != 0) : (len += 1) {}
    var tmp: [520]WCHAR = undefined;
    const out_len = nt.rtlDosPathNameToNtPathName(dos[0..len], &tmp) orelse return 0;
    const alloc_bytes = (out_len + 1) * 2;
    const mem = nt.allocateHeap(nt.getProcessHeap(), nt.HEAP_ZERO_MEMORY, alloc_bytes) orelse return 0;
    const dst: [*]WCHAR = @ptrCast(@alignCast(mem));
    for (0..out_len) |i| dst[i] = tmp[i];
    dst[out_len] = 0;
    nt_name.buffer = dst;
    nt_name.length = @intCast(out_len * 2);
    nt_name.maximum_length = @intCast(alloc_bytes);
    if (file_part) |fp| {
        var last_sep = out_len;
        while (last_sep > 0 and dst[last_sep - 1] != '\\') : (last_sep -= 1) {}
        fp.* = if (last_sep < out_len) dst + last_sep else null;
    }
    return 1;
}

// ============================================================================
// Nt* / Zw* / Ldr* Exports
// ============================================================================

pub export fn NtClose(handle: HANDLE) callconv(win_cc) NTSTATUS {
    return nt.ntClose(handle);
}

pub export fn NtQuerySystemTime(sys_time: *i64) callconv(win_cc) NTSTATUS {
    sys_time.* = nt.querySystemTimeTicks();
    return STATUS_SUCCESS;
}

pub export fn NtQueryPerformanceCounter(counter: *i64, freq: ?*i64) callconv(win_cc) NTSTATUS {
    _ = nt.queryPerformanceCounter(counter);
    if (freq) |f| _ = nt.queryPerformanceFrequency(f);
    return STATUS_SUCCESS;
}

pub export fn NtDelayExecution(_: BOOLEAN, delay_interval: ?*const i64) callconv(win_cc) NTSTATUS {
    if (delay_interval) |di| {
        if (di.* < 0) {
            const spins: usize = @min(@as(usize, 1024), @as(usize, @intCast(@divTrunc(-di.*, 10_000))));
            for (0..spins) |_| std.atomic.spinLoopHint();
        }
    }
    return STATUS_SUCCESS;
}

pub export fn NtYieldExecution() callconv(win_cc) NTSTATUS {
    std.atomic.spinLoopHint();
    return STATUS_SUCCESS;
}

pub export fn NtQuerySystemInformation(
    info_class: ULONG,
    info_buf: PVOID,
    info_len: ULONG,
    ret_len: ?*ULONG,
) callconv(win_cc) NTSTATUS {
    if (info_class == 0) { // SystemBasicInformation
        const needed: ULONG = @sizeOf(SYSTEM_BASIC_INFORMATION);
        if (ret_len) |r| r.* = needed;
        if (info_len < needed or info_buf == null) return nt.STATUS_INFO_LENGTH_MISMATCH;
        const max_addr: usize = if (@sizeOf(usize) == 8) 0x00007ffffffeffff else 0x7ffeffff;
        const sbi: *SYSTEM_BASIC_INFORMATION = @ptrCast(@alignCast(info_buf.?));
        sbi.* = .{
            .reserved = 0,
            .timer_resolution = 156250,
            .page_size = 4096,
            .number_of_physical_pages = 1048576,
            .lowest_physical_page_number = 1,
            .highest_physical_page_number = 1048576,
            .allocation_granularity = 65536,
            .minimum_user_mode_address = 0x10000,
            .maximum_user_mode_address = max_addr,
            .active_processors_affinity_mask = 0xF,
            .number_of_processors = 4,
        };
        return STATUS_SUCCESS;
    }
    return STATUS_NOT_IMPLEMENTED;
}

pub export fn NtAllocateVirtualMemory(
    _: HANDLE,
    base_address: *PVOID,
    _: usize,
    region_size: *SIZE_T,
    allocation_type: ULONG,
    protect: ULONG,
) callconv(win_cc) NTSTATUS {
    return nt.ntAllocateVirtualMemory(base_address, region_size, allocation_type, protect);
}

pub export fn NtFreeVirtualMemory(
    _: HANDLE,
    base_address: *PVOID,
    region_size: *SIZE_T,
    free_type: ULONG,
) callconv(win_cc) NTSTATUS {
    return nt.ntFreeVirtualMemory(base_address, region_size, free_type);
}

pub export fn NtProtectVirtualMemory(
    _: HANDLE,
    base_address: *PVOID,
    region_size: *SIZE_T,
    new_protect: ULONG,
    old_protect: *ULONG,
) callconv(win_cc) NTSTATUS {
    return nt.ntProtectVirtualMemory(base_address, region_size, new_protect, old_protect);
}

pub export fn NtQueryVirtualMemory(
    _: HANDLE,
    base_address: PVOID,
    info_class: ULONG,
    mem_info: PVOID,
    mem_info_len: SIZE_T,
    ret_len: ?*SIZE_T,
) callconv(win_cc) NTSTATUS {
    if (info_class != 0) return nt.STATUS_INVALID_INFO_CLASS;
    const needed: SIZE_T = @sizeOf(MEMORY_BASIC_INFORMATION);
    if (ret_len) |r| r.* = needed;
    if (mem_info_len < needed or mem_info == null) return nt.STATUS_INFO_LENGTH_MISMATCH;
    return nt.ntQueryVirtualMemory(base_address, @ptrCast(@alignCast(mem_info.?)));
}

pub export fn NtCreateEvent(
    event_handle: *HANDLE,
    _: ULONG,
    _: PVOID,
    event_type: ULONG,
    initial_state: BOOLEAN,
) callconv(win_cc) NTSTATUS {
    return nt.ntCreateEvent(event_handle, event_type, initial_state);
}

pub export fn NtSetEvent(event_handle: HANDLE, prev_state: ?*LONG) callconv(win_cc) NTSTATUS {
    return nt.ntSetEvent(event_handle, prev_state);
}

pub export fn NtResetEvent(event_handle: HANDLE, prev_state: ?*LONG) callconv(win_cc) NTSTATUS {
    return nt.ntResetEvent(event_handle, prev_state);
}

pub export fn NtClearEvent(event_handle: HANDLE) callconv(win_cc) NTSTATUS {
    return nt.ntResetEvent(event_handle, null);
}

pub export fn NtWaitForSingleObject(handle: HANDLE, alertable: BOOLEAN, timeout: ?*const i64) callconv(win_cc) NTSTATUS {
    return nt.ntWaitForSingleObject(handle, alertable, timeout);
}

pub export fn NtGetTickCount() callconv(win_cc) ULONG {
    return g_tick_counter.fetchAdd(1, .monotonic);
}

pub export fn NtCreateMutant(mutant_handle: *HANDLE, _: ULONG, _: PVOID, initial_owner: BOOLEAN) callconv(win_cc) NTSTATUS {
    return nt.ntCreateMutant(mutant_handle, initial_owner);
}

pub export fn NtReleaseMutant(mutant_handle: HANDLE, prev_count: ?*LONG) callconv(win_cc) NTSTATUS {
    return nt.ntReleaseMutant(mutant_handle, prev_count);
}

pub export fn NtCreateSemaphore(
    sem_handle: *HANDLE,
    _: ULONG,
    _: PVOID,
    initial_count: LONG,
    max_count: LONG,
) callconv(win_cc) NTSTATUS {
    return nt.ntCreateSemaphore(sem_handle, initial_count, max_count);
}

pub export fn NtReleaseSemaphore(sem_handle: HANDLE, release_count: LONG, prev_count: ?*LONG) callconv(win_cc) NTSTATUS {
    return nt.ntReleaseSemaphore(sem_handle, release_count, prev_count);
}

pub export fn NtDuplicateObject(
    _: HANDLE,
    source_handle: HANDLE,
    _: HANDLE,
    target_handle: ?*HANDLE,
    _: ULONG,
    _: ULONG,
    _: ULONG,
) callconv(win_cc) NTSTATUS {
    return nt.ntDuplicateObject(source_handle, target_handle);
}

pub export fn NtTerminateProcess(_: HANDLE, _: NTSTATUS) callconv(win_cc) NTSTATUS {
    return STATUS_SUCCESS;
}

pub export fn NtTerminateThread(_: HANDLE, _: NTSTATUS) callconv(win_cc) NTSTATUS {
    return STATUS_SUCCESS;
}

pub export fn LdrGetDllHandle(_: ?[*:0]const WCHAR, _: ?*ULONG, module_name: *const UnicodeString, module_handle: *PVOID) callconv(win_cc) NTSTATUS {
    const count = module_name.length / 2;
    const buf = module_name.buffer orelse return nt.STATUS_DLL_NOT_FOUND;
    if (common.utf16.eqlUtf16IgnoreCaseAscii(buf[0..count], "ntdll.dll") or
        common.utf16.eqlUtf16IgnoreCaseAscii(buf[0..count], "ntdll"))
    {
        module_handle.* = @ptrCast(nt.getCurrentPeb());
        return STATUS_SUCCESS;
    }
    module_handle.* = null;
    return nt.STATUS_DLL_NOT_FOUND;
}

pub export fn LdrGetProcedureAddress(_: PVOID, _: ?*const AnsiString, _: ULONG, out_addr: *PVOID) callconv(win_cc) NTSTATUS {
    out_addr.* = null;
    return nt.STATUS_ENTRYPOINT_NOT_FOUND;
}

pub export fn LdrAddRefDll(_: ULONG, base_address: PVOID) callconv(win_cc) NTSTATUS {
    return if (base_address != null) STATUS_SUCCESS else STATUS_INVALID_PARAMETER;
}

pub export fn LdrLockLoaderLock(flags: ULONG, disposition: ?*ULONG, cookie: ?*usize) callconv(win_cc) NTSTATUS {
    const try_only = (flags & 0x2) != 0;
    if (try_only) {
        if (g_loader_lock.cmpxchgStrong(0, 1, .acquire, .monotonic) != null) {
            if (disposition) |d| d.* = 2; // LDR_LOCK_LOADER_LOCK_DISPOSITION_LOCK_NOT_ACQUIRED
            return STATUS_SUCCESS;
        }
    } else {
        while (g_loader_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }
    if (disposition) |d| d.* = 1; // LDR_LOCK_LOADER_LOCK_DISPOSITION_LOCK_ACQUIRED
    if (cookie) |c| c.* = 0x56444B4C;
    return STATUS_SUCCESS;
}

pub export fn LdrUnlockLoaderLock(_: ULONG, cookie: usize) callconv(win_cc) NTSTATUS {
    if (cookie != 0x56444B4C) return STATUS_INVALID_PARAMETER;
    g_loader_lock.store(0, .release);
    return STATUS_SUCCESS;
}

// Zw* aliases
pub export fn ZwClose(handle: HANDLE) callconv(win_cc) NTSTATUS {
    return NtClose(handle);
}

pub export fn ZwQuerySystemTime(sys_time: *i64) callconv(win_cc) NTSTATUS {
    return NtQuerySystemTime(sys_time);
}

pub export fn ZwQueryPerformanceCounter(counter: *i64, freq: ?*i64) callconv(win_cc) NTSTATUS {
    return NtQueryPerformanceCounter(counter, freq);
}

pub export fn ZwQuerySystemInformation(info_class: ULONG, info_buf: PVOID, info_len: ULONG, ret_len: ?*ULONG) callconv(win_cc) NTSTATUS {
    return NtQuerySystemInformation(info_class, info_buf, info_len, ret_len);
}

pub export fn ZwAllocateVirtualMemory(proc: HANDLE, base: *PVOID, zero_bits: usize, size: *SIZE_T, alloc_type: ULONG, prot: ULONG) callconv(win_cc) NTSTATUS {
    return NtAllocateVirtualMemory(proc, base, zero_bits, size, alloc_type, prot);
}

pub export fn ZwFreeVirtualMemory(proc: HANDLE, base: *PVOID, size: *SIZE_T, free_type: ULONG) callconv(win_cc) NTSTATUS {
    return NtFreeVirtualMemory(proc, base, size, free_type);
}

pub export fn ZwWaitForSingleObject(handle: HANDLE, alertable: BOOLEAN, timeout: ?*const i64) callconv(win_cc) NTSTATUS {
    return NtWaitForSingleObject(handle, alertable, timeout);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "Vodka PE ntdll Rtl string, memory, status, and version exports" {
    var str1: UnicodeString = undefined;
    var str2: UnicodeString = undefined;
    const s1 = [_:0]u16{ 'V', 'o', 'd', 'k', 'a' };
    const s2 = [_:0]u16{ 'v', 'o', 'd', 'k', 'a' };
    RtlInitUnicodeString(&str1, &s1);
    RtlInitUnicodeString(&str2, &s2);
    try std.testing.expectEqual(@as(u16, 10), str1.length);
    try std.testing.expectEqual(@as(u8, 1), RtlEqualUnicodeString(&str1, &str2, 1));
    try std.testing.expectEqual(@as(u8, 0), RtlEqualUnicodeString(&str1, &str2, 0));

    var buf = [_]u8{ 1, 2, 3, 4, 5, 6 };
    RtlMoveMemory(buf[2..].ptr, buf[0..].ptr, 4);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 1, 2, 3, 4 }, &buf);
    try std.testing.expectEqual(@as(usize, 2), RtlCompareMemory(&.{ 9, 8, 7 }, &.{ 9, 8, 0 }, 3));

    try std.testing.expectEqual(ERROR_FILE_NOT_FOUND, RtlNtStatusToDosError(STATUS_OBJECT_NAME_NOT_FOUND));
    RtlSetLastWin32Error(ERROR_ACCESS_DENIED);
    try std.testing.expectEqual(ERROR_ACCESS_DENIED, RtlGetLastWin32Error());

    var ver = RtlOsVersionInfoW{
        .dwOSVersionInfoSize = @sizeOf(RtlOsVersionInfoW),
        .dwMajorVersion = 0,
        .dwMinorVersion = 0,
        .dwBuildNumber = 0,
        .dwPlatformId = 0,
        .szCSDVersion = @splat(0),
    };
    try std.testing.expectEqual(STATUS_SUCCESS, RtlGetVersion(&ver));
    try std.testing.expectEqual(@as(u32, 19045), ver.dwBuildNumber);
}

test "Vodka PE ntdll Phase 2 Heap, Sync, String, Path, VM, Event/Mutant/Sem, LoaderLock" {
    const h = RtlCreateHeap(0, null, 0, 0, null, null);
    try std.testing.expect(h != null);
    const p = RtlAllocateHeap(h, nt.HEAP_ZERO_MEMORY, 96);
    try std.testing.expect(p != null);
    try std.testing.expectEqual(@as(SIZE_T, 96), RtlSizeHeap(h, 0, p));
    try std.testing.expectEqual(@as(BOOLEAN, 1), RtlValidateHeap(h, 0, p));
    try std.testing.expectEqual(@as(BOOLEAN, 1), RtlFreeHeap(h, 0, p));
    try std.testing.expectEqual(@as(PVOID, null), RtlDestroyHeap(h));

    // Unicode integer & UTF8 conversion
    var num_buf: [16]WCHAR = @splat(0);
    var num_str = UnicodeString{ .length = 0, .maximum_length = 32, .buffer = &num_buf };
    try std.testing.expectEqual(STATUS_SUCCESS, RtlIntegerToUnicodeString(0xBEEF, 16, &num_str));
    var parsed: ULONG = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, RtlUnicodeStringToInteger(&num_str, 16, &parsed));
    try std.testing.expectEqual(@as(ULONG, 0xBEEF), parsed);

    // Grand Line path normalization: DOS -> NT path
    const ship_path = [_:0]WCHAR{ 'C', ':', '\\', 'G', 'o', 'i', 'n', 'g', 'M', 'e', 'r', 'r', 'y', '\\', 'l', 'o', 'g' };
    var nt_path: UnicodeString = .{ .length = 0, .maximum_length = 0, .buffer = null };
    try std.testing.expectEqual(@as(BOOLEAN, 1), RtlDosPathNameToNtPathName_U(&ship_path, &nt_path, null, null));
    try std.testing.expect(nt_path.length > 8);
    RtlFreeUnicodeString(&nt_path);

    // Virtual memory allocate, protect, query, free
    var vm_base: PVOID = null;
    var vm_size: SIZE_T = 8192;
    try std.testing.expectEqual(STATUS_SUCCESS, NtAllocateVirtualMemory(null, &vm_base, 0, &vm_size, nt.MEM_COMMIT | nt.MEM_RESERVE, nt.PAGE_READWRITE));
    var old_prot: ULONG = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, NtProtectVirtualMemory(null, &vm_base, &vm_size, nt.PAGE_READONLY, &old_prot));
    try std.testing.expectEqual(nt.PAGE_READWRITE, old_prot);
    var mbi: MEMORY_BASIC_INFORMATION = undefined;
    try std.testing.expectEqual(STATUS_SUCCESS, NtQueryVirtualMemory(null, vm_base, 0, &mbi, @sizeOf(MEMORY_BASIC_INFORMATION), null));
    try std.testing.expectEqual(nt.PAGE_READONLY, mbi.protect);
    try std.testing.expectEqual(STATUS_SUCCESS, NtFreeVirtualMemory(null, &vm_base, &vm_size, nt.MEM_RELEASE));

    // Kernel sync handles (Event, Semaphore, Mutant, Duplicate, Close)
    var ev: HANDLE = null;
    try std.testing.expectEqual(STATUS_SUCCESS, NtCreateEvent(&ev, 0, null, 1, 0));
    const zero_timeout: i64 = 0;
    try std.testing.expectEqual(nt.STATUS_TIMEOUT, NtWaitForSingleObject(ev, 0, &zero_timeout));
    try std.testing.expectEqual(STATUS_SUCCESS, NtSetEvent(ev, null));
    try std.testing.expectEqual(STATUS_SUCCESS, NtWaitForSingleObject(ev, 0, &zero_timeout));
    try std.testing.expectEqual(STATUS_SUCCESS, ZwClose(ev));

    var sem: HANDLE = null;
    try std.testing.expectEqual(STATUS_SUCCESS, NtCreateSemaphore(&sem, 0, null, 1, 2));
    try std.testing.expectEqual(STATUS_SUCCESS, NtWaitForSingleObject(sem, 0, &zero_timeout));
    try std.testing.expectEqual(nt.STATUS_TIMEOUT, NtWaitForSingleObject(sem, 0, &zero_timeout));
    try std.testing.expectEqual(STATUS_SUCCESS, NtReleaseSemaphore(sem, 1, null));
    try std.testing.expectEqual(STATUS_SUCCESS, NtClose(sem));

    // Loader lock & SystemBasicInformation
    var disp: ULONG = 0;
    var cookie: usize = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, LdrLockLoaderLock(0, &disp, &cookie));
    try std.testing.expectEqual(@as(ULONG, 1), disp);
    try std.testing.expectEqual(STATUS_SUCCESS, LdrUnlockLoaderLock(0, cookie));

    var sbi: SYSTEM_BASIC_INFORMATION = undefined;
    try std.testing.expectEqual(STATUS_SUCCESS, ZwQuerySystemInformation(0, &sbi, @sizeOf(SYSTEM_BASIC_INFORMATION), null));
    try std.testing.expectEqual(@as(ULONG, 4096), sbi.page_size);
}
