// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE slbcsp.dll — Schlumberger Smart Card Cryptographic Service Provider.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;
const fwd = @import("vodka_dll_common").forwarder;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

const PP_NAME: u32 = 4;
const PP_VERSION: u32 = 5;
const PP_CONTAINER: u32 = 6;
const PP_PROVTYPE: u32 = 16;

const PROV_MAGIC: usize = 0x534C_0000;
const MAX_PROVS: usize = 8;

const CspSlot = struct {
    active: bool = false,
    container: [64]u8 = @splat(0),
    container_len: usize = 0,
    prng_state: u64 = 0x51B0_C590_1234_5678,
};

var g_provs: [MAX_PROVS]CspSlot = @splat(.{});

fn nextRandByte(state: *u64) u8 {
    var x = state.*;
    if (x == 0) x = 0xBB67_AE85_84CA_A73B;
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    state.* = x;
    return @truncate((x *% 0x2545_F491_4F6C_DD1D) >> 56);
}

fn getSlot(h: usize) ?*CspSlot {
    if ((h & 0xFFFF_0000) != PROV_MAGIC) return null;
    const idx = h & 0xFFFF;
    if (idx >= MAX_PROVS or !g_provs[idx].active) return null;
    return &g_provs[idx];
}

pub export fn CPAcquireContext(
    ph_prov: ?*usize,
    sz_container: ?[*:0]const u8,
    _: u32,
    _: ?*const anyopaque,
) callconv(abi.win_cc) abi.DllBool {
    const out = ph_prov orelse return abi.dllFalse();
    for (&g_provs, 0..) |*slot, idx| {
        if (!slot.active) {
            slot.* = .{
                .active = true,
                .prng_state = 0x51B0_C590_1234_5678 ^ (@as(u64, idx + 1) *% 0x9E37_79B9_7F4A_7C15),
            };
            const cname: []const u8 = if (sz_container) |p| p[0..utf16.lenA(p)] else "SchlumbergerDefault";
            const n = @min(cname.len, slot.container.len - 1);
            @memcpy(slot.container[0..n], cname[0..n]);
            slot.container[n] = 0;
            slot.container_len = n;
            out.* = PROV_MAGIC | idx;
            return abi.dllTrue();
        }
    }
    return abi.dllFalse();
}

pub export fn CPReleaseContext(h_prov: usize, _: u32) callconv(abi.win_cc) abi.DllBool {
    const slot = getSlot(h_prov) orelse return abi.dllFalse();
    slot.active = false;
    return abi.dllTrue();
}

pub export fn CPGenRandom(h_prov: usize, dw_len: u32, pb_buffer: ?[*]u8) callconv(abi.win_cc) abi.DllBool {
    const slot = getSlot(h_prov) orelse return abi.dllFalse();
    if (dw_len == 0) return abi.dllTrue();
    const dst = pb_buffer orelse return abi.dllFalse();
    for (0..dw_len) |i| dst[i] = nextRandByte(&slot.prng_state);
    return abi.dllTrue();
}

pub export fn CPGetProvParam(
    h_prov: usize,
    dw_param: u32,
    pb_data: ?[*]u8,
    pdw_data_len: ?*u32,
    _: u32,
) callconv(abi.win_cc) abi.DllBool {
    const slot = getSlot(h_prov) orelse return abi.dllFalse();
    const len_ptr = pdw_data_len orelse return abi.dllFalse();

    switch (dw_param) {
        PP_NAME => {
            const name = "Schlumberger Cryptographic Service Provider";
            const req: u32 = @intCast(name.len + 1);
            if (pb_data == null or len_ptr.* < req) {
                len_ptr.* = req;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            @memcpy(pb_data.?[0..name.len], name);
            pb_data.?[name.len] = 0;
            len_ptr.* = req;
            return abi.dllTrue();
        },
        PP_CONTAINER => {
            const req: u32 = @intCast(slot.container_len + 1);
            if (pb_data == null or len_ptr.* < req) {
                len_ptr.* = req;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            @memcpy(pb_data.?[0..slot.container_len], slot.container[0..slot.container_len]);
            pb_data.?[slot.container_len] = 0;
            len_ptr.* = req;
            return abi.dllTrue();
        },
        PP_VERSION => {
            if (pb_data == null or len_ptr.* < 4) {
                len_ptr.* = 4;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            std.mem.writeInt(u32, pb_data.?[0..4], 0x0000_0100, .little);
            len_ptr.* = 4;
            return abi.dllTrue();
        },
        PP_PROVTYPE => {
            if (pb_data == null or len_ptr.* < 4) {
                len_ptr.* = 4;
                return if (pb_data == null) abi.dllTrue() else abi.dllFalse();
            }
            std.mem.writeInt(u32, pb_data.?[0..4], 1, .little);
            len_ptr.* = 4;
            return abi.dllTrue();
        },
        else => return abi.dllFalse(),
    }
}

pub export fn DllRegisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

pub export fn DllUnregisterServer() callconv(abi.win_cc) i32 {
    return fwd.selfRegisterOk();
}

test "slbcsp acquire, random, provider name, and registration" {
    var h: usize = 0;
    try std.testing.expectEqual(abi.dllTrue(), CPAcquireContext(&h, "SLBKey", 0, null));
    var name_buf: [64]u8 = @splat(0);
    var nlen: u32 = name_buf.len;
    try std.testing.expectEqual(abi.dllTrue(), CPGetProvParam(h, PP_NAME, &name_buf, &nlen, 0));
    try std.testing.expectEqualStrings("Schlumberger Cryptographic Service Provider", std.mem.sliceTo(&name_buf, 0));
    var rnd: [8]u8 = @splat(0);
    try std.testing.expectEqual(abi.dllTrue(), CPGenRandom(h, 8, &rnd));
    try std.testing.expectEqual(abi.dllTrue(), CPReleaseContext(h, 0));
    try std.testing.expectEqual(abi.S_OK, DllRegisterServer());
}
