// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka server binary wire framing (64-byte fixed GenericRequest / GenericReply union)
// for the AF_UNIX NT kernel IPC protocol.

const std = @import("std");

pub const MAX_REQUEST_SIZE: usize = 64; // 16 x 4-byte words (struct request_max_size)

pub const RequestHeader = extern struct {
    req: i32,
    request_size: u32,
    reply_size: u32,
};

pub const ReplyHeader = extern struct {
    @"error": u32,
    reply_size: u32,
};

pub const GenericRequest = extern union {
    header: RequestHeader,
    raw: [MAX_REQUEST_SIZE]u8,
};

pub const GenericReply = extern union {
    header: ReplyHeader,
    raw: [MAX_REQUEST_SIZE]u8,
};

comptime {
    if (@sizeOf(RequestHeader) != 12) @compileError("RequestHeader must be 12 bytes");
    if (@sizeOf(ReplyHeader) != 8) @compileError("ReplyHeader must be 8 bytes");
    if (@sizeOf(GenericRequest) != MAX_REQUEST_SIZE) @compileError("GenericRequest must be 64 bytes");
    if (@sizeOf(GenericReply) != MAX_REQUEST_SIZE) @compileError("GenericReply must be 64 bytes");
}

pub fn makeErrorReply(status: u32) GenericReply {
    var r: GenericReply = .{ .raw = @splat(0) };
    r.header = .{
        .@"error" = status,
        .reply_size = 0,
    };
    return r;
}

test "Wire framing struct sizes match NT server IPC ABI" {
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(RequestHeader));
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(ReplyHeader));
    try std.testing.expectEqual(@as(usize, 64), @sizeOf(GenericRequest));
    try std.testing.expectEqual(@as(usize, 64), @sizeOf(GenericReply));

    const rep = makeErrorReply(0xc0000002);
    try std.testing.expectEqual(@as(u32, 0xc0000002), rep.header.@"error");
    try std.testing.expectEqual(@as(u32, 0), rep.header.reply_size);
}
