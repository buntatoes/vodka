// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 powershell.exe (PowerShell CLI).
// Supports -Command/-c, -File/-f, -Version, -NoProfile, -NonInteractive, -NoLogo,
// -ExecutionPolicy, -EncodedCommand, and built-in cmdlets/expressions/pipelines.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var g_script_buf: [65536]u8 = undefined;
var g_file_buf: [65536]u8 = undefined;
var g_pipe_buf: [65536]u8 = undefined;
var g_pipe_len: usize = 0;
var g_decoded_buf: [16384]u8 = undefined;
var g_cmd_buf: [16384]u8 = undefined;

fn printUsage() void {
    rt.println("Windows PowerShell");
    rt.println("Copyright (C) Microsoft Corporation. All rights reserved.");
    rt.println("");
    rt.println("Usage: powershell [options] [-Command <cmd> | -File <path>]");
    rt.println("");
    rt.println("Options:");
    rt.println("  -Command, -c <cmd>         Execute the specified commands");
    rt.println("  -File, -f <path>           Run the specified PowerShell script file");
    rt.println("  -EncodedCommand, -e <b64>  Execute a Base64-encoded UTF-16LE command");
    rt.println("  -Version, -v               Display PowerShell version information");
    rt.println("  -NoProfile, -nop           Do not load the PowerShell profile");
    rt.println("  -NonInteractive, -noni     Do not present an interactive prompt");
    rt.println("  -NoLogo, -nol              Hide the copyright banner at startup");
    rt.println("  -ExecutionPolicy, -ep <p>  Set execution policy for the session");
    rt.println("  -WindowStyle, -w <style>   Set window style (Normal, Hidden, etc.)");
    rt.println("  -Help, -?, /?, --help      Display this help message");
}

fn printBanner() void {
    rt.println("Windows PowerShell");
    rt.println("Copyright (C) Microsoft Corporation. All rights reserved.");
    rt.println("");
}

fn outAppend(to_pipe: bool, s: []const u8) void {
    if (!to_pipe) {
        rt.print(s);
        return;
    }
    const avail = g_pipe_buf.len - g_pipe_len;
    const n = @min(s.len, avail);
    if (n > 0) {
        @memcpy(g_pipe_buf[g_pipe_len .. g_pipe_len + n], s[0..n]);
        g_pipe_len += n;
    }
}

fn outAppendLn(to_pipe: bool, s: []const u8) void {
    outAppend(to_pipe, s);
    outAppend(to_pipe, "\r\n");
}

fn trimWs(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

fn stripQuotes(s: []const u8) []const u8 {
    const t = trimWs(s);
    if (t.len >= 2) {
        if ((t[0] == '"' and t[t.len - 1] == '"') or (t[0] == '\'' and t[t.len - 1] == '\'')) {
            return t[1 .. t.len - 1];
        }
    }
    return t;
}

fn evalArithmetic(expr: []const u8) ?i64 {
    const t = trimWs(expr);
    if (t.len == 0) return null;
    if (std.fmt.parseInt(i64, t, 10)) |v| {
        return v;
    } else |_| {}

    // Scan for binary operator (+, -, *, /, %)
    var i: usize = 1;
    while (i + 1 < t.len) : (i += 1) {
        const ch = t[i];
        if (ch == '+' or ch == '-' or ch == '*' or ch == '/' or ch == '%') {
            const lhs = trimWs(t[0..i]);
            const rhs = trimWs(t[i + 1 ..]);
            const a = std.fmt.parseInt(i64, lhs, 10) catch continue;
            const b = std.fmt.parseInt(i64, rhs, 10) catch continue;
            return switch (ch) {
                '+' => a +% b,
                '-' => a -% b,
                '*' => a *% b,
                '/' => if (b != 0) @divTrunc(a, b) else null,
                '%' => if (b != 0) @rem(a, b) else null,
                else => null,
            };
        }
    }
    return null;
}

fn cmdGetLocation(to_pipe: bool) void {
    var cwd: [512]u8 = @splat(0);
    const len = rt.GetCurrentDirectoryA(cwd.len, &cwd);
    const path = if (len > 0 and len < cwd.len) cwd[0..len] else "C:\\";
    outAppendLn(to_pipe, "");
    outAppendLn(to_pipe, "Path");
    outAppendLn(to_pipe, "----");
    outAppendLn(to_pipe, path);
    outAppendLn(to_pipe, "");
}

fn cmdGetChildItem(arg: []const u8, to_pipe: bool) void {
    const raw = stripQuotes(arg);
    var dir_buf: [512]u8 = @splat(0);
    var dir_len: usize = 0;
    if (raw.len == 0) {
        dir_len = rt.GetCurrentDirectoryA(dir_buf.len, &dir_buf);
        if (dir_len == 0) {
            dir_buf[0] = '.';
            dir_len = 1;
        }
    } else {
        dir_len = @min(raw.len, 480);
        @memcpy(dir_buf[0..dir_len], raw[0..dir_len]);
    }
    const dir_slice = dir_buf[0..dir_len];

    var pat_buf: [520]u8 = @splat(0);
    var pat_len: usize = 0;
    if (std.mem.indexOfAny(u8, dir_slice, "*?") != null) {
        pat_len = @min(dir_slice.len, pat_buf.len - 1);
        @memcpy(pat_buf[0..pat_len], dir_slice[0..pat_len]);
    } else {
        const s = std.fmt.bufPrint(&pat_buf, "{s}\\*", .{dir_slice}) catch return;
        pat_len = s.len;
    }
    pat_buf[pat_len] = 0;

    outAppendLn(to_pipe, "");
    outAppend(to_pipe, "    Directory: ");
    outAppendLn(to_pipe, dir_slice);
    outAppendLn(to_pipe, "");
    outAppendLn(to_pipe, "Mode                 LastWriteTime         Length Name");
    outAppendLn(to_pipe, "----                 -------------         ------ ----");

    var fd: rt.Win32FindDataA = std.mem.zeroes(rt.Win32FindDataA);
    const h = rt.FindFirstFileA(@ptrCast(&pat_buf), &fd);
    if (h == rt.INVALID_HANDLE_VALUE) return;
    defer _ = rt.FindClose(h);

    while (true) {
        const name = std.mem.sliceTo(&fd.cFileName, 0);
        if (!std.mem.eql(u8, name, ".") and !std.mem.eql(u8, name, "..")) {
            const is_dir = (fd.dwFileAttributes & rt.FILE_ATTRIBUTE_DIRECTORY) != 0;
            const size: u64 = (@as(u64, fd.nFileSizeHigh) << 32) | @as(u64, fd.nFileSizeLow);
            var line_buf: [512]u8 = undefined;
            const line = if (is_dir)
                std.fmt.bufPrint(&line_buf, "d-----         1/1/2026  12:00 AM                 {s}", .{name}) catch ""
            else
                std.fmt.bufPrint(&line_buf, "-a----         1/1/2026  12:00 AM {d:>14} {s}", .{ size, name }) catch "";
            outAppendLn(to_pipe, line);
        }
        if (rt.FindNextFileA(h, &fd) == 0) break;
    }
    outAppendLn(to_pipe, "");
}

fn cmdGetContent(arg: []const u8, to_pipe: bool) u32 {
    const path = stripQuotes(arg);
    if (path.len == 0) {
        rt.eprintln("Get-Content : Cannot bind argument to parameter 'Path' because it is empty.");
        return 1;
    }
    const data = rt.readFileInto(path, &g_file_buf) orelse {
        rt.eprint("Get-Content : Cannot find path '");
        rt.eprint(path);
        rt.eprintln("' because it does not exist.");
        return 1;
    };
    outAppend(to_pipe, data);
    if (data.len > 0 and data[data.len - 1] != '\n') outAppend(to_pipe, "\r\n");
    return 0;
}

fn cmdTestPath(arg: []const u8, to_pipe: bool) void {
    const path = stripQuotes(arg);
    if (path.len > 0 and rt.fileExists(path)) {
        outAppendLn(to_pipe, "True");
    } else {
        outAppendLn(to_pipe, "False");
    }
}

fn cmdGetHost(to_pipe: bool) void {
    outAppendLn(to_pipe, "");
    outAppendLn(to_pipe, "Name             : ConsoleHost");
    outAppendLn(to_pipe, "Version          : 5.1.19041.1");
    outAppendLn(to_pipe, "InstanceId       : 8d6a9f0c-2c1b-4e9d-9f41-0a3b7c2d1e50");
    outAppendLn(to_pipe, "UI               : System.Management.Automation.Internal.Host.InternalHostUserInterface");
    outAppendLn(to_pipe, "CurrentCulture   : en-US");
    outAppendLn(to_pipe, "CurrentUICulture : en-US");
    outAppendLn(to_pipe, "IsRunspacePushed : False");
    outAppendLn(to_pipe, "");
}

fn cmdPSVersionTable(to_pipe: bool) void {
    outAppendLn(to_pipe, "");
    outAppendLn(to_pipe, "Name                           Value");
    outAppendLn(to_pipe, "----                           -----");
    outAppendLn(to_pipe, "PSVersion                      5.1.19041.1");
    outAppendLn(to_pipe, "PSEdition                      Desktop");
    outAppendLn(to_pipe, "PSCompatibleVersions           {1.0, 2.0, 3.0, 4.0...}");
    outAppendLn(to_pipe, "BuildVersion                   10.0.19041.1");
    outAppendLn(to_pipe, "CLRVersion                     4.0.30319.42000");
    outAppendLn(to_pipe, "WSManStackVersion              3.0");
    outAppendLn(to_pipe, "PSRemotingProtocolVersion      2.3");
    outAppendLn(to_pipe, "SerializationVersion           1.1.0.1");
    outAppendLn(to_pipe, "");
}

fn cmdGetProcess(filter: []const u8, to_pipe: bool) void {
    const f = stripQuotes(filter);
    const pid = rt.GetCurrentProcessId();
    outAppendLn(to_pipe, "");
    outAppendLn(to_pipe, "Handles  NPM(K)    PM(K)      WS(K)     CPU(s)     Id  SI ProcessName");
    outAppendLn(to_pipe, "-------  ------    -----      -----     ------     --  -- -----------");

    const Entry = struct { handles: u32, pm: u32, ws: u32, id: u32, name: []const u8 };
    const entries = [_]Entry{
        .{ .handles = 128, .pm = 140, .ws = 2048, .id = 4, .name = "System" },
        .{ .handles = 214, .pm = 4200, .ws = 9600, .id = 380, .name = "services" },
        .{ .handles = 310, .pm = 6120, .ws = 14200, .id = 512, .name = "svchost" },
        .{ .handles = 185, .pm = 3840, .ws = 11200, .id = 640, .name = "explorer" },
        .{ .handles = 240, .pm = 18400, .ws = 32768, .id = pid, .name = "powershell" },
    };

    var line_buf: [160]u8 = undefined;
    for (entries) |e| {
        if (f.len > 0 and !rt.containsIgnoreCase(e.name, f)) continue;
        const line = std.fmt.bufPrint(&line_buf, "{d:>7}      12 {d:>8} {d:>10}       0.12 {d:>6}   1 {s}", .{
            e.handles, e.pm, e.ws, e.id, e.name,
        }) catch continue;
        outAppendLn(to_pipe, line);
    }
    outAppendLn(to_pipe, "");
}

fn cmdGetService(filter: []const u8, to_pipe: bool) void {
    const f = stripQuotes(filter);
    outAppendLn(to_pipe, "");
    outAppendLn(to_pipe, "Status   Name               DisplayName");
    outAppendLn(to_pipe, "------   ----               -----------");

    const Svc = struct { status: []const u8, name: []const u8, display: []const u8 };
    const services = [_]Svc{
        .{ .status = "Running", .name = "Dhcp", .display = "DHCP Client" },
        .{ .status = "Running", .name = "Dnscache", .display = "DNS Client" },
        .{ .status = "Running", .name = "EventLog", .display = "Windows Event Log" },
        .{ .status = "Running", .name = "MpsSvc", .display = "Windows Defender Firewall" },
        .{ .status = "Running", .name = "PlugPlay", .display = "Plug and Play" },
        .{ .status = "Running", .name = "RpcSs", .display = "Remote Procedure Call (RPC)" },
        .{ .status = "Running", .name = "Schedule", .display = "Task Scheduler" },
        .{ .status = "Stopped", .name = "Spooler", .display = "Print Spooler" },
        .{ .status = "Running", .name = "Winmgmt", .display = "Windows Management Instrumentation" },
    };

    var line_buf: [160]u8 = undefined;
    for (services) |s| {
        if (f.len > 0 and !rt.containsIgnoreCase(s.name, f) and !rt.containsIgnoreCase(s.display, f)) continue;
        const line = std.fmt.bufPrint(&line_buf, "{s:<8} {s:<18} {s}", .{ s.status, s.name, s.display }) catch continue;
        outAppendLn(to_pipe, line);
    }
    outAppendLn(to_pipe, "");
}

fn applyPipeFilter(stage: []const u8, input: []const u8, to_pipe: bool) void {
    const t = trimWs(stage);
    if (rt.startsWithIgnoreCase(t, "Measure-Object") or rt.startsWithIgnoreCase(t, "measure")) {
        var lines: usize = 0;
        var words: usize = 0;
        var chars: usize = input.len;
        var in_word = false;
        for (input) |c| {
            if (c == '\n') lines += 1;
            if (c == ' ' or c == '\t' or c == '\r' or c == '\n') {
                in_word = false;
            } else if (!in_word) {
                in_word = true;
                words += 1;
            }
        }
        if (input.len > 0 and input[input.len - 1] != '\n') lines += 1;
        var buf: [160]u8 = undefined;
        outAppendLn(to_pipe, "");
        outAppendLn(to_pipe, "Lines Words Characters Property");
        outAppendLn(to_pipe, "----- ----- ---------- --------");
        const row = std.fmt.bufPrint(&buf, "{d:>5} {d:>5} {d:>10}", .{ lines, words, chars }) catch "";
        outAppendLn(to_pipe, row);
        outAppendLn(to_pipe, "");
        _ = &chars;
        return;
    }

    if (rt.startsWithIgnoreCase(t, "Select-Object") or rt.startsWithIgnoreCase(t, "select")) {
        var limit: usize = std.math.maxInt(usize);
        var tok_it = std.mem.tokenizeAny(u8, t, " \t");
        _ = tok_it.next();
        while (tok_it.next()) |tok| {
            if (rt.eqlIgnoreCase(tok, "-First")) {
                if (tok_it.next()) |num_s| {
                    if (rt.parseU64(num_s)) |v| limit = @intCast(v);
                }
            }
        }
        var line_it = std.mem.splitScalar(u8, input, '\n');
        var emitted: usize = 0;
        while (line_it.next()) |raw_line| {
            if (emitted >= limit) break;
            const clean = std.mem.trimEnd(u8, raw_line, "\r");
            if (clean.len == 0 and emitted == 0) continue;
            outAppendLn(to_pipe, clean);
            emitted += 1;
        }
        return;
    }

    if (rt.startsWithIgnoreCase(t, "Select-String") or rt.startsWithIgnoreCase(t, "sls")) {
        var rest = t;
        if (std.mem.indexOfAny(u8, t, " \t")) |sp| {
            rest = stripQuotes(t[sp + 1 ..]);
        } else {
            rest = "";
        }
        var line_it = std.mem.splitScalar(u8, input, '\n');
        while (line_it.next()) |raw_line| {
            const clean = std.mem.trimEnd(u8, raw_line, "\r");
            if (rest.len == 0 or rt.containsIgnoreCase(clean, rest)) {
                outAppendLn(to_pipe, clean);
            }
        }
        return;
    }

    // Default pass-through (Out-String, Out-Default, Write-Output, Format-Table, etc.)
    outAppend(to_pipe, input);
}

fn evalSimpleCommand(stmt: []const u8, to_pipe: bool, exit_code: *u32, should_exit: *bool) void {
    const t = trimWs(stmt);
    if (t.len == 0 or t[0] == '#') return;

    // Split command name and arguments
    var cmd_end: usize = 0;
    while (cmd_end < t.len and t[cmd_end] != ' ' and t[cmd_end] != '\t') : (cmd_end += 1) {}
    const cmd = t[0..cmd_end];
    const rest = trimWs(t[cmd_end..]);

    if (rt.eqlIgnoreCase(cmd, "exit")) {
        if (rest.len > 0) {
            if (rt.parseU64(rest)) |v| exit_code.* = @intCast(v);
        }
        should_exit.* = true;
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Write-Output") or rt.eqlIgnoreCase(cmd, "echo") or rt.eqlIgnoreCase(cmd, "write")) {
        if (evalArithmetic(rest)) |val| {
            var num_buf: [32]u8 = undefined;
            const s = std.fmt.bufPrint(&num_buf, "{d}", .{val}) catch "";
            outAppendLn(to_pipe, s);
        } else if (rt.startsWithIgnoreCase(rest, "$env:")) {
            var name_buf: [128]u8 = @splat(0);
            var val_buf: [512]u8 = @splat(0);
            const n = rt.GetEnvironmentVariableA(rt.copyZ(&name_buf, rest[5..]), &val_buf, val_buf.len);
            if (n > 0 and n < val_buf.len) outAppendLn(to_pipe, val_buf[0..n]);
        } else {
            outAppendLn(to_pipe, stripQuotes(rest));
        }
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Write-Host")) {
        var no_nl = false;
        var msg = rest;
        if (rt.startsWithIgnoreCase(msg, "-NoNewline")) {
            no_nl = true;
            msg = trimWs(msg[10..]);
        }
        const cleaned = stripQuotes(msg);
        if (no_nl) {
            outAppend(to_pipe, cleaned);
        } else {
            outAppendLn(to_pipe, cleaned);
        }
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Get-Location") or rt.eqlIgnoreCase(cmd, "pwd") or rt.eqlIgnoreCase(cmd, "gl")) {
        cmdGetLocation(to_pipe);
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Set-Location") or rt.eqlIgnoreCase(cmd, "cd") or rt.eqlIgnoreCase(cmd, "sl")) {
        const target = stripQuotes(rest);
        if (target.len > 0) {
            var pbuf: [512]u8 = @splat(0);
            if (rt.SetCurrentDirectoryA(rt.copyZ(&pbuf, target)) == 0) {
                rt.eprint("Set-Location : Cannot find path '");
                rt.eprint(target);
                rt.eprintln("'.");
                exit_code.* = 1;
            }
        }
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Get-ChildItem") or rt.eqlIgnoreCase(cmd, "ls") or rt.eqlIgnoreCase(cmd, "dir") or rt.eqlIgnoreCase(cmd, "gci")) {
        cmdGetChildItem(rest, to_pipe);
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Get-Content") or rt.eqlIgnoreCase(cmd, "cat") or rt.eqlIgnoreCase(cmd, "gc") or rt.eqlIgnoreCase(cmd, "type")) {
        const rc = cmdGetContent(rest, to_pipe);
        if (rc != 0) exit_code.* = rc;
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Test-Path")) {
        cmdTestPath(rest, to_pipe);
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Get-Host")) {
        cmdGetHost(to_pipe);
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "$PSVersionTable") or rt.startsWithIgnoreCase(t, "$PSVersionTable")) {
        if (rt.eqlIgnoreCase(t, "$PSVersionTable.PSVersion")) {
            outAppendLn(to_pipe, "Major  Minor  Build  Revision");
            outAppendLn(to_pipe, "-----  -----  -----  --------");
            outAppendLn(to_pipe, "5      1      19041  1");
        } else {
            cmdPSVersionTable(to_pipe);
        }
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Get-Process") or rt.eqlIgnoreCase(cmd, "ps") or rt.eqlIgnoreCase(cmd, "gps")) {
        cmdGetProcess(rest, to_pipe);
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Get-Service") or rt.eqlIgnoreCase(cmd, "gsv")) {
        cmdGetService(rest, to_pipe);
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Get-Date")) {
        outAppendLn(to_pipe, "Thursday, January 1, 2026 12:00:00 AM");
        return;
    }

    if (rt.startsWithIgnoreCase(t, "$env:")) {
        var name_buf: [128]u8 = @splat(0);
        var val_buf: [512]u8 = @splat(0);
        const n = rt.GetEnvironmentVariableA(rt.copyZ(&name_buf, t[5..]), &val_buf, val_buf.len);
        if (n > 0 and n < val_buf.len) outAppendLn(to_pipe, val_buf[0..n]);
        return;
    }

    if (rt.eqlIgnoreCase(cmd, "Start-Sleep") or rt.eqlIgnoreCase(cmd, "sleep")) {
        var ms: u32 = 1000;
        if (rt.startsWithIgnoreCase(rest, "-Milliseconds")) {
            if (rt.parseU64(trimWs(rest[13..]))) |v| ms = @intCast(v);
        } else if (rt.startsWithIgnoreCase(rest, "-Seconds")) {
            if (rt.parseU64(trimWs(rest[8..]))) |v| ms = @intCast(v * 1000);
        } else if (rt.parseU64(rest)) |v| {
            ms = @intCast(v * 1000);
        }
        rt.Sleep(ms);
        return;
    }

    // String literal or arithmetic expression
    if ((t[0] == '"' and t[t.len - 1] == '"') or (t[0] == '\'' and t[t.len - 1] == '\'')) {
        outAppendLn(to_pipe, t[1 .. t.len - 1]);
        return;
    }
    if (evalArithmetic(t)) |val| {
        var num_buf: [32]u8 = undefined;
        const s = std.fmt.bufPrint(&num_buf, "{d}", .{val}) catch "";
        outAppendLn(to_pipe, s);
        return;
    }

    // Fallback: try executing as external command or report cmdlet error
    const rc = rt.runChildProcess(t);
    if (rc != 0) {
        rt.eprint(cmd);
        rt.eprintln(" : The term is not recognized as the name of a cmdlet, function, script file, or operable program.");
        exit_code.* = rc;
    }
}

fn evalPipeline(pipeline: []const u8, exit_code: *u32, should_exit: *bool) void {
    const trimmed = trimWs(pipeline);
    if (trimmed.len == 0 or trimmed[0] == '#') return;

    // Split on '|' outside quotes
    var stages: [8][]const u8 = undefined;
    var stage_count: usize = 0;
    var in_sq = false;
    var in_dq = false;
    var start: usize = 0;
    for (trimmed, 0..) |c, i| {
        if (c == '\'' and !in_dq) in_sq = !in_sq else if (c == '"' and !in_sq) in_dq = !in_dq else if (c == '|' and !in_sq and !in_dq) {
            if (stage_count < stages.len) {
                stages[stage_count] = trimWs(trimmed[start..i]);
                stage_count += 1;
            }
            start = i + 1;
        }
    }
    if (stage_count < stages.len) {
        stages[stage_count] = trimWs(trimmed[start..]);
        stage_count += 1;
    }

    if (stage_count == 1) {
        evalSimpleCommand(stages[0], false, exit_code, should_exit);
        return;
    }

    g_pipe_len = 0;
    evalSimpleCommand(stages[0], true, exit_code, should_exit);
    if (should_exit.*) return;

    var stage_idx: usize = 1;
    while (stage_idx < stage_count) : (stage_idx += 1) {
        const is_last = (stage_idx + 1 == stage_count);
        var snap: [16384]u8 = undefined;
        const snap_len = @min(g_pipe_len, snap.len);
        @memcpy(snap[0..snap_len], g_pipe_buf[0..snap_len]);
        g_pipe_len = 0;
        applyPipeFilter(stages[stage_idx], snap[0..snap_len], !is_last);
    }
}

fn evalScript(script: []const u8) u32 {
    var exit_code: u32 = 0;
    var should_exit = false;

    var line_it = std.mem.splitScalar(u8, script, '\n');
    while (line_it.next()) |raw_line| {
        if (should_exit) break;
        const line = trimWs(raw_line);
        if (line.len == 0 or line[0] == '#') continue;

        // Split statements on ';' outside quotes
        var in_sq = false;
        var in_dq = false;
        var start: usize = 0;
        for (line, 0..) |c, i| {
            if (c == '\'' and !in_dq) in_sq = !in_sq else if (c == '"' and !in_sq) in_dq = !in_dq else if (c == ';' and !in_sq and !in_dq) {
                evalPipeline(line[start..i], &exit_code, &should_exit);
                if (should_exit) break;
                start = i + 1;
            }
        }
        if (!should_exit and start <= line.len) {
            evalPipeline(line[start..], &exit_code, &should_exit);
        }
    }
    return exit_code;
}

fn decodeBase64Utf16Le(b64: []const u8) ?[]const u8 {
    var raw: [16384]u8 = undefined;
    const decoder = std.base64.standard.Decoder;
    const dec_len = decoder.calcSizeForSlice(b64) catch return null;
    if (dec_len > raw.len) return null;
    decoder.decode(raw[0..dec_len], b64) catch return null;
    var out_len: usize = 0;
    var i: usize = 0;
    while (i + 1 < dec_len and out_len < g_decoded_buf.len) : (i += 2) {
        const lo = raw[i];
        const hi = raw[i + 1];
        g_decoded_buf[out_len] = if (hi == 0) lo else '?';
        out_len += 1;
    }
    return g_decoded_buf[0..out_len];
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var no_logo = false;
    var cmd_mode = false;
    var file_path: ?[]const u8 = null;
    var encoded_cmd: ?[]const u8 = null;
    var cmd_len: usize = 0;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "-Help") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        }
        if (rt.eqlIgnoreCase(arg, "-Version") or rt.eqlIgnoreCase(arg, "-v") or rt.eqlIgnoreCase(arg, "--version")) {
            rt.println("PowerShell 5.1.19041.1");
            rt.ExitProcess(0);
        }
        if (rt.eqlIgnoreCase(arg, "-NoProfile") or rt.eqlIgnoreCase(arg, "-nop")) continue;
        if (rt.eqlIgnoreCase(arg, "-NonInteractive") or rt.eqlIgnoreCase(arg, "-noni")) continue;
        if (rt.eqlIgnoreCase(arg, "-NoLogo") or rt.eqlIgnoreCase(arg, "-nol")) {
            no_logo = true;
            continue;
        }
        if (rt.eqlIgnoreCase(arg, "-NoExit") or rt.eqlIgnoreCase(arg, "-noe")) continue;
        if (rt.eqlIgnoreCase(arg, "-Sta") or rt.eqlIgnoreCase(arg, "-Mta")) continue;
        if (rt.eqlIgnoreCase(arg, "-ExecutionPolicy") or rt.eqlIgnoreCase(arg, "-ep") or
            rt.eqlIgnoreCase(arg, "-WindowStyle") or rt.eqlIgnoreCase(arg, "-w") or
            rt.eqlIgnoreCase(arg, "-InputFormat") or rt.eqlIgnoreCase(arg, "-OutputFormat"))
        {
            _ = args.next();
            continue;
        }
        if (rt.eqlIgnoreCase(arg, "-EncodedCommand") or rt.eqlIgnoreCase(arg, "-ec") or rt.eqlIgnoreCase(arg, "-e")) {
            encoded_cmd = args.next();
            break;
        }
        if (rt.eqlIgnoreCase(arg, "-File") or rt.eqlIgnoreCase(arg, "-f")) {
            file_path = args.next();
            break;
        }
        if (rt.eqlIgnoreCase(arg, "-Command") or rt.eqlIgnoreCase(arg, "-c")) {
            cmd_mode = true;
            const rest = trimWs(args.rest());
            const n = @min(rest.len, g_cmd_buf.len);
            @memcpy(g_cmd_buf[0..n], rest[0..n]);
            cmd_len = n;
            break;
        }
        // Treat first unrecognized non-option token as inline command
        cmd_mode = true;
        const n1 = @min(arg.len, g_cmd_buf.len);
        @memcpy(g_cmd_buf[0..n1], arg[0..n1]);
        cmd_len = n1;
        const rest = trimWs(args.rest());
        if (rest.len > 0 and cmd_len + 1 < g_cmd_buf.len) {
            g_cmd_buf[cmd_len] = ' ';
            cmd_len += 1;
            const n2 = @min(rest.len, g_cmd_buf.len - cmd_len);
            @memcpy(g_cmd_buf[cmd_len .. cmd_len + n2], rest[0..n2]);
            cmd_len += n2;
        }
        break;
    }

    if (encoded_cmd) |b64| {
        const decoded = decodeBase64Utf16Le(b64) orelse {
            rt.eprintln("powershell : Failed to decode Base64 -EncodedCommand.");
            rt.ExitProcess(1);
        };
        const rc = evalScript(decoded);
        rt.ExitProcess(rc);
    }

    if (file_path) |path| {
        const script = rt.readFileInto(path, &g_script_buf) orelse {
            rt.eprint("The argument '");
            rt.eprint(path);
            rt.eprintln("' to the -File parameter does not exist.");
            rt.ExitProcess(1);
        };
        const rc = evalScript(script);
        rt.ExitProcess(rc);
    }

    if (cmd_mode) {
        const rc = evalScript(stripQuotes(g_cmd_buf[0..cmd_len]));
        rt.ExitProcess(rc);
    }

    if (!no_logo) printBanner();
    rt.ExitProcess(0);
}
