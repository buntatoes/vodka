// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-makedep: Fast C / C++ / RC / IDL / SPEC `#include` & `import` scanner.
// Extracts quoted and angled includes, `#pragma` / IDL `import` directives,
// and `.rc` resource file dependencies (ICON, BITMAP, CURSOR, RCDATA, FONT).

const std = @import("std");

pub const IncludeKind = enum {
    quoted, // #include "foo.h"
    angled, // #include <bar.h>
    idl_import, // import "baz.idl";
    rc_asset, // IDI_APP ICON "app.ico"
};

pub const IncludeDirective = struct {
    kind: IncludeKind,
    path: []const u8,
    line: usize,
};

pub fn scanSource(allocator: std.mem.Allocator, source: []const u8) ![]IncludeDirective {
    var out: std.ArrayList(IncludeDirective) = .empty;
    errdefer out.deinit(allocator);

    var line_num: usize = 1;
    var i: usize = 0;
    var in_block_comment = false;

    while (i < source.len) {
        const line_start = i;
        while (i < source.len and source[i] != '\n') : (i += 1) {}
        const line_end = i;
        if (i < source.len and source[i] == '\n') i += 1;

        const raw_line = trimCr(source[line_start..line_end]);
        defer line_num += 1;

        var pos: usize = 0;
        if (in_block_comment) {
            if (std.mem.indexOf(u8, raw_line, "*/")) |end_idx| {
                in_block_comment = false;
                pos = end_idx + 2;
            } else {
                continue;
            }
        }

        // Skip leading whitespace and inline block comments
        while (pos < raw_line.len) {
            while (pos < raw_line.len and (raw_line[pos] == ' ' or raw_line[pos] == '\t')) : (pos += 1) {}
            if (pos + 1 < raw_line.len and raw_line[pos] == '/' and raw_line[pos + 1] == '*') {
                if (std.mem.indexOfPos(u8, raw_line, pos + 2, "*/")) |close_idx| {
                    pos = close_idx + 2;
                    continue;
                } else {
                    in_block_comment = true;
                    break;
                }
            }
            break;
        }
        if (in_block_comment or pos >= raw_line.len) continue;

        const rest = raw_line[pos..];
        if (std.mem.startsWith(u8, rest, "//")) continue;

        // Track if a block comment opens later on this line without closing
        if (std.mem.indexOf(u8, rest, "/*")) |open_idx| {
            if (std.mem.indexOfPos(u8, rest, open_idx + 2, "*/") == null) {
                in_block_comment = true;
            }
        }

        // 1. Preprocessor #include / #include_next
        if (rest[0] == '#') {
            var p: usize = 1;
            while (p < rest.len and (rest[p] == ' ' or rest[p] == '\t')) : (p += 1) {}
            const after_hash = rest[p..];
            var inc_rest: ?[]const u8 = null;
            if (std.mem.startsWith(u8, after_hash, "include_next")) {
                inc_rest = after_hash["include_next".len..];
            } else if (std.mem.startsWith(u8, after_hash, "include")) {
                inc_rest = after_hash["include".len..];
            }
            if (inc_rest) |ir| {
                var q: usize = 0;
                while (q < ir.len and (ir[q] == ' ' or ir[q] == '\t')) : (q += 1) {}
                if (q < ir.len) {
                    if (ir[q] == '"') {
                        if (std.mem.indexOfScalarPos(u8, ir, q + 1, '"')) |end_q| {
                            try out.append(allocator, .{
                                .kind = .quoted,
                                .path = ir[q + 1 .. end_q],
                                .line = line_num,
                            });
                        }
                    } else if (ir[q] == '<') {
                        if (std.mem.indexOfScalarPos(u8, ir, q + 1, '>')) |end_a| {
                            try out.append(allocator, .{
                                .kind = .angled,
                                .path = ir[q + 1 .. end_a],
                                .line = line_num,
                            });
                        }
                    }
                }
            }
            continue;
        }

        // 2. IDL `import "foo.idl";` or `importlib("bar.tlb");`
        if (std.mem.startsWith(u8, rest, "import")) {
            const after = rest["import".len..];
            if (after.len > 0 and (after[0] == ' ' or after[0] == '\t')) {
                if (extractFirstQuoted(after)) |quoted| {
                    try out.append(allocator, .{
                        .kind = .idl_import,
                        .path = quoted,
                        .line = line_num,
                    });
                    continue;
                }
            }
        }

        // 3. RC resource asset statements: `<id> ICON|BITMAP|CURSOR|FONT|RCDATA|TYPELIB "file"`
        if (matchRcAsset(rest)) |asset_path| {
            try out.append(allocator, .{
                .kind = .rc_asset,
                .path = asset_path,
                .line = line_num,
            });
        }
    }

    return out.toOwnedSlice(allocator);
}

fn trimCr(s: []const u8) []const u8 {
    if (s.len > 0 and s[s.len - 1] == '\r') return s[0 .. s.len - 1];
    return s;
}

fn extractFirstQuoted(s: []const u8) ?[]const u8 {
    const start = std.mem.indexOfScalar(u8, s, '"') orelse return null;
    const end = std.mem.indexOfScalarPos(u8, s, start + 1, '"') orelse return null;
    if (end <= start + 1) return null;
    return s[start + 1 .. end];
}

fn matchRcAsset(line: []const u8) ?[]const u8 {
    const keywords = [_][]const u8{
        "ICON",
        "BITMAP",
        "CURSOR",
        "FONT",
        "RCDATA",
        "TYPELIB",
        "MANIFEST",
    };
    var it = std.mem.tokenizeAny(u8, line, " \t");
    _ = it.next() orelse return null; // resource name/ID
    const kind_tok = it.next() orelse return null;
    var matched = false;
    for (keywords) |kw| {
        if (std.ascii.eqlIgnoreCase(kind_tok, kw)) {
            matched = true;
            break;
        }
    }
    if (!matched) return null;
    return extractFirstQuoted(line);
}

test "scanSource parses C includes, IDL imports, RC assets, and skips comments" {
    const sample =
        \\/* header block comment
        \\   #include "ignored_inside_comment.h"
        \\*/
        \\#include <windows.h>
        \\  #  include "local/config.h"
        \\// #include "ignored_line_comment.h"
        \\import "unknwn.idl";
        \\IDI_MAIN ICON "icons/app.ico"
        \\IDB_LOGO BITMAP DISCARDABLE "assets/logo.bmp"
    ;
    const items = try scanSource(std.testing.allocator, sample);
    defer std.testing.allocator.free(items);

    try std.testing.expectEqual(@as(usize, 5), items.len);
    try std.testing.expectEqual(IncludeKind.angled, items[0].kind);
    try std.testing.expectEqualStrings("windows.h", items[0].path);
    try std.testing.expectEqual(IncludeKind.quoted, items[1].kind);
    try std.testing.expectEqualStrings("local/config.h", items[1].path);
    try std.testing.expectEqual(IncludeKind.idl_import, items[2].kind);
    try std.testing.expectEqualStrings("unknwn.idl", items[2].path);
    try std.testing.expectEqual(IncludeKind.rc_asset, items[3].kind);
    try std.testing.expectEqualStrings("icons/app.ico", items[3].path);
    try std.testing.expectEqual(IncludeKind.rc_asset, items[4].kind);
    try std.testing.expectEqualStrings("assets/logo.bmp", items[4].path);
}
