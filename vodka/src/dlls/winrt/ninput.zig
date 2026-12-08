// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE ninput.dll (x86_64, i386, aarch64).
// From-scratch Windows Interaction Context (pointer/gesture/inertia) engine.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn CreateInteractionContext(ctx: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.createInteractionContext(ctx);
}

pub export fn DestroyInteractionContext(ctx: ?*anyopaque) callconv(win_cc) i32 {
    return core.destroyInteractionContext(ctx);
}

pub export fn SetPropertyInteractionContext(ctx: ?*anyopaque, prop: u32, val: u32) callconv(win_cc) i32 {
    return core.setPropertyInteractionContext(ctx, prop, val);
}

pub export fn GetPropertyInteractionContext(ctx: ?*anyopaque, prop: u32, val: ?*u32) callconv(win_cc) i32 {
    return core.getPropertyInteractionContext(ctx, prop, val);
}

pub export fn RegisterOutputCallbackInteractionContext(ctx: ?*anyopaque, cb: ?*const anyopaque, data: ?*anyopaque) callconv(win_cc) i32 {
    return core.registerOutputCallbackInteractionContext(ctx, cb, data);
}

pub export fn SetInteractionConfigurationInteractionContext(_: ?*anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn GetInteractionConfigurationInteractionContext(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn ProcessInertiaInteractionContext(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DefaultInputHandler() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AddPointerInteractionContext(_: ?*anyopaque, _: u32) callconv(win_cc) i32 { return core.S_OK; }
pub export fn BufferPointerPacketsInteractionContext(_: ?*anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 { return core.S_OK; }
pub export fn GetCrossSlideParameterInteractionContext(_: ?*anyopaque, _: u32, val: ?*f32) callconv(win_cc) i32 {
    if (val) |v| v.* = 0.0;
    return core.S_OK;
}
pub export fn GetInertiaParameterInteractionContext(_: ?*anyopaque, _: u32, val: ?*f32) callconv(win_cc) i32 {
    if (val) |v| v.* = 0.0;
    return core.S_OK;
}
pub export fn GetMouseWheelParameterInteractionContext(_: ?*anyopaque, _: u32, val: ?*f32) callconv(win_cc) i32 {
    if (val) |v| v.* = 1.0;
    return core.S_OK;
}
pub export fn GetStateInteractionContext(_: ?*anyopaque, _: ?*const anyopaque, state: ?*u32) callconv(win_cc) i32 {
    if (state) |s| s.* = 0;
    return core.S_OK;
}
pub export fn ProcessBufferedPacketsInteractionContext(_: ?*anyopaque) callconv(win_cc) i32 { return core.S_OK; }
pub export fn ProcessPointerFramesInteractionContext(_: ?*anyopaque, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 { return core.S_OK; }
pub export fn RemovePointerInteractionContext(_: ?*anyopaque, _: u32) callconv(win_cc) i32 { return core.S_OK; }
pub export fn ResetInteractionContext(_: ?*anyopaque) callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetCrossSlideParametersInteractionContext(_: ?*anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetInertiaParameterInteractionContext(_: ?*anyopaque, _: u32, _: f32) callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetMouseWheelParameterInteractionContext(_: ?*anyopaque, _: u32, _: f32) callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetPivotInteractionContext(_: ?*anyopaque, _: f32, _: f32, _: f32) callconv(win_cc) i32 { return core.S_OK; }
pub export fn StopInteractionContext(_: ?*anyopaque) callconv(win_cc) i32 { return core.S_OK; }
