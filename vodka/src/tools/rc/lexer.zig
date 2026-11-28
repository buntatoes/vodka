// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Windows Resource Compiler (`vodka-rc`) - Lexer / Tokenizer.
// Tokenizes preprocessed Win32 `.rc` source into keywords, identifiers,
// hex/octal/decimal integer literals (with L/U suffixes), narrow & wide (`L"..."`)
// string literals with escape decoding, and punctuation/operators.

const std = @import("std");

pub const TokenKind = enum {
    eof,
    ident,
    int_lit,
    string_lit,
    wide_string_lit,

    // Structure & resource keywords
    kw_begin,
    kw_end,
    kw_language,
    kw_stringtable,
    kw_versioninfo,
    kw_fileversion,
    kw_productversion,
    kw_fileflagsmask,
    kw_fileflags,
    kw_fileos,
    kw_filetype,
    kw_filesubtype,
    kw_block,
    kw_value,
    kw_dialog,
    kw_dialogex,
    kw_style,
    kw_exstyle,
    kw_caption,
    kw_font,
    kw_class,
    kw_menu,
    kw_menuex,
    kw_popup,
    kw_menuitem,
    kw_separator,
    kw_accelerators,
    kw_rcdata,
    kw_icon,
    kw_cursor,
    kw_bitmap,
    kw_manifest,
    kw_html,

    // Dialog controls
    kw_control,
    kw_ltext,
    kw_rtext,
    kw_ctext,
    kw_pushbutton,
    kw_defpushbutton,
    kw_checkbox,
    kw_radiobutton,
    kw_edittext,
    kw_combobox,
    kw_listbox,
    kw_groupbox,
    kw_autocheckbox,
    kw_autoradiobutton,
    kw_auto3state,
    kw_state3,
    kw_scrollbar,

    // Memory / resource attribute flags
    kw_discardable,
    kw_preload,
    kw_loadoncall,
    kw_moveable,
    kw_fixed,
    kw_pure,
    kw_impure,
    kw_characteristics,
    kw_version,

    // Menu & accelerator flags
    kw_checked,
    kw_grayed,
    kw_inactive,
    kw_help,
    kw_menubarbreak,
    kw_menubreak,
    kw_virtkey,
    kw_ascii,
    kw_noinvert,
    kw_alt,
    kw_shift,

    // Operator keyword
    kw_not,

    // Punctuation & operators
    lbrace,
    rbrace,
    lparen,
    rparen,
    comma,
    colon,
    semicolon,
    pipe,
    amp,
    caret,
    tilde,
    bang,
    plus,
    minus,
    star,
    slash,
    percent,
    shl,
    shr,
};

pub const Token = struct {
    kind: TokenKind,
    lexeme: []const u8,
    int_val: i64 = 0,
    is_long: bool = false,
    str_val: ?[]u8 = null,
    line: u32 = 1,
    col: u32 = 1,
};

pub const TokenList = struct {
    tokens: []Token,

    pub fn deinit(self: *TokenList, allocator: std.mem.Allocator) void {
        for (self.tokens) |tok| {
            if (tok.str_val) |s| allocator.free(s);
        }
        allocator.free(self.tokens);
        self.* = undefined;
    }
};

pub const LexError = error{
    OutOfMemory,
    UnterminatedString,
    InvalidInteger,
    UnexpectedCharacter,
};

const KeywordEntry = struct {
    text: []const u8,
    kind: TokenKind,
};

const KEYWORDS = [_]KeywordEntry{
    .{ .text = "BEGIN", .kind = .kw_begin },
    .{ .text = "END", .kind = .kw_end },
    .{ .text = "LANGUAGE", .kind = .kw_language },
    .{ .text = "STRINGTABLE", .kind = .kw_stringtable },
    .{ .text = "VERSIONINFO", .kind = .kw_versioninfo },
    .{ .text = "FILEVERSION", .kind = .kw_fileversion },
    .{ .text = "PRODUCTVERSION", .kind = .kw_productversion },
    .{ .text = "FILEFLAGSMASK", .kind = .kw_fileflagsmask },
    .{ .text = "FILEFLAGS", .kind = .kw_fileflags },
    .{ .text = "FILEOS", .kind = .kw_fileos },
    .{ .text = "FILETYPE", .kind = .kw_filetype },
    .{ .text = "FILESUBTYPE", .kind = .kw_filesubtype },
    .{ .text = "BLOCK", .kind = .kw_block },
    .{ .text = "VALUE", .kind = .kw_value },
    .{ .text = "DIALOG", .kind = .kw_dialog },
    .{ .text = "DIALOGEX", .kind = .kw_dialogex },
    .{ .text = "STYLE", .kind = .kw_style },
    .{ .text = "EXSTYLE", .kind = .kw_exstyle },
    .{ .text = "CAPTION", .kind = .kw_caption },
    .{ .text = "FONT", .kind = .kw_font },
    .{ .text = "CLASS", .kind = .kw_class },
    .{ .text = "MENU", .kind = .kw_menu },
    .{ .text = "MENUEX", .kind = .kw_menuex },
    .{ .text = "POPUP", .kind = .kw_popup },
    .{ .text = "MENUITEM", .kind = .kw_menuitem },
    .{ .text = "SEPARATOR", .kind = .kw_separator },
    .{ .text = "ACCELERATORS", .kind = .kw_accelerators },
    .{ .text = "RCDATA", .kind = .kw_rcdata },
    .{ .text = "ICON", .kind = .kw_icon },
    .{ .text = "CURSOR", .kind = .kw_cursor },
    .{ .text = "BITMAP", .kind = .kw_bitmap },
    .{ .text = "MANIFEST", .kind = .kw_manifest },
    .{ .text = "HTML", .kind = .kw_html },
    .{ .text = "CONTROL", .kind = .kw_control },
    .{ .text = "LTEXT", .kind = .kw_ltext },
    .{ .text = "RTEXT", .kind = .kw_rtext },
    .{ .text = "CTEXT", .kind = .kw_ctext },
    .{ .text = "PUSHBUTTON", .kind = .kw_pushbutton },
    .{ .text = "DEFPUSHBUTTON", .kind = .kw_defpushbutton },
    .{ .text = "CHECKBOX", .kind = .kw_checkbox },
    .{ .text = "RADIOBUTTON", .kind = .kw_radiobutton },
    .{ .text = "EDITTEXT", .kind = .kw_edittext },
    .{ .text = "COMBOBOX", .kind = .kw_combobox },
    .{ .text = "LISTBOX", .kind = .kw_listbox },
    .{ .text = "GROUPBOX", .kind = .kw_groupbox },
    .{ .text = "AUTOCHECKBOX", .kind = .kw_autocheckbox },
    .{ .text = "AUTORADIOBUTTON", .kind = .kw_autoradiobutton },
    .{ .text = "AUTO3STATE", .kind = .kw_auto3state },
    .{ .text = "STATE3", .kind = .kw_state3 },
    .{ .text = "SCROLLBAR", .kind = .kw_scrollbar },
    .{ .text = "DISCARDABLE", .kind = .kw_discardable },
    .{ .text = "PRELOAD", .kind = .kw_preload },
    .{ .text = "LOADONCALL", .kind = .kw_loadoncall },
    .{ .text = "MOVEABLE", .kind = .kw_moveable },
    .{ .text = "FIXED", .kind = .kw_fixed },
    .{ .text = "PURE", .kind = .kw_pure },
    .{ .text = "IMPURE", .kind = .kw_impure },
    .{ .text = "CHARACTERISTICS", .kind = .kw_characteristics },
    .{ .text = "VERSION", .kind = .kw_version },
    .{ .text = "CHECKED", .kind = .kw_checked },
    .{ .text = "GRAYED", .kind = .kw_grayed },
    .{ .text = "INACTIVE", .kind = .kw_inactive },
    .{ .text = "HELP", .kind = .kw_help },
    .{ .text = "MENUBARBREAK", .kind = .kw_menubarbreak },
    .{ .text = "MENUBREAK", .kind = .kw_menubreak },
    .{ .text = "VIRTKEY", .kind = .kw_virtkey },
    .{ .text = "ASCII", .kind = .kw_ascii },
    .{ .text = "NOINVERT", .kind = .kw_noinvert },
    .{ .text = "ALT", .kind = .kw_alt },
    .{ .text = "SHIFT", .kind = .kw_shift },
    .{ .text = "NOT", .kind = .kw_not },
};

pub fn lookupKeyword(word: []const u8) ?TokenKind {
    for (KEYWORDS) |kw| {
        if (std.ascii.eqlIgnoreCase(word, kw.text)) return kw.kind;
    }
    return null;
}

pub fn tokenize(allocator: std.mem.Allocator, src: []const u8) LexError!TokenList {
    var list: std.ArrayList(Token) = .empty;
    errdefer {
        for (list.items) |tok| {
            if (tok.str_val) |s| allocator.free(s);
        }
        list.deinit(allocator);
    }

    var pos: usize = 0;
    var line: u32 = 1;
    var col: u32 = 1;

    while (pos < src.len) {
        const ch = src[pos];

        // Whitespace
        if (ch == ' ' or ch == '\t' or ch == '\r' or ch == '\x0c') {
            pos += 1;
            col += 1;
            continue;
        }
        if (ch == '\n') {
            pos += 1;
            line += 1;
            col = 1;
            continue;
        }

        // Comments (in case lexer is invoked directly without preprocessor)
        if (ch == '/' and pos + 1 < src.len and src[pos + 1] == '/') {
            pos += 2;
            col += 2;
            while (pos < src.len and src[pos] != '\n') {
                pos += 1;
                col += 1;
            }
            continue;
        }
        if (ch == '/' and pos + 1 < src.len and src[pos + 1] == '*') {
            pos += 2;
            col += 2;
            while (pos + 1 < src.len) {
                if (src[pos] == '*' and src[pos + 1] == '/') {
                    pos += 2;
                    col += 2;
                    break;
                }
                if (src[pos] == '\n') {
                    line += 1;
                    col = 1;
                } else {
                    col += 1;
                }
                pos += 1;
            }
            continue;
        }

        const tok_line = line;
        const tok_col = col;

        // Wide string literal: L"..."
        if ((ch == 'L' or ch == 'l') and pos + 1 < src.len and src[pos + 1] == '"') {
            const start = pos;
            pos += 2;
            col += 2;
            const decoded = try lexStringBody(allocator, src, &pos, &line, &col);
            try list.append(allocator, .{
                .kind = .wide_string_lit,
                .lexeme = src[start..pos],
                .str_val = decoded,
                .line = tok_line,
                .col = tok_col,
            });
            continue;
        }

        // Narrow string literal: "..."
        if (ch == '"') {
            const start = pos;
            pos += 1;
            col += 1;
            const decoded = try lexStringBody(allocator, src, &pos, &line, &col);
            try list.append(allocator, .{
                .kind = .string_lit,
                .lexeme = src[start..pos],
                .str_val = decoded,
                .line = tok_line,
                .col = tok_col,
            });
            continue;
        }

        // Character literal: 'A' -> int_lit
        if (ch == '\'') {
            const start = pos;
            pos += 1;
            col += 1;
            var val: i64 = 0;
            if (pos < src.len and src[pos] == '\\' and pos + 1 < src.len) {
                pos += 1;
                col += 1;
                val = switch (src[pos]) {
                    'n' => '\n',
                    'r' => '\r',
                    't' => '\t',
                    '0' => 0,
                    '\\' => '\\',
                    '\'' => '\'',
                    else => src[pos],
                };
                pos += 1;
                col += 1;
            } else if (pos < src.len) {
                val = src[pos];
                pos += 1;
                col += 1;
            }
            if (pos < src.len and src[pos] == '\'') {
                pos += 1;
                col += 1;
            }
            try list.append(allocator, .{
                .kind = .int_lit,
                .lexeme = src[start..pos],
                .int_val = val,
                .line = tok_line,
                .col = tok_col,
            });
            continue;
        }

        // Integer literal (decimal, 0x hex, 0 octal, optional L/U suffixes)
        if (std.ascii.isDigit(ch)) {
            const start = pos;
            while (pos < src.len and (std.ascii.isAlphanumeric(src[pos]) or src[pos] == '_')) {
                pos += 1;
                col += 1;
            }
            const raw = src[start..pos];
            const parsed = parseIntLiteral(raw) catch return error.InvalidInteger;
            try list.append(allocator, .{
                .kind = .int_lit,
                .lexeme = raw,
                .int_val = parsed.value,
                .is_long = parsed.is_long,
                .line = tok_line,
                .col = tok_col,
            });
            continue;
        }

        // Identifier or keyword
        if (std.ascii.isAlphabetic(ch) or ch == '_') {
            const start = pos;
            while (pos < src.len and (std.ascii.isAlphanumeric(src[pos]) or src[pos] == '_')) {
                pos += 1;
                col += 1;
            }
            const word = src[start..pos];
            const kind = lookupKeyword(word) orelse .ident;
            try list.append(allocator, .{
                .kind = kind,
                .lexeme = word,
                .line = tok_line,
                .col = tok_col,
            });
            continue;
        }

        // Two-character operators
        if (ch == '<' and pos + 1 < src.len and src[pos + 1] == '<') {
            try list.append(allocator, .{ .kind = .shl, .lexeme = src[pos .. pos + 2], .line = tok_line, .col = tok_col });
            pos += 2;
            col += 2;
            continue;
        }
        if (ch == '>' and pos + 1 < src.len and src[pos + 1] == '>') {
            try list.append(allocator, .{ .kind = .shr, .lexeme = src[pos .. pos + 2], .line = tok_line, .col = tok_col });
            pos += 2;
            col += 2;
            continue;
        }

        // Single-character punctuation/operators
        const single_kind: ?TokenKind = switch (ch) {
            '{' => .lbrace,
            '}' => .rbrace,
            '(' => .lparen,
            ')' => .rparen,
            ',' => .comma,
            ':' => .colon,
            ';' => .semicolon,
            '|' => .pipe,
            '&' => .amp,
            '^' => .caret,
            '~' => .tilde,
            '!' => .bang,
            '+' => .plus,
            '-' => .minus,
            '*' => .star,
            '/' => .slash,
            '%' => .percent,
            else => null,
        };
        if (single_kind) |k| {
            try list.append(allocator, .{
                .kind = k,
                .lexeme = src[pos .. pos + 1],
                .line = tok_line,
                .col = tok_col,
            });
            pos += 1;
            col += 1;
            continue;
        }

        return error.UnexpectedCharacter;
    }

    try list.append(allocator, .{
        .kind = .eof,
        .lexeme = "",
        .line = line,
        .col = col,
    });

    return .{ .tokens = try list.toOwnedSlice(allocator) };
}

fn lexStringBody(
    allocator: std.mem.Allocator,
    src: []const u8,
    pos: *usize,
    line: *u32,
    col: *u32,
) LexError![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    while (pos.* < src.len) {
        const c = src[pos.*];
        if (c == '"') {
            // Win32 RC doubled-quote escape: "" inside string literal represents literal "
            if (pos.* + 1 < src.len and src[pos.* + 1] == '"') {
                try out.append(allocator, '"');
                pos.* += 2;
                col.* += 2;
                continue;
            }
            pos.* += 1;
            col.* += 1;
            return try out.toOwnedSlice(allocator);
        }
        if (c == '\n') {
            return error.UnterminatedString;
        }
        if (c == '\\') {
            pos.* += 1;
            col.* += 1;
            if (pos.* >= src.len) return error.UnterminatedString;
            const esc = src[pos.*];
            pos.* += 1;
            col.* += 1;
            switch (esc) {
                'n' => try out.append(allocator, '\n'),
                'r' => try out.append(allocator, '\r'),
                't' => try out.append(allocator, '\t'),
                'a' => try out.append(allocator, 0x07),
                'b' => try out.append(allocator, 0x08),
                'f' => try out.append(allocator, 0x0C),
                'v' => try out.append(allocator, 0x0B),
                '"' => try out.append(allocator, '"'),
                '\'' => try out.append(allocator, '\''),
                '\\' => try out.append(allocator, '\\'),
                'x', 'X' => {
                    var val: u32 = 0;
                    var count: usize = 0;
                    while (count < 4 and pos.* < src.len and std.ascii.isHex(src[pos.*])) {
                        val = (val << 4) | hexVal(src[pos.*]);
                        pos.* += 1;
                        col.* += 1;
                        count += 1;
                    }
                    if (val <= 0xFF) {
                        try out.append(allocator, @intCast(val));
                    } else {
                        var utf8_buf: [4]u8 = undefined;
                        const cp: u21 = @intCast(val & 0x1FFFFF);
                        const n = std.unicode.utf8Encode(cp, &utf8_buf) catch 0;
                        if (n > 0) try out.appendSlice(allocator, utf8_buf[0..n]);
                    }
                },
                '0'...'7' => {
                    var val: u32 = esc - '0';
                    var count: usize = 1;
                    while (count < 3 and pos.* < src.len and src[pos.*] >= '0' and src[pos.*] <= '7') {
                        val = (val << 3) | (src[pos.*] - '0');
                        pos.* += 1;
                        col.* += 1;
                        count += 1;
                    }
                    try out.append(allocator, @intCast(val & 0xFF));
                },
                '\n' => {
                    line.* += 1;
                    col.* = 1;
                },
                else => try out.append(allocator, esc),
            }
            continue;
        }
        try out.append(allocator, c);
        pos.* += 1;
        col.* += 1;
    }

    return error.UnterminatedString;
}

fn hexVal(c: u8) u32 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    if (c >= 'A' and c <= 'F') return c - 'A' + 10;
    return 0;
}

const ParsedInt = struct {
    value: i64,
    is_long: bool,
};

fn parseIntLiteral(raw: []const u8) !ParsedInt {
    var end = raw.len;
    var is_long = false;
    while (end > 0) {
        const last = raw[end - 1];
        if (last == 'l' or last == 'L') {
            is_long = true;
            end -= 1;
        } else if (last == 'u' or last == 'U') {
            end -= 1;
        } else break;
    }
    const digits = raw[0..end];
    if (digits.len == 0) return error.InvalidCharacter;

    const uval: u64 = if (digits.len >= 2 and digits[0] == '0' and (digits[1] == 'x' or digits[1] == 'X'))
        try std.fmt.parseInt(u64, digits[2..], 16)
    else if (digits.len > 1 and digits[0] == '0')
        try std.fmt.parseInt(u64, digits[1..], 8)
    else
        try std.fmt.parseInt(u64, digits, 10);

    return .{
        .value = @bitCast(uval),
        .is_long = is_long,
    };
}
