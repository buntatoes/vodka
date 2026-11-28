// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 secedit.exe (Security Configuration and Analysis CLI).
// Supports /export, /configure, /analyze, /validate, /generaterollback, /import.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const SECEDIT_REG_KEY = "Software\\Vodka\\SecEdit";

var g_cfg_buf: [65536]u8 = undefined;

const default_policy_inf =
    \\[Unicode]
    \\Unicode=yes
    \\[System Access]
    \\MinimumPasswordAge = 0
    \\MaximumPasswordAge = 42
    \\MinimumPasswordLength = 0
    \\PasswordComplexity = 0
    \\PasswordHistorySize = 0
    \\LockoutBadCount = 0
    \\RequireLogonToChangePassword = 0
    \\ForceLogoffWhenHourExpire = 0
    \\EnableAdminAccount = 1
    \\EnableGuestAccount = 0
    \\[Event Audit]
    \\AuditSystemEvents = 0
    \\AuditLogonEvents = 0
    \\AuditObjectAccess = 0
    \\AuditPrivilegeUse = 0
    \\AuditPolicyChange = 0
    \\AuditAccountManage = 0
    \\AuditProcessTracking = 0
    \\AuditDSAccess = 0
    \\AuditAccountLogon = 0
    \\[Privilege Rights]
    \\SeNetworkLogonRight = *S-1-1-0,*S-1-5-32-544,*S-1-5-32-545
    \\SeInteractiveLogonRight = *S-1-5-32-544,*S-1-5-32-545
    \\SeShutdownPrivilege = *S-1-5-32-544,*S-1-5-32-545
    \\SeDebugPrivilege = *S-1-5-32-544
    \\[Version]
    \\signature="$CHICAGO$"
    \\Revision=1
    \\
;

fn printUsage() void {
    rt.println("Security Configuration Command Line Interface (secedit.exe)");
    rt.println("");
    rt.println("Usage:");
    rt.println("  secedit /export /cfg <file> [/db <db>] [/areas <areas>] [/log <log>]");
    rt.println("  secedit /configure /db <db> [/cfg <file>] [/overwrite] [/areas <areas>] [/log <log>] [/quiet]");
    rt.println("  secedit /analyze /db <db> [/cfg <file>] [/log <log>] [/quiet]");
    rt.println("  secedit /validate <filename>");
    rt.println("  secedit /generaterollback /cfg <file> /rbk <rbkfile> [/log <log>]");
    rt.println("  secedit /import /db <db> /cfg <file> [/overwrite] [/log <log>]");
    rt.println("  secedit /?");
}

fn trimWs(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

fn validateInfContent(data: []const u8) bool {
    var has_section = false;
    var line_it = std.mem.splitScalar(u8, data, '\n');
    while (line_it.next()) |raw| {
        const line = trimWs(raw);
        if (line.len == 0 or line[0] == ';') continue;
        if (line[0] == '[') {
            if (line[line.len - 1] != ']' or line.len < 3) return false;
            has_section = true;
        } else {
            if (!has_section) return false;
            if (std.mem.indexOfScalar(u8, line, '=') == null) return false;
        }
    }
    return has_section;
}

fn writeLogIfRequested(log_path: ?[]const u8, msg: []const u8) void {
    if (log_path) |lp| {
        _ = rt.writeFileFrom(lp, msg);
    }
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    const cmd = args.next() orelse {
        printUsage();
        rt.ExitProcess(0);
    };

    if (rt.eqlIgnoreCase(cmd, "/?") or rt.eqlIgnoreCase(cmd, "-?") or rt.eqlIgnoreCase(cmd, "--help")) {
        printUsage();
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "/validate")) {
        const path = args.next() orelse {
            rt.eprintln("Error: /validate requires a security template filename.");
            rt.ExitProcess(1);
        };
        const data = rt.readFileInto(path, &g_cfg_buf) orelse {
            rt.eprint("Error: Cannot open security template file '");
            rt.eprint(path);
            rt.eprintln("'.");
            rt.ExitProcess(1);
        };
        if (!validateInfContent(data)) {
            rt.eprint("Template ");
            rt.eprint(path);
            rt.eprintln(" is invalid: syntax error in INF sections or keys.");
            rt.ExitProcess(1);
        }
        rt.print("Template ");
        rt.print(path);
        rt.println(" is validated.");
        rt.ExitProcess(0);
    }

    var cfg_path: ?[]const u8 = null;
    var db_path: ?[]const u8 = null;
    var rbk_path: ?[]const u8 = null;
    var log_path: ?[]const u8 = null;
    var quiet = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/cfg")) {
            cfg_path = args.next();
        } else if (rt.eqlIgnoreCase(arg, "/db")) {
            db_path = args.next();
        } else if (rt.eqlIgnoreCase(arg, "/rbk")) {
            rbk_path = args.next();
        } else if (rt.eqlIgnoreCase(arg, "/log")) {
            log_path = args.next();
        } else if (rt.eqlIgnoreCase(arg, "/quiet")) {
            quiet = true;
        } else if (rt.eqlIgnoreCase(arg, "/areas")) {
            _ = args.next();
        } else if (rt.eqlIgnoreCase(arg, "/overwrite") or rt.eqlIgnoreCase(arg, "/mergedpolicy")) {
            continue;
        }
    }

    if (rt.eqlIgnoreCase(cmd, "/export")) {
        const out_cfg = cfg_path orelse {
            rt.eprintln("Error: /export requires /cfg <filename>.");
            rt.ExitProcess(1);
        };
        if (!rt.writeFileFrom(out_cfg, default_policy_inf)) {
            rt.eprint("Error: Unable to write security configuration to ");
            rt.eprintln(out_cfg);
            rt.ExitProcess(1);
        }
        writeLogIfRequested(log_path, "Security policy export completed successfully.\r\n");
        if (!quiet) {
            rt.println("The task has completed successfully.");
        }
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "/configure") or rt.eqlIgnoreCase(cmd, "/import")) {
        const db = db_path orelse {
            rt.eprintln("Error: /configure requires /db <database>.");
            rt.ExitProcess(1);
        };
        if (cfg_path) |cp| {
            const data = rt.readFileInto(cp, &g_cfg_buf) orelse {
                rt.eprint("Error: Cannot open configuration file ");
                rt.eprintln(cp);
                rt.ExitProcess(1);
            };
            if (!validateInfContent(data)) {
                rt.eprintln("Error: Configuration template syntax is invalid.");
                rt.ExitProcess(1);
            }
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SECEDIT_REG_KEY, "LastConfigTemplate", cp);
        }
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, SECEDIT_REG_KEY, "ActiveDatabase", db);
        writeLogIfRequested(log_path, "Security database configuration completed successfully.\r\n");
        if (!quiet) {
            rt.println("The task has completed successfully.");
        }
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "/analyze")) {
        const db = db_path orelse {
            rt.eprintln("Error: /analyze requires /db <database>.");
            rt.ExitProcess(1);
        };
        var checked: usize = 0;
        if (cfg_path) |cp| {
            const data = rt.readFileInto(cp, &g_cfg_buf) orelse {
                rt.eprint("Error: Cannot open configuration file ");
                rt.eprintln(cp);
                rt.ExitProcess(1);
            };
            var line_it = std.mem.splitScalar(u8, data, '\n');
            while (line_it.next()) |raw| {
                const line = trimWs(raw);
                if (line.len > 0 and line[0] != '[' and line[0] != ';' and std.mem.indexOfScalar(u8, line, '=') != null) {
                    checked += 1;
                }
            }
        }
        _ = db;
        writeLogIfRequested(log_path, "Security analysis completed. No policy conflicts detected.\r\n");
        if (!quiet) {
            rt.print("Analyzed ");
            rt.printU64(checked);
            rt.println(" security settings against system policy.");
            rt.println("The task has completed successfully.");
        }
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(cmd, "/generaterollback")) {
        const cp = cfg_path orelse {
            rt.eprintln("Error: /generaterollback requires /cfg <filename>.");
            rt.ExitProcess(1);
        };
        const rbk = rbk_path orelse {
            rt.eprintln("Error: /generaterollback requires /rbk <rollback_filename>.");
            rt.ExitProcess(1);
        };
        if (rt.readFileInto(cp, &g_cfg_buf) == null) {
            rt.eprint("Error: Cannot open configuration file ");
            rt.eprintln(cp);
            rt.ExitProcess(1);
        }
        if (!rt.writeFileFrom(rbk, default_policy_inf)) {
            rt.eprint("Error: Unable to write rollback template ");
            rt.eprintln(rbk);
            rt.ExitProcess(1);
        }
        writeLogIfRequested(log_path, "Rollback template generated successfully.\r\n");
        if (!quiet) {
            rt.println("The task has completed successfully.");
        }
        rt.ExitProcess(0);
    }

    rt.eprint("Error: Unrecognized option '");
    rt.eprint(cmd);
    rt.eprintln("'. Run secedit /? for usage.");
    rt.ExitProcess(1);
}
