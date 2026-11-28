// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Windows Binary NLS Table Compiler & Inspector:
// - Case Map (`l_intl.nls`) 2-level UTF-16 uppercase/lowercase delta tables
// - Codepage NLS (`c_1252.nls`, `c_437.nls`, `c_28591.nls`, `c_65001.nls`) CPTABLEINFO binary files
// - Normalization (`normnfd.nls` / `normnfc.nls`) canonical combining class & decomposition tables
// - Collation (`sortdefault.nls`) primary/diacritic/case weight & sort-key compiler
// - Embeddable Zig source table generator (`emitZigUnicodeTables`)

const std = @import("std");
const ucd = @import("ucd.zig");

// ============================================================================
// 1. Case Map (`l_intl.nls`) — 2-level UTF-16 Delta Tables
// ============================================================================

pub const LINTL_VERSION: u16 = 0x0001;
pub const LINTL_HEADER_SIZE: usize = 20;

pub const LIntlHeader = struct {
    version: u16,
    flags: u16,
    upper_table_offset: u32,
    upper_table_words: u32,
    lower_table_offset: u32,
    lower_table_words: u32,
};

pub const CaseMapSummary = struct {
    header: LIntlHeader,
    upper_mapped_count: usize,
    lower_mapped_count: usize,
    upper_unique_pages: usize,
    lower_unique_pages: usize,
};

fn buildTwoLevelDeltaTable(allocator: std.mem.Allocator, deltas: *const [65536]i16) ![]u16 {
    var words: std.ArrayList(u16) = .empty;
    errdefer words.deinit(allocator);

    // Reserve 256-word page directory at word offset 0..255
    try words.appendNTimes(allocator, 0, 256);

    var page_offsets: std.ArrayList(u16) = .empty;
    defer page_offsets.deinit(allocator);

    for (0..256) |page_idx| {
        const base = page_idx * 256;
        var all_zero = true;
        for (0..256) |off| {
            if (deltas[base + off] != 0) {
                all_zero = false;
                break;
            }
        }
        if (all_zero) {
            words.items[page_idx] = 0;
            continue;
        }

        // Check if an identical page already exists (deduplication)
        var existing_off: ?u16 = null;
        for (page_offsets.items) |cand_off| {
            var same = true;
            for (0..256) |off| {
                const stored: i16 = @bitCast(words.items[@as(usize, cand_off) + off]);
                if (stored != deltas[base + off]) {
                    same = false;
                    break;
                }
            }
            if (same) {
                existing_off = cand_off;
                break;
            }
        }

        if (existing_off) |off| {
            words.items[page_idx] = off;
        } else {
            if (words.items.len > std.math.maxInt(u16) - 256) return error.TableTooLarge;
            const new_off: u16 = @intCast(words.items.len);
            words.items[page_idx] = new_off;
            try page_offsets.append(allocator, new_off);
            try words.ensureUnusedCapacity(allocator, 256);
            for (0..256) |off| {
                words.appendAssumeCapacity(@bitCast(deltas[base + off]));
            }
        }
    }

    return try words.toOwnedSlice(allocator);
}

/// Compile a Windows `l_intl.nls` binary case-mapping table from UCD records.
pub fn compileCaseMapNls(allocator: std.mem.Allocator, records: []const ucd.UcdRecord) ![]u8 {
    var upper_deltas = try allocator.alloc(i16, 65536);
    defer allocator.free(upper_deltas);
    @memset(upper_deltas, 0);

    var lower_deltas = try allocator.alloc(i16, 65536);
    defer allocator.free(lower_deltas);
    @memset(lower_deltas, 0);

    for (records) |rec| {
        if (rec.codepoint > 0xFFFF) continue;
        const cp16: u16 = @intCast(rec.codepoint);
        if (rec.simple_upper) |up| {
            if (up <= 0xFFFF) {
                const target: u16 = @intCast(up);
                const diff: i16 = @bitCast(target -% cp16);
                upper_deltas[cp16] = diff;
            }
        }
        if (rec.simple_lower) |lo| {
            if (lo <= 0xFFFF) {
                const target: u16 = @intCast(lo);
                const diff: i16 = @bitCast(target -% cp16);
                lower_deltas[cp16] = diff;
            }
        }
    }

    const upper_words = try buildTwoLevelDeltaTable(allocator, upper_deltas[0..65536]);
    defer allocator.free(upper_words);
    const lower_words = try buildTwoLevelDeltaTable(allocator, lower_deltas[0..65536]);
    defer allocator.free(lower_words);

    const upper_offset: u32 = LINTL_HEADER_SIZE;
    const lower_offset: u32 = upper_offset + @as(u32, @intCast(upper_words.len * 2));
    const total_size: usize = @as(usize, lower_offset) + lower_words.len * 2;

    const out = try allocator.alloc(u8, total_size);
    std.mem.writeInt(u16, out[0..2], LINTL_VERSION, .little);
    std.mem.writeInt(u16, out[2..4], 0, .little);
    std.mem.writeInt(u32, out[4..8], upper_offset, .little);
    std.mem.writeInt(u32, out[8..12], @intCast(upper_words.len), .little);
    std.mem.writeInt(u32, out[12..16], lower_offset, .little);
    std.mem.writeInt(u32, out[16..20], @intCast(lower_words.len), .little);

    for (upper_words, 0..) |w, idx| {
        const pos = @as(usize, upper_offset) + idx * 2;
        std.mem.writeInt(u16, out[pos..][0..2], w, .little);
    }
    for (lower_words, 0..) |w, idx| {
        const pos = @as(usize, lower_offset) + idx * 2;
        std.mem.writeInt(u16, out[pos..][0..2], w, .little);
    }

    return out;
}

fn parseLIntlHeader(data: []const u8) !LIntlHeader {
    if (data.len < LINTL_HEADER_SIZE) return error.TruncatedNlsFile;
    const hdr = LIntlHeader{
        .version = std.mem.readInt(u16, data[0..2], .little),
        .flags = std.mem.readInt(u16, data[2..4], .little),
        .upper_table_offset = std.mem.readInt(u32, data[4..8], .little),
        .upper_table_words = std.mem.readInt(u32, data[8..12], .little),
        .lower_table_offset = std.mem.readInt(u32, data[12..16], .little),
        .lower_table_words = std.mem.readInt(u32, data[16..20], .little),
    };
    if (hdr.version != LINTL_VERSION) return error.InvalidCaseMapMagic;
    if (hdr.upper_table_words < 256 or hdr.lower_table_words < 256) return error.TruncatedNlsFile;
    const upper_end = @as(usize, hdr.upper_table_offset) + @as(usize, hdr.upper_table_words) * 2;
    const lower_end = @as(usize, hdr.lower_table_offset) + @as(usize, hdr.lower_table_words) * 2;
    if (upper_end > data.len or lower_end > data.len) return error.TruncatedNlsFile;
    return hdr;
}

fn lookupDeltaTable(data: []const u8, table_offset: u32, table_words: u32, ch: u16) u16 {
    const base: usize = table_offset;
    const page: usize = ch >> 8;
    const page_word_off = std.mem.readInt(u16, data[base + page * 2 ..][0..2], .little);
    if (page_word_off == 0) return ch;
    const entry_word: usize = @as(usize, page_word_off) + @as(usize, ch & 0xFF);
    if (entry_word >= table_words) return ch;
    const delta_bits = std.mem.readInt(u16, data[base + entry_word * 2 ..][0..2], .little);
    return ch +% delta_bits;
}

/// Look up the uppercase UTF-16 mapping for `ch` inside a compiled `l_intl.nls` image.
pub fn lookupCaseMapUpper(nls_data: []const u8, ch: u16) !u16 {
    const hdr = try parseLIntlHeader(nls_data);
    return lookupDeltaTable(nls_data, hdr.upper_table_offset, hdr.upper_table_words, ch);
}

/// Look up the lowercase UTF-16 mapping for `ch` inside a compiled `l_intl.nls` image.
pub fn lookupCaseMapLower(nls_data: []const u8, ch: u16) !u16 {
    const hdr = try parseLIntlHeader(nls_data);
    return lookupDeltaTable(nls_data, hdr.lower_table_offset, hdr.lower_table_words, ch);
}

/// Inspect a compiled `l_intl.nls` image and return mapping statistics.
pub fn inspectCaseMapNls(nls_data: []const u8) !CaseMapSummary {
    const hdr = try parseLIntlHeader(nls_data);
    var upper_mapped: usize = 0;
    var lower_mapped: usize = 0;
    for (0..65536) |ch_usize| {
        const ch: u16 = @intCast(ch_usize);
        if (lookupDeltaTable(nls_data, hdr.upper_table_offset, hdr.upper_table_words, ch) != ch) {
            upper_mapped += 1;
        }
        if (lookupDeltaTable(nls_data, hdr.lower_table_offset, hdr.lower_table_words, ch) != ch) {
            lower_mapped += 1;
        }
    }
    return .{
        .header = hdr,
        .upper_mapped_count = upper_mapped,
        .lower_mapped_count = lower_mapped,
        .upper_unique_pages = (@as(usize, hdr.upper_table_words) - 256) / 256,
        .lower_unique_pages = (@as(usize, hdr.lower_table_words) - 256) / 256,
    };
}

// ============================================================================
// 2. Codepage NLS (`c_1252.nls`, `c_437.nls`, `c_28591.nls`, `c_65001.nls`)
// ============================================================================

pub const CP_HEADER_WORDS: u16 = 0x000D; // 13 words = 26 bytes (Windows CPTABLEINFO on-disk header)
pub const CP_HEADER_BYTES: usize = 26;
pub const CP_SBCS_WC_OFFSET_WORDS: u16 = 1 + 256 + 1 + 256 + 1; // 515 words (0x0203)
pub const CP_SBCS_FILE_SIZE: usize = CP_HEADER_BYTES + (@as(usize, CP_SBCS_WC_OFFSET_WORDS) * 2) + 65536;

pub const CodepageHeader = struct {
    header_size_words: u16,
    codepage: u16,
    max_char_size: u16,
    default_char: u16,
    uni_default_char: u16,
    trans_default_char: u16,
    trans_uni_default_char: u16,
    lead_bytes: [12]u8,
};

pub const CodepageDefinition = struct {
    codepage: u16,
    max_char_size: u16 = 1,
    default_char: u16 = '?',
    uni_default_char: u16 = '?',
    mb_to_utf16: [256]u16,
    oem_to_utf16: [256]u16,
};

pub const CodepageSummary = struct {
    header: CodepageHeader,
    wc_table_byte_offset: usize,
    mapped_unicode_count: usize,
    non_ascii_count: usize,
};

const cp1252_high_80_9f = [32]u16{
    0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
    0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
};

const cp437_high_80_ff = [128]u16{
    // 0x80..0x8F
    0x00C7, 0x00FC, 0x00E9, 0x00E2, 0x00E4, 0x00E0, 0x00E5, 0x00E7,
    0x00EA, 0x00EB, 0x00E8, 0x00EF, 0x00EE, 0x00EC, 0x00C4, 0x00C5,
    // 0x90..0x9F
    0x00C9, 0x00E6, 0x00C6, 0x00F4, 0x00F6, 0x00F2, 0x00FB, 0x00F9,
    0x00FF, 0x00D6, 0x00DC, 0x00A2, 0x00A3, 0x00A5, 0x20A7, 0x0192,
    // 0xA0..0xAF
    0x00E1, 0x00ED, 0x00F3, 0x00FA, 0x00F1, 0x00D1, 0x00AA, 0x00BA,
    0x00BF, 0x2310, 0x00AC, 0x00BD, 0x00BC, 0x00A1, 0x00AB, 0x00BB,
    // 0xB0..0xBF
    0x2591, 0x2592, 0x2593, 0x2502, 0x2524, 0x2561, 0x2562, 0x2556,
    0x2555, 0x2563, 0x2551, 0x2557, 0x255D, 0x255C, 0x255B, 0x2510,
    // 0xC0..0xCF
    0x2514, 0x2534, 0x252C, 0x251C, 0x2500, 0x253C, 0x255E, 0x255F,
    0x255A, 0x2554, 0x2569, 0x2566, 0x2560, 0x2550, 0x256C, 0x2567,
    // 0xD0..0xDF
    0x2568, 0x2564, 0x2565, 0x2559, 0x2558, 0x2552, 0x2553, 0x256B,
    0x256A, 0x2518, 0x250C, 0x2588, 0x2584, 0x258C, 0x2590, 0x2580,
    // 0xE0..0xEF
    0x03B1, 0x00DF, 0x0393, 0x03C0, 0x03A3, 0x03C3, 0x00B5, 0x03C4,
    0x03A6, 0x0398, 0x03A9, 0x03B4, 0x221E, 0x03C6, 0x03B5, 0x2229,
    // 0xF0..0xFF
    0x2261, 0x00B1, 0x2265, 0x2264, 0x2320, 0x2321, 0x00F7, 0x2248,
    0x00B0, 0x2219, 0x00B7, 0x221A, 0x207F, 0x00B2, 0x25A0, 0x00A0,
};

const cp437_ctrl_glyphs = [32]u16{
    0x0000, 0x263A, 0x263B, 0x2665, 0x2666, 0x2663, 0x2660, 0x2022,
    0x25D8, 0x25CB, 0x25D9, 0x2642, 0x2640, 0x266A, 0x266B, 0x263C,
    0x25BA, 0x25C4, 0x2195, 0x203C, 0x00B6, 0x00A7, 0x25AC, 0x21A8,
    0x2191, 0x2193, 0x2192, 0x2190, 0x221F, 0x2194, 0x25B2, 0x25BC,
};

pub fn builtinCodepage(cp: u16) !CodepageDefinition {
    var mb: [256]u16 = undefined;
    var oem: [256]u16 = undefined;

    switch (cp) {
        1252 => {
            for (0..0x80) |idx| {
                mb[idx] = @intCast(idx);
                oem[idx] = @intCast(idx);
            }
            for (0..32) |idx| {
                mb[0x80 + idx] = cp1252_high_80_9f[idx];
                oem[0x80 + idx] = cp1252_high_80_9f[idx];
            }
            for (0xA0..0x100) |idx| {
                mb[idx] = @intCast(idx);
                oem[idx] = @intCast(idx);
            }
            return .{
                .codepage = 1252,
                .max_char_size = 1,
                .default_char = '?',
                .uni_default_char = '?',
                .mb_to_utf16 = mb,
                .oem_to_utf16 = oem,
            };
        },
        437 => {
            for (0..0x80) |idx| {
                mb[idx] = @intCast(idx);
                oem[idx] = if (idx < 32) cp437_ctrl_glyphs[idx] else if (idx == 0x7F) 0x2302 else @intCast(idx);
            }
            for (0..128) |idx| {
                mb[0x80 + idx] = cp437_high_80_ff[idx];
                oem[0x80 + idx] = cp437_high_80_ff[idx];
            }
            return .{
                .codepage = 437,
                .max_char_size = 1,
                .default_char = '?',
                .uni_default_char = '?',
                .mb_to_utf16 = mb,
                .oem_to_utf16 = oem,
            };
        },
        28591 => {
            for (0..256) |idx| {
                mb[idx] = @intCast(idx);
                oem[idx] = @intCast(idx);
            }
            return .{
                .codepage = 28591,
                .max_char_size = 1,
                .default_char = '?',
                .uni_default_char = '?',
                .mb_to_utf16 = mb,
                .oem_to_utf16 = oem,
            };
        },
        65001 => {
            for (0..0x80) |idx| {
                mb[idx] = @intCast(idx);
                oem[idx] = @intCast(idx);
            }
            for (0x80..0x100) |idx| {
                mb[idx] = 0xFFFD;
                oem[idx] = 0xFFFD;
            }
            return .{
                .codepage = 65001,
                .max_char_size = 4,
                .default_char = '?',
                .uni_default_char = 0xFFFD,
                .mb_to_utf16 = mb,
                .oem_to_utf16 = oem,
            };
        },
        else => return error.UnsupportedCodepage,
    }
}

/// Compile a Windows `c_<cp>.nls` binary file containing the 26-byte CPTABLEINFO header,
/// 256-entry ANSI/OEM -> UTF-16 tables, and 65536-entry UTF-16 -> single-byte reverse table.
pub fn compileCodepageNls(allocator: std.mem.Allocator, def: CodepageDefinition) ![]u8 {
    const out = try allocator.alloc(u8, CP_SBCS_FILE_SIZE);
    @memset(out, 0);

    // 1. 26-byte CPTABLEINFO on-disk header (13 words)
    std.mem.writeInt(u16, out[0..2], CP_HEADER_WORDS, .little);
    std.mem.writeInt(u16, out[2..4], def.codepage, .little);
    std.mem.writeInt(u16, out[4..6], def.max_char_size, .little);
    std.mem.writeInt(u16, out[6..8], def.default_char, .little);
    std.mem.writeInt(u16, out[8..10], def.uni_default_char, .little);
    std.mem.writeInt(u16, out[10..12], def.default_char, .little);
    std.mem.writeInt(u16, out[12..14], def.uni_default_char, .little);
    // bytes 14..26: lead_bytes[12] = all zeros for SBCS

    // 2. Word offset from byte 26 to UTF-16 -> MB reverse table
    var pos: usize = CP_HEADER_BYTES;
    std.mem.writeInt(u16, out[pos..][0..2], CP_SBCS_WC_OFFSET_WORDS, .little);
    pos += 2;

    // 3. Primary 256-entry SBCS -> UTF-16 table
    for (def.mb_to_utf16) |wc| {
        std.mem.writeInt(u16, out[pos..][0..2], wc, .little);
        pos += 2;
    }

    // 4. Glyph/OEM table marker (1 = present) + 256-entry OEM -> UTF-16 table
    std.mem.writeInt(u16, out[pos..][0..2], 1, .little);
    pos += 2;
    for (def.oem_to_utf16) |wc| {
        std.mem.writeInt(u16, out[pos..][0..2], wc, .little);
        pos += 2;
    }

    // 5. DBCS lead-byte table count (0 for SBCS)
    std.mem.writeInt(u16, out[pos..][0..2], 0, .little);
    pos += 2;

    // 6. 65536-byte UTF-16 -> single-byte reverse lookup table
    const wc_table = out[pos .. pos + 65536];
    const def_byte: u8 = @truncate(def.default_char);
    @memset(wc_table, def_byte);

    // Populate reverse table (primary table takes precedence; populate from 0..255)
    for (0..256) |byte_idx| {
        const wc = def.mb_to_utf16[byte_idx];
        if (wc == 0xFFFD and def.codepage == 65001) continue;
        wc_table[wc] = @intCast(byte_idx);
    }

    return out;
}

fn parseCodepageHeader(data: []const u8) !CodepageHeader {
    if (data.len < CP_HEADER_BYTES + 2) return error.TruncatedNlsFile;
    const hdr_words = std.mem.readInt(u16, data[0..2], .little);
    if (hdr_words != CP_HEADER_WORDS) return error.InvalidCodepageMagic;

    var hdr = CodepageHeader{
        .header_size_words = hdr_words,
        .codepage = std.mem.readInt(u16, data[2..4], .little),
        .max_char_size = std.mem.readInt(u16, data[4..6], .little),
        .default_char = std.mem.readInt(u16, data[6..8], .little),
        .uni_default_char = std.mem.readInt(u16, data[8..10], .little),
        .trans_default_char = std.mem.readInt(u16, data[10..12], .little),
        .trans_uni_default_char = std.mem.readInt(u16, data[12..14], .little),
        .lead_bytes = undefined,
    };
    @memcpy(&hdr.lead_bytes, data[14..26]);
    return hdr;
}

/// Inspect a compiled `c_*.nls` codepage file.
pub fn inspectCodepageNls(data: []const u8) !CodepageSummary {
    const hdr = try parseCodepageHeader(data);
    const wc_off_words = std.mem.readInt(u16, data[CP_HEADER_BYTES..][0..2], .little);
    const wc_byte_off = CP_HEADER_BYTES + @as(usize, wc_off_words) * 2;
    if (wc_byte_off + 65536 > data.len) return error.TruncatedNlsFile;

    const def_byte: u8 = @truncate(hdr.default_char);
    const wc_table = data[wc_byte_off .. wc_byte_off + 65536];
    var mapped: usize = 0;
    for (0..65536) |cp| {
        if (wc_table[cp] != def_byte or cp == hdr.default_char) {
            mapped += 1;
        }
    }

    var non_ascii: usize = 0;
    const mb_base = CP_HEADER_BYTES + 2;
    for (0x80..0x100) |b| {
        const wc = std.mem.readInt(u16, data[mb_base + b * 2 ..][0..2], .little);
        if (wc != b) non_ascii += 1;
    }

    return .{
        .header = hdr,
        .wc_table_byte_offset = wc_byte_off,
        .mapped_unicode_count = mapped,
        .non_ascii_count = non_ascii,
    };
}

/// Convert single-byte encoded bytes to UTF-16 using a compiled `c_*.nls` binary table.
pub fn convertBytesToUtf16(allocator: std.mem.Allocator, nls_data: []const u8, bytes: []const u8) ![]u16 {
    _ = try parseCodepageHeader(nls_data);
    const mb_base = CP_HEADER_BYTES + 2;
    if (mb_base + 512 > nls_data.len) return error.TruncatedNlsFile;

    const out = try allocator.alloc(u16, bytes.len);
    for (bytes, 0..) |b, idx| {
        out[idx] = std.mem.readInt(u16, nls_data[mb_base + @as(usize, b) * 2 ..][0..2], .little);
    }
    return out;
}

/// Convert UTF-16 code units to single-byte codepage bytes using a compiled `c_*.nls` binary table.
pub fn convertUtf16ToBytes(allocator: std.mem.Allocator, nls_data: []const u8, utf16: []const u16) ![]u8 {
    _ = try parseCodepageHeader(nls_data);
    const wc_off_words = std.mem.readInt(u16, nls_data[CP_HEADER_BYTES..][0..2], .little);
    const wc_byte_off = CP_HEADER_BYTES + @as(usize, wc_off_words) * 2;
    if (wc_byte_off + 65536 > nls_data.len) return error.TruncatedNlsFile;

    const wc_table = nls_data[wc_byte_off .. wc_byte_off + 65536];
    const out = try allocator.alloc(u8, utf16.len);
    for (utf16, 0..) |wc, idx| {
        out[idx] = wc_table[wc];
    }
    return out;
}

// ============================================================================
// 3. Normalization (`normnfd.nls` / `normnfc.nls`)
// ============================================================================

pub const NORM_MAGIC = [4]u8{ 'V', 'N', 'R', 'M' };
pub const NORM_VERSION: u16 = 1;
pub const NORM_HEADER_SIZE: usize = 24;

pub const NormForm = enum(u16) {
    nfd = 1,
    nfc = 2,
};

pub const NormSummary = struct {
    version: u16,
    form: NormForm,
    ccc_page_count: u16,
    decomp_entry_count: u32,
};

const DecompItem = struct {
    cp: u16,
    offset: u32,
    len: u16,
};

fn decompItemLessThan(_: void, a: DecompItem, b: DecompItem) bool {
    return a.cp < b.cp;
}

/// Compile canonical combining class (CCC) and canonical decomposition tables into a binary `.nls` image.
pub fn compileNormNls(allocator: std.mem.Allocator, records: []const ucd.UcdRecord, form: NormForm) ![]u8 {
    // 1. Build 2-level CCC table for BMP
    var ccc_full = try allocator.alloc(u8, 65536);
    defer allocator.free(ccc_full);
    @memset(ccc_full, 0);

    var decomp_items: std.ArrayList(DecompItem) = .empty;
    defer decomp_items.deinit(allocator);
    var decomp_payload: std.ArrayList(u16) = .empty;
    defer decomp_payload.deinit(allocator);

    for (records) |rec| {
        if (rec.codepoint > 0xFFFF) continue;
        const cp16: u16 = @intCast(rec.codepoint);
        if (rec.combining_class != 0) {
            ccc_full[cp16] = rec.combining_class;
        }
        if (rec.decomposition_tag == .canonical and rec.decomposition_cps.len > 0) {
            var all_bmp = true;
            for (rec.decomposition_cps.slice()) |dcp| {
                if (dcp > 0xFFFF) {
                    all_bmp = false;
                    break;
                }
            }
            if (all_bmp) {
                const start_off: u32 = @intCast(decomp_payload.items.len);
                for (rec.decomposition_cps.slice()) |dcp| {
                    try decomp_payload.append(allocator, @intCast(dcp));
                }
                try decomp_items.append(allocator, .{
                    .cp = cp16,
                    .offset = start_off,
                    .len = rec.decomposition_cps.len,
                });
            }
        }
    }

    std.sort.pdq(DecompItem, decomp_items.items, {}, decompItemLessThan);

    // Build CCC 2-level directory (256 u16 page indices + N * 256-byte pages)
    var ccc_dir: [256]u16 = @splat(0);
    var ccc_pages: std.ArrayList(u8) = .empty;
    defer ccc_pages.deinit(allocator);
    var ccc_page_count: u16 = 0;

    for (0..256) |page_idx| {
        const page_slice = ccc_full[page_idx * 256 .. (page_idx + 1) * 256];
        var any = false;
        for (page_slice) |v| {
            if (v != 0) {
                any = true;
                break;
            }
        }
        if (any) {
            ccc_page_count += 1;
            ccc_dir[page_idx] = ccc_page_count; // 1-based page index
            try ccc_pages.appendSlice(allocator, page_slice);
        }
    }

    const ccc_offset: u32 = NORM_HEADER_SIZE;
    const ccc_bytes_len: u32 = @intCast(256 * 2 + ccc_pages.items.len);
    const decomp_index_offset: u32 = ccc_offset + ccc_bytes_len;
    const decomp_index_bytes: u32 = @intCast(decomp_items.items.len * 8);
    const decomp_data_offset: u32 = decomp_index_offset + decomp_index_bytes;
    const total_size: usize = @as(usize, decomp_data_offset) + decomp_payload.items.len * 2;

    const out = try allocator.alloc(u8, total_size);
    @memcpy(out[0..4], &NORM_MAGIC);
    std.mem.writeInt(u16, out[4..6], NORM_VERSION, .little);
    std.mem.writeInt(u16, out[6..8], @intFromEnum(form), .little);
    std.mem.writeInt(u16, out[8..10], ccc_page_count, .little);
    std.mem.writeInt(u16, out[10..12], 0, .little);
    std.mem.writeInt(u32, out[12..16], @intCast(decomp_items.items.len), .little);
    std.mem.writeInt(u32, out[16..20], decomp_index_offset, .little);
    std.mem.writeInt(u32, out[20..24], decomp_data_offset, .little);

    // Write CCC directory + pages
    var pos: usize = ccc_offset;
    for (ccc_dir) |entry| {
        std.mem.writeInt(u16, out[pos..][0..2], entry, .little);
        pos += 2;
    }
    @memcpy(out[pos .. pos + ccc_pages.items.len], ccc_pages.items);
    pos += ccc_pages.items.len;

    // Write sorted decomposition index (8 bytes each: u16 cp, u16 len, u32 payload_word_offset)
    for (decomp_items.items) |item| {
        std.mem.writeInt(u16, out[pos..][0..2], item.cp, .little);
        std.mem.writeInt(u16, out[pos + 2 ..][0..2], item.len, .little);
        std.mem.writeInt(u32, out[pos + 4 ..][0..4], item.offset, .little);
        pos += 8;
    }

    // Write decomposition UTF-16 payload
    for (decomp_payload.items) |wc| {
        std.mem.writeInt(u16, out[pos..][0..2], wc, .little);
        pos += 2;
    }

    return out;
}

/// Inspect a compiled `normnfd.nls` / `normnfc.nls` binary image.
pub fn inspectNormNls(data: []const u8) !NormSummary {
    if (data.len < NORM_HEADER_SIZE) return error.TruncatedNlsFile;
    if (!std.mem.eql(u8, data[0..4], &NORM_MAGIC)) return error.InvalidNormMagic;
    const version = std.mem.readInt(u16, data[4..6], .little);
    const form_raw = std.mem.readInt(u16, data[6..8], .little);
    const form: NormForm = switch (form_raw) {
        1 => .nfd,
        2 => .nfc,
        else => return error.InvalidNormForm,
    };
    const ccc_page_count = std.mem.readInt(u16, data[8..10], .little);
    const decomp_count = std.mem.readInt(u32, data[12..16], .little);
    const idx_off = std.mem.readInt(u32, data[16..20], .little);
    const data_off = std.mem.readInt(u32, data[20..24], .little);
    if (@as(usize, idx_off) + @as(usize, decomp_count) * 8 > data.len or data_off > data.len) {
        return error.TruncatedNlsFile;
    }
    return .{
        .version = version,
        .form = form,
        .ccc_page_count = ccc_page_count,
        .decomp_entry_count = decomp_count,
    };
}

pub fn lookupCombiningClass(norm_nls: []const u8, ch: u16) !u8 {
    _ = try inspectNormNls(norm_nls);
    const dir_off: usize = NORM_HEADER_SIZE;
    const page: usize = ch >> 8;
    const page_idx = std.mem.readInt(u16, norm_nls[dir_off + page * 2 ..][0..2], .little);
    if (page_idx == 0) return 0;
    const byte_off = dir_off + 512 + (@as(usize, page_idx - 1) * 256) + @as(usize, ch & 0xFF);
    if (byte_off >= norm_nls.len) return error.TruncatedNlsFile;
    return norm_nls[byte_off];
}

fn lookupCanonicalDecomp(norm_nls: []const u8, ch: u16, out_buf: *[ucd.MAX_DECOMP_LEN]u16) ?[]const u16 {
    const count = std.mem.readInt(u32, norm_nls[12..16], .little);
    const idx_off: usize = std.mem.readInt(u32, norm_nls[16..20], .little);
    const data_off: usize = std.mem.readInt(u32, norm_nls[20..24], .little);

    var lo: usize = 0;
    var hi: usize = count;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const entry_off = idx_off + mid * 8;
        const mid_cp = std.mem.readInt(u16, norm_nls[entry_off..][0..2], .little);
        if (mid_cp == ch) {
            const dlen: usize = std.mem.readInt(u16, norm_nls[entry_off + 2 ..][0..2], .little);
            const payload_word: usize = std.mem.readInt(u32, norm_nls[entry_off + 4 ..][0..4], .little);
            const capped = @min(dlen, ucd.MAX_DECOMP_LEN);
            for (0..capped) |i| {
                const pos = data_off + (payload_word + i) * 2;
                if (pos + 2 > norm_nls.len) return null;
                out_buf[i] = std.mem.readInt(u16, norm_nls[pos..][0..2], .little);
            }
            return out_buf[0..capped];
        } else if (mid_cp < ch) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    return null;
}

fn appendDecomposedRecursive(
    allocator: std.mem.Allocator,
    norm_nls: []const u8,
    out: *std.ArrayList(u16),
    ch: u16,
    depth: u8,
) !void {
    // Algorithmic Hangul Syllable decomposition (U+AC00..U+D7A3)
    if (ch >= 0xAC00 and ch <= 0xD7A3) {
        const s_index: u32 = ch - 0xAC00;
        const l_part: u16 = @intCast(0x1100 + s_index / 588);
        const v_part: u16 = @intCast(0x1161 + (s_index % 588) / 28);
        const t_index: u32 = s_index % 28;
        try out.append(allocator, l_part);
        try out.append(allocator, v_part);
        if (t_index != 0) {
            try out.append(allocator, @intCast(0x11A7 + t_index));
        }
        return;
    }

    if (depth < 8) {
        var buf: [ucd.MAX_DECOMP_LEN]u16 = undefined;
        if (lookupCanonicalDecomp(norm_nls, ch, &buf)) |seq| {
            for (seq) |sub| {
                try appendDecomposedRecursive(allocator, norm_nls, out, sub, depth + 1);
            }
            return;
        }
    }
    try out.append(allocator, ch);
}

/// Normalize a UTF-16 string to Unicode Normalization Form D (NFD) using a compiled `normnfd.nls` table.
pub fn normalizeNfdUtf16(allocator: std.mem.Allocator, norm_nls: []const u8, input: []const u16) ![]u16 {
    _ = try inspectNormNls(norm_nls);

    var out: std.ArrayList(u16) = .empty;
    errdefer out.deinit(allocator);

    for (input) |ch| {
        try appendDecomposedRecursive(allocator, norm_nls, &out, ch, 0);
    }

    // Canonical Ordering Algorithm: sort non-starter sequences by ascending CCC
    var idx: usize = 1;
    while (idx < out.items.len) : (idx += 1) {
        const ccc_cur = try lookupCombiningClass(norm_nls, out.items[idx]);
        if (ccc_cur == 0) continue;

        var back = idx;
        while (back > 0) : (back -= 1) {
            const ccc_prev = try lookupCombiningClass(norm_nls, out.items[back - 1]);
            if (ccc_prev == 0 or ccc_prev <= ccc_cur) break;
            const tmp = out.items[back];
            out.items[back] = out.items[back - 1];
            out.items[back - 1] = tmp;
        }
    }

    return try out.toOwnedSlice(allocator);
}

// ============================================================================
// 4. Collation (`sortdefault.nls`) & Ordinal Case-Insensitive Comparison
// ============================================================================

pub const SORT_MAGIC = [4]u8{ 'V', 'S', 'R', 'T' };
pub const SORT_VERSION: u16 = 1;
pub const SORT_HEADER_SIZE: usize = 16;

pub const SortWeight = struct {
    primary: u16,
    diacritic: u8,
    case_weight: u8,
};

pub const CollationSummary = struct {
    version: u16,
    entry_count: u32,
};

/// Compute a deterministic default Unicode collation weight for a UCD record.
pub fn computeSortWeight(rec: ucd.UcdRecord) SortWeight {
    const cp = rec.codepoint;
    const base_cp: u21 = if (rec.decomposition_tag == .canonical and rec.decomposition_cps.len > 0)
        rec.decomposition_cps.items[0]
    else
        cp;

    // Normalize case to uppercase for primary weight comparison
    const primary_cp: u21 = blk: {
        if (base_cp >= 'a' and base_cp <= 'z') break :blk base_cp - 32;
        if (rec.simple_upper) |up| {
            if (base_cp == cp) break :blk up;
        }
        break :blk base_cp;
    };

    const primary: u16 = @intCast(@min(primary_cp, 0xFFFF));
    const diacritic: u8 = if (rec.decomposition_tag == .canonical and rec.decomposition_cps.len > 1)
        @intCast(2 + (rec.decomposition_cps.items[1] & 0x3F))
    else
        2;
    const case_weight: u8 = switch (rec.category) {
        .Lu => 18,
        .Lt => 10,
        .Ll => 2,
        else => 2,
    };

    return .{
        .primary = primary,
        .diacritic = diacritic,
        .case_weight = case_weight,
    };
}

/// Compile a binary `sortdefault.nls` collation weight table from UCD records.
pub fn compileCollationNls(allocator: std.mem.Allocator, records: []const ucd.UcdRecord) ![]u8 {
    var bmp_count: u32 = 0;
    for (records) |rec| {
        if (rec.codepoint <= 0xFFFF) bmp_count += 1;
    }

    const total = SORT_HEADER_SIZE + @as(usize, bmp_count) * 6;
    const out = try allocator.alloc(u8, total);
    @memcpy(out[0..4], &SORT_MAGIC);
    std.mem.writeInt(u16, out[4..6], SORT_VERSION, .little);
    std.mem.writeInt(u16, out[6..8], 0, .little);
    std.mem.writeInt(u32, out[8..12], bmp_count, .little);
    std.mem.writeInt(u32, out[12..16], SORT_HEADER_SIZE, .little);

    var pos: usize = SORT_HEADER_SIZE;
    for (records) |rec| {
        if (rec.codepoint > 0xFFFF) continue;
        const w = computeSortWeight(rec);
        std.mem.writeInt(u16, out[pos..][0..2], @intCast(rec.codepoint), .little);
        std.mem.writeInt(u16, out[pos + 2 ..][0..2], w.primary, .little);
        out[pos + 4] = w.diacritic;
        out[pos + 5] = w.case_weight;
        pos += 6;
    }

    return out;
}

pub fn inspectCollationNls(data: []const u8) !CollationSummary {
    if (data.len < SORT_HEADER_SIZE) return error.TruncatedNlsFile;
    if (!std.mem.eql(u8, data[0..4], &SORT_MAGIC)) return error.InvalidCollationMagic;
    const version = std.mem.readInt(u16, data[4..6], .little);
    const count = std.mem.readInt(u32, data[8..12], .little);
    if (SORT_HEADER_SIZE + @as(usize, count) * 6 > data.len) return error.TruncatedNlsFile;
    return .{
        .version = version,
        .entry_count = count,
    };
}

/// Compile a multi-level Windows-compatible binary sort key from UTF-16 input and a `SortWeight` lookup table.
/// Format: [primary big-endian u16...] 0x01 [diacritic u8...] 0x01 [case u8...] 0x00
pub fn compileSortKey(
    allocator: std.mem.Allocator,
    weight_map: *const std.AutoHashMap(u16, SortWeight),
    input: []const u16,
    ignore_case: bool,
) ![]u8 {
    var primary_buf: std.ArrayList(u8) = .empty;
    defer primary_buf.deinit(allocator);
    var diacritic_buf: std.ArrayList(u8) = .empty;
    defer diacritic_buf.deinit(allocator);
    var case_buf: std.ArrayList(u8) = .empty;
    defer case_buf.deinit(allocator);

    for (input) |ch| {
        const w = weight_map.get(ch) orelse SortWeight{
            .primary = ch,
            .diacritic = 2,
            .case_weight = 2,
        };
        if (w.primary != 0) {
            try primary_buf.append(allocator, @intCast(w.primary >> 8));
            try primary_buf.append(allocator, @intCast(w.primary & 0xFF));
            try diacritic_buf.append(allocator, w.diacritic);
            if (!ignore_case) {
                try case_buf.append(allocator, w.case_weight);
            }
        }
    }

    var key: std.ArrayList(u8) = .empty;
    errdefer key.deinit(allocator);
    try key.appendSlice(allocator, primary_buf.items);
    try key.append(allocator, 0x01);
    try key.appendSlice(allocator, diacritic_buf.items);
    try key.append(allocator, 0x01);
    try key.appendSlice(allocator, case_buf.items);
    try key.append(allocator, 0x00);

    return try key.toOwnedSlice(allocator);
}

/// Compare two UTF-16 strings ordinal-case-insensitively using a compiled `l_intl.nls` uppercase table.
pub fn compareUtf16OrdinalIgnoreCase(case_nls: []const u8, a: []const u16, b: []const u16) !std.math.Order {
    const hdr = try parseLIntlHeader(case_nls);
    const min_len = @min(a.len, b.len);
    for (0..min_len) |idx| {
        const ua = lookupDeltaTable(case_nls, hdr.upper_table_offset, hdr.upper_table_words, a[idx]);
        const ub = lookupDeltaTable(case_nls, hdr.upper_table_offset, hdr.upper_table_words, b[idx]);
        if (ua < ub) return .lt;
        if (ua > ub) return .gt;
    }
    if (a.len < b.len) return .lt;
    if (a.len > b.len) return .gt;
    return .eq;
}

// ============================================================================
// 5. Auto-Detecting NLS Inspector
// ============================================================================

pub const NlsFileKind = enum {
    casemap,
    codepage,
    normalization,
    collation,
};

pub fn detectNlsFileKind(data: []const u8) !NlsFileKind {
    if (data.len < 4) return error.TruncatedNlsFile;
    if (std.mem.eql(u8, data[0..4], &NORM_MAGIC)) return .normalization;
    if (std.mem.eql(u8, data[0..4], &SORT_MAGIC)) return .collation;
    const word0 = std.mem.readInt(u16, data[0..2], .little);
    if (word0 == CP_HEADER_WORDS) return .codepage;
    if (word0 == LINTL_VERSION) return .casemap;
    return error.UnknownNlsFormat;
}

// ============================================================================
// 6. Embeddable Zig Source Table Emitter (`emitZigUnicodeTables`)
// ============================================================================

/// Emit clean, standalone Zig source code containing compiled Unicode CTYPE and
/// case-mapping tables ready to embed into Vodka runtime DLLs (`kernelbase`/`ntdll`).
pub fn emitZigUnicodeTables(allocator: std.mem.Allocator, records: []const ucd.UcdRecord) ![]u8 {
    var latin1_c1: [256]u16 = @splat(0);
    var latin1_c2: [256]u16 = @splat(0);
    var latin1_c3: [256]u16 = @splat(0);
    var latin1_upper: [256]u16 = undefined;
    var latin1_lower: [256]u16 = undefined;
    for (0..256) |i| {
        latin1_upper[i] = @intCast(i);
        latin1_lower[i] = @intCast(i);
    }

    const CasePair = struct { src: u16, dst: u16 };
    var extra_upper: std.ArrayList(CasePair) = .empty;
    defer extra_upper.deinit(allocator);
    var extra_lower: std.ArrayList(CasePair) = .empty;
    defer extra_lower.deinit(allocator);

    for (records) |rec| {
        if (rec.codepoint < 256) {
            const idx: usize = rec.codepoint;
            latin1_c1[idx] = ucd.computeCType1(rec);
            latin1_c2[idx] = ucd.computeCType2(rec.bidi_class);
            latin1_c3[idx] = ucd.computeCType3(rec);
            if (rec.simple_upper) |up| {
                if (up <= 0xFFFF) latin1_upper[idx] = @intCast(up);
            }
            if (rec.simple_lower) |lo| {
                if (lo <= 0xFFFF) latin1_lower[idx] = @intCast(lo);
            }
        } else if (rec.codepoint <= 0xFFFF) {
            const cp16: u16 = @intCast(rec.codepoint);
            if (rec.simple_upper) |up| {
                if (up <= 0xFFFF and up != cp16) {
                    try extra_upper.append(allocator, .{ .src = cp16, .dst = @intCast(up) });
                }
            }
            if (rec.simple_lower) |lo| {
                if (lo <= 0xFFFF and lo != cp16) {
                    try extra_lower.append(allocator, .{ .src = cp16, .dst = @intCast(lo) });
                }
            }
        }
    }

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try out.appendSlice(allocator,
        \\// SPDX-License-Identifier: Apache-2.0
        \\// Copyright (c) 2026 buntatoes
        \\//
        \\// Generated by vodka-unicode. Do not edit manually.
        \\
        \\pub const CaseMapping = struct {
        \\    src: u16,
        \\    dst: u16,
        \\};
        \\
    );

    // Emit Latin-1 CTYPE1/2/3 & case arrays
    try appendU16Array(allocator, &out, "latin1_ctype1", &latin1_c1);
    try appendU16Array(allocator, &out, "latin1_ctype2", &latin1_c2);
    try appendU16Array(allocator, &out, "latin1_ctype3", &latin1_c3);
    try appendU16Array(allocator, &out, "latin1_upper", &latin1_upper);
    try appendU16Array(allocator, &out, "latin1_lower", &latin1_lower);

    // Emit BMP extended upper/lower mapping arrays
    try out.appendSlice(allocator, "pub const bmp_upper_extra = [_]CaseMapping{\n");
    for (extra_upper.items) |pair| {
        const line = try std.fmt.allocPrint(allocator, "    .{{ .src = 0x{X:0>4}, .dst = 0x{X:0>4} }},\n", .{ pair.src, pair.dst });
        defer allocator.free(line);
        try out.appendSlice(allocator, line);
    }
    try out.appendSlice(allocator, "};\n\n");

    try out.appendSlice(allocator, "pub const bmp_lower_extra = [_]CaseMapping{\n");
    for (extra_lower.items) |pair| {
        const line = try std.fmt.allocPrint(allocator, "    .{{ .src = 0x{X:0>4}, .dst = 0x{X:0>4} }},\n", .{ pair.src, pair.dst });
        defer allocator.free(line);
        try out.appendSlice(allocator, line);
    }
    try out.appendSlice(allocator, "};\n\n");

    try out.appendSlice(allocator,
        \\pub fn toUpperBmp(ch: u16) u16 {
        \\    if (ch < 256) return latin1_upper[ch];
        \\    for (bmp_upper_extra) |m| {
        \\        if (m.src == ch) return m.dst;
        \\    }
        \\    return ch;
        \\}
        \\
        \\pub fn toLowerBmp(ch: u16) u16 {
        \\    if (ch < 256) return latin1_lower[ch];
        \\    for (bmp_lower_extra) |m| {
        \\        if (m.src == ch) return m.dst;
        \\    }
        \\    return ch;
        \\}
        \\
    );

    return try out.toOwnedSlice(allocator);
}

fn appendU16Array(allocator: std.mem.Allocator, out: *std.ArrayList(u8), name: []const u8, values: []const u16) !void {
    const header = try std.fmt.allocPrint(allocator, "pub const {s} = [{d}]u16{{\n", .{ name, values.len });
    defer allocator.free(header);
    try out.appendSlice(allocator, header);

    var idx: usize = 0;
    while (idx < values.len) : (idx += 8) {
        try out.appendSlice(allocator, "    ");
        const end = @min(idx + 8, values.len);
        for (idx..end) |j| {
            const elem = try std.fmt.allocPrint(allocator, "0x{X:0>4}, ", .{values[j]});
            defer allocator.free(elem);
            try out.appendSlice(allocator, elem);
        }
        try out.append(allocator, '\n');
    }
    try out.appendSlice(allocator, "};\n\n");
}

// ============================================================================
// Unit Tests
// ============================================================================

test "l_intl.nls case map compilation and round-trip lookup" {
    const db = try ucd.buildDefaultBmpDatabase(std.testing.allocator);
    defer std.testing.allocator.free(db);

    const nls = try compileCaseMapNls(std.testing.allocator, db);
    defer std.testing.allocator.free(nls);

    try std.testing.expectEqual(NlsFileKind.casemap, try detectNlsFileKind(nls));
    const summary = try inspectCaseMapNls(nls);
    try std.testing.expectEqual(LINTL_VERSION, summary.header.version);
    try std.testing.expect(summary.upper_mapped_count > 100);
    try std.testing.expect(summary.lower_mapped_count > 100);

    // ASCII
    try std.testing.expectEqual(@as(u16, 'A'), try lookupCaseMapUpper(nls, 'a'));
    try std.testing.expectEqual(@as(u16, 'z'), try lookupCaseMapLower(nls, 'Z'));
    // Latin-1 (é <-> É, ÿ -> Ÿ, µ -> Μ)
    try std.testing.expectEqual(@as(u16, 0x00C9), try lookupCaseMapUpper(nls, 0x00E9));
    try std.testing.expectEqual(@as(u16, 0x00E9), try lookupCaseMapLower(nls, 0x00C9));
    try std.testing.expectEqual(@as(u16, 0x0178), try lookupCaseMapUpper(nls, 0x00FF));
    try std.testing.expectEqual(@as(u16, 0x00FF), try lookupCaseMapLower(nls, 0x0178));
    try std.testing.expectEqual(@as(u16, 0x039C), try lookupCaseMapUpper(nls, 0x00B5));
    // Greek & Cyrillic & Fullwidth
    try std.testing.expectEqual(@as(u16, 0x03A3), try lookupCaseMapUpper(nls, 0x03C2)); // final sigma -> Σ
    try std.testing.expectEqual(@as(u16, 0x0410), try lookupCaseMapUpper(nls, 0x0430)); // Cyrillic а -> А
    try std.testing.expectEqual(@as(u16, 0xFF41), try lookupCaseMapLower(nls, 0xFF21)); // Fullwidth Ａ -> ａ
    // Unchanged CJK
    try std.testing.expectEqual(@as(u16, 0x4E2D), try lookupCaseMapUpper(nls, 0x4E2D));
}

test "c_1252.nls and c_437.nls codepage compilation and round-trip conversion" {
    const cp1252_def = try builtinCodepage(1252);
    const cp1252_nls = try compileCodepageNls(std.testing.allocator, cp1252_def);
    defer std.testing.allocator.free(cp1252_nls);

    try std.testing.expectEqual(NlsFileKind.codepage, try detectNlsFileKind(cp1252_nls));
    const sum1252 = try inspectCodepageNls(cp1252_nls);
    try std.testing.expectEqual(@as(u16, 1252), sum1252.header.codepage);
    try std.testing.expectEqual(@as(usize, CP_SBCS_FILE_SIZE), cp1252_nls.len);

    // Euro sign (0x80 -> U+20AC), TM (0x99 -> U+2122), é (0xE9 -> U+00E9)
    const sample_bytes = [_]u8{ 0x80, '9', '9', 0x99, ' ', 0xE9 };
    const utf16 = try convertBytesToUtf16(std.testing.allocator, cp1252_nls, &sample_bytes);
    defer std.testing.allocator.free(utf16);
    try std.testing.expectEqualSlices(u16, &.{ 0x20AC, '9', '9', 0x2122, ' ', 0x00E9 }, utf16);

    const roundtrip = try convertUtf16ToBytes(std.testing.allocator, cp1252_nls, utf16);
    defer std.testing.allocator.free(roundtrip);
    try std.testing.expectEqualSlices(u8, &sample_bytes, roundtrip);

    // CP437 box drawing & accented chars (0x82 -> é, 0xDB -> █ U+2588, 0xE0 -> α U+03B1)
    const cp437_def = try builtinCodepage(437);
    const cp437_nls = try compileCodepageNls(std.testing.allocator, cp437_def);
    defer std.testing.allocator.free(cp437_nls);

    const sum437 = try inspectCodepageNls(cp437_nls);
    try std.testing.expectEqual(@as(u16, 437), sum437.header.codepage);

    const dos_bytes = [_]u8{ 0x82, 0xDB, 0xE0, 0xFE };
    const dos_u16 = try convertBytesToUtf16(std.testing.allocator, cp437_nls, &dos_bytes);
    defer std.testing.allocator.free(dos_u16);
    try std.testing.expectEqualSlices(u16, &.{ 0x00E9, 0x2588, 0x03B1, 0x25A0 }, dos_u16);

    const dos_back = try convertUtf16ToBytes(std.testing.allocator, cp437_nls, dos_u16);
    defer std.testing.allocator.free(dos_back);
    try std.testing.expectEqualSlices(u8, &dos_bytes, dos_back);
}

test "normnfd.nls canonical decomposition, Hangul decomposition, and CCC ordering" {
    const db = try ucd.buildDefaultBmpDatabase(std.testing.allocator);
    defer std.testing.allocator.free(db);

    const norm = try compileNormNls(std.testing.allocator, db, .nfd);
    defer std.testing.allocator.free(norm);

    try std.testing.expectEqual(NlsFileKind.normalization, try detectNlsFileKind(norm));
    const sum = try inspectNormNls(norm);
    try std.testing.expectEqual(NormForm.nfd, sum.form);
    try std.testing.expect(sum.decomp_entry_count >= 50);

    // "Café" -> "Cafe\u0301"
    const cafe_in = [_]u16{ 'C', 'a', 'f', 0x00E9 };
    const cafe_nfd = try normalizeNfdUtf16(std.testing.allocator, norm, &cafe_in);
    defer std.testing.allocator.free(cafe_nfd);
    try std.testing.expectEqualSlices(u16, &.{ 'C', 'a', 'f', 'e', 0x0301 }, cafe_nfd);

    // Canonical ordering: base 'a' + acute(230) + dot-below(220) -> 'a' + dot-below(220) + acute(230)
    const unordered = [_]u16{ 'a', 0x0301, 0x0323 };
    const ordered = try normalizeNfdUtf16(std.testing.allocator, norm, &unordered);
    defer std.testing.allocator.free(ordered);
    try std.testing.expectEqualSlices(u16, &.{ 'a', 0x0323, 0x0301 }, ordered);

    // Hangul syllable U+AC01 (각) -> U+1100, U+1161, U+11A8
    const hangul_in = [_]u16{0xAC01};
    const hangul_nfd = try normalizeNfdUtf16(std.testing.allocator, norm, &hangul_in);
    defer std.testing.allocator.free(hangul_nfd);
    try std.testing.expectEqualSlices(u16, &.{ 0x1100, 0x1161, 0x11A8 }, hangul_nfd);
}

test "collation sort key and compareUtf16OrdinalIgnoreCase" {
    const db = try ucd.buildDefaultBmpDatabase(std.testing.allocator);
    defer std.testing.allocator.free(db);

    const case_nls = try compileCaseMapNls(std.testing.allocator, db);
    defer std.testing.allocator.free(case_nls);

    const s1 = [_]u16{ 'C', 'a', 'f', 0x00E9 };
    const s2 = [_]u16{ 'c', 'A', 'F', 0x00C9 };
    try std.testing.expectEqual(std.math.Order.eq, try compareUtf16OrdinalIgnoreCase(case_nls, &s1, &s2));

    const s3 = [_]u16{ 'c', 'a', 'f', 'f' };
    try std.testing.expectEqual(std.math.Order.gt, try compareUtf16OrdinalIgnoreCase(case_nls, &s1, &s3));

    const coll_nls = try compileCollationNls(std.testing.allocator, db);
    defer std.testing.allocator.free(coll_nls);
    const coll_sum = try inspectCollationNls(coll_nls);
    try std.testing.expect(coll_sum.entry_count > 1000);

    var wmap = std.AutoHashMap(u16, SortWeight).init(std.testing.allocator);
    defer wmap.deinit();
    for (db) |rec| {
        if (rec.codepoint <= 0xFFFF) {
            try wmap.put(@intCast(rec.codepoint), computeSortWeight(rec));
        }
    }

    const k_a = try compileSortKey(std.testing.allocator, &wmap, &.{ 'a', 'b' }, true);
    defer std.testing.allocator.free(k_a);
    const k_A = try compileSortKey(std.testing.allocator, &wmap, &.{ 'A', 'B' }, true);
    defer std.testing.allocator.free(k_A);
    try std.testing.expectEqualSlices(u8, k_a, k_A);

    const k_e_plain = try compileSortKey(std.testing.allocator, &wmap, &.{'e'}, false);
    defer std.testing.allocator.free(k_e_plain);
    const k_e_acute = try compileSortKey(std.testing.allocator, &wmap, &.{0x00E9}, false);
    defer std.testing.allocator.free(k_e_acute);
    try std.testing.expect(std.mem.order(u8, k_e_plain, k_e_acute) == .lt);
}

test "emitZigUnicodeTables produces valid Zig source" {
    const db = try ucd.buildDefaultBmpDatabase(std.testing.allocator);
    defer std.testing.allocator.free(db);

    const zig_src = try emitZigUnicodeTables(std.testing.allocator, db);
    defer std.testing.allocator.free(zig_src);

    try std.testing.expect(std.mem.indexOf(u8, zig_src, "SPDX-License-Identifier: Apache-2.0") != null);
    try std.testing.expect(std.mem.indexOf(u8, zig_src, "pub const latin1_ctype1 = [256]u16") != null);
    try std.testing.expect(std.mem.indexOf(u8, zig_src, "pub fn toUpperBmp(ch: u16) u16") != null);
    try std.testing.expect(std.mem.indexOf(u8, zig_src, "pub fn toLowerBmp(ch: u16) u16") != null);
}
