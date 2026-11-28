// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka IDL Compiler (vodka-idl) — IDL/ACF lexer and lightweight preprocessor.

const std = @import("std");

pub const TokenKind = enum {
    eof,
    ident,
    uuid_lit,
    string_lit,
    char_lit,
    int_lit,
    float_lit,

    // Preprocessor directive tokens (when preserved in raw lexing)
    pp_include,
    pp_define,
    pp_ifdef,
    pp_ifndef,
    pp_else,
    pp_endif,
    pp_pragma,
    pp_other,

    // IDL structure keywords
    kw_interface,
    kw_dispinterface,
    kw_coclass,
    kw_library,
    kw_import,
    kw_importlib,
    kw_typedef,
    kw_struct,
    kw_enum,
    kw_union,
    kw_cpp_quote,
    kw_const,
    kw_module,
    kw_switch,
    kw_case,
    kw_default,
    kw_properties,
    kw_methods,

    // Built-in scalar / COM type keywords
    kw_void,
    kw_unsigned,
    kw_signed,
    kw_long,
    kw_short,
    kw_hyper,
    kw_int,
    kw_char,
    kw_wchar_t,
    kw_boolean,
    kw_byte,
    kw_small,
    kw_float,
    kw_double,
    kw_hresult,
    kw_bstr,
    kw_variant,
    kw_safearray,
    kw_iunknown,
    kw_idispatch,

    // Punctuation & operators
    lbracket, // [
    rbracket, // ]
    lbrace, // {
    rbrace, // }
    lparen, // (
    rparen, // )
    semicolon, // ;
    colon, // :
    comma, // ,
    star, // *
    equal, // =
    dot, // .
    plus, // +
    minus, // -
    slash, // /
    percent, // %
    amp, // &
    pipe, // |
    caret, // ^
    tilde, // ~
    bang, // !
    lt, // <
    gt, // >
    lshift, // <<
    rshift, // >>
    eq_eq, // ==
    bang_eq, // !=
    lt_eq, // <=
    gt_eq, // >=
    amp_amp, // &&
    pipe_pipe, // ||
    question, // ?
    ellipsis, // ...
};

pub const Token = struct {
    kind: TokenKind,
    text: []const u8,
    line: u32,
    col: u32,
    int_val: i64 = 0,
    owned_str: ?[]u8 = null,

    pub fn stringValue(self: Token) []const u8 {
        return self.owned_str orelse self.text;
    }

    pub fn isTypeKeyword(self: Token) bool {
        return switch (self.kind) {
            .kw_void,
            .kw_unsigned,
            .kw_signed,
            .kw_long,
            .kw_short,
            .kw_hyper,
            .kw_int,
            .kw_char,
            .kw_wchar_t,
            .kw_boolean,
            .kw_byte,
            .kw_small,
            .kw_float,
            .kw_double,
            .kw_hresult,
            .kw_bstr,
            .kw_variant,
            .kw_safearray,
            .kw_iunknown,
            .kw_idispatch,
            => true,
            else => false,
        };
    }
};

pub const TokenList = struct {
    tokens: []Token,

    pub fn deinit(self: *TokenList, allocator: std.mem.Allocator) void {
        for (self.tokens) |tok| {
            if (tok.owned_str) |s| allocator.free(s);
        }
        allocator.free(self.tokens);
    }
};

pub const DefineInit = struct {
    name: []const u8,
    value: []const u8 = "1",
};

pub const PreprocessOptions = struct {
    defines: []const DefineInit = &.{},
    include_dirs: []const []const u8 = &.{},
};

const O_RDONLY: c_int = 0;
extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

fn readFileOptional(allocator: std.mem.Allocator, path: []const u8) !?[]u8 {
    const pz = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(pz);
    const fd = open(pz.ptr, O_RDONLY);
    if (fd < 0) return null;
    defer _ = close(fd);

    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);
    var chunk: [4096]u8 = undefined;
    while (true) {
        const n = read(fd, &chunk, chunk.len);
        if (n < 0) return error.FileReadFailed;
        if (n == 0) break;
        try buf.appendSlice(allocator, chunk[0..@intCast(n)]);
    }
    return try buf.toOwnedSlice(allocator);
}

/// Lightweight IDL preprocessor evaluating `#define`, `#undef`, `#ifdef`, `#ifndef`,
/// `#else`, `#endif`, `#pragma`, and `#include` (when found in include dirs).
pub fn preprocess(allocator: std.mem.Allocator, source: []const u8, opts: PreprocessOptions) ![]u8 {
    var macros = std.StringHashMap([]u8).init(allocator);
    defer {
        var it = macros.iterator();
        while (it.next()) |e| {
            allocator.free(e.key_ptr.*);
            allocator.free(e.value_ptr.*);
        }
        macros.deinit();
    }

    for (opts.defines) |d| {
        const k = try allocator.dupe(u8, d.name);
        errdefer allocator.free(k);
        const v = try allocator.dupe(u8, d.value);
        errdefer allocator.free(v);
        if (try macros.fetchPut(k, v)) |old| {
            allocator.free(old.key);
            allocator.free(old.value);
        }
    }

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try preprocessInto(allocator, source, opts, &macros, &out, 0);
    return try out.toOwnedSlice(allocator);
}

fn preprocessInto(
    allocator: std.mem.Allocator,
    source: []const u8,
    opts: PreprocessOptions,
    macros: *std.StringHashMap([]u8),
    out: *std.ArrayList(u8),
    depth: usize,
) !void {
    if (depth > 16) return error.IncludeDepthExceeded;

    var cond_stack: std.ArrayList(bool) = .empty;
    defer cond_stack.deinit(allocator);

    var line_iter = std.mem.splitScalar(u8, source, '\n');
    while (line_iter.next()) |raw_line| {
        const line = std.mem.trimEnd(u8, raw_line, "\r");
        const trimmed = std.mem.trimStart(u8, line, " \t");

        var active = true;
        for (cond_stack.items) |flag| {
            if (!flag) {
                active = false;
                break;
            }
        }

        if (trimmed.len > 0 and trimmed[0] == '#') {
            const rest = std.mem.trimStart(u8, trimmed[1..], " \t");
            const dir_end = std.mem.indexOfAny(u8, rest, " \t(") orelse rest.len;
            const directive = rest[0..dir_end];
            const args = std.mem.trim(u8, rest[dir_end..], " \t");

            if (std.mem.eql(u8, directive, "ifdef")) {
                const name_end = std.mem.indexOfAny(u8, args, " \t/") orelse args.len;
                const sym = args[0..name_end];
                try cond_stack.append(allocator, active and macros.contains(sym));
                try out.append(allocator, '\n');
                continue;
            } else if (std.mem.eql(u8, directive, "ifndef")) {
                const name_end = std.mem.indexOfAny(u8, args, " \t/") orelse args.len;
                const sym = args[0..name_end];
                try cond_stack.append(allocator, active and !macros.contains(sym));
                try out.append(allocator, '\n');
                continue;
            } else if (std.mem.eql(u8, directive, "else")) {
                if (cond_stack.items.len > 0) {
                    var parent_active = true;
                    for (cond_stack.items[0 .. cond_stack.items.len - 1]) |flag| {
                        if (!flag) {
                            parent_active = false;
                            break;
                        }
                    }
                    const top_idx = cond_stack.items.len - 1;
                    cond_stack.items[top_idx] = parent_active and !cond_stack.items[top_idx];
                }
                try out.append(allocator, '\n');
                continue;
            } else if (std.mem.eql(u8, directive, "endif")) {
                if (cond_stack.items.len > 0) {
                    _ = cond_stack.pop();
                }
                try out.append(allocator, '\n');
                continue;
            } else if (!active) {
                try out.append(allocator, '\n');
                continue;
            } else if (std.mem.eql(u8, directive, "define")) {
                if (args.len > 0) {
                    const name_end = std.mem.indexOfAny(u8, args, " \t(") orelse args.len;
                    const name = args[0..name_end];
                    const val = if (name_end < args.len and args[name_end] != '(')
                        std.mem.trim(u8, args[name_end..], " \t")
                    else
                        "1";
                    const k = try allocator.dupe(u8, name);
                    errdefer allocator.free(k);
                    const v = try allocator.dupe(u8, val);
                    errdefer allocator.free(v);
                    if (try macros.fetchPut(k, v)) |old| {
                        allocator.free(old.key);
                        allocator.free(old.value);
                    }
                }
                try out.append(allocator, '\n');
                continue;
            } else if (std.mem.eql(u8, directive, "undef")) {
                const name_end = std.mem.indexOfAny(u8, args, " \t") orelse args.len;
                const name = args[0..name_end];
                if (macros.fetchRemove(name)) |old| {
                    allocator.free(old.key);
                    allocator.free(old.value);
                }
                try out.append(allocator, '\n');
                continue;
            } else if (std.mem.eql(u8, directive, "pragma")) {
                try out.append(allocator, '\n');
                continue;
            } else if (std.mem.eql(u8, directive, "include")) {
                if (args.len >= 2 and (args[0] == '"' or args[0] == '<')) {
                    const close_ch: u8 = if (args[0] == '"') '"' else '>';
                    if (std.mem.indexOfScalarPos(u8, args, 1, close_ch)) |end_idx| {
                        const inc_name = args[1..end_idx];
                        for (opts.include_dirs) |dir| {
                            const full = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ std.mem.trimEnd(u8, dir, "/"), inc_name });
                            defer allocator.free(full);
                            if (try readFileOptional(allocator, full)) |inc_src| {
                                defer allocator.free(inc_src);
                                try preprocessInto(allocator, inc_src, opts, macros, out, depth + 1);
                                break;
                            }
                        }
                    }
                }
                try out.append(allocator, '\n');
                continue;
            }
        }

        if (!active) {
            try out.append(allocator, '\n');
            continue;
        }

        // Expand object-like macros outside string literals.
        var pos: usize = 0;
        var in_str = false;
        while (pos < line.len) {
            const ch = line[pos];
            if (in_str) {
                try out.append(allocator, ch);
                if (ch == '\\' and pos + 1 < line.len) {
                    pos += 1;
                    try out.append(allocator, line[pos]);
                } else if (ch == '"') {
                    in_str = false;
                }
                pos += 1;
                continue;
            }
            if (ch == '"') {
                in_str = true;
                try out.append(allocator, ch);
                pos += 1;
                continue;
            }
            if (isIdentStart(ch)) {
                const start = pos;
                pos += 1;
                while (pos < line.len and isIdentCont(line[pos])) : (pos += 1) {}
                const ident = line[start..pos];
                if (macros.get(ident)) |replacement| {
                    try out.appendSlice(allocator, replacement);
                } else {
                    try out.appendSlice(allocator, ident);
                }
                continue;
            }
            try out.append(allocator, ch);
            pos += 1;
        }
        try out.append(allocator, '\n');
    }
}

fn isIdentStart(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or c == '_';
}

fn isIdentCont(c: u8) bool {
    return isIdentStart(c) or (c >= '0' and c <= '9');
}

fn isHexDigit(c: u8) bool {
    return (c >= '0' and c <= '9') or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F');
}

/// Check if `src[pos..]` starts with an exact 36-char UUID `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`
/// not immediately followed by an identifier character.
fn isUuidAt(src: []const u8, pos: usize) bool {
    if (pos + 36 > src.len) return false;
    const s = src[pos .. pos + 36];
    if (s[8] != '-' or s[13] != '-' or s[18] != '-' or s[23] != '-') return false;
    for (s, 0..) |ch, idx| {
        if (idx == 8 or idx == 13 or idx == 18 or idx == 23) continue;
        if (!isHexDigit(ch)) return false;
    }
    if (pos + 36 < src.len and isIdentCont(src[pos + 36])) return false;
    return true;
}

fn keywordKind(word: []const u8) TokenKind {
    const map = std.StaticStringMap(TokenKind).initComptime(.{
        .{ "interface", .kw_interface },
        .{ "dispinterface", .kw_dispinterface },
        .{ "coclass", .kw_coclass },
        .{ "library", .kw_library },
        .{ "import", .kw_import },
        .{ "importlib", .kw_importlib },
        .{ "typedef", .kw_typedef },
        .{ "struct", .kw_struct },
        .{ "enum", .kw_enum },
        .{ "union", .kw_union },
        .{ "cpp_quote", .kw_cpp_quote },
        .{ "const", .kw_const },
        .{ "module", .kw_module },
        .{ "switch", .kw_switch },
        .{ "case", .kw_case },
        .{ "default", .kw_default },
        .{ "properties", .kw_properties },
        .{ "methods", .kw_methods },
        .{ "void", .kw_void },
        .{ "unsigned", .kw_unsigned },
        .{ "signed", .kw_signed },
        .{ "long", .kw_long },
        .{ "short", .kw_short },
        .{ "hyper", .kw_hyper },
        .{ "int", .kw_int },
        .{ "char", .kw_char },
        .{ "wchar_t", .kw_wchar_t },
        .{ "boolean", .kw_boolean },
        .{ "byte", .kw_byte },
        .{ "small", .kw_small },
        .{ "float", .kw_float },
        .{ "double", .kw_double },
        .{ "HRESULT", .kw_hresult },
        .{ "BSTR", .kw_bstr },
        .{ "VARIANT", .kw_variant },
        .{ "SAFEARRAY", .kw_safearray },
        .{ "IUnknown", .kw_iunknown },
        .{ "IDispatch", .kw_idispatch },
    });
    return map.get(word) orelse .ident;
}

fn unescapeString(allocator: std.mem.Allocator, raw: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        if (raw[i] == '\\' and i + 1 < raw.len) {
            i += 1;
            switch (raw[i]) {
                'n' => try out.append(allocator, '\n'),
                'r' => try out.append(allocator, '\r'),
                't' => try out.append(allocator, '\t'),
                '\\' => try out.append(allocator, '\\'),
                '"' => try out.append(allocator, '"'),
                '\'' => try out.append(allocator, '\''),
                '0' => try out.append(allocator, 0),
                'x' => {
                    var val: u8 = 0;
                    var count: usize = 0;
                    while (count < 2 and i + 1 < raw.len and isHexDigit(raw[i + 1])) : (count += 1) {
                        i += 1;
                        const d = std.fmt.charToDigit(raw[i], 16) catch 0;
                        val = (val << 4) | d;
                    }
                    try out.append(allocator, val);
                },
                else => |c| try out.append(allocator, c),
            }
        } else {
            try out.append(allocator, raw[i]);
        }
    }
    return try out.toOwnedSlice(allocator);
}

/// Tokenize IDL/ACF source into a `TokenList`. Preserves `#directive` tokens if not preprocessed.
pub fn tokenize(allocator: std.mem.Allocator, source: []const u8) !TokenList {
    var tokens: std.ArrayList(Token) = .empty;
    errdefer {
        for (tokens.items) |t| {
            if (t.owned_str) |s| allocator.free(s);
        }
        tokens.deinit(allocator);
    }

    var pos: usize = 0;
    var line: u32 = 1;
    var col: u32 = 1;
    var at_line_start = true;

    while (pos < source.len) {
        const c = source[pos];

        // Whitespace
        if (c == ' ' or c == '\t' or c == '\r') {
            pos += 1;
            col += 1;
            continue;
        }
        if (c == '\n') {
            pos += 1;
            line += 1;
            col = 1;
            at_line_start = true;
            continue;
        }

        // Single-line comment
        if (c == '/' and pos + 1 < source.len and source[pos + 1] == '/') {
            pos += 2;
            col += 2;
            while (pos < source.len and source[pos] != '\n') {
                pos += 1;
                col += 1;
            }
            continue;
        }

        // Block comment
        if (c == '/' and pos + 1 < source.len and source[pos + 1] == '*') {
            pos += 2;
            col += 2;
            var closed = false;
            while (pos + 1 < source.len) {
                if (source[pos] == '*' and source[pos + 1] == '/') {
                    pos += 2;
                    col += 2;
                    closed = true;
                    break;
                }
                if (source[pos] == '\n') {
                    line += 1;
                    col = 1;
                } else {
                    col += 1;
                }
                pos += 1;
            }
            if (!closed) return error.UnterminatedComment;
            continue;
        }

        // Preprocessor directive at start of line
        if (c == '#' and at_line_start) {
            const start = pos;
            const start_col = col;
            while (pos < source.len and source[pos] != '\n') {
                pos += 1;
                col += 1;
            }
            const raw_dir = std.mem.trimEnd(u8, source[start..pos], "\r");
            const after_hash = std.mem.trimStart(u8, raw_dir[1..], " \t");
            const kw_end = std.mem.indexOfAny(u8, after_hash, " \t(\"") orelse after_hash.len;
            const kw = after_hash[0..kw_end];
            const kind: TokenKind = if (std.mem.eql(u8, kw, "include"))
                .pp_include
            else if (std.mem.eql(u8, kw, "define"))
                .pp_define
            else if (std.mem.eql(u8, kw, "ifdef"))
                .pp_ifdef
            else if (std.mem.eql(u8, kw, "ifndef"))
                .pp_ifndef
            else if (std.mem.eql(u8, kw, "else"))
                .pp_else
            else if (std.mem.eql(u8, kw, "endif"))
                .pp_endif
            else if (std.mem.eql(u8, kw, "pragma"))
                .pp_pragma
            else
                .pp_other;
            try tokens.append(allocator, .{
                .kind = kind,
                .text = raw_dir,
                .line = line,
                .col = start_col,
            });
            at_line_start = false;
            continue;
        }

        at_line_start = false;

        // UUID literal (must be checked before numbers and identifiers)
        if (isHexDigit(c) and isUuidAt(source, pos)) {
            const start_col = col;
            const slice = source[pos .. pos + 36];
            pos += 36;
            col += 36;
            try tokens.append(allocator, .{
                .kind = .uuid_lit,
                .text = slice,
                .line = line,
                .col = start_col,
            });
            continue;
        }

        // Wide string L"..." or narrow string "..."
        if (c == '"' or (c == 'L' and pos + 1 < source.len and source[pos + 1] == '"')) {
            const start_col = col;
            if (c == 'L') {
                pos += 1;
                col += 1;
            }
            pos += 1; // skip opening "
            col += 1;
            const content_start = pos;
            var closed = false;
            while (pos < source.len) {
                if (source[pos] == '\\' and pos + 1 < source.len) {
                    pos += 2;
                    col += 2;
                    continue;
                }
                if (source[pos] == '"') {
                    closed = true;
                    break;
                }
                if (source[pos] == '\n') return error.UnterminatedString;
                pos += 1;
                col += 1;
            }
            if (!closed) return error.UnterminatedString;
            const raw_content = source[content_start..pos];
            pos += 1; // skip closing "
            col += 1;
            const unescaped = try unescapeString(allocator, raw_content);
            try tokens.append(allocator, .{
                .kind = .string_lit,
                .text = raw_content,
                .line = line,
                .col = start_col,
                .owned_str = unescaped,
            });
            continue;
        }

        // Character literal 'x'
        if (c == '\'') {
            const start = pos;
            const start_col = col;
            pos += 1;
            col += 1;
            var ch_val: i64 = 0;
            if (pos < source.len and source[pos] == '\\' and pos + 1 < source.len) {
                pos += 1;
                col += 1;
                ch_val = switch (source[pos]) {
                    'n' => '\n',
                    'r' => '\r',
                    't' => '\t',
                    '0' => 0,
                    else => source[pos],
                };
                pos += 1;
                col += 1;
            } else if (pos < source.len) {
                ch_val = source[pos];
                pos += 1;
                col += 1;
            }
            if (pos >= source.len or source[pos] != '\'') return error.UnterminatedChar;
            pos += 1;
            col += 1;
            try tokens.append(allocator, .{
                .kind = .char_lit,
                .text = source[start..pos],
                .line = line,
                .col = start_col,
                .int_val = ch_val,
            });
            continue;
        }

        // Number (hex or decimal or float)
        if (c >= '0' and c <= '9') {
            const start = pos;
            const start_col = col;
            var is_float = false;
            var int_val: i64 = 0;

            if (c == '0' and pos + 1 < source.len and (source[pos + 1] == 'x' or source[pos + 1] == 'X')) {
                pos += 2;
                col += 2;
                const hex_start = pos;
                while (pos < source.len and isHexDigit(source[pos])) {
                    pos += 1;
                    col += 1;
                }
                const hex_digits = source[hex_start..pos];
                const parsed_u = std.fmt.parseInt(u64, hex_digits, 16) catch 0;
                int_val = @bitCast(parsed_u);
            } else {
                while (pos < source.len and source[pos] >= '0' and source[pos] <= '9') {
                    pos += 1;
                    col += 1;
                }
                if (pos < source.len and source[pos] == '.' and pos + 1 < source.len and source[pos + 1] >= '0' and source[pos + 1] <= '9') {
                    is_float = true;
                    pos += 1;
                    col += 1;
                    while (pos < source.len and source[pos] >= '0' and source[pos] <= '9') {
                        pos += 1;
                        col += 1;
                    }
                }
                if (!is_float) {
                    const num_slice = source[start..pos];
                    int_val = std.fmt.parseInt(i64, num_slice, 10) catch 0;
                }
            }
            // Optional integer/float suffixes (u, U, l, L, f, F)
            while (pos < source.len and (source[pos] == 'u' or source[pos] == 'U' or source[pos] == 'l' or source[pos] == 'L' or source[pos] == 'f' or source[pos] == 'F')) {
                pos += 1;
                col += 1;
            }

            try tokens.append(allocator, .{
                .kind = if (is_float) .float_lit else .int_lit,
                .text = source[start..pos],
                .line = line,
                .col = start_col,
                .int_val = int_val,
            });
            continue;
        }

        // Identifier / keyword
        if (isIdentStart(c)) {
            const start = pos;
            const start_col = col;
            pos += 1;
            col += 1;
            while (pos < source.len and isIdentCont(source[pos])) {
                pos += 1;
                col += 1;
            }
            const word = source[start..pos];
            try tokens.append(allocator, .{
                .kind = keywordKind(word),
                .text = word,
                .line = line,
                .col = start_col,
            });
            continue;
        }

        // Multi-char punctuation
        const start_col = col;
        if (c == '.' and pos + 2 < source.len and source[pos + 1] == '.' and source[pos + 2] == '.') {
            try tokens.append(allocator, .{ .kind = .ellipsis, .text = source[pos .. pos + 3], .line = line, .col = start_col });
            pos += 3;
            col += 3;
            continue;
        }
        if (pos + 1 < source.len) {
            const two = source[pos .. pos + 2];
            const two_kind: ?TokenKind = if (std.mem.eql(u8, two, "<<"))
                .lshift
            else if (std.mem.eql(u8, two, ">>"))
                .rshift
            else if (std.mem.eql(u8, two, "=="))
                .eq_eq
            else if (std.mem.eql(u8, two, "!="))
                .bang_eq
            else if (std.mem.eql(u8, two, "<="))
                .lt_eq
            else if (std.mem.eql(u8, two, ">="))
                .gt_eq
            else if (std.mem.eql(u8, two, "&&"))
                .amp_amp
            else if (std.mem.eql(u8, two, "||"))
                .pipe_pipe
            else
                null;
            if (two_kind) |tk| {
                try tokens.append(allocator, .{ .kind = tk, .text = two, .line = line, .col = start_col });
                pos += 2;
                col += 2;
                continue;
            }
        }

        // Single-char punctuation
        const single_kind: ?TokenKind = switch (c) {
            '[' => .lbracket,
            ']' => .rbracket,
            '{' => .lbrace,
            '}' => .rbrace,
            '(' => .lparen,
            ')' => .rparen,
            ';' => .semicolon,
            ':' => .colon,
            ',' => .comma,
            '*' => .star,
            '=' => .equal,
            '.' => .dot,
            '+' => .plus,
            '-' => .minus,
            '/' => .slash,
            '%' => .percent,
            '&' => .amp,
            '|' => .pipe,
            '^' => .caret,
            '~' => .tilde,
            '!' => .bang,
            '<' => .lt,
            '>' => .gt,
            '?' => .question,
            else => null,
        };
        if (single_kind) |sk| {
            try tokens.append(allocator, .{ .kind = sk, .text = source[pos .. pos + 1], .line = line, .col = start_col });
            pos += 1;
            col += 1;
            continue;
        }

        return error.UnexpectedCharacter;
    }

    try tokens.append(allocator, .{
        .kind = .eof,
        .text = "",
        .line = line,
        .col = col,
    });

    return .{ .tokens = try tokens.toOwnedSlice(allocator) };
}

test "lexer: comments, preprocessor directives, UUIDs, literals, and IDL keywords" {
    const allocator = std.testing.allocator;
    const src =
        \\#pragma midl_echo("hi")
        \\#define FOO 1
        \\// line comment
        \\/* block
        \\   comment */
        \\[uuid(12345678-9abc-def0-1234-56789abcdef0), version(1.0)]
        \\interface ITest : IUnknown {
        \\    HRESULT DoWork([in] BSTR name, [out] unsigned long *count);
        \\}
    ;
    var tl = try tokenize(allocator, src);
    defer tl.deinit(allocator);

    try std.testing.expectEqual(TokenKind.pp_pragma, tl.tokens[0].kind);
    try std.testing.expectEqual(TokenKind.pp_define, tl.tokens[1].kind);
    try std.testing.expectEqual(TokenKind.lbracket, tl.tokens[2].kind);
    try std.testing.expectEqual(TokenKind.ident, tl.tokens[3].kind);
    try std.testing.expectEqual(TokenKind.lparen, tl.tokens[4].kind);
    try std.testing.expectEqual(TokenKind.uuid_lit, tl.tokens[5].kind);
    try std.testing.expectEqualStrings("12345678-9abc-def0-1234-56789abcdef0", tl.tokens[5].text);

    // Check preprocessor conditional stripping
    const pp_src =
        \\#ifdef ENABLE_EXTRA
        \\const int EXTRA = 0x10;
        \\#else
        \\const int BASE = 42;
        \\#endif
    ;
    const pp_out = try preprocess(allocator, pp_src, .{ .defines = &.{.{ .name = "ENABLE_EXTRA", .value = "1" }} });
    defer allocator.free(pp_out);
    try std.testing.expect(std.mem.indexOf(u8, pp_out, "EXTRA = 0x10") != null);
    try std.testing.expect(std.mem.indexOf(u8, pp_out, "BASE") == null);
}
