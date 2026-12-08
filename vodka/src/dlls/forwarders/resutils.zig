// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE resutils.dll (Cluster Resource Utilities).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const ERROR_MORE_DATA: u32 = 234;

pub const CLUSPROP_SYNTAX_ENDMARK: u32 = 0x00000000;
pub const CLUSPROP_SYNTAX_NAME: u32 = 0x00040003;
pub const CLUSPROP_SYNTAX_LIST_VALUE_SZ: u32 = 0x00010003;
pub const CLUSPROP_SYNTAX_LIST_VALUE_DWORD: u32 = 0x00010004;

pub const CLUSPROP_FORMAT_SZ: u32 = 3;
pub const CLUSPROP_FORMAT_DWORD: u32 = 4;

pub const RESUTIL_PROPERTY_ITEM = extern struct {
    Name: ?[*:0]const u16,
    KeyName: ?[*:0]const u16,
    Format: u32,
    Default: usize,
    Minimum: u32,
    Maximum: u32,
    Flags: u32,
    Offset: u32,
};

const MAX_KV_ENTRIES = 32;
const KvEntry = struct {
    used: bool = false,
    hkey: usize = 0,
    name: [64]u16 = @splat(0),
    is_sz: bool = false,
    dword_val: u32 = 0,
    sz_val: [128]u16 = @splat(0),
};

var g_kv_store: [MAX_KV_ENTRIES]KvEntry = @splat(.{});
var g_sz_pool: [8][128]u16 = @splat(@splat(0));
var g_sz_pool_idx: usize = 0;

fn align4(n: usize) usize {
    return (n + 3) & ~@as(usize, 3);
}

fn readU32LE(buf: [*]const u8, off: usize) u32 {
    return std.mem.readInt(u32, buf[off..][0..4], .little);
}

fn writeU32LE(buf: [*]u8, off: usize, val: u32) void {
    std.mem.writeInt(u32, buf[off..][0..4], val, .little);
}

fn wideEqlIgnoreCase(a: []const u16, b: []const u16) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la: u16 = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb: u16 = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

fn findPropValue(
    prop_list: [*]const u8,
    list_size: u32,
    prop_name: [*:0]const u16,
    wanted_syntax: u32,
) ?struct { off: usize, len: usize } {
    if (list_size < 4) return null;
    const count = readU32LE(prop_list, 0);
    const target_len = utf16.lenW(prop_name);
    var off: usize = 4;
    var prop_idx: u32 = 0;

    while (prop_idx < count and off + 8 <= list_size) : (prop_idx += 1) {
        const name_syn = readU32LE(prop_list, off);
        const name_bytes = readU32LE(prop_list, off + 4);
        off += 8;
        if (name_syn != CLUSPROP_SYNTAX_NAME or off + name_bytes > list_size) return null;

        var matched = false;
        if (name_bytes >= 2 and (name_bytes % 2) == 0) {
            const wcount = name_bytes / 2;
            const actual_chars = if (wcount > 0 and std.mem.readInt(u16, prop_list[off + (wcount - 1) * 2 ..][0..2], .little) == 0)
                wcount - 1
            else
                wcount;
            if (actual_chars == target_len) {
                matched = true;
                for (0..target_len) |i| {
                    const cw = std.mem.readInt(u16, prop_list[off + i * 2 ..][0..2], .little);
                    const ca: u16 = if (cw >= 'A' and cw <= 'Z') cw + 32 else cw;
                    const cb: u16 = if (prop_name[i] >= 'A' and prop_name[i] <= 'Z') prop_name[i] + 32 else prop_name[i];
                    if (ca != cb) {
                        matched = false;
                        break;
                    }
                }
            }
        }
        off += align4(name_bytes);

        while (off + 4 <= list_size) {
            const val_syn = readU32LE(prop_list, off);
            if (val_syn == CLUSPROP_SYNTAX_ENDMARK) {
                off += 4;
                break;
            }
            if (off + 8 > list_size) return null;
            const val_bytes = readU32LE(prop_list, off + 4);
            off += 8;
            if (off + val_bytes > list_size) return null;
            if (matched and val_syn == wanted_syntax) {
                return .{ .off = off, .len = val_bytes };
            }
            off += align4(val_bytes);
        }
    }
    return null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn ResUtilFindDwordProperty(
    pPropertyList: ?[*]const u8,
    cbPropertyListSize: u32,
    pszPropertyName: ?[*:0]const u16,
    pdwPropertyValue: ?*u32,
) callconv(abi.win_cc) u32 {
    const list = pPropertyList orelse return abi.ERROR_INVALID_PARAMETER;
    const name = pszPropertyName orelse return abi.ERROR_INVALID_PARAMETER;
    const hit = findPropValue(list, cbPropertyListSize, name, CLUSPROP_SYNTAX_LIST_VALUE_DWORD) orelse
        return abi.ERROR_FILE_NOT_FOUND;
    if (hit.len < 4) return abi.ERROR_INVALID_PARAMETER;
    if (pdwPropertyValue) |out| out.* = readU32LE(list, hit.off);
    return abi.ERROR_SUCCESS;
}

pub export fn ResUtilFindSzProperty(
    pPropertyList: ?[*]const u8,
    cbPropertyListSize: u32,
    pszPropertyName: ?[*:0]const u16,
    ppszPropertyValue: ?*?[*]u16,
) callconv(abi.win_cc) u32 {
    const list = pPropertyList orelse return abi.ERROR_INVALID_PARAMETER;
    const name = pszPropertyName orelse return abi.ERROR_INVALID_PARAMETER;
    const hit = findPropValue(list, cbPropertyListSize, name, CLUSPROP_SYNTAX_LIST_VALUE_SZ) orelse
        return abi.ERROR_FILE_NOT_FOUND;
    if (ppszPropertyValue) |out| {
        const slot = g_sz_pool_idx % g_sz_pool.len;
        g_sz_pool_idx +%= 1;
        const wcount = @min(hit.len / 2, g_sz_pool[slot].len - 1);
        for (0..wcount) |i| {
            g_sz_pool[slot][i] = std.mem.readInt(u16, list[hit.off + i * 2 ..][0..2], .little);
        }
        g_sz_pool[slot][wcount] = 0;
        out.* = &g_sz_pool[slot];
    }
    return abi.ERROR_SUCCESS;
}

pub export fn ResUtilPropertyListFromParameterBlock(
    pPropertyTable: ?[*]const RESUTIL_PROPERTY_ITEM,
    pOutPropertyList: ?[*]u8,
    pcbOutPropertyListSize: ?*u32,
    pInParams: ?[*]const u8,
    pcbBytesReturned: ?*u32,
    pcbRequired: ?*u32,
) callconv(abi.win_cc) u32 {
    const table = pPropertyTable orelse return abi.ERROR_INVALID_PARAMETER;
    const params = pInParams orelse return abi.ERROR_INVALID_PARAMETER;
    const out_size_ptr = pcbOutPropertyListSize orelse return abi.ERROR_INVALID_PARAMETER;

    var prop_count: u32 = 0;
    var required: usize = 4;
    while (table[prop_count].Name != null) : (prop_count += 1) {
        const item = table[prop_count];
        const name_bytes = (utf16.lenW(item.Name) + 1) * 2;
        required += 8 + align4(name_bytes);
        if (item.Format == CLUSPROP_FORMAT_DWORD) {
            required += 8 + 4;
        } else if (item.Format == CLUSPROP_FORMAT_SZ) {
            const p_ptr: *const ?[*:0]const u16 = @ptrCast(@alignCast(params + item.Offset));
            const s_bytes = if (p_ptr.*) |s| (utf16.lenW(s) + 1) * 2 else 2;
            required += 8 + align4(s_bytes);
        }
        required += 4; // ENDMARK
    }

    if (pcbRequired) |req| req.* = @intCast(required);
    if (pOutPropertyList == null or out_size_ptr.* < required) {
        if (pcbBytesReturned) |ret| ret.* = 0;
        return ERROR_MORE_DATA;
    }

    const dst = pOutPropertyList.?;
    writeU32LE(dst, 0, prop_count);
    var off: usize = 4;
    for (0..prop_count) |idx| {
        const item = table[idx];
        const name = item.Name.?;
        const nchars = utf16.lenW(name) + 1;
        const nbytes = nchars * 2;
        writeU32LE(dst, off, CLUSPROP_SYNTAX_NAME);
        writeU32LE(dst, off + 4, @intCast(nbytes));
        off += 8;
        for (0..nchars) |i| std.mem.writeInt(u16, dst[off + i * 2 ..][0..2], name[i], .little);
        const aligned_n = align4(nbytes);
        for (nbytes..aligned_n) |k| dst[off + k] = 0;
        off += aligned_n;

        if (item.Format == CLUSPROP_FORMAT_DWORD) {
            const val_ptr: *const u32 = @ptrCast(@alignCast(params + item.Offset));
            writeU32LE(dst, off, CLUSPROP_SYNTAX_LIST_VALUE_DWORD);
            writeU32LE(dst, off + 4, 4);
            writeU32LE(dst, off + 8, val_ptr.*);
            off += 12;
        } else if (item.Format == CLUSPROP_FORMAT_SZ) {
            const p_ptr: *const ?[*:0]const u16 = @ptrCast(@alignCast(params + item.Offset));
            const s_chars: usize = if (p_ptr.*) |s| utf16.lenW(s) + 1 else 1;
            const s_bytes = s_chars * 2;
            writeU32LE(dst, off, CLUSPROP_SYNTAX_LIST_VALUE_SZ);
            writeU32LE(dst, off + 4, @intCast(s_bytes));
            off += 8;
            if (p_ptr.*) |s| {
                for (0..s_chars) |i| std.mem.writeInt(u16, dst[off + i * 2 ..][0..2], s[i], .little);
            } else {
                std.mem.writeInt(u16, dst[off..][0..2], 0, .little);
            }
            const aligned_s = align4(s_bytes);
            for (s_bytes..aligned_s) |k| dst[off + k] = 0;
            off += aligned_s;
        }
        writeU32LE(dst, off, CLUSPROP_SYNTAX_ENDMARK);
        off += 4;
    }

    if (pcbBytesReturned) |ret| ret.* = @intCast(off);
    return abi.ERROR_SUCCESS;
}

fn upsertKv(hkey: ?*anyopaque, name: [*:0]const u16) ?*KvEntry {
    const key_id = @intFromPtr(hkey);
    const nlen = @min(utf16.lenW(name), 63);
    var free_slot: ?*KvEntry = null;
    for (&g_kv_store) |*e| {
        if (e.used and e.hkey == key_id) {
            const elen = utf16.lenW(@ptrCast(&e.name[0]));
            if (wideEqlIgnoreCase(e.name[0..elen], name[0..nlen])) return e;
        }
        if (!e.used and free_slot == null) free_slot = e;
    }
    const target = free_slot orelse return null;
    target.* = .{ .used = true, .hkey = key_id };
    for (0..nlen) |i| target.name[i] = name[i];
    target.name[nlen] = 0;
    return target;
}

pub export fn ResUtilSetDwordValue(
    hkeyClusterKey: ?*anyopaque,
    pszValueName: ?[*:0]const u16,
    dwNewValue: u32,
    pdwOutValue: ?*u32,
) callconv(abi.win_cc) u32 {
    const name = pszValueName orelse return abi.ERROR_INVALID_PARAMETER;
    const entry = upsertKv(hkeyClusterKey, name) orelse return abi.ERROR_NOT_ENOUGH_MEMORY;
    entry.is_sz = false;
    entry.dword_val = dwNewValue;
    if (pdwOutValue) |out| out.* = dwNewValue;
    return abi.ERROR_SUCCESS;
}

pub export fn ResUtilSetSzValue(
    hkeyClusterKey: ?*anyopaque,
    pszValueName: ?[*:0]const u16,
    pszNewValue: ?[*:0]const u16,
    ppszOutValue: ?*?[*]u16,
) callconv(abi.win_cc) u32 {
    const name = pszValueName orelse return abi.ERROR_INVALID_PARAMETER;
    const val = pszNewValue orelse return abi.ERROR_INVALID_PARAMETER;
    const entry = upsertKv(hkeyClusterKey, name) orelse return abi.ERROR_NOT_ENOUGH_MEMORY;
    entry.is_sz = true;
    const vlen = @min(utf16.lenW(val), entry.sz_val.len - 1);
    for (0..vlen) |i| entry.sz_val[i] = val[i];
    entry.sz_val[vlen] = 0;
    if (ppszOutValue) |out| out.* = &entry.sz_val;
    return abi.ERROR_SUCCESS;
}

pub export fn ResUtilStartResourceService(
    pszServiceName: ?[*:0]const u16,
    phServiceHandle: ?*?*anyopaque,
) callconv(abi.win_cc) u32 {
    const name = pszServiceName orelse return abi.ERROR_INVALID_PARAMETER;
    if (utf16.lenW(name) == 0) return abi.ERROR_INVALID_PARAMETER;
    if (phServiceHandle) |out| out.* = @ptrFromInt(0x5001);
    return abi.ERROR_SUCCESS;
}

test "resutils builds CLUSPROP_LIST from parameter block and finds DWORD and SZ properties" {
    const Params = extern struct {
        port: u32,
        host: ?[*:0]const u16,
    };

    const w_port = [_:0]u16{ 'P', 'o', 'r', 't' };
    const w_host = [_:0]u16{ 'H', 'o', 's', 't' };
    const w_val = [_:0]u16{ 'n', 'o', 'd', 'e', '1' };

    const table = [_]RESUTIL_PROPERTY_ITEM{
        .{ .Name = &w_port, .KeyName = null, .Format = CLUSPROP_FORMAT_DWORD, .Default = 0, .Minimum = 0, .Maximum = 65535, .Flags = 0, .Offset = @offsetOf(Params, "port") },
        .{ .Name = &w_host, .KeyName = null, .Format = CLUSPROP_FORMAT_SZ, .Default = 0, .Minimum = 0, .Maximum = 0, .Flags = 0, .Offset = @offsetOf(Params, "host") },
        .{ .Name = null, .KeyName = null, .Format = 0, .Default = 0, .Minimum = 0, .Maximum = 0, .Flags = 0, .Offset = 0 },
    };

    const p = Params{ .port = 8080, .host = &w_val };
    var buf: [256]u8 = @splat(0);
    var buf_sz: u32 = buf.len;
    var returned: u32 = 0;
    var required: u32 = 0;
    try std.testing.expectEqual(
        abi.ERROR_SUCCESS,
        ResUtilPropertyListFromParameterBlock(&table, &buf, &buf_sz, @ptrCast(&p), &returned, &required),
    );
    try std.testing.expect(returned > 0 and returned == required);

    var found_port: u32 = 0;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, ResUtilFindDwordProperty(&buf, returned, &w_port, &found_port));
    try std.testing.expectEqual(@as(u32, 8080), found_port);

    var found_host: ?[*]u16 = null;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, ResUtilFindSzProperty(&buf, returned, &w_host, &found_host));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(found_host.?[0..5], "node1"));

    var out_dw: u32 = 0;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, ResUtilSetDwordValue(@ptrFromInt(1), &w_port, 9090, &out_dw));
    try std.testing.expectEqual(@as(u32, 9090), out_dw);

    var svc: ?*anyopaque = null;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, ResUtilStartResourceService(&w_host, &svc));
    try std.testing.expect(svc != null);
}
