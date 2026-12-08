// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE windows.ui.xaml.dll (x86_64, i386, aarch64).
// From-scratch WinRT Windows.UI.Xaml activation server and string helpers.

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

pub export fn DllGetActivationFactory(activatable_class_id: ?*anyopaque, factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const prefixes = [_][]const u8{"Windows.UI.Xaml"};
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

pub export fn CreateString(source: ?[*]const u16, length: u32, out_str: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.windowsCreateString(source, length, out_str);
}

pub export fn DeleteString(hstr: ?*anyopaque) callconv(win_cc) i32 {
    return core.windowsDeleteString(hstr);
}

pub export fn GetStringLen(hstr: ?*anyopaque) callconv(win_cc) u32 {
    return core.windowsGetStringLen(hstr);
}

pub export fn GetStringRawBuffer(hstr: ?*anyopaque, length_out: ?*u32) callconv(win_cc) [*:0]const u16 {
    return core.windowsGetStringRawBuffer(hstr, length_out);
}

pub export fn CreateXamlUIPresenter(_: ?*anyopaque, _: ?*anyopaque, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn DisableDeferredInvoke() callconv(win_cc) void {}
pub export fn GetDependencyObjectAddress(_: ?*anyopaque) callconv(win_cc) ?*anyopaque { return null; }
pub export fn GetErrorContextIndex() callconv(win_cc) u32 { return 0; }
pub export fn GetGlobalModuleParams(_: ?*anyopaque) callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn InitializeXamlDiagnosticsEx(_: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: ?[*:0]const u16, _: core.Guid, _: ?[*:0]const u16) callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn OverrideXamlMetadataProvider(_: ?*anyopaque) callconv(win_cc) i32 { return core.S_OK; }
pub export fn OverrideXamlResourcePropertyBag(_: ?*anyopaque) callconv(win_cc) i32 { return core.S_OK; }
