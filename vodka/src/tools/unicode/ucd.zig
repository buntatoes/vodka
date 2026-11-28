// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Unicode Character Database (UCD) parser, property model,
// Win32 GetStringTypeW (CTYPE1/CTYPE2/CTYPE3) classifiers, and built-in BMP baseline.
// Even the Dog Ending credits decode cleanly in UTF-16LE.

const std = @import("std");

pub const MAX_DECOMP_LEN: usize = 18;
pub const MAX_CASEFOLD_LEN: usize = 4;

pub const GeneralCategory = enum(u8) {
    Lu, // Letter, Uppercase
    Ll, // Letter, Lowercase
    Lt, // Letter, Titlecase
    Lm, // Letter, Modifier
    Lo, // Letter, Other
    Mn, // Mark, Nonspacing
    Mc, // Mark, Spacing Combining
    Me, // Mark, Enclosing
    Nd, // Number, Decimal Digit
    Nl, // Number, Letter
    No, // Number, Other
    Pc, // Punctuation, Connector
    Pd, // Punctuation, Dash
    Ps, // Punctuation, Open
    Pe, // Punctuation, Close
    Pi, // Punctuation, Initial quote
    Pf, // Punctuation, Final quote
    Po, // Punctuation, Other
    Sm, // Symbol, Math
    Sc, // Symbol, Currency
    Sk, // Symbol, Modifier
    So, // Symbol, Other
    Zs, // Separator, Space
    Zl, // Separator, Line
    Zp, // Separator, Paragraph
    Cc, // Other, Control
    Cf, // Other, Format
    Cs, // Other, Surrogate
    Co, // Other, Private Use
    Cn, // Other, Not Assigned

    pub fn fromString(s: []const u8) !GeneralCategory {
        const map = std.StaticStringMap(GeneralCategory).initComptime(.{
            .{ "Lu", .Lu }, .{ "Ll", .Ll }, .{ "Lt", .Lt }, .{ "Lm", .Lm }, .{ "Lo", .Lo },
            .{ "Mn", .Mn }, .{ "Mc", .Mc }, .{ "Me", .Me },
            .{ "Nd", .Nd }, .{ "Nl", .Nl }, .{ "No", .No },
            .{ "Pc", .Pc }, .{ "Pd", .Pd }, .{ "Ps", .Ps }, .{ "Pe", .Pe }, .{ "Pi", .Pi }, .{ "Pf", .Pf }, .{ "Po", .Po },
            .{ "Sm", .Sm }, .{ "Sc", .Sc }, .{ "Sk", .Sk }, .{ "So", .So },
            .{ "Zs", .Zs }, .{ "Zl", .Zl }, .{ "Zp", .Zp },
            .{ "Cc", .Cc }, .{ "Cf", .Cf }, .{ "Cs", .Cs }, .{ "Co", .Co }, .{ "Cn", .Cn },
        });
        return map.get(s) orelse error.InvalidGeneralCategory;
    }

    pub fn toString(self: GeneralCategory) []const u8 {
        return @tagName(self);
    }

    pub fn isLetter(self: GeneralCategory) bool {
        return switch (self) {
            .Lu, .Ll, .Lt, .Lm, .Lo => true,
            else => false,
        };
    }

    pub fn isMark(self: GeneralCategory) bool {
        return switch (self) {
            .Mn, .Mc, .Me => true,
            else => false,
        };
    }

    pub fn isNumber(self: GeneralCategory) bool {
        return switch (self) {
            .Nd, .Nl, .No => true,
            else => false,
        };
    }

    pub fn isPunctuation(self: GeneralCategory) bool {
        return switch (self) {
            .Pc, .Pd, .Ps, .Pe, .Pi, .Pf, .Po => true,
            else => false,
        };
    }

    pub fn isSymbol(self: GeneralCategory) bool {
        return switch (self) {
            .Sm, .Sc, .Sk, .So => true,
            else => false,
        };
    }

    pub fn isSeparator(self: GeneralCategory) bool {
        return switch (self) {
            .Zs, .Zl, .Zp => true,
            else => false,
        };
    }
};

pub const BidiClass = enum(u8) {
    L, // Left-to-Right
    R, // Right-to-Left
    AL, // Right-to-Left Arabic
    EN, // European Number
    ES, // European Number Separator
    ET, // European Number Terminator
    AN, // Arabic Number
    CS, // Common Number Separator
    NSM, // Nonspacing Mark
    BN, // Boundary Neutral
    B, // Paragraph Separator
    S, // Segment Separator
    WS, // Whitespace
    ON, // Other Neutrals
    LRE, // Left-to-Right Embedding
    LRO, // Left-to-Right Override
    RLE, // Right-to-Left Embedding
    RLO, // Right-to-Left Override
    PDF, // Pop Directional Format
    LRI, // Left-to-Right Isolate
    RLI, // Right-to-Left Isolate
    FSI, // First Strong Isolate
    PDI, // Pop Directional Isolate

    pub fn fromString(s: []const u8) !BidiClass {
        const map = std.StaticStringMap(BidiClass).initComptime(.{
            .{ "L", .L },     .{ "R", .R },     .{ "AL", .AL },   .{ "EN", .EN },
            .{ "ES", .ES },   .{ "ET", .ET },   .{ "AN", .AN },   .{ "CS", .CS },
            .{ "NSM", .NSM }, .{ "BN", .BN },   .{ "B", .B },     .{ "S", .S },
            .{ "WS", .WS },   .{ "ON", .ON },   .{ "LRE", .LRE }, .{ "LRO", .LRO },
            .{ "RLE", .RLE }, .{ "RLO", .RLO }, .{ "PDF", .PDF }, .{ "LRI", .LRI },
            .{ "RLI", .RLI }, .{ "FSI", .FSI }, .{ "PDI", .PDI },
        });
        return map.get(s) orelse error.InvalidBidiClass;
    }

    pub fn toString(self: BidiClass) []const u8 {
        return @tagName(self);
    }
};

pub const EastAsianWidth = enum(u8) {
    N, // Neutral
    A, // Ambiguous
    H, // Halfwidth
    W, // Wide
    F, // Fullwidth
    Na, // Narrow

    pub fn fromString(s: []const u8) !EastAsianWidth {
        const map = std.StaticStringMap(EastAsianWidth).initComptime(.{
            .{ "N", .N },
            .{ "A", .A },
            .{ "H", .H },
            .{ "W", .W },
            .{ "F", .F },
            .{ "Na", .Na },
        });
        return map.get(s) orelse error.InvalidEastAsianWidth;
    }

    pub fn toString(self: EastAsianWidth) []const u8 {
        return @tagName(self);
    }
};

pub const DecompositionTag = enum(u8) {
    none,
    canonical,
    font,
    noBreak,
    initial,
    medial,
    final,
    isolated,
    circle,
    super,
    sub,
    vertical,
    wide,
    narrow,
    small,
    square,
    fraction,
    compat,

    pub fn fromString(tag: []const u8) DecompositionTag {
        const map = std.StaticStringMap(DecompositionTag).initComptime(.{
            .{ "<font>", .font },
            .{ "<noBreak>", .noBreak },
            .{ "<initial>", .initial },
            .{ "<medial>", .medial },
            .{ "<final>", .final },
            .{ "<isolated>", .isolated },
            .{ "<circle>", .circle },
            .{ "<super>", .super },
            .{ "<sub>", .sub },
            .{ "<vertical>", .vertical },
            .{ "<wide>", .wide },
            .{ "<narrow>", .narrow },
            .{ "<small>", .small },
            .{ "<square>", .square },
            .{ "<fraction>", .fraction },
            .{ "<compat>", .compat },
        });
        return map.get(tag) orelse .compat;
    }

    pub fn isCanonical(self: DecompositionTag) bool {
        return self == .canonical;
    }
};

pub const DecompSeq = struct {
    items: [MAX_DECOMP_LEN]u21 = @splat(0),
    len: u8 = 0,

    pub fn slice(self: *const DecompSeq) []const u21 {
        return self.items[0..self.len];
    }

    pub fn fromSlice(cps: []const u21) DecompSeq {
        var seq: DecompSeq = .{};
        const count = @min(cps.len, MAX_DECOMP_LEN);
        for (0..count) |idx| {
            seq.items[idx] = cps[idx];
        }
        seq.len = @intCast(count);
        return seq;
    }
};

pub const UcdRecord = struct {
    codepoint: u21,
    name: []const u8,
    category: GeneralCategory,
    combining_class: u8 = 0,
    bidi_class: BidiClass = .L,
    decomposition_tag: DecompositionTag = .none,
    decomposition_cps: DecompSeq = .{},
    decimal_digit: ?u8 = null,
    simple_upper: ?u21 = null,
    simple_lower: ?u21 = null,
    simple_title: ?u21 = null,
    east_asian_width: EastAsianWidth = .N,
    bidi_mirror: ?u21 = null,
};

pub const CaseFoldingStatus = enum(u8) {
    C, // Common case folding
    S, // Simple case folding
    F, // Full case folding
    T, // Special Turkic case folding

    pub fn fromString(s: []const u8) !CaseFoldingStatus {
        if (s.len != 1) return error.InvalidCaseFoldingStatus;
        return switch (s[0]) {
            'C' => .C,
            'S' => .S,
            'F' => .F,
            'T' => .T,
            else => error.InvalidCaseFoldingStatus,
        };
    }
};

pub const CaseFoldingEntry = struct {
    codepoint: u21,
    status: CaseFoldingStatus,
    mapping: [MAX_CASEFOLD_LEN]u21 = @splat(0),
    mapping_len: u8 = 0,

    pub fn mappingSlice(self: *const CaseFoldingEntry) []const u21 {
        return self.mapping[0..self.mapping_len];
    }
};

pub const BidiMirrorEntry = struct {
    codepoint: u21,
    mirror: u21,
};

pub const EastAsianWidthEntry = struct {
    start: u21,
    end: u21,
    width: EastAsianWidth,
};

// ============================================================================
// Win32 GetStringTypeW Constants & Classifiers
// ============================================================================

pub const C1_UPPER: u16 = 0x0001;
pub const C1_LOWER: u16 = 0x0002;
pub const C1_DIGIT: u16 = 0x0004;
pub const C1_SPACE: u16 = 0x0008;
pub const C1_PUNCT: u16 = 0x0010;
pub const C1_CNTRL: u16 = 0x0020;
pub const C1_BLANK: u16 = 0x0040;
pub const C1_XDIGIT: u16 = 0x0080;
pub const C1_ALPHA: u16 = 0x0100;
pub const C1_DEFINED: u16 = 0x0200;

pub const C2_NOTAPPLICABLE: u16 = 0x0000;
pub const C2_LEFTTORIGHT: u16 = 0x0001;
pub const C2_RIGHTTOLEFT: u16 = 0x0002;
pub const C2_EUROPENUMBER: u16 = 0x0003;
pub const C2_EUROPESEPARATOR: u16 = 0x0004;
pub const C2_EUROPETERMINATOR: u16 = 0x0005;
pub const C2_ARABICNUMBER: u16 = 0x0006;
pub const C2_COMMONSEPARATOR: u16 = 0x0007;
pub const C2_BLOCKSEPARATOR: u16 = 0x0008;
pub const C2_SEGMENTSEPARATOR: u16 = 0x0009;
pub const C2_WHITESPACE: u16 = 0x000A;
pub const C2_OTHERNEUTRAL: u16 = 0x000B;

pub const C3_NONSPACING: u16 = 0x0001;
pub const C3_DIACRITIC: u16 = 0x0002;
pub const C3_VOWELMARK: u16 = 0x0004;
pub const C3_SYMBOL: u16 = 0x0008;
pub const C3_KATAKANA: u16 = 0x0010;
pub const C3_HIRAGANA: u16 = 0x0020;
pub const C3_HALFWIDTH: u16 = 0x0040;
pub const C3_FULLWIDTH: u16 = 0x0080;
pub const C3_IDEOGRAPH: u16 = 0x0100;
pub const C3_KASHIDA: u16 = 0x0200;
pub const C3_LEXICAL: u16 = 0x0400;
pub const C3_ALPHA: u16 = 0x8000;

pub fn computeCType1(rec: UcdRecord) u16 {
    if (rec.category == .Cn) return 0;

    var flags: u16 = C1_DEFINED;
    const cp = rec.codepoint;

    switch (rec.category) {
        .Lu, .Lt => flags |= C1_UPPER | C1_ALPHA,
        .Ll => flags |= C1_LOWER | C1_ALPHA,
        .Lm, .Lo => flags |= C1_ALPHA,
        .Nd => flags |= C1_DIGIT,
        .Zs => {
            flags |= C1_SPACE | C1_BLANK;
        },
        .Zl, .Zp => {
            flags |= C1_SPACE;
        },
        .Cc => {
            flags |= C1_CNTRL;
            if (cp >= 0x0009 and cp <= 0x000D) {
                flags |= C1_SPACE;
            }
            if (cp == 0x0009) {
                flags |= C1_BLANK;
            }
        },
        .Pc, .Pd, .Ps, .Pe, .Pi, .Pf, .Po, .Sm, .Sc, .Sk, .So => {
            flags |= C1_PUNCT;
        },
        else => {},
    }

    // Hexadecimal digits (ASCII and Fullwidth)
    if ((cp >= '0' and cp <= '9') or
        (cp >= 'A' and cp <= 'F') or
        (cp >= 'a' and cp <= 'f') or
        (cp >= 0xFF10 and cp <= 0xFF19) or
        (cp >= 0xFF21 and cp <= 0xFF26) or
        (cp >= 0xFF41 and cp <= 0xFF46))
    {
        flags |= C1_XDIGIT;
    }

    return flags;
}

pub fn computeCType2(bidi: BidiClass) u16 {
    return switch (bidi) {
        .L, .LRE, .LRO, .LRI => C2_LEFTTORIGHT,
        .R, .AL, .RLE, .RLO, .RLI => C2_RIGHTTOLEFT,
        .EN => C2_EUROPENUMBER,
        .ES => C2_EUROPESEPARATOR,
        .ET => C2_EUROPETERMINATOR,
        .AN => C2_ARABICNUMBER,
        .CS => C2_COMMONSEPARATOR,
        .B => C2_BLOCKSEPARATOR,
        .S => C2_SEGMENTSEPARATOR,
        .WS => C2_WHITESPACE,
        .ON, .NSM, .BN, .PDF, .FSI, .PDI => C2_OTHERNEUTRAL,
    };
}

pub fn computeCType3(rec: UcdRecord) u16 {
    var flags: u16 = 0;
    const cp = rec.codepoint;

    if (rec.category.isLetter()) {
        flags |= C3_ALPHA;
    }

    switch (rec.category) {
        .Mn => {
            flags |= C3_NONSPACING;
            if ((cp >= 0x0300 and cp <= 0x036F) or
                (cp >= 0x1AB0 and cp <= 0x1AFF) or
                (cp >= 0x1DC0 and cp <= 0x1DFF) or
                (cp >= 0x20D0 and cp <= 0x20FF) or
                (cp >= 0xFE20 and cp <= 0xFE2F))
            {
                flags |= C3_DIACRITIC;
            }
            if ((cp >= 0x05B0 and cp <= 0x05BC) or
                (cp >= 0x064B and cp <= 0x0655) or
                (cp >= 0x093C and cp <= 0x094D))
            {
                flags |= C3_VOWELMARK;
            }
        },
        .Mc => {
            flags |= C3_VOWELMARK;
        },
        .Me => {
            flags |= C3_NONSPACING;
        },
        .Sm, .Sc, .Sk, .So => {
            flags |= C3_SYMBOL;
            if (cp == 0x005E or cp == 0x0060 or cp == 0x00A8 or cp == 0x00AF or cp == 0x00B4 or cp == 0x00B8) {
                flags |= C3_DIACRITIC;
            }
        },
        else => {},
    }

    // Hiragana
    if (cp >= 0x3041 and cp <= 0x309F) {
        flags |= C3_HIRAGANA;
    }

    // Katakana (fullwidth & halfwidth)
    if ((cp >= 0x30A0 and cp <= 0x30FF) or
        (cp >= 0x31F0 and cp <= 0x31FF) or
        (cp >= 0xFF66 and cp <= 0xFF9F))
    {
        flags |= C3_KATAKANA;
    }

    // Halfwidth
    if (rec.east_asian_width == .H or
        (cp >= 0xFF61 and cp <= 0xFFDC) or
        (cp >= 0xFFE8 and cp <= 0xFFEE))
    {
        flags |= C3_HALFWIDTH;
    }

    // Fullwidth
    if (rec.east_asian_width == .F or
        cp == 0x3000 or
        (cp >= 0xFF01 and cp <= 0xFF60) or
        (cp >= 0xFFE0 and cp <= 0xFFE6))
    {
        flags |= C3_FULLWIDTH;
    }

    // CJK Ideographs
    if ((cp >= 0x3400 and cp <= 0x4DBF) or
        (cp >= 0x4E00 and cp <= 0x9FFF) or
        (cp >= 0xF900 and cp <= 0xFAFF) or
        (cp >= 0x20000 and cp <= 0x2FA1F))
    {
        flags |= C3_IDEOGRAPH;
    }

    // Arabic Kashida (Tatweel)
    if (cp == 0x0640) {
        flags |= C3_KASHIDA;
    }

    // Lexical punctuation (apostrophe, hyphen-minus, right single quotation mark)
    if (cp == 0x0027 or cp == 0x002D or cp == 0x2019) {
        flags |= C3_LEXICAL;
    }

    return flags;
}

// ============================================================================
// UCD Parsers
// ============================================================================

fn parseHexCodepoint(s: []const u8) !u21 {
    const trimmed = std.mem.trim(u8, s, " \t\r\n");
    if (trimmed.len == 0) return error.EmptyCodepoint;
    const val = try std.fmt.parseInt(u32, trimmed, 16);
    if (val > 0x10FFFF) return error.CodepointOutOfRange;
    return @intCast(val);
}

fn parseOptionalCodepoint(s: []const u8) !?u21 {
    const trimmed = std.mem.trim(u8, s, " \t\r\n");
    if (trimmed.len == 0) return null;
    return try parseHexCodepoint(trimmed);
}

fn stripComment(line: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, line, '#')) |idx| {
        return std.mem.trim(u8, line[0..idx], " \t\r\n");
    }
    return std.mem.trim(u8, line, " \t\r\n");
}

/// Parse a single semicolon-delimited line of UnicodeData.txt into a UcdRecord.
pub fn parseUnicodeDataLine(line: []const u8) !UcdRecord {
    const clean = std.mem.trim(u8, line, " \t\r\n");
    if (clean.len == 0) return error.EmptyLine;

    var fields: [15][]const u8 = undefined;
    var count: usize = 0;
    var it = std.mem.splitScalar(u8, clean, ';');
    while (it.next()) |field| {
        if (count < fields.len) {
            fields[count] = field;
        }
        count += 1;
    }
    if (count < 15) return error.MalformedUnicodeDataLine;

    const cp = try parseHexCodepoint(fields[0]);
    const name = fields[1];
    const cat = try GeneralCategory.fromString(std.mem.trim(u8, fields[2], " \t"));
    const ccc_str = std.mem.trim(u8, fields[3], " \t");
    const ccc = if (ccc_str.len == 0) 0 else try std.fmt.parseInt(u8, ccc_str, 10);
    const bidi = try BidiClass.fromString(std.mem.trim(u8, fields[4], " \t"));

    // Field 5: Decomposition_Type and Decomposition_Mapping
    var decomp_tag: DecompositionTag = .none;
    var decomp_seq: DecompSeq = .{};
    const decomp_field = std.mem.trim(u8, fields[5], " \t");
    if (decomp_field.len > 0) {
        var tok = std.mem.tokenizeScalar(u8, decomp_field, ' ');
        var first = true;
        while (tok.next()) |part| {
            if (first and part.len >= 2 and part[0] == '<' and part[part.len - 1] == '>') {
                decomp_tag = DecompositionTag.fromString(part);
                first = false;
                continue;
            }
            if (first) {
                decomp_tag = .canonical;
                first = false;
            }
            const dcp = try parseHexCodepoint(part);
            if (decomp_seq.len < MAX_DECOMP_LEN) {
                decomp_seq.items[decomp_seq.len] = dcp;
                decomp_seq.len += 1;
            }
        }
    }

    // Field 6: Decimal digit value
    const dec_str = std.mem.trim(u8, fields[6], " \t");
    const decimal_digit: ?u8 = if (dec_str.len == 0) null else try std.fmt.parseInt(u8, dec_str, 10);

    // Fields 12, 13, 14: Simple_Uppercase, Simple_Lowercase, Simple_Titlecase
    const simple_upper = try parseOptionalCodepoint(fields[12]);
    const simple_lower = try parseOptionalCodepoint(fields[13]);
    const simple_title = try parseOptionalCodepoint(fields[14]);

    return UcdRecord{
        .codepoint = cp,
        .name = name,
        .category = cat,
        .combining_class = ccc,
        .bidi_class = bidi,
        .decomposition_tag = decomp_tag,
        .decomposition_cps = decomp_seq,
        .decimal_digit = decimal_digit,
        .simple_upper = simple_upper,
        .simple_lower = simple_lower,
        .simple_title = simple_title,
    };
}

fn isRangeFirstName(name: []const u8) bool {
    return name.len > 9 and name[0] == '<' and std.mem.endsWith(u8, name, ", First>");
}

fn isRangeLastName(name: []const u8) bool {
    return name.len > 8 and name[0] == '<' and std.mem.endsWith(u8, name, ", Last>");
}

fn stripRangeSuffix(name: []const u8) []const u8 {
    if (isRangeFirstName(name)) {
        return name[1 .. name.len - 8];
    }
    return name;
}

/// Parse full UnicodeData.txt text, expanding `<..., First>` / `<..., Last>` range pairs.
/// Returned record `name` slices borrow from `text`.
pub fn parseUnicodeData(allocator: std.mem.Allocator, text: []const u8) ![]UcdRecord {
    var out: std.ArrayList(UcdRecord) = .empty;
    errdefer out.deinit(allocator);

    var pending_first: ?UcdRecord = null;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r\n");
        if (line.len == 0 or line[0] == '#') continue;

        const rec = try parseUnicodeDataLine(line);
        if (isRangeFirstName(rec.name)) {
            if (pending_first != null) return error.UnterminatedRange;
            pending_first = rec;
            continue;
        }
        if (isRangeLastName(rec.name)) {
            const first = pending_first orelse return error.UnexpectedRangeLast;
            pending_first = null;
            if (rec.codepoint < first.codepoint) return error.InvalidRangeOrder;
            const range_name = stripRangeSuffix(first.name);
            const total: usize = @as(usize, rec.codepoint - first.codepoint) + 1;
            try out.ensureUnusedCapacity(allocator, total);
            var cp: u32 = first.codepoint;
            while (cp <= rec.codepoint) : (cp += 1) {
                var expanded = first;
                expanded.codepoint = @intCast(cp);
                expanded.name = range_name;
                out.appendAssumeCapacity(expanded);
            }
            continue;
        }
        if (pending_first != null) return error.UnterminatedRange;
        try out.append(allocator, rec);
    }

    if (pending_first != null) return error.UnterminatedRange;
    return try out.toOwnedSlice(allocator);
}

/// Parse CaseFolding.txt entries (C/S/F/T status mappings).
pub fn parseCaseFolding(allocator: std.mem.Allocator, text: []const u8) ![]CaseFoldingEntry {
    var out: std.ArrayList(CaseFoldingEntry) = .empty;
    errdefer out.deinit(allocator);

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const clean = stripComment(raw_line);
        if (clean.len == 0) continue;

        var it = std.mem.splitScalar(u8, clean, ';');
        const cp_str = it.next() orelse return error.MalformedCaseFoldingLine;
        const status_str = it.next() orelse return error.MalformedCaseFoldingLine;
        const map_str = it.next() orelse return error.MalformedCaseFoldingLine;

        var entry = CaseFoldingEntry{
            .codepoint = try parseHexCodepoint(cp_str),
            .status = try CaseFoldingStatus.fromString(std.mem.trim(u8, status_str, " \t")),
        };

        var tok = std.mem.tokenizeScalar(u8, std.mem.trim(u8, map_str, " \t"), ' ');
        while (tok.next()) |hex| {
            const mapped = try parseHexCodepoint(hex);
            if (entry.mapping_len < MAX_CASEFOLD_LEN) {
                entry.mapping[entry.mapping_len] = mapped;
                entry.mapping_len += 1;
            }
        }
        if (entry.mapping_len == 0) return error.MalformedCaseFoldingLine;
        try out.append(allocator, entry);
    }

    return try out.toOwnedSlice(allocator);
}

/// Parse BidiMirroring.txt entries (`XXXX; YYYY`).
pub fn parseBidiMirroring(allocator: std.mem.Allocator, text: []const u8) ![]BidiMirrorEntry {
    var out: std.ArrayList(BidiMirrorEntry) = .empty;
    errdefer out.deinit(allocator);

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const clean = stripComment(raw_line);
        if (clean.len == 0) continue;

        var it = std.mem.splitScalar(u8, clean, ';');
        const cp_str = it.next() orelse return error.MalformedBidiMirroringLine;
        const mirror_str = it.next() orelse return error.MalformedBidiMirroringLine;

        try out.append(allocator, .{
            .codepoint = try parseHexCodepoint(cp_str),
            .mirror = try parseHexCodepoint(mirror_str),
        });
    }

    return try out.toOwnedSlice(allocator);
}

/// Parse EastAsianWidth.txt entries (`XXXX;W` or `XXXX..YYYY;F`).
pub fn parseEastAsianWidth(allocator: std.mem.Allocator, text: []const u8) ![]EastAsianWidthEntry {
    var out: std.ArrayList(EastAsianWidthEntry) = .empty;
    errdefer out.deinit(allocator);

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const clean = stripComment(raw_line);
        if (clean.len == 0) continue;

        var it = std.mem.splitScalar(u8, clean, ';');
        const range_str = std.mem.trim(u8, it.next() orelse return error.MalformedEastAsianWidthLine, " \t");
        const width_str = std.mem.trim(u8, it.next() orelse return error.MalformedEastAsianWidthLine, " \t");

        var start_cp: u21 = undefined;
        var end_cp: u21 = undefined;
        if (std.mem.indexOf(u8, range_str, "..")) |dots| {
            start_cp = try parseHexCodepoint(range_str[0..dots]);
            end_cp = try parseHexCodepoint(range_str[dots + 2 ..]);
            if (end_cp < start_cp) return error.InvalidRangeOrder;
        } else {
            start_cp = try parseHexCodepoint(range_str);
            end_cp = start_cp;
        }

        try out.append(allocator, .{
            .start = start_cp,
            .end = end_cp,
            .width = try EastAsianWidth.fromString(width_str),
        });
    }

    return try out.toOwnedSlice(allocator);
}

// ============================================================================
// Built-in Default Unicode BMP Baseline
// ============================================================================

const CanonicalDecompDef = struct {
    cp: u21,
    base: u21,
    mark: u21,
};

const latin1_canonical_decomps = [_]CanonicalDecompDef{
    // Uppercase A-Z with diacritics
    .{ .cp = 0x00C0, .base = 'A', .mark = 0x0300 }, // À
    .{ .cp = 0x00C1, .base = 'A', .mark = 0x0301 }, // Á
    .{ .cp = 0x00C2, .base = 'A', .mark = 0x0302 }, // Â
    .{ .cp = 0x00C3, .base = 'A', .mark = 0x0303 }, // Ã
    .{ .cp = 0x00C4, .base = 'A', .mark = 0x0308 }, // Ä
    .{ .cp = 0x00C5, .base = 'A', .mark = 0x030A }, // Å
    .{ .cp = 0x00C7, .base = 'C', .mark = 0x0327 }, // Ç
    .{ .cp = 0x00C8, .base = 'E', .mark = 0x0300 }, // È
    .{ .cp = 0x00C9, .base = 'E', .mark = 0x0301 }, // É
    .{ .cp = 0x00CA, .base = 'E', .mark = 0x0302 }, // Ê
    .{ .cp = 0x00CB, .base = 'E', .mark = 0x0308 }, // Ë
    .{ .cp = 0x00CC, .base = 'I', .mark = 0x0300 }, // Ì
    .{ .cp = 0x00CD, .base = 'I', .mark = 0x0301 }, // Í
    .{ .cp = 0x00CE, .base = 'I', .mark = 0x0302 }, // Î
    .{ .cp = 0x00CF, .base = 'I', .mark = 0x0308 }, // Ï
    .{ .cp = 0x00D1, .base = 'N', .mark = 0x0303 }, // Ñ
    .{ .cp = 0x00D2, .base = 'O', .mark = 0x0300 }, // Ò
    .{ .cp = 0x00D3, .base = 'O', .mark = 0x0301 }, // Ó
    .{ .cp = 0x00D4, .base = 'O', .mark = 0x0302 }, // Ô
    .{ .cp = 0x00D5, .base = 'O', .mark = 0x0303 }, // Õ
    .{ .cp = 0x00D6, .base = 'O', .mark = 0x0308 }, // Ö
    .{ .cp = 0x00D9, .base = 'U', .mark = 0x0300 }, // Ù
    .{ .cp = 0x00DA, .base = 'U', .mark = 0x0301 }, // Ú
    .{ .cp = 0x00DB, .base = 'U', .mark = 0x0302 }, // Û
    .{ .cp = 0x00DC, .base = 'U', .mark = 0x0308 }, // Ü
    .{ .cp = 0x00DD, .base = 'Y', .mark = 0x0301 }, // Ý
    // Lowercase a-z with diacritics
    .{ .cp = 0x00E0, .base = 'a', .mark = 0x0300 }, // à
    .{ .cp = 0x00E1, .base = 'a', .mark = 0x0301 }, // á
    .{ .cp = 0x00E2, .base = 'a', .mark = 0x0302 }, // â
    .{ .cp = 0x00E3, .base = 'a', .mark = 0x0303 }, // ã
    .{ .cp = 0x00E4, .base = 'a', .mark = 0x0308 }, // ä
    .{ .cp = 0x00E5, .base = 'a', .mark = 0x030A }, // å
    .{ .cp = 0x00E7, .base = 'c', .mark = 0x0327 }, // ç
    .{ .cp = 0x00E8, .base = 'e', .mark = 0x0300 }, // è
    .{ .cp = 0x00E9, .base = 'e', .mark = 0x0301 }, // é
    .{ .cp = 0x00EA, .base = 'e', .mark = 0x0302 }, // ê
    .{ .cp = 0x00EB, .base = 'e', .mark = 0x0308 }, // ë
    .{ .cp = 0x00EC, .base = 'i', .mark = 0x0300 }, // ì
    .{ .cp = 0x00ED, .base = 'i', .mark = 0x0301 }, // í
    .{ .cp = 0x00EE, .base = 'i', .mark = 0x0302 }, // î
    .{ .cp = 0x00EF, .base = 'i', .mark = 0x0308 }, // ï
    .{ .cp = 0x00F1, .base = 'n', .mark = 0x0303 }, // ñ
    .{ .cp = 0x00F2, .base = 'o', .mark = 0x0300 }, // ò
    .{ .cp = 0x00F3, .base = 'o', .mark = 0x0301 }, // ó
    .{ .cp = 0x00F4, .base = 'o', .mark = 0x0302 }, // ô
    .{ .cp = 0x00F5, .base = 'o', .mark = 0x0303 }, // õ
    .{ .cp = 0x00F6, .base = 'o', .mark = 0x0308 }, // ö
    .{ .cp = 0x00F9, .base = 'u', .mark = 0x0300 }, // ù
    .{ .cp = 0x00FA, .base = 'u', .mark = 0x0301 }, // ú
    .{ .cp = 0x00FB, .base = 'u', .mark = 0x0302 }, // û
    .{ .cp = 0x00FC, .base = 'u', .mark = 0x0308 }, // ü
    .{ .cp = 0x00FD, .base = 'y', .mark = 0x0301 }, // ý
    .{ .cp = 0x00FF, .base = 'y', .mark = 0x0308 }, // ÿ
    // Key Latin Extended-A decompositions
    .{ .cp = 0x0100, .base = 'A', .mark = 0x0304 }, // Ā
    .{ .cp = 0x0101, .base = 'a', .mark = 0x0304 }, // ā
    .{ .cp = 0x0106, .base = 'C', .mark = 0x0301 }, // Ć
    .{ .cp = 0x0107, .base = 'c', .mark = 0x0301 }, // ć
    .{ .cp = 0x010C, .base = 'C', .mark = 0x030C }, // Č
    .{ .cp = 0x010D, .base = 'c', .mark = 0x030C }, // č
    .{ .cp = 0x0130, .base = 'I', .mark = 0x0307 }, // İ
    .{ .cp = 0x015A, .base = 'S', .mark = 0x0301 }, // Ś
    .{ .cp = 0x015B, .base = 's', .mark = 0x0301 }, // ś
    .{ .cp = 0x0160, .base = 'S', .mark = 0x030C }, // Š
    .{ .cp = 0x0161, .base = 's', .mark = 0x030C }, // š
    .{ .cp = 0x0178, .base = 'Y', .mark = 0x0308 }, // Ÿ
    .{ .cp = 0x017D, .base = 'Z', .mark = 0x030C }, // Ž
    .{ .cp = 0x017E, .base = 'z', .mark = 0x030C }, // ž
};

fn findLatinDecomp(cp: u21) ?CanonicalDecompDef {
    for (latin1_canonical_decomps) |d| {
        if (d.cp == cp) return d;
    }
    return null;
}

fn asciiRecord(cp: u21) UcdRecord {
    const ch: u8 = @intCast(cp);
    if (ch <= 0x1F or ch == 0x7F) {
        const bidi: BidiClass = switch (ch) {
            0x09, 0x0B, 0x1F => .S,
            0x0A, 0x0D, 0x1C, 0x1D, 0x1E => .B,
            else => .BN,
        };
        return .{ .codepoint = cp, .name = "ASCII CONTROL", .category = .Cc, .bidi_class = bidi, .east_asian_width = .N };
    }
    if (ch == ' ') {
        return .{ .codepoint = cp, .name = "SPACE", .category = .Zs, .bidi_class = .WS, .east_asian_width = .Na };
    }
    if (ch >= '0' and ch <= '9') {
        return .{
            .codepoint = cp,
            .name = "ASCII DIGIT",
            .category = .Nd,
            .bidi_class = .EN,
            .decimal_digit = ch - '0',
            .east_asian_width = .Na,
        };
    }
    if (ch >= 'A' and ch <= 'Z') {
        return .{
            .codepoint = cp,
            .name = "LATIN CAPITAL LETTER",
            .category = .Lu,
            .bidi_class = .L,
            .simple_lower = cp + 32,
            .east_asian_width = .Na,
        };
    }
    if (ch >= 'a' and ch <= 'z') {
        return .{
            .codepoint = cp,
            .name = "LATIN SMALL LETTER",
            .category = .Ll,
            .bidi_class = .L,
            .simple_upper = cp - 32,
            .simple_title = cp - 32,
            .east_asian_width = .Na,
        };
    }

    const cat: GeneralCategory = switch (ch) {
        '$' => .Sc,
        '+', '<', '=', '>', '|', '~' => .Sm,
        '^', '`' => .Sk,
        '(' , '[', '{' => .Ps,
        ')', ']', '}' => .Pe,
        '-' => .Pd,
        '_' => .Pc,
        else => .Po,
    };
    const bidi: BidiClass = switch (ch) {
        '+', '-' => .ES,
        '#', '$', '%' => .ET,
        ',', '.', '/', ':' => .CS,
        else => .ON,
    };
    const mirror: ?u21 = switch (ch) {
        '(' => ')',
        ')' => '(',
        '<' => '>',
        '>' => '<',
        '[' => ']',
        ']' => '[',
        '{' => '}',
        '}' => '{',
        else => null,
    };
    return .{
        .codepoint = cp,
        .name = "ASCII SYMBOL",
        .category = cat,
        .bidi_class = bidi,
        .east_asian_width = .Na,
        .bidi_mirror = mirror,
    };
}

fn latin1Record(cp: u21) UcdRecord {
    var rec = UcdRecord{
        .codepoint = cp,
        .name = "LATIN-1",
        .category = .Po,
        .bidi_class = .ON,
    };

    if (cp >= 0x80 and cp <= 0x9F) {
        rec.category = .Cc;
        rec.bidi_class = if (cp == 0x85) .B else .BN;
        return rec;
    }

    switch (cp) {
        0xA0 => {
            rec.category = .Zs;
            rec.bidi_class = .CS;
        },
        0xA1, 0xA7, 0xB6, 0xB7, 0xBF => {
            rec.category = .Po;
            rec.bidi_class = .ON;
        },
        0xA2, 0xA3, 0xA4, 0xA5 => {
            rec.category = .Sc;
            rec.bidi_class = .ET;
        },
        0xA6, 0xA9, 0xAE, 0xB0 => {
            rec.category = .So;
            rec.bidi_class = .ON;
        },
        0xA8, 0xAF, 0xB4, 0xB8 => {
            rec.category = .Sk;
            rec.bidi_class = .ON;
        },
        0xAA, 0xBA => {
            rec.category = .Lo;
            rec.bidi_class = .L;
        },
        0xAB => {
            rec.category = .Pi;
            rec.bidi_class = .ON;
            rec.bidi_mirror = 0xBB;
        },
        0xBB => {
            rec.category = .Pf;
            rec.bidi_class = .ON;
            rec.bidi_mirror = 0xAB;
        },
        0xAC, 0xD7, 0xF7 => {
            rec.category = .Sm;
            rec.bidi_class = .ON;
        },
        0xAD => {
            rec.category = .Cf;
            rec.bidi_class = .BN;
        },
        0xB1 => {
            rec.category = .Sm;
            rec.bidi_class = .ET;
        },
        0xB2, 0xB3, 0xB9 => {
            rec.category = .No;
            rec.bidi_class = .EN;
        },
        0xB5 => {
            rec.category = .Ll;
            rec.bidi_class = .L;
            rec.simple_upper = 0x039C;
            rec.simple_title = 0x039C;
        },
        0xBC, 0xBD, 0xBE => {
            rec.category = .No;
            rec.bidi_class = .ON;
        },
        0xC0...0xD6, 0xD8...0xDE => {
            rec.category = .Lu;
            rec.bidi_class = .L;
            rec.simple_lower = cp + 0x20;
        },
        0xDF => {
            rec.category = .Ll;
            rec.bidi_class = .L;
        },
        0xE0...0xF6, 0xF8...0xFE => {
            rec.category = .Ll;
            rec.bidi_class = .L;
            rec.simple_upper = cp - 0x20;
            rec.simple_title = cp - 0x20;
        },
        0xFF => {
            rec.category = .Ll;
            rec.bidi_class = .L;
            rec.simple_upper = 0x0178;
            rec.simple_title = 0x0178;
        },
        else => {},
    }

    if (findLatinDecomp(cp)) |d| {
        rec.decomposition_tag = .canonical;
        rec.decomposition_cps = DecompSeq.fromSlice(&.{ d.base, d.mark });
    }
    return rec;
}

fn latinExtARecord(cp: u21) UcdRecord {
    var rec = UcdRecord{
        .codepoint = cp,
        .name = "LATIN EXTENDED-A",
        .category = .Lu,
        .bidi_class = .L,
    };

    switch (cp) {
        0x0100...0x012F, 0x0132...0x0137, 0x014A...0x0177 => {
            if ((cp & 1) == 0) {
                rec.category = .Lu;
                rec.simple_lower = cp + 1;
            } else {
                rec.category = .Ll;
                rec.simple_upper = cp - 1;
                rec.simple_title = cp - 1;
            }
        },
        0x0130 => {
            rec.category = .Lu;
            rec.simple_lower = 'i';
        },
        0x0131 => {
            rec.category = .Ll;
            rec.simple_upper = 'I';
            rec.simple_title = 'I';
        },
        0x0138, 0x0149 => {
            rec.category = .Ll;
        },
        0x0139...0x0148, 0x0179...0x017E => {
            if ((cp & 1) == 1) {
                rec.category = .Lu;
                rec.simple_lower = cp + 1;
            } else {
                rec.category = .Ll;
                rec.simple_upper = cp - 1;
                rec.simple_title = cp - 1;
            }
        },
        0x0178 => {
            rec.category = .Lu;
            rec.simple_lower = 0x00FF;
        },
        0x017F => {
            rec.category = .Ll;
            rec.simple_upper = 'S';
            rec.simple_title = 'S';
        },
        else => {},
    }

    if (findLatinDecomp(cp)) |d| {
        rec.decomposition_tag = .canonical;
        rec.decomposition_cps = DecompSeq.fromSlice(&.{ d.base, d.mark });
    }
    return rec;
}

fn combiningDiacriticClass(cp: u21) u8 {
    return switch (cp) {
        0x0300...0x0314, 0x033D...0x0344, 0x0346, 0x034A...0x034C, 0x0350...0x0352, 0x0357, 0x035B, 0x0363...0x036F => 230, // Above
        0x0315, 0x0358 => 232, // Above right
        0x0316...0x0319, 0x031C...0x0320, 0x0323...0x0326, 0x0329...0x0333, 0x0339...0x033C, 0x0347...0x0349, 0x034D, 0x034E, 0x0353...0x0356, 0x0359, 0x035A => 220, // Below
        0x031A => 232,
        0x031B => 216, // Attached above right
        0x0321, 0x0322 => 202, // Attached below
        0x0327, 0x0328 => 202, // Cedilla / Ogonek
        0x0334...0x0338 => 1, // Overlay
        0x0345 => 240, // Iota subscript
        0x035C, 0x0362 => 233, // Double below
        0x035D...0x0361 => 234, // Double above
        else => 230,
    };
}

/// Build the built-in default Unicode BMP baseline database so `vodka-unicode`
/// operates out of the box without external UCD text files.
/// Covers ASCII, Latin-1 Supplement, Latin Extended-A, Combining Diacritical Marks,
/// Greek, Cyrillic, Arabic/Hebrew samples, Hiragana, Katakana, CJK Ideographs, and
/// Halfwidth/Fullwidth Forms.
pub fn buildDefaultBmpDatabase(allocator: std.mem.Allocator) ![]UcdRecord {
    var out: std.ArrayList(UcdRecord) = .empty;
    errdefer out.deinit(allocator);

    // 1. ASCII (0x0000..0x007F)
    for (0x0000..0x0080) |cp| {
        try out.append(allocator, asciiRecord(@intCast(cp)));
    }

    // 2. Latin-1 Supplement (0x0080..0x00FF)
    for (0x0080..0x0100) |cp| {
        try out.append(allocator, latin1Record(@intCast(cp)));
    }

    // 3. Latin Extended-A (0x0100..0x017F)
    for (0x0100..0x0180) |cp| {
        try out.append(allocator, latinExtARecord(@intCast(cp)));
    }

    // 4. Combining Diacritical Marks (0x0300..0x036F)
    for (0x0300..0x0370) |cp| {
        try out.append(allocator, .{
            .codepoint = @intCast(cp),
            .name = "COMBINING DIACRITICAL MARK",
            .category = .Mn,
            .combining_class = combiningDiacriticClass(@intCast(cp)),
            .bidi_class = .NSM,
        });
    }

    // 5. Greek and Coptic (0x0386..0x03CE)
    for (0x0391..0x03AC) |cp_usize| {
        const cp: u21 = @intCast(cp_usize);
        if (cp == 0x03A2) continue;
        try out.append(allocator, .{
            .codepoint = cp,
            .name = "GREEK CAPITAL LETTER",
            .category = .Lu,
            .bidi_class = .L,
            .simple_lower = cp + 0x20,
        });
    }
    for (0x03B1..0x03CC) |cp_usize| {
        const cp: u21 = @intCast(cp_usize);
        if (cp == 0x03C2) {
            try out.append(allocator, .{
                .codepoint = cp,
                .name = "GREEK SMALL LETTER FINAL SIGMA",
                .category = .Ll,
                .bidi_class = .L,
                .simple_upper = 0x03A3,
                .simple_title = 0x03A3,
            });
        } else {
            try out.append(allocator, .{
                .codepoint = cp,
                .name = "GREEK SMALL LETTER",
                .category = .Ll,
                .bidi_class = .L,
                .simple_upper = cp - 0x20,
                .simple_title = cp - 0x20,
            });
        }
    }

    // 6. Cyrillic (0x0400..0x045F)
    for (0x0400..0x0410) |cp_usize| {
        const cp: u21 = @intCast(cp_usize);
        try out.append(allocator, .{
            .codepoint = cp,
            .name = "CYRILLIC CAPITAL LETTER",
            .category = .Lu,
            .bidi_class = .L,
            .simple_lower = cp + 0x50,
        });
    }
    for (0x0410..0x0430) |cp_usize| {
        const cp: u21 = @intCast(cp_usize);
        try out.append(allocator, .{
            .codepoint = cp,
            .name = "CYRILLIC CAPITAL LETTER",
            .category = .Lu,
            .bidi_class = .L,
            .simple_lower = cp + 0x20,
        });
    }
    for (0x0430..0x0450) |cp_usize| {
        const cp: u21 = @intCast(cp_usize);
        try out.append(allocator, .{
            .codepoint = cp,
            .name = "CYRILLIC SMALL LETTER",
            .category = .Ll,
            .bidi_class = .L,
            .simple_upper = cp - 0x20,
            .simple_title = cp - 0x20,
        });
    }
    for (0x0450..0x0460) |cp_usize| {
        const cp: u21 = @intCast(cp_usize);
        try out.append(allocator, .{
            .codepoint = cp,
            .name = "CYRILLIC SMALL LETTER",
            .category = .Ll,
            .bidi_class = .L,
            .simple_upper = cp - 0x50,
            .simple_title = cp - 0x50,
        });
    }

    // 7. Hebrew letters (0x05D0..0x05EA) & Arabic letters/digits (0x0621..0x064A, 0x0660..0x0669)
    for (0x05D0..0x05EB) |cp_usize| {
        try out.append(allocator, .{
            .codepoint = @intCast(cp_usize),
            .name = "HEBREW LETTER",
            .category = .Lo,
            .bidi_class = .R,
        });
    }
    for (0x0621..0x064B) |cp_usize| {
        const cp: u21 = @intCast(cp_usize);
        try out.append(allocator, .{
            .codepoint = cp,
            .name = if (cp == 0x0640) "ARABIC TATWEEL" else "ARABIC LETTER",
            .category = if (cp == 0x0640) .Lm else .Lo,
            .bidi_class = .AL,
        });
    }
    for (0x0660..0x066A) |cp_usize| {
        const cp: u21 = @intCast(cp_usize);
        try out.append(allocator, .{
            .codepoint = cp,
            .name = "ARABIC-INDIC DIGIT",
            .category = .Nd,
            .bidi_class = .AN,
            .decimal_digit = @intCast(cp - 0x0660),
        });
    }

    // 8. Ideographic space + Hiragana + Katakana
    try out.append(allocator, .{
        .codepoint = 0x3000,
        .name = "IDEOGRAPHIC SPACE",
        .category = .Zs,
        .bidi_class = .WS,
        .east_asian_width = .F,
    });
    for (0x3041..0x3097) |cp_usize| {
        try out.append(allocator, .{
            .codepoint = @intCast(cp_usize),
            .name = "HIRAGANA LETTER",
            .category = .Lo,
            .bidi_class = .L,
            .east_asian_width = .W,
        });
    }
    for (0x30A1..0x30FB) |cp_usize| {
        try out.append(allocator, .{
            .codepoint = @intCast(cp_usize),
            .name = "KATAKANA LETTER",
            .category = .Lo,
            .bidi_class = .L,
            .east_asian_width = .W,
        });
    }

    // 9. CJK Unified Ideographs (0x4E00..0x9FFF)
    try out.ensureUnusedCapacity(allocator, 0xA000 - 0x4E00);
    for (0x4E00..0xA000) |cp_usize| {
        out.appendAssumeCapacity(.{
            .codepoint = @intCast(cp_usize),
            .name = "CJK UNIFIED IDEOGRAPH",
            .category = .Lo,
            .bidi_class = .L,
            .east_asian_width = .W,
        });
    }

    // 10. Fullwidth ASCII & Halfwidth Katakana (0xFF01..0xFF9F)
    for (0xFF01..0xFF5F) |cp_usize| {
        const cp: u21 = @intCast(cp_usize);
        const mapped_ascii: u21 = cp - 0xFEE0;
        var base = asciiRecord(mapped_ascii);
        base.codepoint = cp;
        base.name = "FULLWIDTH FORM";
        base.east_asian_width = .F;
        if (cp >= 0xFF21 and cp <= 0xFF3A) {
            base.simple_lower = cp + 32;
            base.simple_upper = null;
            base.simple_title = null;
        } else if (cp >= 0xFF41 and cp <= 0xFF5A) {
            base.simple_upper = cp - 32;
            base.simple_title = cp - 32;
            base.simple_lower = null;
        }
        try out.append(allocator, base);
    }
    for (0xFF66..0xFFA0) |cp_usize| {
        try out.append(allocator, .{
            .codepoint = @intCast(cp_usize),
            .name = "HALFWIDTH KATAKANA LETTER",
            .category = .Lo,
            .bidi_class = .L,
            .east_asian_width = .H,
        });
    }

    return try out.toOwnedSlice(allocator);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "parseUnicodeDataLine parses standard UCD lines and decompositions" {
    const line_a = "0041;LATIN CAPITAL LETTER A;Lu;0;L;;;;;N;;;;0061;";
    const rec_a = try parseUnicodeDataLine(line_a);
    try std.testing.expectEqual(@as(u21, 0x0041), rec_a.codepoint);
    try std.testing.expectEqualStrings("LATIN CAPITAL LETTER A", rec_a.name);
    try std.testing.expectEqual(GeneralCategory.Lu, rec_a.category);
    try std.testing.expectEqual(@as(u8, 0), rec_a.combining_class);
    try std.testing.expectEqual(BidiClass.L, rec_a.bidi_class);
    try std.testing.expectEqual(@as(?u21, 0x0061), rec_a.simple_lower);
    try std.testing.expectEqual(@as(?u21, null), rec_a.simple_upper);

    const line_eacute = "00E9;LATIN SMALL LETTER E WITH ACUTE;Ll;0;L;0065 0301;;;;N;LATIN SMALL LETTER E ACUTE;;00C9;;00C9";
    const rec_e = try parseUnicodeDataLine(line_eacute);
    try std.testing.expectEqual(@as(u21, 0x00E9), rec_e.codepoint);
    try std.testing.expectEqual(DecompositionTag.canonical, rec_e.decomposition_tag);
    try std.testing.expectEqualSlices(u21, &.{ 0x0065, 0x0301 }, rec_e.decomposition_cps.slice());
    try std.testing.expectEqual(@as(?u21, 0x00C9), rec_e.simple_upper);
    try std.testing.expectEqual(@as(?u21, 0x00C9), rec_e.simple_title);

    const line_compat = "00B2;SUPERSCRIPT TWO;No;0;EN;<super> 0032;;2;2;N;SUPERSCRIPT DIGIT TWO;;;;";
    const rec_sup2 = try parseUnicodeDataLine(line_compat);
    try std.testing.expectEqual(DecompositionTag.super, rec_sup2.decomposition_tag);
    try std.testing.expectEqualSlices(u21, &.{0x0032}, rec_sup2.decomposition_cps.slice());
}

test "parseUnicodeData expands First/Last range entries" {
    const sample =
        \\0030;DIGIT ZERO;Nd;0;EN;;0;0;0;N;;;;;
        \\3400;<CJK Ideograph Extension A, First>;Lo;0;L;;;;;N;;;;;
        \\3403;<CJK Ideograph Extension A, Last>;Lo;0;L;;;;;N;;;;;
        \\0041;LATIN CAPITAL LETTER A;Lu;0;L;;;;;N;;;;0061;
    ;
    const records = try parseUnicodeData(std.testing.allocator, sample);
    defer std.testing.allocator.free(records);

    try std.testing.expectEqual(@as(usize, 6), records.len);
    try std.testing.expectEqual(@as(u21, 0x0030), records[0].codepoint);
    try std.testing.expectEqual(@as(?u8, 0), records[0].decimal_digit);
    try std.testing.expectEqual(@as(u21, 0x3400), records[1].codepoint);
    try std.testing.expectEqual(@as(u21, 0x3403), records[4].codepoint);
    try std.testing.expectEqualStrings("CJK Ideograph Extension A", records[2].name);
    try std.testing.expectEqual(@as(u21, 0x0041), records[5].codepoint);
}

test "parseCaseFolding, parseBidiMirroring, and parseEastAsianWidth" {
    const cf_text =
        \\# CaseFolding sample
        \\0041; C; 0061; # LATIN CAPITAL LETTER A
        \\00DF; F; 0073 0073; # LATIN SMALL LETTER SHARP S
        \\0130; T; 0069; # LATIN CAPITAL LETTER I WITH DOT ABOVE
        \\1E9E; S; 00DF; # LATIN CAPITAL LETTER SHARP S
    ;
    const cf = try parseCaseFolding(std.testing.allocator, cf_text);
    defer std.testing.allocator.free(cf);
    try std.testing.expectEqual(@as(usize, 4), cf.len);
    try std.testing.expectEqual(CaseFoldingStatus.C, cf[0].status);
    try std.testing.expectEqualSlices(u21, &.{0x0061}, cf[0].mappingSlice());
    try std.testing.expectEqual(CaseFoldingStatus.F, cf[1].status);
    try std.testing.expectEqualSlices(u21, &.{ 0x0073, 0x0073 }, cf[1].mappingSlice());
    try std.testing.expectEqual(CaseFoldingStatus.T, cf[2].status);
    try std.testing.expectEqual(CaseFoldingStatus.S, cf[3].status);

    const bm_text =
        \\# BidiMirroring sample
        \\0028; 0029 # LEFT PARENTHESIS
        \\003C; 003E # LESS-THAN SIGN
    ;
    const bm = try parseBidiMirroring(std.testing.allocator, bm_text);
    defer std.testing.allocator.free(bm);
    try std.testing.expectEqual(@as(usize, 2), bm.len);
    try std.testing.expectEqual(@as(u21, 0x0029), bm[0].mirror);
    try std.testing.expectEqual(@as(u21, 0x003E), bm[1].mirror);

    const eaw_text =
        \\# EastAsianWidth sample
        \\0020;Na # SPACE
        \\3000;F # IDEOGRAPHIC SPACE
        \\4E00..9FFF;W # CJK Unified Ideographs
        \\FF66..FF9D;H # Halfwidth Katakana
    ;
    const eaw = try parseEastAsianWidth(std.testing.allocator, eaw_text);
    defer std.testing.allocator.free(eaw);
    try std.testing.expectEqual(@as(usize, 4), eaw.len);
    try std.testing.expectEqual(EastAsianWidth.Na, eaw[0].width);
    try std.testing.expectEqual(EastAsianWidth.F, eaw[1].width);
    try std.testing.expectEqual(@as(u21, 0x4E00), eaw[2].start);
    try std.testing.expectEqual(@as(u21, 0x9FFF), eaw[2].end);
    try std.testing.expectEqual(EastAsianWidth.W, eaw[2].width);
    try std.testing.expectEqual(EastAsianWidth.H, eaw[3].width);
}

test "Win32 CTYPE1/CTYPE2/CTYPE3 classifiers and default BMP baseline" {
    const db = try buildDefaultBmpDatabase(std.testing.allocator);
    defer std.testing.allocator.free(db);
    try std.testing.expect(db.len > 21000);

    // 'A' (0x41)
    const rec_A = db[0x41];
    try std.testing.expectEqual(C1_UPPER | C1_ALPHA | C1_XDIGIT | C1_DEFINED, computeCType1(rec_A));
    try std.testing.expectEqual(C2_LEFTTORIGHT, computeCType2(rec_A.bidi_class));
    try std.testing.expectEqual(C3_ALPHA, computeCType3(rec_A));

    // '0' (0x30)
    const rec_0 = db[0x30];
    try std.testing.expectEqual(C1_DIGIT | C1_XDIGIT | C1_DEFINED, computeCType1(rec_0));
    try std.testing.expectEqual(C2_EUROPENUMBER, computeCType2(rec_0.bidi_class));

    // Tab (0x09)
    const rec_tab = db[0x09];
    try std.testing.expectEqual(C1_CNTRL | C1_SPACE | C1_BLANK | C1_DEFINED, computeCType1(rec_tab));
    try std.testing.expectEqual(C2_SEGMENTSEPARATOR, computeCType2(rec_tab.bidi_class));

    // Verify combining mark, Hiragana, Katakana, CJK Ideograph, Kashida
    const rec_acute = UcdRecord{
        .codepoint = 0x0301,
        .name = "COMBINING ACUTE ACCENT",
        .category = .Mn,
        .combining_class = 230,
        .bidi_class = .NSM,
    };
    try std.testing.expectEqual(C3_NONSPACING | C3_DIACRITIC, computeCType3(rec_acute));

    const rec_kanji = UcdRecord{
        .codepoint = 0x4E2D,
        .name = "CJK UNIFIED IDEOGRAPH",
        .category = .Lo,
        .bidi_class = .L,
        .east_asian_width = .W,
    };
    try std.testing.expectEqual(C3_IDEOGRAPH | C3_ALPHA, computeCType3(rec_kanji));

    const rec_kashida = UcdRecord{
        .codepoint = 0x0640,
        .name = "ARABIC TATWEEL",
        .category = .Lm,
        .bidi_class = .AL,
    };
    try std.testing.expectEqual(C2_RIGHTTOLEFT, computeCType2(rec_kashida.bidi_class));
    try std.testing.expect((computeCType3(rec_kashida) & C3_KASHIDA) != 0);
}
