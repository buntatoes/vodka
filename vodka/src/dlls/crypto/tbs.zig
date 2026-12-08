// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE tbs.dll (x86_64, i386, aarch64).
// From-scratch TPM Base Services (TBS) context & device info APIs.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const utf16 = common.utf16;
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub const TBS_SUCCESS: u32 = 0;
pub const TBS_E_TPM_NOT_FOUND: u32 = 0x8028400F;

pub const TPM_DEVICE_INFO = extern struct {
    structVersion: u32 = 1,
    tpmVersion: u32 = 2,
    tpmInterfaceType: u32 = 1,
    tpmImpRevision: u32 = 1,
};

var g_tbs_counter: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn Tbsi_Context_Create(_: ?*const anyopaque, ph_ctx: ?*usize) callconv(win_cc) u32 {
    const out = ph_ctx orelse return cc.ERROR_INVALID_PARAMETER;
    out.* = 0x7B50_0000 | g_tbs_counter.fetchAdd(1, .acq_rel);
    return TBS_SUCCESS;
}

pub export fn Tbsip_Context_Close(_: usize) callconv(win_cc) u32 {
    return TBS_SUCCESS;
}

pub export fn Tbsi_GetDeviceInfo(size: u32, info: ?*TPM_DEVICE_INFO) callconv(win_cc) u32 {
    const out = info orelse return cc.ERROR_INVALID_PARAMETER;
    if (size < @sizeOf(TPM_DEVICE_INFO)) return cc.ERROR_INSUFFICIENT_BUFFER;
    out.* = .{};
    return TBS_SUCCESS;
}

pub export fn GetDeviceIDString(out: ?[*]u16, max_chars: u32, out_chars: ?*u32, is_tpm: ?*i32) callconv(win_cc) u32 {
    const id_str = "VODKA-TPM-2.0-VIRTUAL";
    if (is_tpm) |p| p.* = 1;
    if (out_chars) |c| c.* = id_str.len + 1;
    if (out == null or max_chars < id_str.len + 1) return cc.ERROR_INSUFFICIENT_BUFFER;
    _ = utf16.asciiToUtf16Buf(id_str, out.?[0..max_chars]);
    return TBS_SUCCESS;
}
