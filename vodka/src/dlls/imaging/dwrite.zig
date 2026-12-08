// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch dwrite.dll — DirectWrite Typography & Text Layout Engine.
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("imaging_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const abi = core.abi;
const utf16 = core.utf16;
const win_cc = core.win_cc;
const DllBool = core.DllBool;

// ============================================================================
// DirectWrite GUIDs & Structs
// ============================================================================

pub const IID_IDWriteFactory = abi.Guid{
    .data1 = 0xb859ee5a,
    .data2 = 0xd838,
    .data3 = 0x4b5b,
    .data4 = .{ 0xa2, 0xe8, 0x1a, 0xdc, 0x7d, 0x93, 0xdb, 0x48 },
};

pub const IID_IDWriteFontCollection = abi.Guid{
    .data1 = 0xa84cee02,
    .data2 = 0x3eea,
    .data3 = 0x4eee,
    .data4 = .{ 0xa8, 0x27, 0x87, 0xc1, 0xa0, 0x2a, 0x0f, 0xcc },
};

pub const IID_IDWriteFontFamily = abi.Guid{
    .data1 = 0xda20d8ef,
    .data2 = 0x812a,
    .data3 = 0x4c43,
    .data4 = .{ 0x98, 0x02, 0x62, 0xec, 0x4a, 0xbd, 0x7a, 0xdd },
};

pub const IID_IDWriteFont = abi.Guid{
    .data1 = 0xacd16696,
    .data2 = 0x8c14,
    .data3 = 0x4f5d,
    .data4 = .{ 0x87, 0x7e, 0xfe, 0x3f, 0xc1, 0xd3, 0x27, 0x37 },
};

pub const IID_IDWriteFontFace = abi.Guid{
    .data1 = 0x5f49804d,
    .data2 = 0x7024,
    .data3 = 0x4d43,
    .data4 = .{ 0xbf, 0xa9, 0xd2, 0x59, 0x84, 0xf5, 0x38, 0x49 },
};

pub const IID_IDWriteTextFormat = abi.Guid{
    .data1 = 0x9c906818,
    .data2 = 0x31d7,
    .data3 = 0x4fd3,
    .data4 = .{ 0xa1, 0x51, 0x7c, 0x5e, 0x22, 0x5d, 0xb5, 0x5a },
};

pub const IID_IDWriteTextLayout = abi.Guid{
    .data1 = 0x53737037,
    .data2 = 0x6d14,
    .data3 = 0x410b,
    .data4 = .{ 0x9b, 0xfe, 0x0b, 0x18, 0x2b, 0xb7, 0x09, 0x61 },
};

pub const IID_IDWriteTypography = abi.Guid{
    .data1 = 0x55f1112b,
    .data2 = 0x1dc2,
    .data3 = 0x4b3c,
    .data4 = .{ 0x95, 0x41, 0xf4, 0x68, 0x94, 0xed, 0x85, 0xb6 },
};

pub const IID_IDWriteRenderingParams = abi.Guid{
    .data1 = 0x2f0da53a,
    .data2 = 0x2add,
    .data3 = 0x47cd,
    .data4 = .{ 0x82, 0xee, 0xd9, 0xec, 0x34, 0x68, 0x8e, 0x75 },
};

pub const IID_IDWriteGdiInterop = abi.Guid{
    .data1 = 0x1edd9491,
    .data2 = 0x9853,
    .data3 = 0x4299,
    .data4 = .{ 0x89, 0x8f, 0x64, 0x32, 0x98, 0x3b, 0x6f, 0x3a },
};

pub const DWRITE_FONT_METRICS = extern struct {
    designUnitsPerEm: u16 = core.FALLBACK_UPEM,
    ascent: u16 = core.FALLBACK_ASCENT,
    descent: u16 = core.FALLBACK_DESCENT,
    lineGap: i16 = core.FALLBACK_LINE_GAP,
    capHeight: u16 = core.FALLBACK_CAP_HEIGHT,
    xHeight: u16 = core.FALLBACK_X_HEIGHT,
    underlinePosition: i16 = -150,
    underlineThickness: u16 = 100,
    strikethroughPosition: i16 = 520,
    strikethroughThickness: u16 = 100,
};

pub const DWRITE_GLYPH_METRICS = extern struct {
    leftSideBearing: i32 = 0,
    advanceWidth: u32 = 1024,
    rightSideBearing: i32 = 0,
    topSideBearing: i32 = 0,
    advanceHeight: u32 = core.FALLBACK_UPEM,
    bottomSideBearing: i32 = 0,
    verticalOriginY: i32 = core.FALLBACK_ASCENT,
};

pub const DWRITE_TEXT_METRICS = extern struct {
    left: f32 = 0,
    top: f32 = 0,
    width: f32 = 0,
    widthIncludingTrailingWhitespace: f32 = 0,
    height: f32 = 0,
    layoutWidth: f32 = 0,
    layoutHeight: f32 = 0,
    maxBidiReorderingDepth: u32 = 1,
    lineCount: u32 = 0,
};

pub const DWRITE_LINE_METRICS = extern struct {
    length: u32 = 0,
    trailingWhitespaceLength: u32 = 0,
    newlineLength: u32 = 0,
    height: f32 = 0,
    baseline: f32 = 0,
    isTrimmed: i32 = 0,
};

pub const DWRITE_HIT_TEST_METRICS = extern struct {
    textPosition: u32 = 0,
    length: u32 = 1,
    left: f32 = 0,
    top: f32 = 0,
    width: f32 = 0,
    height: f32 = 0,
    bidiLevel: u32 = 0,
    isText: i32 = 1,
    isTrimmed: i32 = 0,
};

pub const DWRITE_FONT_FEATURE = extern struct {
    nameTag: u32 = 0,
    parameter: u32 = 0,
};

pub const DWRITE_TEXT_RANGE = extern struct {
    startPosition: u32 = 0,
    length: u32 = 0,
};

pub const DWRITE_TRIMMING = extern struct {
    granularity: u32 = 0,
    delimiter: u32 = 0,
    delimiterCount: u32 = 0,
};

pub const LOGFONTW = extern struct {
    lfHeight: i32 = -16,
    lfWidth: i32 = 0,
    lfEscapement: i32 = 0,
    lfOrientation: i32 = 0,
    lfWeight: i32 = 400,
    lfItalic: u8 = 0,
    lfUnderline: u8 = 0,
    lfStrikeOut: u8 = 0,
    lfCharSet: u8 = 1,
    lfOutPrecision: u8 = 0,
    lfClipPrecision: u8 = 0,
    lfQuality: u8 = 0,
    lfPitchAndFamily: u8 = 0,
    lfFaceName: [32]u16 = std.mem.zeroes([32]u16),
};

// ============================================================================
// Built-in System Font Catalog
// ============================================================================

const SystemFontSpec = struct {
    name: []const u8,
    monospace: bool,
    weight: u32,
};

// Keep classic desktop families deterministically indexed for DirectWrite queries.
const SYSTEM_FONTS = [_]SystemFontSpec{
    .{ .name = "Segoe UI", .monospace = false, .weight = 400 },
    .{ .name = "Arial", .monospace = false, .weight = 400 },
    .{ .name = "Consolas", .monospace = true, .weight = 400 },
    .{ .name = "Times New Roman", .monospace = false, .weight = 400 },
    .{ .name = "Courier New", .monospace = true, .weight = 400 },
};

fn isMonospaceFamilyName(w: []const u16) bool {
    return utf16.eqlUtf16IgnoreCaseAscii(w, "Consolas") or
        utf16.eqlUtf16IgnoreCaseAscii(w, "Courier New") or
        utf16.eqlUtf16IgnoreCaseAscii(w, "Lucida Console");
}

// ============================================================================
// COM Vtables
// ============================================================================

pub const IDWriteLocalizedStringsVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCount: *const fn (*anyopaque) callconv(win_cc) u32,
    FindLocaleName: *const fn (*anyopaque, ?[*:0]const u16, ?*u32, ?*i32) callconv(win_cc) i32,
    GetLocaleNameLength: *const fn (*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    GetLocaleName: *const fn (*anyopaque, u32, ?[*]u16, u32) callconv(win_cc) i32,
    GetStringLength: *const fn (*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    GetString: *const fn (*anyopaque, u32, ?[*]u16, u32) callconv(win_cc) i32,
};

pub const IDWriteFontFaceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetType: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFiles: *const fn (*anyopaque, ?*u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetIndex: *const fn (*anyopaque) callconv(win_cc) u32,
    GetSimulations: *const fn (*anyopaque) callconv(win_cc) u32,
    IsSymbolFont: *const fn (*anyopaque) callconv(win_cc) i32,
    GetMetrics: *const fn (*anyopaque, ?*DWRITE_FONT_METRICS) callconv(win_cc) void,
    GetGlyphCount: *const fn (*anyopaque) callconv(win_cc) u16,
    GetDesignGlyphMetrics: *const fn (*anyopaque, ?[*]const u16, u32, ?[*]DWRITE_GLYPH_METRICS, i32) callconv(win_cc) i32,
    GetGlyphIndices: *const fn (*anyopaque, ?[*]const u32, u32, ?[*]u16) callconv(win_cc) i32,
    TryGetFontTable: *const fn (*anyopaque, u32, ?*?*const anyopaque, ?*u32, ?*?*anyopaque, ?*i32) callconv(win_cc) i32,
    ReleaseFontTable: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    GetGlyphRunOutline: *const fn (*anyopaque, f32, ?[*]const u16, ?[*]const f32, ?*const anyopaque, u32, i32, i32, ?*anyopaque) callconv(win_cc) i32,
    GetRecommendedRenderingMode: *const fn (*anyopaque, f32, f32, u32, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    GetGdiCompatibleMetrics: *const fn (*anyopaque, f32, f32, ?*const core.Matrix3x2F, ?*DWRITE_FONT_METRICS) callconv(win_cc) i32,
    GetGdiCompatibleGlyphMetrics: *const fn (*anyopaque, f32, f32, ?*const core.Matrix3x2F, i32, ?[*]const u16, u32, ?[*]DWRITE_GLYPH_METRICS, i32) callconv(win_cc) i32,
};

pub const IDWriteFontVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFontFamily: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetWeight: *const fn (*anyopaque) callconv(win_cc) u32,
    GetStretch: *const fn (*anyopaque) callconv(win_cc) u32,
    GetStyle: *const fn (*anyopaque) callconv(win_cc) u32,
    IsSymbolFont: *const fn (*anyopaque) callconv(win_cc) i32,
    GetFaceNames: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetInformationalStrings: *const fn (*anyopaque, u32, *?*anyopaque, ?*i32) callconv(win_cc) i32,
    GetSimulations: *const fn (*anyopaque) callconv(win_cc) u32,
    GetMetrics: *const fn (*anyopaque, ?*DWRITE_FONT_METRICS) callconv(win_cc) void,
    HasCharacter: *const fn (*anyopaque, u32, ?*i32) callconv(win_cc) i32,
    CreateFontFace: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const IDWriteFontFamilyVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFontCollection: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetFontCount: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFont: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    GetFamilyNames: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetFirstMatchingFont: *const fn (*anyopaque, u32, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetMatchingFonts: *const fn (*anyopaque, u32, u32, u32, *?*anyopaque) callconv(win_cc) i32,
};

pub const IDWriteFontCollectionVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFontFamilyCount: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFontFamily: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    FindFamilyName: *const fn (*anyopaque, ?[*:0]const u16, ?*u32, ?*i32) callconv(win_cc) i32,
    GetFontFromFontFace: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const IDWriteTypographyVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    AddFontFeature: *const fn (*anyopaque, DWRITE_FONT_FEATURE) callconv(win_cc) i32,
    GetFontFeatureCount: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFontFeature: *const fn (*anyopaque, u32, ?*DWRITE_FONT_FEATURE) callconv(win_cc) i32,
};

pub const IDWriteRenderingParamsVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetGamma: *const fn (*anyopaque) callconv(win_cc) f32,
    GetEnhancedContrast: *const fn (*anyopaque) callconv(win_cc) f32,
    GetClearTypeLevel: *const fn (*anyopaque) callconv(win_cc) f32,
    GetPixelGeometry: *const fn (*anyopaque) callconv(win_cc) u32,
    GetRenderingMode: *const fn (*anyopaque) callconv(win_cc) u32,
};

pub const IDWriteGdiInteropVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateFontFromLOGFONT: *const fn (*anyopaque, ?*const LOGFONTW, *?*anyopaque) callconv(win_cc) i32,
    ConvertFontToLOGFONT: *const fn (*anyopaque, ?*anyopaque, ?*LOGFONTW, ?*i32) callconv(win_cc) i32,
    ConvertFontFaceToLOGFONT: *const fn (*anyopaque, ?*anyopaque, ?*LOGFONTW) callconv(win_cc) i32,
    CreateFontFaceFromHdc: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateBitmapRenderTarget: *const fn (*anyopaque, ?*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
};

pub const IDWriteTextFormatVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetTextAlignment: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetParagraphAlignment: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetWordWrapping: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetReadingDirection: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetFlowDirection: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetIncrementalTabStop: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    SetTrimming: *const fn (*anyopaque, ?*const DWRITE_TRIMMING, ?*anyopaque) callconv(win_cc) i32,
    SetLineSpacing: *const fn (*anyopaque, u32, f32, f32) callconv(win_cc) i32,
    GetTextAlignment: *const fn (*anyopaque) callconv(win_cc) u32,
    GetParagraphAlignment: *const fn (*anyopaque) callconv(win_cc) u32,
    GetWordWrapping: *const fn (*anyopaque) callconv(win_cc) u32,
    GetReadingDirection: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFlowDirection: *const fn (*anyopaque) callconv(win_cc) u32,
    GetIncrementalTabStop: *const fn (*anyopaque) callconv(win_cc) f32,
    GetTrimming: *const fn (*anyopaque, ?*DWRITE_TRIMMING, ?*?*anyopaque) callconv(win_cc) i32,
    GetLineSpacing: *const fn (*anyopaque, ?*u32, ?*f32, ?*f32) callconv(win_cc) i32,
    GetFontCollection: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetFontFamilyNameLength: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFontFamilyName: *const fn (*anyopaque, ?[*]u16, u32) callconv(win_cc) i32,
    GetFontWeight: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFontStyle: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFontStretch: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFontSize: *const fn (*anyopaque) callconv(win_cc) f32,
    GetLocaleNameLength: *const fn (*anyopaque) callconv(win_cc) u32,
    GetLocaleName: *const fn (*anyopaque, ?[*]u16, u32) callconv(win_cc) i32,
};

pub const IDWriteTextLayoutVtbl = extern struct {
    // Inherits all IDWriteTextFormat methods
    base: IDWriteTextFormatVtbl,
    SetMaxWidth: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    SetMaxHeight: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    GetMaxWidth: *const fn (*anyopaque) callconv(win_cc) f32,
    GetMaxHeight: *const fn (*anyopaque) callconv(win_cc) f32,
    SetFontSizeRange: *const fn (*anyopaque, f32, DWRITE_TEXT_RANGE) callconv(win_cc) i32,
    SetFontWeightRange: *const fn (*anyopaque, u32, DWRITE_TEXT_RANGE) callconv(win_cc) i32,
    SetUnderline: *const fn (*anyopaque, i32, DWRITE_TEXT_RANGE) callconv(win_cc) i32,
    SetStrikethrough: *const fn (*anyopaque, i32, DWRITE_TEXT_RANGE) callconv(win_cc) i32,
    DetermineMinWidth: *const fn (*anyopaque, ?*f32) callconv(win_cc) i32,
    GetLineMetrics: *const fn (*anyopaque, ?[*]DWRITE_LINE_METRICS, u32, ?*u32) callconv(win_cc) i32,
    GetMetrics: *const fn (*anyopaque, ?*DWRITE_TEXT_METRICS) callconv(win_cc) i32,
    HitTestPoint: *const fn (*anyopaque, f32, f32, ?*i32, ?*i32, ?*DWRITE_HIT_TEST_METRICS) callconv(win_cc) i32,
    HitTestTextPosition: *const fn (*anyopaque, u32, i32, ?*f32, ?*f32, ?*DWRITE_HIT_TEST_METRICS) callconv(win_cc) i32,
    Draw: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, f32, f32) callconv(win_cc) i32,
};

pub const IDWriteFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetSystemFontCollection: *const fn (*anyopaque, *?*anyopaque, i32) callconv(win_cc) i32,
    CreateCustomFontCollection: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    RegisterFontCollectionLoader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    UnregisterFontCollectionLoader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreateFontFileReference: *const fn (*anyopaque, ?[*:0]const u16, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateCustomFontFileReference: *const fn (*anyopaque, ?*const anyopaque, u32, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateFontFace: *const fn (*anyopaque, u32, u32, ?*const ?*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateRenderingParams: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateMonitorRenderingParams: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateCustomRenderingParams: *const fn (*anyopaque, f32, f32, f32, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    RegisterFontFileLoader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    UnregisterFontFileLoader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreateTextFormat: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque, u32, u32, u32, f32, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    CreateTypography: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetGdiInterop: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateTextLayout: *const fn (*anyopaque, ?[*]const u16, u32, ?*anyopaque, f32, f32, *?*anyopaque) callconv(win_cc) i32,
    CreateGdiCompatibleTextLayout: *const fn (*anyopaque, ?[*]const u16, u32, ?*anyopaque, f32, f32, f32, ?*const core.Matrix3x2F, i32, *?*anyopaque) callconv(win_cc) i32,
    CreateEllipsisTrimmingSign: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateTextAnalyzer: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateNumberSubstitution: *const fn (*anyopaque, u32, ?[*:0]const u16, i32, *?*anyopaque) callconv(win_cc) i32,
    CreateGlyphRunAnalysis: *const fn (*anyopaque, ?*const anyopaque, f32, ?*const core.Matrix3x2F, u32, u32, f32, f32, *?*anyopaque) callconv(win_cc) i32,
};

// ============================================================================
// Object Definitions & Pools
// ============================================================================

const LocalizedStringsObj = extern struct {
    lpVtbl: *const IDWriteLocalizedStringsVtbl,
    family_index: u32 = 0,
};

const FontFaceObj = extern struct {
    lpVtbl: *const IDWriteFontFaceVtbl,
    family_index: u32 = 0,
};

const FontObj = extern struct {
    lpVtbl: *const IDWriteFontVtbl,
    family_index: u32 = 0,
};

const FontFamilyObj = extern struct {
    lpVtbl: *const IDWriteFontFamilyVtbl,
    family_index: u32 = 0,
};

const FontCollectionObj = extern struct {
    lpVtbl: *const IDWriteFontCollectionVtbl,
};

const RenderingParamsObj = extern struct {
    lpVtbl: *const IDWriteRenderingParamsVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 1,
    gamma: f32 = 1.8,
    enhanced_contrast: f32 = 0.5,
    cleartype_level: f32 = 1.0,
    pixel_geometry: u32 = 1, // RGB
    rendering_mode: u32 = 0,
};

const TypographyObj = extern struct {
    lpVtbl: *const IDWriteTypographyVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    count: u32 = 0,
    features: [16]DWRITE_FONT_FEATURE = std.mem.zeroes([16]DWRITE_FONT_FEATURE),
};

const GdiInteropObj = extern struct {
    lpVtbl: *const IDWriteGdiInteropVtbl,
};

const TextFormatData = extern struct {
    family_name: [64]u16 = std.mem.zeroes([64]u16),
    family_len: u32 = 0,
    locale_name: [32]u16 = std.mem.zeroes([32]u16),
    locale_len: u32 = 0,
    weight: u32 = 400,
    style: u32 = 0,
    stretch: u32 = 5,
    font_size: f32 = 16.0,
    text_alignment: u32 = 0,
    paragraph_alignment: u32 = 0,
    word_wrapping: u32 = 0, // 0 = wrap, 1 = no wrap
    reading_direction: u32 = 0,
    flow_direction: u32 = 0,
    tab_stop: f32 = 32.0,
    trimming: DWRITE_TRIMMING = .{},
    line_spacing_method: u32 = 0,
    line_spacing: f32 = 0,
    baseline: f32 = 0,
};

const TextFormatObj = extern struct {
    lpVtbl: *const IDWriteTextFormatVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    fmt: TextFormatData = .{},
};

const TextLayoutObj = extern struct {
    lpVtbl: *const IDWriteTextLayoutVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    fmt: TextFormatData = .{},
    max_width: f32 = 1000.0,
    max_height: f32 = 1000.0,
    text_len: u32 = 0,
    text: [1024]u16 = std.mem.zeroes([1024]u16),
};

const FactoryObj = extern struct {
    lpVtbl: *const IDWriteFactoryVtbl,
};

var g_lock = core.SpinLock{};
var g_formats: [32]TextFormatObj = undefined;
var g_layouts: [32]TextLayoutObj = undefined;
var g_typos: [16]TypographyObj = undefined;
var g_rparams: [16]RenderingParamsObj = undefined;
var g_pools_init: bool = false;

fn ensurePoolsLocked() void {
    if (!g_pools_init) {
        for (&g_formats) |*f| f.* = .{ .lpVtbl = &g_text_format_vtbl };
        for (&g_layouts) |*l| l.* = .{ .lpVtbl = &g_text_layout_vtbl };
        for (&g_typos) |*t| t.* = .{ .lpVtbl = &g_typo_vtbl };
        for (&g_rparams) |*r| r.* = .{ .lpVtbl = &g_rparams_vtbl };
        g_pools_init = true;
    }
}

fn staticAddRef(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn staticRelease(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

// --- LocalizedStrings ---

fn locQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = self;
    return abi.S_OK;
}

fn locGetCount(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

fn locFindLocaleName(_: *anyopaque, _: ?[*:0]const u16, idx: ?*u32, exists: ?*i32) callconv(win_cc) i32 {
    if (idx) |i| i.* = 0;
    if (exists) |e| e.* = 1;
    return abi.S_OK;
}

fn locGetLocaleNameLength(_: *anyopaque, index: u32, len: ?*u32) callconv(win_cc) i32 {
    if (index != 0) return abi.E_INVALIDARG;
    const out = len orelse return abi.E_POINTER;
    out.* = 5; // "en-US"
    return abi.S_OK;
}

fn locGetLocaleName(_: *anyopaque, index: u32, buf: ?[*]u16, size: u32) callconv(win_cc) i32 {
    if (index != 0) return abi.E_INVALIDARG;
    const dst = buf orelse return abi.E_POINTER;
    if (size < 6) return abi.E_INVALIDARG;
    _ = utf16.asciiToUtf16Buf("en-US", dst[0..size]);
    return abi.S_OK;
}

fn locGetStringLength(self: *anyopaque, index: u32, len: ?*u32) callconv(win_cc) i32 {
    if (index != 0) return abi.E_INVALIDARG;
    const out = len orelse return abi.E_POINTER;
    const obj: *const LocalizedStringsObj = @ptrCast(@alignCast(self));
    const spec = SYSTEM_FONTS[@min(@as(usize, obj.family_index), SYSTEM_FONTS.len - 1)];
    out.* = @intCast(spec.name.len);
    return abi.S_OK;
}

fn locGetString(self: *anyopaque, index: u32, buf: ?[*]u16, size: u32) callconv(win_cc) i32 {
    if (index != 0) return abi.E_INVALIDARG;
    const dst = buf orelse return abi.E_POINTER;
    const obj: *const LocalizedStringsObj = @ptrCast(@alignCast(self));
    const spec = SYSTEM_FONTS[@min(@as(usize, obj.family_index), SYSTEM_FONTS.len - 1)];
    if (size < spec.name.len + 1) return abi.E_INVALIDARG;
    _ = utf16.asciiToUtf16Buf(spec.name, dst[0..size]);
    return abi.S_OK;
}

const g_loc_vtbl = IDWriteLocalizedStringsVtbl{
    .QueryInterface = locQI,
    .AddRef = staticAddRef,
    .Release = staticRelease,
    .GetCount = locGetCount,
    .FindLocaleName = locFindLocaleName,
    .GetLocaleNameLength = locGetLocaleNameLength,
    .GetLocaleName = locGetLocaleName,
    .GetStringLength = locGetStringLength,
    .GetString = locGetString,
};

var g_loc_strings = [_]LocalizedStringsObj{
    .{ .lpVtbl = &g_loc_vtbl, .family_index = 0 },
    .{ .lpVtbl = &g_loc_vtbl, .family_index = 1 },
    .{ .lpVtbl = &g_loc_vtbl, .family_index = 2 },
    .{ .lpVtbl = &g_loc_vtbl, .family_index = 3 },
    .{ .lpVtbl = &g_loc_vtbl, .family_index = 4 },
};

// --- IDWriteFontFace ---

fn faceQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDWriteFontFace)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn faceGetType(_: *anyopaque) callconv(win_cc) u32 {
    return 2; // DWRITE_FONT_FACE_TYPE_TRUETYPE
}

fn faceGetFiles(_: *anyopaque, num_files: ?*u32, _: ?*?*anyopaque) callconv(win_cc) i32 {
    if (num_files) |n| n.* = 0;
    return abi.S_OK;
}

fn faceGetIndex(_: *anyopaque) callconv(win_cc) u32 {
    return 0;
}

fn faceGetSimulations(_: *anyopaque) callconv(win_cc) u32 {
    return 0;
}

fn faceIsSymbolFont(_: *anyopaque) callconv(win_cc) i32 {
    return 0;
}

fn faceGetMetrics(_: *anyopaque, out: ?*DWRITE_FONT_METRICS) callconv(win_cc) void {
    if (out) |m| m.* = .{};
}

fn faceGetGlyphCount(_: *anyopaque) callconv(win_cc) u16 {
    return 256;
}

fn faceGetDesignGlyphMetrics(self: *anyopaque, indices: ?[*]const u16, count: u32, metrics: ?[*]DWRITE_GLYPH_METRICS, _: i32) callconv(win_cc) i32 {
    const gids = indices orelse return abi.E_INVALIDARG;
    const out = metrics orelse return abi.E_POINTER;
    const obj: *const FontFaceObj = @ptrCast(@alignCast(self));
    const mono = SYSTEM_FONTS[@min(@as(usize, obj.family_index), SYSTEM_FONTS.len - 1)].monospace;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const adv = core.fallbackGlyphAdvanceDesign(gids[i], mono);
        out[i] = .{ .advanceWidth = adv };
    }
    return abi.S_OK;
}

fn faceGetGlyphIndices(_: *anyopaque, codepoints: ?[*]const u32, count: u32, out_gids: ?[*]u16) callconv(win_cc) i32 {
    const cps = codepoints orelse return abi.E_INVALIDARG;
    const out = out_gids orelse return abi.E_POINTER;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        out[i] = if (cps[i] < 0xFFFF) @intCast(cps[i]) else 0;
    }
    return abi.S_OK;
}

fn faceTryGetFontTable(_: *anyopaque, _: u32, data: ?*?*const anyopaque, size: ?*u32, ctx: ?*?*anyopaque, exists: ?*i32) callconv(win_cc) i32 {
    if (data) |d| d.* = null;
    if (size) |s| s.* = 0;
    if (ctx) |c| c.* = null;
    if (exists) |e| e.* = 0;
    return abi.S_OK;
}

fn faceReleaseFontTable(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {}

fn faceGetGlyphRunOutline(_: *anyopaque, _: f32, _: ?[*]const u16, _: ?[*]const f32, _: ?*const anyopaque, _: u32, _: i32, _: i32, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn faceGetRecommendedRenderingMode(_: *anyopaque, _: f32, _: f32, _: u32, _: ?*anyopaque, mode: ?*u32) callconv(win_cc) i32 {
    if (mode) |m| m.* = 4; // DWRITE_RENDERING_MODE_CLEARTYPE_NATURAL
    return abi.S_OK;
}

fn faceGetGdiMetrics(self: *anyopaque, _: f32, _: f32, _: ?*const core.Matrix3x2F, out: ?*DWRITE_FONT_METRICS) callconv(win_cc) i32 {
    faceGetMetrics(self, out);
    return abi.S_OK;
}

fn faceGetGdiGlyphMetrics(self: *anyopaque, _: f32, _: f32, _: ?*const core.Matrix3x2F, _: i32, indices: ?[*]const u16, count: u32, metrics: ?[*]DWRITE_GLYPH_METRICS, sideways: i32) callconv(win_cc) i32 {
    return faceGetDesignGlyphMetrics(self, indices, count, metrics, sideways);
}

const g_face_vtbl = IDWriteFontFaceVtbl{
    .QueryInterface = faceQI,
    .AddRef = staticAddRef,
    .Release = staticRelease,
    .GetType = faceGetType,
    .GetFiles = faceGetFiles,
    .GetIndex = faceGetIndex,
    .GetSimulations = faceGetSimulations,
    .IsSymbolFont = faceIsSymbolFont,
    .GetMetrics = faceGetMetrics,
    .GetGlyphCount = faceGetGlyphCount,
    .GetDesignGlyphMetrics = faceGetDesignGlyphMetrics,
    .GetGlyphIndices = faceGetGlyphIndices,
    .TryGetFontTable = faceTryGetFontTable,
    .ReleaseFontTable = faceReleaseFontTable,
    .GetGlyphRunOutline = faceGetGlyphRunOutline,
    .GetRecommendedRenderingMode = faceGetRecommendedRenderingMode,
    .GetGdiCompatibleMetrics = faceGetGdiMetrics,
    .GetGdiCompatibleGlyphMetrics = faceGetGdiGlyphMetrics,
};

var g_faces = [_]FontFaceObj{
    .{ .lpVtbl = &g_face_vtbl, .family_index = 0 },
    .{ .lpVtbl = &g_face_vtbl, .family_index = 1 },
    .{ .lpVtbl = &g_face_vtbl, .family_index = 2 },
    .{ .lpVtbl = &g_face_vtbl, .family_index = 3 },
    .{ .lpVtbl = &g_face_vtbl, .family_index = 4 },
};

// --- IDWriteFont ---

fn fontQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDWriteFont)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn fontGetFamily(self: *anyopaque, pp_fam: *?*anyopaque) callconv(win_cc) i32 {
    const obj: *const FontObj = @ptrCast(@alignCast(self));
    pp_fam.* = &g_families[@min(@as(usize, obj.family_index), g_families.len - 1)];
    return abi.S_OK;
}

fn fontGetWeight(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *const FontObj = @ptrCast(@alignCast(self));
    return SYSTEM_FONTS[@min(@as(usize, obj.family_index), SYSTEM_FONTS.len - 1)].weight;
}

fn fontGetStretch(_: *anyopaque) callconv(win_cc) u32 {
    return 5; // DWRITE_FONT_STRETCH_NORMAL
}

fn fontGetStyle(_: *anyopaque) callconv(win_cc) u32 {
    return 0; // DWRITE_FONT_STYLE_NORMAL
}

fn fontGetFaceNames(self: *anyopaque, pp_names: *?*anyopaque) callconv(win_cc) i32 {
    const obj: *const FontObj = @ptrCast(@alignCast(self));
    pp_names.* = &g_loc_strings[@min(@as(usize, obj.family_index), g_loc_strings.len - 1)];
    return abi.S_OK;
}

fn fontGetInfoStrings(self: *anyopaque, _: u32, pp_names: *?*anyopaque, exists: ?*i32) callconv(win_cc) i32 {
    if (exists) |e| e.* = 1;
    return fontGetFaceNames(self, pp_names);
}

fn fontHasCharacter(_: *anyopaque, cp: u32, exists: ?*i32) callconv(win_cc) i32 {
    if (exists) |e| e.* = if (cp >= 0x20 and cp <= 0xFFFF) 1 else 0;
    return abi.S_OK;
}

fn fontCreateFontFace(self: *anyopaque, pp_face: *?*anyopaque) callconv(win_cc) i32 {
    const obj: *const FontObj = @ptrCast(@alignCast(self));
    pp_face.* = &g_faces[@min(@as(usize, obj.family_index), g_faces.len - 1)];
    return abi.S_OK;
}

const g_font_vtbl = IDWriteFontVtbl{
    .QueryInterface = fontQI,
    .AddRef = staticAddRef,
    .Release = staticRelease,
    .GetFontFamily = fontGetFamily,
    .GetWeight = fontGetWeight,
    .GetStretch = fontGetStretch,
    .GetStyle = fontGetStyle,
    .IsSymbolFont = faceIsSymbolFont,
    .GetFaceNames = fontGetFaceNames,
    .GetInformationalStrings = fontGetInfoStrings,
    .GetSimulations = faceGetSimulations,
    .GetMetrics = faceGetMetrics,
    .HasCharacter = fontHasCharacter,
    .CreateFontFace = fontCreateFontFace,
};

var g_fonts = [_]FontObj{
    .{ .lpVtbl = &g_font_vtbl, .family_index = 0 },
    .{ .lpVtbl = &g_font_vtbl, .family_index = 1 },
    .{ .lpVtbl = &g_font_vtbl, .family_index = 2 },
    .{ .lpVtbl = &g_font_vtbl, .family_index = 3 },
    .{ .lpVtbl = &g_font_vtbl, .family_index = 4 },
};

// --- IDWriteFontFamily ---

fn famQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDWriteFontFamily)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn famGetCollection(_: *anyopaque, pp_col: *?*anyopaque) callconv(win_cc) i32 {
    pp_col.* = &g_sys_collection;
    return abi.S_OK;
}

fn famGetFontCount(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

fn famGetFont(self: *anyopaque, index: u32, pp_font: *?*anyopaque) callconv(win_cc) i32 {
    if (index != 0) {
        pp_font.* = null;
        return abi.E_INVALIDARG;
    }
    const obj: *const FontFamilyObj = @ptrCast(@alignCast(self));
    pp_font.* = &g_fonts[@min(@as(usize, obj.family_index), g_fonts.len - 1)];
    return abi.S_OK;
}

fn famGetFamilyNames(self: *anyopaque, pp_names: *?*anyopaque) callconv(win_cc) i32 {
    const obj: *const FontFamilyObj = @ptrCast(@alignCast(self));
    pp_names.* = &g_loc_strings[@min(@as(usize, obj.family_index), g_loc_strings.len - 1)];
    return abi.S_OK;
}

fn famGetFirstMatching(self: *anyopaque, _: u32, _: u32, _: u32, pp_font: *?*anyopaque) callconv(win_cc) i32 {
    return famGetFont(self, 0, pp_font);
}

fn famGetMatchingFonts(self: *anyopaque, _: u32, _: u32, _: u32, pp_list: *?*anyopaque) callconv(win_cc) i32 {
    pp_list.* = self;
    return abi.S_OK;
}

const g_family_vtbl = IDWriteFontFamilyVtbl{
    .QueryInterface = famQI,
    .AddRef = staticAddRef,
    .Release = staticRelease,
    .GetFontCollection = famGetCollection,
    .GetFontCount = famGetFontCount,
    .GetFont = famGetFont,
    .GetFamilyNames = famGetFamilyNames,
    .GetFirstMatchingFont = famGetFirstMatching,
    .GetMatchingFonts = famGetMatchingFonts,
};

var g_families = [_]FontFamilyObj{
    .{ .lpVtbl = &g_family_vtbl, .family_index = 0 },
    .{ .lpVtbl = &g_family_vtbl, .family_index = 1 },
    .{ .lpVtbl = &g_family_vtbl, .family_index = 2 },
    .{ .lpVtbl = &g_family_vtbl, .family_index = 3 },
    .{ .lpVtbl = &g_family_vtbl, .family_index = 4 },
};

// --- IDWriteFontCollection ---

fn colQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDWriteFontCollection)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn colGetFamilyCount(_: *anyopaque) callconv(win_cc) u32 {
    return SYSTEM_FONTS.len;
}

fn colGetFamily(_: *anyopaque, index: u32, pp_fam: *?*anyopaque) callconv(win_cc) i32 {
    if (index >= g_families.len) {
        pp_fam.* = null;
        return abi.E_INVALIDARG;
    }
    pp_fam.* = &g_families[index];
    return abi.S_OK;
}

fn colFindFamilyName(_: *anyopaque, name: ?[*:0]const u16, idx_out: ?*u32, exists_out: ?*i32) callconv(win_cc) i32 {
    const wlen = utf16.lenW(name);
    if (wlen > 0) {
        const slice = name.?[0..wlen];
        for (SYSTEM_FONTS, 0..) |spec, i| {
            if (utf16.eqlUtf16IgnoreCaseAscii(slice, spec.name)) {
                if (idx_out) |o| o.* = @intCast(i);
                if (exists_out) |e| e.* = 1;
                return abi.S_OK;
            }
        }
    }
    if (idx_out) |o| o.* = 0xFFFF_FFFF;
    if (exists_out) |e| e.* = 0;
    return abi.S_OK;
}

fn colGetFontFromFace(_: *anyopaque, face_ptr: ?*anyopaque, pp_font: *?*anyopaque) callconv(win_cc) i32 {
    if (face_ptr) |fp| {
        const f: *const FontFaceObj = @ptrCast(@alignCast(fp));
        pp_font.* = &g_fonts[@min(@as(usize, f.family_index), g_fonts.len - 1)];
        return abi.S_OK;
    }
    pp_font.* = null;
    return abi.E_INVALIDARG;
}

const g_collection_vtbl = IDWriteFontCollectionVtbl{
    .QueryInterface = colQI,
    .AddRef = staticAddRef,
    .Release = staticRelease,
    .GetFontFamilyCount = colGetFamilyCount,
    .GetFontFamily = colGetFamily,
    .FindFamilyName = colFindFamilyName,
    .GetFontFromFontFace = colGetFontFromFace,
};

var g_sys_collection = FontCollectionObj{ .lpVtbl = &g_collection_vtbl };

// --- IDWriteTypography ---

fn typoQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDWriteTypography)) {
        _ = typoAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn typoAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const t: *TypographyObj = @ptrCast(@alignCast(self));
    t.ref_count += 1;
    return t.ref_count;
}

fn typoRelease(self: *anyopaque) callconv(win_cc) u32 {
    const t: *TypographyObj = @ptrCast(@alignCast(self));
    if (t.ref_count > 0) t.ref_count -= 1;
    if (t.ref_count == 0) t.in_use = 0;
    return t.ref_count;
}

fn typoAddFeature(self: *anyopaque, feat: DWRITE_FONT_FEATURE) callconv(win_cc) i32 {
    const t: *TypographyObj = @ptrCast(@alignCast(self));
    if (t.count >= t.features.len) return abi.E_OUTOFMEMORY;
    t.features[t.count] = feat;
    t.count += 1;
    return abi.S_OK;
}

fn typoGetCount(self: *anyopaque) callconv(win_cc) u32 {
    const t: *const TypographyObj = @ptrCast(@alignCast(self));
    return t.count;
}

fn typoGetFeature(self: *anyopaque, index: u32, out: ?*DWRITE_FONT_FEATURE) callconv(win_cc) i32 {
    const t: *const TypographyObj = @ptrCast(@alignCast(self));
    const dst = out orelse return abi.E_POINTER;
    if (index >= t.count) return abi.E_INVALIDARG;
    dst.* = t.features[index];
    return abi.S_OK;
}

const g_typo_vtbl = IDWriteTypographyVtbl{
    .QueryInterface = typoQI,
    .AddRef = typoAddRef,
    .Release = typoRelease,
    .AddFontFeature = typoAddFeature,
    .GetFontFeatureCount = typoGetCount,
    .GetFontFeature = typoGetFeature,
};

// --- IDWriteRenderingParams ---

fn rpQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDWriteRenderingParams)) {
        _ = rpAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn rpAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const r: *RenderingParamsObj = @ptrCast(@alignCast(self));
    r.ref_count += 1;
    return r.ref_count;
}

fn rpRelease(self: *anyopaque) callconv(win_cc) u32 {
    const r: *RenderingParamsObj = @ptrCast(@alignCast(self));
    if (r.ref_count > 0) r.ref_count -= 1;
    if (r.ref_count == 0) r.in_use = 0;
    return r.ref_count;
}

fn rpGetGamma(self: *anyopaque) callconv(win_cc) f32 {
    return (@as(*const RenderingParamsObj, @ptrCast(@alignCast(self)))).gamma;
}
fn rpGetContrast(self: *anyopaque) callconv(win_cc) f32 {
    return (@as(*const RenderingParamsObj, @ptrCast(@alignCast(self)))).enhanced_contrast;
}
fn rpGetClearType(self: *anyopaque) callconv(win_cc) f32 {
    return (@as(*const RenderingParamsObj, @ptrCast(@alignCast(self)))).cleartype_level;
}
fn rpGetPixelGeom(self: *anyopaque) callconv(win_cc) u32 {
    return (@as(*const RenderingParamsObj, @ptrCast(@alignCast(self)))).pixel_geometry;
}
fn rpGetMode(self: *anyopaque) callconv(win_cc) u32 {
    return (@as(*const RenderingParamsObj, @ptrCast(@alignCast(self)))).rendering_mode;
}

const g_rparams_vtbl = IDWriteRenderingParamsVtbl{
    .QueryInterface = rpQI,
    .AddRef = rpAddRef,
    .Release = rpRelease,
    .GetGamma = rpGetGamma,
    .GetEnhancedContrast = rpGetContrast,
    .GetClearTypeLevel = rpGetClearType,
    .GetPixelGeometry = rpGetPixelGeom,
    .GetRenderingMode = rpGetMode,
};

// --- IDWriteGdiInterop ---

fn gdiQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDWriteGdiInterop)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn gdiCreateFontFromLogfont(_: *anyopaque, lf: ?*const LOGFONTW, pp_font: *?*anyopaque) callconv(win_cc) i32 {
    var idx: usize = 0;
    if (lf) |l| {
        const wlen = utf16.lenW(@ptrCast(&l.lfFaceName));
        if (wlen > 0) {
            for (SYSTEM_FONTS, 0..) |spec, i| {
                if (utf16.eqlUtf16IgnoreCaseAscii(l.lfFaceName[0..wlen], spec.name)) {
                    idx = i;
                    break;
                }
            }
        }
    }
    pp_font.* = &g_fonts[idx];
    return abi.S_OK;
}

fn gdiConvertFontToLogfont(_: *anyopaque, font_ptr: ?*anyopaque, lf: ?*LOGFONTW, is_sys: ?*i32) callconv(win_cc) i32 {
    const out = lf orelse return abi.E_POINTER;
    out.* = .{};
    var idx: usize = 0;
    if (font_ptr) |fp| {
        const f: *const FontObj = @ptrCast(@alignCast(fp));
        idx = @min(@as(usize, f.family_index), SYSTEM_FONTS.len - 1);
    }
    _ = utf16.asciiToUtf16Buf(SYSTEM_FONTS[idx].name, &out.lfFaceName);
    out.lfWeight = @intCast(SYSTEM_FONTS[idx].weight);
    if (is_sys) |s| s.* = 1;
    return abi.S_OK;
}

fn gdiConvertFaceToLogfont(_: *anyopaque, face_ptr: ?*anyopaque, lf: ?*LOGFONTW) callconv(win_cc) i32 {
    const out = lf orelse return abi.E_POINTER;
    out.* = .{};
    var idx: usize = 0;
    if (face_ptr) |fp| {
        const f: *const FontFaceObj = @ptrCast(@alignCast(fp));
        idx = @min(@as(usize, f.family_index), SYSTEM_FONTS.len - 1);
    }
    _ = utf16.asciiToUtf16Buf(SYSTEM_FONTS[idx].name, &out.lfFaceName);
    return abi.S_OK;
}

fn gdiCreateFaceFromHdc(_: *anyopaque, _: ?*anyopaque, pp_face: *?*anyopaque) callconv(win_cc) i32 {
    pp_face.* = &g_faces[0];
    return abi.S_OK;
}

fn gdiCreateBitmapRT(_: *anyopaque, _: ?*anyopaque, _: u32, _: u32, pp_rt: *?*anyopaque) callconv(win_cc) i32 {
    pp_rt.* = &g_gdi_interop;
    return abi.S_OK;
}

const g_gdi_interop_vtbl = IDWriteGdiInteropVtbl{
    .QueryInterface = gdiQI,
    .AddRef = staticAddRef,
    .Release = staticRelease,
    .CreateFontFromLOGFONT = gdiCreateFontFromLogfont,
    .ConvertFontToLOGFONT = gdiConvertFontToLogfont,
    .ConvertFontFaceToLOGFONT = gdiConvertFaceToLogfont,
    .CreateFontFaceFromHdc = gdiCreateFaceFromHdc,
    .CreateBitmapRenderTarget = gdiCreateBitmapRT,
};

var g_gdi_interop = GdiInteropObj{ .lpVtbl = &g_gdi_interop_vtbl };

// --- IDWriteTextFormat & IDWriteTextLayout Shared Format Methods ---
// Both TextFormatObj and TextLayoutObj place `in_use`, `ref_count`, `fmt` at identical offsets!

fn fmtOf(self: *anyopaque) *TextFormatData {
    const tf: *TextFormatObj = @ptrCast(@alignCast(self));
    return &tf.fmt;
}

fn tfQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDWriteTextFormat)) {
        _ = tfAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn tlQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDWriteTextFormat) or id.eql(IID_IDWriteTextLayout)) {
        _ = tfAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn tfAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const tf: *TextFormatObj = @ptrCast(@alignCast(self));
    tf.ref_count += 1;
    return tf.ref_count;
}

fn tfRelease(self: *anyopaque) callconv(win_cc) u32 {
    const tf: *TextFormatObj = @ptrCast(@alignCast(self));
    if (tf.ref_count > 0) tf.ref_count -= 1;
    if (tf.ref_count == 0) tf.in_use = 0;
    return tf.ref_count;
}

fn tfSetTextAlign(self: *anyopaque, v: u32) callconv(win_cc) i32 {
    fmtOf(self).text_alignment = v;
    return abi.S_OK;
}
fn tfSetParaAlign(self: *anyopaque, v: u32) callconv(win_cc) i32 {
    fmtOf(self).paragraph_alignment = v;
    return abi.S_OK;
}
fn tfSetWordWrap(self: *anyopaque, v: u32) callconv(win_cc) i32 {
    fmtOf(self).word_wrapping = v;
    return abi.S_OK;
}
fn tfSetReadDir(self: *anyopaque, v: u32) callconv(win_cc) i32 {
    fmtOf(self).reading_direction = v;
    return abi.S_OK;
}
fn tfSetFlowDir(self: *anyopaque, v: u32) callconv(win_cc) i32 {
    fmtOf(self).flow_direction = v;
    return abi.S_OK;
}
fn tfSetTabStop(self: *anyopaque, v: f32) callconv(win_cc) i32 {
    fmtOf(self).tab_stop = v;
    return abi.S_OK;
}
fn tfSetTrimming(self: *anyopaque, tr: ?*const DWRITE_TRIMMING, _: ?*anyopaque) callconv(win_cc) i32 {
    if (tr) |t| fmtOf(self).trimming = t.*;
    return abi.S_OK;
}
fn tfSetLineSpacing(self: *anyopaque, m: u32, ls: f32, bl: f32) callconv(win_cc) i32 {
    const f = fmtOf(self);
    f.line_spacing_method = m;
    f.line_spacing = ls;
    f.baseline = bl;
    return abi.S_OK;
}
fn tfGetTextAlign(self: *anyopaque) callconv(win_cc) u32 {
    return fmtOf(self).text_alignment;
}
fn tfGetParaAlign(self: *anyopaque) callconv(win_cc) u32 {
    return fmtOf(self).paragraph_alignment;
}
fn tfGetWordWrap(self: *anyopaque) callconv(win_cc) u32 {
    return fmtOf(self).word_wrapping;
}
fn tfGetReadDir(self: *anyopaque) callconv(win_cc) u32 {
    return fmtOf(self).reading_direction;
}
fn tfGetFlowDir(self: *anyopaque) callconv(win_cc) u32 {
    return fmtOf(self).flow_direction;
}
fn tfGetTabStop(self: *anyopaque) callconv(win_cc) f32 {
    return fmtOf(self).tab_stop;
}
fn tfGetTrimming(self: *anyopaque, tr: ?*DWRITE_TRIMMING, sign: ?*?*anyopaque) callconv(win_cc) i32 {
    if (tr) |t| t.* = fmtOf(self).trimming;
    if (sign) |s| s.* = null;
    return abi.S_OK;
}
fn tfGetLineSpacing(self: *anyopaque, m: ?*u32, ls: ?*f32, bl: ?*f32) callconv(win_cc) i32 {
    const f = fmtOf(self);
    if (m) |o| o.* = f.line_spacing_method;
    if (ls) |o| o.* = f.line_spacing;
    if (bl) |o| o.* = f.baseline;
    return abi.S_OK;
}
fn tfGetFontCollection(_: *anyopaque, pp_col: *?*anyopaque) callconv(win_cc) i32 {
    pp_col.* = &g_sys_collection;
    return abi.S_OK;
}
fn tfGetFamilyNameLen(self: *anyopaque) callconv(win_cc) u32 {
    return fmtOf(self).family_len;
}
fn tfGetFamilyName(self: *anyopaque, buf: ?[*]u16, size: u32) callconv(win_cc) i32 {
    const dst = buf orelse return abi.E_POINTER;
    const f = fmtOf(self);
    if (size == 0) return abi.E_INVALIDARG;
    const n: usize = @min(@as(usize, f.family_len), @as(usize, size - 1));
    @memcpy(dst[0..n], f.family_name[0..n]);
    dst[n] = 0;
    return abi.S_OK;
}
fn tfGetWeight(self: *anyopaque) callconv(win_cc) u32 {
    return fmtOf(self).weight;
}
fn tfGetStyle(self: *anyopaque) callconv(win_cc) u32 {
    return fmtOf(self).style;
}
fn tfGetStretch(self: *anyopaque) callconv(win_cc) u32 {
    return fmtOf(self).stretch;
}
fn tfGetFontSize(self: *anyopaque) callconv(win_cc) f32 {
    return fmtOf(self).font_size;
}
fn tfGetLocaleLen(self: *anyopaque) callconv(win_cc) u32 {
    return fmtOf(self).locale_len;
}
fn tfGetLocaleName(self: *anyopaque, buf: ?[*]u16, size: u32) callconv(win_cc) i32 {
    const dst = buf orelse return abi.E_POINTER;
    const f = fmtOf(self);
    if (size == 0) return abi.E_INVALIDARG;
    const n: usize = @min(@as(usize, f.locale_len), @as(usize, size - 1));
    @memcpy(dst[0..n], f.locale_name[0..n]);
    dst[n] = 0;
    return abi.S_OK;
}

const g_text_format_vtbl = IDWriteTextFormatVtbl{
    .QueryInterface = tfQI,
    .AddRef = tfAddRef,
    .Release = tfRelease,
    .SetTextAlignment = tfSetTextAlign,
    .SetParagraphAlignment = tfSetParaAlign,
    .SetWordWrapping = tfSetWordWrap,
    .SetReadingDirection = tfSetReadDir,
    .SetFlowDirection = tfSetFlowDir,
    .SetIncrementalTabStop = tfSetTabStop,
    .SetTrimming = tfSetTrimming,
    .SetLineSpacing = tfSetLineSpacing,
    .GetTextAlignment = tfGetTextAlign,
    .GetParagraphAlignment = tfGetParaAlign,
    .GetWordWrapping = tfGetWordWrap,
    .GetReadingDirection = tfGetReadDir,
    .GetFlowDirection = tfGetFlowDir,
    .GetIncrementalTabStop = tfGetTabStop,
    .GetTrimming = tfGetTrimming,
    .GetLineSpacing = tfGetLineSpacing,
    .GetFontCollection = tfGetFontCollection,
    .GetFontFamilyNameLength = tfGetFamilyNameLen,
    .GetFontFamilyName = tfGetFamilyName,
    .GetFontWeight = tfGetWeight,
    .GetFontStyle = tfGetStyle,
    .GetFontStretch = tfGetStretch,
    .GetFontSize = tfGetFontSize,
    .GetLocaleNameLength = tfGetLocaleLen,
    .GetLocaleName = tfGetLocaleName,
};

// --- IDWriteTextLayout Specific Methods ---

fn computeLayout(tl: *const TextLayoutObj) core.TextLayoutResult {
    const mono = isMonospaceFamilyName(tl.fmt.family_name[0..tl.fmt.family_len]);
    const wrap = tl.fmt.word_wrapping != 1;
    return core.layoutTextUtf16(tl.text[0..tl.text_len], tl.fmt.font_size, tl.max_width, mono, wrap);
}

fn tlSetMaxWidth(self: *anyopaque, w: f32) callconv(win_cc) i32 {
    const tl: *TextLayoutObj = @ptrCast(@alignCast(self));
    tl.max_width = w;
    return abi.S_OK;
}
fn tlSetMaxHeight(self: *anyopaque, h: f32) callconv(win_cc) i32 {
    const tl: *TextLayoutObj = @ptrCast(@alignCast(self));
    tl.max_height = h;
    return abi.S_OK;
}
fn tlGetMaxWidth(self: *anyopaque) callconv(win_cc) f32 {
    return (@as(*const TextLayoutObj, @ptrCast(@alignCast(self)))).max_width;
}
fn tlGetMaxHeight(self: *anyopaque) callconv(win_cc) f32 {
    return (@as(*const TextLayoutObj, @ptrCast(@alignCast(self)))).max_height;
}
fn tlSetFontSizeRange(self: *anyopaque, sz: f32, _: DWRITE_TEXT_RANGE) callconv(win_cc) i32 {
    const tl: *TextLayoutObj = @ptrCast(@alignCast(self));
    if (sz > 0) tl.fmt.font_size = sz;
    return abi.S_OK;
}
fn tlSetFontWeightRange(self: *anyopaque, w: u32, _: DWRITE_TEXT_RANGE) callconv(win_cc) i32 {
    const tl: *TextLayoutObj = @ptrCast(@alignCast(self));
    tl.fmt.weight = w;
    return abi.S_OK;
}
fn tlNoopRange(_: *anyopaque, _: i32, _: DWRITE_TEXT_RANGE) callconv(win_cc) i32 {
    return abi.S_OK;
}
fn tlDetermineMinWidth(self: *anyopaque, min_w: ?*f32) callconv(win_cc) i32 {
    const out = min_w orelse return abi.E_POINTER;
    const tl: *const TextLayoutObj = @ptrCast(@alignCast(self));
    const mono = isMonospaceFamilyName(tl.fmt.family_name[0..tl.fmt.family_len]);
    var widest_word: f32 = 0;
    var cur_word: f32 = 0;
    for (tl.text[0..tl.text_len]) |ch| {
        if (ch == ' ' or ch == '\n' or ch == '\r' or ch == '\t') {
            if (cur_word > widest_word) widest_word = cur_word;
            cur_word = 0;
        } else {
            cur_word += core.glyphAdvancePx(ch, tl.fmt.font_size, mono);
        }
    }
    if (cur_word > widest_word) widest_word = cur_word;
    out.* = widest_word;
    return abi.S_OK;
}

fn tlGetLineMetrics(self: *anyopaque, out_lines: ?[*]DWRITE_LINE_METRICS, max_count: u32, actual_count: ?*u32) callconv(win_cc) i32 {
    const tl: *const TextLayoutObj = @ptrCast(@alignCast(self));
    const res = computeLayout(tl);
    if (actual_count) |ac| ac.* = res.line_count;
    if (out_lines == null or max_count < res.line_count) {
        return @bitCast(@as(u32, 0x8007007A)); // ERROR_INSUFFICIENT_BUFFER as HRESULT
    }
    const dst = out_lines.?;
    var i: u32 = 0;
    while (i < res.line_count) : (i += 1) {
        const l = res.lines[i];
        dst[i] = .{
            .length = l.length,
            .trailingWhitespaceLength = l.trailing_ws_length,
            .newlineLength = l.newline_length,
            .height = l.height,
            .baseline = l.baseline,
            .isTrimmed = 0,
        };
    }
    return abi.S_OK;
}

fn tlGetMetrics(self: *anyopaque, out: ?*DWRITE_TEXT_METRICS) callconv(win_cc) i32 {
    const m = out orelse return abi.E_POINTER;
    const tl: *const TextLayoutObj = @ptrCast(@alignCast(self));
    const res = computeLayout(tl);
    m.* = .{
        .left = res.left,
        .top = res.top,
        .width = res.width,
        .widthIncludingTrailingWhitespace = res.width_including_trailing_ws,
        .height = res.height,
        .layoutWidth = tl.max_width,
        .layoutHeight = tl.max_height,
        .maxBidiReorderingDepth = 1,
        .lineCount = res.line_count,
    };
    return abi.S_OK;
}

fn tlHitTestPoint(self: *anyopaque, px: f32, py: f32, is_trailing: ?*i32, is_inside: ?*i32, out: ?*DWRITE_HIT_TEST_METRICS) callconv(win_cc) i32 {
    const tl: *const TextLayoutObj = @ptrCast(@alignCast(self));
    const res = computeLayout(tl);
    const mono = isMonospaceFamilyName(tl.fmt.family_name[0..tl.fmt.family_len]);
    var line_idx: u32 = 0;
    var y_acc: f32 = 0;
    while (line_idx + 1 < res.line_count and py >= y_acc + res.lines[line_idx].height) : (line_idx += 1) {
        y_acc += res.lines[line_idx].height;
    }
    const line = res.lines[line_idx];
    var x_acc: f32 = 0;
    var pos: u32 = line.start_index;
    var trailing: i32 = 0;
    var cw: f32 = 0;
    const line_end = line.start_index + line.length - line.newline_length;
    while (pos < line_end) : (pos += 1) {
        cw = core.glyphAdvancePx(tl.text[pos], tl.fmt.font_size, mono);
        if (px < x_acc + cw) {
            if (px >= x_acc + cw * 0.5) trailing = 1;
            break;
        }
        x_acc += cw;
    }
    if (is_trailing) |t| t.* = trailing;
    if (is_inside) |i| i.* = if (px >= 0 and px <= line.width and py >= 0 and py <= res.height) 1 else 0;
    if (out) |h| {
        h.* = .{
            .textPosition = pos,
            .length = 1,
            .left = x_acc,
            .top = y_acc,
            .width = cw,
            .height = line.height,
            .bidiLevel = 0,
            .isText = 1,
            .isTrimmed = 0,
        };
    }
    return abi.S_OK;
}

fn tlHitTestTextPosition(self: *anyopaque, pos: u32, is_trailing: i32, px_out: ?*f32, py_out: ?*f32, out: ?*DWRITE_HIT_TEST_METRICS) callconv(win_cc) i32 {
    const tl: *const TextLayoutObj = @ptrCast(@alignCast(self));
    const res = computeLayout(tl);
    const mono = isMonospaceFamilyName(tl.fmt.family_name[0..tl.fmt.family_len]);
    var y_acc: f32 = 0;
    var line_idx: u32 = 0;
    while (line_idx < res.line_count) : (line_idx += 1) {
        const l = res.lines[line_idx];
        if (pos < l.start_index + l.length or line_idx + 1 == res.line_count) break;
        y_acc += l.height;
    }
    const line = res.lines[line_idx];
    var x_acc: f32 = 0;
    var i: u32 = line.start_index;
    const clamped: u32 = @min(pos, tl.text_len);
    while (i < clamped) : (i += 1) {
        x_acc += core.glyphAdvancePx(tl.text[i], tl.fmt.font_size, mono);
    }
    const cw = if (clamped < tl.text_len) core.glyphAdvancePx(tl.text[clamped], tl.fmt.font_size, mono) else 0.0;
    if (px_out) |x| x.* = if (is_trailing != 0) x_acc + cw else x_acc;
    if (py_out) |y| y.* = y_acc;
    if (out) |h| {
        h.* = .{
            .textPosition = clamped,
            .length = 1,
            .left = x_acc,
            .top = y_acc,
            .width = cw,
            .height = line.height,
        };
    }
    return abi.S_OK;
}

fn tlDraw(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: f32, _: f32) callconv(win_cc) i32 {
    return abi.S_OK;
}

const g_text_layout_vtbl = IDWriteTextLayoutVtbl{
    .base = .{
        .QueryInterface = tlQI,
        .AddRef = tfAddRef,
        .Release = tfRelease,
        .SetTextAlignment = tfSetTextAlign,
        .SetParagraphAlignment = tfSetParaAlign,
        .SetWordWrapping = tfSetWordWrap,
        .SetReadingDirection = tfSetReadDir,
        .SetFlowDirection = tfSetFlowDir,
        .SetIncrementalTabStop = tfSetTabStop,
        .SetTrimming = tfSetTrimming,
        .SetLineSpacing = tfSetLineSpacing,
        .GetTextAlignment = tfGetTextAlign,
        .GetParagraphAlignment = tfGetParaAlign,
        .GetWordWrapping = tfGetWordWrap,
        .GetReadingDirection = tfGetReadDir,
        .GetFlowDirection = tfGetFlowDir,
        .GetIncrementalTabStop = tfGetTabStop,
        .GetTrimming = tfGetTrimming,
        .GetLineSpacing = tfGetLineSpacing,
        .GetFontCollection = tfGetFontCollection,
        .GetFontFamilyNameLength = tfGetFamilyNameLen,
        .GetFontFamilyName = tfGetFamilyName,
        .GetFontWeight = tfGetWeight,
        .GetFontStyle = tfGetStyle,
        .GetFontStretch = tfGetStretch,
        .GetFontSize = tfGetFontSize,
        .GetLocaleNameLength = tfGetLocaleLen,
        .GetLocaleName = tfGetLocaleName,
    },
    .SetMaxWidth = tlSetMaxWidth,
    .SetMaxHeight = tlSetMaxHeight,
    .GetMaxWidth = tlGetMaxWidth,
    .GetMaxHeight = tlGetMaxHeight,
    .SetFontSizeRange = tlSetFontSizeRange,
    .SetFontWeightRange = tlSetFontWeightRange,
    .SetUnderline = tlNoopRange,
    .SetStrikethrough = tlNoopRange,
    .DetermineMinWidth = tlDetermineMinWidth,
    .GetLineMetrics = tlGetLineMetrics,
    .GetMetrics = tlGetMetrics,
    .HitTestPoint = tlHitTestPoint,
    .HitTestTextPosition = tlHitTestTextPosition,
    .Draw = tlDraw,
};

// --- IDWriteFactory ---

fn facQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IDWriteFactory)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn facGetSystemFontCollection(_: *anyopaque, pp_col: *?*anyopaque, _: i32) callconv(win_cc) i32 {
    pp_col.* = &g_sys_collection;
    return abi.S_OK;
}

fn facCreateCustomCollection(_: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: u32, pp_col: *?*anyopaque) callconv(win_cc) i32 {
    pp_col.* = &g_sys_collection;
    return abi.S_OK;
}

fn facNoopLoader(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn facCreateFontFileRef(_: *anyopaque, _: ?[*:0]const u16, _: ?*const anyopaque, pp_ref: *?*anyopaque) callconv(win_cc) i32 {
    pp_ref.* = &g_faces[0];
    return abi.S_OK;
}

fn facCreateCustomFontFileRef(_: *anyopaque, _: ?*const anyopaque, _: u32, _: ?*anyopaque, pp_ref: *?*anyopaque) callconv(win_cc) i32 {
    pp_ref.* = &g_faces[0];
    return abi.S_OK;
}

fn facCreateFontFace(_: *anyopaque, _: u32, _: u32, _: ?*const ?*anyopaque, _: u32, _: u32, pp_face: *?*anyopaque) callconv(win_cc) i32 {
    pp_face.* = &g_faces[0];
    return abi.S_OK;
}

fn allocRenderingParams(gamma: f32, contrast: f32, ct: f32, geom: u32, mode: u32) ?*RenderingParamsObj {
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_rparams) |*r| {
        if (r.in_use == 0) {
            r.* = .{
                .lpVtbl = &g_rparams_vtbl,
                .in_use = 1,
                .ref_count = 1,
                .gamma = gamma,
                .enhanced_contrast = contrast,
                .cleartype_level = ct,
                .pixel_geometry = geom,
                .rendering_mode = mode,
            };
            return r;
        }
    }
    return null;
}

fn facCreateRenderingParams(_: *anyopaque, pp_rp: *?*anyopaque) callconv(win_cc) i32 {
    const r = allocRenderingParams(1.8, 0.5, 1.0, 1, 0) orelse {
        pp_rp.* = null;
        return abi.E_OUTOFMEMORY;
    };
    pp_rp.* = r;
    return abi.S_OK;
}

fn facCreateMonitorRenderingParams(_: *anyopaque, _: ?*anyopaque, pp_rp: *?*anyopaque) callconv(win_cc) i32 {
    return facCreateRenderingParams(&g_factory, pp_rp);
}

fn facCreateCustomRenderingParams(_: *anyopaque, gamma: f32, contrast: f32, ct: f32, geom: u32, mode: u32, pp_rp: *?*anyopaque) callconv(win_cc) i32 {
    const r = allocRenderingParams(gamma, contrast, ct, geom, mode) orelse {
        pp_rp.* = null;
        return abi.E_OUTOFMEMORY;
    };
    pp_rp.* = r;
    return abi.S_OK;
}

fn facCreateTextFormat(
    _: *anyopaque,
    family_name: ?[*:0]const u16,
    _: ?*anyopaque,
    weight: u32,
    style: u32,
    stretch: u32,
    font_size: f32,
    locale_name: ?[*:0]const u16,
    pp_fmt: *?*anyopaque,
) callconv(win_cc) i32 {
    pp_fmt.* = null;
    if (font_size <= 0.0) return abi.E_INVALIDARG;
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_formats) |*f| {
        if (f.in_use == 0) {
            f.* = .{ .lpVtbl = &g_text_format_vtbl, .in_use = 1, .ref_count = 1 };
            const flen = utf16.lenW(family_name);
            const fn_copy: usize = @min(flen, f.fmt.family_name.len - 1);
            if (fn_copy > 0) @memcpy(f.fmt.family_name[0..fn_copy], family_name.?[0..fn_copy]);
            f.fmt.family_name[fn_copy] = 0;
            f.fmt.family_len = @intCast(fn_copy);

            const llen = utf16.lenW(locale_name);
            const ln_copy: usize = @min(llen, f.fmt.locale_name.len - 1);
            if (ln_copy > 0) @memcpy(f.fmt.locale_name[0..ln_copy], locale_name.?[0..ln_copy]);
            f.fmt.locale_name[ln_copy] = 0;
            f.fmt.locale_len = @intCast(ln_copy);

            f.fmt.weight = weight;
            f.fmt.style = style;
            f.fmt.stretch = stretch;
            f.fmt.font_size = font_size;
            pp_fmt.* = f;
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

fn facCreateTypography(_: *anyopaque, pp_typo: *?*anyopaque) callconv(win_cc) i32 {
    pp_typo.* = null;
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_typos) |*t| {
        if (t.in_use == 0) {
            t.* = .{ .lpVtbl = &g_typo_vtbl, .in_use = 1, .ref_count = 1 };
            pp_typo.* = t;
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

fn facGetGdiInterop(_: *anyopaque, pp_gdi: *?*anyopaque) callconv(win_cc) i32 {
    pp_gdi.* = &g_gdi_interop;
    return abi.S_OK;
}

fn facCreateTextLayout(
    _: *anyopaque,
    str: ?[*]const u16,
    str_len: u32,
    text_fmt: ?*anyopaque,
    max_width: f32,
    max_height: f32,
    pp_layout: *?*anyopaque,
) callconv(win_cc) i32 {
    pp_layout.* = null;
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_layouts) |*l| {
        if (l.in_use == 0) {
            l.* = .{ .lpVtbl = &g_text_layout_vtbl, .in_use = 1, .ref_count = 1 };
            if (text_fmt) |tfp| {
                const tf: *const TextFormatObj = @ptrCast(@alignCast(tfp));
                l.fmt = tf.fmt;
            }
            l.max_width = max_width;
            l.max_height = max_height;
            if (str) |s| {
                const n: usize = @min(@as(usize, str_len), l.text.len);
                @memcpy(l.text[0..n], s[0..n]);
                l.text_len = @intCast(n);
            }
            pp_layout.* = l;
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

fn facCreateGdiTextLayout(
    self: *anyopaque,
    str: ?[*]const u16,
    str_len: u32,
    text_fmt: ?*anyopaque,
    max_width: f32,
    max_height: f32,
    _: f32,
    _: ?*const core.Matrix3x2F,
    _: i32,
    pp_layout: *?*anyopaque,
) callconv(win_cc) i32 {
    return facCreateTextLayout(self, str, str_len, text_fmt, max_width, max_height, pp_layout);
}

fn facCreateEllipsis(_: *anyopaque, _: ?*anyopaque, pp_out: *?*anyopaque) callconv(win_cc) i32 {
    pp_out.* = &g_factory;
    return abi.S_OK;
}

fn facCreateAnalyzer(_: *anyopaque, pp_out: *?*anyopaque) callconv(win_cc) i32 {
    pp_out.* = &g_factory;
    return abi.S_OK;
}

fn facCreateNumberSub(_: *anyopaque, _: u32, _: ?[*:0]const u16, _: i32, pp_out: *?*anyopaque) callconv(win_cc) i32 {
    pp_out.* = &g_factory;
    return abi.S_OK;
}

fn facCreateGlyphRunAnalysis(_: *anyopaque, _: ?*const anyopaque, _: f32, _: ?*const core.Matrix3x2F, _: u32, _: u32, _: f32, _: f32, pp_out: *?*anyopaque) callconv(win_cc) i32 {
    pp_out.* = &g_factory;
    return abi.S_OK;
}

const g_factory_vtbl = IDWriteFactoryVtbl{
    .QueryInterface = facQI,
    .AddRef = staticAddRef,
    .Release = staticRelease,
    .GetSystemFontCollection = facGetSystemFontCollection,
    .CreateCustomFontCollection = facCreateCustomCollection,
    .RegisterFontCollectionLoader = facNoopLoader,
    .UnregisterFontCollectionLoader = facNoopLoader,
    .CreateFontFileReference = facCreateFontFileRef,
    .CreateCustomFontFileReference = facCreateCustomFontFileRef,
    .CreateFontFace = facCreateFontFace,
    .CreateRenderingParams = facCreateRenderingParams,
    .CreateMonitorRenderingParams = facCreateMonitorRenderingParams,
    .CreateCustomRenderingParams = facCreateCustomRenderingParams,
    .RegisterFontFileLoader = facNoopLoader,
    .UnregisterFontFileLoader = facNoopLoader,
    .CreateTextFormat = facCreateTextFormat,
    .CreateTypography = facCreateTypography,
    .GetGdiInterop = facGetGdiInterop,
    .CreateTextLayout = facCreateTextLayout,
    .CreateGdiCompatibleTextLayout = facCreateGdiTextLayout,
    .CreateEllipsisTrimmingSign = facCreateEllipsis,
    .CreateTextAnalyzer = facCreateAnalyzer,
    .CreateNumberSubstitution = facCreateNumberSub,
    .CreateGlyphRunAnalysis = facCreateGlyphRunAnalysis,
};

var g_factory = FactoryObj{ .lpVtbl = &g_factory_vtbl };

// ============================================================================
// Exported DirectWrite Functions (2 exports)
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DWriteCreateFactory(
    _: u32,
    iid: ?*const abi.Guid,
    pp_factory: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = pp_factory orelse return abi.E_POINTER;
    out.* = null;
    if (iid) |id| {
        if (!id.eql(abi.IID_IUnknown) and !id.eql(IID_IDWriteFactory)) {
            return abi.E_NOINTERFACE;
        }
    }
    out.* = &g_factory;
    return abi.S_OK;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "dwrite factory, font collection, text layout wrapping, typography, and GDI interop" {
    var fac_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DWriteCreateFactory(0, &IID_IDWriteFactory, &fac_ptr));
    const fac: *FactoryObj = @ptrCast(@alignCast(fac_ptr.?));

    // System font collection lookup
    var col_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.GetSystemFontCollection(fac_ptr.?, &col_ptr, 0));
    const col: *FontCollectionObj = @ptrCast(@alignCast(col_ptr.?));
    try std.testing.expect(col.lpVtbl.GetFontFamilyCount(col_ptr.?) >= 5);

    var fam_w: [16]u16 = undefined;
    _ = utf16.asciiToUtf16Buf("Consolas", &fam_w);
    var idx: u32 = 0;
    var exists: i32 = 0;
    try std.testing.expectEqual(abi.S_OK, col.lpVtbl.FindFamilyName(col_ptr.?, @ptrCast(&fam_w), &idx, &exists));
    try std.testing.expectEqual(@as(i32, 1), exists);
    try std.testing.expectEqual(@as(u32, 2), idx);

    // Create text format & layout with wrapping
    var loc_w: [8]u16 = undefined;
    _ = utf16.asciiToUtf16Buf("en-US", &loc_w);
    var fmt_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.CreateTextFormat(fac_ptr.?, @ptrCast(&fam_w), null, 400, 0, 5, 16.0, @ptrCast(&loc_w), &fmt_ptr));

    var txt: [64]u16 = undefined;
    const tlen = utf16.asciiToUtf16Buf("Vodka DirectWrite from scratch layout test", &txt);
    var layout_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.CreateTextLayout(fac_ptr.?, &txt, @intCast(tlen), fmt_ptr, 120.0, 200.0, &layout_ptr));
    const tl: *TextLayoutObj = @ptrCast(@alignCast(layout_ptr.?));

    var metrics: DWRITE_TEXT_METRICS = undefined;
    try std.testing.expectEqual(abi.S_OK, tl.lpVtbl.GetMetrics(layout_ptr.?, &metrics));
    try std.testing.expect(metrics.lineCount >= 2);
    try std.testing.expect(metrics.width > 0.0 and metrics.width <= 120.0);

    var lines: [8]DWRITE_LINE_METRICS = undefined;
    var actual_lines: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, tl.lpVtbl.GetLineMetrics(layout_ptr.?, &lines, 8, &actual_lines));
    try std.testing.expectEqual(metrics.lineCount, actual_lines);

    // Typography & RenderingParams
    var typo_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.CreateTypography(fac_ptr.?, &typo_ptr));
    const typo: *TypographyObj = @ptrCast(@alignCast(typo_ptr.?));
    try std.testing.expectEqual(abi.S_OK, typo.lpVtbl.AddFontFeature(typo_ptr.?, .{ .nameTag = 0x6167696C, .parameter = 1 }));
    try std.testing.expectEqual(@as(u32, 1), typo.lpVtbl.GetFontFeatureCount(typo_ptr.?));

    var rp_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.CreateCustomRenderingParams(fac_ptr.?, 2.2, 0.5, 1.0, 1, 4, &rp_ptr));
    const rp: *RenderingParamsObj = @ptrCast(@alignCast(rp_ptr.?));
    try std.testing.expectApproxEqAbs(@as(f32, 2.2), rp.lpVtbl.GetGamma(rp_ptr.?), 1e-4);

    // GDI interop
    var gdi_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.GetGdiInterop(fac_ptr.?, &gdi_ptr));
    const gdi: *GdiInteropObj = @ptrCast(@alignCast(gdi_ptr.?));
    var lf = LOGFONTW{};
    _ = utf16.asciiToUtf16Buf("Arial", &lf.lfFaceName);
    var gdi_font: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, gdi.lpVtbl.CreateFontFromLOGFONT(gdi_ptr.?, &lf, &gdi_font));
    try std.testing.expect(gdi_font != null);

    _ = rp.lpVtbl.Release(rp_ptr.?);
    _ = typo.lpVtbl.Release(typo_ptr.?);
    _ = tl.lpVtbl.base.Release(layout_ptr.?);
    const tf: *TextFormatObj = @ptrCast(@alignCast(fmt_ptr.?));
    _ = tf.lpVtbl.Release(fmt_ptr.?);
}
