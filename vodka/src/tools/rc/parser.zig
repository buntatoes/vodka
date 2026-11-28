// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Windows Resource Compiler (`vodka-rc`) - Recursive-descent Parser.
// Parses tokenized Win32 `.rc` scripts into typed AST nodes, including integer/style
// expression evaluation and built-in standard Win32 style, version, and language constants.

const std = @import("std");
const lexer = @import("lexer.zig");
const ast = @import("ast.zig");

pub const ParseError = error{
    OutOfMemory,
    UnexpectedToken,
    UnexpectedEof,
    ExpectedBlockStart,
    ExpectedBlockEnd,
    ExpectedComma,
    ExpectedString,
    ExpectedInteger,
    DivisionByZero,
    UnknownConstant,
};

pub const ParseOptions = struct {
    default_language: ast.LanguageId = .{ .primary = 0x09, .sub = 0x01 },
};

const ConstEntry = struct {
    name: []const u8,
    val: i64,
};

const WIN32_CONSTANTS = [_]ConstEntry{
    // Window Styles
    .{ .name = "WS_OVERLAPPED", .val = 0x00000000 },
    .{ .name = "WS_TILED", .val = 0x00000000 },
    .{ .name = "WS_POPUP", .val = 0x80000000 },
    .{ .name = "WS_CHILD", .val = 0x40000000 },
    .{ .name = "WS_CHILDWINDOW", .val = 0x40000000 },
    .{ .name = "WS_MINIMIZE", .val = 0x20000000 },
    .{ .name = "WS_ICONIC", .val = 0x20000000 },
    .{ .name = "WS_VISIBLE", .val = 0x10000000 },
    .{ .name = "WS_DISABLED", .val = 0x08000000 },
    .{ .name = "WS_CLIPSIBLINGS", .val = 0x04000000 },
    .{ .name = "WS_CLIPCHILDREN", .val = 0x02000000 },
    .{ .name = "WS_MAXIMIZE", .val = 0x01000000 },
    .{ .name = "WS_CAPTION", .val = 0x00C00000 },
    .{ .name = "WS_BORDER", .val = 0x00800000 },
    .{ .name = "WS_DLGFRAME", .val = 0x00400000 },
    .{ .name = "WS_VSCROLL", .val = 0x00200000 },
    .{ .name = "WS_HSCROLL", .val = 0x00100000 },
    .{ .name = "WS_SYSMENU", .val = 0x00080000 },
    .{ .name = "WS_THICKFRAME", .val = 0x00040000 },
    .{ .name = "WS_SIZEBOX", .val = 0x00040000 },
    .{ .name = "WS_GROUP", .val = 0x00020000 },
    .{ .name = "WS_TABSTOP", .val = 0x00010000 },
    .{ .name = "WS_MINIMIZEBOX", .val = 0x00020000 },
    .{ .name = "WS_MAXIMIZEBOX", .val = 0x00010000 },
    .{ .name = "WS_OVERLAPPEDWINDOW", .val = 0x00CF0000 },
    .{ .name = "WS_TILEDWINDOW", .val = 0x00CF0000 },
    .{ .name = "WS_POPUPWINDOW", .val = 0x80880000 },

    // Extended Window Styles
    .{ .name = "WS_EX_DLGMODALFRAME", .val = 0x00000001 },
    .{ .name = "WS_EX_NOPARENTNOTIFY", .val = 0x00000004 },
    .{ .name = "WS_EX_TOPMOST", .val = 0x00000008 },
    .{ .name = "WS_EX_ACCEPTFILES", .val = 0x00000010 },
    .{ .name = "WS_EX_TRANSPARENT", .val = 0x00000020 },
    .{ .name = "WS_EX_MDICHILD", .val = 0x00000040 },
    .{ .name = "WS_EX_TOOLWINDOW", .val = 0x00000080 },
    .{ .name = "WS_EX_WINDOWEDGE", .val = 0x00000100 },
    .{ .name = "WS_EX_CLIENTEDGE", .val = 0x00000200 },
    .{ .name = "WS_EX_CONTEXTHELP", .val = 0x00000400 },
    .{ .name = "WS_EX_RIGHT", .val = 0x00001000 },
    .{ .name = "WS_EX_LEFT", .val = 0x00000000 },
    .{ .name = "WS_EX_RTLREADING", .val = 0x00002000 },
    .{ .name = "WS_EX_LTRREADING", .val = 0x00000000 },
    .{ .name = "WS_EX_LEFTSCROLLBAR", .val = 0x00004000 },
    .{ .name = "WS_EX_RIGHTSCROLLBAR", .val = 0x00000000 },
    .{ .name = "WS_EX_CONTROLPARENT", .val = 0x00010000 },
    .{ .name = "WS_EX_STATICEDGE", .val = 0x00020000 },
    .{ .name = "WS_EX_APPWINDOW", .val = 0x00040000 },
    .{ .name = "WS_EX_OVERLAPPEDWINDOW", .val = 0x00000300 },
    .{ .name = "WS_EX_PALETTEWINDOW", .val = 0x00000188 },
    .{ .name = "WS_EX_LAYERED", .val = 0x00080000 },
    .{ .name = "WS_EX_NOINHERITLAYOUT", .val = 0x00100000 },
    .{ .name = "WS_EX_LAYOUTRTL", .val = 0x00400000 },
    .{ .name = "WS_EX_COMPOSITED", .val = 0x02000000 },
    .{ .name = "WS_EX_NOACTIVATE", .val = 0x08000000 },

    // Dialog Box Styles
    .{ .name = "DS_ABSALIGN", .val = 0x0001 },
    .{ .name = "DS_SYSMODAL", .val = 0x0002 },
    .{ .name = "DS_LOCALEDIT", .val = 0x0020 },
    .{ .name = "DS_SETFONT", .val = 0x0040 },
    .{ .name = "DS_MODALFRAME", .val = 0x0080 },
    .{ .name = "DS_NOIDLEMSG", .val = 0x0100 },
    .{ .name = "DS_SETFOREGROUND", .val = 0x0200 },
    .{ .name = "DS_3DLOOK", .val = 0x0004 },
    .{ .name = "DS_FIXEDSYS", .val = 0x0008 },
    .{ .name = "DS_NOFAILCREATE", .val = 0x0010 },
    .{ .name = "DS_CONTROL", .val = 0x0400 },
    .{ .name = "DS_CENTER", .val = 0x0800 },
    .{ .name = "DS_CENTERMOUSE", .val = 0x1000 },
    .{ .name = "DS_CONTEXTHELP", .val = 0x2000 },
    .{ .name = "DS_SHELLFONT", .val = 0x0048 },

    // Button Styles
    .{ .name = "BS_PUSHBUTTON", .val = 0x0000 },
    .{ .name = "BS_DEFPUSHBUTTON", .val = 0x0001 },
    .{ .name = "BS_CHECKBOX", .val = 0x0002 },
    .{ .name = "BS_AUTOCHECKBOX", .val = 0x0003 },
    .{ .name = "BS_RADIOBUTTON", .val = 0x0004 },
    .{ .name = "BS_3STATE", .val = 0x0005 },
    .{ .name = "BS_AUTO3STATE", .val = 0x0006 },
    .{ .name = "BS_GROUPBOX", .val = 0x0007 },
    .{ .name = "BS_USERBUTTON", .val = 0x0008 },
    .{ .name = "BS_AUTORADIOBUTTON", .val = 0x0009 },
    .{ .name = "BS_OWNERDRAW", .val = 0x000B },
    .{ .name = "BS_LEFTTEXT", .val = 0x0020 },
    .{ .name = "BS_TEXT", .val = 0x0000 },
    .{ .name = "BS_ICON", .val = 0x0040 },
    .{ .name = "BS_BITMAP", .val = 0x0080 },
    .{ .name = "BS_LEFT", .val = 0x0100 },
    .{ .name = "BS_RIGHT", .val = 0x0200 },
    .{ .name = "BS_CENTER", .val = 0x0300 },
    .{ .name = "BS_TOP", .val = 0x0400 },
    .{ .name = "BS_BOTTOM", .val = 0x0800 },
    .{ .name = "BS_VCENTER", .val = 0x0C00 },
    .{ .name = "BS_PUSHLIKE", .val = 0x1000 },
    .{ .name = "BS_MULTILINE", .val = 0x2000 },
    .{ .name = "BS_NOTIFY", .val = 0x4000 },
    .{ .name = "BS_FLAT", .val = 0x8000 },

    // Edit Control Styles
    .{ .name = "ES_LEFT", .val = 0x0000 },
    .{ .name = "ES_CENTER", .val = 0x0001 },
    .{ .name = "ES_RIGHT", .val = 0x0002 },
    .{ .name = "ES_MULTILINE", .val = 0x0004 },
    .{ .name = "ES_UPPERCASE", .val = 0x0008 },
    .{ .name = "ES_LOWERCASE", .val = 0x0010 },
    .{ .name = "ES_PASSWORD", .val = 0x0020 },
    .{ .name = "ES_AUTOVSCROLL", .val = 0x0040 },
    .{ .name = "ES_AUTOHSCROLL", .val = 0x0080 },
    .{ .name = "ES_NOHIDESEL", .val = 0x0100 },
    .{ .name = "ES_OEMCONVERT", .val = 0x0400 },
    .{ .name = "ES_READONLY", .val = 0x0800 },
    .{ .name = "ES_WANTRETURN", .val = 0x1000 },
    .{ .name = "ES_NUMBER", .val = 0x2000 },

    // Static Control Styles
    .{ .name = "SS_LEFT", .val = 0x0000 },
    .{ .name = "SS_CENTER", .val = 0x0001 },
    .{ .name = "SS_RIGHT", .val = 0x0002 },
    .{ .name = "SS_ICON", .val = 0x0003 },
    .{ .name = "SS_BLACKRECT", .val = 0x0004 },
    .{ .name = "SS_GRAYRECT", .val = 0x0005 },
    .{ .name = "SS_WHITERECT", .val = 0x0006 },
    .{ .name = "SS_BLACKFRAME", .val = 0x0007 },
    .{ .name = "SS_GRAYFRAME", .val = 0x0008 },
    .{ .name = "SS_WHITEFRAME", .val = 0x0009 },
    .{ .name = "SS_SIMPLE", .val = 0x000B },
    .{ .name = "SS_LEFTNOWORDWRAP", .val = 0x000C },
    .{ .name = "SS_OWNERDRAW", .val = 0x000D },
    .{ .name = "SS_BITMAP", .val = 0x000E },
    .{ .name = "SS_ETCHEDHORZ", .val = 0x0010 },
    .{ .name = "SS_ETCHEDVERT", .val = 0x0011 },
    .{ .name = "SS_ETCHEDFRAME", .val = 0x0012 },
    .{ .name = "SS_NOPREFIX", .val = 0x0080 },
    .{ .name = "SS_NOTIFY", .val = 0x0100 },
    .{ .name = "SS_CENTERIMAGE", .val = 0x0200 },
    .{ .name = "SS_RIGHTJUST", .val = 0x0400 },
    .{ .name = "SS_SUNKEN", .val = 0x1000 },

    // ComboBox Styles
    .{ .name = "CBS_SIMPLE", .val = 0x0001 },
    .{ .name = "CBS_DROPDOWN", .val = 0x0002 },
    .{ .name = "CBS_DROPDOWNLIST", .val = 0x0003 },
    .{ .name = "CBS_OWNERDRAWFIXED", .val = 0x0010 },
    .{ .name = "CBS_OWNERDRAWVARIABLE", .val = 0x0020 },
    .{ .name = "CBS_AUTOHSCROLL", .val = 0x0040 },
    .{ .name = "CBS_OEMCONVERT", .val = 0x0080 },
    .{ .name = "CBS_SORT", .val = 0x0100 },
    .{ .name = "CBS_HASSTRINGS", .val = 0x0200 },
    .{ .name = "CBS_NOINTEGRALHEIGHT", .val = 0x0400 },
    .{ .name = "CBS_DISABLENOSCROLL", .val = 0x0800 },

    // ListBox Styles
    .{ .name = "LBS_NOTIFY", .val = 0x0001 },
    .{ .name = "LBS_SORT", .val = 0x0002 },
    .{ .name = "LBS_NOREDRAW", .val = 0x0004 },
    .{ .name = "LBS_MULTIPLESEL", .val = 0x0008 },
    .{ .name = "LBS_OWNERDRAWFIXED", .val = 0x0010 },
    .{ .name = "LBS_OWNERDRAWVARIABLE", .val = 0x0020 },
    .{ .name = "LBS_HASSTRINGS", .val = 0x0040 },
    .{ .name = "LBS_USETABSTOPS", .val = 0x0080 },
    .{ .name = "LBS_NOINTEGRALHEIGHT", .val = 0x0100 },
    .{ .name = "LBS_MULTICOLUMN", .val = 0x0200 },
    .{ .name = "LBS_WANTKEYBOARDINPUT", .val = 0x0400 },
    .{ .name = "LBS_EXTENDEDSEL", .val = 0x0800 },
    .{ .name = "LBS_DISABLENOSCROLL", .val = 0x1000 },
    .{ .name = "LBS_STANDARD", .val = 0x00A00003 },

    // ScrollBar Styles
    .{ .name = "SBS_HORZ", .val = 0x0000 },
    .{ .name = "SBS_VERT", .val = 0x0001 },
    .{ .name = "SBS_TOPALIGN", .val = 0x0002 },
    .{ .name = "SBS_LEFTALIGN", .val = 0x0002 },
    .{ .name = "SBS_BOTTOMALIGN", .val = 0x0004 },
    .{ .name = "SBS_RIGHTALIGN", .val = 0x0004 },
    .{ .name = "SBS_SIZEBOX", .val = 0x0008 },

    // Standard Dialog Control IDs
    .{ .name = "IDOK", .val = 1 },
    .{ .name = "IDCANCEL", .val = 2 },
    .{ .name = "IDABORT", .val = 3 },
    .{ .name = "IDRETRY", .val = 4 },
    .{ .name = "IDIGNORE", .val = 5 },
    .{ .name = "IDYES", .val = 6 },
    .{ .name = "IDNO", .val = 7 },
    .{ .name = "IDCLOSE", .val = 8 },
    .{ .name = "IDHELP", .val = 9 },
    .{ .name = "IDC_STATIC", .val = -1 },

    // Version Info Constants
    .{ .name = "VS_VERSION_INFO", .val = 1 },
    .{ .name = "VS_FF_DEBUG", .val = 0x00000001 },
    .{ .name = "VS_FF_PRERELEASE", .val = 0x00000002 },
    .{ .name = "VS_FF_PATCHED", .val = 0x00000004 },
    .{ .name = "VS_FF_PRIVATEBUILD", .val = 0x00000008 },
    .{ .name = "VS_FF_INFOINFERRED", .val = 0x00000010 },
    .{ .name = "VS_FF_SPECIALBUILD", .val = 0x00000020 },
    .{ .name = "VS_FFI_FILEFLAGSMASK", .val = 0x0000003F },
    .{ .name = "VOS_UNKNOWN", .val = 0x00000000 },
    .{ .name = "VOS_DOS", .val = 0x00010000 },
    .{ .name = "VOS_OS216", .val = 0x00020000 },
    .{ .name = "VOS_OS232", .val = 0x00030000 },
    .{ .name = "VOS_NT", .val = 0x00040000 },
    .{ .name = "VOS__WINDOWS16", .val = 0x00000001 },
    .{ .name = "VOS__PM16", .val = 0x00000002 },
    .{ .name = "VOS__PM32", .val = 0x00000003 },
    .{ .name = "VOS__WINDOWS32", .val = 0x00000004 },
    .{ .name = "VOS_DOS_WINDOWS16", .val = 0x00010001 },
    .{ .name = "VOS_DOS_WINDOWS32", .val = 0x00010004 },
    .{ .name = "VOS_NT_WINDOWS32", .val = 0x00040004 },
    .{ .name = "VFT_UNKNOWN", .val = 0x00000000 },
    .{ .name = "VFT_APP", .val = 0x00000001 },
    .{ .name = "VFT_DLL", .val = 0x00000002 },
    .{ .name = "VFT_DRV", .val = 0x00000003 },
    .{ .name = "VFT_FONT", .val = 0x00000004 },
    .{ .name = "VFT_VXD", .val = 0x00000005 },
    .{ .name = "VFT_STATIC_LIB", .val = 0x00000007 },
    .{ .name = "VFT2_UNKNOWN", .val = 0x00000000 },

    // Language & Sublanguage IDs
    .{ .name = "LANG_NEUTRAL", .val = 0x00 },
    .{ .name = "LANG_INVARIANT", .val = 0x7F },
    .{ .name = "LANG_CHINESE", .val = 0x04 },
    .{ .name = "LANG_GERMAN", .val = 0x07 },
    .{ .name = "LANG_ENGLISH", .val = 0x09 },
    .{ .name = "LANG_SPANISH", .val = 0x0A },
    .{ .name = "LANG_FRENCH", .val = 0x0C },
    .{ .name = "LANG_ITALIAN", .val = 0x10 },
    .{ .name = "LANG_JAPANESE", .val = 0x11 },
    .{ .name = "LANG_KOREAN", .val = 0x12 },
    .{ .name = "LANG_DUTCH", .val = 0x13 },
    .{ .name = "LANG_POLISH", .val = 0x15 },
    .{ .name = "LANG_PORTUGUESE", .val = 0x16 },
    .{ .name = "LANG_RUSSIAN", .val = 0x19 },
    .{ .name = "SUBLANG_NEUTRAL", .val = 0x00 },
    .{ .name = "SUBLANG_DEFAULT", .val = 0x01 },
    .{ .name = "SUBLANG_SYS_DEFAULT", .val = 0x02 },
    .{ .name = "SUBLANG_ENGLISH_US", .val = 0x01 },
    .{ .name = "SUBLANG_ENGLISH_UK", .val = 0x02 },
    .{ .name = "SUBLANG_FRENCH", .val = 0x01 },
    .{ .name = "SUBLANG_GERMAN", .val = 0x01 },
    .{ .name = "SUBLANG_SPANISH", .val = 0x01 },
    .{ .name = "SUBLANG_JAPANESE_JAPAN", .val = 0x01 },
    .{ .name = "SUBLANG_CHINESE_SIMPLIFIED", .val = 0x02 },
    .{ .name = "SUBLANG_CHINESE_TRADITIONAL", .val = 0x01 },

    // MenuEx types & states
    .{ .name = "MFT_STRING", .val = 0x00000000 },
    .{ .name = "MFT_MENUBARBREAK", .val = 0x00000020 },
    .{ .name = "MFT_MENUBREAK", .val = 0x00000040 },
    .{ .name = "MFT_RADIOCHECK", .val = 0x00000200 },
    .{ .name = "MFT_SEPARATOR", .val = 0x00000800 },
    .{ .name = "MFT_RIGHTORDER", .val = 0x00002000 },
    .{ .name = "MFT_RIGHTJUSTIFY", .val = 0x00004000 },
    .{ .name = "MFS_ENABLED", .val = 0x00000000 },
    .{ .name = "MFS_UNCHECKED", .val = 0x00000000 },
    .{ .name = "MFS_UNHILITE", .val = 0x00000000 },
    .{ .name = "MFS_GRAYED", .val = 0x00000003 },
    .{ .name = "MFS_DISABLED", .val = 0x00000003 },
    .{ .name = "MFS_CHECKED", .val = 0x00000008 },
    .{ .name = "MFS_HILITE", .val = 0x00000080 },
    .{ .name = "MFS_DEFAULT", .val = 0x00001000 },

    // Virtual Key Codes
    .{ .name = "VK_BACK", .val = 0x08 },
    .{ .name = "VK_TAB", .val = 0x09 },
    .{ .name = "VK_RETURN", .val = 0x0D },
    .{ .name = "VK_ESCAPE", .val = 0x1B },
    .{ .name = "VK_SPACE", .val = 0x20 },
    .{ .name = "VK_PRIOR", .val = 0x21 },
    .{ .name = "VK_NEXT", .val = 0x22 },
    .{ .name = "VK_END", .val = 0x23 },
    .{ .name = "VK_HOME", .val = 0x24 },
    .{ .name = "VK_LEFT", .val = 0x25 },
    .{ .name = "VK_UP", .val = 0x26 },
    .{ .name = "VK_RIGHT", .val = 0x27 },
    .{ .name = "VK_DOWN", .val = 0x28 },
    .{ .name = "VK_INSERT", .val = 0x2D },
    .{ .name = "VK_DELETE", .val = 0x2E },
    .{ .name = "VK_F1", .val = 0x70 },
    .{ .name = "VK_F2", .val = 0x71 },
    .{ .name = "VK_F3", .val = 0x72 },
    .{ .name = "VK_F4", .val = 0x73 },
    .{ .name = "VK_F5", .val = 0x74 },
    .{ .name = "VK_F6", .val = 0x75 },
    .{ .name = "VK_F7", .val = 0x76 },
    .{ .name = "VK_F8", .val = 0x77 },
    .{ .name = "VK_F9", .val = 0x78 },
    .{ .name = "VK_F10", .val = 0x79 },
    .{ .name = "VK_F11", .val = 0x7A },
    .{ .name = "VK_F12", .val = 0x7B },

    // Manifest & Resource IDs
    .{ .name = "CREATEPROCESS_MANIFEST_RESOURCE_ID", .val = 1 },
    .{ .name = "ISOLATIONAWARE_MANIFEST_RESOURCE_ID", .val = 2 },
    .{ .name = "RT_MANIFEST", .val = 24 },
    .{ .name = "RT_RCDATA", .val = 10 },
    .{ .name = "RT_HTML", .val = 23 },
    .{ .name = "TRUE", .val = 1 },
    .{ .name = "FALSE", .val = 0 },
};

pub fn lookupConstant(name: []const u8) ?i64 {
    for (WIN32_CONSTANTS) |c| {
        if (std.mem.eql(u8, c.name, name)) return c.val;
    }
    return null;
}

const Parser = struct {
    allocator: std.mem.Allocator,
    tokens: []const lexer.Token,
    pos: usize = 0,
    current_lang: ast.LanguageId,

    fn peek(self: *const Parser) lexer.Token {
        if (self.pos < self.tokens.len) return self.tokens[self.pos];
        return .{ .kind = .eof, .lexeme = "" };
    }

    fn peekAt(self: *const Parser, offset: usize) lexer.Token {
        if (self.pos + offset < self.tokens.len) return self.tokens[self.pos + offset];
        return .{ .kind = .eof, .lexeme = "" };
    }

    fn advance(self: *Parser) lexer.Token {
        const t = self.peek();
        if (self.pos < self.tokens.len and t.kind != .eof) self.pos += 1;
        return t;
    }

    fn match(self: *Parser, kind: lexer.TokenKind) bool {
        if (self.peek().kind == kind) {
            _ = self.advance();
            return true;
        }
        return false;
    }

    fn expectComma(self: *Parser) ParseError!void {
        if (!self.match(.comma)) return error.ExpectedComma;
    }

    fn isBlockStart(self: *const Parser) bool {
        const k = self.peek().kind;
        return k == .kw_begin or k == .lbrace;
    }

    fn isBlockEnd(self: *const Parser) bool {
        const k = self.peek().kind;
        return k == .kw_end or k == .rbrace;
    }

    fn expectBlockStart(self: *Parser) ParseError!void {
        if (self.isBlockStart()) {
            _ = self.advance();
            return;
        }
        return error.ExpectedBlockStart;
    }

    fn expectBlockEnd(self: *Parser) ParseError!void {
        if (self.isBlockEnd()) {
            _ = self.advance();
            return;
        }
        return error.ExpectedBlockEnd;
    }

    fn parseStringConcat(self: *Parser) ParseError![]u8 {
        const first = self.peek();
        if (first.kind != .string_lit and first.kind != .wide_string_lit) return error.ExpectedString;
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(self.allocator);

        while (self.peek().kind == .string_lit or self.peek().kind == .wide_string_lit) {
            const tok = self.advance();
            if (tok.str_val) |s| {
                try out.appendSlice(self.allocator, s);
            }
        }
        return try out.toOwnedSlice(self.allocator);
    }

    fn parseMemoryFlags(self: *Parser, default_flags: u16) u16 {
        var flags = default_flags;
        while (true) {
            switch (self.peek().kind) {
                .kw_discardable => {
                    flags |= ast.MemoryFlags.DISCARDABLE;
                    _ = self.advance();
                },
                .kw_preload => {
                    flags |= ast.MemoryFlags.PRELOAD;
                    _ = self.advance();
                },
                .kw_loadoncall => {
                    flags &= ~ast.MemoryFlags.PRELOAD;
                    _ = self.advance();
                },
                .kw_moveable => {
                    flags |= ast.MemoryFlags.MOVEABLE;
                    _ = self.advance();
                },
                .kw_fixed => {
                    flags &= ~ast.MemoryFlags.MOVEABLE;
                    _ = self.advance();
                },
                .kw_pure => {
                    flags |= ast.MemoryFlags.PURE;
                    _ = self.advance();
                },
                .kw_impure => {
                    flags &= ~ast.MemoryFlags.PURE;
                    _ = self.advance();
                },
                else => break,
            }
        }
        return flags;
    }

    // ---- Integer Expression Evaluator ----

    fn parseExpr(self: *Parser) ParseError!i64 {
        return try self.parseBitOr();
    }

    fn parseBitOr(self: *Parser) ParseError!i64 {
        var lhs = try self.parseBitXor();
        while (self.match(.pipe)) {
            if (self.match(.kw_not)) {
                // Win32 RC style idiom: `A | NOT B` clears bitmask B from A.
                const rhs = try self.parseBitXor();
                lhs = lhs & ~rhs;
            } else {
                const rhs = try self.parseBitXor();
                lhs = lhs | rhs;
            }
        }
        return lhs;
    }

    fn parseBitXor(self: *Parser) ParseError!i64 {
        var lhs = try self.parseBitAnd();
        while (self.match(.caret)) {
            const rhs = try self.parseBitAnd();
            lhs = lhs ^ rhs;
        }
        return lhs;
    }

    fn parseBitAnd(self: *Parser) ParseError!i64 {
        var lhs = try self.parseShift();
        while (self.match(.amp)) {
            const rhs = try self.parseShift();
            lhs = lhs & rhs;
        }
        return lhs;
    }

    fn parseShift(self: *Parser) ParseError!i64 {
        var lhs = try self.parseAdditive();
        while (true) {
            if (self.match(.shl)) {
                const rhs = try self.parseAdditive();
                const s: u6 = @intCast(@as(u64, @bitCast(rhs)) & 63);
                lhs = lhs << s;
            } else if (self.match(.shr)) {
                const rhs = try self.parseAdditive();
                const s: u6 = @intCast(@as(u64, @bitCast(rhs)) & 63);
                lhs = lhs >> s;
            } else break;
        }
        return lhs;
    }

    fn parseAdditive(self: *Parser) ParseError!i64 {
        var lhs = try self.parseMultiplicative();
        while (true) {
            if (self.match(.plus)) {
                const rhs = try self.parseMultiplicative();
                lhs = lhs +% rhs;
            } else if (self.match(.minus)) {
                const rhs = try self.parseMultiplicative();
                lhs = lhs -% rhs;
            } else break;
        }
        return lhs;
    }

    fn parseMultiplicative(self: *Parser) ParseError!i64 {
        var lhs = try self.parseUnary();
        while (true) {
            if (self.match(.star)) {
                const rhs = try self.parseUnary();
                lhs = lhs *% rhs;
            } else if (self.match(.slash)) {
                const rhs = try self.parseUnary();
                if (rhs == 0) return error.DivisionByZero;
                lhs = @divTrunc(lhs, rhs);
            } else if (self.match(.percent)) {
                const rhs = try self.parseUnary();
                if (rhs == 0) return error.DivisionByZero;
                lhs = @rem(lhs, rhs);
            } else break;
        }
        return lhs;
    }

    fn parseUnary(self: *Parser) ParseError!i64 {
        if (self.match(.plus)) return try self.parseUnary();
        if (self.match(.minus)) return -(try self.parseUnary());
        if (self.match(.tilde) or self.match(.kw_not)) return ~(try self.parseUnary());
        if (self.match(.bang)) return if ((try self.parseUnary()) == 0) 1 else 0;
        return try self.parsePrimary();
    }

    fn parsePrimary(self: *Parser) ParseError!i64 {
        const tok = self.peek();
        switch (tok.kind) {
            .int_lit => {
                _ = self.advance();
                return tok.int_val;
            },
            .lparen => {
                _ = self.advance();
                const val = try self.parseExpr();
                if (!self.match(.rparen)) return error.UnexpectedToken;
                return val;
            },
            .ident => {
                _ = self.advance();
                if (lookupConstant(tok.lexeme)) |cval| return cval;
                return error.UnknownConstant;
            },
            else => return error.ExpectedInteger,
        }
    }

    /// Evaluate a style expression starting from `base_style`, supporting `NOT FLAG`
    /// both at the beginning (`NOT WS_VISIBLE`) and in OR chains (`WS_POPUP | NOT WS_VISIBLE`).
    fn parseStyleWithBase(self: *Parser, base_style: u32) ParseError!u32 {
        var style = base_style;
        var first = true;
        while (true) {
            if (!first) {
                if (!self.match(.pipe)) break;
            }
            first = false;
            if (self.match(.kw_not)) {
                const v = try self.parseBitXor();
                style &= ~@as(u32, @truncate(@as(u64, @bitCast(v))));
            } else {
                const v = try self.parseBitXor();
                style |= @as(u32, @truncate(@as(u64, @bitCast(v))));
            }
        }
        return style;
    }

    fn parseNameOrId(self: *Parser) ParseError!ast.ResourceNameOrId {
        const tok = self.peek();
        if (tok.kind == .int_lit or tok.kind == .lparen or tok.kind == .minus) {
            const v = try self.parseExpr();
            return .{ .id = @truncate(@as(u64, @bitCast(v))) };
        }
        if (tok.kind == .string_lit or tok.kind == .wide_string_lit) {
            const s = try self.parseStringConcat();
            return .{ .name = s };
        }
        if (tok.kind == .ident) {
            if (lookupConstant(tok.lexeme)) |cval| {
                _ = self.advance();
                return .{ .id = @truncate(@as(u64, @bitCast(cval))) };
            }
            _ = self.advance();
            return .{ .name = try self.allocator.dupe(u8, tok.lexeme) };
        }
        return error.UnexpectedToken;
    }

    fn parseLanguageStmt(self: *Parser) ParseError!ast.LanguageId {
        const primary = try self.parseExpr();
        try self.expectComma();
        const sub = try self.parseExpr();
        return .{
            .primary = @truncate(@as(u64, @bitCast(primary))),
            .sub = @truncate(@as(u64, @bitCast(sub))),
        };
    }

    fn parseOptionalResourceAttributes(self: *Parser, lang: *ast.LanguageId) ParseError!void {
        while (true) {
            if (self.match(.kw_language)) {
                lang.* = try self.parseLanguageStmt();
            } else if (self.match(.kw_characteristics)) {
                _ = try self.parseExpr();
            } else if (self.match(.kw_version)) {
                _ = try self.parseExpr();
            } else break;
        }
    }

    // ---- Top-Level Script ----

    fn parseScript(self: *Parser) ParseError!ast.ResourceScript {
        var resources: std.ArrayList(ast.Resource) = .empty;
        errdefer {
            for (resources.items) |*r| r.deinit(self.allocator);
            resources.deinit(self.allocator);
        }

        while (self.peek().kind != .eof) {
            // Skip stray semicolons if any.
            if (self.match(.semicolon)) continue;

            const tok = self.peek();
            if (tok.kind == .kw_language) {
                _ = self.advance();
                self.current_lang = try self.parseLanguageStmt();
                continue;
            }
            if (tok.kind == .kw_stringtable) {
                _ = self.advance();
                const st = try self.parseStringTable();
                try resources.append(self.allocator, .{ .string_table = st });
                continue;
            }

            // All other resources begin with `<nameOrId> <TYPE> ...`
            var name = try self.parseNameOrId();
            errdefer name.deinit(self.allocator);

            const res = try self.parseNamedResource(name);
            // Ownership of `name` moved into `res`.
            name = .{ .id = 0 };
            try resources.append(self.allocator, res);
        }

        return .{
            .resources = try resources.toOwnedSlice(self.allocator),
            .default_language = self.current_lang,
        };
    }

    fn parseNamedResource(self: *Parser, name: ast.ResourceNameOrId) ParseError!ast.Resource {
        const type_tok = self.peek();
        switch (type_tok.kind) {
            .kw_versioninfo => {
                _ = self.advance();
                return .{ .version_info = try self.parseVersionInfo(name) };
            },
            .kw_dialog => {
                _ = self.advance();
                return .{ .dialog = try self.parseDialog(name, false) };
            },
            .kw_dialogex => {
                _ = self.advance();
                return .{ .dialog = try self.parseDialog(name, true) };
            },
            .kw_menu => {
                _ = self.advance();
                return .{ .menu = try self.parseMenu(name, false) };
            },
            .kw_menuex => {
                _ = self.advance();
                return .{ .menu = try self.parseMenu(name, true) };
            },
            .kw_accelerators => {
                _ = self.advance();
                return .{ .accelerators = try self.parseAccelerators(name) };
            },
            .kw_rcdata => {
                _ = self.advance();
                return try self.parseRcData(name, .{ .id = ast.ResourceTypeId.RT_RCDATA });
            },
            .kw_icon => {
                _ = self.advance();
                return .{ .binary_asset = try self.parseBinaryAsset(name, .icon) };
            },
            .kw_cursor => {
                _ = self.advance();
                return .{ .binary_asset = try self.parseBinaryAsset(name, .cursor) };
            },
            .kw_bitmap => {
                _ = self.advance();
                return .{ .binary_asset = try self.parseBinaryAsset(name, .bitmap) };
            },
            .kw_manifest => {
                _ = self.advance();
                return .{ .binary_asset = try self.parseBinaryAsset(name, .manifest) };
            },
            .kw_html => {
                _ = self.advance();
                return .{ .binary_asset = try self.parseBinaryAsset(name, .html) };
            },
            .int_lit, .ident => {
                var res_type = try self.parseNameOrId();
                errdefer res_type.deinit(self.allocator);
                if (res_type == .id and res_type.id == ast.ResourceTypeId.RT_MANIFEST) {
                    return .{ .binary_asset = try self.parseBinaryAsset(name, .manifest) };
                }
                const out = try self.parseRcData(name, res_type);
                res_type = .{ .id = 0 };
                return out;
            },
            else => return error.UnexpectedToken,
        }
    }

    // ---- STRINGTABLE ----

    fn parseStringTable(self: *Parser) ParseError!ast.StringTable {
        const mem_flags = self.parseMemoryFlags(ast.MemoryFlags.DEFAULT_STD);
        var lang = self.current_lang;
        try self.parseOptionalResourceAttributes(&lang);
        try self.expectBlockStart();

        var entries: std.ArrayList(ast.StringEntry) = .empty;
        errdefer {
            for (entries.items) |*e| e.deinit(self.allocator);
            entries.deinit(self.allocator);
        }

        while (!self.isBlockEnd()) {
            if (self.peek().kind == .eof) return error.UnexpectedEof;
            const id_val = try self.parseExpr();
            _ = self.match(.comma); // optional comma between ID and string
            const text = try self.parseStringConcat();
            try entries.append(self.allocator, .{
                .id = @truncate(@as(u64, @bitCast(id_val))),
                .text = text,
            });
        }
        try self.expectBlockEnd();

        return .{
            .entries = try entries.toOwnedSlice(self.allocator),
            .language = lang,
            .mem_flags = mem_flags,
        };
    }

    // ---- VERSIONINFO ----

    fn parseVersionInfo(self: *Parser, name: ast.ResourceNameOrId) ParseError!ast.VersionInfo {
        var vi = ast.VersionInfo{
            .name = name,
            .language = self.current_lang,
            .mem_flags = self.parseMemoryFlags(ast.MemoryFlags.DEFAULT_DATA),
        };
        errdefer vi.deinit(self.allocator);

        while (!self.isBlockStart()) {
            switch (self.peek().kind) {
                .kw_fileversion => {
                    _ = self.advance();
                    vi.file_version = try self.parseVersionQuad();
                },
                .kw_productversion => {
                    _ = self.advance();
                    vi.product_version = try self.parseVersionQuad();
                },
                .kw_fileflagsmask => {
                    _ = self.advance();
                    vi.file_flags_mask = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                },
                .kw_fileflags => {
                    _ = self.advance();
                    vi.file_flags = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                },
                .kw_fileos => {
                    _ = self.advance();
                    vi.file_os = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                },
                .kw_filetype => {
                    _ = self.advance();
                    vi.file_type = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                },
                .kw_filesubtype => {
                    _ = self.advance();
                    vi.file_subtype = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                },
                .kw_language => {
                    _ = self.advance();
                    vi.language = try self.parseLanguageStmt();
                },
                .eof => return error.UnexpectedEof,
                else => return error.UnexpectedToken,
            }
        }

        try self.expectBlockStart();

        var string_tables: std.ArrayList(ast.VersionStringTable) = .empty;
        errdefer {
            for (string_tables.items) |*st| st.deinit(self.allocator);
            string_tables.deinit(self.allocator);
        }
        var var_entries: std.ArrayList(ast.VersionVarEntry) = .empty;
        errdefer {
            for (var_entries.items) |*ve| ve.deinit(self.allocator);
            var_entries.deinit(self.allocator);
        }

        while (!self.isBlockEnd()) {
            if (self.peek().kind == .eof) return error.UnexpectedEof;
            if (!self.match(.kw_block)) return error.UnexpectedToken;
            const block_name = try self.parseStringConcat();
            defer self.allocator.free(block_name);
            try self.expectBlockStart();

            if (std.ascii.eqlIgnoreCase(block_name, "StringFileInfo")) {
                while (!self.isBlockEnd()) {
                    if (!self.match(.kw_block)) return error.UnexpectedToken;
                    const lang_cp = try self.parseStringConcat();
                    errdefer self.allocator.free(lang_cp);
                    try self.expectBlockStart();

                    var kv_list: std.ArrayList(ast.VersionStringEntry) = .empty;
                    errdefer {
                        for (kv_list.items) |*kv| kv.deinit(self.allocator);
                        kv_list.deinit(self.allocator);
                    }
                    while (!self.isBlockEnd()) {
                        if (!self.match(.kw_value)) return error.UnexpectedToken;
                        const k = try self.parseStringConcat();
                        errdefer self.allocator.free(k);
                        try self.expectComma();
                        const v = try self.parseStringConcat();
                        try kv_list.append(self.allocator, .{ .key = k, .value = v });
                    }
                    try self.expectBlockEnd();
                    try string_tables.append(self.allocator, .{
                        .lang_charset = lang_cp,
                        .entries = try kv_list.toOwnedSlice(self.allocator),
                    });
                }
            } else if (std.ascii.eqlIgnoreCase(block_name, "VarFileInfo")) {
                while (!self.isBlockEnd()) {
                    if (!self.match(.kw_value)) return error.UnexpectedToken;
                    const k = try self.parseStringConcat();
                    errdefer self.allocator.free(k);
                    var vals: std.ArrayList(u16) = .empty;
                    errdefer vals.deinit(self.allocator);
                    while (self.match(.comma)) {
                        const num = try self.parseExpr();
                        try vals.append(self.allocator, @truncate(@as(u64, @bitCast(num))));
                    }
                    try var_entries.append(self.allocator, .{
                        .key = k,
                        .values = try vals.toOwnedSlice(self.allocator),
                    });
                }
            } else {
                // Skip unknown nested blocks gracefully.
                var depth: usize = 1;
                while (depth > 0 and self.peek().kind != .eof) {
                    if (self.isBlockStart()) {
                        depth += 1;
                        _ = self.advance();
                    } else if (self.isBlockEnd()) {
                        depth -= 1;
                        if (depth > 0) _ = self.advance();
                    } else {
                        _ = self.advance();
                    }
                }
            }
            try self.expectBlockEnd();
        }
        try self.expectBlockEnd();

        vi.string_tables = try string_tables.toOwnedSlice(self.allocator);
        vi.var_entries = try var_entries.toOwnedSlice(self.allocator);
        return vi;
    }

    fn parseVersionQuad(self: *Parser) ParseError![4]u16 {
        var quad = [4]u16{ 0, 0, 0, 0 };
        quad[0] = @truncate(@as(u64, @bitCast(try self.parseExpr())));
        if (self.match(.comma)) {
            quad[1] = @truncate(@as(u64, @bitCast(try self.parseExpr())));
            if (self.match(.comma)) {
                quad[2] = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                if (self.match(.comma)) {
                    quad[3] = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                }
            }
        }
        return quad;
    }

    // ---- DIALOG / DIALOGEX ----

    fn parseDialog(self: *Parser, name: ast.ResourceNameOrId, is_ex: bool) ParseError!ast.Dialog {
        const mem_flags = self.parseMemoryFlags(ast.MemoryFlags.DEFAULT_STD);
        const x: i16 = @truncate(try self.parseExpr());
        try self.expectComma();
        const y: i16 = @truncate(try self.parseExpr());
        try self.expectComma();
        const cx: i16 = @truncate(try self.parseExpr());
        try self.expectComma();
        const cy: i16 = @truncate(try self.parseExpr());

        var help_id: u32 = 0;
        if (is_ex and self.match(.comma)) {
            help_id = @truncate(@as(u64, @bitCast(try self.parseExpr())));
        }

        var dlg = ast.Dialog{
            .name = name,
            .is_ex = is_ex,
            .x = x,
            .y = y,
            .cx = cx,
            .cy = cy,
            .help_id = help_id,
            .style = 0x80000000, // WS_POPUP default
            .ex_style = 0,
            .controls = &.{},
            .language = self.current_lang,
            .mem_flags = mem_flags,
        };
        errdefer dlg.deinit(self.allocator);

        // Dialog header options
        while (!self.isBlockStart()) {
            switch (self.peek().kind) {
                .kw_style => {
                    _ = self.advance();
                    dlg.style = try self.parseStyleWithBase(0);
                },
                .kw_exstyle => {
                    _ = self.advance();
                    dlg.ex_style = try self.parseStyleWithBase(0);
                },
                .kw_caption => {
                    _ = self.advance();
                    if (dlg.caption) |old| self.allocator.free(old);
                    dlg.caption = try self.parseStringConcat();
                    dlg.style |= 0x00C00000; // WS_CAPTION
                },
                .kw_font => {
                    _ = self.advance();
                    const pt: u16 = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                    try self.expectComma();
                    const face = try self.parseStringConcat();
                    var weight: u16 = 400;
                    var italic = false;
                    var charset: u8 = 1;
                    if (self.match(.comma)) {
                        weight = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                        if (self.match(.comma)) {
                            italic = (try self.parseExpr()) != 0;
                            if (self.match(.comma)) {
                                charset = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                            }
                        }
                    }
                    if (dlg.font) |*old| old.deinit(self.allocator);
                    dlg.font = .{
                        .point_size = pt,
                        .face_name = face,
                        .weight = weight,
                        .italic = italic,
                        .charset = charset,
                    };
                    dlg.style |= 0x0040; // DS_SETFONT
                },
                .kw_menu => {
                    _ = self.advance();
                    if (dlg.menu) |*old| old.deinit(self.allocator);
                    dlg.menu = try self.parseNameOrId();
                },
                .kw_class => {
                    _ = self.advance();
                    if (dlg.class) |*old| old.deinit(self.allocator);
                    dlg.class = try self.parseNameOrId();
                },
                .kw_language => {
                    _ = self.advance();
                    dlg.language = try self.parseLanguageStmt();
                },
                .kw_characteristics => {
                    _ = self.advance();
                    _ = try self.parseExpr();
                },
                .kw_version => {
                    _ = self.advance();
                    _ = try self.parseExpr();
                },
                .eof => return error.UnexpectedEof,
                else => return error.UnexpectedToken,
            }
        }

        try self.expectBlockStart();

        var controls: std.ArrayList(ast.DialogControl) = .empty;
        errdefer {
            for (controls.items) |*c| c.deinit(self.allocator);
            controls.deinit(self.allocator);
        }

        while (!self.isBlockEnd()) {
            if (self.peek().kind == .eof) return error.UnexpectedEof;
            const ctrl = try self.parseDialogControl(is_ex);
            try controls.append(self.allocator, ctrl);
        }
        try self.expectBlockEnd();

        dlg.controls = try controls.toOwnedSlice(self.allocator);
        return dlg;
    }

    fn parseDialogControl(self: *Parser, is_ex: bool) ParseError!ast.DialogControl {
        const tok = self.advance();
        const ws_child_visible: u32 = 0x50000000; // WS_CHILD | WS_VISIBLE

        switch (tok.kind) {
            .kw_control => {
                // CONTROL text, id, class, style, x, y, cx, cy [, exstyle [, helpID]]
                var text = try self.parseControlText();
                errdefer text.deinit(self.allocator);
                try self.expectComma();
                const id: u32 = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                try self.expectComma();
                var class = try self.parseControlClass();
                errdefer class.deinit(self.allocator);
                try self.expectComma();
                const style = try self.parseStyleWithBase(ws_child_visible);
                try self.expectComma();
                const x: i16 = @truncate(try self.parseExpr());
                try self.expectComma();
                const y: i16 = @truncate(try self.parseExpr());
                try self.expectComma();
                const cx: i16 = @truncate(try self.parseExpr());
                try self.expectComma();
                const cy: i16 = @truncate(try self.parseExpr());
                var ex_style: u32 = 0;
                var help_id: u32 = 0;
                if (self.match(.comma)) {
                    ex_style = try self.parseStyleWithBase(0);
                    if (is_ex and self.match(.comma)) {
                        help_id = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                    }
                }
                return .{
                    .id = id,
                    .class = class,
                    .text = text,
                    .style = style,
                    .ex_style = ex_style,
                    .x = x,
                    .y = y,
                    .cx = cx,
                    .cy = cy,
                    .help_id = help_id,
                };
            },
            .kw_ltext => return try self.parseTextControl(ast.DialogClassAtom.STATIC, ws_child_visible | 0x00020000 | 0x0000, is_ex),
            .kw_rtext => return try self.parseTextControl(ast.DialogClassAtom.STATIC, ws_child_visible | 0x00020000 | 0x0002, is_ex),
            .kw_ctext => return try self.parseTextControl(ast.DialogClassAtom.STATIC, ws_child_visible | 0x00020000 | 0x0001, is_ex),
            .kw_pushbutton => return try self.parseTextControl(ast.DialogClassAtom.BUTTON, ws_child_visible | 0x00010000 | 0x0000, is_ex),
            .kw_defpushbutton => return try self.parseTextControl(ast.DialogClassAtom.BUTTON, ws_child_visible | 0x00010000 | 0x0001, is_ex),
            .kw_checkbox => return try self.parseTextControl(ast.DialogClassAtom.BUTTON, ws_child_visible | 0x00010000 | 0x0002, is_ex),
            .kw_autocheckbox => return try self.parseTextControl(ast.DialogClassAtom.BUTTON, ws_child_visible | 0x00010000 | 0x0003, is_ex),
            .kw_radiobutton => return try self.parseTextControl(ast.DialogClassAtom.BUTTON, ws_child_visible | 0x0004, is_ex),
            .kw_autoradiobutton => return try self.parseTextControl(ast.DialogClassAtom.BUTTON, ws_child_visible | 0x0009, is_ex),
            .kw_state3 => return try self.parseTextControl(ast.DialogClassAtom.BUTTON, ws_child_visible | 0x00010000 | 0x0005, is_ex),
            .kw_auto3state => return try self.parseTextControl(ast.DialogClassAtom.BUTTON, ws_child_visible | 0x00010000 | 0x0006, is_ex),
            .kw_groupbox => return try self.parseTextControl(ast.DialogClassAtom.BUTTON, ws_child_visible | 0x0007, is_ex),
            .kw_edittext => return try self.parseNoTextControl(ast.DialogClassAtom.EDIT, ws_child_visible | 0x00810000, is_ex),
            .kw_combobox => return try self.parseNoTextControl(ast.DialogClassAtom.COMBOBOX, ws_child_visible | 0x00010000, is_ex),
            .kw_listbox => return try self.parseNoTextControl(ast.DialogClassAtom.LISTBOX, ws_child_visible | 0x00800001, is_ex),
            .kw_scrollbar => return try self.parseNoTextControl(ast.DialogClassAtom.SCROLLBAR, ws_child_visible, is_ex),
            .kw_icon => {
                // ICON text, id, x, y [, cx, cy [, style [, exstyle]]]
                var text = try self.parseControlText();
                errdefer text.deinit(self.allocator);
                try self.expectComma();
                const id: u32 = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                try self.expectComma();
                const x: i16 = @truncate(try self.parseExpr());
                try self.expectComma();
                const y: i16 = @truncate(try self.parseExpr());
                var cx: i16 = 0;
                var cy: i16 = 0;
                var style: u32 = ws_child_visible | 0x0003; // SS_ICON
                var ex_style: u32 = 0;
                if (self.match(.comma)) {
                    cx = @truncate(try self.parseExpr());
                    try self.expectComma();
                    cy = @truncate(try self.parseExpr());
                    if (self.match(.comma)) {
                        style = try self.parseStyleWithBase(style);
                        if (self.match(.comma)) {
                            ex_style = try self.parseStyleWithBase(0);
                        }
                    }
                }
                return .{
                    .id = id,
                    .class = .{ .id = ast.DialogClassAtom.STATIC },
                    .text = text,
                    .style = style,
                    .ex_style = ex_style,
                    .x = x,
                    .y = y,
                    .cx = cx,
                    .cy = cy,
                };
            },
            else => return error.UnexpectedToken,
        }
    }

    fn parseTextControl(self: *Parser, class_atom: u16, default_style: u32, is_ex: bool) ParseError!ast.DialogControl {
        var text = try self.parseControlText();
        errdefer text.deinit(self.allocator);
        try self.expectComma();
        const id: u32 = @truncate(@as(u64, @bitCast(try self.parseExpr())));
        try self.expectComma();
        const x: i16 = @truncate(try self.parseExpr());
        try self.expectComma();
        const y: i16 = @truncate(try self.parseExpr());
        try self.expectComma();
        const cx: i16 = @truncate(try self.parseExpr());
        try self.expectComma();
        const cy: i16 = @truncate(try self.parseExpr());

        var style = default_style;
        var ex_style: u32 = 0;
        var help_id: u32 = 0;
        if (self.match(.comma)) {
            style = try self.parseStyleWithBase(default_style);
            if (self.match(.comma)) {
                ex_style = try self.parseStyleWithBase(0);
                if (is_ex and self.match(.comma)) {
                    help_id = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                }
            }
        }

        return .{
            .id = id,
            .class = .{ .id = class_atom },
            .text = text,
            .style = style,
            .ex_style = ex_style,
            .x = x,
            .y = y,
            .cx = cx,
            .cy = cy,
            .help_id = help_id,
        };
    }

    fn parseNoTextControl(self: *Parser, class_atom: u16, default_style: u32, is_ex: bool) ParseError!ast.DialogControl {
        const id: u32 = @truncate(@as(u64, @bitCast(try self.parseExpr())));
        try self.expectComma();
        const x: i16 = @truncate(try self.parseExpr());
        try self.expectComma();
        const y: i16 = @truncate(try self.parseExpr());
        try self.expectComma();
        const cx: i16 = @truncate(try self.parseExpr());
        try self.expectComma();
        const cy: i16 = @truncate(try self.parseExpr());

        var style = default_style;
        var ex_style: u32 = 0;
        var help_id: u32 = 0;
        if (self.match(.comma)) {
            style = try self.parseStyleWithBase(default_style);
            if (self.match(.comma)) {
                ex_style = try self.parseStyleWithBase(0);
                if (is_ex and self.match(.comma)) {
                    help_id = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                }
            }
        }

        return .{
            .id = id,
            .class = .{ .id = class_atom },
            .text = .{ .name = try self.allocator.dupe(u8, "") },
            .style = style,
            .ex_style = ex_style,
            .x = x,
            .y = y,
            .cx = cx,
            .cy = cy,
            .help_id = help_id,
        };
    }

    fn parseControlText(self: *Parser) ParseError!ast.ResourceNameOrId {
        if (self.peek().kind == .string_lit or self.peek().kind == .wide_string_lit) {
            return .{ .name = try self.parseStringConcat() };
        }
        return try self.parseNameOrId();
    }

    fn parseControlClass(self: *Parser) ParseError!ast.ResourceNameOrId {
        if (self.peek().kind == .string_lit or self.peek().kind == .wide_string_lit) {
            const s = try self.parseStringConcat();
            if (std.ascii.eqlIgnoreCase(s, "Button")) {
                self.allocator.free(s);
                return .{ .id = ast.DialogClassAtom.BUTTON };
            }
            if (std.ascii.eqlIgnoreCase(s, "Edit")) {
                self.allocator.free(s);
                return .{ .id = ast.DialogClassAtom.EDIT };
            }
            if (std.ascii.eqlIgnoreCase(s, "Static")) {
                self.allocator.free(s);
                return .{ .id = ast.DialogClassAtom.STATIC };
            }
            if (std.ascii.eqlIgnoreCase(s, "ListBox")) {
                self.allocator.free(s);
                return .{ .id = ast.DialogClassAtom.LISTBOX };
            }
            if (std.ascii.eqlIgnoreCase(s, "ScrollBar")) {
                self.allocator.free(s);
                return .{ .id = ast.DialogClassAtom.SCROLLBAR };
            }
            if (std.ascii.eqlIgnoreCase(s, "ComboBox")) {
                self.allocator.free(s);
                return .{ .id = ast.DialogClassAtom.COMBOBOX };
            }
            return .{ .name = s };
        }
        return try self.parseNameOrId();
    }

    // ---- MENU / MENUEX ----

    fn parseMenu(self: *Parser, name: ast.ResourceNameOrId, is_ex: bool) ParseError!ast.Menu {
        const mem_flags = self.parseMemoryFlags(ast.MemoryFlags.DEFAULT_STD);
        var lang = self.current_lang;
        try self.parseOptionalResourceAttributes(&lang);
        try self.expectBlockStart();

        const items = try self.parseMenuItems(is_ex);
        try self.expectBlockEnd();

        return .{
            .name = name,
            .is_ex = is_ex,
            .items = items,
            .language = lang,
            .mem_flags = mem_flags,
        };
    }

    fn parseMenuItems(self: *Parser, is_ex: bool) ParseError![]ast.MenuItem {
        var list: std.ArrayList(ast.MenuItem) = .empty;
        errdefer {
            for (list.items) |*it| it.deinit(self.allocator);
            list.deinit(self.allocator);
        }

        while (!self.isBlockEnd()) {
            if (self.peek().kind == .eof) return error.UnexpectedEof;
            if (self.match(.kw_popup)) {
                const text = try self.parseStringConcat();
                errdefer self.allocator.free(text);
                var flags: u16 = ast.MenuFlags.POPUP;
                var id: u32 = 0;
                var ex_type: u32 = 0;
                var ex_state: u32 = 0;
                var help_id: u32 = 0;

                if (is_ex) {
                    if (self.match(.comma)) {
                        if (self.peek().kind != .comma and !self.isBlockStart()) {
                            id = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                        }
                        if (self.match(.comma)) {
                            if (self.peek().kind != .comma and !self.isBlockStart()) {
                                ex_type = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                            }
                            if (self.match(.comma)) {
                                if (self.peek().kind != .comma and !self.isBlockStart()) {
                                    ex_state = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                                }
                                if (self.match(.comma)) {
                                    help_id = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                                }
                            }
                        }
                    }
                } else {
                    while (self.match(.comma)) {
                        flags |= self.parseMenuFlagToken();
                    }
                }

                try self.expectBlockStart();
                const children = try self.parseMenuItems(is_ex);
                try self.expectBlockEnd();

                try list.append(self.allocator, .{
                    .kind = .popup,
                    .text = text,
                    .id = id,
                    .flags = flags,
                    .ex_type = ex_type,
                    .ex_state = ex_state,
                    .help_id = help_id,
                    .children = children,
                });
            } else if (self.match(.kw_menuitem)) {
                if (self.match(.kw_separator)) {
                    try list.append(self.allocator, .{
                        .kind = .separator,
                        .text = try self.allocator.dupe(u8, ""),
                        .ex_type = 0x00000800, // MFT_SEPARATOR
                    });
                } else {
                    const text = try self.parseStringConcat();
                    errdefer self.allocator.free(text);
                    var id: u32 = 0;
                    var flags: u16 = 0;
                    var ex_type: u32 = 0;
                    var ex_state: u32 = 0;

                    if (is_ex) {
                        if (self.match(.comma)) {
                            if (self.peek().kind != .comma) {
                                id = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                            }
                            if (self.match(.comma)) {
                                if (self.peek().kind != .comma) {
                                    ex_type = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                                }
                                if (self.match(.comma)) {
                                    ex_state = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                                }
                            }
                        }
                    } else {
                        try self.expectComma();
                        id = @truncate(@as(u64, @bitCast(try self.parseExpr())));
                        while (self.match(.comma)) {
                            flags |= self.parseMenuFlagToken();
                        }
                    }

                    try list.append(self.allocator, .{
                        .kind = .item,
                        .text = text,
                        .id = id,
                        .flags = flags,
                        .ex_type = ex_type,
                        .ex_state = ex_state,
                    });
                }
            } else {
                return error.UnexpectedToken;
            }
        }

        return try list.toOwnedSlice(self.allocator);
    }

    fn parseMenuFlagToken(self: *Parser) u16 {
        const tok = self.peek();
        const flag: ?u16 = switch (tok.kind) {
            .kw_checked => ast.MenuFlags.CHECKED,
            .kw_grayed => ast.MenuFlags.GRAYED,
            .kw_inactive => ast.MenuFlags.INACTIVE,
            .kw_help => ast.MenuFlags.HELP,
            .kw_menubarbreak => ast.MenuFlags.MENUBARBREAK,
            .kw_menubreak => ast.MenuFlags.MENUBREAK,
            else => null,
        };
        if (flag) |f| {
            _ = self.advance();
            return f;
        }
        return 0;
    }

    // ---- ACCELERATORS ----

    fn parseAccelerators(self: *Parser, name: ast.ResourceNameOrId) ParseError!ast.Accelerators {
        const mem_flags = self.parseMemoryFlags(ast.MemoryFlags.DEFAULT_STD);
        var lang = self.current_lang;
        try self.parseOptionalResourceAttributes(&lang);
        try self.expectBlockStart();

        var entries: std.ArrayList(ast.AccelEntry) = .empty;
        errdefer entries.deinit(self.allocator);

        while (!self.isBlockEnd()) {
            if (self.peek().kind == .eof) return error.UnexpectedEof;
            var key: u16 = 0;
            var flags: u16 = 0;

            if (self.peek().kind == .string_lit or self.peek().kind == .wide_string_lit) {
                const s = try self.parseStringConcat();
                defer self.allocator.free(s);
                if (s.len >= 2 and s[0] == '^') {
                    // "^C" -> ASCII Ctrl+C (0x03)
                    key = @as(u16, std.ascii.toUpper(s[1]) - '@');
                } else if (s.len >= 1) {
                    key = s[0];
                }
            } else {
                key = @truncate(@as(u64, @bitCast(try self.parseExpr())));
            }

            try self.expectComma();
            const cmd_id: u16 = @truncate(@as(u64, @bitCast(try self.parseExpr())));

            while (self.match(.comma)) {
                switch (self.peek().kind) {
                    .kw_virtkey => {
                        flags |= ast.AccelFlags.VIRTKEY;
                        _ = self.advance();
                    },
                    .kw_ascii => {
                        flags &= ~ast.AccelFlags.VIRTKEY;
                        _ = self.advance();
                    },
                    .kw_noinvert => {
                        flags |= ast.AccelFlags.NOINVERT;
                        _ = self.advance();
                    },
                    .kw_shift => {
                        flags |= ast.AccelFlags.SHIFT;
                        _ = self.advance();
                    },
                    .kw_control => {
                        flags |= ast.AccelFlags.CONTROL;
                        _ = self.advance();
                    },
                    .kw_alt => {
                        flags |= ast.AccelFlags.ALT;
                        _ = self.advance();
                    },
                    else => return error.UnexpectedToken,
                }
            }

            try entries.append(self.allocator, .{
                .flags = flags,
                .key = key,
                .id = cmd_id,
            });
        }
        try self.expectBlockEnd();

        return .{
            .name = name,
            .entries = try entries.toOwnedSlice(self.allocator),
            .language = lang,
            .mem_flags = mem_flags,
        };
    }

    // ---- RCDATA & Custom Resources ----

    fn parseRcData(self: *Parser, name: ast.ResourceNameOrId, res_type: ast.ResourceNameOrId) ParseError!ast.Resource {
        const mem_flags = self.parseMemoryFlags(ast.MemoryFlags.DEFAULT_DATA);
        var lang = self.current_lang;
        try self.parseOptionalResourceAttributes(&lang);

        if (self.isBlockStart()) {
            const bytes = try self.parseRawBlockBytes();
            return .{
                .raw_data = .{
                    .name = name,
                    .res_type = res_type,
                    .data = bytes,
                    .language = lang,
                    .mem_flags = mem_flags,
                },
            };
        }

        const file_path = try self.parseStringConcat();
        var rt = res_type;
        rt.deinit(self.allocator);
        return .{
            .binary_asset = .{
                .name = name,
                .kind = .rcdata,
                .file_path = file_path,
                .language = lang,
                .mem_flags = mem_flags,
            },
        };
    }

    fn parseBinaryAsset(self: *Parser, name: ast.ResourceNameOrId, kind: ast.BinaryAssetKind) ParseError!ast.BinaryAsset {
        const mem_flags = self.parseMemoryFlags(ast.MemoryFlags.DEFAULT_DATA);
        var lang = self.current_lang;
        try self.parseOptionalResourceAttributes(&lang);

        if (self.isBlockStart()) {
            const bytes = try self.parseRawBlockBytes();
            return .{
                .name = name,
                .kind = kind,
                .inline_data = bytes,
                .language = lang,
                .mem_flags = mem_flags,
            };
        }

        const file_path = try self.parseStringConcat();
        return .{
            .name = name,
            .kind = kind,
            .file_path = file_path,
            .language = lang,
            .mem_flags = mem_flags,
        };
    }

    fn parseRawBlockBytes(self: *Parser) ParseError![]u8 {
        try self.expectBlockStart();
        var data: std.ArrayList(u8) = .empty;
        errdefer data.deinit(self.allocator);

        while (!self.isBlockEnd()) {
            if (self.peek().kind == .eof) return error.UnexpectedEof;
            if (self.match(.comma)) continue;

            const tok = self.peek();
            if (tok.kind == .string_lit) {
                _ = self.advance();
                if (tok.str_val) |s| try data.appendSlice(self.allocator, s);
            } else if (tok.kind == .wide_string_lit) {
                _ = self.advance();
                if (tok.str_val) |s| {
                    var view = std.unicode.Utf8View.initUnchecked(s);
                    var it = view.iterator();
                    while (it.nextCodepoint()) |cp| {
                        var b: [2]u8 = undefined;
                        std.mem.writeInt(u16, &b, @truncate(cp), .little);
                        try data.appendSlice(self.allocator, &b);
                    }
                }
            } else {
                const is_long = (tok.kind == .int_lit and tok.is_long);
                const val = try self.parseExpr();
                if (is_long) {
                    var b: [4]u8 = undefined;
                    std.mem.writeInt(u32, &b, @truncate(@as(u64, @bitCast(val))), .little);
                    try data.appendSlice(self.allocator, &b);
                } else {
                    var b: [2]u8 = undefined;
                    std.mem.writeInt(u16, &b, @truncate(@as(u64, @bitCast(val))), .little);
                    try data.appendSlice(self.allocator, &b);
                }
            }
        }
        try self.expectBlockEnd();
        return try data.toOwnedSlice(self.allocator);
    }
};

pub fn parse(allocator: std.mem.Allocator, tokens: []const lexer.Token, options: ParseOptions) ParseError!ast.ResourceScript {
    var p = Parser{
        .allocator = allocator,
        .tokens = tokens,
        .pos = 0,
        .current_lang = options.default_language,
    };
    return try p.parseScript();
}
