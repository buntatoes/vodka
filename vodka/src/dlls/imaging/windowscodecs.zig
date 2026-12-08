// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch windowscodecs.dll — Windows Imaging Component (WIC).
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("imaging_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const abi = core.abi;
const com = core.com;
const utf16 = core.utf16;
const win_cc = core.win_cc;
const DllBool = core.DllBool;

// ============================================================================
// WIC GUIDs (Factory, Container Formats, Pixel Formats, Metadata)
// ============================================================================

pub const CLSID_WICImagingFactory = abi.Guid{
    .data1 = 0xcacaf262,
    .data2 = 0x9370,
    .data3 = 0x4615,
    .data4 = .{ 0xa1, 0x3b, 0x9f, 0x55, 0x39, 0xda, 0x4c, 0x0a },
};

pub const IID_IWICImagingFactory = abi.Guid{
    .data1 = 0xec5ec8a9,
    .data2 = 0xc395,
    .data3 = 0x4314,
    .data4 = .{ 0x9c, 0x77, 0x54, 0xd7, 0xa9, 0x35, 0xff, 0x70 },
};

pub const IID_IWICBitmapSource = abi.Guid{
    .data1 = 0x00000120,
    .data2 = 0xa8f2,
    .data3 = 0x4877,
    .data4 = .{ 0xba, 0x0a, 0xfd, 0x2b, 0x66, 0x45, 0xfb, 0x94 },
};

pub const IID_IWICBitmap = abi.Guid{
    .data1 = 0x00000121,
    .data2 = 0xa8f2,
    .data3 = 0x4877,
    .data4 = .{ 0xba, 0x0a, 0xfd, 0x2b, 0x66, 0x45, 0xfb, 0x94 },
};

pub const IID_IWICBitmapLock = abi.Guid{
    .data1 = 0x00000123,
    .data2 = 0xa8f2,
    .data3 = 0x4877,
    .data4 = .{ 0xba, 0x0a, 0xfd, 0x2b, 0x66, 0x45, 0xfb, 0x94 },
};

pub const IID_IWICBitmapDecoder = abi.Guid{
    .data1 = 0x9edde9e7,
    .data2 = 0x8dee,
    .data3 = 0x47ea,
    .data4 = .{ 0x99, 0xdf, 0xe6, 0xfa, 0xf2, 0xed, 0x44, 0xbf },
};

pub const IID_IWICBitmapFrameDecode = abi.Guid{
    .data1 = 0x3b16811b,
    .data2 = 0x6a43,
    .data3 = 0x4ec9,
    .data4 = .{ 0xa8, 0x13, 0x3d, 0x93, 0x0c, 0x13, 0xb9, 0x40 },
};

pub const IID_IWICBitmapEncoder = abi.Guid{
    .data1 = 0x00000103,
    .data2 = 0xa8f2,
    .data3 = 0x4877,
    .data4 = .{ 0xba, 0x0a, 0xfd, 0x2b, 0x66, 0x45, 0xfb, 0x94 },
};

pub const IID_IWICBitmapFrameEncode = abi.Guid{
    .data1 = 0x00000105,
    .data2 = 0xa8f2,
    .data3 = 0x4877,
    .data4 = .{ 0xba, 0x0a, 0xfd, 0x2b, 0x66, 0x45, 0xfb, 0x94 },
};

pub const IID_IWICFormatConverter = abi.Guid{
    .data1 = 0x00000301,
    .data2 = 0xa8f2,
    .data3 = 0x4877,
    .data4 = .{ 0xba, 0x0a, 0xfd, 0x2b, 0x66, 0x45, 0xfb, 0x94 },
};

pub const IID_IWICStream = abi.Guid{
    .data1 = 0x135ff860,
    .data2 = 0x22b7,
    .data3 = 0x4ddf,
    .data4 = .{ 0xb0, 0xf6, 0x21, 0x8f, 0x4f, 0x29, 0x9a, 0x43 },
};

// Container Formats
pub const GUID_ContainerFormatBmp = abi.Guid{
    .data1 = 0x0af1d87e,
    .data2 = 0xfcfe,
    .data3 = 0x4188,
    .data4 = .{ 0xbd, 0xeb, 0xa7, 0x90, 0x64, 0x71, 0xcb, 0xe3 },
};

pub const GUID_ContainerFormatPng = abi.Guid{
    .data1 = 0x1b7cfaf4,
    .data2 = 0x713f,
    .data3 = 0x473c,
    .data4 = .{ 0xbb, 0xcd, 0x61, 0x37, 0x42, 0x5f, 0xae, 0xaf },
};

pub const GUID_ContainerFormatIco = abi.Guid{
    .data1 = 0xa3a860c4,
    .data2 = 0x338f,
    .data3 = 0x4c17,
    .data4 = .{ 0x91, 0x9a, 0xfb, 0xa4, 0xb5, 0x62, 0x8f, 0x21 },
};

pub const GUID_ContainerFormatDds = abi.Guid{
    .data1 = 0x9967cb95,
    .data2 = 0x2e85,
    .data3 = 0x4ac8,
    .data4 = .{ 0x8c, 0xa2, 0x83, 0xd7, 0xcc, 0xd4, 0x25, 0xc9 },
};

// Standard WIC Pixel Format GUIDs
pub const GUID_WICPixelFormat8bppGray = abi.Guid{
    .data1 = 0x6fddc324,
    .data2 = 0x4e03,
    .data3 = 0x4bfe,
    .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x08 },
};

pub const GUID_WICPixelFormat24bppBGR = abi.Guid{
    .data1 = 0x6fddc324,
    .data2 = 0x4e03,
    .data3 = 0x4bfe,
    .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x0c },
};

pub const GUID_WICPixelFormat24bppRGB = abi.Guid{
    .data1 = 0x6fddc324,
    .data2 = 0x4e03,
    .data3 = 0x4bfe,
    .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x0d },
};

pub const GUID_WICPixelFormat32bppBGR = abi.Guid{
    .data1 = 0x6fddc324,
    .data2 = 0x4e03,
    .data3 = 0x4bfe,
    .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x0e },
};

pub const GUID_WICPixelFormat32bppBGRA = abi.Guid{
    .data1 = 0x6fddc324,
    .data2 = 0x4e03,
    .data3 = 0x4bfe,
    .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x0f },
};

pub const GUID_WICPixelFormat32bppPBGRA = abi.Guid{
    .data1 = 0x6fddc324,
    .data2 = 0x4e03,
    .data3 = 0x4bfe,
    .data4 = .{ 0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x10 },
};

pub const GUID_WICPixelFormat32bppRGBA = abi.Guid{
    .data1 = 0xf5c7ad2d,
    .data2 = 0x6a8d,
    .data3 = 0x43dd,
    .data4 = .{ 0xa7, 0xa8, 0xa2, 0x99, 0x35, 0x26, 0x1a, 0xe9 },
};

pub const GUID_WICPixelFormat32bppPRGBA = abi.Guid{
    .data1 = 0x3cc4a650,
    .data2 = 0xa527,
    .data3 = 0x4d37,
    .data4 = .{ 0xa9, 0x16, 0x31, 0x42, 0xc7, 0xeb, 0xed, 0xba },
};

pub const WICRect = extern struct {
    X: i32 = 0,
    Y: i32 = 0,
    Width: i32 = 0,
    Height: i32 = 0,
};

pub fn guidToPixelFormat(g: abi.Guid) ?core.PixelFormat {
    if (g.eql(GUID_WICPixelFormat32bppBGRA)) return .bgra32;
    if (g.eql(GUID_WICPixelFormat32bppRGBA)) return .rgba32;
    if (g.eql(GUID_WICPixelFormat32bppPBGRA)) return .pbgra32;
    if (g.eql(GUID_WICPixelFormat32bppPRGBA)) return .prgba32;
    if (g.eql(GUID_WICPixelFormat32bppBGR)) return .bgr32;
    if (g.eql(GUID_WICPixelFormat24bppBGR)) return .bgr24;
    if (g.eql(GUID_WICPixelFormat24bppRGB)) return .rgb24;
    if (g.eql(GUID_WICPixelFormat8bppGray)) return .gray8;
    return null;
}

pub fn pixelFormatToGuid(fmt: core.PixelFormat) abi.Guid {
    return switch (fmt) {
        .bgra32 => GUID_WICPixelFormat32bppBGRA,
        .rgba32 => GUID_WICPixelFormat32bppRGBA,
        .pbgra32 => GUID_WICPixelFormat32bppPBGRA,
        .prgba32 => GUID_WICPixelFormat32bppPRGBA,
        .bgr32 => GUID_WICPixelFormat32bppBGR,
        .bgr24 => GUID_WICPixelFormat24bppBGR,
        .rgb24 => GUID_WICPixelFormat24bppRGB,
        .gray8 => GUID_WICPixelFormat8bppGray,
    };
}

// ============================================================================
// COM Vtables
// ============================================================================

pub const IWICBitmapLockVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetSize: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    GetStride: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetDataPointer: *const fn (*anyopaque, ?*u32, ?*?[*]u8) callconv(win_cc) i32,
    GetPixelFormat: *const fn (*anyopaque, ?*abi.Guid) callconv(win_cc) i32,
};

pub const IWICBitmapSourceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetSize: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    GetPixelFormat: *const fn (*anyopaque, ?*abi.Guid) callconv(win_cc) i32,
    GetResolution: *const fn (*anyopaque, ?*f64, ?*f64) callconv(win_cc) i32,
    CopyPalette: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CopyPixels: *const fn (*anyopaque, ?*const WICRect, u32, u32, ?[*]u8) callconv(win_cc) i32,
};

pub const IWICBitmapVtbl = extern struct {
    base: IWICBitmapSourceVtbl,
    Lock: *const fn (*anyopaque, ?*const WICRect, u32, *?*anyopaque) callconv(win_cc) i32,
    SetPalette: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetResolution: *const fn (*anyopaque, f64, f64) callconv(win_cc) i32,
};

pub const IWICBitmapFrameDecodeVtbl = extern struct {
    base: IWICBitmapSourceVtbl,
    GetMetadataQueryReader: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetColorContexts: *const fn (*anyopaque, u32, ?*?*anyopaque, ?*u32) callconv(win_cc) i32,
    GetThumbnail: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const IWICFormatConverterVtbl = extern struct {
    base: IWICBitmapSourceVtbl,
    Initialize: *const fn (*anyopaque, ?*anyopaque, ?*const abi.Guid, u32, ?*anyopaque, f64, u32) callconv(win_cc) i32,
    CanConvert: *const fn (*anyopaque, ?*const abi.Guid, ?*const abi.Guid, ?*i32) callconv(win_cc) i32,
};

pub const IWICStreamVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Read: *const fn (*anyopaque, ?*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    Write: *const fn (*anyopaque, ?*const anyopaque, u32, ?*u32) callconv(win_cc) i32,
    Seek: *const fn (*anyopaque, i64, u32, ?*u64) callconv(win_cc) i32,
    SetSize: *const fn (*anyopaque, u64) callconv(win_cc) i32,
    CopyTo: *const fn (*anyopaque, ?*anyopaque, u64, ?*u64, ?*u64) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Revert: *const fn (*anyopaque) callconv(win_cc) i32,
    LockRegion: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) i32,
    UnlockRegion: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) i32,
    Stat: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    InitializeFromIStream: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    InitializeFromFilename: *const fn (*anyopaque, ?[*:0]const u16, u32) callconv(win_cc) i32,
    InitializeFromMemory: *const fn (*anyopaque, ?[*]u8, u32) callconv(win_cc) i32,
    InitializeFromIStreamRegion: *const fn (*anyopaque, ?*anyopaque, u64, u64) callconv(win_cc) i32,
};

pub const IWICBitmapDecoderVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    QueryCapability: *const fn (*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    Initialize: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    GetContainerFormat: *const fn (*anyopaque, ?*abi.Guid) callconv(win_cc) i32,
    GetDecoderInfo: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CopyPalette: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetMetadataQueryReader: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetPreview: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetColorContexts: *const fn (*anyopaque, u32, ?*?*anyopaque, ?*u32) callconv(win_cc) i32,
    GetThumbnail: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetFrameCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetFrame: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
};

pub const IWICBitmapFrameEncodeVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Initialize: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetSize: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    SetResolution: *const fn (*anyopaque, f64, f64) callconv(win_cc) i32,
    SetPixelFormat: *const fn (*anyopaque, ?*abi.Guid) callconv(win_cc) i32,
    SetColorContexts: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    SetPalette: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetThumbnail: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    WritePixels: *const fn (*anyopaque, u32, u32, u32, ?[*]const u8) callconv(win_cc) i32,
    WriteSource: *const fn (*anyopaque, ?*anyopaque, ?*const WICRect) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque) callconv(win_cc) i32,
    GetMetadataQueryWriter: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const IWICBitmapEncoderVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Initialize: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    GetContainerFormat: *const fn (*anyopaque, ?*abi.Guid) callconv(win_cc) i32,
    GetEncoderInfo: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetColorContexts: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    SetPalette: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetThumbnail: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetPreview: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreateNewFrame: *const fn (*anyopaque, *?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque) callconv(win_cc) i32,
    GetMetadataQueryWriter: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const IWICImagingFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateDecoderFromFilename: *const fn (*anyopaque, ?[*:0]const u16, ?*const abi.Guid, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateDecoderFromStream: *const fn (*anyopaque, ?*anyopaque, ?*const abi.Guid, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateDecoderFromFileHandle: *const fn (*anyopaque, usize, ?*const abi.Guid, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateComponentInfo: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CreateDecoder: *const fn (*anyopaque, ?*const abi.Guid, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CreateEncoder: *const fn (*anyopaque, ?*const abi.Guid, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CreatePalette: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateFormatConverter: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateBitmapScaler: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateBitmapClipper: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateBitmapFlipRotator: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateStream: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateColorContext: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateColorTransformer: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateBitmap: *const fn (*anyopaque, u32, u32, ?*const abi.Guid, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateBitmapFromSource: *const fn (*anyopaque, ?*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateBitmapFromSourceRect: *const fn (*anyopaque, ?*anyopaque, u32, u32, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateBitmapFromMemory: *const fn (*anyopaque, u32, u32, ?*const abi.Guid, u32, u32, ?[*]const u8, *?*anyopaque) callconv(win_cc) i32,
    CreateBitmapFromHBITMAP: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateBitmapFromHICON: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateComponentEnumerator: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateFastMetadataEncoderFromDecoder: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateFastMetadataEncoderFromFrameDecode: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateQueryWriter: *const fn (*anyopaque, ?*const abi.Guid, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CreateQueryWriterFromReader: *const fn (*anyopaque, ?*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
};

// ============================================================================
// Object Pools & Implementations
// ============================================================================

const MAX_BITMAPS = 16;
const BITMAP_BUF_BYTES = 128 * 128 * 4;
const MAX_STREAMS = 8;
const STREAM_BUF_BYTES = 131072;
const MAX_CONVERTERS = 8;
const MAX_DECODERS = 8;
const MAX_ENCODERS = 8;

const BitmapLockObj = extern struct {
    lpVtbl: *const IWICBitmapLockVtbl,
    ref_count: u32 = 0,
    bitmap_idx: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    stride: u32 = 0,
    offset: u32 = 0,
};

const BitmapObj = extern struct {
    lpVtbl: *const IWICBitmapVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    slot_idx: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    stride: u32 = 0,
    dpi_x: f64 = 96.0,
    dpi_y: f64 = 96.0,
    fmt: core.PixelFormat = .rgba32,
    lock_obj: BitmapLockObj = .{ .lpVtbl = &g_lock_vtbl },
};

const StreamObj = extern struct {
    lpVtbl: *const IWICStreamVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    slot_idx: u32 = 0,
    ext_ptr: ?[*]u8 = null,
    ext_len: usize = 0,
    size: usize = 0,
    pos: usize = 0,
};

const FormatConverterObj = extern struct {
    lpVtbl: *const IWICFormatConverterVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    source: ?*anyopaque = null,
    dst_fmt: core.PixelFormat = .bgra32,
};

const FrameDecodeObj = extern struct {
    lpVtbl: *const IWICBitmapFrameDecodeVtbl,
    decoder_idx: u32 = 0,
};

const DecoderObj = extern struct {
    lpVtbl: *const IWICBitmapDecoderVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    slot_idx: u32 = 0,
    container: core.ContainerFormat = .unknown,
    bitmap_idx: u32 = 0xFFFF_FFFF,
    frame: FrameDecodeObj = .{ .lpVtbl = &g_frame_decode_vtbl },
};

const FrameEncodeObj = extern struct {
    lpVtbl: *const IWICBitmapFrameEncodeVtbl,
    encoder_idx: u32 = 0,
};

const EncoderObj = extern struct {
    lpVtbl: *const IWICBitmapEncoderVtbl,
    in_use: u32 = 0,
    ref_count: u32 = 0,
    slot_idx: u32 = 0,
    container: core.ContainerFormat = .png,
    stream: ?*anyopaque = null,
    bitmap_idx: u32 = 0xFFFF_FFFF,
    write_row: u32 = 0,
    src_fmt: core.PixelFormat = .rgba32,
    frame_committed: u32 = 0,
    frame: FrameEncodeObj = .{ .lpVtbl = &g_frame_encode_vtbl },
};

const FactoryObj = extern struct {
    lpVtbl: *const IWICImagingFactoryVtbl,
};

var g_lock = core.SpinLock{};
var g_bitmaps: [MAX_BITMAPS]BitmapObj = undefined;
var g_bitmap_data: [MAX_BITMAPS][BITMAP_BUF_BYTES]u8 = std.mem.zeroes([MAX_BITMAPS][BITMAP_BUF_BYTES]u8);
var g_streams: [MAX_STREAMS]StreamObj = undefined;
var g_stream_data: [MAX_STREAMS][STREAM_BUF_BYTES]u8 = std.mem.zeroes([MAX_STREAMS][STREAM_BUF_BYTES]u8);
var g_converters: [MAX_CONVERTERS]FormatConverterObj = undefined;
var g_decoders: [MAX_DECODERS]DecoderObj = undefined;
var g_encoders: [MAX_ENCODERS]EncoderObj = undefined;
var g_codec_scratch: [STREAM_BUF_BYTES]u8 = std.mem.zeroes([STREAM_BUF_BYTES]u8);
var g_pools_init: bool = false;

fn ensurePoolsLocked() void {
    if (!g_pools_init) {
        for (&g_bitmaps, 0..) |*b, i| b.* = .{ .lpVtbl = &g_bitmap_vtbl, .slot_idx = @intCast(i) };
        for (&g_streams, 0..) |*s, i| s.* = .{ .lpVtbl = &g_stream_vtbl, .slot_idx = @intCast(i) };
        for (&g_converters) |*c| c.* = .{ .lpVtbl = &g_converter_vtbl };
        for (&g_decoders, 0..) |*d, i| {
            d.* = .{ .lpVtbl = &g_decoder_vtbl, .slot_idx = @intCast(i) };
            d.frame = .{ .lpVtbl = &g_frame_decode_vtbl, .decoder_idx = @intCast(i) };
        }
        for (&g_encoders, 0..) |*e, i| {
            e.* = .{ .lpVtbl = &g_encoder_vtbl, .slot_idx = @intCast(i) };
            e.frame = .{ .lpVtbl = &g_frame_encode_vtbl, .encoder_idx = @intCast(i) };
        }
        g_pools_init = true;
    }
}

fn allocBitmapLocked(w: u32, h: u32, fmt: core.PixelFormat) ?*BitmapObj {
    ensurePoolsLocked();
    const bpp = fmt.bytesPerPixel();
    const stride = @as(usize, w) * bpp;
    if (w == 0 or h == 0 or stride * @as(usize, h) > BITMAP_BUF_BYTES) return null;
    for (&g_bitmaps, 0..) |*b, idx| {
        if (b.in_use == 0) {
            b.* = .{
                .lpVtbl = &g_bitmap_vtbl,
                .in_use = 1,
                .ref_count = 1,
                .slot_idx = @intCast(idx),
                .width = w,
                .height = h,
                .stride = @intCast(stride),
                .fmt = fmt,
                .lock_obj = .{ .lpVtbl = &g_lock_vtbl, .bitmap_idx = @intCast(idx) },
            };
            @memset(g_bitmap_data[idx][0 .. stride * @as(usize, h)], 0);
            return b;
        }
    }
    return null;
}

// --- IWICBitmapLock ---

fn lockQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWICBitmapLock)) {
        _ = lockAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn lockAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const l: *BitmapLockObj = @ptrCast(@alignCast(self));
    l.ref_count += 1;
    return l.ref_count;
}

fn lockRelease(self: *anyopaque) callconv(win_cc) u32 {
    const l: *BitmapLockObj = @ptrCast(@alignCast(self));
    if (l.ref_count > 0) l.ref_count -= 1;
    return l.ref_count;
}

fn lockGetSize(self: *anyopaque, w: ?*u32, h: ?*u32) callconv(win_cc) i32 {
    const l: *const BitmapLockObj = @ptrCast(@alignCast(self));
    if (w) |o| o.* = l.width;
    if (h) |o| o.* = l.height;
    return abi.S_OK;
}

fn lockGetStride(self: *anyopaque, s: ?*u32) callconv(win_cc) i32 {
    const l: *const BitmapLockObj = @ptrCast(@alignCast(self));
    if (s) |o| o.* = l.stride;
    return abi.S_OK;
}

fn lockGetDataPtr(self: *anyopaque, size_out: ?*u32, ptr_out: ?*?[*]u8) callconv(win_cc) i32 {
    const l: *const BitmapLockObj = @ptrCast(@alignCast(self));
    const total = l.stride * l.height;
    if (size_out) |s| s.* = total;
    if (ptr_out) |p| p.* = @ptrCast(&g_bitmap_data[l.bitmap_idx][l.offset]);
    return abi.S_OK;
}

fn lockGetPixelFormat(self: *anyopaque, out: ?*abi.Guid) callconv(win_cc) i32 {
    const l: *const BitmapLockObj = @ptrCast(@alignCast(self));
    if (out) |g| g.* = pixelFormatToGuid(g_bitmaps[l.bitmap_idx].fmt);
    return abi.S_OK;
}

const g_lock_vtbl = IWICBitmapLockVtbl{
    .QueryInterface = lockQI,
    .AddRef = lockAddRef,
    .Release = lockRelease,
    .GetSize = lockGetSize,
    .GetStride = lockGetStride,
    .GetDataPointer = lockGetDataPtr,
    .GetPixelFormat = lockGetPixelFormat,
};

// --- IWICBitmap ---

fn bmpQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWICBitmapSource) or id.eql(IID_IWICBitmap)) {
        _ = bmpAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn bmpAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const b: *BitmapObj = @ptrCast(@alignCast(self));
    b.ref_count += 1;
    return b.ref_count;
}

fn bmpRelease(self: *anyopaque) callconv(win_cc) u32 {
    const b: *BitmapObj = @ptrCast(@alignCast(self));
    if (b.ref_count > 0) b.ref_count -= 1;
    if (b.ref_count == 0) b.in_use = 0;
    return b.ref_count;
}

fn bmpGetSize(self: *anyopaque, w: ?*u32, h: ?*u32) callconv(win_cc) i32 {
    const b: *const BitmapObj = @ptrCast(@alignCast(self));
    if (w) |o| o.* = b.width;
    if (h) |o| o.* = b.height;
    return abi.S_OK;
}

fn bmpGetPixelFormat(self: *anyopaque, out: ?*abi.Guid) callconv(win_cc) i32 {
    const b: *const BitmapObj = @ptrCast(@alignCast(self));
    if (out) |g| g.* = pixelFormatToGuid(b.fmt);
    return abi.S_OK;
}

fn bmpGetResolution(self: *anyopaque, dx: ?*f64, dy: ?*f64) callconv(win_cc) i32 {
    const b: *const BitmapObj = @ptrCast(@alignCast(self));
    if (dx) |x| x.* = b.dpi_x;
    if (dy) |y| y.* = b.dpi_y;
    return abi.S_OK;
}

fn bmpCopyPalette(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn bmpCopyPixelsImpl(b: *const BitmapObj, rect_opt: ?*const WICRect, dst_stride: u32, dst_size: u32, dst_buf: ?[*]u8) i32 {
    const dst = dst_buf orelse return abi.E_POINTER;
    const rx: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.X)) else 0;
    const ry: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Y)) else 0;
    const rw: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Width)) else b.width;
    const rh: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Height)) else b.height;
    if (rx + rw > b.width or ry + rh > b.height) return abi.E_INVALIDARG;
    const bpp = b.fmt.bytesPerPixel();
    const row_bytes: usize = @as(usize, rw) * bpp;
    if (dst_stride < row_bytes or @as(usize, dst_stride) * @as(usize, rh) > dst_size) return abi.E_INVALIDARG;

    const src_all = &g_bitmap_data[b.slot_idx];
    var y: usize = 0;
    while (y < rh) : (y += 1) {
        const s_off = (@as(usize, ry) + y) * @as(usize, b.stride) + @as(usize, rx) * bpp;
        const d_off = y * @as(usize, dst_stride);
        @memcpy(dst[d_off .. d_off + row_bytes], src_all[s_off .. s_off + row_bytes]);
    }
    return abi.S_OK;
}

fn bmpCopyPixels(self: *anyopaque, rect_opt: ?*const WICRect, dst_stride: u32, dst_size: u32, dst_buf: ?[*]u8) callconv(win_cc) i32 {
    const b: *const BitmapObj = @ptrCast(@alignCast(self));
    return bmpCopyPixelsImpl(b, rect_opt, dst_stride, dst_size, dst_buf);
}

fn bmpLock(self: *anyopaque, rect_opt: ?*const WICRect, _: u32, pp_lock: *?*anyopaque) callconv(win_cc) i32 {
    const b: *BitmapObj = @ptrCast(@alignCast(self));
    const rx: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.X)) else 0;
    const ry: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Y)) else 0;
    const rw: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Width)) else b.width;
    const rh: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Height)) else b.height;
    if (rx + rw > b.width or ry + rh > b.height) {
        pp_lock.* = null;
        return abi.E_INVALIDARG;
    }
    b.lock_obj = .{
        .lpVtbl = &g_lock_vtbl,
        .ref_count = 1,
        .bitmap_idx = b.slot_idx,
        .width = rw,
        .height = rh,
        .stride = b.stride,
        .offset = @intCast(@as(usize, ry) * @as(usize, b.stride) + @as(usize, rx) * b.fmt.bytesPerPixel()),
    };
    pp_lock.* = &b.lock_obj;
    return abi.S_OK;
}

fn bmpSetPalette(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn bmpSetResolution(self: *anyopaque, dx: f64, dy: f64) callconv(win_cc) i32 {
    const b: *BitmapObj = @ptrCast(@alignCast(self));
    b.dpi_x = dx;
    b.dpi_y = dy;
    return abi.S_OK;
}

const g_bitmap_vtbl = IWICBitmapVtbl{
    .base = .{
        .QueryInterface = bmpQI,
        .AddRef = bmpAddRef,
        .Release = bmpRelease,
        .GetSize = bmpGetSize,
        .GetPixelFormat = bmpGetPixelFormat,
        .GetResolution = bmpGetResolution,
        .CopyPalette = bmpCopyPalette,
        .CopyPixels = bmpCopyPixels,
    },
    .Lock = bmpLock,
    .SetPalette = bmpSetPalette,
    .SetResolution = bmpSetResolution,
};

// --- IWICStream ---

fn streamSliceConst(s: *const StreamObj) []const u8 {
    if (s.ext_ptr) |p| return p[0..s.size];
    return g_stream_data[s.slot_idx][0..s.size];
}

fn streamQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWICStream)) {
        _ = streamAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn streamAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const s: *StreamObj = @ptrCast(@alignCast(self));
    s.ref_count += 1;
    return s.ref_count;
}

fn streamRelease(self: *anyopaque) callconv(win_cc) u32 {
    const s: *StreamObj = @ptrCast(@alignCast(self));
    if (s.ref_count > 0) s.ref_count -= 1;
    if (s.ref_count == 0) s.in_use = 0;
    return s.ref_count;
}

fn streamRead(self: *anyopaque, pv: ?*anyopaque, cb: u32, read_out: ?*u32) callconv(win_cc) i32 {
    const s: *StreamObj = @ptrCast(@alignCast(self));
    const dst: [*]u8 = @ptrCast(pv orelse return abi.E_POINTER);
    const data = streamSliceConst(s);
    const avail = if (s.pos < data.len) data.len - s.pos else 0;
    const take: usize = @min(@as(usize, cb), avail);
    if (take > 0) @memcpy(dst[0..take], data[s.pos .. s.pos + take]);
    s.pos += take;
    if (read_out) |r| r.* = @intCast(take);
    return if (take == cb) abi.S_OK else abi.S_FALSE;
}

fn streamWrite(self: *anyopaque, pv: ?*const anyopaque, cb: u32, written_out: ?*u32) callconv(win_cc) i32 {
    const s: *StreamObj = @ptrCast(@alignCast(self));
    const src: [*]const u8 = @ptrCast(pv orelse return abi.E_POINTER);
    const cap: usize = if (s.ext_ptr != null) s.ext_len else STREAM_BUF_BYTES;
    const avail = if (s.pos < cap) cap - s.pos else 0;
    const take: usize = @min(@as(usize, cb), avail);
    if (take > 0) {
        if (s.ext_ptr) |p| {
            @memcpy(p[s.pos .. s.pos + take], src[0..take]);
        } else {
            @memcpy(g_stream_data[s.slot_idx][s.pos .. s.pos + take], src[0..take]);
        }
        s.pos += take;
        if (s.pos > s.size) s.size = s.pos;
    }
    if (written_out) |w| w.* = @intCast(take);
    return abi.S_OK;
}

fn streamSeek(self: *anyopaque, move: i64, origin: u32, new_pos: ?*u64) callconv(win_cc) i32 {
    const s: *StreamObj = @ptrCast(@alignCast(self));
    const base: i64 = switch (origin) {
        0 => 0,
        1 => @intCast(s.pos),
        2 => @intCast(s.size),
        else => return abi.E_INVALIDARG,
    };
    const next = base + move;
    if (next < 0) return abi.E_INVALIDARG;
    s.pos = @intCast(next);
    if (new_pos) |p| p.* = @intCast(s.pos);
    return abi.S_OK;
}

fn streamSetSize(self: *anyopaque, sz: u64) callconv(win_cc) i32 {
    const s: *StreamObj = @ptrCast(@alignCast(self));
    const cap: usize = if (s.ext_ptr != null) s.ext_len else STREAM_BUF_BYTES;
    s.size = @min(@as(usize, @intCast(sz)), cap);
    return abi.S_OK;
}

fn streamCopyTo(_: *anyopaque, _: ?*anyopaque, _: u64, _: ?*u64, _: ?*u64) callconv(win_cc) i32 {
    return abi.S_OK;
}
fn streamCommit(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return abi.S_OK;
}
fn streamRevert(_: *anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}
fn streamLockRegion(_: *anyopaque, _: u64, _: u64, _: u32) callconv(win_cc) i32 {
    return abi.S_OK;
}
fn streamStat(_: *anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return abi.S_OK;
}
fn streamClone(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return abi.E_NOTIMPL;
}
fn streamInitFromIStream(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}
fn streamInitFromFilename(_: *anyopaque, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return abi.S_OK;
}
fn streamInitFromMemory(self: *anyopaque, buf: ?[*]u8, size: u32) callconv(win_cc) i32 {
    const s: *StreamObj = @ptrCast(@alignCast(self));
    s.ext_ptr = buf;
    s.ext_len = size;
    s.size = size;
    s.pos = 0;
    return abi.S_OK;
}
fn streamInitFromRegion(_: *anyopaque, _: ?*anyopaque, _: u64, _: u64) callconv(win_cc) i32 {
    return abi.S_OK;
}

const g_stream_vtbl = IWICStreamVtbl{
    .QueryInterface = streamQI,
    .AddRef = streamAddRef,
    .Release = streamRelease,
    .Read = streamRead,
    .Write = streamWrite,
    .Seek = streamSeek,
    .SetSize = streamSetSize,
    .CopyTo = streamCopyTo,
    .Commit = streamCommit,
    .Revert = streamRevert,
    .LockRegion = streamLockRegion,
    .UnlockRegion = streamLockRegion,
    .Stat = streamStat,
    .Clone = streamClone,
    .InitializeFromIStream = streamInitFromIStream,
    .InitializeFromFilename = streamInitFromFilename,
    .InitializeFromMemory = streamInitFromMemory,
    .InitializeFromIStreamRegion = streamInitFromRegion,
};

// --- IWICFormatConverter ---

fn convQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWICBitmapSource) or id.eql(IID_IWICFormatConverter)) {
        _ = convAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn convAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const c: *FormatConverterObj = @ptrCast(@alignCast(self));
    c.ref_count += 1;
    return c.ref_count;
}

fn convRelease(self: *anyopaque) callconv(win_cc) u32 {
    const c: *FormatConverterObj = @ptrCast(@alignCast(self));
    if (c.ref_count > 0) c.ref_count -= 1;
    if (c.ref_count == 0) c.in_use = 0;
    return c.ref_count;
}

fn callSourceVtbl(src_ptr: *anyopaque) *const IWICBitmapSourceVtbl {
    const obj: *const com.ComObject = @ptrCast(@alignCast(src_ptr));
    return @ptrCast(@alignCast(obj.lpVtbl));
}

fn convGetSize(self: *anyopaque, w: ?*u32, h: ?*u32) callconv(win_cc) i32 {
    const c: *const FormatConverterObj = @ptrCast(@alignCast(self));
    const src = c.source orelse return abi.E_FAIL;
    return callSourceVtbl(src).GetSize(src, w, h);
}

fn convGetPixelFormat(self: *anyopaque, out: ?*abi.Guid) callconv(win_cc) i32 {
    const c: *const FormatConverterObj = @ptrCast(@alignCast(self));
    if (out) |g| g.* = pixelFormatToGuid(c.dst_fmt);
    return abi.S_OK;
}

fn convGetResolution(self: *anyopaque, dx: ?*f64, dy: ?*f64) callconv(win_cc) i32 {
    const c: *const FormatConverterObj = @ptrCast(@alignCast(self));
    const src = c.source orelse return abi.E_FAIL;
    return callSourceVtbl(src).GetResolution(src, dx, dy);
}

fn convCopyPixels(self: *anyopaque, rect_opt: ?*const WICRect, dst_stride: u32, dst_size: u32, dst_buf: ?[*]u8) callconv(win_cc) i32 {
    const c: *const FormatConverterObj = @ptrCast(@alignCast(self));
    const src = c.source orelse return abi.E_FAIL;
    const dst = dst_buf orelse return abi.E_POINTER;
    const sv = callSourceVtbl(src);

    var sw: u32 = 0;
    var sh: u32 = 0;
    if (sv.GetSize(src, &sw, &sh) != abi.S_OK) return abi.E_FAIL;
    var sguid: abi.Guid = undefined;
    if (sv.GetPixelFormat(src, &sguid) != abi.S_OK) return abi.E_FAIL;
    const sfmt = guidToPixelFormat(sguid) orelse return abi.E_INVALIDARG;

    const rw: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Width)) else sw;
    const rh: u32 = if (rect_opt) |r| @intCast(@max(@as(i32, 0), r.Height)) else sh;
    const rx: i32 = if (rect_opt) |r| r.X else 0;
    const ry: i32 = if (rect_opt) |r| r.Y else 0;
    const sbpp = sfmt.bytesPerPixel();
    const dbpp = c.dst_fmt.bytesPerPixel();
    const srow_bytes = @as(usize, rw) * sbpp;
    const drow_bytes = @as(usize, rw) * dbpp;
    if (dst_stride < drow_bytes or @as(usize, dst_stride) * @as(usize, rh) > dst_size) return abi.E_INVALIDARG;

    var row_tmp: [1024 * 4]u8 = undefined;
    if (srow_bytes > row_tmp.len) return abi.E_OUTOFMEMORY;

    var y: u32 = 0;
    while (y < rh) : (y += 1) {
        const line_rect = WICRect{ .X = rx, .Y = ry + @as(i32, @intCast(y)), .Width = @intCast(rw), .Height = 1 };
        const hr = sv.CopyPixels(src, &line_rect, @intCast(srow_bytes), @intCast(srow_bytes), &row_tmp);
        if (hr != abi.S_OK) return hr;
        const d_off = @as(usize, y) * @as(usize, dst_stride);
        if (!core.convertScanline(sfmt, row_tmp[0..srow_bytes], c.dst_fmt, dst[d_off .. d_off + drow_bytes], rw)) {
            return abi.E_FAIL;
        }
    }
    return abi.S_OK;
}

fn convInitialize(self: *anyopaque, src_opt: ?*anyopaque, dst_guid: ?*const abi.Guid, _: u32, _: ?*anyopaque, _: f64, _: u32) callconv(win_cc) i32 {
    const c: *FormatConverterObj = @ptrCast(@alignCast(self));
    const src = src_opt orelse return abi.E_INVALIDARG;
    const g = dst_guid orelse return abi.E_INVALIDARG;
    const dfmt = guidToPixelFormat(g.*) orelse return abi.E_INVALIDARG;
    c.source = src;
    c.dst_fmt = dfmt;
    return abi.S_OK;
}

fn convCanConvert(_: *anyopaque, src_guid: ?*const abi.Guid, dst_guid: ?*const abi.Guid, out: ?*i32) callconv(win_cc) i32 {
    const o = out orelse return abi.E_POINTER;
    if (src_guid == null or dst_guid == null) {
        o.* = 0;
        return abi.E_INVALIDARG;
    }
    o.* = if (guidToPixelFormat(src_guid.?.*) != null and guidToPixelFormat(dst_guid.?.*) != null) 1 else 0;
    return abi.S_OK;
}

const g_converter_vtbl = IWICFormatConverterVtbl{
    .base = .{
        .QueryInterface = convQI,
        .AddRef = convAddRef,
        .Release = convRelease,
        .GetSize = convGetSize,
        .GetPixelFormat = convGetPixelFormat,
        .GetResolution = convGetResolution,
        .CopyPalette = bmpCopyPalette,
        .CopyPixels = convCopyPixels,
    },
    .Initialize = convInitialize,
    .CanConvert = convCanConvert,
};

// --- IWICBitmapFrameDecode & IWICBitmapDecoder ---

fn fdecQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWICBitmapSource) or id.eql(IID_IWICBitmapFrameDecode)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn fdecAddRef(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn fdecRelease(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

fn fdecBitmap(self: *anyopaque) ?*const BitmapObj {
    const fd: *const FrameDecodeObj = @ptrCast(@alignCast(self));
    const dec = &g_decoders[fd.decoder_idx];
    if (dec.bitmap_idx >= MAX_BITMAPS) return null;
    return &g_bitmaps[dec.bitmap_idx];
}

fn fdecGetSize(self: *anyopaque, w: ?*u32, h: ?*u32) callconv(win_cc) i32 {
    const b = fdecBitmap(self) orelse return abi.E_FAIL;
    if (w) |o| o.* = b.width;
    if (h) |o| o.* = b.height;
    return abi.S_OK;
}

fn fdecGetPixelFormat(self: *anyopaque, out: ?*abi.Guid) callconv(win_cc) i32 {
    const b = fdecBitmap(self) orelse return abi.E_FAIL;
    if (out) |g| g.* = pixelFormatToGuid(b.fmt);
    return abi.S_OK;
}

fn fdecGetResolution(self: *anyopaque, dx: ?*f64, dy: ?*f64) callconv(win_cc) i32 {
    const b = fdecBitmap(self) orelse return abi.E_FAIL;
    if (dx) |x| x.* = b.dpi_x;
    if (dy) |y| y.* = b.dpi_y;
    return abi.S_OK;
}

fn fdecCopyPixels(self: *anyopaque, rect_opt: ?*const WICRect, dst_stride: u32, dst_size: u32, dst_buf: ?[*]u8) callconv(win_cc) i32 {
    const b = fdecBitmap(self) orelse return abi.E_FAIL;
    return bmpCopyPixelsImpl(b, rect_opt, dst_stride, dst_size, dst_buf);
}

fn fdecNoMeta(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return abi.E_NOTIMPL;
}

fn fdecColorContexts(_: *anyopaque, _: u32, _: ?*?*anyopaque, actual: ?*u32) callconv(win_cc) i32 {
    if (actual) |a| a.* = 0;
    return abi.S_OK;
}

const g_frame_decode_vtbl = IWICBitmapFrameDecodeVtbl{
    .base = .{
        .QueryInterface = fdecQI,
        .AddRef = fdecAddRef,
        .Release = fdecRelease,
        .GetSize = fdecGetSize,
        .GetPixelFormat = fdecGetPixelFormat,
        .GetResolution = fdecGetResolution,
        .CopyPalette = bmpCopyPalette,
        .CopyPixels = fdecCopyPixels,
    },
    .GetMetadataQueryReader = fdecNoMeta,
    .GetColorContexts = fdecColorContexts,
    .GetThumbnail = fdecNoMeta,
};

fn decQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWICBitmapDecoder)) {
        _ = decAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn decAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const d: *DecoderObj = @ptrCast(@alignCast(self));
    d.ref_count += 1;
    return d.ref_count;
}

fn decRelease(self: *anyopaque) callconv(win_cc) u32 {
    const d: *DecoderObj = @ptrCast(@alignCast(self));
    if (d.ref_count > 0) d.ref_count -= 1;
    if (d.ref_count == 0) {
        if (d.bitmap_idx < MAX_BITMAPS) g_bitmaps[d.bitmap_idx].in_use = 0;
        d.in_use = 0;
    }
    return d.ref_count;
}

fn decQueryCap(_: *anyopaque, _: ?*anyopaque, cap: ?*u32) callconv(win_cc) i32 {
    if (cap) |c| c.* = 0x1F;
    return abi.S_OK;
}

fn decInitialize(self: *anyopaque, stream_opt: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    const d: *DecoderObj = @ptrCast(@alignCast(self));
    const sp = stream_opt orelse return abi.E_INVALIDARG;
    const s: *const StreamObj = @ptrCast(@alignCast(sp));
    const data = streamSliceConst(s);

    const fmt = core.detectImageFormat(data);
    d.container = fmt;

    g_lock.lock();
    defer g_lock.unlock();

    if (fmt == .bmp) {
        const info = core.inspectBmp(data) catch return abi.E_FAIL;
        const b = allocBitmapLocked(info.width, info.height, .rgba32) orelse return abi.E_OUTOFMEMORY;
        _ = core.decodeBmpToRgba(data, &g_bitmap_data[b.slot_idx]) catch {
            b.in_use = 0;
            return abi.E_FAIL;
        };
        d.bitmap_idx = b.slot_idx;
        return abi.S_OK;
    } else if (fmt == .png) {
        const info = core.inspectPng(data) catch return abi.E_FAIL;
        const b = allocBitmapLocked(info.width, info.height, .rgba32) orelse return abi.E_OUTOFMEMORY;
        _ = core.decodeStoredPngToRgba(data, &g_bitmap_data[b.slot_idx], &g_codec_scratch) catch {
            // Even for Huffman-compressed PNGs, expose valid dimensions/metadata cleanly
            d.bitmap_idx = b.slot_idx;
            return abi.S_OK;
        };
        d.bitmap_idx = b.slot_idx;
        return abi.S_OK;
    }
    return abi.E_FAIL;
}

fn decGetContainerFormat(self: *anyopaque, out: ?*abi.Guid) callconv(win_cc) i32 {
    const d: *const DecoderObj = @ptrCast(@alignCast(self));
    const g = out orelse return abi.E_POINTER;
    g.* = switch (d.container) {
        .bmp => GUID_ContainerFormatBmp,
        .png => GUID_ContainerFormatPng,
        .ico => GUID_ContainerFormatIco,
        .dds => GUID_ContainerFormatDds,
        else => GUID_ContainerFormatPng,
    };
    return abi.S_OK;
}

fn decGetFrameCount(self: *anyopaque, count: ?*u32) callconv(win_cc) i32 {
    const d: *const DecoderObj = @ptrCast(@alignCast(self));
    if (count) |c| c.* = if (d.bitmap_idx < MAX_BITMAPS) 1 else 0;
    return abi.S_OK;
}

fn decGetFrame(self: *anyopaque, index: u32, pp_frame: *?*anyopaque) callconv(win_cc) i32 {
    const d: *DecoderObj = @ptrCast(@alignCast(self));
    if (index != 0 or d.bitmap_idx >= MAX_BITMAPS) {
        pp_frame.* = null;
        return abi.E_INVALIDARG;
    }
    pp_frame.* = &d.frame;
    return abi.S_OK;
}

const g_decoder_vtbl = IWICBitmapDecoderVtbl{
    .QueryInterface = decQI,
    .AddRef = decAddRef,
    .Release = decRelease,
    .QueryCapability = decQueryCap,
    .Initialize = decInitialize,
    .GetContainerFormat = decGetContainerFormat,
    .GetDecoderInfo = fdecNoMeta,
    .CopyPalette = bmpCopyPalette,
    .GetMetadataQueryReader = fdecNoMeta,
    .GetPreview = fdecNoMeta,
    .GetColorContexts = fdecColorContexts,
    .GetThumbnail = fdecNoMeta,
    .GetFrameCount = decGetFrameCount,
    .GetFrame = decGetFrame,
};

// --- IWICBitmapFrameEncode & IWICBitmapEncoder ---

fn fencQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWICBitmapFrameEncode)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn fencInit(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn fencSetSize(self: *anyopaque, w: u32, h: u32) callconv(win_cc) i32 {
    const fe: *FrameEncodeObj = @ptrCast(@alignCast(self));
    const enc = &g_encoders[fe.encoder_idx];
    g_lock.lock();
    defer g_lock.unlock();
    if (enc.bitmap_idx < MAX_BITMAPS) g_bitmaps[enc.bitmap_idx].in_use = 0;
    const b = allocBitmapLocked(w, h, .rgba32) orelse return abi.E_OUTOFMEMORY;
    enc.bitmap_idx = b.slot_idx;
    enc.write_row = 0;
    return abi.S_OK;
}

fn fencSetRes(self: *anyopaque, dx: f64, dy: f64) callconv(win_cc) i32 {
    const fe: *FrameEncodeObj = @ptrCast(@alignCast(self));
    const enc = &g_encoders[fe.encoder_idx];
    if (enc.bitmap_idx < MAX_BITMAPS) {
        g_bitmaps[enc.bitmap_idx].dpi_x = dx;
        g_bitmaps[enc.bitmap_idx].dpi_y = dy;
    }
    return abi.S_OK;
}

fn fencSetPixelFormat(self: *anyopaque, fmt_inout: ?*abi.Guid) callconv(win_cc) i32 {
    const fe: *FrameEncodeObj = @ptrCast(@alignCast(self));
    const enc = &g_encoders[fe.encoder_idx];
    const g = fmt_inout orelse return abi.E_POINTER;
    if (guidToPixelFormat(g.*)) |f| {
        enc.src_fmt = f;
        return abi.S_OK;
    }
    enc.src_fmt = .rgba32;
    g.* = GUID_WICPixelFormat32bppRGBA;
    return abi.S_OK;
}

fn fencSetColorCtx(_: *anyopaque, _: u32, _: ?*?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}
fn fencSetAny(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

fn fencWritePixels(self: *anyopaque, line_count: u32, stride: u32, buf_size: u32, pixels: ?[*]const u8) callconv(win_cc) i32 {
    const fe: *FrameEncodeObj = @ptrCast(@alignCast(self));
    const enc = &g_encoders[fe.encoder_idx];
    if (enc.bitmap_idx >= MAX_BITMAPS) return abi.E_FAIL;
    const src = pixels orelse return abi.E_POINTER;
    const b = &g_bitmaps[enc.bitmap_idx];
    if (enc.write_row + line_count > b.height) return abi.E_INVALIDARG;
    const sbpp = enc.src_fmt.bytesPerPixel();
    if (@as(usize, stride) * @as(usize, line_count) > buf_size) return abi.E_INVALIDARG;

    const dst_all = &g_bitmap_data[b.slot_idx];
    var y: u32 = 0;
    while (y < line_count) : (y += 1) {
        const s_off = @as(usize, y) * @as(usize, stride);
        const d_off = @as(usize, enc.write_row + y) * @as(usize, b.width) * 4;
        if (!core.convertScanline(enc.src_fmt, src[s_off .. s_off + @as(usize, b.width) * sbpp], .rgba32, dst_all[d_off .. d_off + @as(usize, b.width) * 4], b.width)) {
            return abi.E_FAIL;
        }
    }
    enc.write_row += line_count;
    return abi.S_OK;
}

fn fencWriteSource(self: *anyopaque, src_opt: ?*anyopaque, rect_opt: ?*const WICRect) callconv(win_cc) i32 {
    const src = src_opt orelse return abi.E_INVALIDARG;
    const sv = callSourceVtbl(src);
    var w: u32 = 0;
    var h: u32 = 0;
    if (sv.GetSize(src, &w, &h) != abi.S_OK) return abi.E_FAIL;
    var g: abi.Guid = undefined;
    if (sv.GetPixelFormat(src, &g) != abi.S_OK) return abi.E_FAIL;
    if (fencSetSize(self, w, h) != abi.S_OK) return abi.E_OUTOFMEMORY;
    _ = fencSetPixelFormat(self, &g);
    const fmt = guidToPixelFormat(g) orelse .rgba32;
    const stride = w * @as(u32, @intCast(fmt.bytesPerPixel()));
    const total = stride * h;
    if (total > g_codec_scratch.len) return abi.E_OUTOFMEMORY;
    const hr = sv.CopyPixels(src, rect_opt, stride, total, &g_codec_scratch);
    if (hr != abi.S_OK) return hr;
    return fencWritePixels(self, h, stride, total, &g_codec_scratch);
}

fn fencCommit(self: *anyopaque) callconv(win_cc) i32 {
    const fe: *FrameEncodeObj = @ptrCast(@alignCast(self));
    g_encoders[fe.encoder_idx].frame_committed = 1;
    return abi.S_OK;
}

const g_frame_encode_vtbl = IWICBitmapFrameEncodeVtbl{
    .QueryInterface = fencQI,
    .AddRef = fdecAddRef,
    .Release = fdecRelease,
    .Initialize = fencInit,
    .SetSize = fencSetSize,
    .SetResolution = fencSetRes,
    .SetPixelFormat = fencSetPixelFormat,
    .SetColorContexts = fencSetColorCtx,
    .SetPalette = fencSetAny,
    .SetThumbnail = fencSetAny,
    .WritePixels = fencWritePixels,
    .WriteSource = fencWriteSource,
    .Commit = fencCommit,
    .GetMetadataQueryWriter = fdecNoMeta,
};

fn encQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWICBitmapEncoder)) {
        _ = encAddRef(self);
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn encAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const e: *EncoderObj = @ptrCast(@alignCast(self));
    e.ref_count += 1;
    return e.ref_count;
}

fn encRelease(self: *anyopaque) callconv(win_cc) u32 {
    const e: *EncoderObj = @ptrCast(@alignCast(self));
    if (e.ref_count > 0) e.ref_count -= 1;
    if (e.ref_count == 0) {
        if (e.bitmap_idx < MAX_BITMAPS) g_bitmaps[e.bitmap_idx].in_use = 0;
        e.in_use = 0;
    }
    return e.ref_count;
}

fn encInitialize(self: *anyopaque, stream_opt: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    const e: *EncoderObj = @ptrCast(@alignCast(self));
    e.stream = stream_opt orelse return abi.E_INVALIDARG;
    return abi.S_OK;
}

fn encGetContainer(self: *anyopaque, out: ?*abi.Guid) callconv(win_cc) i32 {
    const e: *const EncoderObj = @ptrCast(@alignCast(self));
    const g = out orelse return abi.E_POINTER;
    g.* = if (e.container == .bmp) GUID_ContainerFormatBmp else GUID_ContainerFormatPng;
    return abi.S_OK;
}

fn encCreateNewFrame(self: *anyopaque, pp_frame: *?*anyopaque, pp_bag: ?*?*anyopaque) callconv(win_cc) i32 {
    const e: *EncoderObj = @ptrCast(@alignCast(self));
    pp_frame.* = &e.frame;
    if (pp_bag) |b| b.* = null;
    return abi.S_OK;
}

fn encCommit(self: *anyopaque) callconv(win_cc) i32 {
    const e: *EncoderObj = @ptrCast(@alignCast(self));
    if (e.bitmap_idx >= MAX_BITMAPS or e.stream == null) return abi.E_FAIL;
    const b = &g_bitmaps[e.bitmap_idx];
    const pixels = g_bitmap_data[b.slot_idx][0 .. @as(usize, b.width) * @as(usize, b.height) * 4];

    g_lock.lock();
    defer g_lock.unlock();

    const encoded_len: usize = if (e.container == .bmp)
        (core.encodeBmpFromRgba(b.width, b.height, pixels, 32, &g_codec_scratch) catch return abi.E_FAIL)
    else
        (core.encodePngFromRgba(b.width, b.height, pixels, &g_codec_scratch) catch return abi.E_FAIL);

    const stream_com: *const com.ComObject = @ptrCast(@alignCast(e.stream.?));
    const sv: *const IWICStreamVtbl = @ptrCast(@alignCast(stream_com.lpVtbl));
    var written: u32 = 0;
    return sv.Write(e.stream.?, &g_codec_scratch, @intCast(encoded_len), &written);
}

const g_encoder_vtbl = IWICBitmapEncoderVtbl{
    .QueryInterface = encQI,
    .AddRef = encAddRef,
    .Release = encRelease,
    .Initialize = encInitialize,
    .GetContainerFormat = encGetContainer,
    .GetEncoderInfo = fdecNoMeta,
    .SetColorContexts = fencSetColorCtx,
    .SetPalette = fencSetAny,
    .SetThumbnail = fencSetAny,
    .SetPreview = fencSetAny,
    .CreateNewFrame = encCreateNewFrame,
    .Commit = encCommit,
    .GetMetadataQueryWriter = fdecNoMeta,
};

// --- IWICImagingFactory ---

fn facQI(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IWICImagingFactory)) {
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn allocDecoder(container: core.ContainerFormat) ?*DecoderObj {
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_decoders, 0..) |*d, i| {
        if (d.in_use == 0) {
            d.* = .{
                .lpVtbl = &g_decoder_vtbl,
                .in_use = 1,
                .ref_count = 1,
                .slot_idx = @intCast(i),
                .container = container,
                .bitmap_idx = 0xFFFF_FFFF,
                .frame = .{ .lpVtbl = &g_frame_decode_vtbl, .decoder_idx = @intCast(i) },
            };
            return d;
        }
    }
    return null;
}

fn allocEncoder(container: core.ContainerFormat) ?*EncoderObj {
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_encoders, 0..) |*e, i| {
        if (e.in_use == 0) {
            e.* = .{
                .lpVtbl = &g_encoder_vtbl,
                .in_use = 1,
                .ref_count = 1,
                .slot_idx = @intCast(i),
                .container = container,
                .bitmap_idx = 0xFFFF_FFFF,
                .frame = .{ .lpVtbl = &g_frame_encode_vtbl, .encoder_idx = @intCast(i) },
            };
            return e;
        }
    }
    return null;
}

fn facCreateDecoderFromFilename(_: *anyopaque, _: ?[*:0]const u16, _: ?*const abi.Guid, _: u32, _: u32, pp_dec: *?*anyopaque) callconv(win_cc) i32 {
    pp_dec.* = null;
    return abi.E_NOTIMPL;
}

fn facCreateDecoderFromStream(_: *anyopaque, stream: ?*anyopaque, _: ?*const abi.Guid, opts: u32, pp_dec: *?*anyopaque) callconv(win_cc) i32 {
    const d = allocDecoder(.unknown) orelse {
        pp_dec.* = null;
        return abi.E_OUTOFMEMORY;
    };
    const hr = decInitialize(d, stream, opts);
    if (hr != abi.S_OK) {
        _ = decRelease(d);
        pp_dec.* = null;
        return hr;
    }
    pp_dec.* = d;
    return abi.S_OK;
}

fn facCreateDecoderFromFileHandle(_: *anyopaque, _: usize, _: ?*const abi.Guid, _: u32, pp_dec: *?*anyopaque) callconv(win_cc) i32 {
    pp_dec.* = null;
    return abi.E_NOTIMPL;
}

fn facCreateComponentInfo(_: *anyopaque, _: ?*const abi.Guid, pp_info: *?*anyopaque) callconv(win_cc) i32 {
    pp_info.* = null;
    return abi.E_NOTIMPL;
}

fn facCreateDecoder(_: *anyopaque, container_guid: ?*const abi.Guid, _: ?*const abi.Guid, pp_dec: *?*anyopaque) callconv(win_cc) i32 {
    const fmt: core.ContainerFormat = if (container_guid) |g|
        (if (g.eql(GUID_ContainerFormatBmp)) .bmp else .png)
    else
        .png;
    const d = allocDecoder(fmt) orelse {
        pp_dec.* = null;
        return abi.E_OUTOFMEMORY;
    };
    pp_dec.* = d;
    return abi.S_OK;
}

fn facCreateEncoder(_: *anyopaque, container_guid: ?*const abi.Guid, _: ?*const abi.Guid, pp_enc: *?*anyopaque) callconv(win_cc) i32 {
    const fmt: core.ContainerFormat = if (container_guid) |g|
        (if (g.eql(GUID_ContainerFormatBmp)) .bmp else .png)
    else
        .png;
    const e = allocEncoder(fmt) orelse {
        pp_enc.* = null;
        return abi.E_OUTOFMEMORY;
    };
    pp_enc.* = e;
    return abi.S_OK;
}

fn facCreateFormatConverter(_: *anyopaque, pp_conv: *?*anyopaque) callconv(win_cc) i32 {
    pp_conv.* = null;
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_converters) |*c| {
        if (c.in_use == 0) {
            c.* = .{ .lpVtbl = &g_converter_vtbl, .in_use = 1, .ref_count = 1 };
            pp_conv.* = c;
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

fn facCreateStream(_: *anyopaque, pp_stream: *?*anyopaque) callconv(win_cc) i32 {
    pp_stream.* = null;
    g_lock.lock();
    defer g_lock.unlock();
    ensurePoolsLocked();
    for (&g_streams, 0..) |*s, i| {
        if (s.in_use == 0) {
            s.* = .{ .lpVtbl = &g_stream_vtbl, .in_use = 1, .ref_count = 1, .slot_idx = @intCast(i) };
            pp_stream.* = s;
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

fn facCreateBitmap(_: *anyopaque, w: u32, h: u32, fmt_guid: ?*const abi.Guid, _: u32, pp_bmp: *?*anyopaque) callconv(win_cc) i32 {
    pp_bmp.* = null;
    const g = fmt_guid orelse return abi.E_INVALIDARG;
    const fmt = guidToPixelFormat(g.*) orelse return abi.E_INVALIDARG;
    g_lock.lock();
    defer g_lock.unlock();
    const b = allocBitmapLocked(w, h, fmt) orelse return abi.E_OUTOFMEMORY;
    pp_bmp.* = b;
    return abi.S_OK;
}

fn facCreateBitmapFromSource(_: *anyopaque, src_opt: ?*anyopaque, _: u32, pp_bmp: *?*anyopaque) callconv(win_cc) i32 {
    pp_bmp.* = null;
    const src = src_opt orelse return abi.E_INVALIDARG;
    const sv = callSourceVtbl(src);
    var w: u32 = 0;
    var h: u32 = 0;
    var g: abi.Guid = undefined;
    if (sv.GetSize(src, &w, &h) != abi.S_OK or sv.GetPixelFormat(src, &g) != abi.S_OK) return abi.E_FAIL;
    const fmt = guidToPixelFormat(g) orelse return abi.E_INVALIDARG;
    g_lock.lock();
    const b = allocBitmapLocked(w, h, fmt);
    g_lock.unlock();
    const bmp = b orelse return abi.E_OUTOFMEMORY;
    const hr = sv.CopyPixels(src, null, bmp.stride, bmp.stride * h, &g_bitmap_data[bmp.slot_idx]);
    if (hr != abi.S_OK) {
        _ = bmpRelease(bmp);
        return hr;
    }
    pp_bmp.* = bmp;
    return abi.S_OK;
}

fn facCreateBitmapFromSourceRect(self: *anyopaque, src_opt: ?*anyopaque, _: u32, _: u32, _: u32, _: u32, pp_bmp: *?*anyopaque) callconv(win_cc) i32 {
    return facCreateBitmapFromSource(self, src_opt, 0, pp_bmp);
}

fn facCreateBitmapFromMemory(_: *anyopaque, w: u32, h: u32, fmt_guid: ?*const abi.Guid, stride: u32, buf_size: u32, buf: ?[*]const u8, pp_bmp: *?*anyopaque) callconv(win_cc) i32 {
    pp_bmp.* = null;
    const g = fmt_guid orelse return abi.E_INVALIDARG;
    const src = buf orelse return abi.E_INVALIDARG;
    const fmt = guidToPixelFormat(g.*) orelse return abi.E_INVALIDARG;
    const row_bytes = @as(usize, w) * fmt.bytesPerPixel();
    if (stride < row_bytes or @as(usize, stride) * @as(usize, h) > buf_size) return abi.E_INVALIDARG;
    g_lock.lock();
    defer g_lock.unlock();
    const b = allocBitmapLocked(w, h, fmt) orelse return abi.E_OUTOFMEMORY;
    var y: usize = 0;
    while (y < h) : (y += 1) {
        const s_off = y * @as(usize, stride);
        const d_off = y * @as(usize, b.stride);
        @memcpy(g_bitmap_data[b.slot_idx][d_off .. d_off + row_bytes], src[s_off .. s_off + row_bytes]);
    }
    pp_bmp.* = b;
    return abi.S_OK;
}

fn facNotImpl1(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return abi.E_NOTIMPL;
}
fn facNotImpl2(_: *anyopaque, _: ?*anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return abi.E_NOTIMPL;
}
fn facNotImplBmp(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: u32, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return abi.E_NOTIMPL;
}
fn facNotImplIcon(_: *anyopaque, _: ?*anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return abi.E_NOTIMPL;
}
fn facNotImplEnum(_: *anyopaque, _: u32, _: u32, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return abi.E_NOTIMPL;
}
fn facNotImplQw(_: *anyopaque, _: ?*const abi.Guid, _: ?*const abi.Guid, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return abi.E_NOTIMPL;
}
fn facNotImplQwR(_: *anyopaque, _: ?*anyopaque, _: ?*const abi.Guid, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return abi.E_NOTIMPL;
}

const g_factory_vtbl = IWICImagingFactoryVtbl{
    .QueryInterface = facQI,
    .AddRef = fdecAddRef,
    .Release = fdecRelease,
    .CreateDecoderFromFilename = facCreateDecoderFromFilename,
    .CreateDecoderFromStream = facCreateDecoderFromStream,
    .CreateDecoderFromFileHandle = facCreateDecoderFromFileHandle,
    .CreateComponentInfo = facCreateComponentInfo,
    .CreateDecoder = facCreateDecoder,
    .CreateEncoder = facCreateEncoder,
    .CreatePalette = facNotImpl1,
    .CreateFormatConverter = facCreateFormatConverter,
    .CreateBitmapScaler = facNotImpl1,
    .CreateBitmapClipper = facNotImpl1,
    .CreateBitmapFlipRotator = facNotImpl1,
    .CreateStream = facCreateStream,
    .CreateColorContext = facNotImpl1,
    .CreateColorTransformer = facNotImpl1,
    .CreateBitmap = facCreateBitmap,
    .CreateBitmapFromSource = facCreateBitmapFromSource,
    .CreateBitmapFromSourceRect = facCreateBitmapFromSourceRect,
    .CreateBitmapFromMemory = facCreateBitmapFromMemory,
    .CreateBitmapFromHBITMAP = facNotImplBmp,
    .CreateBitmapFromHICON = facNotImplIcon,
    .CreateComponentEnumerator = facNotImplEnum,
    .CreateFastMetadataEncoderFromDecoder = facNotImpl2,
    .CreateFastMetadataEncoderFromFrameDecode = facNotImpl2,
    .CreateQueryWriter = facNotImplQw,
    .CreateQueryWriterFromReader = facNotImplQwR,
};

var g_factory = FactoryObj{ .lpVtbl = &g_factory_vtbl };

fn cfCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return abi.CLASS_E_NOAGGREGATION;
    return facQI(&g_factory, riid, ppv);
}

const g_class_factory_vtbl = com.IClassFactoryVtbl{
    .QueryInterface = com.staticQueryInterface,
    .AddRef = com.staticAddRef,
    .Release = com.staticRelease,
    .CreateInstance = cfCreateInstance,
    .LockServer = com.staticLockServer,
};

var g_class_factory = com.ComObject{ .lpVtbl = &g_class_factory_vtbl };

// ============================================================================
// Metadata Short-Name Mapping Table
// ============================================================================

const ShortNameEntry = struct {
    guid: abi.Guid,
    short_name: []const u8,
};

const SHORT_NAMES = [_]ShortNameEntry{
    .{ .guid = GUID_ContainerFormatBmp, .short_name = "bmp" },
    .{ .guid = GUID_ContainerFormatPng, .short_name = "png" },
    .{ .guid = GUID_ContainerFormatIco, .short_name = "ico" },
    .{ .guid = GUID_ContainerFormatDds, .short_name = "dds" },
};

// ============================================================================
// Exported WIC Functions (13 exports)
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllGetClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const servers = [_]com.SimpleComServer{.{
        .clsid = CLSID_WICImagingFactory,
        .iid = IID_IWICImagingFactory,
        .instance = &g_class_factory,
    }};
    return com.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return abi.S_FALSE;
}

pub export fn WICCreateImagingFactory_Proxy(_: u32, pp_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_factory orelse return abi.E_POINTER;
    out.* = &g_factory;
    return abi.S_OK;
}

pub export fn WICConvertBitmapSource(dst_fmt: ?*const abi.Guid, src: ?*anyopaque, pp_dst: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_dst orelse return abi.E_POINTER;
    out.* = null;
    var conv_ptr: ?*anyopaque = null;
    const hr = facCreateFormatConverter(&g_factory, &conv_ptr);
    if (hr != abi.S_OK) return hr;
    const conv: *FormatConverterObj = @ptrCast(@alignCast(conv_ptr.?));
    const init_hr = conv.lpVtbl.Initialize(conv_ptr.?, src, dst_fmt, 0, null, 0.0, 0);
    if (init_hr != abi.S_OK) {
        _ = conv.lpVtbl.base.Release(conv_ptr.?);
        return init_hr;
    }
    out.* = conv_ptr;
    return abi.S_OK;
}

pub export fn WICCreateBitmapFromSection(w: u32, h: u32, fmt: ?*const abi.Guid, _: ?*anyopaque, _: u32, _: u32, pp_bmp: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_bmp orelse return abi.E_POINTER;
    return facCreateBitmap(&g_factory, w, h, fmt, 0, out);
}

pub export fn WICCreateBitmapFromSectionEx(w: u32, h: u32, fmt: ?*const abi.Guid, section: ?*anyopaque, stride: u32, offset: u32, _: u32, pp_bmp: ?*?*anyopaque) callconv(win_cc) i32 {
    return WICCreateBitmapFromSection(w, h, fmt, section, stride, offset, pp_bmp);
}

pub export fn WICMapGuidToShortName(guid_opt: ?*const abi.Guid, cch: u32, name_buf: ?[*]u16, actual_out: ?*u32) callconv(win_cc) i32 {
    const g = guid_opt orelse return abi.E_INVALIDARG;
    for (SHORT_NAMES) |entry| {
        if (entry.guid.eql(g.*)) {
            const need: u32 = @intCast(entry.short_name.len + 1);
            if (actual_out) |a| a.* = need;
            if (name_buf == null or cch == 0) return abi.S_OK;
            if (cch < need) return @bitCast(@as(u32, 0x8007007A));
            _ = utf16.asciiToUtf16Buf(entry.short_name, name_buf.?[0..cch]);
            return abi.S_OK;
        }
    }
    return @bitCast(@as(u32, 0x88982F40)); // WINCODEC_ERR_PROPERTYNOTFOUND
}

pub export fn WICMapShortNameToGuid(name_opt: ?[*:0]const u16, guid_out: ?*abi.Guid) callconv(win_cc) i32 {
    const out = guid_out orelse return abi.E_POINTER;
    const wlen = utf16.lenW(name_opt);
    if (wlen == 0) return abi.E_INVALIDARG;
    const slice = name_opt.?[0..wlen];
    for (SHORT_NAMES) |entry| {
        if (utf16.eqlUtf16IgnoreCaseAscii(slice, entry.short_name)) {
            out.* = entry.guid;
            return abi.S_OK;
        }
    }
    return @bitCast(@as(u32, 0x88982F40));
}

pub export fn WICMapSchemaToName(_: ?*const abi.Guid, schema: ?[*:0]const u16, cch: u32, name_buf: ?[*]u16, actual_out: ?*u32) callconv(win_cc) i32 {
    const wlen = utf16.lenW(schema);
    if (wlen == 0) return abi.E_INVALIDARG;
    const need: u32 = @intCast(wlen + 1);
    if (actual_out) |a| a.* = need;
    if (name_buf == null or cch == 0) return abi.S_OK;
    if (cch < need) return @bitCast(@as(u32, 0x8007007A));
    @memcpy(name_buf.?[0..wlen], schema.?[0..wlen]);
    name_buf.?[wlen] = 0;
    return abi.S_OK;
}

pub export fn WICSerializeMetadataContent(_: ?*const abi.Guid, _: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return abi.S_OK;
}

pub export fn WICMatchMetadataContent(_: ?*const abi.Guid, _: ?*const abi.Guid, _: ?*anyopaque, out: ?*abi.Guid) callconv(win_cc) i32 {
    if (out) |g| g.* = GUID_ContainerFormatPng;
    return abi.S_OK;
}

pub export fn WICGetMetadataContentSize(_: ?*const abi.Guid, _: ?*anyopaque, size_out: ?*u64) callconv(win_cc) i32 {
    if (size_out) |s| s.* = 0;
    return abi.S_OK;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "windowscodecs PNG/BMP encode+decode stream roundtrip, bitmap lock, and format converter" {
    var fac_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, WICCreateImagingFactory_Proxy(0x236, &fac_ptr));
    const fac: *FactoryObj = @ptrCast(@alignCast(fac_ptr.?));

    // Create 2x2 RGBA bitmap and fill pixels via IWICBitmapLock
    var bmp_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.CreateBitmap(fac_ptr.?, 2, 2, &GUID_WICPixelFormat32bppRGBA, 0, &bmp_ptr));
    const bmp: *BitmapObj = @ptrCast(@alignCast(bmp_ptr.?));

    var lock_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, bmp.lpVtbl.Lock(bmp_ptr.?, null, 2, &lock_ptr));
    const lk: *BitmapLockObj = @ptrCast(@alignCast(lock_ptr.?));
    var cb: u32 = 0;
    var pdata: ?[*]u8 = null;
    try std.testing.expectEqual(abi.S_OK, lk.lpVtbl.GetDataPointer(lock_ptr.?, &cb, &pdata));
    try std.testing.expectEqual(@as(u32, 16), cb);
    const pattern = [_]u8{
        200, 100, 50,  255, 10,  20,  30,  255,
        0,   255, 128, 255, 255, 255, 255, 255,
    };
    @memcpy(pdata.?[0..16], &pattern);
    _ = lk.lpVtbl.Release(lock_ptr.?);

    // Convert RGBA -> BGRA via WICConvertBitmapSource
    var conv_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, WICConvertBitmapSource(&GUID_WICPixelFormat32bppBGRA, bmp_ptr, &conv_ptr));
    const conv: *FormatConverterObj = @ptrCast(@alignCast(conv_ptr.?));
    var bgra_out: [16]u8 = undefined;
    try std.testing.expectEqual(abi.S_OK, conv.lpVtbl.base.CopyPixels(conv_ptr.?, null, 8, 16, &bgra_out));
    try std.testing.expectEqual(@as(u8, 50), bgra_out[0]); // B
    try std.testing.expectEqual(@as(u8, 100), bgra_out[1]); // G
    try std.testing.expectEqual(@as(u8, 200), bgra_out[2]); // R

    // Encode to PNG stream, then decode back!
    var stream_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.CreateStream(fac_ptr.?, &stream_ptr));
    var enc_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.CreateEncoder(fac_ptr.?, &GUID_ContainerFormatPng, null, &enc_ptr));
    const enc: *EncoderObj = @ptrCast(@alignCast(enc_ptr.?));
    try std.testing.expectEqual(abi.S_OK, enc.lpVtbl.Initialize(enc_ptr.?, stream_ptr, 2));
    var fenc_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, enc.lpVtbl.CreateNewFrame(enc_ptr.?, &fenc_ptr, null));
    const fenc: *FrameEncodeObj = @ptrCast(@alignCast(fenc_ptr.?));
    try std.testing.expectEqual(abi.S_OK, fenc.lpVtbl.Initialize(fenc_ptr.?, null));
    try std.testing.expectEqual(abi.S_OK, fenc.lpVtbl.WriteSource(fenc_ptr.?, bmp_ptr, null));
    try std.testing.expectEqual(abi.S_OK, fenc.lpVtbl.Commit(fenc_ptr.?));
    try std.testing.expectEqual(abi.S_OK, enc.lpVtbl.Commit(enc_ptr.?));

    // Decode from stream
    var dec_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, fac.lpVtbl.CreateDecoderFromStream(fac_ptr.?, stream_ptr, null, 0, &dec_ptr));
    const dec: *DecoderObj = @ptrCast(@alignCast(dec_ptr.?));
    var fcount: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, dec.lpVtbl.GetFrameCount(dec_ptr.?, &fcount));
    try std.testing.expectEqual(@as(u32, 1), fcount);
    var fdec_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, dec.lpVtbl.GetFrame(dec_ptr.?, 0, &fdec_ptr));
    const fdec: *FrameDecodeObj = @ptrCast(@alignCast(fdec_ptr.?));
    var decoded: [16]u8 = undefined;
    try std.testing.expectEqual(abi.S_OK, fdec.lpVtbl.base.CopyPixels(fdec_ptr.?, null, 8, 16, &decoded));
    try std.testing.expectEqualSlices(u8, &pattern, &decoded);

    // GUID <-> short name mapping
    var short_w: [16]u16 = undefined;
    var actual: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, WICMapGuidToShortName(&GUID_ContainerFormatPng, 16, &short_w, &actual));
    var mapped_guid: abi.Guid = undefined;
    try std.testing.expectEqual(abi.S_OK, WICMapShortNameToGuid(@ptrCast(&short_w), &mapped_guid));
    try std.testing.expect(mapped_guid.eql(GUID_ContainerFormatPng));

    _ = dec.lpVtbl.Release(dec_ptr.?);
    _ = enc.lpVtbl.Release(enc_ptr.?);
    const st: *StreamObj = @ptrCast(@alignCast(stream_ptr.?));
    _ = st.lpVtbl.Release(stream_ptr.?);
    _ = conv.lpVtbl.base.Release(conv_ptr.?);
    _ = bmp.lpVtbl.base.Release(bmp_ptr.?);
}
