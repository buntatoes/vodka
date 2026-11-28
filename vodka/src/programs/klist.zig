// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 klist.exe (Kerberos Ticket CLI).
// Supports tickets, tgt, purge, sessions, kcd_cache, get <spn>,
// add_bind, query_bind, purge_bind.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const KRB_REG_KEY = "Software\\Vodka\\Kerberos";
const KRB_TICKETS_VAL = "CachedSPNs";
const KRB_PURGED_VAL = "Purged";
const KRB_BIND_VAL = "KdcBinding";

fn printUsage() void {
    rt.println("Usage: klist [-lh <LogonId.HighPart>] [-li <LogonId.LowPart>] [command]");
    rt.println("");
    rt.println("Commands:");
    rt.println("  tickets [-li <id>]         Display cached Kerberos tickets (default)");
    rt.println("  tgt [-li <id>]             Display the cached Ticket Granting Ticket (TGT)");
    rt.println("  purge [-li <id>]           Delete all cached Kerberos tickets");
    rt.println("  sessions                   Display active logon sessions");
    rt.println("  kcd_cache                  Display Kerberos Constrained Delegation cache");
    rt.println("  get <SPN>                  Request and cache a ticket for the target SPN");
    rt.println("  add_bind <domain> <dc>     Add a preferred KDC binding");
    rt.println("  query_bind                 Display preferred KDC bindings");
    rt.println("  purge_bind                 Clear preferred KDC bindings");
    rt.println("  -? | /? | --help           Display this help message");
}

fn getCurrentUser(buf: []u8) []const u8 {
    const n = rt.GetEnvironmentVariableA("USERNAME", buf.ptr, @intCast(buf.len));
    if (n > 0 and n < buf.len) return buf[0..n];
    return "Administrator";
}

fn getCurrentDomain(buf: []u8) []const u8 {
    const n = rt.GetEnvironmentVariableA("USERDOMAIN", buf.ptr, @intCast(buf.len));
    if (n > 0 and n < buf.len) return buf[0..n];
    var comp_len: u32 = @intCast(buf.len);
    if (rt.GetComputerNameA(buf.ptr, &comp_len) != 0 and comp_len > 0) {
        return buf[0..comp_len];
    }
    return "WORKGROUP";
}

fn isPurged() bool {
    var vbuf: [16]u8 = @splat(0);
    const v = rt.regQueryString(rt.HKEY_CURRENT_USER, KRB_REG_KEY, KRB_PURGED_VAL, &vbuf) orelse return false;
    return rt.eqlIgnoreCase(v, "1");
}

fn printLogonHeader(logon_id: []const u8) void {
    rt.println("");
    rt.print("Current LogonId is ");
    rt.println(logon_id);
    rt.println("");
}

fn printTicketEntry(idx: usize, user: []const u8, domain: []const u8, spn: []const u8, flags: []const u8) void {
    rt.print("#");
    rt.printU64(idx);
    rt.print(">\tClient: ");
    rt.print(user);
    rt.print(" @ ");
    rt.println(domain);
    rt.print("\tServer: ");
    rt.print(spn);
    rt.print(" @ ");
    rt.println(domain);
    rt.println("\tKerbTicket Encryption Type: AES-256-CTS-HMAC-SHA1-96");
    rt.print("\tTicket Flags 0x40e10000 -> ");
    rt.println(flags);
    rt.println("\tStart Time: 1/1/2026 0:00:00 (local)");
    rt.println("\tEnd Time:   1/1/2026 10:00:00 (local)");
    rt.println("\tRenew Time: 1/8/2026 0:00:00 (local)");
    rt.println("\tSession Key Type: AES-256-CTS-HMAC-SHA1-96");
    rt.println("\tCache Flags: 0x1 -> PRIMARY");
    rt.println("\tKdc Called: localhost");
    rt.println("");
}

fn cmdTickets(logon_id: []const u8) void {
    var ubuf: [128]u8 = @splat(0);
    var dbuf: [128]u8 = @splat(0);
    const user = getCurrentUser(&ubuf);
    const domain = getCurrentDomain(&dbuf);

    printLogonHeader(logon_id);

    var spn_buf: [2048]u8 = @splat(0);
    const spns = rt.regQueryString(rt.HKEY_CURRENT_USER, KRB_REG_KEY, KRB_TICKETS_VAL, &spn_buf) orelse "";
    const purged = isPurged();

    var extra_count: usize = 0;
    var count_it = std.mem.splitScalar(u8, spns, ';');
    while (count_it.next()) |s| {
        if (s.len > 0) extra_count += 1;
    }

    const base_count: usize = if (purged) 0 else 1;
    const total = base_count + extra_count;
    rt.print("Cached Tickets: (");
    rt.printU64(total);
    rt.println(")");
    rt.println("");

    var idx: usize = 0;
    if (!purged) {
        var krbtgt_buf: [192]u8 = undefined;
        const krbtgt = std.fmt.bufPrint(&krbtgt_buf, "krbtgt/{s}", .{domain}) catch "krbtgt/WORKGROUP";
        printTicketEntry(idx, user, domain, krbtgt, "forwardable renewable initial pre_authent name_canonicalize");
        idx += 1;
    }

    var it = std.mem.splitScalar(u8, spns, ';');
    while (it.next()) |spn| {
        if (spn.len == 0) continue;
        printTicketEntry(idx, user, domain, spn, "forwardable renewable pre_authent ok_as_delegate");
        idx += 1;
    }
}

fn cmdTgt(logon_id: []const u8) void {
    var ubuf: [128]u8 = @splat(0);
    var dbuf: [128]u8 = @splat(0);
    const user = getCurrentUser(&ubuf);
    const domain = getCurrentDomain(&dbuf);

    printLogonHeader(logon_id);
    if (isPurged()) {
        rt.println("Cached TGT: (0)");
        rt.println("Error: No cached TGT found.");
        return;
    }

    rt.println("Cached TGT:");
    rt.println("");
    rt.print("ServiceName        : krbtgt/");
    rt.println(domain);
    rt.print("TargetName         : krbtgt/");
    rt.println(domain);
    rt.print("FullServiceName    : ");
    rt.println(user);
    rt.print("DomainName         : ");
    rt.println(domain);
    rt.print("TargetDomainName   : ");
    rt.println(domain);
    rt.println("TicketFlags        : 0x40e10000 -> forwardable renewable initial pre_authent name_canonicalize");
    rt.println("SessionKey         : KeyType 0x12 - AES-256-CTS-HMAC-SHA1-96");
    rt.println("StartTime          : 1/1/2026 0:00:00 (local)");
    rt.println("EndTime            : 1/1/2026 10:00:00 (local)");
    rt.println("RenewUntil         : 1/8/2026 0:00:00 (local)");
    rt.println("TimeSkew           : 0:00 minute(s)");
    rt.println("EncodedTicketSize  : 1420");
    rt.println("");
}

fn cmdPurge(logon_id: []const u8) void {
    printLogonHeader(logon_id);
    rt.println("\tDeleting all tickets:");
    _ = rt.regSetString(rt.HKEY_CURRENT_USER, KRB_REG_KEY, KRB_PURGED_VAL, "1");
    _ = rt.regDeleteValue(rt.HKEY_CURRENT_USER, KRB_REG_KEY, KRB_TICKETS_VAL);
    rt.println("\tTicket(s) purged!");
}

fn cmdSessions(logon_id: []const u8) void {
    var ubuf: [128]u8 = @splat(0);
    var dbuf: [128]u8 = @splat(0);
    const user = getCurrentUser(&ubuf);
    const domain = getCurrentDomain(&dbuf);

    printLogonHeader(logon_id);
    rt.println("Authenticated Logon Sessions:");
    rt.println("");
    rt.print("[0] Session 1 ");
    rt.print(logon_id);
    rt.print(" ");
    rt.print(domain);
    rt.print("\\");
    rt.print(user);
    rt.println(" Negotiate:Interactive");
    rt.println("[1] Session 0 0:0x3e7 NT AUTHORITY\\SYSTEM Kerberos:System");
    rt.println("");
}

fn cmdKcdCache(logon_id: []const u8) void {
    printLogonHeader(logon_id);
    rt.println("KCD Cache Entries: (0)");
    rt.println("");
}

fn cmdGetSpn(logon_id: []const u8, spn: []const u8) void {
    var ubuf: [128]u8 = @splat(0);
    var dbuf: [128]u8 = @splat(0);
    const user = getCurrentUser(&ubuf);
    const domain = getCurrentDomain(&dbuf);

    var cur_buf: [2048]u8 = @splat(0);
    const existing = rt.regQueryString(rt.HKEY_CURRENT_USER, KRB_REG_KEY, KRB_TICKETS_VAL, &cur_buf) orelse "";
    var already = false;
    var it = std.mem.splitScalar(u8, existing, ';');
    while (it.next()) |e| {
        if (e.len > 0 and rt.eqlIgnoreCase(e, spn)) {
            already = true;
            break;
        }
    }
    if (!already) {
        var new_buf: [2048]u8 = undefined;
        const updated = if (existing.len == 0)
            std.fmt.bufPrint(&new_buf, "{s}", .{spn}) catch spn
        else
            std.fmt.bufPrint(&new_buf, "{s};{s}", .{ existing, spn }) catch spn;
        _ = rt.regSetString(rt.HKEY_CURRENT_USER, KRB_REG_KEY, KRB_TICKETS_VAL, updated);
    }
    _ = rt.regSetString(rt.HKEY_CURRENT_USER, KRB_REG_KEY, KRB_PURGED_VAL, "0");

    printLogonHeader(logon_id);
    rt.print("A ticket to ");
    rt.print(spn);
    rt.println(" has been retrieved successfully.");
    rt.println("");
    printTicketEntry(0, user, domain, spn, "forwardable renewable pre_authent ok_as_delegate");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var logon_id: []const u8 = "0:0x3e7";
    var cmd: ?[]const u8 = null;
    var arg1: ?[]const u8 = null;
    var arg2: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "help")) {
            printUsage();
            rt.ExitProcess(0);
        }
        if (rt.eqlIgnoreCase(arg, "-li") or rt.eqlIgnoreCase(arg, "-lh")) {
            if (args.next()) |v| logon_id = v;
            continue;
        }
        if (cmd == null) {
            cmd = arg;
        } else if (arg1 == null) {
            arg1 = arg;
        } else if (arg2 == null) {
            arg2 = arg;
        }
    }

    const op = cmd orelse "tickets";

    if (rt.eqlIgnoreCase(op, "tickets")) {
        cmdTickets(logon_id);
        rt.ExitProcess(0);
    }
    if (rt.eqlIgnoreCase(op, "tgt")) {
        cmdTgt(logon_id);
        rt.ExitProcess(0);
    }
    if (rt.eqlIgnoreCase(op, "purge")) {
        cmdPurge(logon_id);
        rt.ExitProcess(0);
    }
    if (rt.eqlIgnoreCase(op, "sessions")) {
        cmdSessions(logon_id);
        rt.ExitProcess(0);
    }
    if (rt.eqlIgnoreCase(op, "kcd_cache")) {
        cmdKcdCache(logon_id);
        rt.ExitProcess(0);
    }
    if (rt.eqlIgnoreCase(op, "get")) {
        const spn = arg1 orelse {
            rt.eprintln("Error: klist get requires a target SPN (e.g. klist get host/server.domain).");
            rt.ExitProcess(1);
        };
        cmdGetSpn(logon_id, spn);
        rt.ExitProcess(0);
    }
    if (rt.eqlIgnoreCase(op, "add_bind")) {
        const dom = arg1 orelse {
            rt.eprintln("Error: klist add_bind requires <domain> <kdc>.");
            rt.ExitProcess(1);
        };
        const dc = arg2 orelse {
            rt.eprintln("Error: klist add_bind requires <domain> <kdc>.");
            rt.ExitProcess(1);
        };
        var bbuf: [256]u8 = undefined;
        const entry = std.fmt.bufPrint(&bbuf, "{s}={s}", .{ dom, dc }) catch "";
        _ = rt.regSetString(rt.HKEY_CURRENT_USER, KRB_REG_KEY, KRB_BIND_VAL, entry);
        rt.print("Added KDC binding: ");
        rt.println(entry);
        rt.ExitProcess(0);
    }
    if (rt.eqlIgnoreCase(op, "query_bind")) {
        var bbuf: [256]u8 = @splat(0);
        if (rt.regQueryString(rt.HKEY_CURRENT_USER, KRB_REG_KEY, KRB_BIND_VAL, &bbuf)) |b| {
            rt.print("Preferred KDC Binding: ");
            rt.println(b);
        } else {
            rt.println("No preferred KDC bindings configured.");
        }
        rt.ExitProcess(0);
    }
    if (rt.eqlIgnoreCase(op, "purge_bind")) {
        _ = rt.regDeleteValue(rt.HKEY_CURRENT_USER, KRB_REG_KEY, KRB_BIND_VAL);
        rt.println("Preferred KDC bindings purged.");
        rt.ExitProcess(0);
    }

    rt.eprint("Unknown command: ");
    rt.eprintln(op);
    rt.ExitProcess(1);
}
