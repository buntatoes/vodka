// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE nddeapi.dll (x86_64, i386, aarch64).
// From-scratch Network DDE Share Management API.

const std = @import("std");
const builtin = @import("builtin");
const utf16 = @import("vodka_dll_common").utf16;
const sc = @import("sys_services_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = sc.win_cc;
const DllBool = sc.DllBool;

pub const NDDE_NO_ERROR: u32 = 0;
pub const NDDE_INVALID_SHARE: u32 = 17;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return sc.dllTrue();
}

pub export fn NDdeShareAddA(_: ?[*:0]const u8, _: u32, _: ?*anyopaque, buf: ?[*]const u8, _: u32) callconv(win_cc) u32 {
    const p = buf orelse return NDDE_INVALID_SHARE;
    const name_ptr: ?[*:0]const u8 = @as(*const ?[*:0]const u8, @ptrCast(@alignCast(p + 4))).*;
    const n = name_ptr orelse return NDDE_INVALID_SHARE;
    return sc.nddeShareAdd(n[0..utf16.lenA(n)]);
}

pub export fn NDdeShareAddW(_: ?[*:0]const u16, _: u32, _: ?*anyopaque, buf: ?[*]const u8, _: u32) callconv(win_cc) u32 {
    const p = buf orelse return NDDE_INVALID_SHARE;
    const name_ptr: ?[*:0]const u16 = @as(*const ?[*:0]const u16, @ptrCast(@alignCast(p + 4))).*;
    const nw = name_ptr orelse return NDDE_INVALID_SHARE;
    var abuf: [64]u8 = undefined;
    const len = utf16.utf16ToAsciiBuf(nw[0..utf16.lenW(nw)], &abuf);
    return sc.nddeShareAdd(abuf[0..len]);
}

pub export fn NDdeShareDelA(_: ?[*:0]const u8, name: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    const n = name orelse return NDDE_INVALID_SHARE;
    return sc.nddeShareDel(n[0..utf16.lenA(n)]);
}

pub export fn NDdeShareDelW(_: ?[*:0]const u16, name: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    const nw = name orelse return NDDE_INVALID_SHARE;
    var abuf: [64]u8 = undefined;
    const len = utf16.utf16ToAsciiBuf(nw[0..utf16.lenW(nw)], &abuf);
    return sc.nddeShareDel(abuf[0..len]);
}

pub export fn NDdeShareEnumA(_: ?[*:0]const u8, _: u32, _: ?[*]u8, _: u32, entries: ?*u32, total: ?*u32) callconv(win_cc) u32 {
    if (entries) |e| e.* = 0;
    if (total) |t| t.* = 0;
    return NDDE_NO_ERROR;
}

pub export fn NDdeShareEnumW(_: ?[*:0]const u16, _: u32, _: ?[*]u8, _: u32, entries: ?*u32, total: ?*u32) callconv(win_cc) u32 {
    if (entries) |e| e.* = 0;
    if (total) |t| t.* = 0;
    return NDDE_NO_ERROR;
}

pub export fn NDdeShareGetInfoA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: ?[*]u8, _: u32, total: ?*u32, items: ?*u16) callconv(win_cc) u32 {
    if (total) |t| t.* = 0;
    if (items) |i| i.* = 0;
    return 23; // NDDE_SHARE_NOT_EXIST
}

pub export fn NDdeShareGetInfoW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: ?[*]u8, _: u32, total: ?*u32, items: ?*u16) callconv(win_cc) u32 {
    if (total) |t| t.* = 0;
    if (items) |i| i.* = 0;
    return 23;
}

pub export fn NDdeShareSetInfoA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: ?[*]const u8, _: u32, _: u16) callconv(win_cc) u32 {
    return NDDE_NO_ERROR;
}

pub export fn NDdeShareSetInfoW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: ?[*]const u8, _: u32, _: u16) callconv(win_cc) u32 {
    return NDDE_NO_ERROR;
}

pub export fn NDdeGetErrorStringA(err: u32, dst: ?[*]u8, cch: u32) callconv(win_cc) u32 {
    const out = dst orelse return 16;
    if (cch == 0) return 16;
    const msg: []const u8 = if (err == 0) "No error" else "Network DDE error";
    _ = sc.copyAsciiZ(out[0..cch], msg);
    return NDDE_NO_ERROR;
}

pub export fn NDdeGetErrorStringW(err: u32, dst: ?[*]u16, cch: u32) callconv(win_cc) u32 {
    const out = dst orelse return 16;
    if (cch == 0) return 16;
    const msg: []const u8 = if (err == 0) "No error" else "Network DDE error";
    _ = sc.copyAsciiToUtf16Z(out[0..cch], msg);
    return NDDE_NO_ERROR;
}

pub export fn NDdeIsValidShareNameA(name: ?[*:0]const u8) callconv(win_cc) DllBool {
    const n = name orelse return sc.dllFalse();
    const len = utf16.lenA(n);
    return if (len > 0 and len < 64) sc.dllTrue() else sc.dllFalse();
}

pub export fn NDdeIsValidShareNameW(name: ?[*:0]const u16) callconv(win_cc) DllBool {
    const n = name orelse return sc.dllFalse();
    const len = utf16.lenW(n);
    return if (len > 0 and len < 64) sc.dllTrue() else sc.dllFalse();
}

pub export fn NDdeIsValidAppTopicListA(list: ?[*:0]const u8) callconv(win_cc) DllBool {
    return if (list != null and utf16.lenA(list) > 0) sc.dllTrue() else sc.dllFalse();
}

pub export fn NDdeIsValidAppTopicListW(list: ?[*:0]const u16) callconv(win_cc) DllBool {
    return if (list != null and utf16.lenW(list) > 0) sc.dllTrue() else sc.dllFalse();
}

pub export fn NDdeGetShareSecurityA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: ?*anyopaque, _: u32, needed: ?*u32) callconv(win_cc) u32 {
    if (needed) |n| n.* = 0;
    return NDDE_NO_ERROR;
}

pub export fn NDdeGetShareSecurityW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: ?*anyopaque, _: u32, needed: ?*u32) callconv(win_cc) u32 {
    if (needed) |n| n.* = 0;
    return NDDE_NO_ERROR;
}

pub export fn NDdeSetShareSecurityA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return NDDE_NO_ERROR;
}

pub export fn NDdeSetShareSecurityW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: ?*anyopaque) callconv(win_cc) u32 {
    return NDDE_NO_ERROR;
}

pub export fn NDdeGetTrustedShareA(_: ?[*:0]const u8, _: ?[*:0]const u8, opts: ?*u32, ser1: ?*u32, ser2: ?*u32) callconv(win_cc) u32 {
    if (opts) |p| p.* = 0;
    if (ser1) |p| p.* = 0;
    if (ser2) |p| p.* = 0;
    return NDDE_NO_ERROR;
}

pub export fn NDdeGetTrustedShareW(_: ?[*:0]const u16, _: ?[*:0]const u16, opts: ?*u32, ser1: ?*u32, ser2: ?*u32) callconv(win_cc) u32 {
    if (opts) |p| p.* = 0;
    if (ser1) |p| p.* = 0;
    if (ser2) |p| p.* = 0;
    return NDDE_NO_ERROR;
}

pub export fn NDdeSetTrustedShareA(_: ?[*:0]const u8, name: ?[*:0]const u8, opts: u32) callconv(win_cc) u32 {
    const n = name orelse return NDDE_INVALID_SHARE;
    return sc.nddeShareSetTrusted(n[0..utf16.lenA(n)], opts != 0);
}

pub export fn NDdeSetTrustedShareW(_: ?[*:0]const u16, name: ?[*:0]const u16, opts: u32) callconv(win_cc) u32 {
    const nw = name orelse return NDDE_INVALID_SHARE;
    var abuf: [64]u8 = undefined;
    const len = utf16.utf16ToAsciiBuf(nw[0..utf16.lenW(nw)], &abuf);
    return sc.nddeShareSetTrusted(abuf[0..len], opts != 0);
}

pub export fn NDdeTrustedShareEnumA(_: ?[*:0]const u8, _: u32, _: ?[*]u8, _: u32, entries: ?*u32, total: ?*u32) callconv(win_cc) u32 {
    if (entries) |e| e.* = 0;
    if (total) |t| t.* = 0;
    return NDDE_NO_ERROR;
}

pub export fn NDdeTrustedShareEnumW(_: ?[*:0]const u16, _: u32, _: ?[*]u8, _: u32, entries: ?*u32, total: ?*u32) callconv(win_cc) u32 {
    if (entries) |e| e.* = 0;
    if (total) |t| t.* = 0;
    return NDDE_NO_ERROR;
}
