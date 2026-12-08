// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE quartz.dll (x86_64, i386, aarch64).
// From-scratch DirectShow Core: FilterGraph COM server (IGraphBuilder, IFilterGraph2,
// IMediaControl, IMediaSeeking, IMediaEventEx), AMGetErrorTextA/W, and AmpFactorToDB/DBToAmpFactor.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

fn createFilterGraph(riid: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    var graph: ?*anyopaque = null;
    const hr = mc.dsCreateFilterGraph(&graph);
    if (hr != mc.S_OK) return hr;
    if (riid) |id| {
        const qhr = mc.g_graph_builder_vtbl.QueryInterface(graph.?, id, ppv);
        _ = mc.comRelease(graph.?);
        return qhr;
    }
    ppv.* = graph;
    return mc.S_OK;
}

const FilterGraphFactory = mc.makeClassFactory(createFilterGraph);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = mc.CLSID_FilterGraph, .iid = mc.IID_IGraphBuilder, .instance = &FilterGraphFactory.instance },
        .{ .clsid = mc.CLSID_FilterGraphNoThread, .iid = mc.IID_IGraphBuilder, .instance = &FilterGraphFactory.instance },
    };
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

pub export fn AMGetErrorTextA(hr: i32, p_buf: ?[*]u8, max_len: u32) callconv(win_cc) u32 {
    return mc.amGetErrorTextA(hr, p_buf, max_len);
}

pub export fn AMGetErrorTextW(hr: i32, p_buf: ?[*]u16, max_len: u32) callconv(win_cc) u32 {
    return mc.amGetErrorTextW(hr, p_buf, max_len);
}

pub export fn AmpFactorToDB(amp_factor: i32) callconv(win_cc) i32 {
    return mc.ampFactorToDB(amp_factor);
}

pub export fn DBToAmpFactor(db: i32) callconv(win_cc) i32 {
    return mc.dbToAmpFactor(db);
}

test "Vodka PE quartz FilterGraph COM activation, AMGetErrorTextA/W, and DB math" {
    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_FilterGraph, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));

    var gb: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, vtbl.CreateInstance(cf_raw.?, null, &mc.IID_IGraphBuilder, &gb));
    defer _ = mc.comRelease(gb.?);

    var buf_a: [64]u8 = undefined;
    const na = AMGetErrorTextA(mc.VFW_E_NOT_CONNECTED, &buf_a, 64);
    try std.testing.expect(na > 0);
    var buf_w: [64]u16 = undefined;
    const nw = AMGetErrorTextW(mc.S_OK, &buf_w, 64);
    try std.testing.expect(nw > 0);

    try std.testing.expectEqual(@as(i32, 0), AmpFactorToDB(65536));
    try std.testing.expectEqual(@as(i32, 65536), DBToAmpFactor(0));
}
