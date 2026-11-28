// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Windows Resource Compiler (`vodka-rc`) - Win32 32-bit `.res` binary serializer.
// Emits standard Microsoft 32-bit `.res` files starting with the 32-byte empty sentinel
// header followed by 4-byte-aligned RESOURCEHEADER + payload records for RT_STRING,
// RT_VERSION (VS_VERSIONINFO + VS_FIXEDFILEINFO + StringFileInfo + VarFileInfo),
// RT_DIALOG (DLGTEMPLATE & DLGTEMPLATEEX), RT_MENU (MENU & MENUEX), RT_ACCELERATOR,
// RT_RCDATA, RT_MANIFEST, RT_ICON, RT_BITMAP, RT_CURSOR, and custom resources.

const std = @import("std");
const ast = @import("ast.zig");
const preproc = @import("preproc.zig");

pub const WriteOptions = struct {
    base_dir: ?[]const u8 = null,
    include_paths: []const []const u8 = &.{},
    virtual_files: []const preproc.VirtualFile = &.{},
};

pub const WriteError = error{
    OutOfMemory,
    AssetNotFound,
};

/// Exact 32-byte Win32 32-bit `.res` empty sentinel header.
pub const RES_SENTINEL_HEADER = [32]u8{
    0x00, 0x00, 0x00, 0x00, // DataSize = 0
    0x20, 0x00, 0x00, 0x00, // HeaderSize = 32
    0xFF, 0xFF, 0x00, 0x00, // TYPE = 0xFFFF, 0x0000
    0xFF, 0xFF, 0x00, 0x00, // NAME = 0xFFFF, 0x0000
    0x00, 0x00, 0x00, 0x00, // DataVersion = 0
    0x00, 0x00, // MemoryFlags = 0
    0x00, 0x00, // LanguageId = 0
    0x00, 0x00, 0x00, 0x00, // Version = 0
    0x00, 0x00, 0x00, 0x00, // Characteristics = 0
};

fn putU16(allocator: std.mem.Allocator, out: *std.ArrayList(u8), v: u16) !void {
    var b: [2]u8 = undefined;
    std.mem.writeInt(u16, &b, v, .little);
    try out.appendSlice(allocator, &b);
}

fn putI16(allocator: std.mem.Allocator, out: *std.ArrayList(u8), v: i16) !void {
    var b: [2]u8 = undefined;
    std.mem.writeInt(i16, &b, v, .little);
    try out.appendSlice(allocator, &b);
}

fn putU32(allocator: std.mem.Allocator, out: *std.ArrayList(u8), v: u32) !void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, v, .little);
    try out.appendSlice(allocator, &b);
}

fn pad4(allocator: std.mem.Allocator, out: *std.ArrayList(u8)) !void {
    const rem = out.items.len & 3;
    if (rem != 0) {
        const pad = 4 - rem;
        for (0..pad) |_| try out.append(allocator, 0);
    }
}

/// Convert UTF-8 string to UTF-16LE code units and append to `out`. Returns number of UTF-16 code units written.
fn appendUtf16Le(allocator: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8, uppercase: bool) !u16 {
    var units: u16 = 0;
    var i: usize = 0;
    while (i < s.len) {
        const len = std.unicode.utf8ByteSequenceLength(s[i]) catch 1;
        const cp: u21 = if (i + len <= s.len)
            (std.unicode.utf8Decode(s[i .. i + len]) catch s[i])
        else
            s[i];
        i += if (i + len <= s.len) len else 1;

        const out_cp: u21 = if (uppercase and cp < 128) std.ascii.toUpper(@intCast(cp)) else cp;
        if (out_cp <= 0xFFFF) {
            try putU16(allocator, out, @intCast(out_cp));
            units += 1;
        } else {
            const adj = out_cp - 0x10000;
            const high: u16 = @intCast(0xD800 + (adj >> 10));
            const low: u16 = @intCast(0xDC00 + (adj & 0x3FF));
            try putU16(allocator, out, high);
            try putU16(allocator, out, low);
            units += 2;
        }
    }
    return units;
}

/// Append null-terminated UTF-16LE string. Returns number of UTF-16 code units INCLUDING NUL terminator.
fn appendUtf16LeZ(allocator: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8, uppercase: bool) !u16 {
    const units = try appendUtf16Le(allocator, out, s, uppercase);
    try putU16(allocator, out, 0);
    return units + 1;
}

fn appendNameOrId(allocator: std.mem.Allocator, out: *std.ArrayList(u8), nid: ast.ResourceNameOrId, uppercase: bool) !void {
    switch (nid) {
        .id => |id| {
            try putU16(allocator, out, 0xFFFF);
            try putU16(allocator, out, id);
        },
        .name => |n| {
            _ = try appendUtf16LeZ(allocator, out, n, uppercase);
        },
    }
}

/// Append a 4-byte-aligned Win32 RESOURCEHEADER + payload + trailing 4-byte padding.
pub fn writeResourceRecord(
    allocator: std.mem.Allocator,
    out: *std.ArrayList(u8),
    res_type: ast.ResourceNameOrId,
    res_name: ast.ResourceNameOrId,
    mem_flags: u16,
    lang_id: u16,
    payload: []const u8,
) !void {
    try pad4(allocator, out);

    var hdr: std.ArrayList(u8) = .empty;
    defer hdr.deinit(allocator);

    // Reserve DataSize (u32) + HeaderSize (u32)
    try putU32(allocator, &hdr, @intCast(payload.len));
    try putU32(allocator, &hdr, 0); // patched below
    try appendNameOrId(allocator, &hdr, res_type, true);
    try appendNameOrId(allocator, &hdr, res_name, true);
    // Win32 .res spec: align before DataVersion to 4-byte boundary.
    try pad4(allocator, &hdr);
    try putU32(allocator, &hdr, 0); // DataVersion
    try putU16(allocator, &hdr, mem_flags);
    try putU16(allocator, &hdr, lang_id);
    try putU32(allocator, &hdr, 0); // Version
    try putU32(allocator, &hdr, 0); // Characteristics

    std.mem.writeInt(u32, hdr.items[4..8], @intCast(hdr.items.len), .little);

    try out.appendSlice(allocator, hdr.items);
    try out.appendSlice(allocator, payload);
    try pad4(allocator, out);
}

// ---- RT_STRING (type 6) ----

const StringBundleKey = struct {
    lang_word: u16,
    block_id: u16,
};

const StringBundle = struct {
    lang_word: u16,
    block_id: u16,
    mem_flags: u16,
    slots: [16]?[]const u8 = @splat(null),
};

fn serializeStringTables(
    allocator: std.mem.Allocator,
    out: *std.ArrayList(u8),
    resources: []const ast.Resource,
) !void {
    var bundles: std.ArrayList(StringBundle) = .empty;
    defer bundles.deinit(allocator);

    for (resources) |res| {
        if (res != .string_table) continue;
        const st = res.string_table;
        const lang_word = st.language.toWord();
        for (st.entries) |entry| {
            const block_id: u16 = @intCast((entry.id / 16) + 1);
            const slot: usize = @intCast(entry.id % 16);

            var found_idx: ?usize = null;
            for (bundles.items, 0..) |b, idx| {
                if (b.lang_word == lang_word and b.block_id == block_id) {
                    found_idx = idx;
                    break;
                }
            }
            if (found_idx) |idx| {
                bundles.items[idx].slots[slot] = entry.text;
            } else {
                var nb = StringBundle{
                    .lang_word = lang_word,
                    .block_id = block_id,
                    .mem_flags = st.mem_flags,
                };
                nb.slots[slot] = entry.text;
                try bundles.append(allocator, nb);
            }
        }
    }

    // Sort bundles deterministically by (lang_word, block_id).
    std.mem.sort(StringBundle, bundles.items, {}, struct {
        fn lessThan(_: void, a: StringBundle, b: StringBundle) bool {
            if (a.lang_word != b.lang_word) return a.lang_word < b.lang_word;
            return a.block_id < b.block_id;
        }
    }.lessThan);

    for (bundles.items) |bundle| {
        var payload: std.ArrayList(u8) = .empty;
        defer payload.deinit(allocator);

        for (bundle.slots) |maybe_text| {
            if (maybe_text) |txt| {
                var utf16_tmp: std.ArrayList(u8) = .empty;
                defer utf16_tmp.deinit(allocator);
                const count = try appendUtf16Le(allocator, &utf16_tmp, txt, false);
                try putU16(allocator, &payload, count);
                try payload.appendSlice(allocator, utf16_tmp.items);
            } else {
                try putU16(allocator, &payload, 0);
            }
        }

        try writeResourceRecord(
            allocator,
            out,
            .{ .id = ast.ResourceTypeId.RT_STRING },
            .{ .id = bundle.block_id },
            bundle.mem_flags,
            bundle.lang_word,
            payload.items,
        );
    }
}

// ---- RT_VERSION (type 16) ----

pub fn serializeVersionInfoPayload(allocator: std.mem.Allocator, vi: ast.VersionInfo) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);

    // Root VS_VERSIONINFO node
    const root_start = buf.items.len;
    try putU16(allocator, &buf, 0); // wLength (patched at end)
    try putU16(allocator, &buf, 52); // wValueLength = sizeof(VS_FIXEDFILEINFO)
    try putU16(allocator, &buf, 0); // wType = 0 (binary)
    _ = try appendUtf16LeZ(allocator, &buf, "VS_VERSION_INFO", false);
    try pad4(allocator, &buf);

    // VS_FIXEDFILEINFO (52 bytes)
    try putU32(allocator, &buf, 0xFEEF04BD); // dwSignature
    try putU32(allocator, &buf, 0x00010000); // dwStrucVersion
    try putU32(allocator, &buf, (@as(u32, vi.file_version[0]) << 16) | vi.file_version[1]);
    try putU32(allocator, &buf, (@as(u32, vi.file_version[2]) << 16) | vi.file_version[3]);
    try putU32(allocator, &buf, (@as(u32, vi.product_version[0]) << 16) | vi.product_version[1]);
    try putU32(allocator, &buf, (@as(u32, vi.product_version[2]) << 16) | vi.product_version[3]);
    try putU32(allocator, &buf, vi.file_flags_mask);
    try putU32(allocator, &buf, vi.file_flags);
    try putU32(allocator, &buf, vi.file_os);
    try putU32(allocator, &buf, vi.file_type);
    try putU32(allocator, &buf, vi.file_subtype);
    try putU32(allocator, &buf, 0); // dwFileDateMS
    try putU32(allocator, &buf, 0); // dwFileDateLS

    // Child 1: StringFileInfo
    if (vi.string_tables.len > 0) {
        try pad4(allocator, &buf);
        const sfi_start = buf.items.len;
        try putU16(allocator, &buf, 0); // wLength (patched)
        try putU16(allocator, &buf, 0); // wValueLength = 0
        try putU16(allocator, &buf, 1); // wType = 1 (text)
        _ = try appendUtf16LeZ(allocator, &buf, "StringFileInfo", false);

        for (vi.string_tables) |st| {
            try pad4(allocator, &buf);
            const st_start = buf.items.len;
            try putU16(allocator, &buf, 0); // wLength (patched)
            try putU16(allocator, &buf, 0); // wValueLength = 0
            try putU16(allocator, &buf, 1); // wType = 1 (text)
            _ = try appendUtf16LeZ(allocator, &buf, st.lang_charset, false);

            for (st.entries) |entry| {
                try pad4(allocator, &buf);
                const str_start = buf.items.len;
                try putU16(allocator, &buf, 0); // wLength (patched)
                try putU16(allocator, &buf, 0); // wValueLength (patched with UTF-16 code units incl NUL)
                try putU16(allocator, &buf, 1); // wType = 1 (text)
                _ = try appendUtf16LeZ(allocator, &buf, entry.key, false);
                try pad4(allocator, &buf);
                const val_units = try appendUtf16LeZ(allocator, &buf, entry.value, false);
                const str_len: u16 = @intCast(buf.items.len - str_start);
                std.mem.writeInt(u16, buf.items[str_start..][0..2], str_len, .little);
                std.mem.writeInt(u16, buf.items[str_start + 2 ..][0..2], val_units, .little);
            }

            const st_len: u16 = @intCast(buf.items.len - st_start);
            std.mem.writeInt(u16, buf.items[st_start..][0..2], st_len, .little);
        }

        const sfi_len: u16 = @intCast(buf.items.len - sfi_start);
        std.mem.writeInt(u16, buf.items[sfi_start..][0..2], sfi_len, .little);
    }

    // Child 2: VarFileInfo
    if (vi.var_entries.len > 0) {
        try pad4(allocator, &buf);
        const vfi_start = buf.items.len;
        try putU16(allocator, &buf, 0); // wLength (patched)
        try putU16(allocator, &buf, 0); // wValueLength = 0
        try putU16(allocator, &buf, 1); // wType = 1 (text)
        _ = try appendUtf16LeZ(allocator, &buf, "VarFileInfo", false);

        for (vi.var_entries) |ve| {
            try pad4(allocator, &buf);
            const var_start = buf.items.len;
            const val_bytes: u16 = @intCast(ve.values.len * 2);
            try putU16(allocator, &buf, 0); // wLength (patched)
            try putU16(allocator, &buf, val_bytes); // wValueLength in bytes
            try putU16(allocator, &buf, 0); // wType = 0 (binary)
            _ = try appendUtf16LeZ(allocator, &buf, ve.key, false);
            try pad4(allocator, &buf);
            for (ve.values) |w| try putU16(allocator, &buf, w);
            const var_len: u16 = @intCast(buf.items.len - var_start);
            std.mem.writeInt(u16, buf.items[var_start..][0..2], var_len, .little);
        }

        const vfi_len: u16 = @intCast(buf.items.len - vfi_start);
        std.mem.writeInt(u16, buf.items[vfi_start..][0..2], vfi_len, .little);
    }

    const root_len: u16 = @intCast(buf.items.len - root_start);
    std.mem.writeInt(u16, buf.items[root_start..][0..2], root_len, .little);

    return try buf.toOwnedSlice(allocator);
}

// ---- RT_DIALOG (type 5) ----

fn appendDialogOptNameOrId(allocator: std.mem.Allocator, out: *std.ArrayList(u8), opt: ?ast.ResourceNameOrId) !void {
    if (opt) |nid| {
        try appendNameOrId(allocator, out, nid, false);
    } else {
        try putU16(allocator, out, 0x0000);
    }
}

pub fn serializeDialogPayload(allocator: std.mem.Allocator, dlg: ast.Dialog) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);

    const style = if (dlg.font != null) (dlg.style | 0x0040) else dlg.style;

    if (dlg.is_ex) {
        // DLGTEMPLATEEX
        try putU16(allocator, &buf, 1); // dlgVer
        try putU16(allocator, &buf, 0xFFFF); // signature
        try putU32(allocator, &buf, dlg.help_id);
        try putU32(allocator, &buf, dlg.ex_style);
        try putU32(allocator, &buf, style);
        try putU16(allocator, &buf, @intCast(dlg.controls.len));
        try putI16(allocator, &buf, dlg.x);
        try putI16(allocator, &buf, dlg.y);
        try putI16(allocator, &buf, dlg.cx);
        try putI16(allocator, &buf, dlg.cy);

        try appendDialogOptNameOrId(allocator, &buf, dlg.menu);
        try appendDialogOptNameOrId(allocator, &buf, dlg.class);
        if (dlg.caption) |cap| {
            _ = try appendUtf16LeZ(allocator, &buf, cap, false);
        } else {
            try putU16(allocator, &buf, 0);
        }

        if (dlg.font) |font| {
            try putU16(allocator, &buf, font.point_size);
            try putU16(allocator, &buf, font.weight);
            try buf.append(allocator, if (font.italic) 1 else 0);
            try buf.append(allocator, font.charset);
            _ = try appendUtf16LeZ(allocator, &buf, font.face_name, false);
        }

        for (dlg.controls) |ctrl| {
            try pad4(allocator, &buf);
            // DLGITEMTEMPLATEEX
            try putU32(allocator, &buf, ctrl.help_id);
            try putU32(allocator, &buf, ctrl.ex_style);
            try putU32(allocator, &buf, ctrl.style);
            try putI16(allocator, &buf, ctrl.x);
            try putI16(allocator, &buf, ctrl.y);
            try putI16(allocator, &buf, ctrl.cx);
            try putI16(allocator, &buf, ctrl.cy);
            try putU32(allocator, &buf, ctrl.id);
            try appendNameOrId(allocator, &buf, ctrl.class, false);
            try appendNameOrId(allocator, &buf, ctrl.text, false);
            try putU16(allocator, &buf, 0); // extraCount
        }
    } else {
        // DLGTEMPLATE
        try putU32(allocator, &buf, style);
        try putU32(allocator, &buf, dlg.ex_style);
        try putU16(allocator, &buf, @intCast(dlg.controls.len));
        try putI16(allocator, &buf, dlg.x);
        try putI16(allocator, &buf, dlg.y);
        try putI16(allocator, &buf, dlg.cx);
        try putI16(allocator, &buf, dlg.cy);

        try appendDialogOptNameOrId(allocator, &buf, dlg.menu);
        try appendDialogOptNameOrId(allocator, &buf, dlg.class);
        if (dlg.caption) |cap| {
            _ = try appendUtf16LeZ(allocator, &buf, cap, false);
        } else {
            try putU16(allocator, &buf, 0);
        }

        if (dlg.font) |font| {
            try putU16(allocator, &buf, font.point_size);
            _ = try appendUtf16LeZ(allocator, &buf, font.face_name, false);
        }

        for (dlg.controls) |ctrl| {
            try pad4(allocator, &buf);
            // DLGITEMTEMPLATE
            try putU32(allocator, &buf, ctrl.style);
            try putU32(allocator, &buf, ctrl.ex_style);
            try putI16(allocator, &buf, ctrl.x);
            try putI16(allocator, &buf, ctrl.y);
            try putI16(allocator, &buf, ctrl.cx);
            try putI16(allocator, &buf, ctrl.cy);
            try putU16(allocator, &buf, @truncate(ctrl.id));
            try appendNameOrId(allocator, &buf, ctrl.class, false);
            try appendNameOrId(allocator, &buf, ctrl.text, false);
            try putU16(allocator, &buf, 0); // creationDataSize
        }
    }

    return try buf.toOwnedSlice(allocator);
}

// ---- RT_MENU (type 4) ----

fn writeMenuItemsStd(allocator: std.mem.Allocator, buf: *std.ArrayList(u8), items: []const ast.MenuItem) !void {
    for (items, 0..) |item, idx| {
        const is_last = (idx + 1 == items.len);
        const end_flag: u16 = if (is_last) ast.MenuFlags.END else 0;
        switch (item.kind) {
            .popup => {
                // POPUPMENUITEM: fItemFlags (with MF_POPUP), szText, children
                try putU16(allocator, buf, item.flags | ast.MenuFlags.POPUP | end_flag);
                _ = try appendUtf16LeZ(allocator, buf, item.text, false);
                try writeMenuItemsStd(allocator, buf, item.children);
            },
            .separator => {
                // NORMALMENUITEM separator: fItemFlags, wMenuID = 0, szText = ""
                try putU16(allocator, buf, item.flags | end_flag);
                try putU16(allocator, buf, 0);
                try putU16(allocator, buf, 0);
            },
            .item => {
                // NORMALMENUITEM: fItemFlags, wMenuID, szText
                try putU16(allocator, buf, item.flags | end_flag);
                try putU16(allocator, buf, @truncate(item.id));
                _ = try appendUtf16LeZ(allocator, buf, item.text, false);
            },
        }
    }
}

fn writeMenuItemsEx(allocator: std.mem.Allocator, buf: *std.ArrayList(u8), items: []const ast.MenuItem) !void {
    for (items, 0..) |item, idx| {
        try pad4(allocator, buf);
        const is_last = (idx + 1 == items.len);
        const is_popup = (item.kind == .popup);
        var res_info: u16 = 0;
        if (is_popup) res_info |= 0x0001;
        if (is_last) res_info |= 0x0080;

        try putU32(allocator, buf, item.ex_type);
        try putU32(allocator, buf, item.ex_state);
        try putU32(allocator, buf, item.id);
        try putU16(allocator, buf, res_info);
        _ = try appendUtf16LeZ(allocator, buf, item.text, false);
        try pad4(allocator, buf);

        if (is_popup) {
            try putU32(allocator, buf, item.help_id);
            try writeMenuItemsEx(allocator, buf, item.children);
        }
    }
}

pub fn serializeMenuPayload(allocator: std.mem.Allocator, menu: ast.Menu) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);

    if (menu.is_ex) {
        // MENUEX_TEMPLATE_HEADER
        try putU16(allocator, &buf, 1); // wVersion
        try putU16(allocator, &buf, 4); // wOffset
        try putU32(allocator, &buf, menu.help_id);
        try writeMenuItemsEx(allocator, &buf, menu.items);
    } else {
        // MENUHEADER
        try putU16(allocator, &buf, 0); // wVersion
        try putU16(allocator, &buf, 0); // cbHeaderSize
        try writeMenuItemsStd(allocator, &buf, menu.items);
    }

    return try buf.toOwnedSlice(allocator);
}

// ---- RT_ACCELERATOR (type 9) ----

pub fn serializeAcceleratorsPayload(allocator: std.mem.Allocator, acc: ast.Accelerators) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);

    for (acc.entries, 0..) |entry, idx| {
        const is_last = (idx + 1 == acc.entries.len);
        const flags: u16 = entry.flags | (if (is_last) ast.AccelFlags.LAST else 0);
        try putU16(allocator, &buf, flags);
        try putU16(allocator, &buf, entry.key);
        try putU16(allocator, &buf, entry.id);
        try putU16(allocator, &buf, 0); // padding
    }

    return try buf.toOwnedSlice(allocator);
}

// ---- Binary Assets (RT_ICON, RT_BITMAP, RT_CURSOR, RT_MANIFEST, RT_RCDATA, RT_HTML) ----

fn loadAssetBytes(allocator: std.mem.Allocator, asset: ast.BinaryAsset, options: WriteOptions) WriteError![]u8 {
    if (asset.inline_data) |inline_bytes| {
        return try allocator.dupe(u8, inline_bytes);
    }
    const path = asset.file_path orelse return error.AssetNotFound;

    for (options.virtual_files) |vf| {
        if (std.mem.eql(u8, vf.path, path)) {
            return try allocator.dupe(u8, vf.content);
        }
    }
    if (options.base_dir) |bd| {
        const joined = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ bd, path });
        defer allocator.free(joined);
        for (options.virtual_files) |vf| {
            if (std.mem.eql(u8, vf.path, joined)) {
                return try allocator.dupe(u8, vf.content);
            }
        }
        if (try preproc.readFileOptional(allocator, joined)) |content| return content;
    }
    for (options.include_paths) |ip| {
        const joined = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ ip, path });
        defer allocator.free(joined);
        if (try preproc.readFileOptional(allocator, joined)) |content| return content;
    }
    if (try preproc.readFileOptional(allocator, path)) |content| return content;
    return error.AssetNotFound;
}

/// Serialize a parsed `ResourceScript` into a complete Win32 32-bit `.res` byte buffer.
pub fn writeRes(
    allocator: std.mem.Allocator,
    script: ast.ResourceScript,
    options: WriteOptions,
) WriteError![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    // 1. Emit mandatory 32-byte Win32 `.res` sentinel header.
    try out.appendSlice(allocator, &RES_SENTINEL_HEADER);

    // 2. Pack all STRINGTABLE entries into 16-entry RT_STRING bundles.
    try serializeStringTables(allocator, &out, script.resources);

    // 3. Emit all other resources in script order.
    for (script.resources) |res| {
        switch (res) {
            .string_table => {}, // already emitted in step 2
            .version_info => |vi| {
                const payload = try serializeVersionInfoPayload(allocator, vi);
                defer allocator.free(payload);
                try writeResourceRecord(
                    allocator,
                    &out,
                    .{ .id = ast.ResourceTypeId.RT_VERSION },
                    vi.name,
                    vi.mem_flags,
                    vi.language.toWord(),
                    payload,
                );
            },
            .dialog => |dlg| {
                const payload = try serializeDialogPayload(allocator, dlg);
                defer allocator.free(payload);
                try writeResourceRecord(
                    allocator,
                    &out,
                    .{ .id = ast.ResourceTypeId.RT_DIALOG },
                    dlg.name,
                    dlg.mem_flags,
                    dlg.language.toWord(),
                    payload,
                );
            },
            .menu => |menu| {
                const payload = try serializeMenuPayload(allocator, menu);
                defer allocator.free(payload);
                try writeResourceRecord(
                    allocator,
                    &out,
                    .{ .id = ast.ResourceTypeId.RT_MENU },
                    menu.name,
                    menu.mem_flags,
                    menu.language.toWord(),
                    payload,
                );
            },
            .accelerators => |acc| {
                const payload = try serializeAcceleratorsPayload(allocator, acc);
                defer allocator.free(payload);
                try writeResourceRecord(
                    allocator,
                    &out,
                    .{ .id = ast.ResourceTypeId.RT_ACCELERATOR },
                    acc.name,
                    acc.mem_flags,
                    acc.language.toWord(),
                    payload,
                );
            },
            .raw_data => |raw| {
                try writeResourceRecord(
                    allocator,
                    &out,
                    raw.res_type,
                    raw.name,
                    raw.mem_flags,
                    raw.language.toWord(),
                    raw.data,
                );
            },
            .binary_asset => |asset| {
                const raw_bytes = try loadAssetBytes(allocator, asset, options);
                defer allocator.free(raw_bytes);

                // For RT_BITMAP, strip 14-byte BITMAPFILEHEADER ("BM") if present.
                const payload = if (asset.kind == .bitmap and raw_bytes.len >= 14 and raw_bytes[0] == 'B' and raw_bytes[1] == 'M')
                    raw_bytes[14..]
                else
                    raw_bytes;

                try writeResourceRecord(
                    allocator,
                    &out,
                    .{ .id = asset.resourceTypeId() },
                    asset.name,
                    asset.mem_flags,
                    asset.language.toWord(),
                    payload,
                );
            },
        }
    }

    return try out.toOwnedSlice(allocator);
}
