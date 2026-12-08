// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE sechost.dll (cross-compiled to x86_64, i386, aarch64 Windows PE).
// From-scratch BSD-3-Clause SCM, SDDL, Local Account Lookup, LSA, Credential Manager,
// and ETW Trace Controller exports backed by core/sec_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const sec = @import("core/sec_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const BOOL = sec.BOOL;
pub const DWORD = sec.DWORD;
pub const ULONG = sec.ULONG;
pub const NTSTATUS = sec.NTSTATUS;
pub const SC_HANDLE = sec.SC_HANDLE;
pub const SERVICE_STATUS_HANDLE = sec.SERVICE_STATUS_HANDLE;
pub const LSA_HANDLE = sec.LSA_HANDLE;
pub const TRACEHANDLE = sec.TRACEHANDLE;

fn sliceA(ptr: ?[*:0]const u8) []const u8 {
    const p = ptr orelse return "";
    return p[0..utf16.lenA(p)];
}

fn wideToAscii(ptr: ?[*:0]const u16, buf: []u8) []const u8 {
    const p = ptr orelse return "";
    const n = utf16.utf16ToAsciiBuf(p[0..utf16.lenW(p)], buf);
    return buf[0..n];
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// Service Control Manager (SCM) APIs
// ============================================================================

pub export fn OpenSCManagerA(_: ?[*:0]const u8, _: ?[*:0]const u8, access: DWORD) callconv(win_cc) SC_HANDLE {
    return sec.openSCManager(access);
}

pub export fn OpenSCManagerW(_: ?[*:0]const u16, _: ?[*:0]const u16, access: DWORD) callconv(win_cc) SC_HANDLE {
    return sec.openSCManager(access);
}

pub export fn CreateServiceA(
    h_scm: SC_HANDLE,
    name: ?[*:0]const u8,
    display: ?[*:0]const u8,
    access: DWORD,
    svc_type: DWORD,
    start_type: DWORD,
    err_ctrl: DWORD,
    bin_path: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?*DWORD,
    _: ?[*:0]const u8,
    start_name: ?[*:0]const u8,
    _: ?[*:0]const u8,
) callconv(win_cc) SC_HANDLE {
    return sec.createServiceAscii(h_scm, sliceA(name), sliceA(display), access, svc_type, start_type, err_ctrl, sliceA(bin_path), sliceA(start_name));
}

pub export fn CreateServiceW(
    h_scm: SC_HANDLE,
    name: ?[*:0]const u16,
    display: ?[*:0]const u16,
    access: DWORD,
    svc_type: DWORD,
    start_type: DWORD,
    err_ctrl: DWORD,
    bin_path: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?*DWORD,
    _: ?[*:0]const u16,
    start_name: ?[*:0]const u16,
    _: ?[*:0]const u16,
) callconv(win_cc) SC_HANDLE {
    var nb: [96]u8 = @splat(0);
    var db: [128]u8 = @splat(0);
    var bb: [160]u8 = @splat(0);
    var sb: [64]u8 = @splat(0);
    return sec.createServiceAscii(h_scm, wideToAscii(name, &nb), wideToAscii(display, &db), access, svc_type, start_type, err_ctrl, wideToAscii(bin_path, &bb), wideToAscii(start_name, &sb));
}

pub export fn OpenServiceA(h_scm: SC_HANDLE, name: ?[*:0]const u8, access: DWORD) callconv(win_cc) SC_HANDLE {
    return sec.openServiceAscii(h_scm, sliceA(name), access);
}

pub export fn OpenServiceW(h_scm: SC_HANDLE, name: ?[*:0]const u16, access: DWORD) callconv(win_cc) SC_HANDLE {
    var nb: [96]u8 = @splat(0);
    return sec.openServiceAscii(h_scm, wideToAscii(name, &nb), access);
}

pub export fn StartServiceA(h_svc: SC_HANDLE, _: DWORD, _: ?*const ?[*:0]const u8) callconv(win_cc) BOOL {
    return if (sec.startService(h_svc)) 1 else 0;
}

pub export fn StartServiceW(h_svc: SC_HANDLE, _: DWORD, _: ?*const ?[*:0]const u16) callconv(win_cc) BOOL {
    return if (sec.startService(h_svc)) 1 else 0;
}

pub export fn ControlService(h_svc: SC_HANDLE, control: DWORD, out_status: ?*sec.SERVICE_STATUS) callconv(win_cc) BOOL {
    return if (sec.controlService(h_svc, control, out_status)) 1 else 0;
}

pub const SERVICE_CONTROL_STATUS_REASON_PARAMSA = extern struct {
    reason: DWORD,
    comment: ?[*:0]u8,
    service_status: sec.SERVICE_STATUS_PROCESS,
};

pub const SERVICE_CONTROL_STATUS_REASON_PARAMSW = extern struct {
    reason: DWORD,
    comment: ?[*:0]u16,
    service_status: sec.SERVICE_STATUS_PROCESS,
};

pub export fn ControlServiceExA(h_svc: SC_HANDLE, control: DWORD, _: DWORD, params: ?*SERVICE_CONTROL_STATUS_REASON_PARAMSA) callconv(win_cc) BOOL {
    var st: sec.SERVICE_STATUS = undefined;
    if (!sec.controlService(h_svc, control, &st)) return 0;
    if (params) |p| {
        var bn: DWORD = 0;
        _ = sec.queryServiceStatusEx(h_svc, 0, @ptrCast(&p.service_status), @sizeOf(sec.SERVICE_STATUS_PROCESS), &bn);
    }
    return 1;
}

pub export fn ControlServiceExW(h_svc: SC_HANDLE, control: DWORD, _: DWORD, params: ?*SERVICE_CONTROL_STATUS_REASON_PARAMSW) callconv(win_cc) BOOL {
    var st: sec.SERVICE_STATUS = undefined;
    if (!sec.controlService(h_svc, control, &st)) return 0;
    if (params) |p| {
        var bn: DWORD = 0;
        _ = sec.queryServiceStatusEx(h_svc, 0, @ptrCast(&p.service_status), @sizeOf(sec.SERVICE_STATUS_PROCESS), &bn);
    }
    return 1;
}

pub export fn QueryServiceStatus(h_svc: SC_HANDLE, out_status: ?*sec.SERVICE_STATUS) callconv(win_cc) BOOL {
    return if (sec.queryServiceStatus(h_svc, out_status)) 1 else 0;
}

pub export fn QueryServiceStatusEx(
    h_svc: SC_HANDLE,
    info_level: DWORD,
    out_buf: ?[*]u8,
    buf_size: DWORD,
    bytes_needed: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.queryServiceStatusEx(h_svc, info_level, out_buf, buf_size, bytes_needed)) 1 else 0;
}

pub export fn QueryServiceConfigA(h_svc: SC_HANDLE, out_buf: ?[*]u8, buf_size: DWORD, bytes_needed: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.queryServiceConfigA(h_svc, out_buf, buf_size, bytes_needed)) 1 else 0;
}

pub export fn QueryServiceConfigW(h_svc: SC_HANDLE, out_buf: ?[*]u8, buf_size: DWORD, bytes_needed: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.queryServiceConfigW(h_svc, out_buf, buf_size, bytes_needed)) 1 else 0;
}

pub export fn QueryServiceConfig2A(h_svc: SC_HANDLE, info_level: DWORD, out_buf: ?[*]u8, buf_size: DWORD, bytes_needed: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.queryServiceConfig2(h_svc, info_level, out_buf, buf_size, bytes_needed, false)) 1 else 0;
}

pub export fn QueryServiceConfig2W(h_svc: SC_HANDLE, info_level: DWORD, out_buf: ?[*]u8, buf_size: DWORD, bytes_needed: ?*DWORD) callconv(win_cc) BOOL {
    return if (sec.queryServiceConfig2(h_svc, info_level, out_buf, buf_size, bytes_needed, true)) 1 else 0;
}

pub export fn ChangeServiceConfigA(
    h_svc: SC_HANDLE,
    svc_type: DWORD,
    start_type: DWORD,
    err_ctrl: DWORD,
    bin_path: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?*DWORD,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
    display: ?[*:0]const u8,
) callconv(win_cc) BOOL {
    const bp: ?[]const u8 = if (bin_path != null) sliceA(bin_path) else null;
    const dn: ?[]const u8 = if (display != null) sliceA(display) else null;
    return if (sec.changeServiceConfigAscii(h_svc, svc_type, start_type, err_ctrl, bp, dn)) 1 else 0;
}

pub export fn ChangeServiceConfigW(
    h_svc: SC_HANDLE,
    svc_type: DWORD,
    start_type: DWORD,
    err_ctrl: DWORD,
    bin_path: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?*DWORD,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    display: ?[*:0]const u16,
) callconv(win_cc) BOOL {
    var bb: [160]u8 = @splat(0);
    var db: [128]u8 = @splat(0);
    const bp: ?[]const u8 = if (bin_path != null) wideToAscii(bin_path, &bb) else null;
    const dn: ?[]const u8 = if (display != null) wideToAscii(display, &db) else null;
    return if (sec.changeServiceConfigAscii(h_svc, svc_type, start_type, err_ctrl, bp, dn)) 1 else 0;
}

pub export fn ChangeServiceConfig2A(h_svc: SC_HANDLE, info_level: DWORD, info: ?*const anyopaque) callconv(win_cc) BOOL {
    if (info_level == 1) {
        const ptr_slot: *const ?[*:0]const u8 = @ptrCast(@alignCast(info orelse return 0));
        return if (sec.changeServiceConfig2Ascii(h_svc, info_level, if (ptr_slot.* != null) sliceA(ptr_slot.*) else "")) 1 else 0;
    }
    return if (sec.changeServiceConfig2Ascii(h_svc, info_level, null)) 1 else 0;
}

pub export fn ChangeServiceConfig2W(h_svc: SC_HANDLE, info_level: DWORD, info: ?*const anyopaque) callconv(win_cc) BOOL {
    if (info_level == 1) {
        const ptr_slot: *const ?[*:0]const u16 = @ptrCast(@alignCast(info orelse return 0));
        var db: [160]u8 = @splat(0);
        return if (sec.changeServiceConfig2Ascii(h_svc, info_level, if (ptr_slot.* != null) wideToAscii(ptr_slot.*, &db) else "")) 1 else 0;
    }
    return if (sec.changeServiceConfig2Ascii(h_svc, info_level, null)) 1 else 0;
}

pub export fn EnumServicesStatusExA(
    h_scm: SC_HANDLE,
    _: DWORD,
    svc_type: DWORD,
    svc_state: DWORD,
    out_buf: ?[*]u8,
    buf_size: DWORD,
    bytes_needed: ?*DWORD,
    services_returned: ?*DWORD,
    _: ?*DWORD,
    _: ?[*:0]const u8,
) callconv(win_cc) BOOL {
    return if (sec.enumServicesStatusEx(h_scm, svc_type, svc_state, out_buf, buf_size, bytes_needed, services_returned, false)) 1 else 0;
}

pub export fn EnumServicesStatusExW(
    h_scm: SC_HANDLE,
    _: DWORD,
    svc_type: DWORD,
    svc_state: DWORD,
    out_buf: ?[*]u8,
    buf_size: DWORD,
    bytes_needed: ?*DWORD,
    services_returned: ?*DWORD,
    _: ?*DWORD,
    _: ?[*:0]const u16,
) callconv(win_cc) BOOL {
    return if (sec.enumServicesStatusEx(h_scm, svc_type, svc_state, out_buf, buf_size, bytes_needed, services_returned, true)) 1 else 0;
}

pub export fn DeleteService(h_svc: SC_HANDLE) callconv(win_cc) BOOL {
    return if (sec.deleteService(h_svc)) 1 else 0;
}

pub export fn CloseServiceHandle(h: SC_HANDLE) callconv(win_cc) BOOL {
    return if (sec.closeServiceHandle(h)) 1 else 0;
}

pub export fn StartServiceCtrlDispatcherA(table: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (table != null) 1 else 0;
}

pub export fn StartServiceCtrlDispatcherW(table: ?*const anyopaque) callconv(win_cc) BOOL {
    return if (table != null) 1 else 0;
}

pub export fn RegisterServiceCtrlHandlerA(name: ?[*:0]const u8, _: ?*const anyopaque) callconv(win_cc) SERVICE_STATUS_HANDLE {
    return sec.registerServiceCtrlHandlerAscii(sliceA(name));
}

pub export fn RegisterServiceCtrlHandlerW(name: ?[*:0]const u16, _: ?*const anyopaque) callconv(win_cc) SERVICE_STATUS_HANDLE {
    var nb: [96]u8 = @splat(0);
    return sec.registerServiceCtrlHandlerAscii(wideToAscii(name, &nb));
}

pub export fn RegisterServiceCtrlHandlerExA(name: ?[*:0]const u8, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) SERVICE_STATUS_HANDLE {
    return sec.registerServiceCtrlHandlerAscii(sliceA(name));
}

pub export fn RegisterServiceCtrlHandlerExW(name: ?[*:0]const u16, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) SERVICE_STATUS_HANDLE {
    var nb: [96]u8 = @splat(0);
    return sec.registerServiceCtrlHandlerAscii(wideToAscii(name, &nb));
}

pub export fn SetServiceStatus(h_status: SERVICE_STATUS_HANDLE, status: ?*const sec.SERVICE_STATUS) callconv(win_cc) BOOL {
    return if (sec.setServiceStatus(h_status, status)) 1 else 0;
}

pub export fn NotifyServiceStatusChangeA(h_svc: SC_HANDLE, _: DWORD, notify_buf: ?*anyopaque) callconv(win_cc) DWORD {
    var st: sec.SERVICE_STATUS = undefined;
    if (notify_buf == null or !sec.queryServiceStatus(h_svc, &st)) return @intCast(sec.ERROR_INVALID_HANDLE);
    return @intCast(sec.ERROR_SUCCESS);
}

pub export fn NotifyServiceStatusChangeW(h_svc: SC_HANDLE, _: DWORD, notify_buf: ?*anyopaque) callconv(win_cc) DWORD {
    var st: sec.SERVICE_STATUS = undefined;
    if (notify_buf == null or !sec.queryServiceStatus(h_svc, &st)) return @intCast(sec.ERROR_INVALID_HANDLE);
    return @intCast(sec.ERROR_SUCCESS);
}

pub export fn QueryServiceObjectSecurity(
    h_svc: SC_HANDLE,
    _: DWORD,
    out_sd: ?[*]u8,
    buf_size: DWORD,
    bytes_needed: ?*DWORD,
) callconv(win_cc) BOOL {
    var st: sec.SERVICE_STATUS = undefined;
    if (!sec.queryServiceStatus(h_svc, &st)) return 0;
    var abs_sd: sec.SECURITY_DESCRIPTOR = undefined;
    _ = sec.initializeSecurityDescriptor(&abs_sd, sec.SECURITY_DESCRIPTOR_REVISION);
    var len = buf_size;
    const ok = sec.makeSelfRelativeSD(&abs_sd, out_sd, &len);
    if (bytes_needed) |bn| bn.* = len;
    return if (ok) 1 else 0;
}

pub export fn SetServiceObjectSecurity(h_svc: SC_HANDLE, _: DWORD, sd: ?*const anyopaque) callconv(win_cc) BOOL {
    var st: sec.SERVICE_STATUS = undefined;
    if (!sec.queryServiceStatus(h_svc, &st)) return 0;
    return if (sec.isValidSecurityDescriptor(sd)) 1 else 0;
}

// ============================================================================
// SDDL, Local Account Lookup, LSA, Credentials & ETW Tracing APIs
// ============================================================================

pub export fn ConvertSidToStringSidW(psid: ?*const anyopaque, out_str: ?*?[*:0]u16) callconv(win_cc) BOOL {
    return if (sec.convertSidToStringSidW(psid, out_str)) 1 else 0;
}

pub export fn ConvertStringSidToSidW(str: ?[*:0]const u16, out_sid: ?*?*anyopaque) callconv(win_cc) BOOL {
    return if (sec.convertStringSidToSidW(str, out_sid)) 1 else 0;
}

pub export fn ConvertSecurityDescriptorToStringSecurityDescriptorW(
    sd: ?*const anyopaque,
    sddl_rev: DWORD,
    sec_info: DWORD,
    out_str: ?*?[*:0]u16,
    out_len: ?*ULONG,
) callconv(win_cc) BOOL {
    return if (sec.convertSDToStringSDW(sd, sddl_rev, sec_info, out_str, out_len)) 1 else 0;
}

pub export fn ConvertStringSecurityDescriptorToSecurityDescriptorW(
    sddl_str: ?[*:0]const u16,
    sddl_rev: DWORD,
    out_sd: ?*?*anyopaque,
    out_size: ?*ULONG,
) callconv(win_cc) BOOL {
    return if (sec.convertStringSDToSDW(sddl_str, sddl_rev, out_sd, out_size)) 1 else 0;
}

pub export fn LookupAccountNameLocalA(
    acct: ?[*:0]const u8,
    sid: ?[*]u8,
    cb_sid: ?*DWORD,
    dom: ?[*]u8,
    cch_dom: ?*DWORD,
    use: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.lookupAccountNameA(null, acct, sid, cb_sid, dom, cch_dom, use)) 1 else 0;
}

pub export fn LookupAccountNameLocalW(
    acct: ?[*:0]const u16,
    sid: ?[*]u8,
    cb_sid: ?*DWORD,
    dom: ?[*]u16,
    cch_dom: ?*DWORD,
    use: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.lookupAccountNameW(null, acct, sid, cb_sid, dom, cch_dom, use)) 1 else 0;
}

pub export fn LookupAccountSidLocalA(
    sid: ?*const anyopaque,
    name: ?[*]u8,
    cch_name: ?*DWORD,
    dom: ?[*]u8,
    cch_dom: ?*DWORD,
    use: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.lookupAccountSidA(null, sid, name, cch_name, dom, cch_dom, use)) 1 else 0;
}

pub export fn LookupAccountSidLocalW(
    sid: ?*const anyopaque,
    name: ?[*]u16,
    cch_name: ?*DWORD,
    dom: ?[*]u16,
    cch_dom: ?*DWORD,
    use: ?*DWORD,
) callconv(win_cc) BOOL {
    return if (sec.lookupAccountSidW(null, sid, name, cch_name, dom, cch_dom, use)) 1 else 0;
}

pub export fn LsaOpenPolicy(_: ?*const sec.LSA_UNICODE_STRING, _: ?*const anyopaque, _: DWORD, out_handle: ?*LSA_HANDLE) callconv(win_cc) NTSTATUS {
    return sec.lsaOpenPolicy(out_handle);
}

pub export fn LsaClose(h: LSA_HANDLE) callconv(win_cc) NTSTATUS {
    return sec.lsaClose(h);
}

pub export fn LsaFreeMemory(_: ?*anyopaque) callconv(win_cc) NTSTATUS {
    return sec.STATUS_SUCCESS;
}

pub export fn LsaLookupNames2(
    h: LSA_HANDLE,
    _: ULONG,
    count: ULONG,
    names: ?[*]const sec.LSA_UNICODE_STRING,
    out_domains: ?*?*sec.LSA_REFERENCED_DOMAIN_LIST,
    out_sids: ?*?*sec.LSA_TRANSLATED_SID2,
) callconv(win_cc) NTSTATUS {
    return sec.lsaLookupNames2(h, count, names, out_domains, out_sids);
}

pub export fn LsaLookupSids(
    h: LSA_HANDLE,
    count: ULONG,
    sids: ?[*]const ?*const anyopaque,
    out_domains: ?*?*sec.LSA_REFERENCED_DOMAIN_LIST,
    out_names: ?*?*sec.LSA_TRANSLATED_NAME,
) callconv(win_cc) NTSTATUS {
    return sec.lsaLookupSids(h, count, sids, out_domains, out_names);
}

pub export fn LsaLookupSids2(
    h: LSA_HANDLE,
    _: ULONG,
    count: ULONG,
    sids: ?[*]const ?*const anyopaque,
    out_domains: ?*?*sec.LSA_REFERENCED_DOMAIN_LIST,
    out_names: ?*?*sec.LSA_TRANSLATED_NAME,
) callconv(win_cc) NTSTATUS {
    return sec.lsaLookupSids(h, count, sids, out_domains, out_names);
}

pub export fn CredWriteA(cred: ?*const sec.CREDENTIALA, _: DWORD) callconv(win_cc) BOOL {
    const c = cred orelse return 0;
    const blob: []const u8 = if (c.credential_blob) |p| p[0..c.credential_blob_size] else &.{};
    return if (sec.credWriteAscii(c.flags, c.cred_type, sliceA(c.target_name), sliceA(c.user_name), sliceA(c.comment), blob, c.persist)) 1 else 0;
}

pub export fn CredWriteW(cred: ?*const sec.CREDENTIALW, _: DWORD) callconv(win_cc) BOOL {
    const c = cred orelse return 0;
    var tb: [128]u8 = @splat(0);
    var ub: [96]u8 = @splat(0);
    var cb: [96]u8 = @splat(0);
    const blob: []const u8 = if (c.credential_blob) |p| p[0..c.credential_blob_size] else &.{};
    return if (sec.credWriteAscii(c.flags, c.cred_type, wideToAscii(c.target_name, &tb), wideToAscii(c.user_name, &ub), wideToAscii(c.comment, &cb), blob, c.persist)) 1 else 0;
}

pub export fn CredReadA(target: ?[*:0]const u8, cred_type: DWORD, _: DWORD, out_cred: ?*?*anyopaque) callconv(win_cc) BOOL {
    return if (sec.credReadAscii(sliceA(target), cred_type, false, out_cred)) 1 else 0;
}

pub export fn CredReadW(target: ?[*:0]const u16, cred_type: DWORD, _: DWORD, out_cred: ?*?*anyopaque) callconv(win_cc) BOOL {
    var tb: [128]u8 = @splat(0);
    return if (sec.credReadAscii(wideToAscii(target, &tb), cred_type, true, out_cred)) 1 else 0;
}

pub export fn CredDeleteA(target: ?[*:0]const u8, cred_type: DWORD, _: DWORD) callconv(win_cc) BOOL {
    return if (sec.credDeleteAscii(sliceA(target), cred_type)) 1 else 0;
}

pub export fn CredDeleteW(target: ?[*:0]const u16, cred_type: DWORD, _: DWORD) callconv(win_cc) BOOL {
    var tb: [128]u8 = @splat(0);
    return if (sec.credDeleteAscii(wideToAscii(target, &tb), cred_type)) 1 else 0;
}

pub export fn CredEnumerateA(filter: ?[*:0]const u8, _: DWORD, out_count: ?*DWORD, out_creds: ?*?*?*anyopaque) callconv(win_cc) BOOL {
    return if (sec.credEnumerateAscii(sliceA(filter), false, out_count, out_creds)) 1 else 0;
}

pub export fn CredEnumerateW(filter: ?[*:0]const u16, _: DWORD, out_count: ?*DWORD, out_creds: ?*?*?*anyopaque) callconv(win_cc) BOOL {
    var fb: [128]u8 = @splat(0);
    return if (sec.credEnumerateAscii(wideToAscii(filter, &fb), true, out_count, out_creds)) 1 else 0;
}

pub export fn CredFree(buf: ?*anyopaque) callconv(win_cc) void {
    sec.credFree(buf);
}

pub export fn StartTraceA(out_handle: ?*TRACEHANDLE, name: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) ULONG {
    return sec.startTraceAscii(out_handle, sliceA(name));
}

pub export fn StartTraceW(out_handle: ?*TRACEHANDLE, name: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) ULONG {
    var nb: [96]u8 = @splat(0);
    return sec.startTraceAscii(out_handle, wideToAscii(name, &nb));
}

pub export fn StopTraceA(handle: TRACEHANDLE, name: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) ULONG {
    return sec.stopTrace(handle, if (name != null) sliceA(name) else null);
}

pub export fn StopTraceW(handle: TRACEHANDLE, name: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) ULONG {
    var nb: [96]u8 = @splat(0);
    return sec.stopTrace(handle, if (name != null) wideToAscii(name, &nb) else null);
}

pub export fn ControlTraceA(handle: TRACEHANDLE, name: ?[*:0]const u8, _: ?*anyopaque, ctrl_code: ULONG) callconv(win_cc) ULONG {
    if (ctrl_code == 1) return sec.stopTrace(handle, if (name != null) sliceA(name) else null);
    return @intCast(sec.ERROR_SUCCESS);
}

pub export fn ControlTraceW(handle: TRACEHANDLE, name: ?[*:0]const u16, _: ?*anyopaque, ctrl_code: ULONG) callconv(win_cc) ULONG {
    var nb: [96]u8 = @splat(0);
    if (ctrl_code == 1) return sec.stopTrace(handle, if (name != null) wideToAscii(name, &nb) else null);
    return @intCast(sec.ERROR_SUCCESS);
}

pub export fn EnableTraceEx2(
    _: TRACEHANDLE,
    _: ?*const sec.Guid,
    _: ULONG,
    _: u8,
    _: u64,
    _: u64,
    _: ULONG,
    _: ?*const anyopaque,
) callconv(win_cc) ULONG {
    return @intCast(sec.ERROR_SUCCESS);
}

pub export fn OpenTraceA(logfile: ?*anyopaque) callconv(win_cc) TRACEHANDLE {
    return if (logfile != null) 0x5F10_0001 else 0xFFFF_FFFF_FFFF_FFFF;
}

pub export fn OpenTraceW(logfile: ?*anyopaque) callconv(win_cc) TRACEHANDLE {
    return if (logfile != null) 0x5F10_0001 else 0xFFFF_FFFF_FFFF_FFFF;
}

pub export fn CloseTrace(handle: TRACEHANDLE) callconv(win_cc) ULONG {
    return if (handle != 0 and handle != 0xFFFF_FFFF_FFFF_FFFF) @intCast(sec.ERROR_SUCCESS) else @intCast(sec.ERROR_INVALID_HANDLE);
}

pub export fn ProcessTrace(handles: ?[*]const TRACEHANDLE, count: ULONG, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) ULONG {
    return if (handles != null and count > 0) @intCast(sec.ERROR_SUCCESS) else @intCast(sec.ERROR_INVALID_PARAMETER);
}

pub export fn QueryAllTracesA(_: ?*anyopaque, _: ULONG, out_count: ?*ULONG) callconv(win_cc) ULONG {
    if (out_count) |c| c.* = 0;
    return @intCast(sec.ERROR_SUCCESS);
}

pub export fn QueryAllTracesW(_: ?*anyopaque, _: ULONG, out_count: ?*ULONG) callconv(win_cc) ULONG {
    if (out_count) |c| c.* = 0;
    return @intCast(sec.ERROR_SUCCESS);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "Vodka PE sechost SCM handle lifecycle" {
    const h = OpenSCManagerA(null, null, 0);
    try std.testing.expect(h != 0);
    try std.testing.expectEqual(@as(i32, 1), CloseServiceHandle(h));
}

test "Vodka PE sechost SCM enumeration, SDDL, CredEnumerate & Tracing" {
    const scm = OpenSCManagerA(null, null, 0xF003F);
    try std.testing.expect(scm != 0);
    defer _ = CloseServiceHandle(scm);

    var buf: [4096]u8 align(8) = @splat(0);
    var needed: DWORD = 0;
    var count: DWORD = 0;
    try std.testing.expectEqual(@as(BOOL, 1), EnumServicesStatusExA(scm, 0, sec.SERVICE_WIN32, sec.SERVICE_STATE_ALL, &buf, buf.len, &needed, &count, null, null));
    try std.testing.expect(count >= 10);

    // SDDL round-trip
    const sddl_in = [_:0]u16{ 'O', ':', 'B', 'A', 'G', ':', 'B', 'U', 'D', ':', 0 };
    var sd_ptr: ?*anyopaque = null;
    var sd_sz: ULONG = 0;
    try std.testing.expectEqual(@as(BOOL, 1), ConvertStringSecurityDescriptorToSecurityDescriptorW(&sddl_in, 1, &sd_ptr, &sd_sz));
    try std.testing.expect(sd_ptr != null and sd_sz >= 20);
    var sddl_out: ?[*:0]u16 = null;
    var sddl_len: ULONG = 0;
    try std.testing.expectEqual(@as(BOOL, 1), ConvertSecurityDescriptorToStringSecurityDescriptorW(sd_ptr, 1, 0x7, &sddl_out, &sddl_len));
    try std.testing.expect(sddl_len > 0);

    // Credential enumerate
    var target_a = "VodkaSecHostCred".*;
    var user_a = "vodka".*;
    var secret = "token-42".*;
    var cred_in = sec.CREDENTIALA{
        .flags = 0,
        .cred_type = 1,
        .target_name = @ptrCast(&target_a),
        .comment = null,
        .last_written = .{ .low_date_time = 0, .high_date_time = 0 },
        .credential_blob_size = secret.len,
        .credential_blob = &secret,
        .persist = 2,
        .attribute_count = 0,
        .attributes = null,
        .target_alias = null,
        .user_name = @ptrCast(&user_a),
    };
    try std.testing.expectEqual(@as(BOOL, 1), CredWriteA(&cred_in, 0));
    var enum_cnt: DWORD = 0;
    var enum_arr: ?*?*anyopaque = null;
    try std.testing.expectEqual(@as(BOOL, 1), CredEnumerateA("VodkaSecHost*", 0, &enum_cnt, &enum_arr));
    try std.testing.expectEqual(@as(DWORD, 1), enum_cnt);
    CredFree(@ptrCast(enum_arr));
    try std.testing.expectEqual(@as(BOOL, 1), CredDeleteA("VodkaSecHostCred", 1, 0));

    // Trace session start/stop
    var th: TRACEHANDLE = 0;
    try std.testing.expectEqual(@as(ULONG, 0), StartTraceA(&th, "VodkaSession", null));
    try std.testing.expect(th != 0);
    try std.testing.expectEqual(@as(ULONG, 0), StopTraceA(th, "VodkaSession", null));
}
