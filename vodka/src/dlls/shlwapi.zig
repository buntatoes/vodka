// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE shlwapi.dll (x86_64, i386, aarch64).
// From-scratch Shell Lightweight Utility API: complete Path, String, URL,
// HashData, SHCreateMemStream, SH Registry, AssocQueryString, and
// wvnsprintf/wnsprintf helpers backed by shell_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const core = @import("shell/shell_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const DLLVERSIONINFO = extern struct {
    cbSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformID: u32,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllGetVersion(pdvi: ?*DLLVERSIONINFO) callconv(win_cc) i32 {
    const dvi = pdvi orelse return abi.E_INVALIDARG;
    dvi.dwMajorVersion = 10;
    dvi.dwMinorVersion = 0;
    dvi.dwBuildNumber = 19045;
    dvi.dwPlatformID = 2;
    return abi.S_OK;
}

// ============================================================================
// Path Manipulation (A & W)
// ============================================================================

pub export fn PathFileExistsA(path: ?[*:0]const u8) callconv(win_cc) i32 {
    return if (core.vfsExists(core.sliceFromZ(path), false)) 1 else 0;
}

pub export fn PathFileExistsW(path: ?[*:0]const u16) callconv(win_cc) i32 {
    var abuf: [260]u8 = undefined;
    return if (core.vfsExists(core.wToAsciiSlice(core.sliceFromZW(path), &abuf), false)) 1 else 0;
}

pub export fn PathIsDirectoryA(path: ?[*:0]const u8) callconv(win_cc) i32 {
    return if (core.vfsExists(core.sliceFromZ(path), true)) 0x10 else 0;
}

pub export fn PathIsDirectoryW(path: ?[*:0]const u16) callconv(win_cc) i32 {
    var abuf: [260]u8 = undefined;
    return if (core.vfsExists(core.wToAsciiSlice(core.sliceFromZW(path), &abuf), true)) 0x10 else 0;
}

pub export fn PathCombineA(dst: ?[*]u8, dir: ?[*:0]const u8, file: ?[*:0]const u8) callconv(win_cc) ?[*:0]u8 {
    return core.pathCombineA(dst, dir, file);
}

pub export fn PathCombineW(dst: ?[*]u16, dir: ?[*:0]const u16, file: ?[*:0]const u16) callconv(win_cc) ?[*:0]u16 {
    return core.pathCombineW(dst, dir, file);
}

pub export fn PathAppendA(path: ?[*:0]u8, more: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.pathAppendA(path, more);
}

pub export fn PathAppendW(path: ?[*:0]u16, more: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.pathAppendW(path, more);
}

pub export fn PathAddBackslashA(path: ?[*:0]u8) callconv(win_cc) ?[*:0]u8 {
    return core.pathAddBackslashA(path);
}

pub export fn PathAddBackslashW(path: ?[*:0]u16) callconv(win_cc) ?[*:0]u16 {
    return core.pathAddBackslashW(path);
}

pub export fn PathRemoveBackslashA(path: ?[*:0]u8) callconv(win_cc) ?[*:0]u8 {
    return core.pathRemoveBackslashA(path);
}

pub export fn PathRemoveBackslashW(path: ?[*:0]u16) callconv(win_cc) ?[*:0]u16 {
    return core.pathRemoveBackslashW(path);
}

pub export fn PathRemoveFileSpecA(path: ?[*:0]u8) callconv(win_cc) i32 {
    return core.pathRemoveFileSpecA(path);
}

pub export fn PathRemoveFileSpecW(path: ?[*:0]u16) callconv(win_cc) i32 {
    return core.pathRemoveFileSpecW(path);
}

pub export fn PathFindFileNameA(path: ?[*:0]const u8) callconv(win_cc) ?[*:0]const u8 {
    return core.pathFindFileNameA(path);
}

pub export fn PathFindFileNameW(path: ?[*:0]const u16) callconv(win_cc) ?[*:0]const u16 {
    return core.pathFindFileNameW(path);
}

pub export fn PathFindExtensionA(path: ?[*:0]const u8) callconv(win_cc) ?[*:0]const u8 {
    return core.pathFindExtensionA(path);
}

pub export fn PathFindExtensionW(path: ?[*:0]const u16) callconv(win_cc) ?[*:0]const u16 {
    return core.pathFindExtensionW(path);
}

pub export fn PathRemoveExtensionA(path: ?[*:0]u8) callconv(win_cc) void {
    core.pathRemoveExtensionA(path);
}

pub export fn PathRemoveExtensionW(path: ?[*:0]u16) callconv(win_cc) void {
    core.pathRemoveExtensionW(path);
}

pub export fn PathRenameExtensionA(path: ?[*:0]u8, ext: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.pathRenameExtensionA(path, ext);
}

pub export fn PathRenameExtensionW(path: ?[*:0]u16, ext: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.pathRenameExtensionW(path, ext);
}

pub export fn PathStripPathA(path: ?[*:0]u8) callconv(win_cc) void {
    core.pathStripPathA(path);
}

pub export fn PathStripPathW(path: ?[*:0]u16) callconv(win_cc) void {
    core.pathStripPathW(path);
}

pub export fn PathStripToRootA(path: ?[*:0]u8) callconv(win_cc) i32 {
    return core.pathStripToRootA(path);
}

pub export fn PathStripToRootW(path: ?[*:0]u16) callconv(win_cc) i32 {
    return core.pathStripToRootW(path);
}

pub export fn PathIsRelativeA(path: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.pathIsRelativeA(path);
}

pub export fn PathIsRelativeW(path: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.pathIsRelativeW(path);
}

pub export fn PathCanonicalizeA(dst: ?[*]u8, src: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.pathCanonicalizeA(dst, src);
}

pub export fn PathCanonicalizeW(dst: ?[*]u16, src: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.pathCanonicalizeW(dst, src);
}

pub export fn PathMatchSpecA(file: ?[*:0]const u8, spec: ?[*:0]const u8) callconv(win_cc) i32 {
    return if (core.pathMatchSpecSlice(core.sliceFromZ(file), core.sliceFromZ(spec))) 1 else 0;
}

pub export fn PathMatchSpecW(file: ?[*:0]const u16, spec: ?[*:0]const u16) callconv(win_cc) i32 {
    var f_a: [260]u8 = undefined;
    var s_a: [260]u8 = undefined;
    return if (core.pathMatchSpecSlice(core.wToAsciiSlice(core.sliceFromZW(file), &f_a), core.wToAsciiSlice(core.sliceFromZW(spec), &s_a))) 1 else 0;
}

pub export fn PathQuoteSpacesA(path: ?[*:0]u8) callconv(win_cc) i32 {
    return core.pathQuoteSpacesA(path);
}

pub export fn PathQuoteSpacesW(path: ?[*:0]u16) callconv(win_cc) i32 {
    return core.pathQuoteSpacesW(path);
}

pub export fn PathUnquoteSpacesA(path: ?[*:0]u8) callconv(win_cc) i32 {
    return core.pathUnquoteSpacesA(path);
}

pub export fn PathUnquoteSpacesW(path: ?[*:0]u16) callconv(win_cc) i32 {
    return core.pathUnquoteSpacesW(path);
}

// ============================================================================
// String Utilities (A & W)
// ============================================================================

pub export fn StrChrA(s: ?[*:0]const u8, ch: u8) callconv(win_cc) ?[*:0]const u8 {
    return core.strChrA(s, ch, false);
}

pub export fn StrChrW(s: ?[*:0]const u16, ch: u16) callconv(win_cc) ?[*:0]const u16 {
    return core.strChrW(s, ch, false);
}

pub export fn StrChrIA(s: ?[*:0]const u8, ch: u8) callconv(win_cc) ?[*:0]const u8 {
    return core.strChrA(s, ch, true);
}

pub export fn StrChrIW(s: ?[*:0]const u16, ch: u16) callconv(win_cc) ?[*:0]const u16 {
    return core.strChrW(s, ch, true);
}

pub export fn StrRChrA(start: ?[*:0]const u8, end: ?[*]const u8, ch: u8) callconv(win_cc) ?[*:0]const u8 {
    return core.strRChrA(start, end, ch, false);
}

pub export fn StrRChrW(start: ?[*:0]const u16, end: ?[*]const u16, ch: u16) callconv(win_cc) ?[*:0]const u16 {
    return core.strRChrW(start, end, ch, false);
}

pub export fn StrRChrIA(start: ?[*:0]const u8, end: ?[*]const u8, ch: u8) callconv(win_cc) ?[*:0]const u8 {
    return core.strRChrA(start, end, ch, true);
}

pub export fn StrRChrIW(start: ?[*:0]const u16, end: ?[*]const u16, ch: u16) callconv(win_cc) ?[*:0]const u16 {
    return core.strRChrW(start, end, ch, true);
}

pub export fn StrStrA(haystack: ?[*:0]const u8, needle: ?[*:0]const u8) callconv(win_cc) ?[*:0]const u8 {
    return core.strStrA(haystack, needle, false);
}

pub export fn StrStrW(haystack: ?[*:0]const u16, needle: ?[*:0]const u16) callconv(win_cc) ?[*:0]const u16 {
    return core.strStrW(haystack, needle, false);
}

pub export fn StrStrIA(haystack: ?[*:0]const u8, needle: ?[*:0]const u8) callconv(win_cc) ?[*:0]const u8 {
    return core.strStrA(haystack, needle, true);
}

pub export fn StrStrIW(haystack: ?[*:0]const u16, needle: ?[*:0]const u16) callconv(win_cc) ?[*:0]const u16 {
    return core.strStrW(haystack, needle, true);
}

pub export fn StrCmpA(a: ?[*:0]const u8, b: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.strCmpA(a, b, null, false);
}

pub export fn StrCmpW(a: ?[*:0]const u16, b: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.strCmpW(a, b, null, false);
}

pub export fn StrCmpIA(a: ?[*:0]const u8, b: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.strCmpA(a, b, null, true);
}

pub export fn StrCmpIW(a: ?[*:0]const u16, b: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.strCmpW(a, b, null, true);
}

pub export fn StrCmpICA(a: ?[*:0]const u8, b: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.strCmpA(a, b, null, true);
}

pub export fn StrCmpICW(a: ?[*:0]const u16, b: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.strCmpW(a, b, null, true);
}

pub export fn StrCmpNA(a: ?[*:0]const u8, b: ?[*:0]const u8, n: i32) callconv(win_cc) i32 {
    if (n <= 0) return 0;
    return core.strCmpA(a, b, @intCast(n), false);
}

pub export fn StrCmpNW(a: ?[*:0]const u16, b: ?[*:0]const u16, n: i32) callconv(win_cc) i32 {
    if (n <= 0) return 0;
    return core.strCmpW(a, b, @intCast(n), false);
}

pub export fn StrCmpNIA(a: ?[*:0]const u8, b: ?[*:0]const u8, n: i32) callconv(win_cc) i32 {
    if (n <= 0) return 0;
    return core.strCmpA(a, b, @intCast(n), true);
}

pub export fn StrCmpNIW(a: ?[*:0]const u16, b: ?[*:0]const u16, n: i32) callconv(win_cc) i32 {
    if (n <= 0) return 0;
    return core.strCmpW(a, b, @intCast(n), true);
}

pub export fn StrCpyNA(dst: ?[*]u8, src: ?[*:0]const u8, cch_max: i32) callconv(win_cc) ?[*:0]u8 {
    const d = dst orelse return null;
    if (cch_max <= 0) return @ptrCast(d);
    _ = core.copyStrA(d, @intCast(cch_max), core.sliceFromZ(src));
    return @ptrCast(d);
}

pub export fn StrCpyNW(dst: ?[*]u16, src: ?[*:0]const u16, cch_max: i32) callconv(win_cc) ?[*:0]u16 {
    const d = dst orelse return null;
    if (cch_max <= 0) return @ptrCast(d);
    _ = core.copyStrW(d, @intCast(cch_max), core.sliceFromZW(src));
    return @ptrCast(d);
}

pub export fn StrCatBuffA(dst: ?[*:0]u8, src: ?[*:0]const u8, cch_max: i32) callconv(win_cc) ?[*:0]u8 {
    const d = dst orelse return null;
    if (cch_max <= 0) return d;
    const cap: usize = @intCast(cch_max);
    const cur = utf16.lenA(d);
    if (cur + 1 < cap) {
        _ = core.copyStrA(d + cur, cap - cur, core.sliceFromZ(src));
    }
    return d;
}

pub export fn StrCatBuffW(dst: ?[*:0]u16, src: ?[*:0]const u16, cch_max: i32) callconv(win_cc) ?[*:0]u16 {
    const d = dst orelse return null;
    if (cch_max <= 0) return d;
    const cap: usize = @intCast(cch_max);
    const cur = utf16.lenW(d);
    if (cur + 1 < cap) {
        _ = core.copyStrW(d + cur, cap - cur, core.sliceFromZW(src));
    }
    return d;
}

pub export fn StrToIntA(s: ?[*:0]const u8) callconv(win_cc) i32 {
    var v: i64 = 0;
    return if (core.strToInt64ExSlice(core.sliceFromZ(s), 0, &v)) @truncate(v) else 0;
}

pub export fn StrToIntW(s: ?[*:0]const u16) callconv(win_cc) i32 {
    var abuf: [64]u8 = undefined;
    var v: i64 = 0;
    return if (core.strToInt64ExSlice(core.wToAsciiSlice(core.sliceFromZW(s), &abuf), 0, &v)) @truncate(v) else 0;
}

pub export fn StrToIntExA(s: ?[*:0]const u8, flags: u32, p_ret: ?*i32) callconv(win_cc) i32 {
    const out = p_ret orelse return 0;
    var v: i64 = 0;
    if (!core.strToInt64ExSlice(core.sliceFromZ(s), flags, &v)) return 0;
    out.* = @truncate(v);
    return 1;
}

pub export fn StrToIntExW(s: ?[*:0]const u16, flags: u32, p_ret: ?*i32) callconv(win_cc) i32 {
    const out = p_ret orelse return 0;
    var abuf: [64]u8 = undefined;
    var v: i64 = 0;
    if (!core.strToInt64ExSlice(core.wToAsciiSlice(core.sliceFromZW(s), &abuf), flags, &v)) return 0;
    out.* = @truncate(v);
    return 1;
}

pub export fn StrToInt64ExA(s: ?[*:0]const u8, flags: u32, p_ret: ?*i64) callconv(win_cc) i32 {
    const out = p_ret orelse return 0;
    return if (core.strToInt64ExSlice(core.sliceFromZ(s), flags, out)) 1 else 0;
}

pub export fn StrToInt64ExW(s: ?[*:0]const u16, flags: u32, p_ret: ?*i64) callconv(win_cc) i32 {
    const out = p_ret orelse return 0;
    var abuf: [64]u8 = undefined;
    return if (core.strToInt64ExSlice(core.wToAsciiSlice(core.sliceFromZW(s), &abuf), flags, out)) 1 else 0;
}

pub export fn StrFormatByteSizeA(dw: u32, buf: ?[*]u8, cch: u32) callconv(win_cc) ?[*:0]u8 {
    const d = buf orelse return null;
    if (cch == 0) return null;
    _ = core.strFormatByteSize64Slice(dw, d[0..cch]);
    return @ptrCast(d);
}

pub export fn StrFormatByteSize64A(qdw: i64, buf: ?[*]u8, cch: u32) callconv(win_cc) ?[*:0]u8 {
    const d = buf orelse return null;
    if (cch == 0) return null;
    const val: u64 = if (qdw < 0) 0 else @intCast(qdw);
    _ = core.strFormatByteSize64Slice(val, d[0..cch]);
    return @ptrCast(d);
}

pub export fn StrFormatByteSizeW(qdw: i64, buf: ?[*]u16, cch: u32) callconv(win_cc) ?[*:0]u16 {
    const d = buf orelse return null;
    if (cch == 0) return null;
    var tmp: [64]u8 = undefined;
    const val: u64 = if (qdw < 0) 0 else @intCast(qdw);
    const n = core.strFormatByteSize64Slice(val, &tmp);
    _ = core.copyAsciiToW(d, cch, tmp[0..n]);
    return @ptrCast(d);
}

pub export fn StrTrimA(s: ?[*:0]u8, trim: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.strTrimA(s, trim);
}

pub export fn StrTrimW(s: ?[*:0]u16, trim: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.strTrimW(s, trim);
}

const use_win64_va = builtin.os.tag == .windows and builtin.cpu.arch == .x86_64;

fn formatVaSlotsA(dst: [*]u8, cap: usize, f: []const u8, slots: ?[*]const usize) i32 {
    var out: usize = 0;
    var i: usize = 0;
    var arg_idx: usize = 0;
    while (i < f.len and out + 1 < cap) {
        if (f[i] == '%' and i + 1 < f.len) {
            i += 1;
            if (f[i] == '%') {
                dst[out] = '%';
                out += 1;
                i += 1;
                continue;
            }
            while (i < f.len and (f[i] == '-' or f[i] == '+' or f[i] == '0' or (f[i] >= '1' and f[i] <= '9') or f[i] == 'l')) : (i += 1) {}
            if (i >= f.len) break;
            const spec = f[i];
            i += 1;
            const raw: usize = if (slots) |s| blk: {
                const v = s[arg_idx];
                arg_idx += 1;
                break :blk v;
            } else 0;
            var nbuf: [32]u8 = undefined;
            switch (spec) {
                'd', 'i' => {
                    const v: i32 = @truncate(@as(isize, @bitCast(raw)));
                    const s = std.fmt.bufPrint(&nbuf, "{d}", .{v}) catch "";
                    const c = @min(s.len, cap - 1 - out);
                    @memcpy(dst[out .. out + c], s[0..c]);
                    out += c;
                },
                'u' => {
                    const v: u32 = @truncate(raw);
                    const s = std.fmt.bufPrint(&nbuf, "{d}", .{v}) catch "";
                    const c = @min(s.len, cap - 1 - out);
                    @memcpy(dst[out .. out + c], s[0..c]);
                    out += c;
                },
                'x' => {
                    const v: u32 = @truncate(raw);
                    const s = std.fmt.bufPrint(&nbuf, "{x}", .{v}) catch "";
                    const c = @min(s.len, cap - 1 - out);
                    @memcpy(dst[out .. out + c], s[0..c]);
                    out += c;
                },
                'X' => {
                    const v: u32 = @truncate(raw);
                    const s = std.fmt.bufPrint(&nbuf, "{X}", .{v}) catch "";
                    const c = @min(s.len, cap - 1 - out);
                    @memcpy(dst[out .. out + c], s[0..c]);
                    out += c;
                },
                's' => {
                    const p: ?[*:0]const u8 = if (raw != 0) @ptrFromInt(raw) else null;
                    const s = core.sliceFromZ(p);
                    const c = @min(s.len, cap - 1 - out);
                    @memcpy(dst[out .. out + c], s[0..c]);
                    out += c;
                },
                'c' => {
                    dst[out] = @truncate(raw);
                    out += 1;
                },
                else => {},
            }
        } else {
            dst[out] = f[i];
            out += 1;
            i += 1;
        }
    }
    dst[out] = 0;
    return @intCast(out);
}

fn formatVaSlotsW(dst: [*]u16, cap: usize, f: []const u16, slots: ?[*]const usize) i32 {
    var out: usize = 0;
    var i: usize = 0;
    var arg_idx: usize = 0;
    while (i < f.len and out + 1 < cap) {
        if (f[i] == '%' and i + 1 < f.len) {
            i += 1;
            if (f[i] == '%') {
                dst[out] = '%';
                out += 1;
                i += 1;
                continue;
            }
            while (i < f.len and (f[i] == '-' or f[i] == '+' or f[i] == '0' or (f[i] >= '1' and f[i] <= '9') or f[i] == 'l')) : (i += 1) {}
            if (i >= f.len) break;
            const spec = f[i];
            i += 1;
            const raw: usize = if (slots) |s| blk: {
                const v = s[arg_idx];
                arg_idx += 1;
                break :blk v;
            } else 0;
            var nbuf: [32]u8 = undefined;
            switch (spec) {
                'd', 'i' => {
                    const v: i32 = @truncate(@as(isize, @bitCast(raw)));
                    const s = std.fmt.bufPrint(&nbuf, "{d}", .{v}) catch "";
                    const c = @min(s.len, cap - 1 - out);
                    for (0..c) |k| dst[out + k] = s[k];
                    out += c;
                },
                'u' => {
                    const v: u32 = @truncate(raw);
                    const s = std.fmt.bufPrint(&nbuf, "{d}", .{v}) catch "";
                    const c = @min(s.len, cap - 1 - out);
                    for (0..c) |k| dst[out + k] = s[k];
                    out += c;
                },
                'x' => {
                    const v: u32 = @truncate(raw);
                    const s = std.fmt.bufPrint(&nbuf, "{x}", .{v}) catch "";
                    const c = @min(s.len, cap - 1 - out);
                    for (0..c) |k| dst[out + k] = s[k];
                    out += c;
                },
                's' => {
                    const p: ?[*:0]const u16 = if (raw != 0) @ptrFromInt(raw) else null;
                    const s = core.sliceFromZW(p);
                    const c = @min(s.len, cap - 1 - out);
                    @memcpy(dst[out .. out + c], s[0..c]);
                    out += c;
                },
                else => {},
            }
        } else {
            dst[out] = f[i];
            out += 1;
            i += 1;
        }
    }
    dst[out] = 0;
    return @intCast(out);
}

pub export fn wvnsprintfA(dst: ?[*]u8, cch_limit: i32, fmt: ?[*:0]const u8, arglist: ?*const anyopaque) callconv(win_cc) i32 {
    const d = dst orelse return -1;
    if (cch_limit <= 0) return 0;
    const slots: ?[*]const usize = if (arglist) |a| @ptrCast(@alignCast(a)) else null;
    return formatVaSlotsA(d, @intCast(cch_limit), core.sliceFromZ(fmt), slots);
}

pub export fn wvnsprintfW(dst: ?[*]u16, cch_limit: i32, fmt: ?[*:0]const u16, arglist: ?*const anyopaque) callconv(win_cc) i32 {
    const d = dst orelse return -1;
    if (cch_limit <= 0) return 0;
    const slots: ?[*]const usize = if (arglist) |a| @ptrCast(@alignCast(a)) else null;
    return formatVaSlotsW(d, @intCast(cch_limit), core.sliceFromZW(fmt), slots);
}

const wnsprintfAEntry = if (use_win64_va) struct {
    fn f() callconv(.naked) void {
        asm volatile (
            \\movq %%r9, 32(%%rsp)
            \\leaq 32(%%rsp), %%r9
            \\jmp %[target:P]
            :
            : [target] "X" (&wvnsprintfA),
        );
    }
}.f else struct {
    fn f(dst: ?[*]u8, cch_limit: i32, fmt: ?[*:0]const u8, ...) callconv(.c) i32 {
        const d = dst orelse return -1;
        if (cch_limit <= 0) return 0;
        const cap: usize = @intCast(cch_limit);
        const s_fmt = core.sliceFromZ(fmt);
        var ap = @cVaStart();
        defer @cVaEnd(&ap);
        var slots: [16]usize = @splat(0);
        var count: usize = 0;
        var idx: usize = 0;
        while (idx < s_fmt.len and count < slots.len) : (idx += 1) {
            if (s_fmt[idx] == '%' and idx + 1 < s_fmt.len) {
                idx += 1;
                if (s_fmt[idx] == '%') continue;
                while (idx < s_fmt.len and (s_fmt[idx] == '-' or s_fmt[idx] == '+' or s_fmt[idx] == '0' or (s_fmt[idx] >= '1' and s_fmt[idx] <= '9') or s_fmt[idx] == 'l')) : (idx += 1) {}
                if (idx >= s_fmt.len) break;
                slots[count] = switch (s_fmt[idx]) {
                    's' => if (@cVaArg(&ap, ?[*:0]const u8)) |p| @intFromPtr(p) else 0,
                    else => @bitCast(@as(isize, @cVaArg(&ap, i32))),
                };
                count += 1;
            }
        }
        return formatVaSlotsA(d, cap, s_fmt, &slots);
    }
}.f;

const wnsprintfWEntry = if (use_win64_va) struct {
    fn f() callconv(.naked) void {
        asm volatile (
            \\movq %%r9, 32(%%rsp)
            \\leaq 32(%%rsp), %%r9
            \\jmp %[target:P]
            :
            : [target] "X" (&wvnsprintfW),
        );
    }
}.f else struct {
    fn f(dst: ?[*]u16, cch_limit: i32, fmt: ?[*:0]const u16, ...) callconv(.c) i32 {
        const d = dst orelse return -1;
        if (cch_limit <= 0) return 0;
        const cap: usize = @intCast(cch_limit);
        const s_fmt = core.sliceFromZW(fmt);
        var ap = @cVaStart();
        defer @cVaEnd(&ap);
        var slots: [16]usize = @splat(0);
        var count: usize = 0;
        var idx: usize = 0;
        while (idx < s_fmt.len and count < slots.len) : (idx += 1) {
            if (s_fmt[idx] == '%' and idx + 1 < s_fmt.len) {
                idx += 1;
                if (s_fmt[idx] == '%') continue;
                while (idx < s_fmt.len and (s_fmt[idx] == '-' or s_fmt[idx] == '+' or s_fmt[idx] == '0' or (s_fmt[idx] >= '1' and s_fmt[idx] <= '9') or s_fmt[idx] == 'l')) : (idx += 1) {}
                if (idx >= s_fmt.len) break;
                slots[count] = switch (s_fmt[idx]) {
                    's' => if (@cVaArg(&ap, ?[*:0]const u16)) |p| @intFromPtr(p) else 0,
                    else => @bitCast(@as(isize, @cVaArg(&ap, i32))),
                };
                count += 1;
            }
        }
        return formatVaSlotsW(d, cap, s_fmt, &slots);
    }
}.f;

comptime {
    @export(&wnsprintfAEntry, .{ .name = "wnsprintfA" });
    @export(&wnsprintfWEntry, .{ .name = "wnsprintfW" });
}

// ============================================================================
// URL Utilities (A & W)
// ============================================================================

pub export fn UrlCanonicalizeA(url: ?[*:0]const u8, dst: ?[*]u8, pcch: ?*u32, _: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var tmp: [1024]u8 = undefined;
    const n = core.urlCanonicalizeSlice(core.sliceFromZ(url), &tmp) orelse return abi.E_FAIL;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyStrA(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlCanonicalizeW(url: ?[*:0]const u16, dst: ?[*]u16, pcch: ?*u32, _: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var abuf: [1024]u8 = undefined;
    var tmp: [1024]u8 = undefined;
    const n = core.urlCanonicalizeSlice(core.wToAsciiSlice(core.sliceFromZW(url), &abuf), &tmp) orelse return abi.E_FAIL;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyAsciiToW(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlCombineA(base: ?[*:0]const u8, rel: ?[*:0]const u8, dst: ?[*]u8, pcch: ?*u32, _: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var tmp: [1024]u8 = undefined;
    const n = core.urlCombineSlice(core.sliceFromZ(base), core.sliceFromZ(rel), &tmp) orelse return abi.E_FAIL;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyStrA(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlCombineW(base: ?[*:0]const u16, rel: ?[*:0]const u16, dst: ?[*]u16, pcch: ?*u32, _: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var ba: [512]u8 = undefined;
    var ra: [512]u8 = undefined;
    var tmp: [1024]u8 = undefined;
    const n = core.urlCombineSlice(core.wToAsciiSlice(core.sliceFromZW(base), &ba), core.wToAsciiSlice(core.sliceFromZW(rel), &ra), &tmp) orelse return abi.E_FAIL;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyAsciiToW(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlEscapeA(url: ?[*:0]const u8, dst: ?[*]u8, pcch: ?*u32, flags: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var tmp: [1024]u8 = undefined;
    const n = core.urlEscapeSlice(core.sliceFromZ(url), &tmp, flags) orelse return abi.E_FAIL;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyStrA(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlEscapeW(url: ?[*:0]const u16, dst: ?[*]u16, pcch: ?*u32, flags: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var abuf: [512]u8 = undefined;
    var tmp: [1024]u8 = undefined;
    const n = core.urlEscapeSlice(core.wToAsciiSlice(core.sliceFromZW(url), &abuf), &tmp, flags) orelse return abi.E_FAIL;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyAsciiToW(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlUnescapeA(url: ?[*:0]u8, dst: ?[*]u8, pcch: ?*u32, flags: u32) callconv(win_cc) i32 {
    const src = url orelse return abi.E_INVALIDARG;
    var tmp: [1024]u8 = undefined;
    const n = core.urlUnescapeSlice(core.sliceFromZ(src), &tmp) orelse return abi.E_FAIL;
    if ((flags & 0x00100000) != 0) { // URL_UNESCAPE_INPLACE
        _ = core.copyStrA(src, n + 1, tmp[0..n]);
        return abi.S_OK;
    }
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyStrA(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlUnescapeW(url: ?[*:0]u16, dst: ?[*]u16, pcch: ?*u32, flags: u32) callconv(win_cc) i32 {
    const src = url orelse return abi.E_INVALIDARG;
    var abuf: [1024]u8 = undefined;
    var tmp: [1024]u8 = undefined;
    const n = core.urlUnescapeSlice(core.wToAsciiSlice(core.sliceFromZW(src), &abuf), &tmp) orelse return abi.E_FAIL;
    if ((flags & 0x00100000) != 0) {
        _ = core.copyAsciiToW(src, n + 1, tmp[0..n]);
        return abi.S_OK;
    }
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyAsciiToW(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlIsA(url: ?[*:0]const u8, url_is: u32) callconv(win_cc) i32 {
    return core.urlIsSlice(core.sliceFromZ(url), url_is);
}

pub export fn UrlIsW(url: ?[*:0]const u16, url_is: u32) callconv(win_cc) i32 {
    var abuf: [512]u8 = undefined;
    return core.urlIsSlice(core.wToAsciiSlice(core.sliceFromZW(url), &abuf), url_is);
}

pub export fn UrlGetPartA(url: ?[*:0]const u8, dst: ?[*]u8, pcch: ?*u32, part: u32, _: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var tmp: [512]u8 = undefined;
    const n = core.urlGetPartSlice(core.sliceFromZ(url), part, &tmp) orelse return abi.E_FAIL;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyStrA(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlGetPartW(url: ?[*:0]const u16, dst: ?[*]u16, pcch: ?*u32, part: u32, _: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var abuf: [512]u8 = undefined;
    var tmp: [512]u8 = undefined;
    const n = core.urlGetPartSlice(core.wToAsciiSlice(core.sliceFromZW(url), &abuf), part, &tmp) orelse return abi.E_FAIL;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyAsciiToW(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn PathCreateFromUrlA(url: ?[*:0]const u8, dst: ?[*]u8, pcch: ?*u32, _: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var tmp: [512]u8 = undefined;
    const n = core.pathCreateFromUrlSlice(core.sliceFromZ(url), &tmp) orelse return abi.E_INVALIDARG;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyStrA(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn PathCreateFromUrlW(url: ?[*:0]const u16, dst: ?[*]u16, pcch: ?*u32, _: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var abuf: [512]u8 = undefined;
    var tmp: [512]u8 = undefined;
    const n = core.pathCreateFromUrlSlice(core.wToAsciiSlice(core.sliceFromZW(url), &abuf), &tmp) orelse return abi.E_INVALIDARG;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyAsciiToW(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlCreateFromPathA(path: ?[*:0]const u8, dst: ?[*]u8, pcch: ?*u32, _: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var tmp: [512]u8 = undefined;
    const n = core.urlCreateFromPathSlice(core.sliceFromZ(path), &tmp) orelse return abi.E_INVALIDARG;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyStrA(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

pub export fn UrlCreateFromPathW(path: ?[*:0]const u16, dst: ?[*]u16, pcch: ?*u32, _: u32) callconv(win_cc) i32 {
    const out = dst orelse return abi.E_INVALIDARG;
    const cap = pcch orelse return abi.E_INVALIDARG;
    var abuf: [512]u8 = undefined;
    var tmp: [512]u8 = undefined;
    const n = core.urlCreateFromPathSlice(core.wToAsciiSlice(core.sliceFromZW(path), &abuf), &tmp) orelse return abi.E_INVALIDARG;
    if (cap.* <= n) {
        cap.* = @intCast(n + 1);
        return abi.E_POINTER;
    }
    _ = core.copyAsciiToW(out, cap.*, tmp[0..n]);
    cap.* = @intCast(n);
    return abi.S_OK;
}

// ============================================================================
// HashData, SHCreateMemStream, SH Registry, AssocQueryString
// ============================================================================

pub export fn HashData(pb_data: ?[*]const u8, cb_data: u32, pb_hash: ?[*]u8, cb_hash: u32) callconv(win_cc) i32 {
    return core.hashData(pb_data, cb_data, pb_hash, cb_hash);
}

pub export fn SHCreateMemStream(p_init: ?[*]const u8, cb_init: u32) callconv(win_cc) ?*anyopaque {
    return core.shCreateMemStream(p_init, cb_init);
}

pub export fn SHGetValueA(hkey: usize, subkey: ?[*:0]const u8, valname: ?[*:0]const u8, pdw_type: ?*u32, pv_data: ?[*]u8, pcb_data: ?*u32) callconv(win_cc) u32 {
    return core.shGetValueRaw(hkey, core.sliceFromZ(subkey), core.sliceFromZ(valname), pdw_type, pv_data, pcb_data);
}

pub export fn SHGetValueW(hkey: usize, subkey: ?[*:0]const u16, valname: ?[*:0]const u16, pdw_type: ?*u32, pv_data: ?[*]u8, pcb_data: ?*u32) callconv(win_cc) u32 {
    var sk: [128]u8 = undefined;
    var vn: [64]u8 = undefined;
    return core.shGetValueRaw(hkey, core.wToAsciiSlice(core.sliceFromZW(subkey), &sk), core.wToAsciiSlice(core.sliceFromZW(valname), &vn), pdw_type, pv_data, pcb_data);
}

pub export fn SHSetValueA(hkey: usize, subkey: ?[*:0]const u8, valname: ?[*:0]const u8, dw_type: u32, pv_data: ?[*]const u8, cb_data: u32) callconv(win_cc) u32 {
    return core.shSetValueRaw(hkey, core.sliceFromZ(subkey), core.sliceFromZ(valname), dw_type, pv_data, cb_data);
}

pub export fn SHSetValueW(hkey: usize, subkey: ?[*:0]const u16, valname: ?[*:0]const u16, dw_type: u32, pv_data: ?[*]const u8, cb_data: u32) callconv(win_cc) u32 {
    var sk: [128]u8 = undefined;
    var vn: [64]u8 = undefined;
    return core.shSetValueRaw(hkey, core.wToAsciiSlice(core.sliceFromZW(subkey), &sk), core.wToAsciiSlice(core.sliceFromZW(valname), &vn), dw_type, pv_data, cb_data);
}

pub export fn SHDeleteKeyA(hkey: usize, subkey: ?[*:0]const u8) callconv(win_cc) u32 {
    return core.shDeleteKeyRaw(hkey, core.sliceFromZ(subkey));
}

pub export fn SHDeleteKeyW(hkey: usize, subkey: ?[*:0]const u16) callconv(win_cc) u32 {
    var sk: [128]u8 = undefined;
    return core.shDeleteKeyRaw(hkey, core.wToAsciiSlice(core.sliceFromZW(subkey), &sk));
}

pub export fn SHDeleteValueA(hkey: usize, subkey: ?[*:0]const u8, valname: ?[*:0]const u8) callconv(win_cc) u32 {
    return core.shDeleteValueRaw(hkey, core.sliceFromZ(subkey), core.sliceFromZ(valname));
}

pub export fn SHDeleteValueW(hkey: usize, subkey: ?[*:0]const u16, valname: ?[*:0]const u16) callconv(win_cc) u32 {
    var sk: [128]u8 = undefined;
    var vn: [64]u8 = undefined;
    return core.shDeleteValueRaw(hkey, core.wToAsciiSlice(core.sliceFromZW(subkey), &sk), core.wToAsciiSlice(core.sliceFromZW(valname), &vn));
}

pub export fn AssocQueryStringA(_: u32, str_type: u32, assoc: ?[*:0]const u8, _: ?[*:0]const u8, out: ?[*]u8, pcch_out: ?*u32) callconv(win_cc) i32 {
    const cap = pcch_out orelse return abi.E_INVALIDARG;
    const val = core.assocQueryStringSlice(str_type, core.sliceFromZ(assoc)) orelse return core.HRESULT_FROM_WIN32_ERROR_NOT_FOUND;
    const needed: u32 = @intCast(val.len + 1);
    if (out == null) {
        cap.* = needed;
        return abi.S_FALSE;
    }
    if (cap.* < needed) {
        cap.* = needed;
        return core.HRESULT_FROM_WIN32_ERROR_INSUFFICIENT_BUFFER;
    }
    _ = core.copyStrA(out.?, cap.*, val);
    cap.* = needed;
    return abi.S_OK;
}

pub export fn AssocQueryStringW(_: u32, str_type: u32, assoc: ?[*:0]const u16, _: ?[*:0]const u16, out: ?[*]u16, pcch_out: ?*u32) callconv(win_cc) i32 {
    const cap = pcch_out orelse return abi.E_INVALIDARG;
    var abuf: [64]u8 = undefined;
    const val = core.assocQueryStringSlice(str_type, core.wToAsciiSlice(core.sliceFromZW(assoc), &abuf)) orelse return core.HRESULT_FROM_WIN32_ERROR_NOT_FOUND;
    const needed: u32 = @intCast(val.len + 1);
    if (out == null) {
        cap.* = needed;
        return abi.S_FALSE;
    }
    if (cap.* < needed) {
        cap.* = needed;
        return core.HRESULT_FROM_WIN32_ERROR_INSUFFICIENT_BUFFER;
    }
    _ = core.copyAsciiToW(out.?, cap.*, val);
    cap.* = needed;
    return abi.S_OK;
}

test "Vodka PE shlwapi path, string, URL, HashData, and wnsprintf" {
    const p: [*:0]const u8 = "C:\\Windows\\System32\\vodka.dll";
    try std.testing.expectEqualStrings("vodka.dll", std.mem.span(PathFindFileNameA(p).?));
    try std.testing.expectEqualStrings(".dll", std.mem.span(PathFindExtensionA(p).?));
    try std.testing.expectEqual(@as(i32, 0), StrCmpICA("Vodka", "VODKA"));

    var hex_val: i32 = 0;
    try std.testing.expectEqual(@as(i32, 1), StrToIntExA("0x2A", 1, &hex_val));
    try std.testing.expectEqual(@as(i32, 42), hex_val);

    var fmt_buf: [64]u8 = @splat(0);
    const n = wnsprintfAEntry(&fmt_buf, 64, "v=%d name=%s", @as(i32, 7), @as([*:0]const u8, "vodka"));
    try std.testing.expectEqualStrings("v=7 name=vodka", fmt_buf[0..@intCast(n)]);

    var h1: [8]u8 = @splat(0);
    var h2: [8]u8 = @splat(0);
    try std.testing.expectEqual(abi.S_OK, HashData("abc", 3, &h1, 8));
    try std.testing.expectEqual(abi.S_OK, HashData("abc", 3, &h2, 8));
    try std.testing.expectEqualSlices(u8, &h1, &h2);
}
