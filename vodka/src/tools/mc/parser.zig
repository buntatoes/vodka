// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Message Compiler (vodka-mc) — .mc AST and semantic validator.

const std = @import("std");
const lexer = @import("lexer.zig");

pub const SeverityDef = struct {
    name: []u8,
    code: u2,
    symbolic_name: ?[]u8 = null,

    pub fn deinit(self: *SeverityDef, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        if (self.symbolic_name) |s| allocator.free(s);
    }
};

pub const FacilityDef = struct {
    name: []u8,
    code: u12,
    symbolic_name: ?[]u8 = null,

    pub fn deinit(self: *FacilityDef, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        if (self.symbolic_name) |s| allocator.free(s);
    }
};

pub const LanguageDef = struct {
    name: []u8,
    lang_id: u16,
    filename: []u8,

    pub fn deinit(self: *LanguageDef, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        allocator.free(self.filename);
    }
};

pub const LanguageBlock = struct {
    lang_name: []u8,
    lang_id: u16,
    text: []u8,
    line: u32,

    pub fn deinit(self: *LanguageBlock, allocator: std.mem.Allocator) void {
        allocator.free(self.lang_name);
        allocator.free(self.text);
    }
};

pub const MessageEntry = struct {
    raw_id: u16,
    severity: u2,
    customer: bool,
    facility: u12,
    code: u32,
    symbolic_name: ?[]u8 = null,
    severity_name: ?[]u8 = null,
    facility_name: ?[]u8 = null,
    blocks: std.ArrayList(LanguageBlock) = .empty,
    line: u32,

    pub fn deinit(self: *MessageEntry, allocator: std.mem.Allocator) void {
        if (self.symbolic_name) |s| allocator.free(s);
        if (self.severity_name) |s| allocator.free(s);
        if (self.facility_name) |s| allocator.free(s);
        for (self.blocks.items) |*b| b.deinit(allocator);
        self.blocks.deinit(allocator);
    }
};

pub const ParseOptions = struct {
    customer_bit: bool = false,
};

pub const ParseError = lexer.LexError || error{
    UnexpectedToken,
    ExpectedEquals,
    ExpectedIdentifier,
    ExpectedNumber,
    ExpectedColon,
    ExpectedOpenParen,
    InvalidSeverityCode,
    InvalidFacilityCode,
    InvalidLanguageId,
    InvalidOutputBase,
    InvalidMessageId,
    UnknownSeverity,
    UnknownFacility,
    UnknownLanguage,
    DuplicateSymbolicName,
    DuplicateMessageLanguage,
    EmptyMessage,
};

pub const McFile = struct {
    typedef_name: ?[]u8 = null,
    output_base: u8 = 16,
    severities: std.ArrayList(SeverityDef) = .empty,
    facilities: std.ArrayList(FacilityDef) = .empty,
    languages: std.ArrayList(LanguageDef) = .empty,
    messages: std.ArrayList(MessageEntry) = .empty,
    header_comments: std.ArrayList([]u8) = .empty,

    pub fn deinit(self: *McFile, allocator: std.mem.Allocator) void {
        if (self.typedef_name) |t| allocator.free(t);
        for (self.severities.items) |*s| s.deinit(allocator);
        self.severities.deinit(allocator);
        for (self.facilities.items) |*f| f.deinit(allocator);
        self.facilities.deinit(allocator);
        for (self.languages.items) |*l| l.deinit(allocator);
        self.languages.deinit(allocator);
        for (self.messages.items) |*m| m.deinit(allocator);
        self.messages.deinit(allocator);
        for (self.header_comments.items) |c| allocator.free(c);
        self.header_comments.deinit(allocator);
    }

    pub fn findSeverity(self: *const McFile, name: []const u8) ?u2 {
        for (self.severities.items) |s| {
            if (std.ascii.eqlIgnoreCase(s.name, name)) return s.code;
        }
        return null;
    }

    pub fn findFacility(self: *const McFile, name: []const u8) ?u12 {
        for (self.facilities.items) |f| {
            if (std.ascii.eqlIgnoreCase(f.name, name)) return f.code;
        }
        return null;
    }

    pub fn findLanguage(self: *const McFile, name: []const u8) ?*const LanguageDef {
        for (self.languages.items) |*l| {
            if (std.ascii.eqlIgnoreCase(l.name, name)) return l;
        }
        return null;
    }

    pub fn findLanguageById(self: *const McFile, lang_id: u16) ?*const LanguageDef {
        for (self.languages.items) |*l| {
            if (l.lang_id == lang_id) return l;
        }
        return null;
    }
};

/// Compute the composite 32-bit NT message code:
/// `(severity << 30) | (customer << 29) | (facility << 16) | id`
pub fn computeMessageCode(severity: u2, customer: bool, facility: u12, id: u16) u32 {
    return (@as(u32, severity) << 30) |
        (@as(u32, @intFromBool(customer)) << 29) |
        (@as(u32, facility) << 16) |
        @as(u32, id);
}

const Parser = struct {
    allocator: std.mem.Allocator,
    lex: lexer.Lexer,
    peeked: ?lexer.Token = null,
    file: McFile,
    opts: ParseOptions,
    has_prev_id: bool = false,
    last_raw_id: u16 = 0,
    last_severity: u2 = 0,
    last_facility: u12 = 0,
    seen_symbols: std.StringHashMapUnmanaged(void) = .empty,
    seen_code_lang: std.AutoHashMapUnmanaged(u64, void) = .empty,

    fn init(allocator: std.mem.Allocator, source: []const u8, opts: ParseOptions) !Parser {
        var p = Parser{
            .allocator = allocator,
            .lex = lexer.Lexer.init(source),
            .file = .{},
            .opts = opts,
        };
        errdefer p.deinitOnError();
        try p.seedDefaults();
        return p;
    }

    fn deinitOnError(self: *Parser) void {
        self.seen_symbols.deinit(self.allocator);
        self.seen_code_lang.deinit(self.allocator);
        self.file.deinit(self.allocator);
    }

    fn seedDefaults(self: *Parser) !void {
        // Built-in default SeverityNames
        try self.addOrUpdateSeverity("Success", 0x0, null);
        try self.addOrUpdateSeverity("Informational", 0x1, null);
        try self.addOrUpdateSeverity("Warning", 0x2, null);
        try self.addOrUpdateSeverity("Error", 0x3, null);

        // Built-in default FacilityNames
        try self.addOrUpdateFacility("System", 0x0, null);
        try self.addOrUpdateFacility("Application", 0xFFF, null);

        // Built-in default LanguageNames
        try self.addOrUpdateLanguage("English", 0x409, "MSG00001");
    }

    fn addOrUpdateSeverity(self: *Parser, name: []const u8, code: u2, sym: ?[]const u8) !void {
        for (self.file.severities.items) |*s| {
            if (std.ascii.eqlIgnoreCase(s.name, name)) {
                s.code = code;
                if (s.symbolic_name) |old| self.allocator.free(old);
                s.symbolic_name = if (sym) |sn| try self.allocator.dupe(u8, sn) else null;
                return;
            }
        }
        const name_dup = try self.allocator.dupe(u8, name);
        errdefer self.allocator.free(name_dup);
        const sym_dup = if (sym) |sn| try self.allocator.dupe(u8, sn) else null;
        errdefer if (sym_dup) |sd| self.allocator.free(sd);
        try self.file.severities.append(self.allocator, .{
            .name = name_dup,
            .code = code,
            .symbolic_name = sym_dup,
        });
    }

    fn addOrUpdateFacility(self: *Parser, name: []const u8, code: u12, sym: ?[]const u8) !void {
        for (self.file.facilities.items) |*f| {
            if (std.ascii.eqlIgnoreCase(f.name, name)) {
                f.code = code;
                if (f.symbolic_name) |old| self.allocator.free(old);
                f.symbolic_name = if (sym) |sn| try self.allocator.dupe(u8, sn) else null;
                return;
            }
        }
        const name_dup = try self.allocator.dupe(u8, name);
        errdefer self.allocator.free(name_dup);
        const sym_dup = if (sym) |sn| try self.allocator.dupe(u8, sn) else null;
        errdefer if (sym_dup) |sd| self.allocator.free(sd);
        try self.file.facilities.append(self.allocator, .{
            .name = name_dup,
            .code = code,
            .symbolic_name = sym_dup,
        });
    }

    fn addOrUpdateLanguage(self: *Parser, name: []const u8, lang_id: u16, filename: []const u8) !void {
        for (self.file.languages.items) |*l| {
            if (std.ascii.eqlIgnoreCase(l.name, name)) {
                l.lang_id = lang_id;
                self.allocator.free(l.filename);
                l.filename = try self.allocator.dupe(u8, filename);
                return;
            }
        }
        const name_dup = try self.allocator.dupe(u8, name);
        errdefer self.allocator.free(name_dup);
        const file_dup = try self.allocator.dupe(u8, filename);
        errdefer self.allocator.free(file_dup);
        try self.file.languages.append(self.allocator, .{
            .name = name_dup,
            .lang_id = lang_id,
            .filename = file_dup,
        });
    }

    fn peekTok(self: *Parser) ParseError!lexer.Token {
        if (self.peeked) |t| return t;
        const t = try self.lex.nextToken();
        self.peeked = t;
        return t;
    }

    fn nextTok(self: *Parser) ParseError!lexer.Token {
        if (self.peeked) |t| {
            self.peeked = null;
            return t;
        }
        return try self.lex.nextToken();
    }

    fn skipIgnorable(self: *Parser) ParseError!void {
        while (true) {
            const t = try self.peekTok();
            switch (t.kind) {
                .newline, .comment => _ = try self.nextTok(),
                .comment_copy => {
                    _ = try self.nextTok();
                    try self.file.header_comments.append(self.allocator, try self.allocator.dupe(u8, t.text));
                },
                else => return,
            }
        }
    }

    fn expectEquals(self: *Parser) ParseError!void {
        const t = try self.nextTok();
        if (t.kind != .equals) return error.ExpectedEquals;
    }

    fn parseSeverityNames(self: *Parser) ParseError!void {
        try self.expectEquals();
        const open = try self.nextTok();
        if (open.kind != .lparen) return error.ExpectedOpenParen;

        while (true) {
            try self.skipIgnorable();
            const tok = try self.nextTok();
            if (tok.kind == .rparen) break;
            if (tok.kind != .identifier) return error.ExpectedIdentifier;

            try self.expectEquals();
            const val_tok = try self.nextTok();
            if (val_tok.kind != .number) return error.ExpectedNumber;
            const raw_val = try lexer.parseNumber(val_tok.text);
            if (raw_val > 3) return error.InvalidSeverityCode;

            var sym_name: ?[]const u8 = null;
            const after = try self.peekTok();
            if (after.kind == .colon) {
                _ = try self.nextTok();
                const sym_tok = try self.nextTok();
                if (sym_tok.kind != .identifier) return error.ExpectedIdentifier;
                sym_name = sym_tok.text;
            }
            try self.addOrUpdateSeverity(tok.text, @intCast(raw_val), sym_name);
        }
    }

    fn parseFacilityNames(self: *Parser) ParseError!void {
        try self.expectEquals();
        const open = try self.nextTok();
        if (open.kind != .lparen) return error.ExpectedOpenParen;

        while (true) {
            try self.skipIgnorable();
            const tok = try self.nextTok();
            if (tok.kind == .rparen) break;
            if (tok.kind != .identifier) return error.ExpectedIdentifier;

            try self.expectEquals();
            const val_tok = try self.nextTok();
            if (val_tok.kind != .number) return error.ExpectedNumber;
            const raw_val = try lexer.parseNumber(val_tok.text);
            if (raw_val > 0xFFF) return error.InvalidFacilityCode;

            var sym_name: ?[]const u8 = null;
            const after = try self.peekTok();
            if (after.kind == .colon) {
                _ = try self.nextTok();
                const sym_tok = try self.nextTok();
                if (sym_tok.kind != .identifier) return error.ExpectedIdentifier;
                sym_name = sym_tok.text;
            }
            try self.addOrUpdateFacility(tok.text, @intCast(raw_val), sym_name);
        }
    }

    fn parseLanguageNames(self: *Parser) ParseError!void {
        try self.expectEquals();
        const open = try self.nextTok();
        if (open.kind != .lparen) return error.ExpectedOpenParen;

        while (true) {
            try self.skipIgnorable();
            const tok = try self.nextTok();
            if (tok.kind == .rparen) break;
            if (tok.kind != .identifier) return error.ExpectedIdentifier;

            try self.expectEquals();
            const val_tok = try self.nextTok();
            if (val_tok.kind != .number) return error.ExpectedNumber;
            const raw_val = try lexer.parseNumber(val_tok.text);
            if (raw_val > 0xFFFF) return error.InvalidLanguageId;

            const colon_tok = try self.nextTok();
            if (colon_tok.kind != .colon) return error.ExpectedColon;
            const fname_tok = try self.nextTok();
            if (fname_tok.kind != .identifier) return error.ExpectedIdentifier;

            try self.addOrUpdateLanguage(tok.text, @intCast(raw_val), fname_tok.text);
        }
    }

    fn parseMessageEntry(self: *Parser, start_line: u32) ParseError!void {
        try self.expectEquals();

        // Parse MessageId value: empty (auto +1), +N (relative), or explicit number
        var raw_id: u16 = 0;
        const id_tok = try self.peekTok();
        switch (id_tok.kind) {
            .newline, .comment, .comment_copy, .eof => {
                if (self.has_prev_id) {
                    const next_val = @as(u32, self.last_raw_id) + 1;
                    if (next_val > 0xFFFF) return error.InvalidMessageId;
                    raw_id = @intCast(next_val);
                } else {
                    raw_id = 0;
                }
            },
            .plus => {
                _ = try self.nextTok();
                const delta_tok = try self.nextTok();
                if (delta_tok.kind != .number) return error.ExpectedNumber;
                const delta = try lexer.parseNumber(delta_tok.text);
                const base: u32 = if (self.has_prev_id) self.last_raw_id else 0;
                const next_val = base + delta;
                if (next_val > 0xFFFF) return error.InvalidMessageId;
                raw_id = @intCast(next_val);
            },
            .number => {
                _ = try self.nextTok();
                const val = try lexer.parseNumber(id_tok.text);
                if (val > 0xFFFF) return error.InvalidMessageId;
                raw_id = @intCast(val);
            },
            else => return error.InvalidMessageId,
        }

        self.has_prev_id = true;
        self.last_raw_id = raw_id;

        var entry = MessageEntry{
            .raw_id = raw_id,
            .severity = self.last_severity,
            .customer = self.opts.customer_bit,
            .facility = self.last_facility,
            .code = 0,
            .line = start_line,
        };
        errdefer entry.deinit(self.allocator);

        // Parse optional Severity=, Facility=, SymbolicName= lines before Language= blocks
        while (true) {
            try self.skipIgnorable();
            const tok = try self.peekTok();
            switch (tok.kind) {
                .kw_severity => {
                    _ = try self.nextTok();
                    try self.expectEquals();
                    const v = try self.nextTok();
                    if (v.kind == .identifier) {
                        const sev = self.file.findSeverity(v.text) orelse return error.UnknownSeverity;
                        entry.severity = sev;
                        self.last_severity = sev;
                        if (entry.severity_name) |old| self.allocator.free(old);
                        entry.severity_name = try self.allocator.dupe(u8, v.text);
                    } else if (v.kind == .number) {
                        const n = try lexer.parseNumber(v.text);
                        if (n > 3) return error.InvalidSeverityCode;
                        entry.severity = @intCast(n);
                        self.last_severity = @intCast(n);
                    } else {
                        return error.UnexpectedToken;
                    }
                },
                .kw_facility => {
                    _ = try self.nextTok();
                    try self.expectEquals();
                    const v = try self.nextTok();
                    if (v.kind == .identifier) {
                        const fac = self.file.findFacility(v.text) orelse return error.UnknownFacility;
                        entry.facility = fac;
                        self.last_facility = fac;
                        if (entry.facility_name) |old| self.allocator.free(old);
                        entry.facility_name = try self.allocator.dupe(u8, v.text);
                    } else if (v.kind == .number) {
                        const n = try lexer.parseNumber(v.text);
                        if (n > 0xFFF) return error.InvalidFacilityCode;
                        entry.facility = @intCast(n);
                        self.last_facility = @intCast(n);
                    } else {
                        return error.UnexpectedToken;
                    }
                },
                .kw_symbolic_name => {
                    _ = try self.nextTok();
                    try self.expectEquals();
                    const v = try self.nextTok();
                    if (v.kind != .identifier) return error.ExpectedIdentifier;
                    if (entry.symbolic_name) |old| self.allocator.free(old);
                    entry.symbolic_name = try self.allocator.dupe(u8, v.text);
                },
                .kw_language => break,
                else => break,
            }
        }

        entry.code = computeMessageCode(entry.severity, entry.customer, entry.facility, entry.raw_id);

        if (entry.symbolic_name) |sym| {
            if (self.seen_symbols.contains(sym)) {
                return error.DuplicateSymbolicName;
            }
        }

        // Parse one or more Language=<name> blocks
        while (true) {
            try self.skipIgnorable();
            const tok = try self.peekTok();
            if (tok.kind != .kw_language) break;
            const lang_line = tok.line;
            _ = try self.nextTok();
            try self.expectEquals();

            const name_tok = try self.nextTok();
            if (name_tok.kind != .identifier) return error.ExpectedIdentifier;
            const lang_def = self.file.findLanguage(name_tok.text) orelse return error.UnknownLanguage;
            const lang_id = lang_def.lang_id;

            // Ensure duplicate (code, lang_id) is caught
            const key: u64 = (@as(u64, entry.code) << 16) | @as(u64, lang_id);
            if (self.seen_code_lang.contains(key)) {
                return error.DuplicateMessageLanguage;
            }

            // Clear any peeked token and consume remainder of Language= line before reading body
            if (self.peeked != null) {
                const p = self.peeked.?;
                self.peeked = null;
                if (p.kind != .newline) return error.UnexpectedToken;
            } else {
                _ = self.lex.consumeRestOfLine();
            }

            const body_text = try self.lex.readMessageBody(self.allocator);
            errdefer self.allocator.free(body_text);
            const lname_dup = try self.allocator.dupe(u8, lang_def.name);
            errdefer self.allocator.free(lname_dup);

            try self.seen_code_lang.put(self.allocator, key, {});
            try entry.blocks.append(self.allocator, .{
                .lang_name = lname_dup,
                .lang_id = lang_id,
                .text = body_text,
                .line = lang_line,
            });
        }

        if (entry.blocks.items.len == 0) {
            return error.EmptyMessage;
        }

        try self.file.messages.append(self.allocator, entry);
        // Record symbolic name using the slice owned by entry in self.file.messages
        if (self.file.messages.items[self.file.messages.items.len - 1].symbolic_name) |sym| {
            try self.seen_symbols.put(self.allocator, sym, {});
        }
    }

    fn parse(self: *Parser) ParseError!void {
        while (true) {
            try self.skipIgnorable();
            const tok = try self.nextTok();
            switch (tok.kind) {
                .eof => break,
                .kw_message_id_typedef => {
                    try self.expectEquals();
                    const td = try self.nextTok();
                    if (td.kind != .identifier) return error.ExpectedIdentifier;
                    if (self.file.typedef_name) |old| self.allocator.free(old);
                    self.file.typedef_name = try self.allocator.dupe(u8, td.text);
                },
                .kw_output_base => {
                    try self.expectEquals();
                    const b = try self.nextTok();
                    if (b.kind != .number) return error.ExpectedNumber;
                    const base = try lexer.parseNumber(b.text);
                    if (base != 10 and base != 16) return error.InvalidOutputBase;
                    self.file.output_base = @intCast(base);
                },
                .kw_severity_names => try self.parseSeverityNames(),
                .kw_facility_names => try self.parseFacilityNames(),
                .kw_language_names => try self.parseLanguageNames(),
                .kw_message_id => try self.parseMessageEntry(tok.line),
                else => return error.UnexpectedToken,
            }
        }
    }
};

pub fn parseMc(allocator: std.mem.Allocator, source: []const u8, opts: ParseOptions) ParseError!McFile {
    var p = try Parser.init(allocator, source, opts);
    errdefer p.deinitOnError();
    try p.parse();
    p.seen_symbols.deinit(allocator);
    p.seen_code_lang.deinit(allocator);
    return p.file;
}

test "parser computes NT message codes and auto-increments IDs" {
    const src =
        \\MessageIdTypedef=NTSTATUS
        \\SeverityNames=(
        \\    Success=0x0:STATUS_SEVERITY_SUCCESS
        \\    Informational=0x1:STATUS_SEVERITY_INFORMATIONAL
        \\    Warning=0x2:STATUS_SEVERITY_WARNING
        \\    Error=0x3:STATUS_SEVERITY_ERROR
        \\)
        \\FacilityNames=(
        \\    System=0x0:FACILITY_SYSTEM
        \\    Runtime=0x2:FACILITY_RUNTIME
        \\)
        \\LanguageNames=(
        \\    English=0x409:MSG00001
        \\    French=0x40C:MSG00002
        \\)
        \\
        \\MessageId=0x100
        \\Severity=Error
        \\Facility=Runtime
        \\SymbolicName=MSG_BAD_COMMAND
        \\Language=English
        \\The command %1 is invalid.%0
        \\.
        \\Language=French
        \\La commande %1 est invalide.%0
        \\.
        \\
        \\MessageId=+1
        \\SymbolicName=MSG_NEXT_ERR
        \\Language=English
        \\Next error message.
        \\.
        \\
        \\MessageId=
        \\Severity=Informational
        \\SymbolicName=MSG_AUTO_INFO
        \\Language=English
        \\Auto incremented info.%0
        \\.
    ;

    var mc = try parseMc(std.testing.allocator, src, .{ .customer_bit = true });
    defer mc.deinit(std.testing.allocator);

    try std.testing.expectEqualStrings("NTSTATUS", mc.typedef_name.?);
    try std.testing.expectEqual(@as(usize, 3), mc.messages.items.len);

    // (3 << 30) | (1 << 29) | (2 << 16) | 0x100 = 0xE0020100
    const m0 = mc.messages.items[0];
    try std.testing.expectEqual(@as(u32, 0xE0020100), m0.code);
    try std.testing.expectEqualStrings("MSG_BAD_COMMAND", m0.symbolic_name.?);
    try std.testing.expectEqual(@as(usize, 2), m0.blocks.items.len);
    try std.testing.expectEqual(@as(u16, 0x409), m0.blocks.items[0].lang_id);
    try std.testing.expectEqual(@as(u16, 0x40C), m0.blocks.items[1].lang_id);

    // Auto +1 inherits previous severity & facility -> 0xE0020101
    const m1 = mc.messages.items[1];
    try std.testing.expectEqual(@as(u32, 0xE0020101), m1.code);

    // Empty MessageId= auto-increments to 0x102 with Severity=1 -> (1<<30)|(1<<29)|(2<<16)|0x102 = 0x60020102
    const m2 = mc.messages.items[2];
    try std.testing.expectEqual(@as(u32, 0x60020102), m2.code);
}

test "parser detects duplicate symbolic names and duplicate message-language pairs" {
    const dup_sym =
        \\MessageId=1
        \\SymbolicName=DUP_NAME
        \\Language=English
        \\One
        \\.
        \\MessageId=2
        \\SymbolicName=DUP_NAME
        \\Language=English
        \\Two
        \\.
    ;
    try std.testing.expectError(error.DuplicateSymbolicName, parseMc(std.testing.allocator, dup_sym, .{}));

    const dup_lang =
        \\MessageId=1
        \\SymbolicName=ONE
        \\Language=English
        \\First
        \\.
        \\Language=English
        \\Second
        \\.
    ;
    try std.testing.expectError(error.DuplicateMessageLanguage, parseMc(std.testing.allocator, dup_lang, .{}));
}
