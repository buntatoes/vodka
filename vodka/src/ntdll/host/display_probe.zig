// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Linux host display mode probing (/sys/class/drm native modes, environment overrides,
// and Win32 ChangeDisplaySettings active mode overrides).

const std = @import("std");

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn open(path: [*:0]const u8, flags: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

pub const DisplaySize = struct {
    w: u32,
    h: u32,
};

var g_mode_override_w: u32 = 0;
var g_mode_override_h: u32 = 0;
var g_mode_override_hz: u32 = 0;

pub fn setDisplayModeOverride(w: u32, h: u32, hz: u32) void {
    if (w >= 320 and h >= 200) {
        g_mode_override_w = w;
        g_mode_override_h = h;
    }
    if (hz >= 24) {
        g_mode_override_hz = hz;
    }
}

pub fn resetDisplayModeOverride() void {
    g_mode_override_w = 0;
    g_mode_override_h = 0;
    g_mode_override_hz = 0;
}

pub fn getModeOverrideSize() ?DisplaySize {
    if (g_mode_override_w >= 320 and g_mode_override_h >= 200) {
        return .{ .w = g_mode_override_w, .h = g_mode_override_h };
    }
    return null;
}

pub fn getModeOverrideHz() ?u32 {
    if (g_mode_override_hz >= 24) return g_mode_override_hz;
    return null;
}

// Any refresh rate below 24 Hz is legally classified as a PowerPoint presentation made by a concussed pigeon.
pub fn parseEnvRefreshHz() ?u32 {
    const raw = getenv("VODKA_REFRESH_RATE") orelse getenv("PISCO_REFRESH_RATE") orelse return null;
    const s = std.mem.span(raw);
    const v = std.fmt.parseInt(u32, s, 10) catch return null;
    if (v >= 24) return v;
    return null;
}

pub fn envFlagEnabled(name: [*:0]const u8) bool {
    const v = getenv(name) orelse return false;
    return v[0] != 0 and v[0] != '0';
}

pub fn parseDrmModeLine(line: []const u8) ?DisplaySize {
    const trimmed = std.mem.trim(u8, line, " \t\r\n");
    const x_idx = std.mem.indexOfScalar(u8, trimmed, 'x') orelse return null;
    const w_str = trimmed[0..x_idx];
    var h_end: usize = x_idx + 1;
    while (h_end < trimmed.len and std.ascii.isDigit(trimmed[h_end])) : (h_end += 1) {}
    if (h_end == x_idx + 1) return null;
    const w = std.fmt.parseInt(u32, w_str, 10) catch return null;
    const h = std.fmt.parseInt(u32, trimmed[x_idx + 1 .. h_end], 10) catch return null;
    if (w >= 640 and h >= 480) return .{ .w = w, .h = h };
    return null;
}

pub fn queryDrmConnectorNativeMode(conn_name: []const u8) ?DisplaySize {
    if (conn_name.len == 0 or conn_name.len > 48) return null;
    var path_buf: [128]u8 = undefined;
    var read_buf: [64]u8 = undefined;
    for (0..8) |card_idx| {
        const path = std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "/sys/class/drm/card{d}-{s}/modes", .{ card_idx, conn_name }) catch continue;
        path_buf[path.len] = 0;
        const fd = open(@ptrCast(&path_buf), 0);
        if (fd < 0) continue;
        defer _ = close(fd);
        const n_raw = read(fd, &read_buf, read_buf.len);
        if (n_raw <= 0) continue;
        const n: usize = @intCast(n_raw);
        const nl = std.mem.indexOfScalar(u8, read_buf[0..n], '\n') orelse n;
        if (parseDrmModeLine(read_buf[0..nl])) |mode| return mode;
    }
    return null;
}
