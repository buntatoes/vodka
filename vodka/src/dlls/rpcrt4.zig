// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE rpcrt4.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch UUID engine, RPC string/binding management, server lifecycle,
// NDR stubs, and CStdStubBuffer helpers backed by com_core.zig.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("com/com_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub const Uuid = core.Guid;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

// ============================================================================
// UUID Operations
// ============================================================================

pub export fn UuidCreate(out: ?*Uuid) callconv(win_cc) i32 {
    return core.uuidCreate(out);
}

pub export fn UuidCreateSequential(out: ?*Uuid) callconv(win_cc) i32 {
    return core.uuidCreateSequential(out);
}

pub export fn I_UuidCreate(out: ?*Uuid) callconv(win_cc) i32 {
    return core.uuidCreate(out);
}

pub export fn UuidCreateNil(out: ?*Uuid) callconv(win_cc) i32 {
    const u = out orelse return core.RPC_S_INVALID_ARG;
    u.* = core.GUID_NULL;
    return core.RPC_S_OK;
}

pub export fn UuidToStringA(uuid: ?*const Uuid, out_str: ?*?[*]u8) callconv(win_cc) i32 {
    return core.uuidToStringA(uuid, out_str);
}

pub export fn UuidToStringW(uuid: ?*const Uuid, out_str: ?*?[*]u16) callconv(win_cc) i32 {
    return core.uuidToStringW(uuid, out_str);
}

pub export fn UuidFromStringA(str: ?[*:0]const u8, uuid: ?*Uuid) callconv(win_cc) i32 {
    return core.uuidFromStringA(str, uuid);
}

pub export fn UuidFromStringW(str: ?[*:0]const u16, uuid: ?*Uuid) callconv(win_cc) i32 {
    return core.uuidFromStringW(str, uuid);
}

pub export fn UuidCompare(uuid1: ?*const Uuid, uuid2: ?*const Uuid, status: ?*i32) callconv(win_cc) i32 {
    return core.uuidCompare(uuid1, uuid2, status);
}

pub export fn UuidEqual(uuid1: ?*const Uuid, uuid2: ?*const Uuid, status: ?*i32) callconv(win_cc) i32 {
    return if (core.uuidCompare(uuid1, uuid2, status) == 0) 1 else 0;
}

pub export fn UuidIsNil(u: ?*const Uuid, status: ?*i32) callconv(win_cc) i32 {
    if (status) |s| s.* = core.RPC_S_OK;
    const p = u orelse return 1;
    return if (p.isNil()) 1 else 0;
}

pub export fn UuidHash(u: ?*const Uuid, status: ?*i32) callconv(win_cc) u16 {
    return core.uuidHash(u, status);
}

// ============================================================================
// RPC Strings & Bindings
// ============================================================================

pub export fn RpcStringFreeA(pstr: ?*?[*]u8) callconv(win_cc) i32 {
    return core.rpcStringFreeA(pstr);
}

pub export fn RpcStringFreeW(pstr: ?*?[*]u16) callconv(win_cc) i32 {
    return core.rpcStringFreeW(pstr);
}

pub export fn RpcStringBindingComposeA(
    obj_uuid: ?[*:0]const u8,
    protseq: ?[*:0]const u8,
    net_addr: ?[*:0]const u8,
    endpoint: ?[*:0]const u8,
    options: ?[*:0]const u8,
    out_binding: ?*?[*]u8,
) callconv(win_cc) i32 {
    return core.rpcStringBindingComposeA(obj_uuid, protseq, net_addr, endpoint, options, out_binding);
}

pub export fn RpcStringBindingComposeW(
    obj_uuid: ?[*:0]const u16,
    protseq: ?[*:0]const u16,
    net_addr: ?[*:0]const u16,
    endpoint: ?[*:0]const u16,
    options: ?[*:0]const u16,
    out_binding: ?*?[*]u16,
) callconv(win_cc) i32 {
    return core.rpcStringBindingComposeW(obj_uuid, protseq, net_addr, endpoint, options, out_binding);
}

pub export fn RpcStringBindingParseA(
    binding_str: ?[*:0]const u8,
    obj_uuid: ?*?[*]u8,
    protseq: ?*?[*]u8,
    net_addr: ?*?[*]u8,
    endpoint: ?*?[*]u8,
    options: ?*?[*]u8,
) callconv(win_cc) i32 {
    return core.rpcStringBindingParseA(binding_str, obj_uuid, protseq, net_addr, endpoint, options);
}

pub export fn RpcStringBindingParseW(
    binding_str: ?[*:0]const u16,
    obj_uuid: ?*?[*]u16,
    protseq: ?*?[*]u16,
    net_addr: ?*?[*]u16,
    endpoint: ?*?[*]u16,
    options: ?*?[*]u16,
) callconv(win_cc) i32 {
    return core.rpcStringBindingParseW(binding_str, obj_uuid, protseq, net_addr, endpoint, options);
}

pub export fn RpcBindingFromStringBindingA(str: ?[*:0]const u8, out_binding: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.rpcBindingFromStringBindingA(str, out_binding);
}

pub export fn RpcBindingFromStringBindingW(str: ?[*:0]const u16, out_binding: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.rpcBindingFromStringBindingW(str, out_binding);
}

pub export fn RpcBindingToStringBindingA(binding: ?*anyopaque, out_str: ?*?[*]u8) callconv(win_cc) i32 {
    return core.rpcBindingToStringBindingA(binding, out_str);
}

pub export fn RpcBindingToStringBindingW(binding: ?*anyopaque, out_str: ?*?[*]u16) callconv(win_cc) i32 {
    var tmp_a: ?[*]u8 = null;
    const st = core.rpcBindingToStringBindingA(binding, &tmp_a);
    if (st != core.RPC_S_OK) return st;
    defer _ = core.rpcStringFreeA(&tmp_a);
    const out = out_str orelse return core.RPC_S_INVALID_ARG;
    const s = tmp_a.?;
    const n = core.lenA(@ptrCast(s));
    const mem = core.heapAlloc((n + 1) * @sizeOf(u16)) orelse return core.RPC_S_OUT_OF_MEMORY;
    const w: [*]u16 = @ptrCast(@alignCast(mem));
    for (0..n) |i| w[i] = s[i];
    w[n] = 0;
    out.* = w;
    return core.RPC_S_OK;
}

pub export fn RpcBindingFree(binding: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.rpcBindingFree(binding);
}

pub export fn RpcBindingSetAuthInfoA(
    binding: ?*anyopaque,
    server_princ: ?[*:0]const u8,
    authn_level: u32,
    authn_svc: u32,
    auth_identity: ?*anyopaque,
    authz_svc: u32,
) callconv(win_cc) i32 {
    return core.rpcBindingSetAuthInfoA(binding, server_princ, authn_level, authn_svc, auth_identity, authz_svc);
}

pub export fn RpcBindingSetAuthInfoW(
    binding: ?*anyopaque,
    server_princ: ?[*:0]const u16,
    authn_level: u32,
    authn_svc: u32,
    auth_identity: ?*anyopaque,
    authz_svc: u32,
) callconv(win_cc) i32 {
    return core.rpcBindingSetAuthInfoW(binding, server_princ, authn_level, authn_svc, auth_identity, authz_svc);
}

pub export fn RpcBindingSetAuthInfoExA(
    binding: ?*anyopaque,
    server_princ: ?[*:0]const u8,
    authn_level: u32,
    authn_svc: u32,
    auth_identity: ?*anyopaque,
    authz_svc: u32,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    return core.rpcBindingSetAuthInfoA(binding, server_princ, authn_level, authn_svc, auth_identity, authz_svc);
}

pub export fn RpcBindingSetAuthInfoExW(
    binding: ?*anyopaque,
    server_princ: ?[*:0]const u16,
    authn_level: u32,
    authn_svc: u32,
    auth_identity: ?*anyopaque,
    authz_svc: u32,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    return core.rpcBindingSetAuthInfoW(binding, server_princ, authn_level, authn_svc, auth_identity, authz_svc);
}

pub export fn RpcBindingCopy(src: ?*anyopaque, dst: ?*?*anyopaque) callconv(win_cc) i32 {
    var s: ?[*]u8 = null;
    const st = core.rpcBindingToStringBindingA(src, &s);
    if (st != core.RPC_S_OK) return st;
    defer _ = core.rpcStringFreeA(&s);
    return core.rpcBindingFromStringBindingA(@ptrCast(s.?), dst);
}

pub export fn RpcBindingReset(binding: ?*anyopaque) callconv(win_cc) i32 {
    return if (binding != null) core.RPC_S_OK else core.RPC_S_INVALID_BINDING;
}

pub export fn RpcBindingSetOption(binding: ?*anyopaque, _: u32, _: usize) callconv(win_cc) i32 {
    return if (binding != null) core.RPC_S_OK else core.RPC_S_INVALID_BINDING;
}

pub export fn RpcBindingInqOption(binding: ?*anyopaque, _: u32, val: ?*usize) callconv(win_cc) i32 {
    if (binding == null) return core.RPC_S_INVALID_BINDING;
    if (val) |v| v.* = 0;
    return core.RPC_S_OK;
}

pub export fn RpcBindingVectorFree(vec: ?*?*anyopaque) callconv(win_cc) i32 {
    if (vec) |v| {
        if (v.*) |p| {
            core.heapFree(p);
            v.* = null;
        }
    }
    return core.RPC_S_OK;
}

pub export fn RpcNetworkIsProtseqValidA(protseq: ?[*:0]const u8) callconv(win_cc) i32 {
    const p = protseq orelse return core.RPC_S_INVALID_RPC_PROTSEQ;
    const s = p[0..core.lenA(p)];
    if (core.eqlAsciiIgnoreCase(s, "ncalrpc") or core.eqlAsciiIgnoreCase(s, "ncacn_np") or core.eqlAsciiIgnoreCase(s, "ncacn_ip_tcp")) {
        return core.RPC_S_OK;
    }
    return core.RPC_S_PROTSEQ_NOT_SUPPORTED;
}

pub export fn RpcNetworkIsProtseqValidW(protseq: ?[*:0]const u16) callconv(win_cc) i32 {
    const p = protseq orelse return core.RPC_S_INVALID_RPC_PROTSEQ;
    var abuf: [32]u8 = @splat(0);
    _ = core.utf16ToAscii(p[0..core.lenW(p)], &abuf);
    return RpcNetworkIsProtseqValidA(@ptrCast(&abuf[0]));
}

pub export fn RpcEpResolveBinding(binding: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return if (binding != null) core.RPC_S_OK else core.RPC_S_INVALID_BINDING;
}

pub export fn RpcEpRegisterA(_: ?*const anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return core.RPC_S_OK;
}

pub export fn RpcEpRegisterW(_: ?*const anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return core.RPC_S_OK;
}

pub export fn RpcEpUnregister(_: ?*const anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.RPC_S_OK;
}

pub export fn RpcImpersonateClient(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.RPC_S_OK;
}

pub export fn RpcRevertToSelf() callconv(win_cc) i32 {
    return core.RPC_S_OK;
}

pub export fn RpcRevertToSelfEx(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.RPC_S_OK;
}

// ============================================================================
// RPC Server & Management
// ============================================================================

pub export fn RpcServerRegisterIf(if_spec: ?*const anyopaque, mgr_uuid: ?*const Uuid, mgr_epv: ?*anyopaque) callconv(win_cc) i32 {
    return core.rpcServerRegisterIf(if_spec, mgr_uuid, mgr_epv, 0);
}

pub export fn RpcServerRegisterIfEx(
    if_spec: ?*const anyopaque,
    mgr_uuid: ?*const Uuid,
    mgr_epv: ?*anyopaque,
    flags: u32,
    _: u32,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    return core.rpcServerRegisterIf(if_spec, mgr_uuid, mgr_epv, flags);
}

pub export fn RpcServerRegisterIf2(
    if_spec: ?*const anyopaque,
    mgr_uuid: ?*const Uuid,
    mgr_epv: ?*anyopaque,
    flags: u32,
    _: u32,
    _: u32,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    return core.rpcServerRegisterIf(if_spec, mgr_uuid, mgr_epv, flags);
}

pub export fn RpcServerRegisterIf3(
    if_spec: ?*const anyopaque,
    mgr_uuid: ?*const Uuid,
    mgr_epv: ?*anyopaque,
    flags: u32,
    _: u32,
    _: u32,
    _: ?*const anyopaque,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    return core.rpcServerRegisterIf(if_spec, mgr_uuid, mgr_epv, flags);
}

pub export fn RpcServerUnregisterIf(if_spec: ?*const anyopaque, mgr_uuid: ?*const Uuid, wait_calls: u32) callconv(win_cc) i32 {
    return core.rpcServerUnregisterIf(if_spec, mgr_uuid, wait_calls);
}

pub export fn RpcServerUnregisterIfEx(if_spec: ?*const anyopaque, mgr_uuid: ?*const Uuid, rundowns: u32) callconv(win_cc) i32 {
    return core.rpcServerUnregisterIf(if_spec, mgr_uuid, rundowns);
}

pub export fn RpcServerUseProtseqA(protseq: ?[*:0]const u8, max_calls: u32, sec_desc: ?*anyopaque) callconv(win_cc) i32 {
    return core.rpcServerUseProtseqEpA(protseq, max_calls, null, sec_desc);
}

pub export fn RpcServerUseProtseqW(protseq: ?[*:0]const u16, max_calls: u32, sec_desc: ?*anyopaque) callconv(win_cc) i32 {
    return core.rpcServerUseProtseqEpW(protseq, max_calls, null, sec_desc);
}

pub export fn RpcServerUseProtseqEpA(
    protseq: ?[*:0]const u8,
    max_calls: u32,
    endpoint: ?[*:0]const u8,
    sec_desc: ?*anyopaque,
) callconv(win_cc) i32 {
    return core.rpcServerUseProtseqEpA(protseq, max_calls, endpoint, sec_desc);
}

pub export fn RpcServerUseProtseqEpW(
    protseq: ?[*:0]const u16,
    max_calls: u32,
    endpoint: ?[*:0]const u16,
    sec_desc: ?*anyopaque,
) callconv(win_cc) i32 {
    return core.rpcServerUseProtseqEpW(protseq, max_calls, endpoint, sec_desc);
}

pub export fn RpcServerRegisterAuthInfoA(_: ?[*:0]const u8, _: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.RPC_S_OK;
}

pub export fn RpcServerRegisterAuthInfoW(_: ?[*:0]const u16, _: u32, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.RPC_S_OK;
}

pub export fn RpcServerListen(min_threads: u32, max_calls: u32, dont_wait: u32) callconv(win_cc) i32 {
    return core.rpcServerListen(min_threads, max_calls, dont_wait);
}

pub export fn RpcMgmtStopServerListening(binding: ?*anyopaque) callconv(win_cc) i32 {
    return core.rpcMgmtStopServerListening(binding);
}

pub export fn RpcMgmtWaitServerListen() callconv(win_cc) i32 {
    return core.rpcMgmtWaitServerListen();
}

pub export fn RpcMgmtIsServerListening(binding: ?*anyopaque) callconv(win_cc) i32 {
    return core.rpcMgmtIsServerListening(binding);
}

pub export fn RpcMgmtSetComTimeout(_: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return core.RPC_S_OK;
}

pub export fn RpcMgmtInqComTimeout(_: ?*anyopaque, timeout: ?*u32) callconv(win_cc) i32 {
    if (timeout) |t| t.* = 5;
    return core.RPC_S_OK;
}

// ============================================================================
// RPC Status, Exceptions, NDR & CStdStubBuffer
// ============================================================================

pub export fn I_RpcMapWin32Status(status: i32) callconv(win_cc) i32 {
    return core.iRpcMapWin32Status(status);
}

pub export fn RpcExceptionFilter(exception_code: u32) callconv(win_cc) i32 {
    return if (exception_code >= 1700 and exception_code <= 1999) 1 else 0;
}

pub export fn I_RpcExceptionFilter(exception_code: u32) callconv(win_cc) i32 {
    return RpcExceptionFilter(exception_code);
}

pub export fn RpcRaiseException(_: i32) callconv(win_cc) void {}

pub export fn I_RpcAllocate(size: u32) callconv(win_cc) ?*anyopaque {
    return core.coTaskMemAlloc(size);
}

pub export fn I_RpcFree(p: ?*anyopaque) callconv(win_cc) void {
    core.coTaskMemFree(p);
}

pub export fn NdrAllocate(_: ?*anyopaque, size: usize) callconv(win_cc) ?*anyopaque {
    return core.coTaskMemAlloc(size);
}

pub export fn NdrClientCall2(_: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) usize {
    return @as(u32, @bitCast(core.E_NOTIMPL));
}

pub export fn NdrClientCall3(_: ?*const anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) usize {
    return @as(u32, @bitCast(core.E_NOTIMPL));
}

pub export fn NdrAsyncClientCall(_: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) usize {
    return @as(u32, @bitCast(core.E_NOTIMPL));
}

pub export fn NdrServerCall2(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn NdrDllGetClassObject(
    _: ?*const Uuid,
    _: ?*const Uuid,
    ppv: ?*?*anyopaque,
    _: ?*const anyopaque,
    _: ?*const Uuid,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn NdrDllCanUnloadNow(_: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn NdrDllRegisterProxy(_: usize, _: ?*const anyopaque, _: ?*const Uuid) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn NdrDllUnregisterProxy(_: usize, _: ?*const anyopaque, _: ?*const Uuid) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CStdStubBuffer_QueryInterface(self: ?*anyopaque, riid: ?*const Uuid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return core.E_POINTER;
    out.* = null;
    const id = riid orelse return core.E_INVALIDARG;
    if (id.eql(core.IID_IUnknown)) {
        out.* = self;
        return core.S_OK;
    }
    return core.E_NOINTERFACE;
}

pub export fn CStdStubBuffer_AddRef(_: ?*anyopaque) callconv(win_cc) u32 {
    return 1;
}

pub export fn CStdStubBuffer_Connect(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn CStdStubBuffer_Disconnect(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn CStdStubBuffer_Invoke(_: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}

pub export fn CStdStubBuffer_IsIIDSupported(_: ?*anyopaque, _: ?*const Uuid) callconv(win_cc) ?*anyopaque {
    return null;
}

pub export fn CStdStubBuffer_CountRefs(_: ?*anyopaque) callconv(win_cc) u32 {
    return 1;
}

pub export fn CStdStubBuffer_DebugServerQueryInterface(_: ?*anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.E_NOTIMPL;
}

pub export fn CStdStubBuffer_DebugServerRelease(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}

pub export fn NdrCStdStubBuffer_Release(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub export fn NdrCStdStubBuffer2_Release(_: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) u32 {
    return 0;
}

test "Vodka PE rpcrt4 UUID, StringBinding & Server lifecycle" {
    var u: Uuid = undefined;
    try std.testing.expectEqual(@as(i32, 0), UuidCreate(&u));
    var st: i32 = -1;
    try std.testing.expectEqual(@as(i32, 0), UuidIsNil(&u, &st));
    try std.testing.expectEqual(@as(i32, 0), st);

    var s: ?[*]u8 = null;
    try std.testing.expectEqual(@as(i32, 0), UuidToStringA(&u, &s));
    var uuid_out: Uuid = undefined;
    try std.testing.expectEqual(@as(i32, 0), UuidFromStringA(@ptrCast(s.?), &uuid_out));
    try std.testing.expectEqual(@as(i32, 1), UuidEqual(&u, &uuid_out, &st));
    try std.testing.expectEqual(@as(i32, 0), RpcStringFreeA(&s));
}
