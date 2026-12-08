// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE uiautomationcore.dll (x86_64, i386, aarch64).
// From-scratch UI Automation provider, event, node, and COM server.

const std = @import("std");
const builtin = @import("builtin");
const com_base = @import("vodka_dll_common").com_base;
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const VariantArg = extern struct {
    lo: u64 = 0,
    hi: u64 = 0,
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(rclsid: ?*const core.Guid, riid: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = core.CLSID_CUIAutomation, .iid = core.IID_IUIAutomation, .instance = &core.g_uia_automation_obj },
        .{ .clsid = core.CLSID_CUIAutomation8, .iid = core.IID_IUIAutomation, .instance = &core.g_uia_automation_obj },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn UiaClientsAreListening() callconv(win_cc) i32 {
    return core.uiaClientsAreListening();
}

pub export fn UiaReturnRawElementProvider(hwnd: usize, wparam: usize, lparam: isize, el: ?*anyopaque) callconv(win_cc) isize {
    return core.uiaReturnRawElementProvider(hwnd, wparam, lparam, el);
}

pub export fn UiaHostProviderFromHwnd(hwnd: usize, pp_provider: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.uiaHostProviderFromHwnd(hwnd, pp_provider);
}

pub export fn UiaRaiseAutomationEvent(provider: ?*anyopaque, event_id: i32) callconv(win_cc) i32 {
    return core.uiaRaiseAutomationEvent(provider, event_id);
}

pub export fn UiaRaiseAutomationPropertyChangedEvent(
    provider: ?*anyopaque,
    prop_id: i32,
    _: VariantArg,
    _: VariantArg,
) callconv(win_cc) i32 {
    return core.uiaRaiseAutomationEvent(provider, prop_id);
}

pub export fn UiaRaiseStructureChangedEvent(provider: ?*anyopaque, change_type: i32, _: ?[*]const i32, _: i32) callconv(win_cc) i32 {
    return core.uiaRaiseAutomationEvent(provider, change_type);
}

pub export fn UiaRaiseAsyncContentLoadedEvent(provider: ?*anyopaque, state: i32, _: f64) callconv(win_cc) i32 {
    return core.uiaRaiseAutomationEvent(provider, state);
}

pub export fn UiaRaiseChangesEvent(provider: ?*anyopaque, count: i32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return core.uiaRaiseAutomationEvent(provider, count);
}

pub export fn UiaRaiseNotificationEvent(
    provider: ?*anyopaque,
    kind: i32,
    _: i32,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
) callconv(win_cc) i32 {
    return core.uiaRaiseAutomationEvent(provider, kind);
}

pub export fn UiaRaiseTextEditTextChangedEvent(provider: ?*anyopaque, change_type: i32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return core.uiaRaiseAutomationEvent(provider, change_type);
}

pub export fn UiaLookupId(id_type: i32, guid: ?*const core.Guid) callconv(win_cc) i32 {
    return core.uiaLookupId(id_type, guid);
}

pub export fn UiaRegisterProviderCallback(cb: ?*const anyopaque) callconv(win_cc) void {
    core.uiaRegisterProviderCallback(cb);
}

pub export fn UiaGetReservedNotSupportedValue(unk: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.uiaGetReservedNotSupportedValue(unk);
}

pub export fn UiaGetReservedMixedAttributeValue(unk: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.uiaGetReservedMixedAttributeValue(unk);
}

pub export fn UiaHasServerSideProvider(_: usize) callconv(win_cc) i32 {
    return 0;
}

pub export fn UiaDisconnectProvider(provider: ?*anyopaque) callconv(win_cc) i32 {
    if (provider == null) return core.E_INVALIDARG;
    return core.S_OK;
}

pub export fn UiaDisconnectAllProviders() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn UiaGetRootNode(node: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = node orelse return core.E_POINTER;
    out.* = &core.g_uia_automation_obj;
    return core.S_OK;
}

pub export fn UiaNodeFromHandle(hwnd: usize, node: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.uiaHostProviderFromHwnd(hwnd, node);
}

pub export fn UiaNodeFromProvider(provider: ?*anyopaque, node: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = node orelse return core.E_POINTER;
    out.* = provider;
    return if (provider != null) core.S_OK else core.E_INVALIDARG;
}

pub export fn UiaNodeFromFocus(_: ?*const anyopaque, _: ?*?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}

pub export fn UiaNodeFromPoint(_: f64, _: f64, _: ?*const anyopaque, _: ?*?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}

pub export fn UiaNodeRelease(_: ?*anyopaque) callconv(win_cc) i32 {
    return 1;
}

pub export fn UiaAddEvent(
    _: ?*anyopaque,
    _: i32,
    _: ?*const anyopaque,
    _: i32,
    _: ?*const anyopaque,
    _: i32,
    _: ?*const anyopaque,
    event_handle: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const tok = core.uiaAddEventListener();
    if (event_handle) |h| h.* = @ptrFromInt(tok);
    return core.S_OK;
}

pub export fn UiaRemoveEvent(_: ?*anyopaque) callconv(win_cc) i32 {
    core.uiaRemoveEventListener();
    return core.S_OK;
}

pub export fn UiaEventAddWindow(_: ?*anyopaque, _: usize) callconv(win_cc) i32 { return core.S_OK; }
pub export fn UiaEventRemoveWindow(_: ?*anyopaque, _: usize) callconv(win_cc) i32 { return core.S_OK; }
pub export fn UiaFind(_: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*?*anyopaque, _: ?*?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UiaGetErrorDescription(_: ?*?*anyopaque) callconv(win_cc) i32 { return 0; }
pub export fn UiaGetPatternProvider(_: ?*anyopaque, _: i32, pat: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pat) |p| p.* = null;
    return core.S_OK;
}
pub export fn UiaGetPropertyValue(_: ?*anyopaque, _: i32, _: ?*anyopaque) callconv(win_cc) i32 { return core.S_OK; }
pub export fn UiaGetRuntimeId(_: ?*anyopaque, rid: ?*?*anyopaque) callconv(win_cc) i32 {
    if (rid) |r| r.* = null;
    return core.S_OK;
}
pub export fn UiaGetUpdatedCache(_: ?*anyopaque, _: ?*const anyopaque, _: i32, _: ?*const anyopaque, _: ?*?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UiaHPatternObjectFromVariant(_: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |o| o.* = null;
    return core.E_NOTIMPL;
}
pub export fn UiaHTextRangeFromVariant(_: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |o| o.* = null;
    return core.E_NOTIMPL;
}
pub export fn UiaHUiaNodeFromVariant(_: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |o| o.* = null;
    return core.E_NOTIMPL;
}
pub export fn UiaNavigate(_: ?*anyopaque, _: i32, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UiaPatternRelease(_: ?*anyopaque) callconv(win_cc) i32 { return 1; }
pub export fn UiaProviderFromIAccessible(_: ?*anyopaque, _: i32, _: u32, pp_prov: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_prov) |p| p.* = null;
    return core.E_NOTIMPL;
}
pub export fn UiaSetFocus(_: ?*anyopaque) callconv(win_cc) i32 { return core.S_OK; }
pub export fn UiaTextRangeRelease(_: ?*anyopaque) callconv(win_cc) i32 { return 1; }

// Pattern & TextRange flat C exports
pub export fn DockPattern_SetDockPosition() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ExpandCollapsePattern_Collapse() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ExpandCollapsePattern_Expand() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GridPattern_GetItem() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn InvokePattern_Invoke() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ItemContainerPattern_FindItemByProperty() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn LegacyIAccessiblePattern_DoDefaultAction() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn LegacyIAccessiblePattern_GetIAccessible() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn LegacyIAccessiblePattern_Select() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn LegacyIAccessiblePattern_SetValue() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn MultipleViewPattern_GetViewName() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn MultipleViewPattern_SetCurrentView() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn RangeValuePattern_SetValue() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ScrollItemPattern_ScrollIntoView() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ScrollPattern_Scroll() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ScrollPattern_SetScrollPercent() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn SelectionItemPattern_AddToSelection() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn SelectionItemPattern_RemoveFromSelection() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn SelectionItemPattern_Select() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn SynchronizedInputPattern_Cancel() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn SynchronizedInputPattern_StartListening() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextPattern_GetSelection() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextPattern_GetVisibleRanges() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextPattern_RangeFromChild() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextPattern_RangeFromPoint() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextPattern_get_DocumentRange() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextPattern_get_SupportedTextSelection() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_AddToSelection() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_Clone() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_Compare() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_CompareEndpoints() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_ExpandToEnclosingUnit() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_FindAttribute() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_FindText() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_GetAttributeValue() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_GetBoundingRectangles() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_GetChildren() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_GetEnclosingElement() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_GetText() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_Move() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_MoveEndpointByRange() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_MoveEndpointByUnit() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_RemoveFromSelection() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_ScrollIntoView() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TextRange_Select() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TogglePattern_Toggle() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TransformPattern_Move() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TransformPattern_Resize() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn TransformPattern_Rotate() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ValuePattern_SetValue() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn VirtualizedItemPattern_Realize() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn WindowPattern_Close() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn WindowPattern_SetWindowVisualState() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn WindowPattern_WaitForInputIdle() callconv(win_cc) i32 { return core.E_NOTIMPL; }

test "uiautomationcore provider, lookup ID, sentinels, and event lifecycle" {
    try std.testing.expectEqual(@as(i32, 0), UiaClientsAreListening());

    var prov: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, UiaHostProviderFromHwnd(0x400, &prov));
    try std.testing.expect(prov != null);
    try std.testing.expect(UiaReturnRawElementProvider(0x400, 0, -25, prov) > 0);
    try std.testing.expectEqual(core.S_OK, UiaRaiseAutomationEvent(prov, 20005));

    const name_prop_guid = core.Guid{
        .data1 = 0xC309025A,
        .data2 = 0x4895,
        .data3 = 0x4B6F,
        .data4 = .{ 0xAE, 0x5C, 0x76, 0xAD, 0x3F, 0x8B, 0x2B, 0xB8 },
    };
    try std.testing.expectEqual(@as(i32, 30005), UiaLookupId(0, &name_prop_guid));

    var not_sup: ?*anyopaque = null;
    var mixed: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, UiaGetReservedNotSupportedValue(&not_sup));
    try std.testing.expectEqual(core.S_OK, UiaGetReservedMixedAttributeValue(&mixed));
    try std.testing.expect(not_sup != null and mixed != null and not_sup != mixed);

    var ev: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, UiaAddEvent(prov, 20005, null, 0, null, 0, null, &ev));
    try std.testing.expectEqual(@as(i32, 1), UiaClientsAreListening());
    try std.testing.expectEqual(core.S_OK, UiaRemoveEvent(ev));
    try std.testing.expectEqual(@as(i32, 0), UiaClientsAreListening());
}
