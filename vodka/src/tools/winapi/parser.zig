// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-winapi: Pure-Zig multi-format source & API signature parser
// (Zig exports, C Win32 headers, .spec export tables, and .api/.dat databases).

const std = @import("std");
const types = @import("types.zig");

pub const SourceKind = enum {
    zig,
    c_header,
    spec,
    api_db,
};

pub const Param = struct {
    name: []const u8,
    type_name: []const u8,
    type_info: types.WinTypeInfo,

    pub fn deinit(self: *Param, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        allocator.free(self.type_name);
    }
};

pub const ExportDecl = struct {
    name: []const u8,
    file: []const u8,
    line: u32,
    source_kind: SourceKind,
    calling_conv: types.CallingConv = .winapi,
    raw_cc: []const u8,
    return_type: []const u8,
    return_info: types.WinTypeInfo,
    params: std.ArrayList(Param) = .empty,
    doc_comment: []const u8,
    ordinal: ?u16 = null,
    target_symbol: ?[]const u8 = null,
    is_stub: bool = false,
    is_varargs: bool = false,

    pub fn deinit(self: *ExportDecl, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        allocator.free(self.file);
        allocator.free(self.raw_cc);
        allocator.free(self.return_type);
        for (self.params.items) |*p| p.deinit(allocator);
        self.params.deinit(allocator);
        allocator.free(self.doc_comment);
        if (self.target_symbol) |ts| allocator.free(ts);
    }
};

pub const ApiStructDef = struct {
    name: []const u8,
    pack_align: u32 = 0,
    fields: std.ArrayList(types.FieldDef) = .empty,

    pub fn deinit(self: *ApiStructDef, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        for (self.fields.items) |f| {
            allocator.free(f.name);
            allocator.free(f.type_name);
        }
        self.fields.deinit(allocator);
    }
};

pub const ApiDatabase = struct {
    structs: std.ArrayList(ApiStructDef) = .empty,
    functions: std.ArrayList(ExportDecl) = .empty,

    pub fn deinit(self: *ApiDatabase, allocator: std.mem.Allocator) void {
        for (self.structs.items) |*s| s.deinit(allocator);
        self.structs.deinit(allocator);
        for (self.functions.items) |*f| f.deinit(allocator);
        self.functions.deinit(allocator);
    }
};

pub fn freeExportList(allocator: std.mem.Allocator, list: *std.ArrayList(ExportDecl)) void {
    for (list.items) |*item| item.deinit(allocator);
    list.deinit(allocator);
}

fn isIdentChar(ch: u8) bool {
    return (ch >= 'a' and ch <= 'z') or (ch >= 'A' and ch <= 'Z') or (ch >= '0' and ch <= '9') or ch == '_';
}

fn countLineAt(source: []const u8, byte_idx: usize) u32 {
    var line: u32 = 1;
    const limit = @min(byte_idx, source.len);
    for (source[0..limit]) |ch| {
        if (ch == '\n') line += 1;
    }
    return line;
}

fn skipWs(s: []const u8, start: usize) usize {
    var i = start;
    while (i < s.len and (s[i] == ' ' or s[i] == '\t' or s[i] == '\r' or s[i] == '\n')) : (i += 1) {}
    return i;
}

fn findMatchingParen(s: []const u8, open_pos: usize) ?usize {
    if (open_pos >= s.len or s[open_pos] != '(') return null;
    var depth: usize = 0;
    var i = open_pos;
    var in_str = false;
    while (i < s.len) : (i += 1) {
        const ch = s[i];
        if (ch == '"' and (i == 0 or s[i - 1] != '\\')) {
            in_str = !in_str;
            continue;
        }
        if (in_str) continue;
        if (ch == '(') {
            depth += 1;
        } else if (ch == ')') {
            depth -= 1;
            if (depth == 0) return i;
        }
    }
    return null;
}

/// Extracts consecutive `///` doc-comment lines immediately preceding `decl_offset`.
fn extractPrecedingDocComment(allocator: std.mem.Allocator, source: []const u8, decl_offset: usize) ![]u8 {
    // Find start of declaration's line
    var line_start = decl_offset;
    while (line_start > 0 and source[line_start - 1] != '\n') : (line_start -= 1) {}

    var doc_lines: std.ArrayList([]const u8) = .empty;
    defer doc_lines.deinit(allocator);

    var cur_end = line_start;
    while (cur_end > 0) {
        // Move past previous '\n'
        var prev_end = cur_end - 1;
        if (prev_end > 0 and source[prev_end - 1] == '\r') prev_end -= 1;
        var prev_start = prev_end;
        while (prev_start > 0 and source[prev_start - 1] != '\n') : (prev_start -= 1) {}

        const trimmed = std.mem.trim(u8, source[prev_start..prev_end], " \t");
        if (std.mem.startsWith(u8, trimmed, "///")) {
            const text = std.mem.trim(u8, trimmed[3..], " \t");
            try doc_lines.append(allocator, text);
            cur_end = prev_start;
        } else {
            break;
        }
    }

    if (doc_lines.items.len == 0) return try allocator.dupe(u8, "");

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    var idx = doc_lines.items.len;
    while (idx > 0) {
        idx -= 1;
        if (out.items.len > 0) try out.append(allocator, ' ');
        try out.appendSlice(allocator, doc_lines.items[idx]);
    }
    return try out.toOwnedSlice(allocator);
}

// ---------------------------------------------------------------------------
// 1. Zig Export Scanner
// ---------------------------------------------------------------------------

/// Parses all `pub export fn Name(param: Type, ...) callconv(cc) RetType` declarations
/// in a Zig source file, including immediately preceding `///` doc comments.
pub fn parseZigExports(
    allocator: std.mem.Allocator,
    source: []const u8,
    filename: []const u8,
) !std.ArrayList(ExportDecl) {
    var result: std.ArrayList(ExportDecl) = .empty;
    errdefer freeExportList(allocator, &result);

    var pos: usize = 0;
    while (pos < source.len) {
        // Skip single-line comments
        if (pos + 1 < source.len and source[pos] == '/' and source[pos + 1] == '/') {
            while (pos < source.len and source[pos] != '\n') : (pos += 1) {}
            continue;
        }
        // Skip double-quoted string literals
        if (source[pos] == '"') {
            pos += 1;
            while (pos < source.len) : (pos += 1) {
                if (source[pos] == '\\' and pos + 1 < source.len) {
                    pos += 1;
                    continue;
                }
                if (source[pos] == '"') {
                    pos += 1;
                    break;
                }
            }
            continue;
        }

        // Look for `pub export fn ` or `export fn ` at word boundary
        const is_pub_export = std.mem.startsWith(u8, source[pos..], "pub export fn");
        const is_plain_export = !is_pub_export and std.mem.startsWith(u8, source[pos..], "export fn");
        if (is_pub_export or is_plain_export) {
            const kw_len: usize = if (is_pub_export) 13 else 9;
            const boundary_before = (pos == 0 or !isIdentChar(source[pos - 1]));
            const boundary_after = (pos + kw_len < source.len and !isIdentChar(source[pos + kw_len]));
            if (boundary_before and boundary_after) {
                const decl_start = pos;
                const line_no = countLineAt(source, decl_start);
                var cur = skipWs(source, pos + kw_len);

                // Parse function name (supports @"name" too)
                var fn_name: []const u8 = "";
                if (cur + 2 < source.len and source[cur] == '@' and source[cur + 1] == '"') {
                    cur += 2;
                    const name_start = cur;
                    while (cur < source.len and source[cur] != '"') : (cur += 1) {}
                    fn_name = source[name_start..cur];
                    if (cur < source.len) cur += 1;
                } else {
                    const name_start = cur;
                    while (cur < source.len and isIdentChar(source[cur])) : (cur += 1) {}
                    fn_name = source[name_start..cur];
                }

                cur = skipWs(source, cur);
                if (fn_name.len == 0 or cur >= source.len or source[cur] != '(') {
                    pos += kw_len;
                    continue;
                }

                const close_paren = findMatchingParen(source, cur) orelse {
                    pos += kw_len;
                    continue;
                };
                const param_slice = source[cur + 1 .. close_paren];
                cur = skipWs(source, close_paren + 1);

                // Optional `callconv(...)`
                var raw_cc: []const u8 = "c";
                var cc: types.CallingConv = .c;
                if (std.mem.startsWith(u8, source[cur..], "callconv")) {
                    const cc_open = skipWs(source, cur + 8);
                    if (cc_open < source.len and source[cc_open] == '(') {
                        if (findMatchingParen(source, cc_open)) |cc_close| {
                            raw_cc = std.mem.trim(u8, source[cc_open + 1 .. cc_close], " \t\r\n");
                            cc = types.CallingConv.fromString(raw_cc) orelse .c;
                            cur = skipWs(source, cc_close + 1);
                        }
                    }
                }

                // Return type extends until `{` or `;`
                const ret_start = cur;
                var ret_end = cur;
                while (ret_end < source.len and source[ret_end] != '{' and source[ret_end] != ';') : (ret_end += 1) {}
                const ret_raw = std.mem.trim(u8, source[ret_start..ret_end], " \t\r\n");

                const doc = try extractPrecedingDocComment(allocator, source, decl_start);
                errdefer allocator.free(doc);

                var decl = ExportDecl{
                    .name = try allocator.dupe(u8, fn_name),
                    .file = try allocator.dupe(u8, filename),
                    .line = line_no,
                    .source_kind = .zig,
                    .calling_conv = cc,
                    .raw_cc = try allocator.dupe(u8, raw_cc),
                    .return_type = try allocator.dupe(u8, ret_raw),
                    .return_info = types.resolveType(ret_raw),
                    .doc_comment = doc,
                };
                errdefer decl.deinit(allocator);

                try parseZigParamList(allocator, param_slice, &decl);
                try result.append(allocator, decl);

                pos = ret_end;
                continue;
            }
        }
        pos += 1;
    }

    return result;
}

fn parseZigParamList(allocator: std.mem.Allocator, raw: []const u8, decl: *ExportDecl) !void {
    var start: usize = 0;
    var depth: usize = 0;
    var i: usize = 0;
    while (i <= raw.len) : (i += 1) {
        const at_end = (i == raw.len);
        const ch: u8 = if (at_end) ',' else raw[i];
        if (!at_end) {
            if (ch == '(' or ch == '[' or ch == '{') depth += 1 else if ((ch == ')' or ch == ']' or ch == '}') and depth > 0) depth -= 1;
        }
        if (ch == ',' and depth == 0) {
            const seg = stripInlineComment(raw[start..i]);
            const trimmed = std.mem.trim(u8, seg, " \t\r\n");
            if (trimmed.len > 0) {
                if (std.mem.eql(u8, trimmed, "...")) {
                    decl.is_varargs = true;
                } else if (std.mem.indexOfScalar(u8, trimmed, ':')) |colon| {
                    var pname = std.mem.trim(u8, trimmed[0..colon], " \t\r\n");
                    if (std.mem.startsWith(u8, pname, "noalias ")) pname = std.mem.trim(u8, pname[8..], " \t");
                    const ptype = std.mem.trim(u8, trimmed[colon + 1 ..], " \t\r\n");
                    try decl.params.append(allocator, .{
                        .name = try allocator.dupe(u8, pname),
                        .type_name = try allocator.dupe(u8, ptype),
                        .type_info = types.resolveType(ptype),
                    });
                }
            }
            start = i + 1;
        }
    }
}

fn stripInlineComment(s: []const u8) []const u8 {
    if (std.mem.indexOf(u8, s, "//")) |idx| {
        return s[0..idx];
    }
    return s;
}

// ---------------------------------------------------------------------------
// 2. C Header / Function Prototype Parser
// ---------------------------------------------------------------------------

const c_cc_tokens = [_][]const u8{
    "WINAPI",
    "CALLBACK",
    "NTAPI",
    "APIENTRY",
    "STDMETHODCALLTYPE",
    "__stdcall",
    "__cdecl",
    "__fastcall",
    "WINAPIV",
    "CDECL",
    "PASCAL",
};

fn findCCallConvToken(prefix: []const u8) ?struct { start: usize, end: usize, token: []const u8 } {
    var best_pos: ?usize = null;
    var best_end: usize = 0;
    var best_tok: []const u8 = "";
    for (c_cc_tokens) |tok| {
        var search_from: usize = 0;
        while (std.mem.indexOfPos(u8, prefix, search_from, tok)) |idx| {
            const before_ok = (idx == 0 or !isIdentChar(prefix[idx - 1]));
            const after_ok = (idx + tok.len == prefix.len or !isIdentChar(prefix[idx + tok.len]));
            if (before_ok and after_ok) {
                if (best_pos == null or idx > best_pos.?) {
                    best_pos = idx;
                    best_end = idx + tok.len;
                    best_tok = tok;
                }
            }
            search_from = idx + tok.len;
        }
    }
    if (best_pos) |p| return .{ .start = p, .end = best_end, .token = best_tok };
    return null;
}

fn cleanCReturnType(raw: []const u8) []const u8 {
    var s = std.mem.trim(u8, raw, " \t\r\n");
    const strip_prefixes = [_][]const u8{
        "extern \"C\" ",
        "extern ",
        "WINBASEAPI ",
        "WINUSERAPI ",
        "WINGDIAPI ",
        "WINADVAPI ",
        "NTSYSAPI ",
        "NTSYSCALLAPI ",
        "DECLSPEC_IMPORT ",
        "DECLSPEC_EXPORT ",
        "STDAPI ",
        "static ",
        "inline ",
    };
    var changed = true;
    while (changed) {
        changed = false;
        for (strip_prefixes) |pfx| {
            if (std.mem.startsWith(u8, s, pfx)) {
                s = std.mem.trim(u8, s[pfx.len..], " \t\r\n");
                changed = true;
            }
        }
    }
    return s;
}

/// Parses C Win32/NT function declarations containing calling convention macros
/// (`WINAPI`, `CALLBACK`, `NTAPI`, `APIENTRY`, `__stdcall`, `__cdecl`, etc.).
pub fn parseCDeclarations(
    allocator: std.mem.Allocator,
    source: []const u8,
    filename: []const u8,
) !std.ArrayList(ExportDecl) {
    var result: std.ArrayList(ExportDecl) = .empty;
    errdefer freeExportList(allocator, &result);

    // Strip block comments and line comments into a parallel normalized buffer isn't needed;
    // scan statement-by-statement delimited by `;` or `{` while tracking original offsets.
    var pos: usize = 0;
    var stmt_start: usize = 0;
    var brace_depth: usize = 0;

    while (pos < source.len) {
        // Line comment
        if (pos + 1 < source.len and source[pos] == '/' and source[pos + 1] == '/') {
            while (pos < source.len and source[pos] != '\n') : (pos += 1) {}
            if (brace_depth == 0) stmt_start = pos;
            continue;
        }
        // Block comment
        if (pos + 1 < source.len and source[pos] == '/' and source[pos + 1] == '*') {
            pos += 2;
            while (pos + 1 < source.len and !(source[pos] == '*' and source[pos + 1] == '/')) : (pos += 1) {}
            if (pos + 1 < source.len) pos += 2;
            if (brace_depth == 0) stmt_start = pos;
            continue;
        }
        // Preprocessor line at top level
        if (brace_depth == 0 and source[pos] == '#') {
            while (pos < source.len and source[pos] != '\n') : (pos += 1) {}
            stmt_start = pos;
            continue;
        }

        const ch = source[pos];
        if (ch == '{') {
            if (brace_depth == 0) {
                try tryParseCStatement(allocator, source, stmt_start, pos, filename, &result);
            }
            brace_depth += 1;
            pos += 1;
            continue;
        }
        if (ch == '}') {
            if (brace_depth > 0) brace_depth -= 1;
            pos += 1;
            if (brace_depth == 0) stmt_start = pos;
            continue;
        }
        if (ch == ';' and brace_depth == 0) {
            try tryParseCStatement(allocator, source, stmt_start, pos, filename, &result);
            pos += 1;
            stmt_start = pos;
            continue;
        }
        pos += 1;
    }

    return result;
}

fn tryParseCStatement(
    allocator: std.mem.Allocator,
    source: []const u8,
    stmt_start: usize,
    stmt_end: usize,
    filename: []const u8,
    out: *std.ArrayList(ExportDecl),
) !void {
    const stmt = std.mem.trim(u8, source[stmt_start..stmt_end], " \t\r\n");
    if (stmt.len == 0) return;
    if (std.mem.startsWith(u8, stmt, "typedef ")) return;

    const open_paren = std.mem.indexOfScalar(u8, stmt, '(') orelse return;
    const close_paren = findMatchingParen(stmt, open_paren) orelse return;
    const prefix = std.mem.trim(u8, stmt[0..open_paren], " \t\r\n");
    const cc_match = findCCallConvToken(prefix) orelse return;

    const after_cc = std.mem.trim(u8, prefix[cc_match.end..], " \t\r\n");
    if (after_cc.len == 0) return;
    for (after_cc) |c| {
        if (!isIdentChar(c)) return;
    }

    const ret_raw = cleanCReturnType(prefix[0..cc_match.start]);
    if (ret_raw.len == 0) return;

    const cc: types.CallingConv = if (std.ascii.eqlIgnoreCase(cc_match.token, "WINAPIV"))
        .varargs
    else
        types.CallingConv.fromString(cc_match.token) orelse .winapi;

    const decl_offset = stmt_start + (std.mem.indexOf(u8, source[stmt_start..stmt_end], stmt) orelse 0);
    const line_no = countLineAt(source, decl_offset);
    const doc = try extractPrecedingDocComment(allocator, source, decl_offset);
    errdefer allocator.free(doc);

    var decl = ExportDecl{
        .name = try allocator.dupe(u8, after_cc),
        .file = try allocator.dupe(u8, filename),
        .line = line_no,
        .source_kind = .c_header,
        .calling_conv = cc,
        .raw_cc = try allocator.dupe(u8, cc_match.token),
        .return_type = try allocator.dupe(u8, ret_raw),
        .return_info = types.resolveType(ret_raw),
        .doc_comment = doc,
    };
    errdefer decl.deinit(allocator);

    const param_str = std.mem.trim(u8, stmt[open_paren + 1 .. close_paren], " \t\r\n");
    if (param_str.len > 0 and !std.mem.eql(u8, param_str, "void") and !std.mem.eql(u8, param_str, "VOID")) {
        var it = std.mem.splitScalar(u8, param_str, ',');
        while (it.next()) |raw_p| {
            const p = std.mem.trim(u8, raw_p, " \t\r\n");
            if (p.len == 0) continue;
            if (std.mem.eql(u8, p, "...")) {
                decl.is_varargs = true;
                continue;
            }
            const split = splitCParamTypeAndName(p);
            try decl.params.append(allocator, .{
                .name = try allocator.dupe(u8, split.name),
                .type_name = try allocator.dupe(u8, split.type_name),
                .type_info = types.resolveType(split.type_name),
            });
        }
    }

    try out.append(allocator, decl);
}

fn splitCParamTypeAndName(raw: []const u8) struct { type_name: []const u8, name: []const u8 } {
    var s = std.mem.trim(u8, raw, " \t\r\n");
    // Strip common SAL annotations (`_In_`, `_Out_`, `_Inout_`, `_In_opt_`, `_Out_opt_`, `IN`, `OUT`, `OPTIONAL`)
    while (true) {
        const sp = std.mem.indexOfAny(u8, s, " \t") orelse break;
        const first = s[0..sp];
        if (std.mem.eql(u8, first, "IN") or
            std.mem.eql(u8, first, "OUT") or
            std.mem.eql(u8, first, "OPTIONAL") or
            (first.len >= 3 and first[0] == '_' and first[first.len - 1] == '_'))
        {
            s = std.mem.trim(u8, s[sp + 1 ..], " \t");
        } else {
            break;
        }
    }

    // Trailing identifier after last space or `*`
    var end = s.len;
    while (end > 0 and s[end - 1] == ']') {
        if (std.mem.lastIndexOfScalar(u8, s[0..end], '[')) |lb| {
            end = lb;
        } else break;
    }
    const base = std.mem.trimEnd(u8, s[0..end], " \t");
    if (base.len == 0) return .{ .type_name = s, .name = "" };

    // If ends with `*`, there is no parameter name
    if (base[base.len - 1] == '*') {
        return .{ .type_name = base, .name = "" };
    }

    var id_start = base.len;
    while (id_start > 0 and isIdentChar(base[id_start - 1])) : (id_start -= 1) {}
    const tail = base[id_start..];
    const head = std.mem.trim(u8, base[0..id_start], " \t");
    if (head.len == 0) {
        // Only a type name, e.g. `DWORD`
        return .{ .type_name = tail, .name = "" };
    }
    return .{ .type_name = head, .name = tail };
}

// ---------------------------------------------------------------------------
// 3. `.spec` Export Table Parser
// ---------------------------------------------------------------------------

/// Parses `.spec` export table lines (`ordinal/@ cc [-flags] name(args) [target]`).
pub fn parseSpecExports(
    allocator: std.mem.Allocator,
    source: []const u8,
    filename: []const u8,
) !std.ArrayList(ExportDecl) {
    var result: std.ArrayList(ExportDecl) = .empty;
    errdefer freeExportList(allocator, &result);

    var line_no: u32 = 0;
    var lines = std.mem.splitScalar(u8, source, '\n');
    while (lines.next()) |raw_line| {
        line_no += 1;
        const no_comment = if (std.mem.indexOfScalar(u8, raw_line, '#')) |h| raw_line[0..h] else raw_line;
        const line = std.mem.trim(u8, no_comment, " \t\r");
        if (line.len == 0) continue;

        var toks: std.ArrayList([]const u8) = .empty;
        defer toks.deinit(allocator);

        // Tokenize preserving `(args)` together with symbol name or separate
        var idx: usize = 0;
        while (idx < line.len) {
            while (idx < line.len and (line[idx] == ' ' or line[idx] == '\t')) : (idx += 1) {}
            if (idx >= line.len) break;
            const start = idx;
            var paren_depth: usize = 0;
            while (idx < line.len) : (idx += 1) {
                const c = line[idx];
                if (c == '(') {
                    paren_depth += 1;
                } else if (c == ')' and paren_depth > 0) {
                    paren_depth -= 1;
                } else if ((c == ' ' or c == '\t') and paren_depth == 0) {
                    break;
                }
            }
            try toks.append(allocator, line[start..idx]);
        }

        if (toks.items.len < 3) continue;

        // Token 0: `@` or numeric ordinal
        var ord: ?u16 = null;
        if (!std.mem.eql(u8, toks.items[0], "@")) {
            ord = std.fmt.parseInt(u16, toks.items[0], 10) catch continue;
        }

        // Token 1: calling convention or `stub`/`extern`/`equate`
        const cc_tok = toks.items[1];
        var is_stub = false;
        var is_varargs = false;
        var cc: types.CallingConv = .winapi;
        if (std.mem.eql(u8, cc_tok, "stub")) {
            is_stub = true;
            cc = .stdcall;
        } else if (std.mem.eql(u8, cc_tok, "extern") or std.mem.eql(u8, cc_tok, "equate")) {
            continue;
        } else if (std.mem.eql(u8, cc_tok, "varargs")) {
            cc = .varargs;
            is_varargs = true;
        } else if (types.CallingConv.fromString(cc_tok)) |parsed_cc| {
            cc = parsed_cc;
        } else {
            continue;
        }

        // Skip optional `-flag` tokens
        var ti: usize = 2;
        var ret64 = false;
        while (ti < toks.items.len and toks.items[ti].len > 0 and toks.items[ti][0] == '-') : (ti += 1) {
            if (std.mem.eql(u8, toks.items[ti], "-ret64")) ret64 = true;
        }
        if (ti >= toks.items.len) continue;

        // Symbol name and optional `(args...)`
        const sym_tok = toks.items[ti];
        ti += 1;

        var sym_name = sym_tok;
        var arg_slice: []const u8 = "";
        if (std.mem.indexOfScalar(u8, sym_tok, '(')) |lp| {
            sym_name = sym_tok[0..lp];
            if (std.mem.lastIndexOfScalar(u8, sym_tok, ')')) |rp| {
                if (rp > lp) arg_slice = sym_tok[lp + 1 .. rp];
            }
        } else if (ti < toks.items.len and toks.items[ti].len > 0 and toks.items[ti][0] == '(') {
            const ptok = toks.items[ti];
            ti += 1;
            if (ptok.len >= 2 and ptok[ptok.len - 1] == ')') {
                arg_slice = ptok[1 .. ptok.len - 1];
            }
        }

        if (sym_name.len == 0) continue;

        var target_sym: ?[]const u8 = null;
        if (ti < toks.items.len) {
            target_sym = try allocator.dupe(u8, toks.items[ti]);
        }
        errdefer if (target_sym) |ts| allocator.free(ts);

        const ret_name: []const u8 = if (ret64) "INT64" else "LONG";
        var decl = ExportDecl{
            .name = try allocator.dupe(u8, sym_name),
            .file = try allocator.dupe(u8, filename),
            .line = line_no,
            .source_kind = .spec,
            .calling_conv = cc,
            .raw_cc = try allocator.dupe(u8, cc_tok),
            .return_type = try allocator.dupe(u8, ret_name),
            .return_info = types.resolveType(ret_name),
            .doc_comment = try allocator.dupe(u8, ""),
            .ordinal = ord,
            .target_symbol = target_sym,
            .is_stub = is_stub,
            .is_varargs = is_varargs,
        };
        errdefer decl.deinit(allocator);

        // Parse space-separated spec arg types
        var arg_it = std.mem.tokenizeAny(u8, arg_slice, " \t");
        var arg_idx: usize = 0;
        while (arg_it.next()) |at| {
            const spec_t = types.SpecArgType.fromString(at) orelse .long;
            const info: types.WinTypeInfo = switch (spec_t) {
                .ptr => .{ .name = at, .kind = .ptr_t, .size_32 = 4, .align_32 = 4, .size_64 = 8, .align_64 = 8, .spec_arg_type = .ptr },
                .str => .{ .name = at, .kind = .str_a, .size_32 = 4, .align_32 = 4, .size_64 = 8, .align_64 = 8, .spec_arg_type = .str },
                .wstr => .{ .name = at, .kind = .str_w, .size_32 = 4, .align_32 = 4, .size_64 = 8, .align_64 = 8, .spec_arg_type = .wstr },
                .int64 => .{ .name = at, .kind = .int_t, .size_32 = 8, .align_32 = 8, .size_64 = 8, .align_64 = 8, .spec_arg_type = .int64 },
                .float => .{ .name = at, .kind = .float_t, .size_32 = 4, .align_32 = 4, .size_64 = 4, .align_64 = 4, .spec_arg_type = .float },
                .double => .{ .name = at, .kind = .float_t, .size_32 = 8, .align_32 = 8, .size_64 = 8, .align_64 = 8, .spec_arg_type = .double },
                .long, .none => .{ .name = at, .kind = .int_t, .size_32 = 4, .align_32 = 4, .size_64 = 4, .align_64 = 4, .spec_arg_type = .long },
            };
            const pname = try std.fmt.allocPrint(allocator, "arg{d}", .{arg_idx});
            errdefer allocator.free(pname);
            try decl.params.append(allocator, .{
                .name = pname,
                .type_name = try allocator.dupe(u8, at),
                .type_info = info,
            });
            arg_idx += 1;
        }

        try result.append(allocator, decl);
    }

    return result;
}

// ---------------------------------------------------------------------------
// 4. `.api` / `.dat` Type & Function Database Parser
// ---------------------------------------------------------------------------

/// Parses `.api` / `.dat` struct and function database definitions.
/// Supports:
///   struct Name [pack=N] {
///       TYPE field_name;
///       TYPE arr_field[16];
///   }
///   fn [cc] RetType FuncName(Type arg, ...)
pub fn parseApiDatabase(allocator: std.mem.Allocator, source: []const u8) !ApiDatabase {
    var db = ApiDatabase{};
    errdefer db.deinit(allocator);

    var current_struct: ?ApiStructDef = null;
    errdefer if (current_struct) |*cs| cs.deinit(allocator);

    var line_no: u32 = 0;
    var lines = std.mem.splitScalar(u8, source, '\n');
    while (lines.next()) |raw_line| {
        line_no += 1;
        const no_c1 = if (std.mem.indexOfScalar(u8, raw_line, '#')) |h| raw_line[0..h] else raw_line;
        const no_c2 = if (std.mem.indexOf(u8, no_c1, "//")) |s| no_c1[0..s] else no_c1;
        const line = std.mem.trim(u8, no_c2, " \t\r");
        if (line.len == 0) continue;

        if (current_struct != null) {
            if (std.mem.eql(u8, line, "}") or std.mem.eql(u8, line, "};") or std.mem.eql(u8, line, "end")) {
                try db.structs.append(allocator, current_struct.?);
                current_struct = null;
                continue;
            }
            const field_line = std.mem.trimEnd(u8, line, "; \t");
            if (parseApiFieldLine(allocator, field_line)) |fdef| {
                try current_struct.?.fields.append(allocator, fdef);
            }
            continue;
        }

        if (std.mem.startsWith(u8, line, "struct ")) {
            const rest = std.mem.trim(u8, line[7..], " \t");
            var it = std.mem.tokenizeAny(u8, rest, " \t{");
            const sname = it.next() orelse continue;
            var pack: u32 = 0;
            while (it.next()) |tok| {
                if (std.mem.startsWith(u8, tok, "pack=")) {
                    pack = std.fmt.parseInt(u32, tok[5..], 10) catch 0;
                }
            }
            current_struct = .{
                .name = try allocator.dupe(u8, sname),
                .pack_align = pack,
            };
            continue;
        }

        if (std.mem.startsWith(u8, line, "fn ")) {
            const rest = std.mem.trim(u8, line[3..], " \t;");
            if (try parseApiFnLine(allocator, rest, line_no)) |fdecl| {
                try db.functions.append(allocator, fdecl);
            }
            continue;
        }
    }

    if (current_struct) |cs| {
        try db.structs.append(allocator, cs);
        current_struct = null;
    }

    return db;
}

fn parseApiFieldLine(allocator: std.mem.Allocator, line: []const u8) ?types.FieldDef {
    var trimmed = std.mem.trim(u8, line, " \t");
    if (std.mem.startsWith(u8, trimmed, "field ")) {
        trimmed = std.mem.trim(u8, trimmed[6..], " \t");
    }
    const sp = std.mem.lastIndexOfAny(u8, trimmed, " \t") orelse return null;
    const ftype = std.mem.trim(u8, trimmed[0..sp], " \t");
    var fname = std.mem.trim(u8, trimmed[sp + 1 ..], " \t");
    if (ftype.len == 0 or fname.len == 0) return null;

    var arr_len: u32 = 1;
    if (std.mem.indexOfScalar(u8, fname, '[')) |lb| {
        if (std.mem.indexOfScalarPos(u8, fname, lb, ']')) |rb| {
            arr_len = std.fmt.parseInt(u32, fname[lb + 1 .. rb], 10) catch 1;
            fname = fname[0..lb];
        }
    }

    const name_dup = allocator.dupe(u8, fname) catch return null;
    const type_dup = allocator.dupe(u8, ftype) catch {
        allocator.free(name_dup);
        return null;
    };
    return .{
        .name = name_dup,
        .type_name = type_dup,
        .array_len = arr_len,
    };
}

fn parseApiFnLine(allocator: std.mem.Allocator, line: []const u8, line_no: u32) !?ExportDecl {
    const lp = std.mem.indexOfScalar(u8, line, '(') orelse return null;
    const rp = findMatchingParen(line, lp) orelse return null;
    const head = std.mem.trim(u8, line[0..lp], " \t");

    // Split head into [optional cc] RetType Name
    const last_sp = std.mem.lastIndexOfAny(u8, head, " \t") orelse return null;
    const fname = std.mem.trim(u8, head[last_sp + 1 ..], " \t");
    var before_name = std.mem.trim(u8, head[0..last_sp], " \t");

    var cc: types.CallingConv = .winapi;
    var raw_cc: []const u8 = "winapi";
    if (std.mem.indexOfAny(u8, before_name, " \t")) |first_sp| {
        const first_tok = before_name[0..first_sp];
        if (types.CallingConv.fromString(first_tok)) |parsed_cc| {
            cc = parsed_cc;
            raw_cc = first_tok;
            before_name = std.mem.trim(u8, before_name[first_sp + 1 ..], " \t");
        }
    }

    var decl = ExportDecl{
        .name = try allocator.dupe(u8, fname),
        .file = try allocator.dupe(u8, "<api-db>"),
        .line = line_no,
        .source_kind = .api_db,
        .calling_conv = cc,
        .raw_cc = try allocator.dupe(u8, raw_cc),
        .return_type = try allocator.dupe(u8, before_name),
        .return_info = types.resolveType(before_name),
        .doc_comment = try allocator.dupe(u8, ""),
    };
    errdefer decl.deinit(allocator);

    const pslice = std.mem.trim(u8, line[lp + 1 .. rp], " \t");
    if (pslice.len > 0 and !std.mem.eql(u8, pslice, "void")) {
        var it = std.mem.splitScalar(u8, pslice, ',');
        while (it.next()) |raw_p| {
            const p = std.mem.trim(u8, raw_p, " \t");
            if (p.len == 0) continue;
            const split = splitCParamTypeAndName(p);
            try decl.params.append(allocator, .{
                .name = try allocator.dupe(u8, split.name),
                .type_name = try allocator.dupe(u8, split.type_name),
                .type_info = types.resolveType(split.type_name),
            });
        }
    }
    return decl;
}

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "parseZigExports extracts multiline exports, calling convs, and doc comments" {
    const alloc = std.testing.allocator;
    const sample =
        \\/// Returns the last thread error code.
        \\/// Thread-safe via TEB.
        \\pub export fn GetLastError() callconv(win_cc) DWORD {
        \\    return 0;
        \\}
        \\
        \\/// Converts UTF-8 to UTF-16.
        \\pub export fn MultiByteToWideChar(
        \\    cp: u32,
        \\    flags: u32,
        \\    src: ?[*:0]const u8,
        \\    dst: ?[*:0]const WCHAR,
        \\) callconv(win_cc) i32 {
        \\    return 0;
        \\}
    ;

    var list = try parseZigExports(alloc, sample, "kernel32.zig");
    defer freeExportList(alloc, &list);

    try std.testing.expectEqual(@as(usize, 2), list.items.len);
    try std.testing.expectEqualStrings("GetLastError", list.items[0].name);
    try std.testing.expectEqual(types.CallingConv.winapi, list.items[0].calling_conv);
    try std.testing.expectEqualStrings("DWORD", list.items[0].return_type);
    try std.testing.expectEqualStrings("Returns the last thread error code. Thread-safe via TEB.", list.items[0].doc_comment);

    try std.testing.expectEqualStrings("MultiByteToWideChar", list.items[1].name);
    try std.testing.expectEqual(@as(usize, 4), list.items[1].params.items.len);
    try std.testing.expectEqual(types.SpecArgType.str, list.items[1].params.items[2].type_info.spec_arg_type);
    try std.testing.expectEqual(types.SpecArgType.wstr, list.items[1].params.items[3].type_info.spec_arg_type);
}

test "parseCDeclarations parses WINAPI and NTAPI C prototypes" {
    const alloc = std.testing.allocator;
    const sample =
        \\/// Opens a registry key.
        \\WINADVAPI LSTATUS WINAPI RegOpenKeyExW(HKEY hKey, LPCWSTR lpSubKey, DWORD ulOptions, REGSAM samDesired, PHKEY phkResult);
        \\NTSYSAPI NTSTATUS NTAPI NtClose(HANDLE Handle);
    ;

    var list = try parseCDeclarations(alloc, sample, "winreg.h");
    defer freeExportList(alloc, &list);

    try std.testing.expectEqual(@as(usize, 2), list.items.len);
    try std.testing.expectEqualStrings("RegOpenKeyExW", list.items[0].name);
    try std.testing.expectEqual(@as(usize, 5), list.items[0].params.items.len);
    try std.testing.expectEqualStrings("LSTATUS", list.items[0].return_type);
    try std.testing.expectEqualStrings("Opens a registry key.", list.items[0].doc_comment);
    try std.testing.expectEqualStrings("NtClose", list.items[1].name);
    try std.testing.expectEqual(types.TypeKind.ntstatus_t, list.items[1].return_info.kind);
}

test "parseSpecExports parses ordinals, flags, args, stubs, and forwards" {
    const alloc = std.testing.allocator;
    const sample =
        \\# Export table
        \\1 stdcall GetLastError()
        \\@ stdcall -ret64 GetTickCount64()
        \\@ stdcall MultiByteToWideChar(long long str long ptr long)
        \\@ stub UnimplementedApi
        \\@ stdcall RtlZeroMemory(ptr long) ntdll.RtlZeroMemory
    ;

    var list = try parseSpecExports(alloc, sample, "kernel32.spec");
    defer freeExportList(alloc, &list);

    try std.testing.expectEqual(@as(usize, 5), list.items.len);
    try std.testing.expectEqual(@as(?u16, 1), list.items[0].ordinal);
    try std.testing.expectEqualStrings("GetLastError", list.items[0].name);
    try std.testing.expectEqualStrings("INT64", list.items[1].return_type);
    try std.testing.expectEqual(@as(usize, 6), list.items[2].params.items.len);
    try std.testing.expect(list.items[3].is_stub);
    try std.testing.expectEqualStrings("ntdll.RtlZeroMemory", list.items[4].target_symbol.?);
}

test "parseApiDatabase parses structs and functions" {
    const alloc = std.testing.allocator;
    const sample =
        \\struct RECT {
        \\    LONG left;
        \\    LONG top;
        \\    LONG right;
        \\    LONG bottom;
        \\}
        \\struct PACKED_HDR pack=1 {
        \\    BYTE magic[4];
        \\    DWORD size;
        \\}
        \\fn winapi BOOL CloseHandle(HANDLE hObject)
    ;

    var db = try parseApiDatabase(alloc, sample);
    defer db.deinit(alloc);

    try std.testing.expectEqual(@as(usize, 2), db.structs.items.len);
    try std.testing.expectEqualStrings("RECT", db.structs.items[0].name);
    try std.testing.expectEqual(@as(usize, 4), db.structs.items[0].fields.items.len);
    try std.testing.expectEqual(@as(u32, 1), db.structs.items[1].pack_align);
    try std.testing.expectEqual(@as(u32, 4), db.structs.items[1].fields.items[0].array_len);
    try std.testing.expectEqual(@as(usize, 1), db.functions.items.len);
    try std.testing.expectEqualStrings("CloseHandle", db.functions.items[0].name);
}
