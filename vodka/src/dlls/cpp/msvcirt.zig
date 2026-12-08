// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch msvcirt.dll — Legacy MSVC C++ Iostream Runtime (pre-ISO <iostream.h>).
// Provides ios/streambuf/istream/ostream/strstream state management and cin/cout/cerr/clog.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("stl_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VodkaGetStlVersion() callconv(.c) u32 {
    return 420; // Classic VC++ 4.2/6.0 iostream runtime
}

// Standard legacy stream instances
pub export fn _Irt_get_cin() callconv(.c) *core.IrtStream {
    return core.irtGetStdStream(0);
}
pub export fn _Irt_get_cout() callconv(.c) *core.IrtStream {
    return core.irtGetStdStream(1);
}
pub export fn _Irt_get_cerr() callconv(.c) *core.IrtStream {
    return core.irtGetStdStream(2);
}
pub export fn _Irt_get_clog() callconv(.c) *core.IrtStream {
    return core.irtGetStdStream(3);
}

// ios state & formatting helpers
pub export fn _Irt_ios_init(stream: ?*core.IrtStream) callconv(.c) void {
    core.irtInit(stream);
}
pub export fn _Irt_ios_clear(stream: ?*core.IrtStream, state: u32) callconv(.c) void {
    core.irtClear(stream, state);
}
pub export fn _Irt_ios_rdstate(stream: ?*const core.IrtStream) callconv(.c) u32 {
    return core.irtRdstate(stream);
}
pub export fn _Irt_ios_good(stream: ?*const core.IrtStream) callconv(.c) c_int {
    return if (core.irtRdstate(stream) == core.IOS_GOODBIT) 1 else 0;
}
pub export fn _Irt_ios_eof(stream: ?*const core.IrtStream) callconv(.c) c_int {
    return if ((core.irtRdstate(stream) & core.IOS_EOFBIT) != 0) 1 else 0;
}
pub export fn _Irt_ios_fail(stream: ?*const core.IrtStream) callconv(.c) c_int {
    return if ((core.irtRdstate(stream) & (core.IOS_FAILBIT | core.IOS_BADBIT)) != 0) 1 else 0;
}
pub export fn _Irt_ios_flags(stream: ?*core.IrtStream, new_flags: u32) callconv(.c) u32 {
    const s = stream orelse return 0;
    const prev = s.flags;
    s.flags = new_flags;
    return prev;
}
pub export fn _Irt_ios_width(stream: ?*core.IrtStream, new_width: i32) callconv(.c) i32 {
    const s = stream orelse return 0;
    const prev = s.width;
    s.width = new_width;
    return prev;
}
pub export fn _Irt_ios_precision(stream: ?*core.IrtStream, new_prec: i32) callconv(.c) i32 {
    const s = stream orelse return 0;
    const prev = s.precision;
    s.precision = new_prec;
    return prev;
}
pub export fn _Irt_ios_fill(stream: ?*core.IrtStream, new_fill: u8) callconv(.c) u8 {
    const s = stream orelse return ' ';
    const prev = s.fill_char;
    s.fill_char = new_fill;
    return prev;
}

// streambuf character I/O
pub export fn _Irt_streambuf_sputc(stream: ?*core.IrtStream, ch: c_int) callconv(.c) c_int {
    return core.irtSputc(stream, ch);
}
pub export fn _Irt_streambuf_sputn(stream: ?*core.IrtStream, data: ?[*]const u8, count: usize) callconv(.c) usize {
    return core.irtSputn(stream, data, count);
}
pub export fn _Irt_streambuf_sgetc(stream: ?*core.IrtStream) callconv(.c) c_int {
    return core.irtSgetc(stream);
}
pub export fn _Irt_streambuf_sbumpc(stream: ?*core.IrtStream) callconv(.c) c_int {
    return core.irtSbumpc(stream);
}
pub export fn _Irt_streambuf_sync(stream: ?*core.IrtStream) callconv(.c) c_int {
    return core.irtSync(stream);
}
pub export fn _Irt_ostream_flush(stream: ?*core.IrtStream) callconv(.c) ?*core.IrtStream {
    _ = core.irtSync(stream);
    return stream;
}

// Global iostream lock helpers
var g_irt_lock: core.SpinLock = .{};

pub export fn _Irt_lock() callconv(.c) void {
    g_irt_lock.lock();
}
pub export fn _Irt_unlock() callconv(.c) void {
    g_irt_lock.unlock();
}

test "msvcirt legacy iostream exports" {
    try std.testing.expectEqual(@as(u32, 420), VodkaGetStlVersion());
    const out = _Irt_get_cout();
    _Irt_ios_init(out);
    try std.testing.expectEqual(@as(c_int, 1), _Irt_ios_good(out));
    try std.testing.expectEqual(@as(usize, 5), _Irt_streambuf_sputn(out, "hello", 5));
    try std.testing.expectEqual(@as(c_int, 'h'), _Irt_streambuf_sgetc(out));
    try std.testing.expectEqual(@as(c_int, 'h'), _Irt_streambuf_sbumpc(out));
    try std.testing.expectEqual(@as(c_int, 'e'), _Irt_streambuf_sbumpc(out));
    _ = _Irt_ostream_flush(out);
    try std.testing.expectEqual(@as(c_int, -1), _Irt_streambuf_sgetc(out));
    try std.testing.expectEqual(@as(c_int, 1), _Irt_ios_eof(out));
}
