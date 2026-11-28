// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Message Compiler (vodka-mc) — .mc file tokenizer and escape processor.

const std = @import("std");

pub const TokenKind = enum {
    // Header keywords
    kw_message_id_typedef,
    kw_severity_names,
    kw_facility_names,
    kw_language_names,
    kw_output_base,

    // Message definition keywords
    kw_message_id,
    kw_severity,
    kw_facility,
    kw_symbolic_name,
    kw_language,

    // Punctuation
    equals,
    lparen,
    rparen,
    colon,
    plus,
    minus,

    // Values
    identifier,
    number,

    // Comments & structure
    comment,
    comment_copy, // ;// copied to generated .h header
    newline,
    eof,
};

pub const Token = struct {
    kind: TokenKind,
    text: []const u8,
    line: u32,
    col: u32,
};

pub const LexError = error{
    UnexpectedCharacter,
    UnterminatedMessageBody,
    InvalidEscapeSequence,
    InvalidNumber,
    OutOfMemory,
};

pub const Lexer = struct {
    source: []const u8,
    pos: usize = 0,
    line: u32 = 1,
    col: u32 = 1,

    pub fn init(source: []const u8) Lexer {
        var start: usize = 0;
        // Skip optional UTF-8 BOM.
        if (source.len >= 3 and source[0] == 0xEF and source[1] == 0xBB and source[2] == 0xBF) {
            start = 3;
        }
        return .{
            .source = source,
            .pos = start,
            .line = 1,
            .col = 1,
        };
    }

    fn peek(self: *const Lexer) ?u8 {
        if (self.pos >= self.source.len) return null;
        return self.source[self.pos];
    }

    fn peekAt(self: *const Lexer, offset: usize) ?u8 {
        if (self.pos + offset >= self.source.len) return null;
        return self.source[self.pos + offset];
    }

    fn advance(self: *Lexer) ?u8 {
        if (self.pos >= self.source.len) return null;
        const ch = self.source[self.pos];
        self.pos += 1;
        if (ch == '\n') {
            self.line += 1;
            self.col = 1;
        } else {
            self.col += 1;
        }
        return ch;
    }

    fn skipHorizontalSpace(self: *Lexer) void {
        while (self.peek()) |ch| {
            if (ch == ' ' or ch == '\t') {
                _ = self.advance();
            } else {
                break;
            }
        }
    }

    pub fn nextToken(self: *Lexer) LexError!Token {
        self.skipHorizontalSpace();

        const start_line = self.line;
        const start_col = self.col;
        const ch = self.peek() orelse return Token{
            .kind = .eof,
            .text = "",
            .line = start_line,
            .col = start_col,
        };

        // Line endings (\r\n or \n or \r)
        if (ch == '\r' or ch == '\n') {
            const start = self.pos;
            if (ch == '\r') {
                _ = self.advance();
                if (self.peek() == '\n') {
                    _ = self.advance();
                } else {
                    self.line += 1;
                    self.col = 1;
                }
            } else {
                _ = self.advance();
            }
            return Token{
                .kind = .newline,
                .text = self.source[start..self.pos],
                .line = start_line,
                .col = start_col,
            };
        }

        // Comments: ';' or ';//' (copied to .h header)
        if (ch == ';') {
            _ = self.advance();
            var is_copy = false;
            if (self.peek() == '/' and self.peekAt(1) == '/') {
                _ = self.advance();
                _ = self.advance();
                is_copy = true;
            }
            const content_start = self.pos;
            while (self.peek()) |c| {
                if (c == '\r' or c == '\n') break;
                _ = self.advance();
            }
            return Token{
                .kind = if (is_copy) .comment_copy else .comment,
                .text = self.source[content_start..self.pos],
                .line = start_line,
                .col = start_col,
            };
        }

        // Single-character punctuation
        switch (ch) {
            '=' => {
                const start = self.pos;
                _ = self.advance();
                return .{ .kind = .equals, .text = self.source[start..self.pos], .line = start_line, .col = start_col };
            },
            '(' => {
                const start = self.pos;
                _ = self.advance();
                return .{ .kind = .lparen, .text = self.source[start..self.pos], .line = start_line, .col = start_col };
            },
            ')' => {
                const start = self.pos;
                _ = self.advance();
                return .{ .kind = .rparen, .text = self.source[start..self.pos], .line = start_line, .col = start_col };
            },
            ':' => {
                const start = self.pos;
                _ = self.advance();
                return .{ .kind = .colon, .text = self.source[start..self.pos], .line = start_line, .col = start_col };
            },
            '+' => {
                const start = self.pos;
                _ = self.advance();
                return .{ .kind = .plus, .text = self.source[start..self.pos], .line = start_line, .col = start_col };
            },
            '-' => {
                const start = self.pos;
                _ = self.advance();
                return .{ .kind = .minus, .text = self.source[start..self.pos], .line = start_line, .col = start_col };
            },
            else => {},
        }

        // Numbers: decimal, 0x/0X hex, 0 octal
        if (std.ascii.isDigit(ch)) {
            const start = self.pos;
            if (ch == '0' and (self.peekAt(1) == 'x' or self.peekAt(1) == 'X')) {
                _ = self.advance();
                _ = self.advance();
                const hex_start = self.pos;
                while (self.peek()) |c| {
                    if (std.ascii.isHex(c)) {
                        _ = self.advance();
                    } else {
                        break;
                    }
                }
                if (self.pos == hex_start) return error.InvalidNumber;
            } else {
                while (self.peek()) |c| {
                    if (std.ascii.isDigit(c)) {
                        _ = self.advance();
                    } else {
                        break;
                    }
                }
            }
            return Token{
                .kind = .number,
                .text = self.source[start..self.pos],
                .line = start_line,
                .col = start_col,
            };
        }

        // Identifiers & keywords (also allow '-' or '.' inside filenames/identifiers after first char)
        if (std.ascii.isAlphabetic(ch) or ch == '_') {
            const start = self.pos;
            while (self.peek()) |c| {
                if (std.ascii.isAlphanumeric(c) or c == '_' or c == '.') {
                    _ = self.advance();
                } else {
                    break;
                }
            }
            const text = self.source[start..self.pos];
            return Token{
                .kind = classifyKeyword(text),
                .text = text,
                .line = start_line,
                .col = start_col,
            };
        }

        return error.UnexpectedCharacter;
    }

    /// Consume everything remaining on the current line up to and including its line ending.
    pub fn consumeRestOfLine(self: *Lexer) []const u8 {
        const start = self.pos;
        while (self.peek()) |c| {
            if (c == '\r' or c == '\n') break;
            _ = self.advance();
        }
        const slice = self.source[start..self.pos];
        if (self.peek() == '\r') {
            _ = self.advance();
            if (self.peek() == '\n') {
                _ = self.advance();
            } else {
                self.line += 1;
                self.col = 1;
            }
        } else if (self.peek() == '\n') {
            _ = self.advance();
        }
        return slice;
    }

    /// Read raw message body lines starting at the current position until a terminator line
    /// consisting solely of '.' (plus optional trailing whitespace) is encountered, then decode
    /// standard .mc escape sequences (%0, %n, %r, %t, %b, %!, %., %%, %1..%99).
    pub fn readMessageBody(self: *Lexer, allocator: std.mem.Allocator) LexError![]u8 {
        var raw: std.ArrayList(u8) = .empty;
        defer raw.deinit(allocator);

        var terminated = false;
        while (self.pos < self.source.len) {
            const line_start = self.pos;
            while (self.peek()) |c| {
                if (c == '\r' or c == '\n') break;
                _ = self.advance();
            }
            const line_end = self.pos;

            // Consume line ending
            var had_eol = false;
            if (self.peek() == '\r') {
                had_eol = true;
                _ = self.advance();
                if (self.peek() == '\n') {
                    _ = self.advance();
                } else {
                    self.line += 1;
                    self.col = 1;
                }
            } else if (self.peek() == '\n') {
                had_eol = true;
                _ = self.advance();
            }

            const line_slice = self.source[line_start..line_end];
            const trimmed_right = std.mem.trimEnd(u8, line_slice, " \t");
            if (std.mem.eql(u8, trimmed_right, ".")) {
                terminated = true;
                break;
            }

            try raw.appendSlice(allocator, line_slice);
            if (had_eol) {
                try raw.append(allocator, '\n');
            }
        }

        if (!terminated) {
            return error.UnterminatedMessageBody;
        }

        return try processEscapes(allocator, raw.items);
    }
};

pub fn classifyKeyword(text: []const u8) TokenKind {
    if (std.ascii.eqlIgnoreCase(text, "MessageIdTypedef")) return .kw_message_id_typedef;
    if (std.ascii.eqlIgnoreCase(text, "SeverityNames")) return .kw_severity_names;
    if (std.ascii.eqlIgnoreCase(text, "FacilityNames")) return .kw_facility_names;
    if (std.ascii.eqlIgnoreCase(text, "LanguageNames")) return .kw_language_names;
    if (std.ascii.eqlIgnoreCase(text, "OutputBase")) return .kw_output_base;
    if (std.ascii.eqlIgnoreCase(text, "MessageId")) return .kw_message_id;
    if (std.ascii.eqlIgnoreCase(text, "Severity")) return .kw_severity;
    if (std.ascii.eqlIgnoreCase(text, "Facility")) return .kw_facility;
    if (std.ascii.eqlIgnoreCase(text, "SymbolicName")) return .kw_symbolic_name;
    if (std.ascii.eqlIgnoreCase(text, "Language")) return .kw_language;
    return .identifier;
}

pub fn parseNumber(text: []const u8) LexError!u32 {
    if (text.len == 0) return error.InvalidNumber;
    if (text.len >= 3 and text[0] == '0' and (text[1] == 'x' or text[1] == 'X')) {
        return std.fmt.parseInt(u32, text[2..], 16) catch return error.InvalidNumber;
    }
    if (text.len >= 2 and text[0] == '0') {
        return std.fmt.parseInt(u32, text[1..], 8) catch return error.InvalidNumber;
    }
    return std.fmt.parseInt(u32, text, 10) catch return error.InvalidNumber;
}

/// Process .mc message body escape sequences and normalize line endings to CRLF.
/// Supports:
/// - `%0` : terminates message text without trailing CRLF
/// - `%n` : hard CRLF (`\r\n`)
/// - `%r` : hard CR (`\r`)
/// - `%t` : horizontal tab (`\t`)
/// - `%b` : space (` `)
/// - `%!` : literal `!`
/// - `%.` : literal `.`
/// - `%%` : literal `%`
/// - `%1`..`%99` : FormatMessage insertion placeholders (preserved verbatim)
pub fn processEscapes(allocator: std.mem.Allocator, raw: []const u8) LexError![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var i: usize = 0;
    while (i < raw.len) {
        const ch = raw[i];
        if (ch == '\n') {
            try out.appendSlice(allocator, "\r\n");
            i += 1;
            continue;
        }
        if (ch == '%' and i + 1 < raw.len) {
            const next = raw[i + 1];
            switch (next) {
                '0' => {
                    // %0 suppresses trailing line break and ends the message text.
                    break;
                },
                'n' => {
                    try out.appendSlice(allocator, "\r\n");
                    i += 2;
                    continue;
                },
                'r' => {
                    try out.append(allocator, '\r');
                    i += 2;
                    continue;
                },
                't' => {
                    try out.append(allocator, '\t');
                    i += 2;
                    continue;
                },
                'b' => {
                    try out.append(allocator, ' ');
                    i += 2;
                    continue;
                },
                '!' => {
                    try out.append(allocator, '!');
                    i += 2;
                    continue;
                },
                '.' => {
                    try out.append(allocator, '.');
                    i += 2;
                    continue;
                },
                '%' => {
                    try out.append(allocator, '%');
                    i += 2;
                    continue;
                },
                ' ' => {
                    try out.append(allocator, ' ');
                    i += 2;
                    continue;
                },
                '\n' => {
                    // Escaped newline suppresses line break
                    i += 2;
                    continue;
                },
                '1'...'9' => {
                    // FormatMessage insertion %1..%99 (preserve verbatim)
                    try out.append(allocator, '%');
                    try out.append(allocator, next);
                    i += 2;
                    if (i < raw.len and std.ascii.isDigit(raw[i])) {
                        try out.append(allocator, raw[i]);
                        i += 1;
                    }
                    continue;
                },
                else => {
                    // Preserve unknown escapes verbatim for FormatMessage
                    try out.append(allocator, '%');
                    try out.append(allocator, next);
                    i += 2;
                    continue;
                },
            }
        }
        try out.append(allocator, ch);
        i += 1;
    }

    return try out.toOwnedSlice(allocator);
}

test "lexer tokenizes header directives, comments, and numbers" {
    const src =
        \\;// Header doc comment
        \\; Regular comment
        \\MessageIdTypedef=DWORD
        \\SeverityNames=(Success=0x0:STATUS_SEVERITY_SUCCESS)
        \\OutputBase=16
        \\
    ;
    var lex = Lexer.init(src);
    const t0 = try lex.nextToken();
    try std.testing.expectEqual(TokenKind.comment_copy, t0.kind);
    try std.testing.expectEqualStrings(" Header doc comment", t0.text);

    try std.testing.expectEqual(TokenKind.newline, (try lex.nextToken()).kind);
    try std.testing.expectEqual(TokenKind.comment, (try lex.nextToken()).kind);
    try std.testing.expectEqual(TokenKind.newline, (try lex.nextToken()).kind);

    try std.testing.expectEqual(TokenKind.kw_message_id_typedef, (try lex.nextToken()).kind);
    try std.testing.expectEqual(TokenKind.equals, (try lex.nextToken()).kind);
    const td = try lex.nextToken();
    try std.testing.expectEqual(TokenKind.identifier, td.kind);
    try std.testing.expectEqualStrings("DWORD", td.text);
    try std.testing.expectEqual(TokenKind.newline, (try lex.nextToken()).kind);

    try std.testing.expectEqual(TokenKind.kw_severity_names, (try lex.nextToken()).kind);
    try std.testing.expectEqual(TokenKind.equals, (try lex.nextToken()).kind);
    try std.testing.expectEqual(TokenKind.lparen, (try lex.nextToken()).kind);
    try std.testing.expectEqual(TokenKind.identifier, (try lex.nextToken()).kind);
    try std.testing.expectEqual(TokenKind.equals, (try lex.nextToken()).kind);
    const num = try lex.nextToken();
    try std.testing.expectEqual(TokenKind.number, num.kind);
    try std.testing.expectEqual(@as(u32, 0), try parseNumber(num.text));
    try std.testing.expectEqual(TokenKind.colon, (try lex.nextToken()).kind);
    try std.testing.expectEqual(TokenKind.identifier, (try lex.nextToken()).kind);
    try std.testing.expectEqual(TokenKind.rparen, (try lex.nextToken()).kind);
}

test "lexer processes message body escapes and dot terminator" {
    const body_src =
        \\Hello %1!s!%tWorld%b
        \\%.Leading dot and %! bang%nNext%rCR%%pct%0
        \\.
        \\Trailing
    ;
    var lex = Lexer.init(body_src);
    const body = try lex.readMessageBody(std.testing.allocator);
    defer std.testing.allocator.free(body);

    try std.testing.expectEqualStrings(
        "Hello %1!s!\tWorld \r\n.Leading dot and ! bang\r\nNext\rCR%pct",
        body,
    );

    const after = try lex.nextToken();
    try std.testing.expectEqual(TokenKind.identifier, after.kind);
    try std.testing.expectEqualStrings("Trailing", after.text);
}

test "lexer parses hex, decimal, and octal numbers" {
    try std.testing.expectEqual(@as(u32, 0x409), try parseNumber("0x409"));
    try std.testing.expectEqual(@as(u32, 0xFFF), try parseNumber("0XFFF"));
    try std.testing.expectEqual(@as(u32, 42), try parseNumber("42"));
    try std.testing.expectEqual(@as(u32, 0), try parseNumber("0"));
    try std.testing.expectEqual(@as(u32, 63), try parseNumber("077"));
}
