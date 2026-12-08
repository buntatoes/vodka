// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE wmasf.dll (Windows Media ASF Object Factory).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const IID_IWMReader = abi.Guid{
    .data1 = 0x96406BD6,
    .data2 = 0x2B2B,
    .data3 = 0x11D3,
    .data4 = .{ 0xB3, 0x6B, 0x00, 0xC0, 0x4F, 0x61, 0x08, 0xFF },
};

pub const IID_IWMWriter = abi.Guid{
    .data1 = 0x96406BD4,
    .data2 = 0x2B2B,
    .data3 = 0x11D3,
    .data4 = .{ 0xB3, 0x6B, 0x00, 0xC0, 0x4F, 0x61, 0x08, 0xFF },
};

pub const IID_IWMProfileManager = abi.Guid{
    .data1 = 0xD16679F2,
    .data2 = 0x6CA0,
    .data3 = 0x472D,
    .data4 = .{ 0x8D, 0x31, 0x2F, 0x5D, 0x55, 0xAE, 0xEE, 0xE1 },
};

pub const IID_IWMSyncReader = abi.Guid{
    .data1 = 0x9397F121,
    .data2 = 0x7705,
    .data3 = 0x4DC9,
    .data4 = .{ 0xB0, 0x49, 0x98, 0xB6, 0x98, 0x18, 0x84, 0x14 },
};

pub const IID_IWMMetadataEditor = abi.Guid{
    .data1 = 0x96406BD9,
    .data2 = 0x2B2B,
    .data3 = 0x11D3,
    .data4 = .{ 0xB3, 0x6B, 0x00, 0xC0, 0x4F, 0x61, 0x08, 0xFF },
};

pub const IID_IWMIndexer = abi.Guid{
    .data1 = 0x6D7CDC71,
    .data2 = 0x9888,
    .data3 = 0x11D3,
    .data4 = .{ 0x8E, 0xDC, 0x00, 0xC0, 0x4F, 0x61, 0x09, 0xCF },
};

const AsfKind = enum(u8) {
    free = 0,
    reader = 1,
    writer = 2,
    profile_manager = 3,
    sync_reader = 4,
    editor = 5,
    indexer = 6,
};

const AsfObject = extern struct {
    lpVtbl: *const com.IUnknownVtbl,
    ref_count: u32,
    kind: u8,
    pad: [3]u8,
    rights: u32,
    cert: ?*anyopaque,
};

const MAX_OBJECTS = 48;
var g_pool: [MAX_OBJECTS]AsfObject = undefined;
var g_used: [MAX_OBJECTS]bool = @splat(false);

fn iidForKind(k: AsfKind) abi.Guid {
    return switch (k) {
        .reader => IID_IWMReader,
        .writer => IID_IWMWriter,
        .profile_manager => IID_IWMProfileManager,
        .sync_reader => IID_IWMSyncReader,
        .editor => IID_IWMMetadataEditor,
        .indexer => IID_IWMIndexer,
        .free => abi.IID_IUnknown,
    };
}

fn asfQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    const obj: *AsfObject = @ptrCast(@alignCast(self));
    const kind: AsfKind = @enumFromInt(obj.kind);
    if (id.eql(abi.IID_IUnknown) or id.eql(iidForKind(kind))) {
        obj.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn asfAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *AsfObject = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn asfRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const obj: *AsfObject = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    obj.ref_count = 0;
    obj.kind = 0;
    const addr = @intFromPtr(obj);
    const base = @intFromPtr(&g_pool[0]);
    if (addr >= base) {
        const idx = (addr - base) / @sizeOf(AsfObject);
        if (idx < MAX_OBJECTS) g_used[idx] = false;
    }
    return 0;
}

const g_asf_vtbl = com.IUnknownVtbl{
    .QueryInterface = asfQueryInterface,
    .AddRef = asfAddRef,
    .Release = asfRelease,
};

fn createAsf(kind: AsfKind, cert: ?*anyopaque, rights: u32, pp_out: ?*?*anyopaque) i32 {
    const out = pp_out orelse return abi.E_POINTER;
    out.* = null;
    for (&g_used, 0..) |*u, i| {
        if (!u.*) {
            u.* = true;
            g_pool[i] = .{
                .lpVtbl = &g_asf_vtbl,
                .ref_count = 1,
                .kind = @intFromEnum(kind),
                .pad = .{ 0, 0, 0 },
                .rights = rights,
                .cert = cert,
            };
            out.* = @ptrCast(&g_pool[i]);
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn WMCreateReader(p_unk_cert: ?*anyopaque, dw_rights: u32, pp_reader: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    return createAsf(.reader, p_unk_cert, dw_rights, pp_reader);
}

pub export fn WMCreateWriter(p_unk_cert: ?*anyopaque, pp_writer: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    return createAsf(.writer, p_unk_cert, 0, pp_writer);
}

pub export fn WMCreateProfileManager(pp_profile_manager: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    return createAsf(.profile_manager, null, 0, pp_profile_manager);
}

pub export fn WMCreateSyncReader(p_unk_cert: ?*anyopaque, dw_rights: u32, pp_sync_reader: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    return createAsf(.sync_reader, p_unk_cert, dw_rights, pp_sync_reader);
}

pub export fn WMCreateEditor(pp_editor: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    return createAsf(.editor, null, 0, pp_editor);
}

pub export fn WMCreateIndexer(pp_indexer: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    return createAsf(.indexer, null, 0, pp_indexer);
}

test "wmasf create reader, writer, profile manager, sync reader, editor, indexer" {
    var r: ?*anyopaque = null;
    var w: ?*anyopaque = null;
    var pm: ?*anyopaque = null;
    var sr: ?*anyopaque = null;
    var ed: ?*anyopaque = null;
    var ix: ?*anyopaque = null;

    try std.testing.expectEqual(abi.S_OK, WMCreateReader(null, 1, &r));
    try std.testing.expectEqual(abi.S_OK, WMCreateWriter(null, &w));
    try std.testing.expectEqual(abi.S_OK, WMCreateProfileManager(&pm));
    try std.testing.expectEqual(abi.S_OK, WMCreateSyncReader(null, 2, &sr));
    try std.testing.expectEqual(abi.S_OK, WMCreateEditor(&ed));
    try std.testing.expectEqual(abi.S_OK, WMCreateIndexer(&ix));

    const r_obj: *AsfObject = @ptrCast(@alignCast(r.?));
    var qi: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, r_obj.lpVtbl.QueryInterface(r.?, &IID_IWMReader, &qi));
    try std.testing.expectEqual(abi.E_NOINTERFACE, r_obj.lpVtbl.QueryInterface(r.?, &IID_IWMWriter, &qi));
    try std.testing.expectEqual(@as(u32, 1), r_obj.lpVtbl.Release(r.?));
    try std.testing.expectEqual(@as(u32, 0), r_obj.lpVtbl.Release(r.?));

    _ = asfRelease(w.?);
    _ = asfRelease(pm.?);
    _ = asfRelease(sr.?);
    _ = asfRelease(ed.?);
    _ = asfRelease(ix.?);

    try std.testing.expectEqual(abi.E_POINTER, WMCreateIndexer(null));
}
