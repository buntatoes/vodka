// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch wldap32.dll (Win32 Lightweight Directory Access Protocol API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

const LDAP_SUCCESS: u32 = 0x00;
const LDAP_PARAM_ERROR: u32 = 0x59;
const LDAP_SERVER_DOWN: u32 = 0x51;

var g_ldap_err_ok_a = "Success".*;
var g_ldap_err_fail_a = "LDAP Error".*;
var g_ldap_err_ok_w: [8]u16 = .{ 'S', 'u', 'c', 'c', 'e', 's', 's', 0 };
var g_ldap_err_fail_w: [11]u16 = .{ 'L', 'D', 'A', 'P', ' ', 'E', 'r', 'r', 'o', 'r', 0 };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn ldap_initA(host: ?[*:0]const u8, port: u32) callconv(win_cc) ?*net.LdapSession {
    const h = if (host) |p| p[0..net.lenA(p)] else "localhost";
    return net.ldapAllocSession(h, port, false);
}

pub export fn ldap_init(host: ?[*:0]const u8, port: u32) callconv(win_cc) ?*net.LdapSession {
    return ldap_initA(host, port);
}

pub export fn ldap_initW(host: ?[*:0]const u16, port: u32) callconv(win_cc) ?*net.LdapSession {
    var abuf: [128]u8 = @splat(0);
    const n = if (host) |p| net.utf16ToAsciiBuf(p[0..net.lenW(p)], &abuf) else 0;
    return net.ldapAllocSession(abuf[0..n], port, false);
}

pub export fn ldap_openA(host: ?[*:0]const u8, port: u32) callconv(win_cc) ?*net.LdapSession {
    return ldap_initA(host, port);
}

pub export fn ldap_open(host: ?[*:0]const u8, port: u32) callconv(win_cc) ?*net.LdapSession {
    return ldap_initA(host, port);
}

pub export fn ldap_openW(host: ?[*:0]const u16, port: u32) callconv(win_cc) ?*net.LdapSession {
    return ldap_initW(host, port);
}

pub export fn ldap_sslinitA(host: ?[*:0]const u8, port: u32, secure: i32) callconv(win_cc) ?*net.LdapSession {
    const h = if (host) |p| p[0..net.lenA(p)] else "localhost";
    return net.ldapAllocSession(h, port, secure != 0);
}

pub export fn ldap_sslinit(host: ?[*:0]const u8, port: u32, secure: i32) callconv(win_cc) ?*net.LdapSession {
    return ldap_sslinitA(host, port, secure);
}

pub export fn ldap_sslinitW(host: ?[*:0]const u16, port: u32, secure: i32) callconv(win_cc) ?*net.LdapSession {
    var abuf: [128]u8 = @splat(0);
    const n = if (host) |p| net.utf16ToAsciiBuf(p[0..net.lenW(p)], &abuf) else 0;
    return net.ldapAllocSession(abuf[0..n], port, secure != 0);
}

pub export fn cldap_openA(host: ?[*:0]const u8, port: u32) callconv(win_cc) ?*net.LdapSession {
    return ldap_initA(host, port);
}

pub export fn cldap_open(host: ?[*:0]const u8, port: u32) callconv(win_cc) ?*net.LdapSession {
    return ldap_initA(host, port);
}

pub export fn cldap_openW(host: ?[*:0]const u16, port: u32) callconv(win_cc) ?*net.LdapSession {
    return ldap_initW(host, port);
}

pub export fn ldap_connect(ld: ?*net.LdapSession, _: ?*anyopaque) callconv(win_cc) u32 {
    if (ld == null) {
        net.ldapSetLastErr(LDAP_PARAM_ERROR);
        return LDAP_PARAM_ERROR;
    }
    net.ldapSetLastErr(LDAP_SUCCESS);
    return LDAP_SUCCESS;
}

pub export fn ldap_bind_sA(ld: ?*net.LdapSession, dn: ?[*:0]const u8, _: ?[*:0]const u8, _: u32) callconv(win_cc) u32 {
    const s = ld orelse {
        net.ldapSetLastErr(LDAP_PARAM_ERROR);
        return LDAP_PARAM_ERROR;
    };
    if (dn) |d| _ = net.copyAsciiToBuf(d[0..net.lenA(d)], &s.bind_dn);
    s.is_bound = 1;
    s.last_error = LDAP_SUCCESS;
    net.ldapSetLastErr(LDAP_SUCCESS);
    return LDAP_SUCCESS;
}

pub export fn ldap_bind_s(ld: ?*net.LdapSession, dn: ?[*:0]const u8, cred: ?[*:0]const u8, method: u32) callconv(win_cc) u32 {
    return ldap_bind_sA(ld, dn, cred, method);
}

pub export fn ldap_bind_sW(ld: ?*net.LdapSession, dn: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win_cc) u32 {
    const s = ld orelse {
        net.ldapSetLastErr(LDAP_PARAM_ERROR);
        return LDAP_PARAM_ERROR;
    };
    if (dn) |d| _ = net.utf16ToAsciiBuf(d[0..net.lenW(d)], &s.bind_dn);
    s.is_bound = 1;
    s.last_error = LDAP_SUCCESS;
    net.ldapSetLastErr(LDAP_SUCCESS);
    return LDAP_SUCCESS;
}

pub export fn ldap_simple_bind_sA(ld: ?*net.LdapSession, dn: ?[*:0]const u8, pw: ?[*:0]const u8) callconv(win_cc) u32 {
    return ldap_bind_sA(ld, dn, pw, 0x80);
}

pub export fn ldap_simple_bind_s(ld: ?*net.LdapSession, dn: ?[*:0]const u8, pw: ?[*:0]const u8) callconv(win_cc) u32 {
    return ldap_bind_sA(ld, dn, pw, 0x80);
}

pub export fn ldap_simple_bind_sW(ld: ?*net.LdapSession, dn: ?[*:0]const u16, pw: ?[*:0]const u16) callconv(win_cc) u32 {
    return ldap_bind_sW(ld, dn, pw, 0x80);
}

pub export fn ldap_unbind(ld: ?*net.LdapSession) callconv(win_cc) u32 {
    return net.ldapFreeSession(ld);
}

pub export fn ldap_unbind_s(ld: ?*net.LdapSession) callconv(win_cc) u32 {
    return net.ldapFreeSession(ld);
}

pub export fn ldap_search_sA(ld: ?*net.LdapSession, _: ?[*:0]const u8, _: u32, _: ?[*:0]const u8, _: ?[*]?[*:0]const u8, _: u32, res: ?*?*anyopaque) callconv(win_cc) u32 {
    if (res) |r| r.* = null;
    if (ld == null) {
        net.ldapSetLastErr(LDAP_PARAM_ERROR);
        return LDAP_PARAM_ERROR;
    }
    net.ldapSetLastErr(LDAP_SERVER_DOWN);
    return LDAP_SERVER_DOWN;
}

pub export fn ldap_search_s(ld: ?*net.LdapSession, base: ?[*:0]const u8, scope: u32, filter: ?[*:0]const u8, attrs: ?[*]?[*:0]const u8, attrsonly: u32, res: ?*?*anyopaque) callconv(win_cc) u32 {
    return ldap_search_sA(ld, base, scope, filter, attrs, attrsonly, res);
}

pub export fn ldap_search_sW(ld: ?*net.LdapSession, _: ?[*:0]const u16, _: u32, _: ?[*:0]const u16, _: ?[*]?[*:0]const u16, _: u32, res: ?*?*anyopaque) callconv(win_cc) u32 {
    if (res) |r| r.* = null;
    if (ld == null) {
        net.ldapSetLastErr(LDAP_PARAM_ERROR);
        return LDAP_PARAM_ERROR;
    }
    net.ldapSetLastErr(LDAP_SERVER_DOWN);
    return LDAP_SERVER_DOWN;
}

pub export fn ldap_get_optionA(ld: ?*net.LdapSession, opt: i32, out: ?*anyopaque) callconv(win_cc) u32 {
    const s = ld orelse return LDAP_PARAM_ERROR;
    const p = out orelse return LDAP_PARAM_ERROR;
    if (opt == 0x11) { // LDAP_OPT_PROTOCOL_VERSION
        @as(*u32, @ptrCast(@alignCast(p))).* = s.protocol_version;
    } else if (opt == 0x31) { // LDAP_OPT_ERROR_NUMBER
        @as(*u32, @ptrCast(@alignCast(p))).* = s.last_error;
    }
    return LDAP_SUCCESS;
}

pub export fn ldap_get_option(ld: ?*net.LdapSession, opt: i32, out: ?*anyopaque) callconv(win_cc) u32 {
    return ldap_get_optionA(ld, opt, out);
}

pub export fn ldap_get_optionW(ld: ?*net.LdapSession, opt: i32, out: ?*anyopaque) callconv(win_cc) u32 {
    return ldap_get_optionA(ld, opt, out);
}

pub export fn ldap_set_optionA(ld: ?*net.LdapSession, opt: i32, in_val: ?*const anyopaque) callconv(win_cc) u32 {
    if (ld) |s| {
        if (opt == 0x11 and in_val != null) {
            s.protocol_version = @as(*const u32, @ptrCast(@alignCast(in_val.?))).*;
        }
    }
    return LDAP_SUCCESS;
}

pub export fn ldap_set_option(ld: ?*net.LdapSession, opt: i32, in_val: ?*const anyopaque) callconv(win_cc) u32 {
    return ldap_set_optionA(ld, opt, in_val);
}

pub export fn ldap_set_optionW(ld: ?*net.LdapSession, opt: i32, in_val: ?*const anyopaque) callconv(win_cc) u32 {
    return ldap_set_optionA(ld, opt, in_val);
}

pub export fn ldap_count_entries(_: ?*net.LdapSession, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn ldap_first_entry(_: ?*net.LdapSession, _: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return null;
}

pub export fn ldap_next_entry(_: ?*net.LdapSession, _: ?*anyopaque) callconv(win_cc) ?*anyopaque {
    return null;
}

pub export fn ldap_msgfree(_: ?*anyopaque) callconv(win_cc) u32 {
    return LDAP_SUCCESS;
}

pub export fn ldap_memfree(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn ldap_memfreeA(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn ldap_memfreeW(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn ldap_value_free(_: ?*anyopaque) callconv(win_cc) u32 {
    return LDAP_SUCCESS;
}
pub export fn ldap_value_freeA(_: ?*anyopaque) callconv(win_cc) u32 {
    return LDAP_SUCCESS;
}
pub export fn ldap_value_freeW(_: ?*anyopaque) callconv(win_cc) u32 {
    return LDAP_SUCCESS;
}

pub export fn ldap_err2stringA(err: u32) callconv(win_cc) [*:0]u8 {
    return if (err == 0) @ptrCast(&g_ldap_err_ok_a) else @ptrCast(&g_ldap_err_fail_a);
}

pub export fn ldap_err2string(err: u32) callconv(win_cc) [*:0]u8 {
    return ldap_err2stringA(err);
}

pub export fn ldap_err2stringW(err: u32) callconv(win_cc) [*:0]u16 {
    return if (err == 0) @ptrCast(&g_ldap_err_ok_w) else @ptrCast(&g_ldap_err_fail_w);
}

pub export fn LdapGetLastError() callconv(win_cc) u32 {
    return net.ldapGetLastErr();
}

pub export fn LdapMapErrorToWin32(err: u32) callconv(win_cc) u32 {
    return if (err == 0) net.ERROR_SUCCESS else net.ERROR_NOT_FOUND;
}

pub export fn LdapUTF8ToUnicode(src: ?[*]const u8, src_len: i32, dst: ?[*]u16, dst_len: i32) callconv(win_cc) i32 {
    const s = src orelse return 0;
    const sl: usize = if (src_len < 0) net.lenA(@ptrCast(s)) else @intCast(src_len);
    if (dst == null or dst_len <= 0) return @intCast(sl + 1);
    const n = net.asciiToUtf16Buf(s[0..sl], dst.?[0..@intCast(dst_len)]);
    return @intCast(n);
}

pub export fn LdapUnicodeToUTF8(src: ?[*]const u16, src_len: i32, dst: ?[*]u8, dst_len: i32) callconv(win_cc) i32 {
    const s = src orelse return 0;
    const sl: usize = if (src_len < 0) net.lenW(@ptrCast(s)) else @intCast(src_len);
    if (dst == null or dst_len <= 0) return @intCast(sl + 1);
    const n = net.utf16ToAsciiBuf(s[0..sl], dst.?[0..@intCast(dst_len)]);
    return @intCast(n);
}

pub export fn ber_alloc_t(_: i32) callconv(win_cc) ?*anyopaque {
    var p: ?*anyopaque = null;
    _ = net.netApiBufferAllocate(64, &p);
    return p;
}

pub export fn ber_free(ber: ?*anyopaque, _: i32) callconv(win_cc) void {
    _ = net.netApiBufferFree(ber);
}

pub export fn ber_bvfree(bv: ?*anyopaque) callconv(win_cc) void {
    _ = net.netApiBufferFree(bv);
}
