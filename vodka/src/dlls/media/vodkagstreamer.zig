// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE vodkagstreamer.dll (x86_64, i386, aarch64).
// From-scratch media pipeline factory & COM class object bridging DirectShow and
// Media Foundation graphs to Vodka's native DSP, demuxer, and codec pipelines.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

// From-scratch pipeline bridge: Silent Hill fog clears when every pad negotiates cleanly.
fn createVodkaGstObject(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.dsCreateBaseFilter(ppv);
}

fn createVodkaGstTransform(_: ?*const mc.Guid, ppv: *?*anyopaque) i32 {
    return mc.mfCreateTransform(.color_converter, ppv);
}

const VodkaGstFilterFactory = mc.makeClassFactory(createVodkaGstObject);
const VodkaGstMftFactory = mc.makeClassFactory(createVodkaGstTransform);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = mc.CLSID_VodkaGStreamerFactory, .iid = mc.IID_IBaseFilter, .instance = &VodkaGstFilterFactory.instance },
        .{ .clsid = mc.CLSID_VodkaGStreamerPipeline, .iid = mc.IID_IMFTransform, .instance = &VodkaGstMftFactory.instance },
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

pub export fn VodkaGstCreatePipeline(name: ?[*:0]const u8) callconv(win_cc) ?*mc.VodkaGstPipeline {
    const nm: ?[]const u8 = if (name) |p| std.mem.span(p) else null;
    return mc.vgstCreatePipeline(nm);
}

pub export fn VodkaGstReleasePipeline(pipe: ?*mc.VodkaGstPipeline) callconv(win_cc) u32 {
    return mc.vgstReleasePipeline(pipe);
}

pub export fn VodkaGstAddElement(pipe: ?*mc.VodkaGstPipeline, elem_kind: u32) callconv(win_cc) i32 {
    const p = pipe orelse return mc.E_INVALIDARG;
    const kind: mc.VodkaGstElementKind = switch (elem_kind) {
        0 => .source,
        1 => .demuxer,
        2 => .decoder,
        3 => .color_convert,
        4 => .video_scale,
        5 => .sink,
        else => return mc.E_INVALIDARG,
    };
    return if (mc.vgstAddElement(p, kind)) mc.S_OK else mc.E_OUTOFMEMORY;
}

pub export fn VodkaGstSetState(pipe: ?*mc.VodkaGstPipeline, state: u32) callconv(win_cc) u32 {
    const p = pipe orelse return 0;
    const st: mc.VodkaGstState = switch (state) {
        0 => .null_state,
        1 => .ready,
        2 => .paused,
        3 => .playing,
        else => .null_state,
    };
    return @intFromEnum(mc.vgstSetState(p, st));
}

pub export fn VodkaGstGetState(pipe: ?*mc.VodkaGstPipeline) callconv(win_cc) u32 {
    const p = pipe orelse return 0;
    return @intFromEnum(p.state);
}

pub export fn VodkaGstGetVersion() callconv(win_cc) u32 {
    return 0x0001_0000;
}

test "Vodka PE vodkagstreamer pipeline factory and COM class objects" {
    try std.testing.expectEqual(@as(u32, 0x0001_0000), VodkaGstGetVersion());

    const pipe = VodkaGstCreatePipeline("toluca_decode_chain");
    try std.testing.expect(pipe != null);
    defer _ = VodkaGstReleasePipeline(pipe);

    try std.testing.expectEqual(mc.S_OK, VodkaGstAddElement(pipe, 0)); // source
    try std.testing.expectEqual(mc.S_OK, VodkaGstAddElement(pipe, 2)); // decoder
    try std.testing.expectEqual(mc.S_OK, VodkaGstAddElement(pipe, 3)); // color_convert
    try std.testing.expectEqual(mc.S_OK, VodkaGstAddElement(pipe, 5)); // sink
    try std.testing.expectEqual(@as(u32, 4), pipe.?.element_count);

    try std.testing.expectEqual(@as(u32, 3), VodkaGstSetState(pipe, 3));
    try std.testing.expectEqual(@as(u32, 3), VodkaGstGetState(pipe));

    var cf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, DllGetClassObject(&mc.CLSID_VodkaGStreamerFactory, &mc.IID_IClassFactory, &cf_raw));
    const cf: *const com_base.ComObject = @ptrCast(@alignCast(cf_raw.?));
    const vtbl: *const com_base.IClassFactoryVtbl = @ptrCast(@alignCast(cf.lpVtbl));
    var flt: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, vtbl.CreateInstance(cf_raw.?, null, &mc.IID_IBaseFilter, &flt));
    defer _ = mc.comRelease(flt.?);
}
