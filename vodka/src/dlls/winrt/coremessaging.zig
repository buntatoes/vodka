// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE coremessaging.dll (x86_64, i386, aarch64).
// From-scratch DispatcherQueueController & CoreMessaging runtime.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllGetActivationFactory(activatable_class_id: ?*anyopaque, factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const prefixes = [_][]const u8{
        "Windows.System.DispatcherQueue",
        "Windows.System.DispatcherQueueController",
    };
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

pub export fn CreateDispatcherQueueController(
    options: core.DispatcherQueueOptions,
    dispatcher_queue_controller: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.createDispatcherQueueController(options, dispatcher_queue_controller);
}

pub export fn CreateDispatcherQueueForCurrentThread(dispatcher_queue: ?*?*anyopaque) callconv(win_cc) i32 {
    var ctrl_ptr: ?*anyopaque = null;
    const hr = core.createDispatcherQueueController(.{}, &ctrl_ptr);
    if (hr != core.S_OK) return hr;
    const ctrl: *core.WinRtObject = @ptrCast(@alignCast(ctrl_ptr.?));
    const vtbl: *const core.IDispatcherQueueControllerVtbl = @ptrCast(@alignCast(ctrl.lpVtbl));
    return vtbl.get_DispatcherQueue(ctrl, dispatcher_queue);
}

pub export fn GetDispatcherQueueForCurrentThread(dispatcher_queue: ?*?*anyopaque) callconv(win_cc) i32 {
    return CreateDispatcherQueueForCurrentThread(dispatcher_queue);
}

pub export fn CoreUICallComputeMaximumMessageSize() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUICallCreateConversationHost() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUICallCreateEndpointHost() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUICallCreateEndpointHostWithSendPriority() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUICallGetAddressOfParameterInBuffer() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUICallReceive() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUICallSend() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUICallSendVaList() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUIConfigureTestHost() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUIConfigureUserIntegration() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUICreate(_: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn CoreUICreateAnonymousStream() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUICreateEx(_: ?*const anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn CoreUIInitializeTestService() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUIOpenExisting() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUIRouteToTestRegistrar() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn CoreUIUninitializeTestService() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn MsgBlobCreateShared() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn MsgBlobCreateStack() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn MsgBufferShare() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn MsgRelease(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn MsgStringCreateShared() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn MsgStringCreateStack() callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}
pub export fn ServiceMain(_: u32, _: ?*anyopaque) callconv(win_cc) void {}
pub export fn SvchostPushServiceGlobals(_: ?*anyopaque) callconv(win_cc) void {}

test "coremessaging CreateDispatcherQueueController creates controller and queue" {
    var ctrl: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, CreateDispatcherQueueController(.{}, &ctrl));
    try std.testing.expect(ctrl != null);
    var q: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, GetDispatcherQueueForCurrentThread(&q));
    try std.testing.expect(q != null);
}
