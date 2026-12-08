// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE mssip32.dll — Subject Interface Package (SIP) registry & signing API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

// Standard Microsoft SIP GUIDs
pub const SIP_GUID_PE = abi.Guid{
    .data1 = 0xC689AAB8,
    .data2 = 0x8E78,
    .data3 = 0x11D0,
    .data4 = .{ 0x8C, 0x47, 0x00, 0xC0, 0x4F, 0xC2, 0x95, 0xEE },
};

pub const SIP_GUID_CAB = abi.Guid{
    .data1 = 0xC689AABA,
    .data2 = 0x8E78,
    .data3 = 0x11D0,
    .data4 = .{ 0x8C, 0x47, 0x00, 0xC0, 0x4F, 0xC2, 0x95, 0xEE },
};

pub const SIP_GUID_CAT = abi.Guid{
    .data1 = 0xDE351A43,
    .data2 = 0x8E59,
    .data3 = 0x11D0,
    .data4 = .{ 0x8C, 0x47, 0x00, 0xC0, 0x4F, 0xC2, 0x95, 0xEE },
};

pub const SipAddNewProvider = extern struct {
    cb_struct: u32,
    pg_subject: ?*const abi.Guid,
    pwsz_dll_file_name: ?[*:0]const u16,
    pwsz_magic_number: ?[*:0]const u16,
    pwsz_is_function_name: ?[*:0]const u16,
    pwsz_get_func_name: ?[*:0]const u16,
    pwsz_put_func_name: ?[*:0]const u16,
    pwsz_create_func_name: ?[*:0]const u16,
    pwsz_verify_func_name: ?[*:0]const u16,
    pwsz_remove_func_name: ?[*:0]const u16,
    pwsz_is_function_name_fmt2: ?[*:0]const u16,
};

pub const SipSubjectInfo = extern struct {
    cb_size: u32,
    pg_subject_type: ?*const abi.Guid,
    h_file: usize,
    pws_file_name: ?[*:0]const u16,
    pws_display_name: ?[*:0]const u16,
};

pub const SipIndirectData = extern struct {
    digest_len: u32,
    digest: [32]u8,
};

const MAX_PROVIDERS: usize = 16;
const MAX_SIGNED_MSGS: usize = 8;

const ProviderSlot = struct {
    active: bool = false,
    guid: abi.Guid = std.mem.zeroes(abi.Guid),
};

const SignedMsgSlot = struct {
    active: bool = false,
    h_file: usize = 0,
    index: u32 = 0,
    encoding_type: u32 = 0,
    len: u32 = 0,
    data: [256]u8 = @splat(0),
};

var g_providers: [MAX_PROVIDERS]ProviderSlot = @splat(.{});
var g_signed_msgs: [MAX_SIGNED_MSGS]SignedMsgSlot = @splat(.{});

fn endsWithIgnoreCaseW(s: []const u16, suffix: []const u8) bool {
    if (s.len < suffix.len) return false;
    return utf16.eqlUtf16IgnoreCaseAscii(s[s.len - suffix.len ..], suffix);
}

pub export fn CryptSIPRetrieveSubjectGuid(
    file_name: ?[*:0]const u16,
    _: usize,
    pg_action_id: ?*abi.Guid,
) callconv(abi.win_cc) abi.DllBool {
    const out = pg_action_id orelse return abi.dllFalse();
    const fname = file_name orelse return abi.dllFalse();
    const slice = fname[0..utf16.lenW(fname)];
    if (slice.len == 0) return abi.dllFalse();

    if (endsWithIgnoreCaseW(slice, ".cab")) {
        out.* = SIP_GUID_CAB;
        return abi.dllTrue();
    }
    if (endsWithIgnoreCaseW(slice, ".cat")) {
        out.* = SIP_GUID_CAT;
        return abi.dllTrue();
    }
    if (endsWithIgnoreCaseW(slice, ".exe") or endsWithIgnoreCaseW(slice, ".dll") or endsWithIgnoreCaseW(slice, ".sys") or endsWithIgnoreCaseW(slice, ".ocx")) {
        out.* = SIP_GUID_PE;
        return abi.dllTrue();
    }
    return abi.dllFalse();
}

pub export fn CryptSIPPutSignedDataMsg(
    p_subject_info: ?*SipSubjectInfo,
    dw_encoding_type: u32,
    pdw_index: ?*u32,
    cb_signed_data_msg: u32,
    pb_signed_data_msg: ?[*]const u8,
) callconv(abi.win_cc) abi.DllBool {
    const info = p_subject_info orelse return abi.dllFalse();
    const msg = pb_signed_data_msg orelse return abi.dllFalse();
    if (cb_signed_data_msg == 0 or cb_signed_data_msg > 256) return abi.dllFalse();

    for (&g_signed_msgs, 0..) |*slot, idx| {
        if (!slot.active) {
            slot.* = .{
                .active = true,
                .h_file = info.h_file,
                .index = @intCast(idx),
                .encoding_type = dw_encoding_type,
                .len = cb_signed_data_msg,
            };
            @memcpy(slot.data[0..cb_signed_data_msg], msg[0..cb_signed_data_msg]);
            if (pdw_index) |pidx| pidx.* = slot.index;
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

pub export fn CryptSIPGetSignedDataMsg(
    p_subject_info: ?*SipSubjectInfo,
    pdw_encoding_type: ?*u32,
    dw_index: u32,
    pcb_signed_data_msg: ?*u32,
    pb_signed_data_msg: ?[*]u8,
) callconv(abi.win_cc) abi.DllBool {
    const info = p_subject_info orelse return abi.dllFalse();
    const sz = pcb_signed_data_msg orelse return abi.dllFalse();

    for (&g_signed_msgs) |*slot| {
        if (slot.active and slot.h_file == info.h_file and slot.index == dw_index) {
            if (pdw_encoding_type) |enc| enc.* = slot.encoding_type;
            if (pb_signed_data_msg == null or sz.* < slot.len) {
                sz.* = slot.len;
                return abi.dllTrue();
            }
            @memcpy(pb_signed_data_msg.?[0..slot.len], slot.data[0..slot.len]);
            sz.* = slot.len;
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

pub export fn CryptSIPCreateIndirectData(
    p_subject_info: ?*SipSubjectInfo,
    pcb_indirect_data: ?*u32,
    p_indirect_data: ?*SipIndirectData,
) callconv(abi.win_cc) abi.DllBool {
    const info = p_subject_info orelse return abi.dllFalse();
    const sz = pcb_indirect_data orelse return abi.dllFalse();
    if (p_indirect_data == null or sz.* < @sizeOf(SipIndirectData)) {
        sz.* = @sizeOf(SipIndirectData);
        return abi.dllTrue();
    }
    var hasher = std.crypto.hash.sha2.Sha256.init(.{});
    var hbytes: [8]u8 = undefined;
    std.mem.writeInt(u64, &hbytes, @as(u64, info.h_file), .little);
    hasher.update(&hbytes);
    if (info.pws_file_name) |w| {
        const wlen = utf16.lenW(w);
        for (0..wlen) |i| {
            const pair = [2]u8{ @truncate(w[i] & 0xFF), @truncate(w[i] >> 8) };
            hasher.update(&pair);
        }
    }
    var out = p_indirect_data.?;
    out.digest_len = 32;
    hasher.final(&out.digest);
    sz.* = @sizeOf(SipIndirectData);
    return abi.dllTrue();
}

pub export fn CryptSIPVerifyIndirectData(
    p_subject_info: ?*SipSubjectInfo,
    p_indirect_data: ?*SipIndirectData,
) callconv(abi.win_cc) abi.DllBool {
    const info = p_subject_info orelse return abi.dllFalse();
    const supplied = p_indirect_data orelse return abi.dllFalse();
    if (supplied.digest_len != 32) return abi.dllFalse();

    var expected: SipIndirectData = std.mem.zeroes(SipIndirectData);
    var sz: u32 = @sizeOf(SipIndirectData);
    if (CryptSIPCreateIndirectData(info, &sz, &expected) == abi.dllFalse()) return abi.dllFalse();
    return if (std.mem.eql(u8, &expected.digest, &supplied.digest)) abi.dllTrue() else abi.dllFalse();
}

pub export fn CryptSIPAddProvider(ps_new_prov: ?*SipAddNewProvider) callconv(abi.win_cc) abi.DllBool {
    const prov = ps_new_prov orelse return abi.dllFalse();
    const guid = prov.pg_subject orelse return abi.dllFalse();
    if (prov.cb_struct < @sizeOf(SipAddNewProvider)) return abi.dllFalse();

    for (&g_providers) |*slot| {
        if (slot.active and slot.guid.eql(guid.*)) return abi.dllTrue();
    }
    for (&g_providers) |*slot| {
        if (!slot.active) {
            slot.* = .{ .active = true, .guid = guid.* };
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

pub export fn CryptSIPRemoveProvider(pg_prov: ?*const abi.Guid) callconv(abi.win_cc) abi.DllBool {
    const guid = pg_prov orelse return abi.dllFalse();
    for (&g_providers) |*slot| {
        if (slot.active and slot.guid.eql(guid.*)) {
            slot.active = false;
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "mssip32 SIP GUID detection, signed msg put/get, indirect digest, and provider registration" {
    var fname: [32]u16 = @splat(0);
    _ = utf16.asciiToUtf16Buf("app.exe", &fname);
    var guid = std.mem.zeroes(abi.Guid);
    try std.testing.expectEqual(abi.dllTrue(), CryptSIPRetrieveSubjectGuid(@ptrCast(&fname), 0, &guid));
    try std.testing.expect(guid.eql(SIP_GUID_PE));

    var info = SipSubjectInfo{
        .cb_size = @sizeOf(SipSubjectInfo),
        .pg_subject_type = &SIP_GUID_PE,
        .h_file = 0x42,
        .pws_file_name = @ptrCast(&fname),
        .pws_display_name = null,
    };

    const sig = "PKCS7-SIGNED-BLOB";
    var idx: u32 = 99;
    try std.testing.expectEqual(abi.dllTrue(), CryptSIPPutSignedDataMsg(&info, 1, &idx, sig.len, sig));

    var out_sig: [64]u8 = @splat(0);
    var out_len: u32 = out_sig.len;
    var enc: u32 = 0;
    try std.testing.expectEqual(abi.dllTrue(), CryptSIPGetSignedDataMsg(&info, &enc, idx, &out_len, &out_sig));
    try std.testing.expectEqualStrings(sig, out_sig[0..out_len]);

    var indirect = std.mem.zeroes(SipIndirectData);
    var ind_sz: u32 = @sizeOf(SipIndirectData);
    try std.testing.expectEqual(abi.dllTrue(), CryptSIPCreateIndirectData(&info, &ind_sz, &indirect));
    try std.testing.expectEqual(abi.dllTrue(), CryptSIPVerifyIndirectData(&info, &indirect));

    var new_prov = std.mem.zeroes(SipAddNewProvider);
    new_prov.cb_struct = @sizeOf(SipAddNewProvider);
    new_prov.pg_subject = &abi.IID_IUnknown;
    try std.testing.expectEqual(abi.dllTrue(), CryptSIPAddProvider(&new_prov));
    try std.testing.expectEqual(abi.dllTrue(), CryptSIPRemoveProvider(&abi.IID_IUnknown));
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
}
