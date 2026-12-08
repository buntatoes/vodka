// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Time Zone Display Name Resource Table (tzres.dll) for Vodka.
// Provides localized display names and standard UTC offsets for Windows time zones.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const TzEntry = struct {
    res_id: u32,
    bias_minutes: i32,
    display_name: [*:0]const u8,
};

const g_timezones = [_]TzEntry{
    .{ .res_id = 2, .bias_minutes = 0, .display_name = "(UTC) Coordinated Universal Time" },
    .{ .res_id = 110, .bias_minutes = -300, .display_name = "(UTC-05:00) Eastern Time (US & Canada)" },
    .{ .res_id = 160, .bias_minutes = -360, .display_name = "(UTC-06:00) Central Time (US & Canada)" },
    .{ .res_id = 190, .bias_minutes = -420, .display_name = "(UTC-07:00) Mountain Time (US & Canada)" },
    .{ .res_id = 210, .bias_minutes = -480, .display_name = "(UTC-08:00) Pacific Time (US & Canada)" },
    .{ .res_id = 230, .bias_minutes = -540, .display_name = "(UTC-09:00) Alaska" },
    .{ .res_id = 240, .bias_minutes = -600, .display_name = "(UTC-10:00) Hawaii" },
    .{ .res_id = 100, .bias_minutes = -240, .display_name = "(UTC-04:00) Atlantic Time (Canada)" },
    .{ .res_id = 90, .bias_minutes = -210, .display_name = "(UTC-03:30) Newfoundland" },
    .{ .res_id = 80, .bias_minutes = -180, .display_name = "(UTC-03:00) Brasilia" },
    .{ .res_id = 70, .bias_minutes = -180, .display_name = "(UTC-03:00) City of Buenos Aires" },
    .{ .res_id = 260, .bias_minutes = 0, .display_name = "(UTC+00:00) Dublin, Edinburgh, Lisbon, London" },
    .{ .res_id = 320, .bias_minutes = 60, .display_name = "(UTC+01:00) Amsterdam, Berlin, Bern, Rome, Stockholm, Vienna" },
    .{ .res_id = 330, .bias_minutes = 60, .display_name = "(UTC+01:00) Brussels, Copenhagen, Madrid, Paris" },
    .{ .res_id = 350, .bias_minutes = 120, .display_name = "(UTC+02:00) Athens, Bucharest" },
    .{ .res_id = 360, .bias_minutes = 120, .display_name = "(UTC+02:00) Harare, Pretoria" },
    .{ .res_id = 380, .bias_minutes = 180, .display_name = "(UTC+03:00) Moscow, St. Petersburg" },
    .{ .res_id = 400, .bias_minutes = 240, .display_name = "(UTC+04:00) Abu Dhabi, Muscat" },
    .{ .res_id = 420, .bias_minutes = 330, .display_name = "(UTC+05:30) Chennai, Kolkata, Mumbai, New Delhi" },
    .{ .res_id = 440, .bias_minutes = 480, .display_name = "(UTC+08:00) Beijing, Chongqing, Hong Kong, Urumqi" },
    .{ .res_id = 445, .bias_minutes = 480, .display_name = "(UTC+08:00) Kuala Lumpur, Singapore" },
    .{ .res_id = 450, .bias_minutes = 540, .display_name = "(UTC+09:00) Osaka, Sapporo, Tokyo" },
    .{ .res_id = 460, .bias_minutes = 540, .display_name = "(UTC+09:00) Seoul" },
    .{ .res_id = 510, .bias_minutes = 570, .display_name = "(UTC+09:30) Adelaide" },
    .{ .res_id = 520, .bias_minutes = 600, .display_name = "(UTC+10:00) Canberra, Melbourne, Sydney" },
    .{ .res_id = 560, .bias_minutes = 720, .display_name = "(UTC+12:00) Auckland, Wellington" },
};

const g_unknown_tz: [*:0]const u8 = "(UTC) Unknown Time Zone";

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

/// Looks up a time zone display name by either Windows resource ID (e.g. 2, 110, 450)
/// or zero-based table index (0 .. VodkaTzCount() - 1).
pub export fn VodkaTzDisplayName(id: u32) callconv(abi.win_cc) [*:0]const u8 {
    for (g_timezones) |entry| {
        if (entry.res_id == id) return entry.display_name;
    }
    if (id < g_timezones.len) return g_timezones[id].display_name;
    return g_unknown_tz;
}

pub export fn VodkaTzBiasMinutes(id: u32) callconv(abi.win_cc) i32 {
    for (g_timezones) |entry| {
        if (entry.res_id == id) return entry.bias_minutes;
    }
    if (id < g_timezones.len) return g_timezones[id].bias_minutes;
    return 0;
}

pub export fn VodkaTzCount() callconv(abi.win_cc) u32 {
    return g_timezones.len;
}

test "tzres resource lookup by Windows ID and sequential index" {
    try std.testing.expect(VodkaTzCount() >= 20);
    try std.testing.expectEqualStrings("(UTC) Coordinated Universal Time", std.mem.span(VodkaTzDisplayName(2)));
    try std.testing.expectEqualStrings("(UTC-05:00) Eastern Time (US & Canada)", std.mem.span(VodkaTzDisplayName(110)));
    try std.testing.expectEqualStrings("(UTC-08:00) Pacific Time (US & Canada)", std.mem.span(VodkaTzDisplayName(210)));
    try std.testing.expectEqualStrings("(UTC+09:00) Osaka, Sapporo, Tokyo", std.mem.span(VodkaTzDisplayName(450)));
    try std.testing.expectEqualStrings("(UTC+10:00) Canberra, Melbourne, Sydney", std.mem.span(VodkaTzDisplayName(520)));
    try std.testing.expectEqual(@as(i32, 540), VodkaTzBiasMinutes(450));
    try std.testing.expectEqual(@as(i32, -300), VodkaTzBiasMinutes(110));
    try std.testing.expectEqualStrings("(UTC) Unknown Time Zone", std.mem.span(VodkaTzDisplayName(99999)));
}
