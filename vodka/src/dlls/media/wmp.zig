// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wmp.dll (x86_64, i386, aarch64).
// From-scratch Windows Media Player ActiveX / COM server (CLSID_WindowsMediaPlayer -> IWMPPlayer4).

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const utf16 = @import("vodka_dll_common").utf16;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

pub const IID_IWMPPlayer4 = mc.Guid{ .data1 = 0x6C497D62, .data2 = 0x8919, .data3 = 0x413C, .data4 = .{ 0x82, 0xDB, 0xE9, 0x35, 0xFB, 0x3E, 0xC5, 0x84 } };

pub const IWMPPlayer4Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const mc.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    close: *const fn (*anyopaque) callconv(win_cc) i32,
    get_URL: *const fn (*anyopaque, ?*?[*:0]u16) callconv(win_cc) i32,
    put_URL: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    get_playState: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    play: *const fn (*anyopaque) callconv(win_cc) i32,
    pause: *const fn (*anyopaque) callconv(win_cc) i32,
    stop: *const fn (*anyopaque) callconv(win_cc) i32,
    get_volume: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    put_volume: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    get_mute: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    put_mute: *const fn (*anyopaque, i32) callconv(win_cc) i32,
};

const WmpPlayerObject = struct {
    iface: mc.SubIface = .{ .lpVtbl = &g_wmp_vtbl },
    in_use: bool = false,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    play_state: i32 = 1, // 1=Stopped, 2=Paused, 3=Playing
    volume: i32 = 80,
    mute: bool = false,
    url: [128]u16 = @splat(0),
};

var g_wmp_lock: mc.SpinLock = .{};
var g_wmp_pool: [8]WmpPlayerObject = @splat(.{});

fn wmpFromPtr(p: *anyopaque) *WmpPlayerObject {
    const sub: *mc.SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("iface", sub));
}
fn wmpQI(self: *anyopaque, riid: ?*const mc.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return mc.E_POINTER;
    };
    if (id.eql(mc.IID_IUnknown) or id.eql(mc.IID_IDispatch) or id.eql(IID_IWMPPlayer4)) {
        _ = wmpAddRef(self);
        ppv.* = self;
        return mc.S_OK;
    }
    ppv.* = null;
    return mc.E_NOINTERFACE;
}
fn wmpAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return wmpFromPtr(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn wmpRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj = wmpFromPtr(self);
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        g_wmp_lock.lock();
        obj.in_use = false;
        g_wmp_lock.unlock();
        return 0;
    }
    return prev - 1;
}
fn wmpClose(self: *anyopaque) callconv(win_cc) i32 {
    const obj = wmpFromPtr(self);
    obj.play_state = 1;
    obj.url[0] = 0;
    return mc.S_OK;
}
fn wmpGetUrl(self: *anyopaque, pp: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (pp) |o| o.* = @ptrCast(&wmpFromPtr(self).url);
    return mc.S_OK;
}
fn wmpPutUrl(self: *anyopaque, u: ?[*:0]const u16) callconv(win_cc) i32 {
    const obj = wmpFromPtr(self);
    if (u) |src| {
        const n: usize = @min(utf16.lenW(src), obj.url.len - 1);
        for (0..n) |i| obj.url[i] = src[i];
        obj.url[n] = 0;
    } else {
        obj.url[0] = 0;
    }
    return mc.S_OK;
}
fn wmpGetPlayState(self: *anyopaque, p: ?*i32) callconv(win_cc) i32 {
    if (p) |s| s.* = wmpFromPtr(self).play_state;
    return mc.S_OK;
}
fn wmpPlay(self: *anyopaque) callconv(win_cc) i32 {
    wmpFromPtr(self).play_state = 3;
    return mc.S_OK;
}
fn wmpPause(self: *anyopaque) callconv(win_cc) i32 {
    wmpFromPtr(self).play_state = 2;
    return mc.S_OK;
}
fn wmpStop(self: *anyopaque) callconv(win_cc) i32 {
    wmpFromPtr(self).play_state = 1;
    return mc.S_OK;
}
fn wmpGetVol(self: *anyopaque, p: ?*i32) callconv(win_cc) i32 {
    if (p) |v| v.* = wmpFromPtr(self).volume;
    return mc.S_OK;
}
fn wmpPutVol(self: *anyopaque, v: i32) callconv(win_cc) i32 {
    wmpFromPtr(self).volume = @max(0, @min(100, v));
    return mc.S_OK;
}
fn wmpGetMute(self: *anyopaque, p: ?*i32) callconv(win_cc) i32 {
    if (p) |m| m.* = if (wmpFromPtr(self).mute) 1 else 0;
    return mc.S_OK;
}
fn wmpPutMute(self: *anyopaque, m: i32) callconv(win_cc) i32 {
    wmpFromPtr(self).mute = (m != 0);
    return mc.S_OK;
}

const g_wmp_vtbl = IWMPPlayer4Vtbl{
    .QueryInterface = wmpQI,
    .AddRef = wmpAddRef,
    .Release = wmpRelease,
    .close = wmpClose,
    .get_URL = wmpGetUrl,
    .put_URL = wmpPutUrl,
    .get_playState = wmpGetPlayState,
    .play = wmpPlay,
    .pause = wmpPause,
    .stop = wmpStop,
    .get_volume = wmpGetVol,
    .put_volume = wmpPutVol,
    .get_mute = wmpGetMute,
    .put_mute = wmpPutMute,
};

fn createWmpPlayer(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    g_wmp_lock.lock();
    defer g_wmp_lock.unlock();
    for (&g_wmp_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .ref_count = std.atomic.Value(u32).init(1) };
            ppv.* = &slot.iface;
            return mc.S_OK;
        }
    }
    return mc.E_OUTOFMEMORY;
}

const WmpFactory = mc.makeClassFactory(createWmpPlayer);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{.{
        .clsid = mc.CLSID_WindowsMediaPlayer,
        .iid = IID_IWMPPlayer4,
        .instance = &WmpFactory.instance,
    }};
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return mc.S_FALSE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return mc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return mc.S_OK;
}

test "Vodka PE wmp IWMPPlayer4 COM activation and transport state" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_WindowsMediaPlayer, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var pl: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, vtbl.CreateInstance(cf_raw.?, null, &IID_IWMPPlayer4, &pl));
    defer _ = mc.comRelease(pl.?);

    try std.testing.expectEqual(mc.S_OK, g_wmp_vtbl.play(pl.?));
    var st: i32 = 0;
    try std.testing.expectEqual(mc.S_OK, g_wmp_vtbl.get_playState(pl.?, &st));
    try std.testing.expectEqual(@as(i32, 3), st);

    try std.testing.expectEqual(mc.S_OK, g_wmp_vtbl.put_volume(pl.?, 65));
    var vol: i32 = 0;
    try std.testing.expectEqual(mc.S_OK, g_wmp_vtbl.get_volume(pl.?, &vol));
    try std.testing.expectEqual(@as(i32, 65), vol);
}
