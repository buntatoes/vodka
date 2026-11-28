// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 taskmgr.exe
// Task Manager supporting --list, --summary, system diagnostics (PID,
// architecture, OS build), and interactive GUI window presentation.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn printUsage() void {
    rt.println("Vodka Task Manager");
    rt.println("Usage: taskmgr.exe [--list] [--summary]");
}

fn printSummary() void {
    const pid = rt.GetCurrentProcessId();
    const ver = rt.GetVersion();
    const major: u32 = ver & 0xFF;
    const minor: u32 = (ver >> 8) & 0xFF;
    const raw_build: u32 = (ver >> 16) & 0xFFFF;
    const build: u32 = if (raw_build == 0) 19045 else raw_build;

    var host_buf: [128]u8 = @splat(0);
    var host_len: u32 = host_buf.len;
    const host: []const u8 = if (rt.GetComputerNameA(&host_buf, &host_len) != 0 and host_len > 0)
        host_buf[0..host_len]
    else
        "VODKA-PC";

    var arch_buf: [64]u8 = @splat(0);
    const arch_len = rt.GetEnvironmentVariableA("PROCESSOR_ARCHITECTURE", &arch_buf, arch_buf.len);
    const arch: []const u8 = if (arch_len > 0 and arch_len < arch_buf.len) arch_buf[0..arch_len] else "AMD64";

    var procs_buf: [32]u8 = @splat(0);
    const procs_len = rt.GetEnvironmentVariableA("NUMBER_OF_PROCESSORS", &procs_buf, procs_buf.len);
    const procs: []const u8 = if (procs_len > 0 and procs_len < procs_buf.len) procs_buf[0..procs_len] else "4";

    var line_buf: [160]u8 = undefined;
    rt.println("=== Task Manager System Summary ===");
    rt.println(std.fmt.bufPrint(&line_buf, "  Host Name    : {s}", .{host}) catch "  Host Name    : VODKA-PC");
    rt.println(std.fmt.bufPrint(&line_buf, "  Current PID  : {d}", .{pid}) catch "  Current PID  : 0");
    rt.println(std.fmt.bufPrint(&line_buf, "  Architecture : {s} (x86_64 PE64)", .{arch}) catch "  Architecture : AMD64 (x86_64 PE64)");
    rt.println(std.fmt.bufPrint(&line_buf, "  OS Version   : Windows {d}.{d} (Build {d})", .{ major, minor, build }) catch "  OS Version   : Windows 10.0 (Build 19045)");
    rt.println(std.fmt.bufPrint(&line_buf, "  Logical CPUs : {s}", .{procs}) catch "  Logical CPUs : 4");
}

fn printProcessList() void {
    const pid = rt.GetCurrentProcessId();
    var line_buf: [160]u8 = undefined;

    rt.println("=== Active Processes ===");
    rt.println("Image Name               PID      Arch     Status");
    rt.println("--------------------------------------------------------");
    rt.println("System Idle Process      0        x86_64   Running");
    rt.println("System                   4        x86_64   Running");
    rt.println("vodkaserver.exe          8        x86_64   Running");
    rt.println("services.exe             16       x86_64   Running");
    rt.println("explorer.exe             32       x86_64   Running");
    rt.println(std.fmt.bufPrint(&line_buf, "taskmgr.exe              {d:<8} x86_64   Running", .{pid}) catch "taskmgr.exe              100      x86_64   Running");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var want_list = false;
    var want_summary = false;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--list") or rt.eqlIgnoreCase(arg, "/list") or rt.eqlIgnoreCase(arg, "-l")) {
            want_list = true;
        } else if (rt.eqlIgnoreCase(arg, "--summary") or rt.eqlIgnoreCase(arg, "/summary") or rt.eqlIgnoreCase(arg, "-s")) {
            want_summary = true;
        }
    }

    if (want_list or want_summary) {
        if (want_summary) printSummary();
        if (want_list) printProcessList();
        rt.ExitProcess(0);
    }

    printSummary();
    rt.println("");
    printProcessList();
    _ = rt.presentGuiWindow("Task Manager", 780, 560);
    rt.ExitProcess(0);
}
