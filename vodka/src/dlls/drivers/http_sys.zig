// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows Kernel HTTP Server driver (http.sys).
// Implements request queue management, URL reservation/group matching,
// RFC 9112 HTTP/1.1 request-line parsing, and HTTP IOCTL dispatch.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// HTTP.SYS IOCTL Codes & ABI Structures
// ---------------------------------------------------------------------------
pub const IOCTL_HTTP_ADD_URL: u32 = 0x00120004;
pub const IOCTL_HTTP_REMOVE_URL: u32 = 0x00120008;
pub const IOCTL_HTTP_PARSE_REQUEST: u32 = 0x00120010;
pub const IOCTL_HTTP_QUERY_QUEUE_STATS: u32 = 0x00120014;

pub const VodkaHttpParsedRequest = extern struct {
    method_offset: u16 = 0,
    method_length: u16 = 0,
    target_offset: u16 = 0,
    target_length: u16 = 0,
    major_version: u16 = 0,
    minor_version: u16 = 0,
    known_verb: u32 = 0, // 1=GET, 2=HEAD, 3=POST, 4=PUT, 5=DELETE, 6=OPTIONS, 7=PATCH
};

const MAX_QUEUES: usize = 16;
const MAX_URLS_PER_QUEUE: usize = 16;
const MAX_URL_LEN: usize = 128;

const UrlEntry = struct {
    in_use: bool = false,
    len: usize = 0,
    url: [MAX_URL_LEN]u8 = @splat(0),
};

const RequestQueue = struct {
    in_use: bool = false,
    flags: u32 = 0,
    url_count: u32 = 0,
    urls: [MAX_URLS_PER_QUEUE]UrlEntry = @splat(.{}),
};

var g_lock: drv.SpinLock = .{};
var g_queues: [MAX_QUEUES]RequestQueue = @splat(.{});

fn findQueue(handle: usize) ?*RequestQueue {
    if (handle < 0x48540001) return null;
    const idx = handle - 0x48540001;
    if (idx >= MAX_QUEUES) return null;
    if (!g_queues[idx].in_use) return null;
    return &g_queues[idx];
}

fn classifyVerb(method: []const u8) u32 {
    if (std.mem.eql(u8, method, "GET")) return 1;
    if (std.mem.eql(u8, method, "HEAD")) return 2;
    if (std.mem.eql(u8, method, "POST")) return 3;
    if (std.mem.eql(u8, method, "PUT")) return 4;
    if (std.mem.eql(u8, method, "DELETE")) return 5;
    if (std.mem.eql(u8, method, "OPTIONS")) return 6;
    if (std.mem.eql(u8, method, "PATCH")) return 7;
    return 0;
}

// ---------------------------------------------------------------------------
// Exported HTTP.SYS API (8 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn VodkaHttpCreateRequestQueue(flags: u32, out_handle: ?*usize) callconv(win_cc) i32 {
    const out = out_handle orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_queues, 0..) |*q, idx| {
        if (!q.in_use) {
            q.* = .{ .in_use = true, .flags = flags };
            out.* = 0x48540001 + idx;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn VodkaHttpCloseRequestQueue(handle: usize) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    const q = findQueue(handle) orelse return drv.STATUS_INVALID_HANDLE;
    q.in_use = false;
    q.url_count = 0;
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaHttpAddUrl(handle: usize, url_ptr: ?[*]const u8, url_len: u32) callconv(win_cc) i32 {
    const up = url_ptr orelse return drv.STATUS_INVALID_PARAMETER;
    if (url_len == 0 or url_len > MAX_URL_LEN) return drv.STATUS_INVALID_PARAMETER;
    const u_slice = up[0..url_len];
    if (!std.mem.startsWith(u8, u_slice, "http://") and !std.mem.startsWith(u8, u_slice, "https://")) {
        return drv.STATUS_INVALID_PARAMETER;
    }

    g_lock.lock();
    defer g_lock.unlock();
    const q = findQueue(handle) orelse return drv.STATUS_INVALID_HANDLE;

    // Reject duplicate reservation across active queues
    for (&g_queues) |*other| {
        if (!other.in_use) continue;
        for (&other.urls) |*e| {
            if (e.in_use and e.len == u_slice.len and std.mem.eql(u8, e.url[0..e.len], u_slice)) {
                return drv.STATUS_OBJECT_NAME_COLLISION;
            }
        }
    }

    for (&q.urls) |*e| {
        if (!e.in_use) {
            e.in_use = true;
            e.len = u_slice.len;
            @memcpy(e.url[0..u_slice.len], u_slice);
            q.url_count += 1;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn VodkaHttpRemoveUrl(handle: usize, url_ptr: ?[*]const u8, url_len: u32) callconv(win_cc) i32 {
    const up = url_ptr orelse return drv.STATUS_INVALID_PARAMETER;
    if (url_len == 0 or url_len > MAX_URL_LEN) return drv.STATUS_INVALID_PARAMETER;
    const u_slice = up[0..url_len];

    g_lock.lock();
    defer g_lock.unlock();
    const q = findQueue(handle) orelse return drv.STATUS_INVALID_HANDLE;
    for (&q.urls) |*e| {
        if (e.in_use and e.len == u_slice.len and std.mem.eql(u8, e.url[0..e.len], u_slice)) {
            e.in_use = false;
            e.len = 0;
            if (q.url_count > 0) q.url_count -= 1;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_OBJECT_NAME_NOT_FOUND;
}

pub export fn VodkaHttpParseRequestLine(
    line_ptr: ?[*]const u8,
    line_len: u32,
    out_req: ?*VodkaHttpParsedRequest,
) callconv(win_cc) i32 {
    const lp = line_ptr orelse return drv.STATUS_INVALID_PARAMETER;
    const out = out_req orelse return drv.STATUS_INVALID_PARAMETER;
    out.* = .{};

    // Strip optional trailing CRLF
    var end: usize = line_len;
    while (end > 0 and (lp[end - 1] == '\r' or lp[end - 1] == '\n')) : (end -= 1) {}
    if (end < 12) return drv.STATUS_DATA_ERROR;
    const line = lp[0..end];

    const sp1 = std.mem.indexOfScalar(u8, line, ' ') orelse return drv.STATUS_DATA_ERROR;
    if (sp1 == 0) return drv.STATUS_DATA_ERROR;
    const rest1 = line[sp1 + 1 ..];
    const sp2_rel = std.mem.indexOfScalar(u8, rest1, ' ') orelse return drv.STATUS_DATA_ERROR;
    if (sp2_rel == 0) return drv.STATUS_DATA_ERROR;
    const sp2 = sp1 + 1 + sp2_rel;

    const method = line[0..sp1];
    const target = line[sp1 + 1 .. sp2];
    const version = line[sp2 + 1 ..];

    if (version.len != 8 or !std.mem.startsWith(u8, version, "HTTP/")) return drv.STATUS_DATA_ERROR;
    if (version[5] < '0' or version[5] > '9' or version[6] != '.' or version[7] < '0' or version[7] > '9') {
        return drv.STATUS_DATA_ERROR;
    }

    out.* = .{
        .method_offset = 0,
        .method_length = @intCast(method.len),
        .target_offset = @intCast(sp1 + 1),
        .target_length = @intCast(target.len),
        .major_version = version[5] - '0',
        .minor_version = version[7] - '0',
        .known_verb = classifyVerb(method),
    };
    return drv.STATUS_SUCCESS;
}

pub export fn VodkaHttpDispatchIoctl(
    ioctl_code: u32,
    queue_handle: usize,
    in_buf: ?[*]const u8,
    in_len: u32,
    out_buf: ?[*]u8,
    out_len: u32,
    bytes_returned: ?*u32,
) callconv(win_cc) i32 {
    switch (ioctl_code) {
        IOCTL_HTTP_ADD_URL => {
            if (bytes_returned) |br| br.* = 0;
            return VodkaHttpAddUrl(queue_handle, in_buf, in_len);
        },
        IOCTL_HTTP_REMOVE_URL => {
            if (bytes_returned) |br| br.* = 0;
            return VodkaHttpRemoveUrl(queue_handle, in_buf, in_len);
        },
        IOCTL_HTTP_PARSE_REQUEST => {
            const ob = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (out_len < @sizeOf(VodkaHttpParsedRequest)) return drv.STATUS_BUFFER_TOO_SMALL;
            var parsed: VodkaHttpParsedRequest = .{};
            const st = VodkaHttpParseRequestLine(in_buf, in_len, &parsed);
            if (st != drv.STATUS_SUCCESS) return st;
            @memcpy(ob[0..@sizeOf(VodkaHttpParsedRequest)], std.mem.asBytes(&parsed));
            if (bytes_returned) |br| br.* = @sizeOf(VodkaHttpParsedRequest);
            return drv.STATUS_SUCCESS;
        },
        IOCTL_HTTP_QUERY_QUEUE_STATS => {
            const ob = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (out_len < 4) return drv.STATUS_BUFFER_TOO_SMALL;
            g_lock.lock();
            const q = findQueue(queue_handle) orelse {
                g_lock.unlock();
                return drv.STATUS_INVALID_HANDLE;
            };
            const count = q.url_count;
            g_lock.unlock();
            std.mem.writeInt(u32, ob[0..4], count, .little);
            if (bytes_returned) |br| br.* = 4;
            return drv.STATUS_SUCCESS;
        },
        else => return drv.STATUS_INVALID_DEVICE_REQUEST,
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "http.sys request queue, URL reservation, and HTTP/1.1 parser" {
    var q: usize = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHttpCreateRequestQueue(0, &q));
    const url = "http://localhost:8080/grandline/";
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHttpAddUrl(q, url.ptr, url.len));
    // Duplicate rejected
    try std.testing.expectEqual(drv.STATUS_OBJECT_NAME_COLLISION, VodkaHttpAddUrl(q, url.ptr, url.len));

    const req = "POST /api/v1/bounty HTTP/1.1\r\n";
    var parsed: VodkaHttpParsedRequest = .{};
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHttpParseRequestLine(req.ptr, req.len, &parsed));
    try std.testing.expectEqual(@as(u32, 3), parsed.known_verb);
    try std.testing.expectEqual(@as(u16, 1), parsed.major_version);
    try std.testing.expectEqual(@as(u16, 1), parsed.minor_version);
    try std.testing.expectEqualStrings("/api/v1/bounty", req[parsed.target_offset .. parsed.target_offset + parsed.target_length]);

    var stats: [4]u8 = @splat(0);
    var ret: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHttpDispatchIoctl(IOCTL_HTTP_QUERY_QUEUE_STATS, q, null, 0, &stats, 4, &ret));
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, &stats, .little));

    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHttpRemoveUrl(q, url.ptr, url.len));
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaHttpCloseRequestQueue(q));
}
