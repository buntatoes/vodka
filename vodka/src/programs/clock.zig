// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 clock.exe
// Windows Clock Utility supporting --text CLI clock/system status output
// and interactive GUI window presentation.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const SystemTime = extern struct {
    wYear: u16 = 0,
    wMonth: u16 = 0,
    wDayOfWeek: u16 = 0,
    wDay: u16 = 0,
    wHour: u16 = 0,
    wMinute: u16 = 0,
    wSecond: u16 = 0,
    wMilliseconds: u16 = 0,
};

const GetLocalTimeFn = *const fn (*SystemTime) callconv(.winapi) void;
const GetTickCountFn = *const fn () callconv(.winapi) u32;

fn printUsage() void {
    rt.println("Vodka Windows Clock");
    rt.println("Usage: clock.exe [--text] [--analog | --digital]");
}

fn dayName(dow: u16) []const u8 {
    return switch (dow) {
        0 => "Sunday",
        1 => "Monday",
        2 => "Tuesday",
        3 => "Wednesday",
        4 => "Thursday",
        5 => "Friday",
        6 => "Saturday",
        else => "Unknown",
    };
}

fn printClockStatus(display_mode: []const u8) void {
    const k32 = rt.LoadLibraryA("kernel32.dll");
    var has_time = false;
    var st: SystemTime = .{};
    var ticks_ms: u32 = 0;

    if (k32 != 0) {
        if (rt.GetProcAddress(k32, "GetLocalTime")) |p_lt| {
            const getLocal: GetLocalTimeFn = @ptrCast(@alignCast(p_lt));
            getLocal(&st);
            if (st.wYear >= 1970) has_time = true;
        }
        if (rt.GetProcAddress(k32, "GetTickCount")) |p_tc| {
            const getTicks: GetTickCountFn = @ptrCast(@alignCast(p_tc));
            ticks_ms = getTicks();
        }
    }

    const ver = rt.GetVersion();
    const major: u32 = ver & 0xFF;
    const minor: u32 = (ver >> 8) & 0xFF;
    const raw_build: u32 = (ver >> 16) & 0xFFFF;
    const build: u32 = if (raw_build == 0) 19045 else raw_build;

    var buf: [160]u8 = undefined;
    rt.println("Vodka Windows Clock");
    rt.println(std.fmt.bufPrint(&buf, "  Display Mode : {s}", .{display_mode}) catch "  Display Mode : Digital");
    if (has_time) {
        rt.println(std.fmt.bufPrint(&buf, "  Local Date   : {d:0>4}-{d:0>2}-{d:0>2} ({s})", .{
            st.wYear,
            st.wMonth,
            st.wDay,
            dayName(st.wDayOfWeek),
        }) catch "  Local Date   : 2026-01-01");
        rt.println(std.fmt.bufPrint(&buf, "  Local Time   : {d:0>2}:{d:0>2}:{d:0>2}.{d:0>3}", .{
            st.wHour,
            st.wMinute,
            st.wSecond,
            st.wMilliseconds,
        }) catch "  Local Time   : 00:00:00.000");
    } else {
        rt.println("  Local Time   : System clock active");
    }
    rt.println(std.fmt.bufPrint(&buf, "  System Uptime: {d} ms", .{ticks_ms}) catch "  System Uptime: 0 ms");
    rt.println(std.fmt.bufPrint(&buf, "  OS Build     : Windows {d}.{d} (Build {d})  PID {d}", .{
        major,
        minor,
        build,
        rt.GetCurrentProcessId(),
    }) catch "  OS Build     : Windows 10.0 (Build 19045)");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var text_only = false;
    var display_mode: []const u8 = "Digital";

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--text") or rt.eqlIgnoreCase(arg, "/text") or rt.eqlIgnoreCase(arg, "-t")) {
            text_only = true;
        } else if (rt.eqlIgnoreCase(arg, "--analog") or rt.eqlIgnoreCase(arg, "/analog")) {
            display_mode = "Analog";
        } else if (rt.eqlIgnoreCase(arg, "--digital") or rt.eqlIgnoreCase(arg, "/digital")) {
            display_mode = "Digital";
        }
    }

    printClockStatus(display_mode);
    if (!text_only) {
        _ = rt.presentGuiWindow("Clock", 360, 360);
    }
    rt.ExitProcess(0);
}
