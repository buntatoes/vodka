// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE winsqlite3.dll (SQLite3 C-API Compatibility Engine).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const SQLITE_OK: i32 = 0;
pub const SQLITE_ERROR: i32 = 1;
pub const SQLITE_ABORT: i32 = 4;
pub const SQLITE_NOMEM: i32 = 7;
pub const SQLITE_CANTOPEN: i32 = 14;
pub const SQLITE_MISUSE: i32 = 21;
pub const SQLITE_ROW: i32 = 100;
pub const SQLITE_DONE: i32 = 101;

pub const ExecCallback = *const fn (
    ?*anyopaque,
    i32,
    ?[*]?[*:0]u8,
    ?[*]?[*:0]u8,
) callconv(.c) i32;

const VERSION_STR: [*:0]const u8 = "3.46.0";
const SOURCE_ID_STR: [*:0]const u8 = "2024-05-23 13:25:27 vodka-cleanroom-sqlite3";

const MAX_DBS = 16;
const MAX_STMTS = 32;

const SqliteDb = struct {
    active: bool = false,
    filename: [128]u8 = @splat(0),
    last_err: i32 = SQLITE_OK,
    changes: i32 = 0,
    last_rowid: i64 = 0,
    user_version: i32 = 0,
    foreign_keys: i32 = 0,
    journal_mode: [16]u8 = @splat(0),
};

const SqliteStmt = struct {
    active: bool = false,
    db: ?*SqliteDb = null,
    col_count: i32 = 0,
    has_row: bool = false,
    stepped: bool = false,
    col_name: [32]u8 = @splat(0),
    col_val: [64]u8 = @splat(0),
};

var g_dbs: [MAX_DBS]SqliteDb = @splat(.{});
var g_stmts: [MAX_STMTS]SqliteStmt = @splat(.{});

fn getDb(ptr: ?*anyopaque) ?*SqliteDb {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_dbs[0]);
    const end = base + @sizeOf(@TypeOf(g_dbs));
    if (addr < base or addr >= end) return null;
    if ((addr - base) % @sizeOf(SqliteDb) != 0) return null;
    const db: *SqliteDb = @ptrCast(@alignCast(p));
    return if (db.active) db else null;
}

fn getStmt(ptr: ?*anyopaque) ?*SqliteStmt {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_stmts[0]);
    const end = base + @sizeOf(@TypeOf(g_stmts));
    if (addr < base or addr >= end) return null;
    if ((addr - base) % @sizeOf(SqliteStmt) != 0) return null;
    const st: *SqliteStmt = @ptrCast(@alignCast(p));
    return if (st.active) st else null;
}

fn trimSql(raw: []const u8) []const u8 {
    return std.mem.trim(u8, raw, " \t\r\n;");
}

fn startsWithIgnoreCase(hay: []const u8, prefix: []const u8) bool {
    if (hay.len < prefix.len) return false;
    return utf16.eqlAsciiIgnoreCase(hay[0..prefix.len], prefix);
}

fn setZ(dst: []u8, src: []const u8) void {
    const n = @min(src.len, dst.len - 1);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
}

fn compileIntoStmt(db: *SqliteDb, st: *SqliteStmt, raw_sql: []const u8) i32 {
    const sql = trimSql(raw_sql);
    st.db = db;
    st.stepped = false;
    st.has_row = false;
    st.col_count = 0;
    st.col_name[0] = 0;
    st.col_val[0] = 0;

    if (sql.len == 0) {
        db.last_err = SQLITE_OK;
        return SQLITE_OK;
    }

    if (startsWithIgnoreCase(sql, "SELECT ")) {
        const expr = std.mem.trim(u8, sql[7..], " \t\r\n");
        st.col_count = 1;
        st.has_row = true;
        setZ(&st.col_name, expr);
        if (utf16.eqlAsciiIgnoreCase(expr, "sqlite_version()")) {
            setZ(&st.col_val, "3.46.0");
        } else if (expr.len >= 2 and expr[0] == '\'' and expr[expr.len - 1] == '\'') {
            setZ(&st.col_val, expr[1 .. expr.len - 1]);
        } else {
            const parsed = std.fmt.parseInt(i64, expr, 10) catch null;
            if (parsed) |num| {
                var tmp: [32]u8 = undefined;
                const s = std.fmt.bufPrint(&tmp, "{d}", .{num}) catch "0";
                setZ(&st.col_val, s);
            } else {
                setZ(&st.col_val, expr);
            }
        }
        db.last_err = SQLITE_OK;
        return SQLITE_OK;
    }

    if (startsWithIgnoreCase(sql, "PRAGMA ")) {
        const rest = std.mem.trim(u8, sql[7..], " \t\r\n");
        if (startsWithIgnoreCase(rest, "user_version")) {
            const after = std.mem.trim(u8, rest[12..], " \t\r\n");
            if (after.len > 0 and after[0] == '=') {
                const vstr = std.mem.trim(u8, after[1..], " \t\r\n");
                db.user_version = std.fmt.parseInt(i32, vstr, 10) catch db.user_version;
            } else {
                st.col_count = 1;
                st.has_row = true;
                setZ(&st.col_name, "user_version");
                var tmp: [32]u8 = undefined;
                const s = std.fmt.bufPrint(&tmp, "{d}", .{db.user_version}) catch "0";
                setZ(&st.col_val, s);
            }
            db.last_err = SQLITE_OK;
            return SQLITE_OK;
        }
        if (startsWithIgnoreCase(rest, "foreign_keys")) {
            const after = std.mem.trim(u8, rest[12..], " \t\r\n");
            if (after.len > 0 and after[0] == '=') {
                const vstr = std.mem.trim(u8, after[1..], " \t\r\n");
                db.foreign_keys = if (utf16.eqlAsciiIgnoreCase(vstr, "ON") or std.mem.eql(u8, vstr, "1")) 1 else 0;
            } else {
                st.col_count = 1;
                st.has_row = true;
                setZ(&st.col_name, "foreign_keys");
                setZ(&st.col_val, if (db.foreign_keys != 0) "1" else "0");
            }
            db.last_err = SQLITE_OK;
            return SQLITE_OK;
        }
        if (startsWithIgnoreCase(rest, "journal_mode")) {
            const after = std.mem.trim(u8, rest[12..], " \t\r\n");
            if (after.len > 0 and after[0] == '=') {
                const vstr = std.mem.trim(u8, after[1..], " \t\r\n'\"");
                setZ(&db.journal_mode, vstr);
            }
            st.col_count = 1;
            st.has_row = true;
            setZ(&st.col_name, "journal_mode");
            const jlen = utf16.lenA(@ptrCast(&db.journal_mode[0]));
            setZ(&st.col_val, db.journal_mode[0..jlen]);
            db.last_err = SQLITE_OK;
            return SQLITE_OK;
        }
        db.last_err = SQLITE_OK;
        return SQLITE_OK;
    }

    if (startsWithIgnoreCase(sql, "INSERT ")) {
        db.changes = 1;
        db.last_rowid += 1;
        db.last_err = SQLITE_OK;
        return SQLITE_OK;
    }
    if (startsWithIgnoreCase(sql, "UPDATE ") or startsWithIgnoreCase(sql, "DELETE ")) {
        db.changes = 1;
        db.last_err = SQLITE_OK;
        return SQLITE_OK;
    }
    if (startsWithIgnoreCase(sql, "CREATE ") or startsWithIgnoreCase(sql, "DROP ") or
        startsWithIgnoreCase(sql, "BEGIN") or startsWithIgnoreCase(sql, "COMMIT") or
        startsWithIgnoreCase(sql, "ROLLBACK"))
    {
        db.last_err = SQLITE_OK;
        return SQLITE_OK;
    }

    db.last_err = SQLITE_ERROR;
    return SQLITE_ERROR;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn sqlite3_libversion() callconv(.c) [*:0]const u8 {
    return VERSION_STR;
}

pub export fn sqlite3_libversion_number() callconv(.c) i32 {
    return 3046000;
}

pub export fn sqlite3_sourceid() callconv(.c) [*:0]const u8 {
    return SOURCE_ID_STR;
}

pub export fn sqlite3_threadsafe() callconv(.c) i32 {
    return 1;
}

pub export fn sqlite3_open_v2(
    filename: ?[*:0]const u8,
    ppDb: ?*?*anyopaque,
    _: i32,
    _: ?[*:0]const u8,
) callconv(.c) i32 {
    const out = ppDb orelse return SQLITE_MISUSE;
    out.* = null;
    for (&g_dbs) |*db| {
        if (!db.active) {
            db.* = .{ .active = true };
            setZ(&db.journal_mode, "memory");
            if (filename) |fn_ptr| {
                const flen = utf16.lenA(fn_ptr);
                setZ(&db.filename, fn_ptr[0..flen]);
            }
            out.* = db;
            return SQLITE_OK;
        }
    }
    return SQLITE_NOMEM;
}

pub export fn sqlite3_open(filename: ?[*:0]const u8, ppDb: ?*?*anyopaque) callconv(.c) i32 {
    return sqlite3_open_v2(filename, ppDb, 6, null);
}

pub export fn sqlite3_close(db_ptr: ?*anyopaque) callconv(.c) i32 {
    if (db_ptr == null) return SQLITE_OK;
    const db = getDb(db_ptr) orelse return SQLITE_MISUSE;
    for (&g_stmts) |*st| {
        if (st.active and st.db == db) st.active = false;
    }
    db.active = false;
    return SQLITE_OK;
}

pub export fn sqlite3_close_v2(db_ptr: ?*anyopaque) callconv(.c) i32 {
    return sqlite3_close(db_ptr);
}

pub export fn sqlite3_prepare_v2(
    db_ptr: ?*anyopaque,
    zSql: ?[*]const u8,
    nByte: i32,
    ppStmt: ?*?*anyopaque,
    pzTail: ?*?[*]const u8,
) callconv(.c) i32 {
    const out = ppStmt orelse return SQLITE_MISUSE;
    out.* = null;
    if (pzTail) |t| t.* = null;
    const db = getDb(db_ptr) orelse return SQLITE_MISUSE;
    const sql_ptr = zSql orelse return SQLITE_ERROR;

    var len: usize = 0;
    if (nByte < 0) {
        while (sql_ptr[len] != 0 and len < 4096) : (len += 1) {}
    } else {
        len = @intCast(nByte);
    }

    var stmt_end = len;
    for (0..len) |i| {
        if (sql_ptr[i] == ';') {
            stmt_end = i + 1;
            break;
        }
    }
    if (pzTail) |t| t.* = sql_ptr + stmt_end;

    for (&g_stmts) |*st| {
        if (!st.active) {
            st.* = .{ .active = true };
            const rc = compileIntoStmt(db, st, sql_ptr[0..stmt_end]);
            if (rc != SQLITE_OK) {
                st.active = false;
                return rc;
            }
            out.* = st;
            return SQLITE_OK;
        }
    }
    db.last_err = SQLITE_NOMEM;
    return SQLITE_NOMEM;
}

pub export fn sqlite3_step(stmt_ptr: ?*anyopaque) callconv(.c) i32 {
    const st = getStmt(stmt_ptr) orelse return SQLITE_MISUSE;
    if (st.has_row and !st.stepped) {
        st.stepped = true;
        return SQLITE_ROW;
    }
    return SQLITE_DONE;
}

pub export fn sqlite3_finalize(stmt_ptr: ?*anyopaque) callconv(.c) i32 {
    if (stmt_ptr == null) return SQLITE_OK;
    const st = getStmt(stmt_ptr) orelse return SQLITE_MISUSE;
    st.active = false;
    return SQLITE_OK;
}

pub export fn sqlite3_column_count(stmt_ptr: ?*anyopaque) callconv(.c) i32 {
    const st = getStmt(stmt_ptr) orelse return 0;
    return st.col_count;
}

pub export fn sqlite3_exec(
    db_ptr: ?*anyopaque,
    sql: ?[*:0]const u8,
    callback: ?ExecCallback,
    arg: ?*anyopaque,
    errmsg: ?*?[*]u8,
) callconv(.c) i32 {
    if (errmsg) |e| e.* = null;
    const db = getDb(db_ptr) orelse return SQLITE_MISUSE;
    const s_ptr = sql orelse return SQLITE_OK;
    const full_len = utf16.lenA(s_ptr);
    var offset: usize = 0;

    while (offset < full_len) {
        var stmt_ptr: ?*anyopaque = null;
        var tail: ?[*]const u8 = null;
        const rem: i32 = @intCast(full_len - offset);
        const rc = sqlite3_prepare_v2(db_ptr, s_ptr + offset, rem, &stmt_ptr, &tail);
        if (rc != SQLITE_OK) return rc;
        if (stmt_ptr) |sp| {
            const st = getStmt(sp).?;
            while (sqlite3_step(sp) == SQLITE_ROW) {
                if (callback) |cb| {
                    var vals = [_]?[*:0]u8{@ptrCast(&st.col_val[0])};
                    var names = [_]?[*:0]u8{@ptrCast(&st.col_name[0])};
                    if (cb(arg, st.col_count, &vals, &names) != 0) {
                        _ = sqlite3_finalize(sp);
                        db.last_err = SQLITE_ABORT;
                        return SQLITE_ABORT;
                    }
                }
            }
            _ = sqlite3_finalize(sp);
        }
        if (tail) |tp| {
            const next_off = @intFromPtr(tp) - @intFromPtr(s_ptr);
            if (next_off <= offset) break;
            offset = next_off;
        } else {
            break;
        }
    }
    return SQLITE_OK;
}

pub export fn sqlite3_errstr(code: i32) callconv(.c) [*:0]const u8 {
    return switch (code) {
        SQLITE_OK => "not an error",
        SQLITE_ERROR => "SQL logic error",
        SQLITE_ABORT => "query aborted",
        SQLITE_NOMEM => "out of memory",
        SQLITE_CANTOPEN => "unable to open database file",
        SQLITE_MISUSE => "bad parameter or other API misuse",
        SQLITE_ROW => "another row available",
        SQLITE_DONE => "no more rows available",
        else => "unknown error",
    };
}

pub export fn sqlite3_errcode(db_ptr: ?*anyopaque) callconv(.c) i32 {
    const db = getDb(db_ptr) orelse return SQLITE_MISUSE;
    return db.last_err;
}

pub export fn sqlite3_extended_errcode(db_ptr: ?*anyopaque) callconv(.c) i32 {
    return sqlite3_errcode(db_ptr);
}

pub export fn sqlite3_errmsg(db_ptr: ?*anyopaque) callconv(.c) [*:0]const u8 {
    const db = getDb(db_ptr) orelse return sqlite3_errstr(SQLITE_MISUSE);
    return sqlite3_errstr(db.last_err);
}

pub export fn sqlite3_changes(db_ptr: ?*anyopaque) callconv(.c) i32 {
    const db = getDb(db_ptr) orelse return 0;
    return db.changes;
}

pub export fn sqlite3_last_insert_rowid(db_ptr: ?*anyopaque) callconv(.c) i64 {
    const db = getDb(db_ptr) orelse return 0;
    return db.last_rowid;
}

test "winsqlite3 version, PRAGMA, SELECT 1, exec callback, and DML counters" {
    try std.testing.expectEqualStrings("3.46.0", std.mem.span(sqlite3_libversion()));
    try std.testing.expectEqual(@as(i32, 3046000), sqlite3_libversion_number());
    try std.testing.expectEqual(@as(i32, 1), sqlite3_threadsafe());

    var db: ?*anyopaque = null;
    try std.testing.expectEqual(SQLITE_OK, sqlite3_open(":memory:", &db));
    try std.testing.expect(db != null);

    var stmt: ?*anyopaque = null;
    try std.testing.expectEqual(SQLITE_OK, sqlite3_prepare_v2(db, "SELECT 1", -1, &stmt, null));
    try std.testing.expectEqual(@as(i32, 1), sqlite3_column_count(stmt));
    try std.testing.expectEqual(SQLITE_ROW, sqlite3_step(stmt));
    try std.testing.expectEqual(SQLITE_DONE, sqlite3_step(stmt));
    try std.testing.expectEqual(SQLITE_OK, sqlite3_finalize(stmt));

    const Ctx = struct {
        seen_rows: i32 = 0,
        last_val: [32]u8 = @splat(0),
        fn onRow(arg: ?*anyopaque, cols: i32, vals: ?[*]?[*:0]u8, _: ?[*]?[*:0]u8) callconv(.c) i32 {
            const self: *@This() = @ptrCast(@alignCast(arg.?));
            self.seen_rows += 1;
            if (cols > 0 and vals != null and vals.?[0] != null) {
                const s = std.mem.span(vals.?[0].?);
                setZ(&self.last_val, s);
            }
            return 0;
        }
    };

    var ctx = Ctx{};
    try std.testing.expectEqual(
        SQLITE_OK,
        sqlite3_exec(db, "PRAGMA user_version = 7; PRAGMA user_version;", Ctx.onRow, &ctx, null),
    );
    try std.testing.expectEqual(@as(i32, 1), ctx.seen_rows);
    try std.testing.expectEqualStrings("7", std.mem.span(@as([*:0]const u8, @ptrCast(&ctx.last_val[0]))));

    try std.testing.expectEqual(SQLITE_OK, sqlite3_exec(db, "INSERT INTO t VALUES (1);", null, null, null));
    try std.testing.expectEqual(@as(i32, 1), sqlite3_changes(db));
    try std.testing.expectEqual(@as(i64, 1), sqlite3_last_insert_rowid(db));
    try std.testing.expectEqual(SQLITE_OK, sqlite3_close_v2(db));
}
