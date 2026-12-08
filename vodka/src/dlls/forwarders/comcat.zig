// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE comcat.dll (COM Component Categories Manager).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const utf16 = @import("vodka_dll_common").utf16;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CLSID_StdComponentCategoriesMgr = abi.Guid{
    .data1 = 0x0002E005,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub const IID_ICatRegister = abi.Guid{
    .data1 = 0x0002E012,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub const IID_ICatInformation = abi.Guid{
    .data1 = 0x0002E013,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub const CATEGORYINFO = extern struct {
    catid: abi.Guid,
    lcid: u32,
    szDescription: [128]u16,
};

const MAX_CATEGORIES = 32;
const MAX_BINDINGS = 64;

const CategoryEntry = struct {
    used: bool = false,
    catid: abi.Guid = std.mem.zeroes(abi.Guid),
    lcid: u32 = 0,
    desc: [128]u16 = @splat(0),
};

const ClassBinding = struct {
    used: bool = false,
    clsid: abi.Guid = std.mem.zeroes(abi.Guid),
    catid: abi.Guid = std.mem.zeroes(abi.Guid),
    is_required: bool = false,
};

var g_categories: [MAX_CATEGORIES]CategoryEntry = @splat(.{});
var g_bindings: [MAX_BINDINGS]ClassBinding = @splat(.{});
var g_lock_count = std.atomic.Value(i32).init(0);

pub const ICatRegisterVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    RegisterCategories: *const fn (*anyopaque, u32, ?[*]const CATEGORYINFO) callconv(abi.win_cc) i32,
    UnRegisterCategories: *const fn (*anyopaque, u32, ?[*]const abi.Guid) callconv(abi.win_cc) i32,
    RegisterClassImplCategories: *const fn (*anyopaque, ?*const abi.Guid, u32, ?[*]const abi.Guid) callconv(abi.win_cc) i32,
    UnRegisterClassImplCategories: *const fn (*anyopaque, ?*const abi.Guid, u32, ?[*]const abi.Guid) callconv(abi.win_cc) i32,
    RegisterClassReqCategories: *const fn (*anyopaque, ?*const abi.Guid, u32, ?[*]const abi.Guid) callconv(abi.win_cc) i32,
    UnRegisterClassReqCategories: *const fn (*anyopaque, ?*const abi.Guid, u32, ?[*]const abi.Guid) callconv(abi.win_cc) i32,
};

pub const ICatInformationVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    EnumCategories: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(abi.win_cc) i32,
    GetCategoryDesc: *const fn (*anyopaque, ?*const abi.Guid, u32, ?*?[*]u16) callconv(abi.win_cc) i32,
    EnumClassesOfCategories: *const fn (*anyopaque, u32, ?[*]const abi.Guid, u32, ?[*]const abi.Guid, ?*?*anyopaque) callconv(abi.win_cc) i32,
    IsClassOfCategories: *const fn (*anyopaque, ?*const abi.Guid, u32, ?[*]const abi.Guid, u32, ?[*]const abi.Guid) callconv(abi.win_cc) i32,
    EnumImplCategoriesOfClass: *const fn (*anyopaque, ?*const abi.Guid, ?*?*anyopaque) callconv(abi.win_cc) i32,
    EnumReqCategoriesOfClass: *const fn (*anyopaque, ?*const abi.Guid, ?*?*anyopaque) callconv(abi.win_cc) i32,
};

fn catMgrQueryInterface(_: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_ICatRegister)) {
        ppv.* = &g_cat_register_obj;
        return abi.S_OK;
    }
    if (id.eql(IID_ICatInformation)) {
        ppv.* = &g_cat_info_obj;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn registerCategories(_: *anyopaque, count: u32, infos: ?[*]const CATEGORYINFO) callconv(abi.win_cc) i32 {
    if (count == 0) return abi.S_OK;
    const arr = infos orelse return abi.E_INVALIDARG;
    for (0..count) |i| {
        const info = arr[i];
        var slot: ?usize = null;
        for (&g_categories, 0..) |*entry, idx| {
            if (entry.used and entry.catid.eql(info.catid) and entry.lcid == info.lcid) {
                slot = idx;
                break;
            }
            if (!entry.used and slot == null) slot = idx;
        }
        const target = slot orelse return abi.E_OUTOFMEMORY;
        g_categories[target] = .{
            .used = true,
            .catid = info.catid,
            .lcid = info.lcid,
            .desc = info.szDescription,
        };
    }
    return abi.S_OK;
}

fn unRegisterCategories(_: *anyopaque, count: u32, catids: ?[*]const abi.Guid) callconv(abi.win_cc) i32 {
    if (count == 0) return abi.S_OK;
    const arr = catids orelse return abi.E_INVALIDARG;
    for (0..count) |i| {
        for (&g_categories) |*entry| {
            if (entry.used and entry.catid.eql(arr[i])) {
                entry.used = false;
            }
        }
    }
    return abi.S_OK;
}

fn registerBinding(rclsid: ?*const abi.Guid, count: u32, catids: ?[*]const abi.Guid, is_required: bool) i32 {
    const clsid = rclsid orelse return abi.E_INVALIDARG;
    if (count == 0) return abi.S_OK;
    const arr = catids orelse return abi.E_INVALIDARG;
    for (0..count) |i| {
        var slot: ?usize = null;
        for (&g_bindings, 0..) |*b, idx| {
            if (b.used and b.clsid.eql(clsid.*) and b.catid.eql(arr[i]) and b.is_required == is_required) {
                slot = idx;
                break;
            }
            if (!b.used and slot == null) slot = idx;
        }
        const target = slot orelse return abi.E_OUTOFMEMORY;
        g_bindings[target] = .{
            .used = true,
            .clsid = clsid.*,
            .catid = arr[i],
            .is_required = is_required,
        };
    }
    return abi.S_OK;
}

fn unRegisterBinding(rclsid: ?*const abi.Guid, count: u32, catids: ?[*]const abi.Guid, is_required: bool) i32 {
    const clsid = rclsid orelse return abi.E_INVALIDARG;
    if (count == 0) return abi.S_OK;
    const arr = catids orelse return abi.E_INVALIDARG;
    for (0..count) |i| {
        for (&g_bindings) |*b| {
            if (b.used and b.clsid.eql(clsid.*) and b.catid.eql(arr[i]) and b.is_required == is_required) {
                b.used = false;
            }
        }
    }
    return abi.S_OK;
}

fn registerClassImplCategories(_: *anyopaque, rclsid: ?*const abi.Guid, c: u32, ids: ?[*]const abi.Guid) callconv(abi.win_cc) i32 {
    return registerBinding(rclsid, c, ids, false);
}

fn unRegisterClassImplCategories(_: *anyopaque, rclsid: ?*const abi.Guid, c: u32, ids: ?[*]const abi.Guid) callconv(abi.win_cc) i32 {
    return unRegisterBinding(rclsid, c, ids, false);
}

fn registerClassReqCategories(_: *anyopaque, rclsid: ?*const abi.Guid, c: u32, ids: ?[*]const abi.Guid) callconv(abi.win_cc) i32 {
    return registerBinding(rclsid, c, ids, true);
}

fn unRegisterClassReqCategories(_: *anyopaque, rclsid: ?*const abi.Guid, c: u32, ids: ?[*]const abi.Guid) callconv(abi.win_cc) i32 {
    return unRegisterBinding(rclsid, c, ids, true);
}

fn enumStub(_: *anyopaque, _: u32, out: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    if (out) |p| p.* = null;
    return abi.E_NOTIMPL;
}

fn getCategoryDesc(_: *anyopaque, rcatid: ?*const abi.Guid, lcid: u32, out_desc: ?*?[*]u16) callconv(abi.win_cc) i32 {
    const out = out_desc orelse return abi.E_POINTER;
    out.* = null;
    const catid = rcatid orelse return abi.E_INVALIDARG;
    for (&g_categories) |*entry| {
        if (entry.used and entry.catid.eql(catid.*) and (entry.lcid == lcid or lcid == 0)) {
            out.* = &entry.desc;
            return abi.S_OK;
        }
    }
    return abi.E_FAIL;
}

fn enumClassesStub(_: *anyopaque, _: u32, _: ?[*]const abi.Guid, _: u32, _: ?[*]const abi.Guid, out: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    if (out) |p| p.* = null;
    return abi.E_NOTIMPL;
}

fn hasBinding(clsid: abi.Guid, catid: abi.Guid, is_required: bool) bool {
    for (g_bindings) |b| {
        if (b.used and b.clsid.eql(clsid) and b.catid.eql(catid) and b.is_required == is_required) return true;
    }
    return false;
}

fn isClassOfCategories(
    _: *anyopaque,
    rclsid: ?*const abi.Guid,
    c_implemented: u32,
    rg_impl: ?[*]const abi.Guid,
    c_required: u32,
    rg_req: ?[*]const abi.Guid,
) callconv(abi.win_cc) i32 {
    const clsid = rclsid orelse return abi.E_INVALIDARG;
    if (c_implemented > 0 and c_implemented != 0xFFFFFFFF) {
        const impls = rg_impl orelse return abi.E_INVALIDARG;
        var matched = false;
        for (0..c_implemented) |i| {
            if (hasBinding(clsid.*, impls[i], false)) {
                matched = true;
                break;
            }
        }
        if (!matched) return abi.S_FALSE;
    }
    if (c_required != 0xFFFFFFFF) {
        for (g_bindings) |b| {
            if (!b.used or !b.is_required or !b.clsid.eql(clsid.*)) continue;
            var allowed = false;
            if (rg_req) |reqs| {
                for (0..c_required) |i| {
                    if (reqs[i].eql(b.catid)) {
                        allowed = true;
                        break;
                    }
                }
            }
            if (!allowed) return abi.S_FALSE;
        }
    }
    return abi.S_OK;
}

fn enumClassCatsStub(_: *anyopaque, _: ?*const abi.Guid, out: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    if (out) |p| p.* = null;
    return abi.E_NOTIMPL;
}

const g_cat_register_vtbl = ICatRegisterVtbl{
    .QueryInterface = catMgrQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .RegisterCategories = registerCategories,
    .UnRegisterCategories = unRegisterCategories,
    .RegisterClassImplCategories = registerClassImplCategories,
    .UnRegisterClassImplCategories = unRegisterClassImplCategories,
    .RegisterClassReqCategories = registerClassReqCategories,
    .UnRegisterClassReqCategories = unRegisterClassReqCategories,
};

const g_cat_info_vtbl = ICatInformationVtbl{
    .QueryInterface = catMgrQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .EnumCategories = enumStub,
    .GetCategoryDesc = getCategoryDesc,
    .EnumClassesOfCategories = enumClassesStub,
    .IsClassOfCategories = isClassOfCategories,
    .EnumImplCategoriesOfClass = enumClassCatsStub,
    .EnumReqCategoriesOfClass = enumClassCatsStub,
};

var g_cat_register_obj = com.ComObject{ .lpVtbl = &g_cat_register_vtbl };
var g_cat_info_obj = com.ComObject{ .lpVtbl = &g_cat_info_vtbl };

fn factoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    return catMgrQueryInterface(&g_cat_register_obj, riid, ppv);
}

fn factoryLockServer(_: *anyopaque, lock: i32) callconv(abi.win_cc) i32 {
    if (lock != 0) {
        _ = g_lock_count.fetchAdd(1, .acq_rel);
    } else {
        const cur = g_lock_count.load(.acquire);
        if (cur > 0) _ = g_lock_count.fetchSub(1, .acq_rel);
    }
    return abi.S_OK;
}

const g_factory_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = factoryCreateInstance,
    .LockServer = factoryLockServer,
};

var g_factory_obj = com.ComObject{ .lpVtbl = &g_factory_vtbl };

const g_servers = [_]com.SimpleComServer{
    .{
        .clsid = CLSID_StdComponentCategoriesMgr,
        .iid = abi.IID_IClassFactory,
        .instance = &g_factory_obj,
    },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    return com.defaultGetClassObject(&g_servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    return if (g_lock_count.load(.acquire) == 0) fwd.canUnloadNow() else abi.S_FALSE;
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "comcat class factory creates ICatRegister and ICatInformation and tracks bindings" {
    var factory_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(
        abi.S_OK,
        DllGetClassObject(&CLSID_StdComponentCategoriesMgr, &abi.IID_IClassFactory, &factory_ptr),
    );
    try std.testing.expect(factory_ptr != null);

    const factory_obj: *com.ComObject = @ptrCast(@alignCast(factory_ptr.?));
    const fvtbl: *const com.IClassFactoryVtbl = @ptrCast(@alignCast(factory_obj.lpVtbl));

    var reg_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fvtbl.CreateInstance(factory_ptr.?, null, &IID_ICatRegister, &reg_ptr));
    const reg_obj: *com.ComObject = @ptrCast(@alignCast(reg_ptr.?));
    const rvtbl: *const ICatRegisterVtbl = @ptrCast(@alignCast(reg_obj.lpVtbl));

    var info_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, rvtbl.QueryInterface(reg_ptr.?, &IID_ICatInformation, &info_ptr));
    const info_obj: *com.ComObject = @ptrCast(@alignCast(info_ptr.?));
    const ivtbl: *const ICatInformationVtbl = @ptrCast(@alignCast(info_obj.lpVtbl));

    const test_cat = abi.Guid{ .data1 = 0x10203040, .data2 = 1, .data3 = 2, .data4 = .{ 1, 2, 3, 4, 5, 6, 7, 8 } };
    const test_cls = abi.Guid{ .data1 = 0x55667788, .data2 = 3, .data3 = 4, .data4 = .{ 8, 7, 6, 5, 4, 3, 2, 1 } };

    var ci = CATEGORYINFO{ .catid = test_cat, .lcid = 0x0409, .szDescription = @splat(0) };
    _ = utf16.asciiToUtf16Buf("Automation Objects", &ci.szDescription);

    try std.testing.expectEqual(abi.S_OK, rvtbl.RegisterCategories(reg_ptr.?, 1, @ptrCast(&ci)));
    var desc_ptr: ?[*]u16 = null;
    try std.testing.expectEqual(abi.S_OK, ivtbl.GetCategoryDesc(info_ptr.?, &test_cat, 0x0409, &desc_ptr));
    try std.testing.expect(desc_ptr != null);

    try std.testing.expectEqual(abi.S_OK, rvtbl.RegisterClassImplCategories(reg_ptr.?, &test_cls, 1, @ptrCast(&test_cat)));
    try std.testing.expectEqual(abi.S_OK, ivtbl.IsClassOfCategories(info_ptr.?, &test_cls, 1, @ptrCast(&test_cat), 0, null));
    try std.testing.expectEqual(abi.S_OK, rvtbl.UnRegisterClassImplCategories(reg_ptr.?, &test_cls, 1, @ptrCast(&test_cat)));
    try std.testing.expectEqual(abi.S_FALSE, ivtbl.IsClassOfCategories(info_ptr.?, &test_cls, 1, @ptrCast(&test_cat), 0, null));

    try std.testing.expectEqual(abi.S_OK, fvtbl.LockServer(factory_ptr.?, 1));
    try std.testing.expectEqual(abi.S_FALSE, DllCanUnloadNow());
    try std.testing.expectEqual(abi.S_OK, fvtbl.LockServer(factory_ptr.?, 0));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());
}
