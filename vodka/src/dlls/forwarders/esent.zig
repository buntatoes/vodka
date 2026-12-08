// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows PE esent.dll — Extensible Storage Engine (JET Blue) stateful API.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub const JET_errSuccess: i32 = 0;
pub const JET_errInvalidInstance: i32 = -1003;
pub const JET_errAlreadyInitialized: i32 = -1030;
pub const JET_errInvalidParameter: i32 = -1001;
pub const JET_errOutOfMemory: i32 = -1011;
pub const JET_errInvalidSesid: i32 = -1101;
pub const JET_errNotInTransaction: i32 = -1104;
pub const JET_errInvalidDatabaseId: i32 = -1201;
pub const JET_errDatabaseNotFound: i32 = -1203;
pub const JET_errDatabaseDuplicate: i32 = -1204;
pub const JET_errInvalidTableId: i32 = -1310;

const MAX_INSTANCES: usize = 8;
const MAX_SESSIONS: usize = 16;
const MAX_DATABASES: usize = 16;
const MAX_TABLES: usize = 32;

const INST_MAGIC: usize = 0x4A49_0000;
const SES_MAGIC: usize = 0x4A53_0000;
const DB_MAGIC: u32 = 0x4A44_0000;
const TBL_MAGIC: usize = 0x4A54_0000;

const JetInstanceSlot = struct {
    active: bool = false,
    initialized: bool = false,
    name: [64]u8 = @splat(0),
};

const JetSessionSlot = struct {
    active: bool = false,
    inst_idx: usize = 0,
    tx_depth: u32 = 0,
};

const JetDbSlot = struct {
    active: bool = false,
    opened: bool = false,
    ses_idx: usize = 0,
    path: [128]u8 = @splat(0),
    path_len: usize = 0,
};

const JetTableSlot = struct {
    active: bool = false,
    ses_idx: usize = 0,
    db_idx: usize = 0,
    name: [64]u8 = @splat(0),
};

var g_instances: [MAX_INSTANCES]JetInstanceSlot = @splat(.{});
var g_sessions: [MAX_SESSIONS]JetSessionSlot = @splat(.{});
var g_databases: [MAX_DATABASES]JetDbSlot = @splat(.{});
var g_tables: [MAX_TABLES]JetTableSlot = @splat(.{});

fn getInst(h: usize) ?struct { idx: usize, slot: *JetInstanceSlot } {
    if ((h & 0xFFFF_0000) != INST_MAGIC) return null;
    const idx = h & 0xFFFF;
    if (idx >= MAX_INSTANCES or !g_instances[idx].active) return null;
    return .{ .idx = idx, .slot = &g_instances[idx] };
}

fn getSes(h: usize) ?struct { idx: usize, slot: *JetSessionSlot } {
    if ((h & 0xFFFF_0000) != SES_MAGIC) return null;
    const idx = h & 0xFFFF;
    if (idx >= MAX_SESSIONS or !g_sessions[idx].active) return null;
    return .{ .idx = idx, .slot = &g_sessions[idx] };
}

fn getDb(dbid: u32) ?struct { idx: usize, slot: *JetDbSlot } {
    if ((dbid & 0xFFFF_0000) != DB_MAGIC) return null;
    const idx: usize = dbid & 0xFFFF;
    if (idx >= MAX_DATABASES or !g_databases[idx].active) return null;
    return .{ .idx = idx, .slot = &g_databases[idx] };
}

fn getTbl(h: usize) ?*JetTableSlot {
    if ((h & 0xFFFF_0000) != TBL_MAGIC) return null;
    const idx = h & 0xFFFF;
    if (idx >= MAX_TABLES or !g_tables[idx].active) return null;
    return &g_tables[idx];
}

fn createInstanceCommon(pinstance: ?*usize, name: []const u8) i32 {
    const out = pinstance orelse return JET_errInvalidParameter;
    for (&g_instances, 0..) |*slot, idx| {
        if (!slot.active) {
            slot.* = .{ .active = true, .initialized = false };
            const n = @min(name.len, slot.name.len - 1);
            @memcpy(slot.name[0..n], name[0..n]);
            slot.name[n] = 0;
            out.* = INST_MAGIC | idx;
            return JET_errSuccess;
        }
    }
    return JET_errOutOfMemory;
}

pub export fn JetCreateInstanceA(pinstance: ?*usize, sz_instance_name: ?[*:0]const u8) callconv(abi.win_cc) i32 {
    const name: []const u8 = if (sz_instance_name) |p| p[0..utf16.lenA(p)] else "DefaultInstance";
    return createInstanceCommon(pinstance, name);
}

pub export fn JetCreateInstanceW(pinstance: ?*usize, sz_instance_name: ?[*:0]const u16) callconv(abi.win_cc) i32 {
    var abuf: [64]u8 = @splat(0);
    const name: []const u8 = if (sz_instance_name) |w| blk: {
        const n = utf16.utf16ToAsciiBuf(w[0..utf16.lenW(w)], &abuf);
        break :blk abuf[0..n];
    } else "DefaultInstance";
    return createInstanceCommon(pinstance, name);
}

pub export fn JetInit(pinstance: ?*usize) callconv(abi.win_cc) i32 {
    const pinst = pinstance orelse return JET_errInvalidParameter;
    if (pinst.* == 0) {
        const rc = createInstanceCommon(pinst, "ImplicitInstance");
        if (rc != JET_errSuccess) return rc;
    }
    const inst = getInst(pinst.*) orelse return JET_errInvalidInstance;
    if (inst.slot.initialized) return JET_errAlreadyInitialized;
    inst.slot.initialized = true;
    return JET_errSuccess;
}

pub export fn JetTerm2(instance: usize, _: u32) callconv(abi.win_cc) i32 {
    const inst = getInst(instance) orelse return JET_errInvalidInstance;
    for (&g_sessions) |*s| {
        if (s.active and s.inst_idx == inst.idx) s.active = false;
    }
    inst.slot.active = false;
    inst.slot.initialized = false;
    return JET_errSuccess;
}

pub export fn JetTerm(instance: usize) callconv(abi.win_cc) i32 {
    return JetTerm2(instance, 0);
}

pub export fn JetBeginSession(
    instance: usize,
    psesid: ?*usize,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
) callconv(abi.win_cc) i32 {
    const inst = getInst(instance) orelse return JET_errInvalidInstance;
    if (!inst.slot.initialized) return JET_errInvalidInstance;
    const out = psesid orelse return JET_errInvalidParameter;
    for (&g_sessions, 0..) |*s, idx| {
        if (!s.active) {
            s.* = .{ .active = true, .inst_idx = inst.idx, .tx_depth = 0 };
            out.* = SES_MAGIC | idx;
            return JET_errSuccess;
        }
    }
    return JET_errOutOfMemory;
}

pub export fn JetEndSession(sesid: usize, _: u32) callconv(abi.win_cc) i32 {
    const ses = getSes(sesid) orelse return JET_errInvalidSesid;
    for (&g_tables) |*t| {
        if (t.active and t.ses_idx == ses.idx) t.active = false;
    }
    ses.slot.active = false;
    return JET_errSuccess;
}

fn createDbCommon(sesid: usize, path: []const u8, pdbid: ?*u32) i32 {
    const ses = getSes(sesid) orelse return JET_errInvalidSesid;
    const out = pdbid orelse return JET_errInvalidParameter;
    if (path.len == 0) return JET_errInvalidParameter;

    for (&g_databases) |*d| {
        if (d.active and utf16.eqlAsciiIgnoreCase(d.path[0..d.path_len], path)) {
            return JET_errDatabaseDuplicate;
        }
    }
    for (&g_databases, 0..) |*d, idx| {
        if (!d.active) {
            const n = @min(path.len, d.path.len - 1);
            d.* = .{ .active = true, .opened = true, .ses_idx = ses.idx, .path_len = n };
            @memcpy(d.path[0..n], path[0..n]);
            d.path[n] = 0;
            out.* = DB_MAGIC | @as(u32, @intCast(idx));
            return JET_errSuccess;
        }
    }
    return JET_errOutOfMemory;
}

pub export fn JetCreateDatabaseA(
    sesid: usize,
    sz_filename: ?[*:0]const u8,
    _: ?[*:0]const u8,
    pdbid: ?*u32,
    _: u32,
) callconv(abi.win_cc) i32 {
    const fname = sz_filename orelse return JET_errInvalidParameter;
    return createDbCommon(sesid, fname[0..utf16.lenA(fname)], pdbid);
}

pub export fn JetCreateDatabaseW(
    sesid: usize,
    sz_filename: ?[*:0]const u16,
    _: ?[*:0]const u16,
    pdbid: ?*u32,
    _: u32,
) callconv(abi.win_cc) i32 {
    const w = sz_filename orelse return JET_errInvalidParameter;
    var abuf: [128]u8 = @splat(0);
    const n = utf16.utf16ToAsciiBuf(w[0..utf16.lenW(w)], &abuf);
    return createDbCommon(sesid, abuf[0..n], pdbid);
}

fn openDbCommon(sesid: usize, path: []const u8, pdbid: ?*u32) i32 {
    const ses = getSes(sesid) orelse return JET_errInvalidSesid;
    const out = pdbid orelse return JET_errInvalidParameter;
    if (path.len == 0) return JET_errInvalidParameter;

    for (&g_databases, 0..) |*d, idx| {
        if (d.active and utf16.eqlAsciiIgnoreCase(d.path[0..d.path_len], path)) {
            d.opened = true;
            d.ses_idx = ses.idx;
            out.* = DB_MAGIC | @as(u32, @intCast(idx));
            return JET_errSuccess;
        }
    }
    return JET_errDatabaseNotFound;
}

pub export fn JetOpenDatabaseA(
    sesid: usize,
    sz_filename: ?[*:0]const u8,
    _: ?[*:0]const u8,
    pdbid: ?*u32,
    _: u32,
) callconv(abi.win_cc) i32 {
    const fname = sz_filename orelse return JET_errInvalidParameter;
    return openDbCommon(sesid, fname[0..utf16.lenA(fname)], pdbid);
}

pub export fn JetOpenDatabaseW(
    sesid: usize,
    sz_filename: ?[*:0]const u16,
    _: ?[*:0]const u16,
    pdbid: ?*u32,
    _: u32,
) callconv(abi.win_cc) i32 {
    const w = sz_filename orelse return JET_errInvalidParameter;
    var abuf: [128]u8 = @splat(0);
    const n = utf16.utf16ToAsciiBuf(w[0..utf16.lenW(w)], &abuf);
    return openDbCommon(sesid, abuf[0..n], pdbid);
}

pub export fn JetCloseDatabase(sesid: usize, dbid: u32, _: u32) callconv(abi.win_cc) i32 {
    _ = getSes(sesid) orelse return JET_errInvalidSesid;
    const db = getDb(dbid) orelse return JET_errInvalidDatabaseId;
    db.slot.opened = false;
    return JET_errSuccess;
}

pub export fn JetBeginTransaction(sesid: usize) callconv(abi.win_cc) i32 {
    const ses = getSes(sesid) orelse return JET_errInvalidSesid;
    ses.slot.tx_depth += 1;
    return JET_errSuccess;
}

pub export fn JetCommitTransaction(sesid: usize, _: u32) callconv(abi.win_cc) i32 {
    const ses = getSes(sesid) orelse return JET_errInvalidSesid;
    if (ses.slot.tx_depth == 0) return JET_errNotInTransaction;
    ses.slot.tx_depth -= 1;
    return JET_errSuccess;
}

pub export fn JetRollback(sesid: usize, grbit: u32) callconv(abi.win_cc) i32 {
    const ses = getSes(sesid) orelse return JET_errInvalidSesid;
    if (ses.slot.tx_depth == 0) return JET_errNotInTransaction;
    // JET_bitRollbackAll = 0x1
    if ((grbit & 0x1) != 0) {
        ses.slot.tx_depth = 0;
    } else {
        ses.slot.tx_depth -= 1;
    }
    return JET_errSuccess;
}

pub export fn JetOpenTable(
    sesid: usize,
    dbid: u32,
    sz_table_name: ?[*:0]const u8,
    _: ?*const anyopaque,
    _: u32,
    _: u32,
    ptableid: ?*usize,
) callconv(abi.win_cc) i32 {
    const ses = getSes(sesid) orelse return JET_errInvalidSesid;
    const db = getDb(dbid) orelse return JET_errInvalidDatabaseId;
    if (!db.slot.opened) return JET_errInvalidDatabaseId;
    const tname = sz_table_name orelse return JET_errInvalidParameter;
    const out = ptableid orelse return JET_errInvalidParameter;
    const tlen = utf16.lenA(tname);
    if (tlen == 0) return JET_errInvalidParameter;

    for (&g_tables, 0..) |*t, idx| {
        if (!t.active) {
            const n = @min(tlen, t.name.len - 1);
            t.* = .{ .active = true, .ses_idx = ses.idx, .db_idx = db.idx };
            @memcpy(t.name[0..n], tname[0..n]);
            t.name[n] = 0;
            out.* = TBL_MAGIC | idx;
            return JET_errSuccess;
        }
    }
    return JET_errOutOfMemory;
}

pub export fn JetCloseTable(sesid: usize, tableid: usize) callconv(abi.win_cc) i32 {
    _ = getSes(sesid) orelse return JET_errInvalidSesid;
    const tbl = getTbl(tableid) orelse return JET_errInvalidTableId;
    tbl.active = false;
    return JET_errSuccess;
}

test "esent stateful instance, session, database, nested transactions, and table tracking" {
    var inst: usize = 0;
    try std.testing.expectEqual(JET_errSuccess, JetCreateInstanceA(&inst, "VodkaEse"));
    try std.testing.expectEqual(JET_errSuccess, JetInit(&inst));
    try std.testing.expectEqual(JET_errAlreadyInitialized, JetInit(&inst));

    var ses: usize = 0;
    try std.testing.expectEqual(JET_errSuccess, JetBeginSession(inst, &ses, null, null));

    // Transaction depth checks
    try std.testing.expectEqual(JET_errNotInTransaction, JetCommitTransaction(ses, 0));
    try std.testing.expectEqual(JET_errSuccess, JetBeginTransaction(ses));
    try std.testing.expectEqual(JET_errSuccess, JetBeginTransaction(ses));
    try std.testing.expectEqual(JET_errSuccess, JetCommitTransaction(ses, 0));
    try std.testing.expectEqual(JET_errSuccess, JetRollback(ses, 0));
    try std.testing.expectEqual(JET_errNotInTransaction, JetRollback(ses, 0));

    // Database create / reopen / close
    var dbid: u32 = 0;
    try std.testing.expectEqual(JET_errDatabaseNotFound, JetOpenDatabaseA(ses, "store.edb", null, &dbid, 0));
    try std.testing.expectEqual(JET_errSuccess, JetCreateDatabaseA(ses, "store.edb", null, &dbid, 0));
    try std.testing.expectEqual(JET_errDatabaseDuplicate, JetCreateDatabaseA(ses, "store.edb", null, &dbid, 0));

    var tbl: usize = 0;
    try std.testing.expectEqual(JET_errSuccess, JetOpenTable(ses, dbid, "MSysObjects", null, 0, 0, &tbl));
    try std.testing.expectEqual(JET_errSuccess, JetCloseTable(ses, tbl));
    try std.testing.expectEqual(JET_errInvalidTableId, JetCloseTable(ses, tbl));

    try std.testing.expectEqual(JET_errSuccess, JetCloseDatabase(ses, dbid, 0));
    try std.testing.expectEqual(JET_errSuccess, JetOpenDatabaseA(ses, "store.edb", null, &dbid, 0));
    try std.testing.expectEqual(JET_errSuccess, JetCloseDatabase(ses, dbid, 0));

    try std.testing.expectEqual(JET_errSuccess, JetEndSession(ses, 0));
    try std.testing.expectEqual(JET_errSuccess, JetTerm(inst));
}
