// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 cscript.exe (Windows Script Host Console Runner).
// Supports //B, //I, //Nologo, //Logo, //T:n, //E:vbscript|jscript, //H:cscript|wscript.
// Evaluates .vbs and .js scripts including WScript.Echo, MsgBox, WScript.Quit, WScript.Sleep.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var g_script_buf: [65536]u8 = undefined;

const VarEntry = struct {
    name: [64]u8 = @splat(0),
    name_len: usize = 0,
    val: [256]u8 = @splat(0),
    val_len: usize = 0,
};

var g_vars: [32]VarEntry = @splat(.{});
var g_var_count: usize = 0;

const ScriptState = struct {
    engine_js: bool = false,
    batch_mode: bool = false,
    script_name: []const u8 = "",
    script_args: [16][]const u8 = undefined,
    script_arg_count: usize = 0,
    exit_code: u32 = 0,
    should_quit: bool = false,
};

fn printBanner() void {
    rt.println("Microsoft (R) Windows Script Host Version 5.812");
    rt.println("Copyright (C) Microsoft Corporation. All rights reserved.");
    rt.println("");
}

fn printUsage() void {
    printBanner();
    rt.println("Usage: CScript scriptname.extension [option...] [arguments...]");
    rt.println("");
    rt.println("Options:");
    rt.println(" //B         Batch mode: Suppresses script errors and prompts from displaying");
    rt.println(" //I         Interactive mode (default, opposite of //B)");
    rt.println(" //E:engine  Use engine for executing script (vbscript or jscript)");
    rt.println(" //H:CScript Changes the default script host to CScript.exe");
    rt.println(" //H:WScript Changes the default script host to WScript.exe");
    rt.println(" //Logo      Display logo (default)");
    rt.println(" //Nologo    Prevent logo display: No banner will be shown at execution time");
    rt.println(" //T:nn      Time out in seconds: Maximum time a script is permitted to run");
    rt.println(" //?         Show usage");
}

fn trimWs(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

fn setVar(name: []const u8, val: []const u8) void {
    const clean = trimWs(name);
    if (clean.len == 0) return;
    for (g_vars[0..g_var_count]) |*v| {
        if (rt.eqlIgnoreCase(v.name[0..v.name_len], clean)) {
            const n = @min(val.len, v.val.len);
            @memcpy(v.val[0..n], val[0..n]);
            v.val_len = n;
            return;
        }
    }
    if (g_var_count < g_vars.len) {
        var entry = &g_vars[g_var_count];
        const nn = @min(clean.len, entry.name.len);
        @memcpy(entry.name[0..nn], clean[0..nn]);
        entry.name_len = nn;
        const vn = @min(val.len, entry.val.len);
        @memcpy(entry.val[0..vn], val[0..vn]);
        entry.val_len = vn;
        g_var_count += 1;
    }
}

fn getVar(name: []const u8) ?[]const u8 {
    const clean = trimWs(name);
    for (g_vars[0..g_var_count]) |*v| {
        if (rt.eqlIgnoreCase(v.name[0..v.name_len], clean)) {
            return v.val[0..v.val_len];
        }
    }
    return null;
}

fn evalAtom(atom: []const u8, state: *const ScriptState, out: []u8) []const u8 {
    const t = trimWs(atom);
    if (t.len == 0) return "";
    if (t.len >= 2 and ((t[0] == '"' and t[t.len - 1] == '"') or (t[0] == '\'' and t[t.len - 1] == '\''))) {
        const inner = t[1 .. t.len - 1];
        const n = @min(inner.len, out.len);
        @memcpy(out[0..n], inner[0..n]);
        return out[0..n];
    }
    if (rt.eqlIgnoreCase(t, "WScript.ScriptName") or rt.eqlIgnoreCase(t, "WScript.ScriptFullName")) {
        const n = @min(state.script_name.len, out.len);
        @memcpy(out[0..n], state.script_name[0..n]);
        return out[0..n];
    }
    if (rt.eqlIgnoreCase(t, "WScript.Arguments.Count") or rt.eqlIgnoreCase(t, "WScript.Arguments.Length")) {
        return std.fmt.bufPrint(out, "{d}", .{state.script_arg_count}) catch "0";
    }
    if (rt.startsWithIgnoreCase(t, "WScript.Arguments(") and t[t.len - 1] == ')') {
        const idx_s = trimWs(t[18 .. t.len - 1]);
        if (rt.parseU64(idx_s)) |idx| {
            if (idx < state.script_arg_count) {
                const a = state.script_args[@intCast(idx)];
                const n = @min(a.len, out.len);
                @memcpy(out[0..n], a[0..n]);
                return out[0..n];
            }
        }
        return "";
    }
    if (rt.eqlIgnoreCase(t, "vbCrLf") or rt.eqlIgnoreCase(t, "vbNewLine")) {
        const s = "\r\n";
        @memcpy(out[0..s.len], s);
        return out[0..s.len];
    }
    if (getVar(t)) |v| {
        const n = @min(v.len, out.len);
        @memcpy(out[0..n], v[0..n]);
        return out[0..n];
    }
    const n = @min(t.len, out.len);
    @memcpy(out[0..n], t[0..n]);
    return out[0..n];
}

fn evalExpr(expr: []const u8, state: *const ScriptState, out: []u8) []const u8 {
    var t = trimWs(expr);
    if (t.len >= 2 and t[0] == '(' and t[t.len - 1] == ')') {
        t = trimWs(t[1 .. t.len - 1]);
    }
    const sep: u8 = if (state.engine_js) '+' else '&';
    var out_len: usize = 0;
    var in_dq = false;
    var in_sq = false;
    var start: usize = 0;
    var part_buf: [512]u8 = undefined;

    var i: usize = 0;
    while (i <= t.len) : (i += 1) {
        const at_end = (i == t.len);
        const ch: u8 = if (at_end) 0 else t[i];
        if (!at_end) {
            if (ch == '"' and !in_sq) in_dq = !in_dq else if (ch == '\'' and !in_dq) in_sq = !in_sq;
        }
        if (at_end or (ch == sep and !in_dq and !in_sq)) {
            const part = evalAtom(t[start..i], state, &part_buf);
            const avail = out.len - out_len;
            const n = @min(part.len, avail);
            if (n > 0) {
                @memcpy(out[out_len .. out_len + n], part[0..n]);
                out_len += n;
            }
            start = i + 1;
        }
    }
    return out[0..out_len];
}

fn extractCallArg(line: []const u8, prefix_len: usize) []const u8 {
    var rest = trimWs(line[prefix_len..]);
    if (rest.len > 0 and rest[rest.len - 1] == ';') rest = trimWs(rest[0 .. rest.len - 1]);
    if (rest.len >= 2 and rest[0] == '(' and rest[rest.len - 1] == ')') {
        return trimWs(rest[1 .. rest.len - 1]);
    }
    return rest;
}

fn evalLine(raw_line: []const u8, state: *ScriptState) void {
    var line = trimWs(raw_line);
    if (line.len == 0) return;

    // Strip trailing semicolon in JS mode
    if (state.engine_js and line[line.len - 1] == ';') {
        line = trimWs(line[0 .. line.len - 1]);
    }
    if (line.len == 0) return;

    // Comments
    if (state.engine_js) {
        if (std.mem.startsWith(u8, line, "//") or std.mem.startsWith(u8, line, "/*")) return;
    } else {
        if (line[0] == '\'' or rt.startsWithIgnoreCase(line, "REM ")) return;
    }

    // Dim / Option Explicit
    if (rt.startsWithIgnoreCase(line, "Option ") or rt.startsWithIgnoreCase(line, "Dim ")) {
        if (std.mem.indexOfScalar(u8, line, '=') == null) return;
    }

    var eval_buf: [1024]u8 = undefined;

    if (rt.startsWithIgnoreCase(line, "WScript.Echo")) {
        const arg = extractCallArg(line, 12);
        const text = evalExpr(arg, state, &eval_buf);
        rt.println(text);
        return;
    }

    if (rt.startsWithIgnoreCase(line, "WScript.StdOut.WriteLine")) {
        const arg = extractCallArg(line, 24);
        const text = evalExpr(arg, state, &eval_buf);
        rt.println(text);
        return;
    }

    if (rt.startsWithIgnoreCase(line, "WScript.StdOut.Write")) {
        const arg = extractCallArg(line, 20);
        const text = evalExpr(arg, state, &eval_buf);
        rt.print(text);
        return;
    }

    if (rt.startsWithIgnoreCase(line, "MsgBox")) {
        const arg = extractCallArg(line, 6);
        // First comma-separated arg is the prompt
        var prompt_expr = arg;
        var in_dq = false;
        for (arg, 0..) |c, idx| {
            if (c == '"') in_dq = !in_dq else if (c == ',' and !in_dq) {
                prompt_expr = arg[0..idx];
                break;
            }
        }
        const text = evalExpr(prompt_expr, state, &eval_buf);
        if (!state.batch_mode) rt.println(text);
        return;
    }

    if (rt.startsWithIgnoreCase(line, "WScript.Sleep")) {
        const arg = extractCallArg(line, 13);
        const val = evalExpr(arg, state, &eval_buf);
        if (rt.parseU64(val)) |ms| {
            rt.Sleep(@intCast(@min(ms, 60000)));
        }
        return;
    }

    if (rt.startsWithIgnoreCase(line, "WScript.Quit")) {
        const arg = extractCallArg(line, 12);
        if (arg.len > 0) {
            const val = evalExpr(arg, state, &eval_buf);
            if (rt.parseU64(val)) |code| state.exit_code = @intCast(code);
        }
        state.should_quit = true;
        return;
    }

    // Simple variable assignment: [var|let|const|Set] name = expr
    var assign_line = line;
    if (rt.startsWithIgnoreCase(assign_line, "var ")) assign_line = trimWs(assign_line[4..]);
    if (rt.startsWithIgnoreCase(assign_line, "let ")) assign_line = trimWs(assign_line[4..]);
    if (rt.startsWithIgnoreCase(assign_line, "const ")) assign_line = trimWs(assign_line[6..]);
    if (rt.startsWithIgnoreCase(assign_line, "Set ")) assign_line = trimWs(assign_line[4..]);
    if (rt.startsWithIgnoreCase(assign_line, "Dim ")) assign_line = trimWs(assign_line[4..]);

    if (std.mem.indexOfScalar(u8, assign_line, '=')) |eq| {
        const lhs = trimWs(assign_line[0..eq]);
        const rhs = trimWs(assign_line[eq + 1 ..]);
        if (lhs.len > 0 and std.mem.indexOfAny(u8, lhs, " \t()") == null) {
            const val = evalExpr(rhs, state, &eval_buf);
            setVar(lhs, val);
        }
    }
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var show_logo = true;
    var batch_mode = false;
    var engine_override: ?bool = null;
    var script_path: ?[]const u8 = null;
    var state = ScriptState{};

    while (args.next()) |arg| {
        if (script_path == null) {
            if (rt.eqlIgnoreCase(arg, "//?") or rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help")) {
                printUsage();
                rt.ExitProcess(0);
            }
            if (rt.eqlIgnoreCase(arg, "//Nologo")) {
                show_logo = false;
                continue;
            }
            if (rt.eqlIgnoreCase(arg, "//Logo")) {
                show_logo = true;
                continue;
            }
            if (rt.eqlIgnoreCase(arg, "//B")) {
                batch_mode = true;
                continue;
            }
            if (rt.eqlIgnoreCase(arg, "//I")) {
                batch_mode = false;
                continue;
            }
            if (rt.startsWithIgnoreCase(arg, "//T:")) {
                if (rt.parseU64(arg[4..]) == null) {
                    rt.eprintln("CScript Error: Invalid timeout value for //T.");
                    rt.ExitProcess(1);
                }
                continue;
            }
            if (rt.startsWithIgnoreCase(arg, "//E:")) {
                const eng = arg[4..];
                if (rt.eqlIgnoreCase(eng, "jscript") or rt.eqlIgnoreCase(eng, "js")) {
                    engine_override = true;
                } else if (rt.eqlIgnoreCase(eng, "vbscript") or rt.eqlIgnoreCase(eng, "vbs")) {
                    engine_override = false;
                } else {
                    rt.eprint("CScript Error: Can't find script engine \"");
                    rt.eprint(eng);
                    rt.eprintln("\".");
                    rt.ExitProcess(1);
                }
                continue;
            }
            if (rt.startsWithIgnoreCase(arg, "//H:")) {
                const host = arg[4..];
                if (rt.eqlIgnoreCase(host, "cscript") or rt.eqlIgnoreCase(host, "wscript")) {
                    _ = rt.regSetString(rt.HKEY_CURRENT_USER, "Software\\Microsoft\\Windows Script Host\\Settings", "Default", host);
                    if (show_logo) printBanner();
                    rt.print("The default script host is now set to \"");
                    rt.print(host);
                    rt.println(".exe\".");
                    rt.ExitProcess(0);
                }
                rt.eprintln("CScript Error: Invalid host name. Use //H:CScript or //H:WScript.");
                rt.ExitProcess(1);
            }
            if (std.mem.startsWith(u8, arg, "//")) {
                continue;
            }
            script_path = arg;
        } else {
            if (state.script_arg_count < state.script_args.len) {
                state.script_args[state.script_arg_count] = arg;
                state.script_arg_count += 1;
            }
        }
    }

    const path = script_path orelse {
        printUsage();
        rt.ExitProcess(0);
    };

    if (show_logo) printBanner();

    const script = rt.readFileInto(path, &g_script_buf) orelse {
        if (!batch_mode) {
            rt.eprint("Input Error: Can not find script file \"");
            rt.eprint(path);
            rt.eprintln("\".");
        }
        rt.ExitProcess(1);
    };

    state.batch_mode = batch_mode;
    state.script_name = path;
    state.engine_js = engine_override orelse (path.len >= 3 and rt.eqlIgnoreCase(path[path.len - 3 ..], ".js"));

    var line_it = std.mem.splitScalar(u8, script, '\n');
    while (line_it.next()) |line| {
        if (state.should_quit) break;
        evalLine(line, &state);
    }

    rt.ExitProcess(state.exit_code);
}
