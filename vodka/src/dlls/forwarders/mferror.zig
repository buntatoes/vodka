// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE mferror.dll (Media Foundation HRESULT Error Table).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

fn mfHr(code: u32) i32 {
    return @bitCast(code);
}

const MfErrorEntry = struct {
    hr: i32,
    name: [*:0]const u8,
};

const g_mf_errors = [_]MfErrorEntry{
    .{ .hr = mfHr(0xC00D36B0), .name = "MF_E_PLATFORM_NOT_INITIALIZED" },
    .{ .hr = mfHr(0xC00D36B1), .name = "MF_E_BUFFERTOOSMALL" },
    .{ .hr = mfHr(0xC00D36B2), .name = "MF_E_INVALIDREQUEST" },
    .{ .hr = mfHr(0xC00D36B3), .name = "MF_E_INVALIDSTREAMNUMBER" },
    .{ .hr = mfHr(0xC00D36B4), .name = "MF_E_INVALIDMEDIATYPE" },
    .{ .hr = mfHr(0xC00D36B5), .name = "MF_E_NOTACCEPTING" },
    .{ .hr = mfHr(0xC00D36B6), .name = "MF_E_NOT_INITIALIZED" },
    .{ .hr = mfHr(0xC00D36B7), .name = "MF_E_UNSUPPORTED_REPRESENTATION" },
    .{ .hr = mfHr(0xC00D36B9), .name = "MF_E_NO_MORE_TYPES" },
    .{ .hr = mfHr(0xC00D36BA), .name = "MF_E_UNSUPPORTED_SERVICE" },
    .{ .hr = mfHr(0xC00D36BB), .name = "MF_E_UNEXPECTED" },
    .{ .hr = mfHr(0xC00D36BC), .name = "MF_E_INVALIDNAME" },
    .{ .hr = mfHr(0xC00D36BD), .name = "MF_E_INVALIDTYPE" },
    .{ .hr = mfHr(0xC00D36BE), .name = "MF_E_INVALID_FILE_FORMAT" },
    .{ .hr = mfHr(0xC00D36BF), .name = "MF_E_INVALIDINDEX" },
    .{ .hr = mfHr(0xC00D36C0), .name = "MF_E_INVALID_TIMESTAMP" },
    .{ .hr = mfHr(0xC00D36C3), .name = "MF_E_UNSUPPORTED_SCHEME" },
    .{ .hr = mfHr(0xC00D36C4), .name = "MF_E_UNSUPPORTED_BYTESTREAM_TYPE" },
    .{ .hr = mfHr(0xC00D36C5), .name = "MF_E_UNSUPPORTED_TIME_FORMAT" },
    .{ .hr = mfHr(0xC00D36C8), .name = "MF_E_NO_SAMPLE_TIMESTAMP" },
    .{ .hr = mfHr(0xC00D36C9), .name = "MF_E_NO_SAMPLE_DURATION" },
    .{ .hr = mfHr(0xC00D36CB), .name = "MF_E_INVALID_STREAM_DATA" },
    .{ .hr = mfHr(0xC00D36CF), .name = "MF_E_RT_UNAVAILABLE" },
    .{ .hr = mfHr(0xC00D36D0), .name = "MF_E_UNSUPPORTED_RATE" },
    .{ .hr = mfHr(0xC00D36D1), .name = "MF_E_THINNING_UNSUPPORTED" },
    .{ .hr = mfHr(0xC00D36D2), .name = "MF_E_REVERSE_UNSUPPORTED" },
    .{ .hr = mfHr(0xC00D36D3), .name = "MF_E_UNSUPPORTED_RATE_TRANSITION" },
    .{ .hr = mfHr(0xC00D36D4), .name = "MF_E_RATE_CHANGE_PREEMPTED" },
    .{ .hr = mfHr(0xC00D36D5), .name = "MF_E_NOT_FOUND" },
    .{ .hr = mfHr(0xC00D36D6), .name = "MF_E_NOT_AVAILABLE" },
    .{ .hr = mfHr(0xC00D36D7), .name = "MF_E_NO_CLOCK" },
    .{ .hr = mfHr(0xC00D36D8), .name = "MF_E_MULTIPLE_BEGIN" },
    .{ .hr = mfHr(0xC00D36D9), .name = "MF_E_MULTIPLE_SUBSCRIBERS" },
    .{ .hr = mfHr(0xC00D36DA), .name = "MF_E_TIMER_ORPHANED" },
    .{ .hr = mfHr(0xC00D36DB), .name = "MF_E_STATE_TRANSITION_PENDING" },
    .{ .hr = mfHr(0xC00D36DC), .name = "MF_E_UNSUPPORTED_STATE_TRANSITION" },
    .{ .hr = mfHr(0xC00D36DD), .name = "MF_E_UNRECOVERABLE_ERROR_OCCURRED" },
    .{ .hr = mfHr(0xC00D36DE), .name = "MF_E_SAMPLE_HAS_TOO_MANY_BUFFERS" },
    .{ .hr = mfHr(0xC00D36DF), .name = "MF_E_SAMPLE_NOT_WRITABLE" },
    .{ .hr = mfHr(0xC00D36E2), .name = "MF_E_INVALID_KEY" },
    .{ .hr = mfHr(0xC00D36E3), .name = "MF_E_BAD_STARTUP_VERSION" },
    .{ .hr = mfHr(0xC00D36E4), .name = "MF_E_UNSUPPORTED_CAPTION" },
    .{ .hr = mfHr(0xC00D36E5), .name = "MF_E_INVALID_POSITION" },
    .{ .hr = mfHr(0xC00D36E6), .name = "MF_E_ATTRIBUTENOTFOUND" },
    .{ .hr = mfHr(0xC00D36E7), .name = "MF_E_PROPERTY_TYPE_NOT_ALLOWED" },
    .{ .hr = mfHr(0xC00D36E8), .name = "MF_E_PROPERTY_TYPE_NOT_SUPPORTED" },
    .{ .hr = mfHr(0xC00D36E9), .name = "MF_E_PROPERTY_EMPTY" },
    .{ .hr = mfHr(0xC00D36EA), .name = "MF_E_PROPERTY_NOT_EMPTY" },
    .{ .hr = mfHr(0xC00D3E85), .name = "MF_E_SHUTDOWN" },
    .{ .hr = mfHr(0xC00D3E8B), .name = "MF_E_END_OF_STREAM" },
    .{ .hr = mfHr(0xC00D3E8C), .name = "MF_E_OUT_OF_RANGE" },
    .{ .hr = mfHr(0xC00D520E), .name = "MF_E_TOPO_INVALID_OPTIONAL_NODE" },
    .{ .hr = mfHr(0xC00D5211), .name = "MF_E_TOPO_CANNOT_FIND_DECRYPTOR" },
    .{ .hr = mfHr(0xC00D5212), .name = "MF_E_TOPO_CODEC_NOT_FOUND" },
    .{ .hr = mfHr(0xC00D5213), .name = "MF_E_TOPO_CANNOT_CONNECT" },
    .{ .hr = mfHr(0xC00D5214), .name = "MF_E_TOPO_UNSUPPORTED" },
    .{ .hr = mfHr(0xC00D6D60), .name = "MF_E_TRANSFORM_TYPE_NOT_SET" },
    .{ .hr = mfHr(0xC00D6D61), .name = "MF_E_TRANSFORM_STREAM_CHANGE" },
    .{ .hr = mfHr(0xC00D6D62), .name = "MF_E_TRANSFORM_INPUT_REMAINING" },
    .{ .hr = mfHr(0xC00D6D63), .name = "MF_E_TRANSFORM_PROFILE_MISSING" },
    .{ .hr = mfHr(0xC00D6D72), .name = "MF_E_TRANSFORM_NEED_MORE_INPUT" },
    .{ .hr = mfHr(0xC00D7150), .name = "MF_E_NO_VIDEO_SAMPLE_AVAILABLE" },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn VodkaMfErrorName(hr: i32) callconv(abi.win_cc) ?[*:0]const u8 {
    for (g_mf_errors) |entry| {
        if (entry.hr == hr) return entry.name;
    }
    return null;
}

pub export fn VodkaMfErrorCount() callconv(abi.win_cc) u32 {
    return @intCast(g_mf_errors.len);
}

test "mferror table coverage, lookup, and uniqueness" {
    try std.testing.expect(VodkaMfErrorCount() >= 40);

    const n1 = VodkaMfErrorName(mfHr(0xC00D36B4));
    try std.testing.expectEqualStrings("MF_E_INVALIDMEDIATYPE", std.mem.span(n1.?));

    const n2 = VodkaMfErrorName(mfHr(0xC00D3E85));
    try std.testing.expectEqualStrings("MF_E_SHUTDOWN", std.mem.span(n2.?));

    const n3 = VodkaMfErrorName(mfHr(0xC00D6D72));
    try std.testing.expectEqualStrings("MF_E_TRANSFORM_NEED_MORE_INPUT", std.mem.span(n3.?));

    try std.testing.expect(VodkaMfErrorName(0) == null);

    for (g_mf_errors, 0..) |a, i| {
        for (g_mf_errors[i + 1 ..]) |b| {
            try std.testing.expect(a.hr != b.hr);
        }
    }
}
