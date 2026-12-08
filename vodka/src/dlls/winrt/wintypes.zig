// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE wintypes.dll (x86_64, i386, aarch64).
// From-scratch WinRT type parsing, namespace resolution, PIID generation, and API contracts.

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
        "Windows.Foundation",
        "Windows.Storage.Streams",
    };
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

pub export fn RoParseTypeName(type_name: ?*anyopaque, parts_count: ?*u32, type_name_parts: ?*?[*]?*anyopaque) callconv(win_cc) i32 {
    return core.roParseTypeName(type_name, parts_count, type_name_parts);
}

pub export fn RoResolveNamespace(
    name: ?*anyopaque,
    windows_meta_data_path: ?*anyopaque,
    package_graph_dirs_count: u32,
    package_graph_dirs: ?[*]const ?*anyopaque,
    meta_data_file_paths_count: ?*u32,
    meta_data_file_paths: ?*?[*]?*anyopaque,
    sub_namespaces_count: ?*u32,
    sub_namespaces: ?*?[*]?*anyopaque,
) callconv(win_cc) i32 {
    return core.roResolveNamespace(
        name,
        windows_meta_data_path,
        package_graph_dirs_count,
        package_graph_dirs,
        meta_data_file_paths_count,
        meta_data_file_paths,
        sub_namespaces_count,
        sub_namespaces,
    );
}

pub export fn RoGetMetaDataFile(
    name: ?*anyopaque,
    meta_data_dispenser: ?*anyopaque,
    meta_data_file_path: ?*?*anyopaque,
    meta_data_import: ?*?*anyopaque,
    type_def_token: ?*u32,
) callconv(win_cc) i32 {
    return core.roGetMetaDataFile(name, meta_data_dispenser, meta_data_file_path, meta_data_import, type_def_token);
}

pub export fn RoGetParameterizedTypeInstanceIID(
    name_element_count: u32,
    name_elements: ?[*]const [*:0]const u16,
    meta_data_locator: ?*anyopaque,
    iid: ?*core.Guid,
    pextra: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return core.roGetParameterizedTypeInstanceIID(name_element_count, name_elements, meta_data_locator, iid, pextra);
}

pub export fn RoIsApiContractMajorVersionPresent(contract_name: ?[*:0]const u16, major: u16, present: ?*u8) callconv(win_cc) i32 {
    return core.roIsApiContractMajorVersionPresent(contract_name, major, present);
}

pub export fn RoIsApiContractPresent(contract_name: ?[*:0]const u16, major: u16, minor: u16, present: ?*u8) callconv(win_cc) i32 {
    return core.roIsApiContractPresent(contract_name, major, minor, present);
}

pub export fn RoCreateNonAgilePropertySet(pp_property_set: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_property_set orelse return core.E_INVALIDARG;
    var hs: ?*anyopaque = null;
    if (core.windowsCreateStringAscii("Windows.Foundation.Collections.PropertySet", &hs) != core.S_OK) return core.E_OUTOFMEMORY;
    defer _ = core.windowsDeleteString(hs);
    var fac_ptr: ?*anyopaque = null;
    const hr = DllGetActivationFactory(hs, &fac_ptr);
    if (hr != core.S_OK) return hr;
    const fac: *core.WinRtObject = @ptrCast(@alignCast(fac_ptr.?));
    const vtbl: *const core.IActivationFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));
    defer _ = vtbl.Release(fac);
    return vtbl.ActivateInstance(fac, out);
}

pub export fn RoCreatePropertySetSerializer(pp_serializer: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_serializer orelse return core.E_INVALIDARG;
    out.* = null;
    return core.E_NOTIMPL;
}

pub export fn RoGetBufferMarshaler(buffer_marshaler: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = buffer_marshaler orelse return core.E_INVALIDARG;
    out.* = null;
    return core.E_NOTIMPL;
}

test "wintypes exports RoParseTypeName, RoResolveNamespace, PIID, and PropertySet" {
    var hs: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, core.windowsCreateStringAscii("Windows.Foundation.Uri", &hs));
    defer _ = core.windowsDeleteString(hs);

    var fac: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, DllGetActivationFactory(hs, &fac));
    try std.testing.expect(fac != null);

    var pcnt: u32 = 0;
    var parts: ?[*]?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, RoParseTypeName(hs, &pcnt, &parts));
    try std.testing.expectEqual(@as(u32, 1), pcnt);
    _ = core.windowsDeleteString(parts.?[0]);

    var path_cnt: u32 = 0;
    var paths: ?[*]?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, RoResolveNamespace(hs, null, 0, null, &path_cnt, &paths, null, null));
    try std.testing.expectEqual(@as(u32, 1), path_cnt);
    _ = core.windowsDeleteString(paths.?[0]);

    var pset: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, RoCreateNonAgilePropertySet(&pset));
    try std.testing.expect(pset != null);
}
