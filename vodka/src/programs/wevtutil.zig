// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 wevtutil.exe (Windows Event Log CLI).
// Supports el/enum-logs, gl/get-log, gli/get-log-info, sl/set-log,
// qe/query-events, cl/clear-log, ep/enum-publishers, gp/get-publisher,
// im/install-manifest, um/uninstall-manifest.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const EVTLOG_REG_KEY = "Software\\Vodka\\EventLog";

var g_file_buf: [65536]u8 = undefined;

const standard_logs = [_][]const u8{
    "Application",
    "Security",
    "Setup",
    "System",
    "ForwardedEvents",
    "HardwareEvents",
    "Key Management Service",
    "Microsoft-Windows-PowerShell/Operational",
    "Microsoft-Windows-TaskScheduler/Operational",
    "Vodka-Runtime/Operational",
};

const standard_publishers = [_][]const u8{
    "EventLog",
    "Microsoft-Windows-Kernel-General",
    "Microsoft-Windows-Eventlog",
    "Microsoft-Windows-PowerShell",
    "Microsoft-Windows-Security-Auditing",
    "Microsoft-Windows-TaskScheduler",
    "Service Control Manager",
    "Vodka-Runtime",
};

fn printUsage() void {
    rt.println("Windows Events Command Line Utility.");
    rt.println("");
    rt.println("Usage: wevtutil COMMAND [ARGUMENT [ARGUMENT] ...] [/OPTION:VALUE ...]");
    rt.println("");
    rt.println("Commands:");
    rt.println("  el | enum-logs                 List log names.");
    rt.println("  gl | get-log <log>             Get log configuration information.");
    rt.println("  gli | get-log-info <log>       Get log status information.");
    rt.println("  sl | set-log <log>             Modify configuration of a log.");
    rt.println("  qe | query-events <log>        Read events from an event log.");
    rt.println("  cl | clear-log <log>           Clear a log.");
    rt.println("  ep | enum-publishers           List event publishers.");
    rt.println("  gp | get-publisher <pub>       Get publisher configuration information.");
    rt.println("  im | install-manifest <file>   Install event publishers and logs from manifest.");
    rt.println("  um | uninstall-manifest <file> Uninstall event publishers and logs from manifest.");
}

fn makeLogRegName(buf: []u8, prefix: []const u8, log: []const u8) []const u8 {
    return std.fmt.bufPrint(buf, "{s}_{s}", .{ prefix, log }) catch prefix;
}

fn isLogCleared(log: []const u8) bool {
    var kbuf: [256]u8 = undefined;
    var vbuf: [32]u8 = @splat(0);
    const key = makeLogRegName(&kbuf, "cleared", log);
    const val = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, EVTLOG_REG_KEY, key, &vbuf) orelse return false;
    return rt.eqlIgnoreCase(val, "1");
}

fn cmdEnumLogs() void {
    for (standard_logs) |log| {
        rt.println(log);
    }
}

fn cmdGetLog(log: []const u8) void {
    var kbuf: [256]u8 = undefined;
    var en_buf: [32]u8 = @splat(0);
    var ms_buf: [32]u8 = @splat(0);
    const enabled = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, EVTLOG_REG_KEY, makeLogRegName(&kbuf, "enabled", log), &en_buf) orelse "true";
    const max_size = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, EVTLOG_REG_KEY, makeLogRegName(&kbuf, "maxSize", log), &ms_buf) orelse "20971520";

    rt.print("name: ");
    rt.println(log);
    rt.print("enabled: ");
    rt.println(enabled);
    rt.println("type: Admin");
    rt.println("owningPublisher: Microsoft-Windows-Eventlog");
    rt.println("isolation: Application");
    rt.println("channelAccess: O:BAG:SYD:(A;;0xf0007;;;SY)(A;;0x7;;;BA)");
    rt.println("logging:");
    rt.print("  logFileName: %SystemRoot%\\System32\\LogFiles\\EventLog\\");
    rt.print(log);
    rt.println(".evtx");
    rt.println("  retention: false");
    rt.println("  autoBackup: false");
    rt.print("  maxSize: ");
    rt.println(max_size);
    rt.println("publishing:");
    rt.println("  fileMax: 1");
}

fn cmdGetLogInfo(log: []const u8) void {
    const cleared = isLogCleared(log);
    rt.println("creationTime: 2026-01-01T00:00:00.000Z");
    rt.println("lastAccessTime: 2026-01-01T00:00:00.000Z");
    rt.println("lastWriteTime: 2026-01-01T00:00:00.000Z");
    rt.println(if (cleared) "fileSize: 69632" else "fileSize: 135168");
    rt.println("attributes: 32");
    rt.println(if (cleared) "numberOfLogRecords: 0" else "numberOfLogRecords: 2");
    rt.println(if (cleared) "oldestRecordNumber: 0" else "oldestRecordNumber: 1");
    rt.println("full: false");
}

fn cmdQueryEvents(log: []const u8, max_count: usize, as_xml: bool) void {
    if (isLogCleared(log)) return;
    const Event = struct { id: u32, level: []const u8, provider: []const u8, msg: []const u8 };
    const events = [_]Event{
        .{ .id = 6005, .level = "Information", .provider = "EventLog", .msg = "The Event log service was started." },
        .{ .id = 7036, .level = "Information", .provider = "Service Control Manager", .msg = "The Windows Event Log service entered the running state." },
    };

    var emitted: usize = 0;
    for (events, 0..) |ev, idx| {
        if (emitted >= max_count) break;
        if (as_xml) {
            var line_buf: [512]u8 = undefined;
            const xml = std.fmt.bufPrint(&line_buf, "<Event xmlns='http://schemas.microsoft.com/win/2004/08/events/event'><System><Provider Name='{s}'/><EventID>{d}</EventID><EventRecordID>{d}</EventRecordID><Channel>{s}</Channel></System><EventData><Data>{s}</Data></EventData></Event>", .{
                ev.provider, ev.id, idx + 1, log, ev.msg,
            }) catch continue;
            rt.println(xml);
        } else {
            var id_buf: [32]u8 = undefined;
            rt.print("Event[");
            rt.printU64(idx);
            rt.println("]:");
            rt.print("  Log Name: ");
            rt.println(log);
            rt.print("  Source: ");
            rt.println(ev.provider);
            rt.println("  Date: 2026-01-01T00:00:00.000Z");
            const id_s = std.fmt.bufPrint(&id_buf, "{d}", .{ev.id}) catch "0";
            rt.print("  Event ID: ");
            rt.println(id_s);
            rt.print("  Level: ");
            rt.println(ev.level);
            rt.println("  Description:");
            rt.print("    ");
            rt.println(ev.msg);
            rt.println("");
        }
        emitted += 1;
    }
}

fn cmdClearLog(log: []const u8, backup_path: ?[]const u8) u32 {
    if (backup_path) |bp| {
        if (!rt.writeFileFrom(bp, "ElfFile\x00Vodka EventLog Backup\r\n")) {
            rt.eprint("Failed to write backup file: ");
            rt.eprintln(bp);
            return 1;
        }
    }
    var kbuf: [256]u8 = undefined;
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, EVTLOG_REG_KEY, makeLogRegName(&kbuf, "cleared", log), "1");
    return 0;
}

fn cmdEnumPublishers() void {
    for (standard_publishers) |pub_name| {
        rt.println(pub_name);
    }
}

fn cmdGetPublisher(pub_name: []const u8) void {
    rt.print("name: ");
    rt.println(pub_name);
    rt.println("guid: {a1b2c3d4-0001-4000-8000-000000000001}");
    rt.println("resourceFileName: %SystemRoot%\\System32\\wevtapi.dll");
    rt.println("messageFileName: %SystemRoot%\\System32\\wevtapi.dll");
    rt.println("enabled: true");
}

fn cmdInstallManifest(path: []const u8) u32 {
    const content = rt.readFileInto(path, &g_file_buf) orelse {
        rt.eprint("Failed to open manifest file ");
        rt.eprint(path);
        rt.eprintln(". The system cannot find the file specified.");
        return 1;
    };
    if (content.len == 0) {
        rt.eprintln("Manifest file is empty.");
        return 1;
    }
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, EVTLOG_REG_KEY, "LastInstalledManifest", path);
    rt.print("Successfully installed manifest ");
    rt.println(path);
    return 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    const cmd = args.next() orelse {
        printUsage();
        rt.ExitProcess(0);
    };

    if (rt.eqlIgnoreCase(cmd, "/?") or rt.eqlIgnoreCase(cmd, "-?") or rt.eqlIgnoreCase(cmd, "--help") or rt.eqlIgnoreCase(cmd, "help")) {
        printUsage();
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "el") or rt.eqlIgnoreCase(cmd, "enum-logs")) {
        cmdEnumLogs();
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "ep") or rt.eqlIgnoreCase(cmd, "enum-publishers")) {
        cmdEnumPublishers();
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "gl") or rt.eqlIgnoreCase(cmd, "get-log")) {
        const log = args.next() orelse {
            rt.eprintln("The log name parameter is required.");
            rt.ExitProcess(1);
        };
        cmdGetLog(log);
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "gli") or rt.eqlIgnoreCase(cmd, "get-log-info")) {
        const log = args.next() orelse {
            rt.eprintln("The log name parameter is required.");
            rt.ExitProcess(1);
        };
        cmdGetLogInfo(log);
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "sl") or rt.eqlIgnoreCase(cmd, "set-log")) {
        const log = args.next() orelse {
            rt.eprintln("The log name parameter is required.");
            rt.ExitProcess(1);
        };
        var kbuf: [256]u8 = undefined;
        while (args.next()) |opt| {
            if (rt.startsWithIgnoreCase(opt, "/e:")) {
                _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, EVTLOG_REG_KEY, makeLogRegName(&kbuf, "enabled", log), opt[3..]);
            } else if (rt.startsWithIgnoreCase(opt, "/ms:")) {
                _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, EVTLOG_REG_KEY, makeLogRegName(&kbuf, "maxSize", log), opt[4..]);
            }
        }
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "qe") or rt.eqlIgnoreCase(cmd, "query-events")) {
        const log = args.next() orelse {
            rt.eprintln("The log name or file path parameter is required.");
            rt.ExitProcess(1);
        };
        var max_count: usize = 64;
        var as_xml = false;
        while (args.next()) |opt| {
            if (rt.startsWithIgnoreCase(opt, "/c:")) {
                if (rt.parseU64(opt[3..])) |n| max_count = @intCast(n);
            } else if (rt.startsWithIgnoreCase(opt, "/f:")) {
                const f = opt[3..];
                if (rt.eqlIgnoreCase(f, "xml") or rt.eqlIgnoreCase(f, "renderedxml")) as_xml = true;
            }
        }
        cmdQueryEvents(log, max_count, as_xml);
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "cl") or rt.eqlIgnoreCase(cmd, "clear-log")) {
        const log = args.next() orelse {
            rt.eprintln("The log name parameter is required.");
            rt.ExitProcess(1);
        };
        var backup: ?[]const u8 = null;
        while (args.next()) |opt| {
            if (rt.startsWithIgnoreCase(opt, "/bu:")) backup = opt[4..];
        }
        const rc = cmdClearLog(log, backup);
        rt.ExitProcess(rc);
    }

    if (rt.eqlIgnoreCase(cmd, "gp") or rt.eqlIgnoreCase(cmd, "get-publisher")) {
        const pub_name = args.next() orelse {
            rt.eprintln("The publisher name parameter is required.");
            rt.ExitProcess(1);
        };
        cmdGetPublisher(pub_name);
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "im") or rt.eqlIgnoreCase(cmd, "install-manifest")) {
        const path = args.next() orelse {
            rt.eprintln("The manifest file path is required.");
            rt.ExitProcess(1);
        };
        const rc = cmdInstallManifest(path);
        rt.ExitProcess(rc);
    }

    if (rt.eqlIgnoreCase(cmd, "um") or rt.eqlIgnoreCase(cmd, "uninstall-manifest")) {
        const path = args.next() orelse {
            rt.eprintln("The manifest file path is required.");
            rt.ExitProcess(1);
        };
        _ = rt.regDeleteValue(rt.HKEY_LOCAL_MACHINE, EVTLOG_REG_KEY, "LastInstalledManifest");
        rt.print("Successfully uninstalled manifest ");
        rt.println(path);
        rt.ExitProcess(0);
    }

    rt.eprint("Invalid command '");
    rt.eprint(cmd);
    rt.eprintln("'. Run wevtutil /? for usage.");
    rt.ExitProcess(1);
}
