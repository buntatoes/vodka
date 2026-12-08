// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE srclient.dll — System Restore Client stateful restore point manager.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const BEGIN_SYSTEM_CHANGE: u32 = 100;
pub const END_SYSTEM_CHANGE: u32 = 101;
const ERROR_SERVICE_DISABLED: u32 = 1058;

pub const RestorePointInfoA = extern struct {
    dw_event_type: u32,
    dw_restore_pt_type: u32,
    ll_sequence_number: i64,
    sz_description: [64]u8,
};

pub const RestorePointInfoW = extern struct {
    dw_event_type: u32,
    dw_restore_pt_type: u32,
    ll_sequence_number: i64,
    sz_description: [256]u16,
};

pub const StateMgrStatus = extern struct {
    n_status: u32,
    ll_sequence_number: i64,
};

const MAX_POINTS: usize = 32;

const RestorePointSlot = struct {
    active: bool = false,
    committed: bool = false,
    seq: i64 = 0,
    rp_type: u32 = 0,
};

var g_sr_enabled: bool = true;
var g_next_seq: i64 = 1;
var g_points: [MAX_POINTS]RestorePointSlot = @splat(.{});

fn setRestorePointCommon(event_type: u32, rp_type: u32, req_seq: i64, status: ?*StateMgrStatus) abi.DllBool {
    const st = status orelse return abi.dllFalse();
    if (!g_sr_enabled) {
        st.* = .{ .n_status = ERROR_SERVICE_DISABLED, .ll_sequence_number = 0 };
        return abi.dllFalse();
    }

    if (event_type == END_SYSTEM_CHANGE) {
        for (&g_points) |*p| {
            if (p.active and p.seq == req_seq) {
                p.committed = true;
                st.* = .{ .n_status = abi.ERROR_SUCCESS, .ll_sequence_number = p.seq };
                return abi.dllTrue();
            }
        }
        st.* = .{ .n_status = abi.ERROR_INVALID_PARAMETER, .ll_sequence_number = 0 };
        return abi.dllFalse();
    }

    for (&g_points) |*p| {
        if (!p.active) {
            const seq = g_next_seq;
            g_next_seq += 1;
            p.* = .{ .active = true, .committed = (event_type != BEGIN_SYSTEM_CHANGE), .seq = seq, .rp_type = rp_type };
            st.* = .{ .n_status = abi.ERROR_SUCCESS, .ll_sequence_number = seq };
            return abi.dllTrue();
        }
    }
    st.* = .{ .n_status = abi.ERROR_NOT_ENOUGH_MEMORY, .ll_sequence_number = 0 };
    return abi.dllFalse();
}

pub export fn SRSetRestorePointA(
    p_restore_pt_spec: ?*const RestorePointInfoA,
    p_smgr_status: ?*StateMgrStatus,
) callconv(abi.win_cc) abi.DllBool {
    const spec = p_restore_pt_spec orelse return abi.dllFalse();
    return setRestorePointCommon(spec.dw_event_type, spec.dw_restore_pt_type, spec.ll_sequence_number, p_smgr_status);
}

pub export fn SRSetRestorePointW(
    p_restore_pt_spec: ?*const RestorePointInfoW,
    p_smgr_status: ?*StateMgrStatus,
) callconv(abi.win_cc) abi.DllBool {
    const spec = p_restore_pt_spec orelse return abi.dllFalse();
    return setRestorePointCommon(spec.dw_event_type, spec.dw_restore_pt_type, spec.ll_sequence_number, p_smgr_status);
}

pub export fn SRRemoveRestorePoint(dw_rp_num: u32) callconv(abi.win_cc) u32 {
    if (dw_rp_num == 0) return abi.ERROR_INVALID_PARAMETER;
    for (&g_points) |*p| {
        if (p.active and p.seq == @as(i64, dw_rp_num)) {
            p.active = false;
            return abi.ERROR_SUCCESS;
        }
    }
    return abi.ERROR_FILE_NOT_FOUND;
}

pub export fn DisableSR(_: ?[*:0]const u16) callconv(abi.win_cc) u32 {
    g_sr_enabled = false;
    return abi.ERROR_SUCCESS;
}

pub export fn EnableSR(_: ?[*:0]const u16) callconv(abi.win_cc) u32 {
    g_sr_enabled = true;
    return abi.ERROR_SUCCESS;
}

test "srclient begin/end/remove restore point and enable/disable toggle" {
    try std.testing.expectEqual(abi.ERROR_SUCCESS, EnableSR(null));

    var rpi = std.mem.zeroes(RestorePointInfoA);
    rpi.dw_event_type = BEGIN_SYSTEM_CHANGE;
    var st = std.mem.zeroes(StateMgrStatus);
    try std.testing.expectEqual(abi.dllTrue(), SRSetRestorePointA(&rpi, &st));
    const seq = st.ll_sequence_number;
    try std.testing.expect(seq > 0);

    rpi.dw_event_type = END_SYSTEM_CHANGE;
    rpi.ll_sequence_number = seq;
    try std.testing.expectEqual(abi.dllTrue(), SRSetRestorePointA(&rpi, &st));
    try std.testing.expectEqual(seq, st.ll_sequence_number);

    try std.testing.expectEqual(abi.ERROR_SUCCESS, SRRemoveRestorePoint(@intCast(seq)));
    try std.testing.expectEqual(abi.ERROR_FILE_NOT_FOUND, SRRemoveRestorePoint(@intCast(seq)));

    try std.testing.expectEqual(abi.ERROR_SUCCESS, DisableSR(null));
    rpi.dw_event_type = BEGIN_SYSTEM_CHANGE;
    try std.testing.expectEqual(abi.dllFalse(), SRSetRestorePointA(&rpi, &st));
    try std.testing.expectEqual(ERROR_SERVICE_DISABLED, st.n_status);
    try std.testing.expectEqual(abi.ERROR_SUCCESS, EnableSR(null));
}
