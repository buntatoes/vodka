// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Desktop Entry & macOS Bundle Info.plist validator and template renderer.
// Embeds from-scratch vodka.desktop and vodka_info.plist.in from this module root.

const std = @import("std");

pub const DEFAULT_DESKTOP_ENTRY = @embedFile("vodka.desktop");
pub const DEFAULT_INFO_PLIST_TEMPLATE = @embedFile("vodka_info.plist.in");

pub const DesktopValidationError = error{
    EmptyInput,
    MissingHeader,
    MissingType,
    InvalidType,
    MissingName,
    MissingExec,
    InvalidKeyValue,
    DuplicateKey,
};

pub const DesktopEntrySummary = struct {
    entry_type: []const u8,
    name: []const u8,
    exec: []const u8,
    comment: ?[]const u8,
    icon: ?[]const u8,
    mime_type_count: usize,
    no_display: bool,
};

pub fn validateDesktopEntry(text: []const u8) DesktopValidationError!DesktopEntrySummary {
    const trimmed_all = std.mem.trim(u8, text, " \t\r\n");
    if (trimmed_all.len == 0) return error.EmptyInput;

    var in_desktop_entry = false;
    var found_header = false;
    var entry_type: ?[]const u8 = null;
    var name: ?[]const u8 = null;
    var exec: ?[]const u8 = null;
    var comment: ?[]const u8 = null;
    var icon: ?[]const u8 = null;
    var mime_count: usize = 0;
    var no_display = false;

    var seen_keys: [32][]const u8 = undefined;
    var seen_count: usize = 0;

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;

        if (line[0] == '[' and line[line.len - 1] == ']') {
            const header = line[1 .. line.len - 1];
            if (std.mem.eql(u8, header, "Desktop Entry")) {
                found_header = true;
                in_desktop_entry = true;
            } else {
                in_desktop_entry = false;
            }
            continue;
        }

        if (!in_desktop_entry) continue;

        const eq = std.mem.indexOfScalar(u8, line, '=') orelse return error.InvalidKeyValue;
        const key = std.mem.trim(u8, line[0..eq], " \t");
        const val = std.mem.trim(u8, line[eq + 1 ..], " \t");
        if (key.len == 0) return error.InvalidKeyValue;

        for (seen_keys[0..seen_count]) |prev| {
            if (std.mem.eql(u8, prev, key)) return error.DuplicateKey;
        }
        if (seen_count < seen_keys.len) {
            seen_keys[seen_count] = key;
            seen_count += 1;
        }

        if (std.mem.eql(u8, key, "Type")) {
            entry_type = val;
        } else if (std.mem.eql(u8, key, "Name")) {
            name = val;
        } else if (std.mem.eql(u8, key, "Exec")) {
            exec = val;
        } else if (std.mem.eql(u8, key, "Comment")) {
            comment = val;
        } else if (std.mem.eql(u8, key, "Icon")) {
            icon = val;
        } else if (std.mem.eql(u8, key, "NoDisplay")) {
            no_display = std.mem.eql(u8, val, "true");
        } else if (std.mem.eql(u8, key, "MimeType")) {
            var it = std.mem.tokenizeScalar(u8, val, ';');
            while (it.next()) |mime| {
                if (std.mem.trim(u8, mime, " \t").len > 0) mime_count += 1;
            }
        }
    }

    if (!found_header) return error.MissingHeader;
    const t = entry_type orelse return error.MissingType;
    if (!std.mem.eql(u8, t, "Application")) return error.InvalidType;
    const n = name orelse return error.MissingName;
    if (n.len == 0) return error.MissingName;
    const e = exec orelse return error.MissingExec;
    if (e.len == 0) return error.MissingExec;

    return .{
        .entry_type = t,
        .name = n,
        .exec = e,
        .comment = comment,
        .icon = icon,
        .mime_type_count = mime_count,
        .no_display = no_display,
    };
}

pub const PlistRenderError = error{
    EmptyVersion,
    OutOfMemory,
};

pub fn renderInfoPlist(
    allocator: std.mem.Allocator,
    template: []const u8,
    version: []const u8,
) PlistRenderError![]u8 {
    if (version.len == 0) return error.EmptyVersion;

    const token = "@PACKAGE_VERSION@";
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var cursor: usize = 0;
    while (cursor < template.len) {
        if (std.mem.indexOfPos(u8, template, cursor, token)) |pos| {
            try out.appendSlice(allocator, template[cursor..pos]);
            try out.appendSlice(allocator, version);
            cursor = pos + token.len;
        } else {
            try out.appendSlice(allocator, template[cursor..]);
            break;
        }
    }
    return try out.toOwnedSlice(allocator);
}

pub const PlistValidationError = error{
    EmptyInput,
    MissingXmlDeclaration,
    MissingDoctype,
    MissingPlistRoot,
    UnclosedPlistRoot,
    MissingDict,
    UnclosedDict,
    UnresolvedPlaceholder,
    MissingRequiredKey,
    UnbalancedKeyValue,
};

pub const PlistSummary = struct {
    bundle_executable: []const u8,
    bundle_identifier: []const u8,
    bundle_name: []const u8,
    short_version: []const u8,
    bundle_version: []const u8,
    principal_class: []const u8,
    ls_ui_element: ?[]const u8,
};

fn extractTagText(slice: []const u8, open_tag: []const u8, close_tag: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, slice, open_tag)) return null;
    if (!std.mem.endsWith(u8, slice, close_tag)) return null;
    if (slice.len < open_tag.len + close_tag.len) return null;
    return slice[open_tag.len .. slice.len - close_tag.len];
}

pub fn validateInfoPlist(xml: []const u8) PlistValidationError!PlistSummary {
    const trimmed = std.mem.trim(u8, xml, " \t\r\n");
    if (trimmed.len == 0) return error.EmptyInput;
    if (std.mem.indexOf(u8, trimmed, "<?xml ") == null) return error.MissingXmlDeclaration;
    if (std.mem.indexOf(u8, trimmed, "<!DOCTYPE plist ") == null) return error.MissingDoctype;
    if (std.mem.indexOf(u8, trimmed, "<plist ") == null) return error.MissingPlistRoot;
    if (std.mem.indexOf(u8, trimmed, "</plist>") == null) return error.UnclosedPlistRoot;
    if (std.mem.indexOf(u8, trimmed, "@PACKAGE_VERSION@") != null) return error.UnresolvedPlaceholder;

    const dict_open = std.mem.indexOf(u8, trimmed, "<dict>") orelse return error.MissingDict;
    const dict_close = std.mem.indexOf(u8, trimmed, "</dict>") orelse return error.UnclosedDict;
    if (dict_close <= dict_open) return error.UnclosedDict;

    const dict_body = trimmed[dict_open + "<dict>".len .. dict_close];

    var bundle_executable: ?[]const u8 = null;
    var bundle_identifier: ?[]const u8 = null;
    var bundle_name: ?[]const u8 = null;
    var short_version: ?[]const u8 = null;
    var bundle_version: ?[]const u8 = null;
    var principal_class: ?[]const u8 = null;
    var ls_ui_element: ?[]const u8 = null;

    var pending_key: ?[]const u8 = null;
    var lines = std.mem.splitScalar(u8, dict_body, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0) continue;

        if (extractTagText(line, "<key>", "</key>")) |k| {
            if (pending_key != null) return error.UnbalancedKeyValue;
            pending_key = k;
            continue;
        }

        const k = pending_key orelse return error.UnbalancedKeyValue;
        pending_key = null;

        if (extractTagText(line, "<string>", "</string>")) |val| {
            if (std.mem.eql(u8, k, "CFBundleExecutable")) {
                bundle_executable = val;
            } else if (std.mem.eql(u8, k, "CFBundleIdentifier")) {
                bundle_identifier = val;
            } else if (std.mem.eql(u8, k, "CFBundleName")) {
                bundle_name = val;
            } else if (std.mem.eql(u8, k, "CFBundleShortVersionString")) {
                short_version = val;
            } else if (std.mem.eql(u8, k, "CFBundleVersion")) {
                bundle_version = val;
            } else if (std.mem.eql(u8, k, "NSPrincipalClass")) {
                principal_class = val;
            } else if (std.mem.eql(u8, k, "LSUIElement")) {
                ls_ui_element = val;
            }
        } else if (std.mem.eql(u8, line, "<true/>") or std.mem.eql(u8, line, "<false/>")) {
            // Valid boolean plist value.
        } else {
            return error.UnbalancedKeyValue;
        }
    }

    if (pending_key != null) return error.UnbalancedKeyValue;

    const exe = bundle_executable orelse return error.MissingRequiredKey;
    const id = bundle_identifier orelse return error.MissingRequiredKey;
    const bname = bundle_name orelse return error.MissingRequiredKey;
    const sver = short_version orelse return error.MissingRequiredKey;
    const bver = bundle_version orelse return error.MissingRequiredKey;
    const pclass = principal_class orelse return error.MissingRequiredKey;

    if (exe.len == 0 or id.len == 0 or bname.len == 0 or sver.len == 0 or bver.len == 0 or pclass.len == 0) {
        return error.MissingRequiredKey;
    }

    return .{
        .bundle_executable = exe,
        .bundle_identifier = id,
        .bundle_name = bname,
        .short_version = sver,
        .bundle_version = bver,
        .principal_class = pclass,
        .ls_ui_element = ls_ui_element,
    };
}

// ============================================================================
// Unit Tests
// ============================================================================

test "embedded vodka.desktop passes XDG Desktop Entry validation" {
    const summary = try validateDesktopEntry(DEFAULT_DESKTOP_ENTRY);
    try std.testing.expectEqualStrings("Application", summary.entry_type);
    try std.testing.expectEqualStrings("Vodka Windows Program Loader", summary.name);
    try std.testing.expectEqualStrings("vodka start /unix %f", summary.exec);
    try std.testing.expectEqualStrings("Run Windows executables natively via Vodka", summary.comment.?);
    try std.testing.expectEqualStrings("vodka", summary.icon.?);
    try std.testing.expectEqual(@as(usize, 5), summary.mime_type_count);
    try std.testing.expect(summary.no_display);
}

test "validateDesktopEntry rejects malformed desktop files" {
    try std.testing.expectError(error.EmptyInput, validateDesktopEntry("   \n\t  "));
    try std.testing.expectError(error.MissingHeader, validateDesktopEntry("Type=Application\nName=Vodka\nExec=vodka\n"));
    try std.testing.expectError(error.InvalidType, validateDesktopEntry("[Desktop Entry]\nType=Link\nName=Vodka\nExec=vodka\n"));
    try std.testing.expectError(error.MissingExec, validateDesktopEntry("[Desktop Entry]\nType=Application\nName=Vodka\n"));
    try std.testing.expectError(error.DuplicateKey, validateDesktopEntry("[Desktop Entry]\nType=Application\nName=Vodka\nName=Again\nExec=vodka\n"));
}

test "embedded vodka_info.plist.in renders and validates cleanly" {
    const allocator = std.testing.allocator;

    // Unrendered template must fail validation due to unresolved @PACKAGE_VERSION@.
    try std.testing.expectError(error.UnresolvedPlaceholder, validateInfoPlist(DEFAULT_INFO_PLIST_TEMPLATE));

    // Render with concrete version and verify every required key.
    const rendered = try renderInfoPlist(allocator, DEFAULT_INFO_PLIST_TEMPLATE, "1.0.0");
    defer allocator.free(rendered);

    const summary = try validateInfoPlist(rendered);
    try std.testing.expectEqualStrings("vodka", summary.bundle_executable);
    try std.testing.expectEqualStrings("com.buntatoes.vodka", summary.bundle_identifier);
    try std.testing.expectEqualStrings("Vodka", summary.bundle_name);
    try std.testing.expectEqualStrings("1.0.0", summary.short_version);
    try std.testing.expectEqualStrings("1.0.0", summary.bundle_version);
    try std.testing.expectEqualStrings("VodkaApplication", summary.principal_class);
    try std.testing.expectEqualStrings("1", summary.ls_ui_element.?);
}

test "renderInfoPlist and validateInfoPlist reject invalid inputs" {
    const allocator = std.testing.allocator;
    try std.testing.expectError(error.EmptyVersion, renderInfoPlist(allocator, DEFAULT_INFO_PLIST_TEMPLATE, ""));
    try std.testing.expectError(error.EmptyInput, validateInfoPlist(""));
    try std.testing.expectError(error.MissingXmlDeclaration, validateInfoPlist("<plist><dict></dict></plist>"));
    try std.testing.expectError(
        error.MissingRequiredKey,
        validateInfoPlist(
            \\<?xml version="1.0" encoding="UTF-8"?>
            \\<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            \\<plist version="1.0">
            \\<dict>
            \\  <key>CFBundleExecutable</key>
            \\  <string>vodka</string>
            \\</dict>
            \\</plist>
        ),
    );
}
