// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mapi32.dll (x86_64, i386, aarch64).
// From-scratch Extended & Simple MAPI messaging, linked buffer allocator, and utility library.

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn DllGetClassObject(_: ?*const ec.Guid, _: ?*const ec.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return ec.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return ec.S_FALSE;
}

// Core MAPI Initialization & Memory
pub export fn MAPIInitialize(init_ptr: ?*anyopaque) callconv(win_cc) i32 {
    return ec.mapiInitialize(init_ptr);
}

pub export fn MAPIUninitialize() callconv(win_cc) void {
    ec.mapiUninitialize();
}

pub export fn MAPIAllocateBuffer(cb: u32, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return ec.E_INVALIDARG;
    out.* = ec.heapAlloc(cb, null);
    return if (out.* != null) ec.S_OK else ec.E_OUTOFMEMORY;
}

pub export fn MAPIAllocateMore(cb: u32, parent: ?*anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return ec.E_INVALIDARG;
    out.* = ec.heapAlloc(cb, parent);
    return if (out.* != null) ec.S_OK else ec.E_OUTOFMEMORY;
}

pub export fn MAPIFreeBuffer(ptr: ?*anyopaque) callconv(win_cc) u32 {
    _ = ec.heapFree(ptr);
    return 0;
}

// Simple & Extended MAPI Sessions / Mail
pub export fn MAPILogon(_: usize, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: u32, lplh_session: ?*usize) callconv(win_cc) u32 {
    return ec.mapiLogon(lplh_session);
}

pub export fn MAPILogonEx(_: usize, _: ?*const anyopaque, _: ?*const anyopaque, _: u32, pp_session: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_session orelse return ec.E_INVALIDARG;
    out.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn MAPILogoff(lh_session: usize, _: usize, _: u32, _: u32) callconv(win_cc) u32 {
    return ec.mapiLogoff(lh_session);
}

pub export fn MAPISendMail(lh_session: usize, _: usize, msg: ?*const anyopaque, _: u32, _: u32) callconv(win_cc) u32 {
    return ec.mapiSendMail(lh_session, msg);
}

pub export fn MAPISendMailW(lh_session: usize, _: usize, msg: ?*const anyopaque, _: u32, _: u32) callconv(win_cc) u32 {
    return ec.mapiSendMail(lh_session, msg);
}

pub export fn MAPISendDocuments(_: usize, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    return ec.MAPI_SUCCESS_SUCCESS;
}

pub export fn MAPISaveMail(_: usize, _: usize, _: ?*const anyopaque, _: u32, _: u32, _: ?[*:0]u8) callconv(win_cc) u32 {
    return ec.MAPI_E_NOT_SUPPORTED;
}

pub export fn MAPIReadMail(_: usize, _: usize, _: ?[*:0]const u8, _: u32, _: u32, pp_msg: ?*?*anyopaque) callconv(win_cc) u32 {
    if (pp_msg) |p| p.* = null;
    return ec.MAPI_E_NO_MESSAGES;
}

pub export fn MAPIFindNext(_: usize, _: usize, _: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: u32, _: ?[*:0]u8) callconv(win_cc) u32 {
    return ec.MAPI_E_NO_MESSAGES;
}

pub export fn MAPIDeleteMail(_: usize, _: usize, _: ?[*:0]const u8, _: u32, _: u32) callconv(win_cc) u32 {
    return ec.MAPI_E_NO_MESSAGES;
}

pub export fn MAPIAddress(_: usize, _: usize, _: ?[*:0]const u8, _: u32, _: ?[*:0]const u8, _: u32, _: ?*anyopaque, _: u32, _: u32, count: ?*u32, recips: ?*?*anyopaque) callconv(win_cc) u32 {
    if (count) |c| c.* = 0;
    if (recips) |r| r.* = null;
    return ec.MAPI_E_NOT_SUPPORTED;
}

pub export fn MAPIDetails(_: usize, _: usize, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) u32 {
    return ec.MAPI_E_NOT_SUPPORTED;
}

pub export fn MAPIResolveName(_: usize, _: usize, _: ?[*:0]const u8, _: u32, _: u32, pp_recip: ?*?*anyopaque) callconv(win_cc) u32 {
    if (pp_recip) |p| p.* = null;
    return ec.MAPI_E_NOT_SUPPORTED;
}

pub export fn MAPIAdminProfiles(_: u32, pp_admin: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_admin) |p| p.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn MAPIOpenLocalFormContainer(pp_fc: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_fc) |p| p.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}

pub export fn MAPIGetDefaultMalloc() callconv(win_cc) ?*anyopaque {
    return &ec.g_generic_dispatch_obj;
}

// MAPI Utility & Conversion Helpers
pub export fn HexFromBin(src: ?[*]const u8, cb: i32, dst: ?[*]u8) callconv(win_cc) void {
    const s = src orelse return;
    const d = dst orelse return;
    if (cb < 0) return;
    const n: usize = @intCast(cb);
    const hex = "0123456789ABCDEF";
    for (0..n) |i| {
        d[i * 2] = hex[s[i] >> 4];
        d[i * 2 + 1] = hex[s[i] & 0x0F];
    }
    d[n * 2] = 0;
}

fn hexVal(ch: u8) ?u8 {
    return switch (ch) {
        '0'...'9' => ch - '0',
        'a'...'f' => ch - 'a' + 10,
        'A'...'F' => ch - 'A' + 10,
        else => null,
    };
}

pub export fn FBinFromHex(src: ?[*:0]const u8, dst: ?[*]u8) callconv(win_cc) DllBool {
    const s = ec.sliceFromCString(src);
    const d = dst orelse return ec.dllFalse();
    if ((s.len & 1) != 0) return ec.dllFalse();
    var i: usize = 0;
    while (i < s.len) : (i += 2) {
        const hi = hexVal(s[i]) orelse return ec.dllFalse();
        const lo = hexVal(s[i + 1]) orelse return ec.dllFalse();
        d[i / 2] = (hi << 4) | lo;
    }
    return ec.dllTrue();
}

pub export fn SwapPlong(ptr: ?[*]u32, count: u32) callconv(win_cc) void {
    const p = ptr orelse return;
    for (0..count) |i| p[i] = @byteSwap(p[i]);
}

pub export fn SwapPword(ptr: ?[*]u16, count: u32) callconv(win_cc) void {
    const p = ptr orelse return;
    for (0..count) |i| p[i] = @byteSwap(p[i]);
}

pub export fn UFromSz(sz: ?[*:0]const u8) callconv(win_cc) u32 {
    const s = ec.sliceFromCString(sz);
    var acc: u32 = 0;
    for (s) |ch| {
        if (ch < '0' or ch > '9') break;
        acc = acc *% 10 +% (ch - '0');
    }
    return acc;
}

pub export fn UlFromSzHex(sz: ?[*:0]const u16) callconv(win_cc) u32 {
    const s = ec.sliceFromWString(sz);
    var acc: u32 = 0;
    for (s) |ch| {
        if (ch >= 0x80) break;
        const d = hexVal(@truncate(ch)) orelse break;
        acc = (acc << 4) | d;
    }
    return acc;
}

pub export fn FtAddFt(a: u64, b: u64) callconv(win_cc) u64 {
    return a +% b;
}
pub export fn FtSubFt(a: u64, b: u64) callconv(win_cc) u64 {
    return a -% b;
}
pub export fn FtMulDw(mul: u32, ft: u64) callconv(win_cc) u64 {
    return ft *% mul;
}
pub export fn FtMulDwDw(a: u32, b: u32) callconv(win_cc) u64 {
    return @as(u64, a) * @as(u64, b);
}
pub export fn FtNegFt(a: u64) callconv(win_cc) u64 {
    return 0 -% a;
}

pub export fn UlAddRef(obj: ?*anyopaque) callconv(win_cc) u32 {
    return if (obj) |o| ec.comAddRef(o) else 0;
}
pub export fn UlRelease(obj: ?*anyopaque) callconv(win_cc) u32 {
    return if (obj) |o| ec.comRelease(o) else 0;
}

pub export fn MNLS_lstrlenW(s: ?[*:0]const u16) callconv(win_cc) u32 {
    return @intCast(utf16.lenW(s));
}
pub export fn MNLS_lstrcmpW(a: ?[*:0]const u16, b: ?[*:0]const u16) callconv(win_cc) i32 {
    const sa = ec.sliceFromWString(a);
    const sb = ec.sliceFromWString(b);
    const n = @min(sa.len, sb.len);
    for (0..n) |i| {
        if (sa[i] != sb[i]) return if (sa[i] < sb[i]) -1 else 1;
    }
    if (sa.len == sb.len) return 0;
    return if (sa.len < sb.len) -1 else 1;
}
pub export fn MNLS_lstrcpyW(dst: ?[*]u16, src: ?[*:0]const u16) callconv(win_cc) ?[*]u16 {
    const d = dst orelse return null;
    const s = ec.sliceFromWString(src);
    if (s.len > 0) @memcpy(d[0..s.len], s);
    d[s.len] = 0;
    return d;
}
pub export fn MNLS_CompareStringW(_: u32, _: u32, a: ?[*:0]const u16, _: i32, b: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
    const cmp = MNLS_lstrcmpW(a, b);
    return if (cmp < 0) 1 else if (cmp > 0) 3 else 2; // CSTR_LESS_THAN / EQUAL / GREATER_THAN
}

pub export fn ScInitMapiUtil(_: u32) callconv(win_cc) i32 {
    return ec.S_OK;
}
pub export fn DeinitMapiUtil() callconv(win_cc) void {}
pub export fn FreePadrlist(ptr: ?*anyopaque) callconv(win_cc) void {
    _ = ec.heapFree(ptr);
}
pub export fn FreeProws(ptr: ?*anyopaque) callconv(win_cc) void {
    _ = ec.heapFree(ptr);
}
pub export fn HrDispatchNotifications(_: u32) callconv(win_cc) i32 {
    return ec.S_OK;
}
pub export fn CreateIProp(_: ?*const ec.Guid, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}
pub export fn OpenStreamOnFile(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return ec.E_NOTIMPL;
}
pub export fn WrapCompressedRTFStream(_: ?*anyopaque, _: u32, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return ec.E_NOTIMPL;
}
pub export fn WrapProgress(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = &ec.g_generic_dispatch_obj;
    return ec.S_OK;
}
pub export fn HrThisThreadAdviseSink(sink: ?*anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = sink;
    return ec.S_OK;
}
pub export fn HrQueryAllRows(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: i32, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return ec.S_OK;
}
pub export fn HrGetOneProp(_: ?*anyopaque, _: u32, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return ec.E_NOTIMPL;
}
pub export fn HrSetOneProp(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}
pub export fn FPropExists(_: ?*anyopaque, _: u32) callconv(win_cc) DllBool {
    return ec.dllFalse();
}
pub export fn PpropFindProp(_: ?*anyopaque, _: u32, _: u32) callconv(win_cc) ?*anyopaque {
    return null;
}
pub export fn LpValFindProp(_: u32, _: u32, _: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return null;
}
pub export fn UlPropSize(_: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}
pub export fn ScCountProps(_: i32, _: ?*anyopaque, pcb: ?*u32) callconv(win_cc) i32 {
    if (pcb) |c| c.* = 0;
    return ec.S_OK;
}
pub export fn ScCopyProps(_: i32, _: ?*anyopaque, _: ?*anyopaque, pcb: ?*u32) callconv(win_cc) i32 {
    if (pcb) |c| c.* = 0;
    return ec.S_OK;
}
pub export fn ScRelocProps(_: i32, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, pcb: ?*u32) callconv(win_cc) i32 {
    if (pcb) |c| c.* = 0;
    return ec.S_OK;
}
pub export fn ScDupPropset(_: i32, _: ?*anyopaque, _: ?*anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return ec.S_OK;
}
pub export fn PropCopyMore(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.S_OK;
}
pub export fn FEqualNames(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllFalse();
}
pub export fn IsBadBoundedStringPtr(p: ?[*:0]const u8, _: u32) callconv(win_cc) DllBool {
    return if (p == null) ec.dllTrue() else ec.dllFalse();
}
pub export fn FBadPropTag(_: u32) callconv(win_cc) DllBool {
    return ec.dllFalse();
}
pub export fn FBadProp(p: ?*anyopaque) callconv(win_cc) DllBool {
    return if (p == null) ec.dllTrue() else ec.dllFalse();
}
pub export fn FBadRow(p: ?*anyopaque) callconv(win_cc) DllBool {
    return if (p == null) ec.dllTrue() else ec.dllFalse();
}
pub export fn FBadRowSet(p: ?*anyopaque) callconv(win_cc) DllBool {
    return if (p == null) ec.dllTrue() else ec.dllFalse();
}
pub export fn FBadColumnSet(p: ?*anyopaque) callconv(win_cc) DllBool {
    return if (p == null) ec.dllTrue() else ec.dllFalse();
}
pub export fn FBadEntryList(p: ?*anyopaque) callconv(win_cc) DllBool {
    return if (p == null) ec.dllTrue() else ec.dllFalse();
}
pub export fn FBadRglpszA(p: ?*anyopaque, _: u32) callconv(win_cc) DllBool {
    return if (p == null) ec.dllTrue() else ec.dllFalse();
}
pub export fn FBadRglpszW(p: ?*anyopaque, _: u32) callconv(win_cc) DllBool {
    return if (p == null) ec.dllTrue() else ec.dllFalse();
}
pub export fn FPropContainsProp(_: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) DllBool {
    return ec.dllFalse();
}
pub export fn FPropCompareProp(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllFalse();
}
pub export fn LPropCompareProp(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}
pub export fn CbOfEncoded(sz: ?[*:0]const u8) callconv(win_cc) u32 {
    return @intCast(ec.sliceFromCString(sz).len);
}
pub export fn FGetComponentPath(_: ?[*:0]const u8, _: ?[*:0]const u8, buf: ?[*]u8, max: u32, _: DllBool) callconv(win_cc) DllBool {
    if (buf != null and max > 0) buf.?[0] = 0;
    return ec.dllFalse();
}
pub export fn cmc_query_configuration(_: usize, _: u32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return ec.MAPI_E_NOT_SUPPORTED;
}

test "mapi32 init, linked buffer allocation, logon/send/logoff, hex helpers" {
    try std.testing.expectEqual(ec.S_OK, MAPIInitialize(null));
    var p1: ?*anyopaque = null;
    var p2: ?*anyopaque = null;
    try std.testing.expectEqual(ec.S_OK, MAPIAllocateBuffer(64, &p1));
    try std.testing.expectEqual(ec.S_OK, MAPIAllocateMore(32, p1, &p2));
    try std.testing.expect(p1 != null and p2 != null);
    try std.testing.expectEqual(@as(u32, 0), MAPIFreeBuffer(p1));

    var sess: usize = 0;
    try std.testing.expectEqual(ec.MAPI_SUCCESS_SUCCESS, MAPILogon(0, null, null, 0, 0, &sess));
    var dummy_msg: u32 = 1;
    try std.testing.expectEqual(ec.MAPI_SUCCESS_SUCCESS, MAPISendMail(sess, 0, &dummy_msg, 0, 0));
    try std.testing.expectEqual(ec.MAPI_SUCCESS_SUCCESS, MAPILogoff(sess, 0, 0, 0));

    const bytes = [_]u8{ 0xDE, 0xAD };
    var hex: [8]u8 = undefined;
    HexFromBin(&bytes, 2, &hex);
    try std.testing.expectEqualStrings("DEAD", hex[0..4]);
    var back: [4]u8 = undefined;
    try std.testing.expectEqual(ec.dllTrue(), FBinFromHex(@ptrCast(&hex[0]), &back));
    try std.testing.expectEqualSlices(u8, &bytes, back[0..2]);

    MAPIUninitialize();
}
