// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE credui.dll (x86_64, i386, aarch64).
// From-scratch Credential UI parsing, auth buffer pack/unpack, and SSO credential helpers.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const utf16 = common.utf16;
const cc = @import("crypto_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = cc.win_cc;
const DllBool = cc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return cc.dllTrue();
}

pub export fn CredUIInitControls() callconv(win_cc) i32 {
    return 1;
}

pub export fn CredUIConfirmCredentialsW(_: ?[*:0]const u16, _: i32) callconv(win_cc) u32 {
    return cc.ERROR_SUCCESS;
}

pub export fn CredUIParseUserNameW(
    full_name: ?[*:0]const u16,
    user_out: ?[*]u16,
    user_max: u32,
    domain_out: ?[*]u16,
    domain_max: u32,
) callconv(win_cc) u32 {
    const src = full_name orelse return cc.ERROR_INVALID_PARAMETER;
    const u_dst = user_out orelse return cc.ERROR_INVALID_PARAMETER;
    const d_dst = domain_out orelse return cc.ERROR_INVALID_PARAMETER;
    const len = utf16.lenW(src);

    var sep_idx: ?usize = null;
    for (0..len) |i| {
        if (src[i] == '\\') {
            sep_idx = i;
            break;
        }
    }

    if (sep_idx) |pos| {
        const dlen = pos;
        const ulen = len - pos - 1;
        if (dlen + 1 > domain_max or ulen + 1 > user_max) return cc.ERROR_INSUFFICIENT_BUFFER;
        @memcpy(d_dst[0..dlen], src[0..dlen]);
        d_dst[dlen] = 0;
        @memcpy(u_dst[0..ulen], src[pos + 1 .. len]);
        u_dst[ulen] = 0;
        return cc.ERROR_SUCCESS;
    }

    if (len + 1 > user_max or domain_max == 0) return cc.ERROR_INSUFFICIENT_BUFFER;
    d_dst[0] = 0;
    @memcpy(u_dst[0..len], src[0..len]);
    u_dst[len] = 0;
    return cc.ERROR_SUCCESS;
}

pub export fn CredPackAuthenticationBufferW(
    _: u32,
    user_name: ?[*:0]const u16,
    password: ?[*:0]const u16,
    packed_buf: ?[*]u8,
    packed_size: ?*u32,
) callconv(win_cc) i32 {
    const p_sz = packed_size orelse return 0;
    const ulen: u32 = @intCast(if (user_name) |u| utf16.lenW(u) else 0);
    const plen: u32 = @intCast(if (password) |p| utf16.lenW(p) else 0);
    const need: u32 = 8 + (ulen + 1) * 2 + (plen + 1) * 2;
    if (packed_buf == null or p_sz.* < need) {
        p_sz.* = need;
        return 0;
    }
    const out = packed_buf.?;
    std.mem.writeInt(u32, out[0..4], ulen, .little);
    std.mem.writeInt(u32, out[4..8], plen, .little);
    var off: usize = 8;
    if (user_name) |u| {
        for (0..ulen) |i| {
            std.mem.writeInt(u16, out[off..][0..2], u[i], .little);
            off += 2;
        }
    }
    std.mem.writeInt(u16, out[off..][0..2], 0, .little);
    off += 2;
    if (password) |p| {
        for (0..plen) |i| {
            std.mem.writeInt(u16, out[off..][0..2], p[i], .little);
            off += 2;
        }
    }
    std.mem.writeInt(u16, out[off..][0..2], 0, .little);
    p_sz.* = need;
    return 1;
}

pub export fn CredUnPackAuthenticationBufferW(
    _: u32,
    auth_buf: ?[*]const u8,
    auth_size: u32,
    user_out: ?[*]u16,
    user_max: ?*u32,
    domain_out: ?[*]u16,
    domain_max: ?*u32,
    pass_out: ?[*]u16,
    pass_max: ?*u32,
) callconv(win_cc) i32 {
    const buf = auth_buf orelse return 0;
    if (auth_size < 8) return 0;
    const ulen = std.mem.readInt(u32, buf[0..4], .little);
    const plen = std.mem.readInt(u32, buf[4..8], .little);
    const need = 8 + (ulen + 1) * 2 + (plen + 1) * 2;
    if (auth_size < need) return 0;

    if (domain_out != null and domain_max != null and domain_max.?.* > 0) {
        domain_out.?[0] = 0;
        domain_max.?.* = 1;
    }
    if (user_out != null and user_max != null) {
        if (user_max.?.* < ulen + 1) {
            user_max.?.* = ulen + 1;
            return 0;
        }
        for (0..ulen + 1) |i| {
            user_out.?[i] = std.mem.readInt(u16, buf[8 + i * 2 ..][0..2], .little);
        }
        user_max.?.* = ulen + 1;
    }
    const p_off = 8 + (ulen + 1) * 2;
    if (pass_out != null and pass_max != null) {
        if (pass_max.?.* < plen + 1) {
            pass_max.?.* = plen + 1;
            return 0;
        }
        for (0..plen + 1) |i| {
            pass_out.?[i] = std.mem.readInt(u16, buf[p_off + i * 2 ..][0..2], .little);
        }
        pass_max.?.* = plen + 1;
    }
    return 1;
}

pub export fn CredUIPromptForCredentialsW(
    _: ?*anyopaque,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    _: u32,
    _: ?[*]u16,
    _: u32,
    _: ?[*]u16,
    _: u32,
    _: ?*i32,
    _: u32,
) callconv(win_cc) u32 {
    return cc.ERROR_CANCELLED;
}

pub export fn CredUIPromptForWindowsCredentialsW(
    _: ?*anyopaque,
    _: u32,
    _: ?*u32,
    _: ?*const anyopaque,
    _: u32,
    pp_out: ?*?*anyopaque,
    p_out_sz: ?*u32,
    _: ?*i32,
    _: u32,
) callconv(win_cc) u32 {
    if (pp_out) |p| p.* = null;
    if (p_out_sz) |s| s.* = 0;
    return cc.ERROR_CANCELLED;
}

pub export fn SspiPromptForCredentialsW(
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    _: u32,
    _: ?[*:0]const u16,
    _: ?*const anyopaque,
    pp_out: ?*?*anyopaque,
    _: ?*i32,
    _: u32,
) callconv(win_cc) u32 {
    if (pp_out) |p| p.* = null;
    return cc.ERROR_CANCELLED;
}

pub export fn CredUIReadSSOCredA(_: ?[*:0]const u8, pp_user: ?*?[*:0]u8) callconv(win_cc) u32 {
    if (pp_user) |p| p.* = null;
    return cc.ERROR_NOT_FOUND;
}

pub export fn CredUIReadSSOCredW(_: ?[*:0]const u16, pp_user: ?*?[*:0]u16) callconv(win_cc) u32 {
    if (pp_user) |p| p.* = null;
    return cc.ERROR_NOT_FOUND;
}

pub export fn CredUIStoreSSOCredA(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: i32) callconv(win_cc) u32 {
    return cc.ERROR_SUCCESS;
}

pub export fn CredUIStoreSSOCredW(_: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: i32) callconv(win_cc) u32 {
    return cc.ERROR_SUCCESS;
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return cc.S_OK;
}
