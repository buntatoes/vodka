// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE winscard.dll (x86_64, i386, aarch64).
// From-scratch PC/SC Smart Card Resource Manager Client API.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export const g_rgSCardT0Pci = ec.SCARD_IO_REQUEST{ .dwProtocol = 1, .cbPciLength = @sizeOf(ec.SCARD_IO_REQUEST) };
pub export const g_rgSCardT1Pci = ec.SCARD_IO_REQUEST{ .dwProtocol = 2, .cbPciLength = @sizeOf(ec.SCARD_IO_REQUEST) };
pub export const g_rgSCardRawPci = ec.SCARD_IO_REQUEST{ .dwProtocol = 0x10000, .cbPciLength = @sizeOf(ec.SCARD_IO_REQUEST) };

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

pub export fn SCardEstablishContext(scope: u32, _: ?*const anyopaque, _: ?*const anyopaque, ph_ctx: ?*usize) callconv(win_cc) i32 {
    return ec.scardEstablishContext(scope, ph_ctx);
}

pub export fn SCardReleaseContext(h_ctx: usize) callconv(win_cc) i32 {
    return ec.scardReleaseContext(h_ctx);
}

pub export fn SCardIsValidContext(h_ctx: usize) callconv(win_cc) i32 {
    return ec.scardIsValidContext(h_ctx);
}

pub export fn SCardCancel(h_ctx: usize) callconv(win_cc) i32 {
    return ec.scardIsValidContext(h_ctx);
}

pub export fn SCardListReadersA(h_ctx: usize, _: ?[*:0]const u8, out_readers: ?*anyopaque, pcch_readers: ?*u32) callconv(win_cc) i32 {
    return ec.scardListReadersA(h_ctx, out_readers, pcch_readers);
}

pub export fn SCardListReadersW(h_ctx: usize, _: ?[*:0]const u16, out_readers: ?*anyopaque, pcch_readers: ?*u32) callconv(win_cc) i32 {
    return ec.scardListReadersW(h_ctx, out_readers, pcch_readers);
}

pub export fn SCardListReaderGroupsA(h_ctx: usize, out_groups: ?*anyopaque, pcch_groups: ?*u32) callconv(win_cc) i32 {
    return ec.scardListGroupsA(h_ctx, out_groups, pcch_groups);
}

pub export fn SCardListReaderGroupsW(h_ctx: usize, out_groups: ?*anyopaque, pcch_groups: ?*u32) callconv(win_cc) i32 {
    return ec.scardListGroupsW(h_ctx, out_groups, pcch_groups);
}

pub export fn SCardListCardsA(h_ctx: usize, _: ?[*]const u8, _: ?*const ec.Guid, _: u32, out_cards: ?[*]u8, pcch_cards: ?*u32) callconv(win_cc) i32 {
    if (h_ctx != 0 and ec.scardIsValidContext(h_ctx) != ec.SCARD_S_SUCCESS) return ec.SCARD_E_INVALID_HANDLE;
    if (pcch_cards) |c| c.* = 1;
    if (out_cards) |b| b[0] = 0;
    return ec.SCARD_S_SUCCESS;
}

pub export fn SCardAddReaderToGroupA(h_ctx: usize, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.scardIsValidContext(h_ctx);
}

pub export fn SCardAddReaderToGroupW(h_ctx: usize, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return ec.scardIsValidContext(h_ctx);
}

pub export fn SCardFreeMemory(_: usize, mem: ?*anyopaque) callconv(win_cc) i32 {
    _ = ec.heapFree(mem);
    return ec.SCARD_S_SUCCESS;
}

pub export fn SCardConnectA(h_ctx: usize, _: ?[*:0]const u8, _: u32, _: u32, ph_card: ?*usize, active_proto: ?*u32) callconv(win_cc) i32 {
    if (ec.scardIsValidContext(h_ctx) != ec.SCARD_S_SUCCESS) return ec.SCARD_E_INVALID_HANDLE;
    if (ph_card) |c| c.* = 0;
    if (active_proto) |p| p.* = 0;
    return ec.SCARD_E_NO_SMARTCARD;
}

pub export fn SCardConnectW(h_ctx: usize, _: ?[*:0]const u16, _: u32, _: u32, ph_card: ?*usize, active_proto: ?*u32) callconv(win_cc) i32 {
    if (ec.scardIsValidContext(h_ctx) != ec.SCARD_S_SUCCESS) return ec.SCARD_E_INVALID_HANDLE;
    if (ph_card) |c| c.* = 0;
    if (active_proto) |p| p.* = 0;
    return ec.SCARD_E_NO_SMARTCARD;
}

pub export fn SCardReconnect(_: usize, _: u32, _: u32, _: u32, _: ?*u32) callconv(win_cc) i32 {
    return ec.SCARD_E_INVALID_HANDLE;
}

pub export fn SCardDisconnect(_: usize, _: u32) callconv(win_cc) i32 {
    return ec.SCARD_S_SUCCESS;
}

pub export fn SCardBeginTransaction(_: usize) callconv(win_cc) i32 {
    return ec.SCARD_E_INVALID_HANDLE;
}

pub export fn SCardEndTransaction(_: usize, _: u32) callconv(win_cc) i32 {
    return ec.SCARD_S_SUCCESS;
}

pub export fn SCardStatusA(_: usize, _: ?[*]u8, _: ?*u32, _: ?*u32, _: ?*u32, _: ?[*]u8, _: ?*u32) callconv(win_cc) i32 {
    return ec.SCARD_E_INVALID_HANDLE;
}

pub export fn SCardStatusW(_: usize, _: ?[*]u16, _: ?*u32, _: ?*u32, _: ?*u32, _: ?[*]u8, _: ?*u32) callconv(win_cc) i32 {
    return ec.SCARD_E_INVALID_HANDLE;
}

pub export fn SCardGetStatusChangeA(h_ctx: usize, _: u32, _: ?*anyopaque, count: u32) callconv(win_cc) i32 {
    if (ec.scardIsValidContext(h_ctx) != ec.SCARD_S_SUCCESS) return ec.SCARD_E_INVALID_HANDLE;
    return if (count == 0) ec.SCARD_S_SUCCESS else ec.SCARD_E_NO_READERS_AVAILABLE;
}

pub export fn SCardGetStatusChangeW(h_ctx: usize, timeout: u32, states: ?*anyopaque, count: u32) callconv(win_cc) i32 {
    return SCardGetStatusChangeA(h_ctx, timeout, states, count);
}

pub export fn SCardTransmit(_: usize, _: ?*const ec.SCARD_IO_REQUEST, _: ?[*]const u8, _: u32, _: ?*ec.SCARD_IO_REQUEST, _: ?[*]u8, _: ?*u32) callconv(win_cc) i32 {
    return ec.SCARD_E_INVALID_HANDLE;
}

pub export fn SCardControl(_: usize, _: u32, _: ?*const anyopaque, _: u32, _: ?*anyopaque, _: u32, bytes_ret: ?*u32) callconv(win_cc) i32 {
    if (bytes_ret) |b| b.* = 0;
    return ec.SCARD_E_INVALID_HANDLE;
}

pub export fn SCardGetAttrib(_: usize, _: u32, _: ?[*]u8, _: ?*u32) callconv(win_cc) i32 {
    return ec.SCARD_E_INVALID_HANDLE;
}

pub export fn SCardSetAttrib(_: usize, _: u32, _: ?[*]const u8, _: u32) callconv(win_cc) i32 {
    return ec.SCARD_E_INVALID_HANDLE;
}

pub export fn SCardAccessStartedEvent() callconv(win_cc) usize {
    return 0x5CA0EEEE;
}

pub export fn SCardReleaseStartedEvent() callconv(win_cc) void {}

test "winscard EstablishContext, ListReadersA/W with autoallocate, IsValidContext, ReleaseContext" {
    var ctx: usize = 0;
    try std.testing.expectEqual(ec.SCARD_S_SUCCESS, SCardEstablishContext(0, null, null, &ctx));
    try std.testing.expectEqual(ec.SCARD_S_SUCCESS, SCardIsValidContext(ctx));

    var readers_ptr: ?*anyopaque = null;
    var cch: u32 = ec.SCARD_AUTOALLOCATE;
    try std.testing.expectEqual(ec.SCARD_S_SUCCESS, SCardListReadersA(ctx, null, @ptrCast(&readers_ptr), &cch));
    try std.testing.expect(readers_ptr != null and cch > 10);
    try std.testing.expectEqual(ec.SCARD_S_SUCCESS, SCardFreeMemory(ctx, readers_ptr));

    var wbuf: [128]u16 = undefined;
    var wcch: u32 = 128;
    try std.testing.expectEqual(ec.SCARD_S_SUCCESS, SCardListReadersW(ctx, null, &wbuf, &wcch));
    try std.testing.expect(wcch > 10);

    try std.testing.expectEqual(ec.SCARD_S_SUCCESS, SCardReleaseContext(ctx));
    try std.testing.expectEqual(ec.SCARD_E_INVALID_HANDLE, SCardIsValidContext(ctx));
}
