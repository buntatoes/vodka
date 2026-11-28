// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 schtasks.exe (Task Scheduler CLI).
// Supports /Query, /Create, /Delete, /Run, /Change, /End persisted in Registry
// under HKLM\Software\Vodka\TaskScheduler via rt.regSetString / rt.regQueryString.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const TASK_REG_KEY = "Software\\Vodka\\TaskScheduler";
const TASK_INDEX_VAL = "__TaskIndex";

fn printUsage() void {
    rt.println("SCHTASKS /parameter [arguments]");
    rt.println("");
    rt.println("Description:");
    rt.println("    Enables an administrator to create, delete, query, change, run and");
    rt.println("    end scheduled tasks on a local system.");
    rt.println("");
    rt.println("Parameter List:");
    rt.println("    /Create         Creates a new scheduled task.");
    rt.println("    /Delete         Deletes the scheduled task(s).");
    rt.println("    /Query          Displays all scheduled tasks.");
    rt.println("    /Change         Changes the properties of scheduled task.");
    rt.println("    /Run            Runs the scheduled task on demand.");
    rt.println("    /End            Stops the currently running scheduled task.");
    rt.println("    /?              Displays this help message.");
    rt.println("");
    rt.println("Examples:");
    rt.println("    SCHTASKS /Create /TN \"MyTask\" /TR \"cmd.exe /c echo hi\" /SC DAILY");
    rt.println("    SCHTASKS /Query /TN \"MyTask\"");
    rt.println("    SCHTASKS /Run /TN \"MyTask\"");
    rt.println("    SCHTASKS /Delete /TN \"MyTask\" /F");
}

fn normalizeName(raw: []const u8) []const u8 {
    if (raw.len > 0 and raw[0] == '\\') return raw[1..];
    return raw;
}

const TaskRecord = struct {
    sched: []const u8 = "ONCE",
    start_time: []const u8 = "09:00",
    state: []const u8 = "Ready",
    command: []const u8 = "",
};

fn parseTaskRecord(raw: []const u8) TaskRecord {
    var rec = TaskRecord{};
    var it = std.mem.splitScalar(u8, raw, '|');
    if (it.next()) |s| rec.sched = s;
    if (it.next()) |t| rec.start_time = t;
    if (it.next()) |st| rec.state = st;
    if (it.next()) |c| rec.command = c;
    return rec;
}

fn saveTaskRecord(name: []const u8, rec: TaskRecord) bool {
    var val_buf: [1024]u8 = undefined;
    const packed_val = std.fmt.bufPrint(&val_buf, "{s}|{s}|{s}|{s}", .{
        rec.sched, rec.start_time, rec.state, rec.command,
    }) catch return false;
    return rt.regSetString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, name, packed_val);
}

fn addToIndex(name: []const u8) void {
    var cur_buf: [2048]u8 = @splat(0);
    const existing = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, TASK_INDEX_VAL, &cur_buf) orelse "";
    var it = std.mem.splitScalar(u8, existing, ';');
    while (it.next()) |entry| {
        if (entry.len > 0 and rt.eqlIgnoreCase(entry, name)) return;
    }
    var new_buf: [2048]u8 = undefined;
    const updated = if (existing.len == 0)
        std.fmt.bufPrint(&new_buf, "{s}", .{name}) catch return
    else
        std.fmt.bufPrint(&new_buf, "{s};{s}", .{ existing, name }) catch return;
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, TASK_INDEX_VAL, updated);
}

fn removeFromIndex(name: []const u8) void {
    var cur_buf: [2048]u8 = @splat(0);
    const existing = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, TASK_INDEX_VAL, &cur_buf) orelse return;
    var out_buf: [2048]u8 = undefined;
    var out_len: usize = 0;
    var it = std.mem.splitScalar(u8, existing, ';');
    while (it.next()) |entry| {
        if (entry.len == 0 or rt.eqlIgnoreCase(entry, name)) continue;
        if (out_len > 0 and out_len < out_buf.len) {
            out_buf[out_len] = ';';
            out_len += 1;
        }
        const n = @min(entry.len, out_buf.len - out_len);
        @memcpy(out_buf[out_len .. out_len + n], entry[0..n]);
        out_len += n;
    }
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, TASK_INDEX_VAL, out_buf[0..out_len]);
}

const Format = enum { table, list, csv };

fn printTaskRow(name: []const u8, rec: TaskRecord, fmt: Format) void {
    var line_buf: [1024]u8 = undefined;
    switch (fmt) {
        .table => {
            const line = std.fmt.bufPrint(&line_buf, "\\{s:<39} {s:<22} {s}", .{
                name, rec.sched, rec.state,
            }) catch return;
            rt.println(line);
        },
        .list => {
            rt.print("TaskName:                             \\");
            rt.println(name);
            rt.print("Schedule Type:                        ");
            rt.println(rec.sched);
            rt.print("Start Time:                           ");
            rt.println(rec.start_time);
            rt.print("Status:                               ");
            rt.println(rec.state);
            rt.print("Task To Run:                          ");
            rt.println(rec.command);
            rt.println("");
        },
        .csv => {
            const line = std.fmt.bufPrint(&line_buf, "\"\\{s}\",\"{s}\",\"{s}\",\"{s}\"", .{
                name, rec.sched, rec.state, rec.command,
            }) catch return;
            rt.println(line);
        },
    }
}

fn cmdQuery(tn: ?[]const u8, fmt: Format, no_header: bool) u32 {
    if (tn) |raw_name| {
        const name = normalizeName(raw_name);
        var val_buf: [1024]u8 = @splat(0);
        const raw = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, name, &val_buf) orelse {
            rt.eprintln("ERROR: The system cannot find the file specified.");
            return 1;
        };
        if (!no_header) {
            if (fmt == .table) {
                rt.println("");
                rt.println("TaskName                                 Schedule               Status");
                rt.println("======================================== ====================== ===============");
            } else if (fmt == .csv) {
                rt.println("\"TaskName\",\"Schedule\",\"Status\",\"Task To Run\"");
            }
        }
        printTaskRow(name, parseTaskRecord(raw), fmt);
        return 0;
    }

    if (!no_header) {
        if (fmt == .table) {
            rt.println("");
            rt.println("Folder: \\");
            rt.println("TaskName                                 Schedule               Status");
            rt.println("======================================== ====================== ===============");
        } else if (fmt == .csv) {
            rt.println("\"TaskName\",\"Schedule\",\"Status\",\"Task To Run\"");
        }
    }

    var idx_buf: [2048]u8 = @splat(0);
    const idx = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, TASK_INDEX_VAL, &idx_buf) orelse "";
    var found: usize = 0;
    var it = std.mem.splitScalar(u8, idx, ';');
    while (it.next()) |name| {
        if (name.len == 0) continue;
        var val_buf: [1024]u8 = @splat(0);
        if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, name, &val_buf)) |raw| {
            printTaskRow(name, parseTaskRecord(raw), fmt);
            found += 1;
        }
    }

    if (found == 0 and fmt == .table) {
        rt.println("INFO: There are no scheduled tasks presently available at your access level.");
    }
    return 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    const op = args.next() orelse {
        const rc = cmdQuery(null, .table, false);
        rt.ExitProcess(rc);
    };

    if (rt.eqlIgnoreCase(op, "/?") or rt.eqlIgnoreCase(op, "-?") or rt.eqlIgnoreCase(op, "--help")) {
        printUsage();
        rt.ExitProcess(0);
    }

    var tn: ?[]const u8 = null;
    var tr: ?[]const u8 = null;
    var sc: []const u8 = "ONCE";
    var st: []const u8 = "09:00";
    var force = false;
    var enable_flag: ?bool = null;
    var fmt: Format = .table;
    var no_header = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/TN")) {
            tn = args.next();
        } else if (rt.eqlIgnoreCase(arg, "/TR")) {
            tr = args.next();
        } else if (rt.eqlIgnoreCase(arg, "/SC")) {
            if (args.next()) |v| sc = v;
        } else if (rt.eqlIgnoreCase(arg, "/ST")) {
            if (args.next()) |v| st = v;
        } else if (rt.eqlIgnoreCase(arg, "/F")) {
            force = true;
        } else if (rt.eqlIgnoreCase(arg, "/ENABLE")) {
            enable_flag = true;
        } else if (rt.eqlIgnoreCase(arg, "/DISABLE")) {
            enable_flag = false;
        } else if (rt.eqlIgnoreCase(arg, "/NH")) {
            no_header = true;
        } else if (rt.eqlIgnoreCase(arg, "/FO")) {
            if (args.next()) |v| {
                if (rt.eqlIgnoreCase(v, "LIST")) fmt = .list else if (rt.eqlIgnoreCase(v, "CSV")) fmt = .csv else fmt = .table;
            }
        } else if (rt.eqlIgnoreCase(arg, "/V")) {
            fmt = .list;
        } else if (rt.eqlIgnoreCase(arg, "/MO") or rt.eqlIgnoreCase(arg, "/RU") or rt.eqlIgnoreCase(arg, "/RP") or rt.eqlIgnoreCase(arg, "/RL") or rt.eqlIgnoreCase(arg, "/SD")) {
            _ = args.next();
        }
    }

    if (rt.eqlIgnoreCase(op, "/Query")) {
        const rc = cmdQuery(tn, fmt, no_header);
        rt.ExitProcess(rc);
    }

    if (rt.eqlIgnoreCase(op, "/Create")) {
        const raw_name = tn orelse {
            rt.eprintln("ERROR: Invalid syntax. Mandatory option '/TN' is missing.");
            rt.ExitProcess(1);
        };
        const task_cmd = tr orelse {
            rt.eprintln("ERROR: Invalid syntax. Mandatory option '/TR' is missing.");
            rt.ExitProcess(1);
        };
        const name = normalizeName(raw_name);
        var check_buf: [64]u8 = @splat(0);
        if (!force and rt.regQueryString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, name, &check_buf) != null) {
            rt.eprint("ERROR: The task \"");
            rt.eprint(name);
            rt.eprintln("\" already exists. Use /F to overwrite.");
            rt.ExitProcess(1);
        }
        const rec = TaskRecord{
            .sched = sc,
            .start_time = st,
            .state = "Ready",
            .command = task_cmd,
        };
        if (!saveTaskRecord(name, rec)) {
            rt.eprintln("ERROR: Unable to persist scheduled task in registry.");
            rt.ExitProcess(1);
        }
        addToIndex(name);
        rt.print("SUCCESS: The scheduled task \"");
        rt.print(name);
        rt.println("\" has successfully been created.");
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(op, "/Delete")) {
        const raw_name = tn orelse {
            rt.eprintln("ERROR: Invalid syntax. Mandatory option '/TN' is missing.");
            rt.ExitProcess(1);
        };
        const name = normalizeName(raw_name);
        if (!rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, name)) {
            rt.eprintln("ERROR: The specified task name does not exist in the system.");
            rt.ExitProcess(1);
        }
        removeFromIndex(name);
        rt.print("SUCCESS: The scheduled task \"");
        rt.print(name);
        rt.println("\" was successfully deleted.");
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(op, "/Run")) {
        const raw_name = tn orelse {
            rt.eprintln("ERROR: Invalid syntax. Mandatory option '/TN' is missing.");
            rt.ExitProcess(1);
        };
        const name = normalizeName(raw_name);
        var val_buf: [1024]u8 = @splat(0);
        const raw = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, name, &val_buf) orelse {
            rt.eprintln("ERROR: The system cannot find the specified task.");
            rt.ExitProcess(1);
        };
        const rec = parseTaskRecord(raw);
        if (rt.eqlIgnoreCase(rec.state, "Disabled")) {
            rt.eprintln("ERROR: The task is currently disabled.");
            rt.ExitProcess(1);
        }
        rt.print("SUCCESS: Attempted to run the scheduled task \"");
        rt.print(name);
        rt.println("\".");
        if (rec.command.len > 0) {
            const rc = rt.runChildProcess(rec.command);
            rt.ExitProcess(rc);
        }
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(op, "/Change")) {
        const raw_name = tn orelse {
            rt.eprintln("ERROR: Invalid syntax. Mandatory option '/TN' is missing.");
            rt.ExitProcess(1);
        };
        const name = normalizeName(raw_name);
        var val_buf: [1024]u8 = @splat(0);
        const raw = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, TASK_REG_KEY, name, &val_buf) orelse {
            rt.eprintln("ERROR: The system cannot find the specified task.");
            rt.ExitProcess(1);
        };
        var rec = parseTaskRecord(raw);
        if (tr) |new_tr| rec.command = new_tr;
        if (enable_flag) |en| rec.state = if (en) "Ready" else "Disabled";
        if (!saveTaskRecord(name, rec)) {
            rt.eprintln("ERROR: Failed to update scheduled task.");
            rt.ExitProcess(1);
        }
        rt.print("SUCCESS: The parameters of scheduled task \"");
        rt.print(name);
        rt.println("\" have been changed.");
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(op, "/End")) {
        const raw_name = tn orelse {
            rt.eprintln("ERROR: Invalid syntax. Mandatory option '/TN' is missing.");
            rt.ExitProcess(1);
        };
        const name = normalizeName(raw_name);
        rt.print("SUCCESS: The scheduled task \"");
        rt.print(name);
        rt.println("\" has been terminated successfully.");
        rt.ExitProcess(0);
    }

    rt.eprint("ERROR: Invalid argument/option - '");
    rt.eprint(op);
    rt.eprintln("'. Type \"SCHTASKS /?\" for usage.");
    rt.ExitProcess(1);
}
