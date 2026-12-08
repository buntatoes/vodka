// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE mf.dll (x86_64, i386, aarch64).
// From-scratch Media Foundation Pipeline: MediaSession, SourceResolver, Topology,
// PresentationClock, AudioRenderer activation, and MFGetService.

const std = @import("std");
const builtin = @import("builtin");
const mc = @import("media_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = mc.win_cc;
const DllBool = mc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return mc.dllTrue();
}

pub export fn MFCreateMediaSession(_: ?*anyopaque, pp_session: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateMediaSession(pp_session);
}

pub export fn MFCreatePMPMediaSession(_: u32, _: ?*anyopaque, pp_session: ?*?*anyopaque, pp_act: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_act) |a| a.* = null;
    return mc.mfCreateMediaSession(pp_session);
}

pub export fn MFCreateSourceResolver(pp_resolver: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateSourceResolver(pp_resolver);
}

pub export fn MFCreateTopology(pp_topo: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_topo, 8);
}

pub export fn MFCreateTopologyNode(_: u32, pp_node: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_node, 8);
}

pub export fn MFCreateSequencerSource(_: ?*anyopaque, pp_seq: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_seq, 4);
}

pub export fn MFCreateAudioRenderer(_: ?*anyopaque, pp_sink: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_sink, 4);
}

pub export fn MFCreateAudioRendererActivate(pp_act: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_act, 4);
}

pub export fn MFCreatePresentationClock(pp_clock: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_clock, 4);
}

pub export fn MFCreateSystemTimeSource(pp_src: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_src, 4);
}

pub export fn MFCreateStandardQualityManager(pp_qm: ?*?*anyopaque) callconv(win_cc) i32 {
    return mc.mfCreateAttributes(pp_qm, 4);
}

pub export fn MFEnumDeviceSources(_: ?*anyopaque, pp_sources: ?*?[*]?*anyopaque, p_count: ?*u32) callconv(win_cc) i32 {
    if (pp_sources) |s| s.* = null;
    if (p_count) |c| c.* = 0;
    return mc.S_OK;
}

pub export fn MFGetService(punk: ?*anyopaque, _: ?*const mc.Guid, riid: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return mc.E_POINTER;
    out.* = null;
    const obj = punk orelse return mc.E_POINTER;
    const com: *const @import("vodka_dll_common").com_base.ComObject = @ptrCast(@alignCast(obj));
    const vtbl: *const @import("vodka_dll_common").com_base.IUnknownVtbl = @ptrCast(@alignCast(com.lpVtbl));
    return vtbl.QueryInterface(obj, riid, out);
}

pub export fn MFRequireProtectedEnvironment(_: ?*anyopaque) callconv(win_cc) i32 {
    return mc.S_FALSE;
}

pub export fn MFShutdownObject(_: ?*anyopaque) callconv(win_cc) i32 {
    return mc.S_OK;
}

pub export fn DllGetClassObject(_: ?*const mc.Guid, _: ?*const mc.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return mc.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return mc.S_FALSE;
}

test "Vodka PE mf media session lifecycle and source resolver" {
    var sess: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, MFCreateMediaSession(null, &sess));
    defer _ = mc.comRelease(sess.?);

    try std.testing.expectEqual(mc.S_OK, mc.g_mf_media_session_vtbl.Start(sess.?, null, null));
    var ev: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_media_session_vtbl.GetEvent(sess.?, 0, &ev));
    defer _ = mc.comRelease(ev.?);
    var ev_type: u32 = 0;
    try std.testing.expectEqual(mc.S_OK, mc.g_mf_media_event_vtbl.GetType(ev.?, &ev_type));
    try std.testing.expectEqual(@as(u32, 103), ev_type);

    var res: ?*anyopaque = null;
    try std.testing.expectEqual(mc.S_OK, MFCreateSourceResolver(&res));
    defer _ = mc.comRelease(res.?);
}
