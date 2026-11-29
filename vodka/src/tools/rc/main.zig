// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Windows Resource Compiler (`vodka-rc`) - CLI entry point & test suite.
// From-scratch Apache-2.0 Zig 0.17.1 compiler translating Win32 `.rc` scripts
// into binary 32-bit `.res` resource object files.
// For Karl! Packing every icon, dialog, and stringtable straight into Molly's .res hold.

const std = @import("std");

pub const preproc = @import("preproc.zig");
pub const lexer = @import("lexer.zig");
pub const ast = @import("ast.zig");
pub const parser = @import("parser.zig");
pub const res_writer = @import("res_writer.zig");

const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

pub const CompileOptions = struct {
    include_paths: []const []const u8 = &.{},
    defines: []const preproc.DefineInit = &.{},
    undefs: []const []const u8 = &.{},
    current_dir: ?[]const u8 = null,
    virtual_files: []const preproc.VirtualFile = &.{},
    default_language: ast.LanguageId = .{ .primary = 0x09, .sub = 0x01 },
};

/// Full pipeline: preprocess -> lex -> parse -> serialize `.res`.
pub fn compileRc(allocator: std.mem.Allocator, source: []const u8, options: CompileOptions) ![]u8 {
    var pp = try preproc.preprocess(allocator, source, .{
        .include_paths = options.include_paths,
        .defines = options.defines,
        .undefs = options.undefs,
        .current_dir = options.current_dir,
        .virtual_files = options.virtual_files,
    });
    defer pp.deinit(allocator);

    var toks = try lexer.tokenize(allocator, pp.output);
    defer toks.deinit(allocator);

    var script = try parser.parse(allocator, toks.tokens, .{
        .default_language = options.default_language,
    });
    defer script.deinit(allocator);

    return try res_writer.writeRes(allocator, script, .{
        .base_dir = options.current_dir,
        .include_paths = options.include_paths,
        .virtual_files = options.virtual_files,
    });
}

fn writeFd(fd: c_int, s: []const u8) void {
    var off: usize = 0;
    while (off < s.len) {
        const n = write(fd, s.ptr + off, s.len - off);
        if (n <= 0) break;
        off += @intCast(n);
    }
}

fn printHelp(fd: c_int) void {
    writeFd(fd,
        \\Usage: vodka-rc [options] <input.rc>
        \\Options:
        \\  -o <file>           Output .res file path
        \\  -I <dir>            Add include search directory
        \\  -D <name[=val]>     Define preprocessor macro
        \\  -U <name>           Undefine preprocessor macro
        \\  --language <id>     Default language ID (hex or decimal, e.g. 0x0409)
        \\  -v, --version       Print version information
        \\  -h, --help          Show this help text
        \\
    );
}

fn parseDefineArg(arg: []const u8) preproc.DefineInit {
    if (std.mem.indexOfScalar(u8, arg, '=')) |eq| {
        return .{ .name = arg[0..eq], .value = arg[eq + 1 ..] };
    }
    return .{ .name = arg, .value = "1" };
}

fn deriveDefaultOutPath(allocator: std.mem.Allocator, in_path: []const u8) ![]u8 {
    if (std.mem.endsWith(u8, in_path, ".rc") or std.mem.endsWith(u8, in_path, ".RC")) {
        return try std.fmt.allocPrint(allocator, "{s}.res", .{in_path[0 .. in_path.len - 3]});
    }
    return try std.fmt.allocPrint(allocator, "{s}.res", .{in_path});
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const args = init.minimal.args.vector;

    var out_path: ?[]const u8 = null;
    var in_path: ?[]const u8 = null;
    var default_lang = ast.LanguageId{ .primary = 0x09, .sub = 0x01 };

    var inc_paths: std.ArrayList([]const u8) = .empty;
    defer inc_paths.deinit(allocator);
    var defines: std.ArrayList(preproc.DefineInit) = .empty;
    defer defines.deinit(allocator);
    var undefs: std.ArrayList([]const u8) = .empty;
    defer undefs.deinit(allocator);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = std.mem.span(args[i]);
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            printHelp(1);
            return 0;
        } else if (std.mem.eql(u8, arg, "-v") or std.mem.eql(u8, arg, "--version")) {
            writeFd(1, "vodka-rc 1.0.0\n");
            return 0;
        } else if ((std.mem.eql(u8, arg, "-o") or std.mem.eql(u8, arg, "--output")) and i + 1 < args.len) {
            i += 1;
            out_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "-I") and i + 1 < args.len) {
            i += 1;
            try inc_paths.append(allocator, std.mem.span(args[i]));
        } else if (std.mem.startsWith(u8, arg, "-I") and arg.len > 2) {
            try inc_paths.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-D") and i + 1 < args.len) {
            i += 1;
            try defines.append(allocator, parseDefineArg(std.mem.span(args[i])));
        } else if (std.mem.startsWith(u8, arg, "-D") and arg.len > 2) {
            try defines.append(allocator, parseDefineArg(arg[2..]));
        } else if (std.mem.eql(u8, arg, "-U") and i + 1 < args.len) {
            i += 1;
            try undefs.append(allocator, std.mem.span(args[i]));
        } else if (std.mem.startsWith(u8, arg, "-U") and arg.len > 2) {
            try undefs.append(allocator, arg[2..]);
        } else if ((std.mem.eql(u8, arg, "--language") or std.mem.eql(u8, arg, "-l")) and i + 1 < args.len) {
            i += 1;
            const lstr = std.mem.span(args[i]);
            const lval = std.fmt.parseInt(u16, lstr, 0) catch {
                writeFd(2, "vodka-rc: invalid language id\n");
                return 1;
            };
            default_lang = ast.LanguageId.fromWord(lval);
        } else if (arg.len > 0 and arg[0] != '-') {
            in_path = arg;
        } else {
            writeFd(2, "vodka-rc: unknown option: ");
            writeFd(2, arg);
            writeFd(2, "\n");
            return 1;
        }
    }

    const input_file = in_path orelse {
        printHelp(2);
        return 1;
    };

    const source = (try preproc.readFileOptional(allocator, input_file)) orelse {
        writeFd(2, "vodka-rc: cannot open input file: ");
        writeFd(2, input_file);
        writeFd(2, "\n");
        return 1;
    };
    defer allocator.free(source);

    const cur_dir: ?[]const u8 = if (std.mem.lastIndexOfScalar(u8, input_file, '/')) |idx|
        (if (idx == 0) "/" else input_file[0..idx])
    else
        null;

    const res_bytes = compileRc(allocator, source, .{
        .include_paths = inc_paths.items,
        .defines = defines.items,
        .undefs = undefs.items,
        .current_dir = cur_dir,
        .default_language = default_lang,
    }) catch |err| {
        const msg = std.fmt.allocPrint(allocator, "vodka-rc: compilation failed: {s}\n", .{@errorName(err)}) catch "vodka-rc: compilation failed\n";
        writeFd(2, msg);
        return 1;
    };
    defer allocator.free(res_bytes);

    var owned_out: ?[]u8 = null;
    defer if (owned_out) |p| allocator.free(p);
    const final_out = out_path orelse blk: {
        owned_out = try deriveDefaultOutPath(allocator, input_file);
        break :blk owned_out.?;
    };

    const oz = try allocator.dupeSentinel(u8, final_out, 0);
    defer allocator.free(oz);
    const wfd = open(oz.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(u32, 0o644));
    if (wfd < 0) {
        writeFd(2, "vodka-rc: cannot create output file: ");
        writeFd(2, final_out);
        writeFd(2, "\n");
        return 1;
    }
    defer _ = close(wfd);
    writeFd(wfd, res_bytes);

    return 0;
}

// ============================================================================
// Unit Tests
// ============================================================================

const ParsedResHeader = struct {
    data_size: u32,
    header_size: u32,
    type_id: ?u16,
    name_id: ?u16,
    mem_flags: u16,
    lang_id: u16,
    payload: []const u8,
    next_offset: usize,
};

fn readResRecord(data: []const u8, offset: usize) ParsedResHeader {
    const data_size = std.mem.readInt(u32, data[offset..][0..4], .little);
    const header_size = std.mem.readInt(u32, data[offset + 4 ..][0..4], .little);
    var p = offset + 8;

    var type_id: ?u16 = null;
    if (std.mem.readInt(u16, data[p..][0..2], .little) == 0xFFFF) {
        type_id = std.mem.readInt(u16, data[p + 2 ..][0..2], .little);
        p += 4;
    } else {
        while (std.mem.readInt(u16, data[p..][0..2], .little) != 0) p += 2;
        p += 2;
    }

    var name_id: ?u16 = null;
    if (std.mem.readInt(u16, data[p..][0..2], .little) == 0xFFFF) {
        name_id = std.mem.readInt(u16, data[p + 2 ..][0..2], .little);
        p += 4;
    } else {
        while (std.mem.readInt(u16, data[p..][0..2], .little) != 0) p += 2;
        p += 2;
    }

    // Align p to 4-byte boundary relative to record start
    const rel = p - offset;
    if ((rel & 3) != 0) p += 4 - (rel & 3);

    // DataVersion (4), MemoryFlags (2), LanguageId (2), Version (4), Characteristics (4)
    const mem_flags = std.mem.readInt(u16, data[p + 4 ..][0..2], .little);
    const lang_id = std.mem.readInt(u16, data[p + 6 ..][0..2], .little);

    const payload_start = offset + header_size;
    const payload = data[payload_start .. payload_start + data_size];
    const aligned_data = (data_size + 3) & ~@as(usize, 3);
    return .{
        .data_size = data_size,
        .header_size = header_size,
        .type_id = type_id,
        .name_id = name_id,
        .mem_flags = mem_flags,
        .lang_id = lang_id,
        .payload = payload,
        .next_offset = payload_start + aligned_data,
    };
}

test "preproc: defines, function macros, conditionals, expressions, includes, pragma, comments" {
    const allocator = std.testing.allocator;
    const header_src =
        \\#define IDS_HELLO 100
        \\#define ADD(a, b) ((a) + (b))
        \\#define STR(x) #x
        \\#define JOIN(a, b) a ## b
    ;
    const main_src =
        \\#pragma code_page(65001)
        \\// C++ style comment
        \\/* C style
        \\   multi-line comment */
        \\#include "defs.h"
        \\#define VER 3
        \\#define TEMP 99
        \\#undef TEMP
        \\#if defined(RC_INVOKED) && !defined(TEMP) && ((VER << 2) == 12) && (10 / 2 == 5)
        \\IDS_HELLO ADD(10, \
        \\20) STR(vodka) JOIN(ID_, OK)
        \\#elif VER == 2
        \\WRONG_BRANCH
        \\#else
        \\ALSO_WRONG
        \\#endif
        \\#ifdef TEMP
        \\SHOULD_NOT_APPEAR
        \\#endif
        \\#ifndef MISSING_SYM
        \\PRESENT_LINE
        \\#endif
    ;

    var res = try preproc.preprocess(allocator, main_src, .{
        .virtual_files = &.{.{ .path = "defs.h", .content = header_src }},
    });
    defer res.deinit(allocator);

    try std.testing.expectEqual(@as(u32, 65001), res.code_page);
    try std.testing.expect(std.mem.indexOf(u8, res.output, "100 ((10) + (20)) \"vodka\" ID_OK") != null);
    try std.testing.expect(std.mem.indexOf(u8, res.output, "PRESENT_LINE") != null);
    try std.testing.expect(std.mem.indexOf(u8, res.output, "WRONG_BRANCH") == null);
    try std.testing.expect(std.mem.indexOf(u8, res.output, "SHOULD_NOT_APPEAR") == null);
}

test "lexer: keywords, ints with suffixes, narrow/wide strings with escapes, punctuation" {
    const allocator = std.testing.allocator;
    const src =
        \\STRINGTABLE DISCARDABLE
        \\BEGIN
        \\  0x10U, "Line1\nLine2\t\"Q\"\\x\x41"
        \\  077L, L"Wide""Quote"
        \\END
    ;
    var tl = try lexer.tokenize(allocator, src);
    defer tl.deinit(allocator);

    try std.testing.expectEqual(lexer.TokenKind.kw_stringtable, tl.tokens[0].kind);
    try std.testing.expectEqual(lexer.TokenKind.kw_discardable, tl.tokens[1].kind);
    try std.testing.expectEqual(lexer.TokenKind.kw_begin, tl.tokens[2].kind);
    try std.testing.expectEqual(lexer.TokenKind.int_lit, tl.tokens[3].kind);
    try std.testing.expectEqual(@as(i64, 16), tl.tokens[3].int_val);
    try std.testing.expectEqual(lexer.TokenKind.comma, tl.tokens[4].kind);
    try std.testing.expectEqual(lexer.TokenKind.string_lit, tl.tokens[5].kind);
    try std.testing.expectEqualStrings("Line1\nLine2\t\"Q\"\\xA", tl.tokens[5].str_val.?);
    try std.testing.expectEqual(lexer.TokenKind.int_lit, tl.tokens[6].kind);
    try std.testing.expectEqual(@as(i64, 0o77), tl.tokens[6].int_val);
    try std.testing.expect(tl.tokens[6].is_long);
    try std.testing.expectEqual(lexer.TokenKind.comma, tl.tokens[7].kind);
    try std.testing.expectEqual(lexer.TokenKind.wide_string_lit, tl.tokens[8].kind);
    try std.testing.expectEqualStrings("Wide\"Quote", tl.tokens[8].str_val.?);
    try std.testing.expectEqual(lexer.TokenKind.kw_end, tl.tokens[9].kind);
}

test "res_writer: sentinel header and RT_STRING 16-entry UTF-16LE bundles" {
    const allocator = std.testing.allocator;
    const rc =
        \\LANGUAGE LANG_ENGLISH, SUBLANG_ENGLISH_US
        \\STRINGTABLE DISCARDABLE
        \\BEGIN
        \\  1  "First"
        \\  15 "LastInBlock1"
        \\  16 "FirstInBlock2"
        \\END
    ;
    const bin = try compileRc(allocator, rc, .{});
    defer allocator.free(bin);

    // Exact 32-byte empty Win32 .res sentinel header
    try std.testing.expect(bin.len > 32);
    try std.testing.expectEqualSlices(u8, &res_writer.RES_SENTINEL_HEADER, bin[0..32]);

    // First RT_STRING bundle: block_id = (1/16)+1 = 1
    const r1 = readResRecord(bin, 32);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_STRING), r1.type_id);
    try std.testing.expectEqual(@as(?u16, 1), r1.name_id);
    try std.testing.expectEqual(@as(u16, 0x0409), r1.lang_id);

    // Slot 0 = empty (len 0), Slot 1 = "First" (len 5)
    try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, r1.payload[0..2], .little));
    try std.testing.expectEqual(@as(u16, 5), std.mem.readInt(u16, r1.payload[2..4], .little));
    try std.testing.expectEqual(@as(u16, 'F'), std.mem.readInt(u16, r1.payload[4..6], .little));
    try std.testing.expectEqual(@as(u16, 't'), std.mem.readInt(u16, r1.payload[12..14], .little));

    // Second RT_STRING bundle: block_id = (16/16)+1 = 2
    const r2 = readResRecord(bin, r1.next_offset);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_STRING), r2.type_id);
    try std.testing.expectEqual(@as(?u16, 2), r2.name_id);
    // Slot 0 of block 2 = "FirstInBlock2" (len 13)
    try std.testing.expectEqual(@as(u16, 13), std.mem.readInt(u16, r2.payload[0..2], .little));
}

test "res_writer: RT_VERSION VS_VERSIONINFO + VS_FIXEDFILEINFO + StringFileInfo + VarFileInfo" {
    const allocator = std.testing.allocator;
    const rc =
        \\VS_VERSION_INFO VERSIONINFO
        \\  FILEVERSION 1, 2, 3, 4
        \\  PRODUCTVERSION 5, 6, 7, 8
        \\  FILEFLAGSMASK VS_FFI_FILEFLAGSMASK
        \\  FILEFLAGS VS_FF_PRERELEASE
        \\  FILEOS VOS_NT_WINDOWS32
        \\  FILETYPE VFT_APP
        \\  FILESUBTYPE VFT2_UNKNOWN
        \\BEGIN
        \\  BLOCK "StringFileInfo"
        \\  BEGIN
        \\    BLOCK "040904E4"
        \\    BEGIN
        \\      VALUE "CompanyName", "Vodka Project"
        \\      VALUE "FileDescription", "Vodka Test App"
        \\      VALUE "FileVersion", "1.2.3.4"
        \\    END
        \\  END
        \\  BLOCK "VarFileInfo"
        \\  BEGIN
        \\    VALUE "Translation", 0x0409, 1252
        \\  END
        \\END
    ;
    const bin = try compileRc(allocator, rc, .{});
    defer allocator.free(bin);

    const rec = readResRecord(bin, 32);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_VERSION), rec.type_id);
    try std.testing.expectEqual(@as(?u16, 1), rec.name_id);

    const p = rec.payload;
    // Root wLength matches payload length
    const root_len = std.mem.readInt(u16, p[0..2], .little);
    try std.testing.expectEqual(@as(u16, @intCast(p.len)), root_len);
    // wValueLength == 52 (sizeof VS_FIXEDFILEINFO)
    try std.testing.expectEqual(@as(u16, 52), std.mem.readInt(u16, p[2..4], .little));
    // wType == 0 (binary)
    try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, p[4..6], .little));

    // "VS_VERSION_INFO\0" is 16 UTF-16 code units = 32 bytes at offset 6..38, padded to 40
    const ffi_off: usize = 40;
    try std.testing.expectEqual(@as(u32, 0xFEEF04BD), std.mem.readInt(u32, p[ffi_off..][0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x00010000), std.mem.readInt(u32, p[ffi_off + 4 ..][0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x00010002), std.mem.readInt(u32, p[ffi_off + 8 ..][0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x00030004), std.mem.readInt(u32, p[ffi_off + 12 ..][0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x00050006), std.mem.readInt(u32, p[ffi_off + 16 ..][0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x00070008), std.mem.readInt(u32, p[ffi_off + 20 ..][0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x0000003F), std.mem.readInt(u32, p[ffi_off + 24 ..][0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x00000002), std.mem.readInt(u32, p[ffi_off + 28 ..][0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x00040004), std.mem.readInt(u32, p[ffi_off + 32 ..][0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x00000001), std.mem.readInt(u32, p[ffi_off + 36 ..][0..4], .little));

    // Child 1 starts at 40 + 52 = 92 (DWORD-aligned): StringFileInfo
    const sfi_off: usize = 92;
    const sfi_len = std.mem.readInt(u16, p[sfi_off..][0..2], .little);
    try std.testing.expect(sfi_len > 36);
    try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, p[sfi_off + 2 ..][0..2], .little));
    try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, p[sfi_off + 4 ..][0..2], .little));
    try std.testing.expectEqual(@as(u16, 'S'), std.mem.readInt(u16, p[sfi_off + 6 ..][0..2], .little));

    // Child 2: VarFileInfo starts at DWORD-aligned sfi_off + sfi_len
    const vfi_off = (sfi_off + sfi_len + 3) & ~@as(usize, 3);
    const vfi_len = std.mem.readInt(u16, p[vfi_off..][0..2], .little);
    try std.testing.expectEqual(p.len, vfi_off + vfi_len);
    try std.testing.expectEqual(@as(u16, 'V'), std.mem.readInt(u16, p[vfi_off + 6 ..][0..2], .little));
    // Trailing 4 bytes of VarFileInfo/Translation must be 0x0409, 1252 (0x04E4)
    try std.testing.expectEqual(@as(u16, 0x0409), std.mem.readInt(u16, p[p.len - 4 ..][0..2], .little));
    try std.testing.expectEqual(@as(u16, 1252), std.mem.readInt(u16, p[p.len - 2 ..][0..2], .little));
}

test "res_writer: RT_DIALOG DLGTEMPLATE and DLGTEMPLATEEX" {
    const allocator = std.testing.allocator;
    const rc =
        \\101 DIALOG DISCARDABLE 10, 20, 200, 100
        \\STYLE WS_POPUP | WS_CAPTION | WS_SYSMENU | DS_MODALFRAME
        \\CAPTION "Vodka Dialog"
        \\FONT 8, "MS Shell Dlg"
        \\BEGIN
        \\  LTEXT "Enter name:", IDC_STATIC, 8, 8, 60, 10
        \\  EDITTEXT 1001, 70, 6, 120, 14, ES_AUTOHSCROLL
        \\  DEFPUSHBUTTON "OK", IDOK, 40, 76, 50, 14
        \\  PUSHBUTTON "Cancel", IDCANCEL, 110, 76, 50, 14
        \\END
        \\
        \\102 DIALOGEX 0, 0, 160, 80, 42
        \\STYLE WS_POPUP | WS_VISIBLE | NOT WS_BORDER
        \\EXSTYLE WS_EX_TOOLWINDOW
        \\CAPTION "Extended"
        \\FONT 9, "Segoe UI", 400, 0, 1
        \\BEGIN
        \\  AUTOCHECKBOX "Enable", 2001, 10, 10, 80, 12
        \\  CONTROL "Custom", 2002, "Button", BS_PUSHBUTTON | WS_TABSTOP, 10, 30, 50, 14
        \\END
    ;
    const bin = try compileRc(allocator, rc, .{});
    defer allocator.free(bin);

    // Record 1: standard DLGTEMPLATE
    const r1 = readResRecord(bin, 32);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_DIALOG), r1.type_id);
    try std.testing.expectEqual(@as(?u16, 101), r1.name_id);
    const p1 = r1.payload;
    // style includes WS_POPUP | WS_CAPTION | WS_SYSMENU | DS_MODALFRAME | DS_SETFONT
    const style1 = std.mem.readInt(u32, p1[0..4], .little);
    try std.testing.expect((style1 & 0x80C800C0) == 0x80C800C0);
    // cdit == 4 controls
    try std.testing.expectEqual(@as(u16, 4), std.mem.readInt(u16, p1[8..10], .little));
    try std.testing.expectEqual(@as(i16, 10), std.mem.readInt(i16, p1[10..12], .little));
    try std.testing.expectEqual(@as(i16, 20), std.mem.readInt(i16, p1[12..14], .little));
    try std.testing.expectEqual(@as(i16, 200), std.mem.readInt(i16, p1[14..16], .little));
    try std.testing.expectEqual(@as(i16, 100), std.mem.readInt(i16, p1[16..18], .little));

    // Record 2: DLGTEMPLATEEX
    const r2 = readResRecord(bin, r1.next_offset);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_DIALOG), r2.type_id);
    try std.testing.expectEqual(@as(?u16, 102), r2.name_id);
    const p2 = r2.payload;
    try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, p2[0..2], .little)); // dlgVer
    try std.testing.expectEqual(@as(u16, 0xFFFF), std.mem.readInt(u16, p2[2..4], .little)); // signature
    try std.testing.expectEqual(@as(u32, 42), std.mem.readInt(u32, p2[4..8], .little)); // helpID
    try std.testing.expectEqual(@as(u32, 0x00000080), std.mem.readInt(u32, p2[8..12], .little)); // WS_EX_TOOLWINDOW
    try std.testing.expectEqual(@as(u16, 2), std.mem.readInt(u16, p2[16..18], .little)); // cDlgItems == 2
}

test "res_writer: RT_MENU recursive POPUP/MENUITEM/SEPARATOR and RT_ACCELERATOR and RT_RCDATA" {
    const allocator = std.testing.allocator;
    const rc =
        \\200 MENU DISCARDABLE
        \\BEGIN
        \\  POPUP "&File"
        \\  BEGIN
        \\    MENUITEM "&Open", 40001
        \\    MENUITEM SEPARATOR
        \\    MENUITEM "E&xit", 40002, GRAYED
        \\  END
        \\  POPUP "&Help"
        \\  BEGIN
        \\    MENUITEM "&About", 40003
        \\  END
        \\END
        \\
        \\300 ACCELERATORS
        \\BEGIN
        \\  "O", 40001, VIRTKEY, CONTROL
        \\  VK_F1, 40003, VIRTKEY, NOINVERT
        \\END
        \\
        \\400 RCDATA
        \\BEGIN
        \\  0x1234, 0xDEADBEEFL, "AB"
        \\END
        \\
        \\1 MANIFEST "app.manifest"
        \\500 BITMAP "img.bmp"
    ;

    var fake_bmp: [18]u8 = @splat(0);
    fake_bmp[0] = 'B';
    fake_bmp[1] = 'M';
    std.mem.writeInt(u32, fake_bmp[14..18], 40, .little); // BITMAPINFOHEADER.biSize

    const manifest_xml = "<assembly/>";
    const bin = try compileRc(allocator, rc, .{
        .virtual_files = &.{
            .{ .path = "app.manifest", .content = manifest_xml },
            .{ .path = "img.bmp", .content = &fake_bmp },
        },
    });
    defer allocator.free(bin);

    // 1. RT_MENU
    const rm = readResRecord(bin, 32);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_MENU), rm.type_id);
    try std.testing.expectEqual(@as(?u16, 200), rm.name_id);
    try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, rm.payload[0..2], .little)); // wVersion
    try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, rm.payload[2..4], .little)); // cbHeaderSize
    // First item is POPUP "&File" -> MF_POPUP (0x0010), not MF_END
    try std.testing.expectEqual(@as(u16, ast.MenuFlags.POPUP), std.mem.readInt(u16, rm.payload[4..6], .little));

    // 2. RT_ACCELERATOR
    const ra = readResRecord(bin, rm.next_offset);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_ACCELERATOR), ra.type_id);
    try std.testing.expectEqual(@as(?u16, 300), ra.name_id);
    try std.testing.expectEqual(@as(usize, 16), ra.payload.len);
    // Entry 0: VIRTKEY | CONTROL (0x09), key 'O', id 40001
    try std.testing.expectEqual(@as(u16, ast.AccelFlags.VIRTKEY | ast.AccelFlags.CONTROL), std.mem.readInt(u16, ra.payload[0..2], .little));
    try std.testing.expectEqual(@as(u16, 'O'), std.mem.readInt(u16, ra.payload[2..4], .little));
    try std.testing.expectEqual(@as(u16, 40001), std.mem.readInt(u16, ra.payload[4..6], .little));
    // Entry 1: VIRTKEY | NOINVERT | LAST (0x83), key VK_F1 (0x70), id 40003
    try std.testing.expectEqual(@as(u16, ast.AccelFlags.VIRTKEY | ast.AccelFlags.NOINVERT | ast.AccelFlags.LAST), std.mem.readInt(u16, ra.payload[8..10], .little));
    try std.testing.expectEqual(@as(u16, 0x70), std.mem.readInt(u16, ra.payload[10..12], .little));
    try std.testing.expectEqual(@as(u16, 40003), std.mem.readInt(u16, ra.payload[12..14], .little));

    // 3. RT_RCDATA
    const rd = readResRecord(bin, ra.next_offset);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_RCDATA), rd.type_id);
    try std.testing.expectEqual(@as(?u16, 400), rd.name_id);
    try std.testing.expectEqual(@as(usize, 8), rd.payload.len);
    try std.testing.expectEqual(@as(u16, 0x1234), std.mem.readInt(u16, rd.payload[0..2], .little));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), std.mem.readInt(u32, rd.payload[2..6], .little));
    try std.testing.expectEqualStrings("AB", rd.payload[6..8]);

    // 4. RT_MANIFEST
    const rman = readResRecord(bin, rd.next_offset);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_MANIFEST), rman.type_id);
    try std.testing.expectEqual(@as(?u16, 1), rman.name_id);
    try std.testing.expectEqualStrings(manifest_xml, rman.payload);

    // 5. RT_BITMAP (14-byte BM header stripped)
    const rbmp = readResRecord(bin, rman.next_offset);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_BITMAP), rbmp.type_id);
    try std.testing.expectEqual(@as(?u16, 500), rbmp.name_id);
    try std.testing.expectEqual(@as(usize, 4), rbmp.payload.len);
    try std.testing.expectEqual(@as(u32, 40), std.mem.readInt(u32, rbmp.payload[0..4], .little));
}

test "parser and res_writer: MENUEX, named resources, ICON/CURSOR, all dialog controls, expressions" {
    const allocator = std.testing.allocator;
    const rc =
        \\#define BASE_ID (100 + 20 * 2)
        \\#if (1 < 2) && (3 >= 3) && (4 != 5) && ((0xF0 & 0x33) == 0x30) && ((1 | 2) ^ 3) == 0 && ((16 >> 2) == 4)
        \\#define EXPR_OK 1
        \\#endif
        \\
        \\MYMENU MENUEX
        \\BEGIN
        \\  POPUP "&File", 10, MFT_STRING, MFS_ENABLED, 7
        \\  BEGIN
        \\    MENUITEM "&New", 11, MFT_STRING, MFS_ENABLED
        \\    MENUITEM SEPARATOR
        \\    MENUITEM "&Quit", 12, MFT_STRING, MFS_GRAYED
        \\  END
        \\END
        \\
        \\ALLCTRLS DIALOG 0, 0, 240, 180
        \\STYLE WS_POPUP | WS_CAPTION | DS_CENTER
        \\CAPTION "All Controls"
        \\BEGIN
        \\  RTEXT "Right", BASE_ID + 1, 5, 5, 40, 10
        \\  CTEXT "Center", BASE_ID + 2, 50, 5, 40, 10
        \\  CHECKBOX "Chk", BASE_ID + 3, 5, 20, 50, 12
        \\  RADIOBUTTON "Rad", BASE_ID + 4, 60, 20, 50, 12
        \\  COMBOBOX BASE_ID + 5, 5, 35, 80, 60, CBS_DROPDOWNLIST | WS_VSCROLL
        \\  LISTBOX BASE_ID + 6, 95, 35, 80, 60, LBS_STANDARD
        \\  GROUPBOX "Grp", BASE_ID + 7, 5, 100, 100, 50
        \\  ICON 10, BASE_ID + 8, 120, 100, 32, 32
        \\END
        \\
        \\10 ICON "app.ico"
        \\11 CURSOR "ptr.cur"
    ;

    const bin = try compileRc(allocator, rc, .{
        .virtual_files = &.{
            .{ .path = "app.ico", .content = "\x00\x00\x01\x00ICONDATA" },
            .{ .path = "ptr.cur", .content = "\x00\x00\x02\x00CURDATA" },
        },
    });
    defer allocator.free(bin);

    // 1. Named MENUEX ("MYMENU")
    const r_menu = readResRecord(bin, 32);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_MENU), r_menu.type_id);
    try std.testing.expectEqual(@as(?u16, null), r_menu.name_id); // string name
    try std.testing.expect((r_menu.header_size & 3) == 0);
    // MENUEX_TEMPLATE_HEADER: wVersion=1, wOffset=4
    try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, r_menu.payload[0..2], .little));
    try std.testing.expectEqual(@as(u16, 4), std.mem.readInt(u16, r_menu.payload[2..4], .little));

    // 2. Named DIALOG ("ALLCTRLS") with 8 controls
    const r_dlg = readResRecord(bin, r_menu.next_offset);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_DIALOG), r_dlg.type_id);
    try std.testing.expectEqual(@as(?u16, null), r_dlg.name_id);
    try std.testing.expectEqual(@as(u16, 8), std.mem.readInt(u16, r_dlg.payload[8..10], .little));

    // 3. RT_ICON
    const r_ico = readResRecord(bin, r_dlg.next_offset);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_ICON), r_ico.type_id);
    try std.testing.expectEqual(@as(?u16, 10), r_ico.name_id);
    try std.testing.expectEqualStrings("\x00\x00\x01\x00ICONDATA", r_ico.payload);

    // 4. RT_CURSOR
    const r_cur = readResRecord(bin, r_ico.next_offset);
    try std.testing.expectEqual(@as(?u16, ast.ResourceTypeId.RT_CURSOR), r_cur.type_id);
    try std.testing.expectEqual(@as(?u16, 11), r_cur.name_id);
    try std.testing.expectEqualStrings("\x00\x00\x02\x00CURDATA", r_cur.payload);
    try std.testing.expectEqual(bin.len, r_cur.next_offset);
}

