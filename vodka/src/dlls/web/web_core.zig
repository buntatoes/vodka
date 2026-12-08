// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka Web, XML, HTML Help, Scripting, URI, and MIME Engine (web_core.zig).
// Provides:
//   - From-scratch XmlLite pull parser (IXmlReader) & serializer (IXmlWriter) + encoding wrappers
//   - From-scratch MSXML 1-6 COM servers (DOMDocument, XMLHTTP, SAXXMLReader)
//   - From-scratch Scripting engines (JScript/VBScript IActiveScript/IActiveScriptParse + expr evaluator,
//     Scripting.Dictionary, FileSystemObject, ScriptControl, WshShell)
//   - From-scratch RFC 3986 URI parser & IUri / IUriBuilder COM objects (iertutil)
//   - From-scratch HTML/IE/WebBrowser/NPAPI, HTML Help / CHM ITSF, Internet CPL, MIME (inetcomm),
//     Install Engine (inseng), and DXTransform (dxtrans) COM & API implementations
//
// Portable across x86_64-windows, i386-windows, aarch64-windows, and host zig test.
// Zero libc dependency, zero 64-bit atomics.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const com_base = common.com_base;

pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;
pub const dllTrue = abi.dllTrue;
pub const dllFalse = abi.dllFalse;
pub const Guid = abi.Guid;
pub const ComObject = com_base.ComObject;
pub const IUnknownVtbl = com_base.IUnknownVtbl;
pub const IClassFactoryVtbl = com_base.IClassFactoryVtbl;

// Standard HRESULTs
pub const S_OK: i32 = abi.S_OK;
pub const S_FALSE: i32 = abi.S_FALSE;
pub const E_NOTIMPL: i32 = abi.E_NOTIMPL;
pub const E_NOINTERFACE: i32 = abi.E_NOINTERFACE;
pub const E_POINTER: i32 = abi.E_POINTER;
pub const E_ABORT: i32 = abi.E_ABORT;
pub const E_FAIL: i32 = abi.E_FAIL;
pub const E_UNEXPECTED: i32 = abi.E_UNEXPECTED;
pub const E_ACCESSDENIED: i32 = abi.E_ACCESSDENIED;
pub const E_OUTOFMEMORY: i32 = abi.E_OUTOFMEMORY;
pub const E_INVALIDARG: i32 = abi.E_INVALIDARG;
pub const E_PENDING: i32 = @bitCast(@as(u32, 0x8000000A));
pub const CLASS_E_CLASSNOTAVAILABLE: i32 = abi.CLASS_E_CLASSNOTAVAILABLE;
pub const CLASS_E_NOAGGREGATION: i32 = abi.CLASS_E_NOAGGREGATION;
pub const DISP_E_UNKNOWNNAME: i32 = @bitCast(@as(u32, 0x80020006));
pub const DISP_E_MEMBERNOTFOUND: i32 = @bitCast(@as(u32, 0x80020003));
pub const DISP_E_BADPARAMCOUNT: i32 = @bitCast(@as(u32, 0x8002000E));
pub const INET_E_INVALID_URL: i32 = @bitCast(@as(u32, 0x800C0002));
pub const WC_E_SYNTAX: i32 = @bitCast(@as(u32, 0xC00CEE2D));
pub const MX_E_INPUTEND: i32 = @bitCast(@as(u32, 0xC00CEE00));
pub const WR_E_NONWHITESPACE: i32 = @bitCast(@as(u32, 0xC00CEF01));
pub const STG_E_INVALIDFUNCTION: i32 = @bitCast(@as(u32, 0x80030001));
pub const STG_E_FILENOTFOUND: i32 = @bitCast(@as(u32, 0x80030002));
pub const MIME_E_NOT_FOUND: i32 = @bitCast(@as(u32, 0x800CCE05));
pub const SCRIPT_E_REPORTED: i32 = @bitCast(@as(u32, 0x80020101));

// ============================================================================
// 1. 32-bit Atomic SpinLock & Slab Allocator (i386 safe, zero 64-bit atomics)
// ============================================================================

pub const SpinLock = struct {
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    pub fn lock(self: *SpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinLock) void {
        self.state.store(0, .release);
    }
};

const BstrSlot = struct {
    in_use: bool = false,
    byte_len: u32 = 0,
    chars: [512]u16 = @splat(0),
};

var g_bstr_lock = SpinLock{};
var g_bstr_pool: [64]BstrSlot = @splat(.{});

/// Allocate a BSTR-compatible UTF-16LE buffer (with 4-byte length prefix immediately before pointer).
pub fn allocBstrFromUtf8(src: []const u8) ?[*]u16 {
    g_bstr_lock.lock();
    defer g_bstr_lock.unlock();
    for (&g_bstr_pool) |*slot| {
        if (!slot.in_use) {
            slot.in_use = true;
            const n = @min(src.len, slot.chars.len - 1);
            for (0..n) |i| slot.chars[i] = src[i];
            slot.chars[n] = 0;
            slot.byte_len = @intCast(n * 2);
            return &slot.chars;
        }
    }
    return null;
}

pub fn allocBstrFromUtf16(src: []const u16) ?[*]u16 {
    g_bstr_lock.lock();
    defer g_bstr_lock.unlock();
    for (&g_bstr_pool) |*slot| {
        if (!slot.in_use) {
            slot.in_use = true;
            const n = @min(src.len, slot.chars.len - 1);
            @memcpy(slot.chars[0..n], src[0..n]);
            slot.chars[n] = 0;
            slot.byte_len = @intCast(n * 2);
            return &slot.chars;
        }
    }
    return null;
}

pub fn freeBstr(ptr: ?[*]u16) void {
    const p = ptr orelse return;
    g_bstr_lock.lock();
    defer g_bstr_lock.unlock();
    const addr = @intFromPtr(p);
    for (&g_bstr_pool) |*slot| {
        if (slot.in_use and @intFromPtr(&slot.chars) == addr) {
            slot.in_use = false;
            slot.byte_len = 0;
            return;
        }
    }
}

pub fn utf16Slice(ptr: ?[*:0]const u16) []const u16 {
    const p = ptr orelse return &.{};
    return p[0..utf16.lenW(p)];
}

pub fn utf8Slice(ptr: ?[*:0]const u8) []const u8 {
    const p = ptr orelse return &.{};
    return p[0..utf16.lenA(p)];
}

pub fn encodeUtf16ToUtf8(src: []const u16, dst: []u8) usize {
    var out: usize = 0;
    for (src) |ch| {
        if (ch < 0x80) {
            if (out + 1 > dst.len) break;
            dst[out] = @truncate(ch);
            out += 1;
        } else if (ch < 0x800) {
            if (out + 2 > dst.len) break;
            dst[out] = @truncate(0xC0 | (ch >> 6));
            dst[out + 1] = @truncate(0x80 | (ch & 0x3F));
            out += 2;
        } else {
            if (out + 3 > dst.len) break;
            dst[out] = @truncate(0xE0 | (ch >> 12));
            dst[out + 1] = @truncate(0x80 | ((ch >> 6) & 0x3F));
            dst[out + 2] = @truncate(0x80 | (ch & 0x3F));
            out += 3;
        }
    }
    return out;
}

pub fn encodeUtf8ToUtf16(src: []const u8, dst: []u16) usize {
    if (dst.len == 0) return 0;
    var i: usize = 0;
    var out: usize = 0;
    while (i < src.len and out + 1 < dst.len) {
        const b0 = src[i];
        if (b0 < 0x80) {
            dst[out] = b0;
            out += 1;
            i += 1;
        } else if ((b0 & 0xE0) == 0xC0 and i + 1 < src.len) {
            const cp: u16 = (@as(u16, b0 & 0x1F) << 6) | @as(u16, src[i + 1] & 0x3F);
            dst[out] = cp;
            out += 1;
            i += 2;
        } else if ((b0 & 0xF0) == 0xE0 and i + 2 < src.len) {
            const cp: u16 = (@as(u16, b0 & 0x0F) << 12) | (@as(u16, src[i + 1] & 0x3F) << 6) | @as(u16, src[i + 2] & 0x3F);
            dst[out] = cp;
            out += 1;
            i += 3;
        } else {
            dst[out] = '?';
            out += 1;
            i += 1;
        }
    }
    dst[out] = 0;
    return out;
}

pub const DLLVERSIONINFO = extern struct {
    cbSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformID: u32,
};

pub fn fillDllVersion(info: ?*DLLVERSIONINFO, major: u32, minor: u32, build: u32) i32 {
    const dvi = info orelse return E_INVALIDARG;
    if (dvi.cbSize < @sizeOf(DLLVERSIONINFO)) return E_INVALIDARG;
    dvi.dwMajorVersion = major;
    dvi.dwMinorVersion = minor;
    dvi.dwBuildNumber = build;
    dvi.dwPlatformID = 2; // DLLVER_PLATFORM_NT
    return S_OK;
}

// ============================================================================
// 2. Standard COM GUIDs (XML, MSXML, Scripting, URI, HTML/IE, Help, MIME, DXTrans)
// ============================================================================

pub const IID_IUnknown = abi.IID_IUnknown;
pub const IID_IClassFactory = abi.IID_IClassFactory;
pub const IID_IDispatch = abi.IID_IDispatch;

pub const IID_ISequentialStream = Guid{
    .data1 = 0x0C733A30,
    .data2 = 0x2A1C,
    .data3 = 0x11CE,
    .data4 = .{ 0xAD, 0xE5, 0x00, 0xAA, 0x00, 0x44, 0x77, 0x3D },
};
pub const IID_IStream = Guid{
    .data1 = 0x0000000C,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

// XmlLite IIDs
pub const IID_IXmlReader = Guid{
    .data1 = 0x7279FC81,
    .data2 = 0x709D,
    .data3 = 0x4095,
    .data4 = .{ 0xB6, 0x3D, 0x69, 0xFE, 0x4B, 0x0D, 0x90, 0x30 },
};
pub const IID_IXmlReaderInput = Guid{
    .data1 = 0x0B3CCC9B,
    .data2 = 0x9214,
    .data3 = 0x428B,
    .data4 = .{ 0xA2, 0xAE, 0xEF, 0x3A, 0xA8, 0x71, 0xAF, 0xDA },
};
pub const IID_IXmlWriter = Guid{
    .data1 = 0x7279FC88,
    .data2 = 0x709D,
    .data3 = 0x4095,
    .data4 = .{ 0xB6, 0x3D, 0x69, 0xFE, 0x4B, 0x0D, 0x90, 0x30 },
};
pub const IID_IXmlWriterOutput = Guid{
    .data1 = 0xC1131708,
    .data2 = 0x0F59,
    .data3 = 0x477F,
    .data4 = .{ 0x93, 0x59, 0x7D, 0x33, 0x24, 0x51, 0xBC, 0x1A },
};

// MSXML CLSIDs & IIDs
pub const CLSID_DOMDocument = Guid{
    .data1 = 0x2933BF90,
    .data2 = 0x7B36,
    .data3 = 0x11D2,
    .data4 = .{ 0xB2, 0x0E, 0x00, 0xC0, 0x4F, 0x98, 0x3E, 0x60 },
};
pub const CLSID_DOMDocument26 = Guid{
    .data1 = 0xF5078F1B,
    .data2 = 0xC551,
    .data3 = 0x11D3,
    .data4 = .{ 0x89, 0xB9, 0x00, 0x00, 0xF8, 0x1F, 0xE2, 0x21 },
};
pub const CLSID_DOMDocument30 = Guid{
    .data1 = 0xF5078F32,
    .data2 = 0xC551,
    .data3 = 0x11D3,
    .data4 = .{ 0x89, 0xB9, 0x00, 0x00, 0xF8, 0x1F, 0xE2, 0x21 },
};
pub const CLSID_DOMDocument40 = Guid{
    .data1 = 0x88D969C0,
    .data2 = 0xF192,
    .data3 = 0x11D4,
    .data4 = .{ 0xA6, 0x5F, 0x00, 0x40, 0x96, 0x32, 0x51, 0xE5 },
};
pub const CLSID_DOMDocument60 = Guid{
    .data1 = 0x88D96A05,
    .data2 = 0xF192,
    .data3 = 0x11D4,
    .data4 = .{ 0xA6, 0x5F, 0x00, 0x40, 0x96, 0x32, 0x51, 0xE5 },
};
pub const CLSID_FreeThreadedDOMDocument = Guid{
    .data1 = 0x2933BF91,
    .data2 = 0x7B36,
    .data3 = 0x11D2,
    .data4 = .{ 0xB2, 0x0E, 0x00, 0xC0, 0x4F, 0x98, 0x3E, 0x60 },
};
pub const CLSID_FreeThreadedDOMDocument30 = Guid{
    .data1 = 0xF5078F33,
    .data2 = 0xC551,
    .data3 = 0x11D3,
    .data4 = .{ 0x89, 0xB9, 0x00, 0x00, 0xF8, 0x1F, 0xE2, 0x21 },
};
pub const CLSID_FreeThreadedDOMDocument60 = Guid{
    .data1 = 0x88D96A06,
    .data2 = 0xF192,
    .data3 = 0x11D4,
    .data4 = .{ 0xA6, 0x5F, 0x00, 0x40, 0x96, 0x32, 0x51, 0xE5 },
};
pub const CLSID_XMLHTTPRequest = Guid{
    .data1 = 0xED8C108E,
    .data2 = 0x4349,
    .data3 = 0x11D2,
    .data4 = .{ 0x91, 0xA4, 0x00, 0xC0, 0x4F, 0x79, 0x69, 0xE8 },
};
pub const CLSID_XMLHTTP30 = Guid{
    .data1 = 0xF5078F35,
    .data2 = 0xC551,
    .data3 = 0x11D3,
    .data4 = .{ 0x89, 0xB9, 0x00, 0x00, 0xF8, 0x1F, 0xE2, 0x21 },
};
pub const CLSID_XMLHTTP60 = Guid{
    .data1 = 0x88D96A0A,
    .data2 = 0xF192,
    .data3 = 0x11D4,
    .data4 = .{ 0xA6, 0x5F, 0x00, 0x40, 0x96, 0x32, 0x51, 0xE5 },
};
pub const CLSID_ServerXMLHTTP60 = Guid{
    .data1 = 0x88D96A0B,
    .data2 = 0xF192,
    .data3 = 0x11D4,
    .data4 = .{ 0xA6, 0x5F, 0x00, 0x40, 0x96, 0x32, 0x51, 0xE5 },
};
pub const CLSID_SAXXMLReader = Guid{
    .data1 = 0x079AA557,
    .data2 = 0x4A18,
    .data3 = 0x424A,
    .data4 = .{ 0x8E, 0xEE, 0xE3, 0x9F, 0x0A, 0x8D, 0x41, 0xB9 },
};
pub const CLSID_SAXXMLReader30 = Guid{
    .data1 = 0x3124C396,
    .data2 = 0xFB13,
    .data3 = 0x4836,
    .data4 = .{ 0xA6, 0xAD, 0x13, 0x17, 0xF1, 0x71, 0x36, 0x88 },
};
pub const CLSID_SAXXMLReader60 = Guid{
    .data1 = 0x88D96A0C,
    .data2 = 0xF192,
    .data3 = 0x11D4,
    .data4 = .{ 0xA6, 0x5F, 0x00, 0x40, 0x96, 0x32, 0x51, 0xE5 },
};
pub const CLSID_MXXMLWriter = Guid{
    .data1 = 0xFC220AD8,
    .data2 = 0xA72A,
    .data3 = 0x4EE8,
    .data4 = .{ 0x92, 0x6E, 0x0B, 0x7E, 0xD1, 0x52, 0xA1, 0x20 },
};
pub const CLSID_MXXMLWriter60 = Guid{
    .data1 = 0x88D96A0F,
    .data2 = 0xF192,
    .data3 = 0x11D4,
    .data4 = .{ 0xA6, 0x5F, 0x00, 0x40, 0x96, 0x32, 0x51, 0xE5 },
};

pub const IID_IXMLDOMNode = Guid{
    .data1 = 0x2933BF80,
    .data2 = 0x7B36,
    .data3 = 0x11D2,
    .data4 = .{ 0xB2, 0x0E, 0x00, 0xC0, 0x4F, 0x98, 0x3E, 0x60 },
};
pub const IID_IXMLDOMDocument = Guid{
    .data1 = 0x2933BF81,
    .data2 = 0x7B36,
    .data3 = 0x11D2,
    .data4 = .{ 0xB2, 0x0E, 0x00, 0xC0, 0x4F, 0x98, 0x3E, 0x60 },
};
pub const IID_IXMLDOMDocument2 = Guid{
    .data1 = 0x2933BF95,
    .data2 = 0x7B36,
    .data3 = 0x11D2,
    .data4 = .{ 0xB2, 0x0E, 0x00, 0xC0, 0x4F, 0x98, 0x3E, 0x60 },
};
pub const IID_IXMLDOMDocument3 = Guid{
    .data1 = 0x2933BF96,
    .data2 = 0x7B36,
    .data3 = 0x11D2,
    .data4 = .{ 0xB2, 0x0E, 0x00, 0xC0, 0x4F, 0x98, 0x3E, 0x60 },
};
pub const IID_IXMLHTTPRequest = Guid{
    .data1 = 0xED8C108D,
    .data2 = 0x4349,
    .data3 = 0x11D2,
    .data4 = .{ 0x91, 0xA4, 0x00, 0xC0, 0x4F, 0x79, 0x69, 0xE8 },
};
pub const IID_ISAXXMLReader = Guid{
    .data1 = 0xA4F96ED0,
    .data2 = 0xF829,
    .data3 = 0x476E,
    .data4 = .{ 0x81, 0xC0, 0xCD, 0xC7, 0xBD, 0x2A, 0x08, 0x02 },
};

// Scripting CLSIDs & IIDs
pub const CLSID_JScript = Guid{
    .data1 = 0xF414C260,
    .data2 = 0x6AC0,
    .data3 = 0x11CF,
    .data4 = .{ 0xB6, 0xD1, 0x00, 0xAA, 0x00, 0xBB, 0xBB, 0x58 },
};
pub const CLSID_JScriptEncode = Guid{
    .data1 = 0xF414C262,
    .data2 = 0x6AC0,
    .data3 = 0x11CF,
    .data4 = .{ 0xB6, 0xD1, 0x00, 0xAA, 0x00, 0xBB, 0xBB, 0x58 },
};
pub const CLSID_VBScript = Guid{
    .data1 = 0xB54F3741,
    .data2 = 0x5B07,
    .data3 = 0x11CF,
    .data4 = .{ 0xA4, 0xB0, 0x00, 0xAA, 0x00, 0x4A, 0x55, 0xE8 },
};
pub const CLSID_VBScriptEncode = Guid{
    .data1 = 0xB54F3743,
    .data2 = 0x5B07,
    .data3 = 0x11CF,
    .data4 = .{ 0xA4, 0xB0, 0x00, 0xAA, 0x00, 0x4A, 0x55, 0xE8 },
};
pub const CLSID_FileSystemObject = Guid{
    .data1 = 0x0D43FE01,
    .data2 = 0xF093,
    .data3 = 0x11CF,
    .data4 = .{ 0x89, 0x40, 0x00, 0xA0, 0xC9, 0x05, 0x42, 0x28 },
};
pub const CLSID_Dictionary = Guid{
    .data1 = 0xEE09B103,
    .data2 = 0x97E0,
    .data3 = 0x11CF,
    .data4 = .{ 0x97, 0x8F, 0x00, 0xA0, 0x24, 0x63, 0xE0, 0x6F },
};
pub const CLSID_Scriptlet = Guid{
    .data1 = 0x06290BD3,
    .data2 = 0x48AA,
    .data3 = 0x11D2,
    .data4 = .{ 0x84, 0x32, 0x00, 0x60, 0x08, 0xC3, 0xFB, 0xFC },
};
pub const CLSID_ScriptControl = Guid{
    .data1 = 0x0E59F1D5,
    .data2 = 0x1FBE,
    .data3 = 0x11D0,
    .data4 = .{ 0x8F, 0xF2, 0x00, 0xA0, 0xD1, 0x00, 0x38, 0xBC },
};
pub const CLSID_WshShell = Guid{
    .data1 = 0x72C24DD5,
    .data2 = 0xD70A,
    .data3 = 0x438B,
    .data4 = .{ 0x8A, 0x42, 0x98, 0x42, 0x4B, 0x88, 0xAF, 0xB8 },
};
pub const CLSID_WshNetwork = Guid{
    .data1 = 0x093FF999,
    .data2 = 0x1EA0,
    .data3 = 0x4079,
    .data4 = .{ 0x95, 0x25, 0x96, 0x14, 0xC3, 0x50, 0x4B, 0x74 },
};

pub const IID_IActiveScript = Guid{
    .data1 = 0xBB1A2AE1,
    .data2 = 0xA4F9,
    .data3 = 0x11CF,
    .data4 = .{ 0x8F, 0x20, 0x00, 0x80, 0x5F, 0x2C, 0xD0, 0x64 },
};
pub const IID_IActiveScriptParse32 = Guid{
    .data1 = 0xBB1A2AE2,
    .data2 = 0xA4F9,
    .data3 = 0x11CF,
    .data4 = .{ 0x8F, 0x20, 0x00, 0x80, 0x5F, 0x2C, 0xD0, 0x64 },
};
pub const IID_IActiveScriptParse64 = Guid{
    .data1 = 0xC7EF7658,
    .data2 = 0xE1EE,
    .data3 = 0x480E,
    .data4 = .{ 0x97, 0xEA, 0xD5, 0x2C, 0xB4, 0xD7, 0x6D, 0x17 },
};
pub const IID_IDictionary = Guid{
    .data1 = 0x42C642C1,
    .data2 = 0x97E1,
    .data3 = 0x11CF,
    .data4 = .{ 0x97, 0x8F, 0x00, 0xA0, 0x24, 0x63, 0xE0, 0x6F },
};
pub const IID_IFileSystem3 = Guid{
    .data1 = 0x2A0B9D10,
    .data2 = 0x4B87,
    .data3 = 0x11D3,
    .data4 = .{ 0xA9, 0x7A, 0x00, 0x10, 0x4B, 0x36, 0x5C, 0x9F },
};
pub const IID_IScriptControl = Guid{
    .data1 = 0x0E59F1D3,
    .data2 = 0x1FBE,
    .data3 = 0x11D0,
    .data4 = .{ 0x8F, 0xF2, 0x00, 0xA0, 0xD1, 0x00, 0x38, 0xBC },
};
pub const IID_IWshShell3 = Guid{
    .data1 = 0x41904400,
    .data2 = 0xBE18,
    .data3 = 0x11D3,
    .data4 = .{ 0xA2, 0x8B, 0x00, 0x10, 0x4B, 0xD3, 0x50, 0x90 },
};

// Web / IE / URI / Help / CHM / MIME / InsEng / DXTrans CLSIDs & IIDs
pub const IID_IUri = Guid{
    .data1 = 0xA39EE748,
    .data2 = 0x6A27,
    .data3 = 0x4817,
    .data4 = .{ 0xA6, 0xF2, 0x13, 0x91, 0x4B, 0xEF, 0x58, 0x90 },
};
pub const IID_IUriBuilder = Guid{
    .data1 = 0x4221B2E1,
    .data2 = 0x8955,
    .data3 = 0x46C0,
    .data4 = .{ 0xBD, 0x5B, 0xDE, 0x98, 0x97, 0x56, 0x5D, 0xE7 },
};
pub const CLSID_HTMLDocument = Guid{
    .data1 = 0x25336920,
    .data2 = 0x03F9,
    .data3 = 0x11CF,
    .data4 = .{ 0x8F, 0xD0, 0x00, 0xAA, 0x00, 0x68, 0x6F, 0x13 },
};
pub const IID_IHTMLDocument2 = Guid{
    .data1 = 0x332C4425,
    .data2 = 0x26CB,
    .data3 = 0x11D0,
    .data4 = .{ 0xB4, 0x83, 0x00, 0xC0, 0x4F, 0xD9, 0x01, 0x19 },
};
pub const CLSID_WebBrowser = Guid{
    .data1 = 0x8856F961,
    .data2 = 0x340A,
    .data3 = 0x11D0,
    .data4 = .{ 0xA9, 0x6B, 0x00, 0xC0, 0x4F, 0xD7, 0x05, 0xA2 },
};
pub const CLSID_InternetExplorer = Guid{
    .data1 = 0x0002DF01,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};
pub const IID_IWebBrowser2 = Guid{
    .data1 = 0xD30C1661,
    .data2 = 0xCDAF,
    .data3 = 0x11D0,
    .data4 = .{ 0x8A, 0x3E, 0x00, 0xC0, 0x4F, 0xC9, 0xE2, 0x6E },
};
pub const CLSID_AutoComplete = Guid{
    .data1 = 0x00BB2763,
    .data2 = 0x6A77,
    .data3 = 0x11D0,
    .data4 = .{ 0xA5, 0x35, 0x00, 0xC0, 0x4F, 0xD7, 0xD0, 0x62 },
};
pub const CLSID_DHTMLEdit = Guid{
    .data1 = 0x2D360200,
    .data2 = 0xFFF5,
    .data3 = 0x11D1,
    .data4 = .{ 0x8D, 0x03, 0x00, 0xA0, 0xC9, 0x59, 0xBC, 0x0A },
};
pub const CLSID_ITStorage = Guid{
    .data1 = 0x5D02926A,
    .data2 = 0x212E,
    .data3 = 0x11D0,
    .data4 = .{ 0x9D, 0xF9, 0x00, 0xA0, 0xC9, 0x22, 0xE6, 0xEC },
};
pub const CLSID_MSITStore = Guid{
    .data1 = 0x9D148290,
    .data2 = 0xB9C8,
    .data3 = 0x11D0,
    .data4 = .{ 0xA4, 0xCC, 0x00, 0x00, 0xF8, 0x01, 0x49, 0xF6 },
};
pub const CLSID_HHControl = Guid{
    .data1 = 0xADB880A6,
    .data2 = 0xD8FF,
    .data3 = 0x11CF,
    .data4 = .{ 0x93, 0x77, 0x00, 0xAA, 0x00, 0x3B, 0x7A, 0x11 },
};
pub const CLSID_IMimeMessage = Guid{
    .data1 = 0xFD853CE3,
    .data2 = 0x7F86,
    .data3 = 0x11D0,
    .data4 = .{ 0x82, 0x52, 0x00, 0xC0, 0x4F, 0xD8, 0x5A, 0xB4 },
};
pub const IID_IMimeMessage = Guid{
    .data1 = 0xFD853CD5,
    .data2 = 0x7F86,
    .data3 = 0x11D0,
    .data4 = .{ 0x82, 0x52, 0x00, 0xC0, 0x4F, 0xD8, 0x5A, 0xB4 },
};
pub const IID_IMimeAllocator = Guid{
    .data1 = 0xFD853CD4,
    .data2 = 0x7F86,
    .data3 = 0x11D0,
    .data4 = .{ 0x82, 0x52, 0x00, 0xC0, 0x4F, 0xD8, 0x5A, 0xB4 },
};
pub const IID_IMimeInternational = Guid{
    .data1 = 0xC5588349,
    .data2 = 0x7F86,
    .data3 = 0x11D0,
    .data4 = .{ 0x82, 0x52, 0x00, 0xC0, 0x4F, 0xD8, 0x5A, 0xB4 },
};
pub const CLSID_InstallEngine = Guid{
    .data1 = 0x6E449686,
    .data2 = 0xC509,
    .data3 = 0x11CF,
    .data4 = .{ 0xAA, 0xFA, 0x00, 0xAA, 0x00, 0xB6, 0x01, 0x5C },
};
pub const CLSID_DXTransformFactory = Guid{
    .data1 = 0x4CBBC05A,
    .data2 = 0xDF97,
    .data3 = 0x11D1,
    .data4 = .{ 0x92, 0xA1, 0x00, 0xC0, 0x4F, 0xD9, 0x18, 0xD0 },
};

// ============================================================================
// 3. From-Scratch In-Memory COM IStream / ISequentialStream
// ============================================================================

pub const STATSTG = extern struct {
    pwcsName: ?[*:0]u16 = null,
    type: u32 = 2, // STGTY_STREAM
    cbSize: u64 = 0,
    mtime: u64 = 0,
    ctime: u64 = 0,
    atime: u64 = 0,
    grfMode: u32 = 0,
    grfLocksSupported: u32 = 0,
    clsid: Guid = .{ .data1 = 0, .data2 = 0, .data3 = 0, .data4 = .{ 0, 0, 0, 0, 0, 0, 0, 0 } },
    grfStateBits: u32 = 0,
    reserved: u32 = 0,
};

pub const ISequentialStreamVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Read: *const fn (*anyopaque, [*]u8, u32, ?*u32) callconv(win_cc) i32,
    Write: *const fn (*anyopaque, [*]const u8, u32, ?*u32) callconv(win_cc) i32,
};

pub const IStreamVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Read: *const fn (*anyopaque, [*]u8, u32, ?*u32) callconv(win_cc) i32,
    Write: *const fn (*anyopaque, [*]const u8, u32, ?*u32) callconv(win_cc) i32,
    Seek: *const fn (*anyopaque, i64, u32, ?*u64) callconv(win_cc) i32,
    SetSize: *const fn (*anyopaque, u64) callconv(win_cc) i32,
    CopyTo: *const fn (*anyopaque, ?*anyopaque, u64, ?*u64, ?*u64) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Revert: *const fn (*anyopaque) callconv(win_cc) i32,
    LockRegion: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) i32,
    UnlockRegion: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) i32,
    Stat: *const fn (*anyopaque, ?*STATSTG, u32) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
};

pub const MemStream = extern struct {
    lpVtbl: *const IStreamVtbl = &g_mem_stream_vtbl,
    ref_count: u32 = 0,
    in_use: u32 = 0,
    pos: usize = 0,
    len: usize = 0,
    data: [8192]u8 = @splat(0),

    pub fn bytes(self: *const MemStream) []const u8 {
        return self.data[0..self.len];
    }
};

var g_stream_lock = SpinLock{};
var g_stream_pool: [16]MemStream = @splat(.{});

fn memStreamQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ISequentialStream) or id.eql(IID_IStream)) {
        _ = memStreamAddRef(raw);
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn memStreamAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *MemStream = @ptrCast(@alignCast(raw));
    self.ref_count += 1;
    return self.ref_count;
}

fn memStreamRelease(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *MemStream = @ptrCast(@alignCast(raw));
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    self.ref_count = 0;
    self.pos = 0;
    self.len = 0;
    self.in_use = 0;
    return 0;
}

fn memStreamRead(raw: *anyopaque, buf: [*]u8, cb: u32, pcbRead: ?*u32) callconv(win_cc) i32 {
    const self: *MemStream = @ptrCast(@alignCast(raw));
    const avail = if (self.pos < self.len) self.len - self.pos else 0;
    const to_read: usize = @min(@as(usize, cb), avail);
    if (to_read > 0) {
        @memcpy(buf[0..to_read], self.data[self.pos .. self.pos + to_read]);
        self.pos += to_read;
    }
    if (pcbRead) |p| p.* = @intCast(to_read);
    return if (to_read < cb) S_FALSE else S_OK;
}

fn memStreamWrite(raw: *anyopaque, buf: [*]const u8, cb: u32, pcbWritten: ?*u32) callconv(win_cc) i32 {
    const self: *MemStream = @ptrCast(@alignCast(raw));
    const space = if (self.pos < self.data.len) self.data.len - self.pos else 0;
    const to_write: usize = @min(@as(usize, cb), space);
    if (to_write > 0) {
        @memcpy(self.data[self.pos .. self.pos + to_write], buf[0..to_write]);
        self.pos += to_write;
        if (self.pos > self.len) self.len = self.pos;
    }
    if (pcbWritten) |p| p.* = @intCast(to_write);
    return if (to_write < cb) E_OUTOFMEMORY else S_OK;
}

fn memStreamSeek(raw: *anyopaque, dlibMove: i64, dwOrigin: u32, plibNewPosition: ?*u64) callconv(win_cc) i32 {
    const self: *MemStream = @ptrCast(@alignCast(raw));
    const base: i64 = switch (dwOrigin) {
        0 => 0, // STREAM_SEEK_SET
        1 => @intCast(self.pos), // STREAM_SEEK_CUR
        2 => @intCast(self.len), // STREAM_SEEK_END
        else => return STG_E_INVALIDFUNCTION,
    };
    const next = base + dlibMove;
    if (next < 0) return STG_E_INVALIDFUNCTION;
    self.pos = @min(@as(usize, @intCast(next)), self.data.len);
    if (plibNewPosition) |p| p.* = @intCast(self.pos);
    return S_OK;
}

fn memStreamSetSize(raw: *anyopaque, libNewSize: u64) callconv(win_cc) i32 {
    const self: *MemStream = @ptrCast(@alignCast(raw));
    if (libNewSize > self.data.len) return E_OUTOFMEMORY;
    self.len = @intCast(libNewSize);
    if (self.pos > self.len) self.pos = self.len;
    return S_OK;
}

fn memStreamCopyTo(raw: *anyopaque, pstm: ?*anyopaque, cb: u64, pcbRead: ?*u64, pcbWritten: ?*u64) callconv(win_cc) i32 {
    const self: *MemStream = @ptrCast(@alignCast(raw));
    const dst_raw = pstm orelse return E_POINTER;
    const dst_obj: *ComObject = @ptrCast(@alignCast(dst_raw));
    const dst_vtbl: *const ISequentialStreamVtbl = @ptrCast(@alignCast(dst_obj.lpVtbl));
    const avail = if (self.pos < self.len) self.len - self.pos else 0;
    const count: usize = @min(@as(usize, @intCast(@min(cb, self.data.len))), avail);
    var written: u32 = 0;
    if (count > 0) {
        const hr = dst_vtbl.Write(dst_raw, self.data[self.pos..].ptr, @intCast(count), &written);
        self.pos += count;
        if (pcbRead) |p| p.* = @intCast(count);
        if (pcbWritten) |p| p.* = written;
        return hr;
    }
    if (pcbRead) |p| p.* = 0;
    if (pcbWritten) |p| p.* = 0;
    return S_OK;
}

fn memStreamCommit(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}

fn memStreamRevert(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn memStreamLock(_: *anyopaque, _: u64, _: u64, _: u32) callconv(win_cc) i32 {
    return S_OK;
}

fn memStreamUnlock(_: *anyopaque, _: u64, _: u64, _: u32) callconv(win_cc) i32 {
    return S_OK;
}

fn memStreamStat(raw: *anyopaque, pstatstg: ?*STATSTG, _: u32) callconv(win_cc) i32 {
    const self: *MemStream = @ptrCast(@alignCast(raw));
    const st = pstatstg orelse return E_POINTER;
    st.* = .{ .cbSize = @intCast(self.len) };
    return S_OK;
}

fn memStreamClone(raw: *anyopaque, ppstm: ?*?*anyopaque) callconv(win_cc) i32 {
    const self: *MemStream = @ptrCast(@alignCast(raw));
    const out = ppstm orelse return E_POINTER;
    const dup = createMemStream(self.bytes()) orelse {
        out.* = null;
        return E_OUTOFMEMORY;
    };
    dup.pos = self.pos;
    out.* = dup;
    return S_OK;
}

pub const g_mem_stream_vtbl = IStreamVtbl{
    .QueryInterface = memStreamQI,
    .AddRef = memStreamAddRef,
    .Release = memStreamRelease,
    .Read = memStreamRead,
    .Write = memStreamWrite,
    .Seek = memStreamSeek,
    .SetSize = memStreamSetSize,
    .CopyTo = memStreamCopyTo,
    .Commit = memStreamCommit,
    .Revert = memStreamRevert,
    .LockRegion = memStreamLock,
    .UnlockRegion = memStreamUnlock,
    .Stat = memStreamStat,
    .Clone = memStreamClone,
};

pub fn createMemStream(initial: []const u8) ?*MemStream {
    g_stream_lock.lock();
    defer g_stream_lock.unlock();
    for (&g_stream_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.lpVtbl = &g_mem_stream_vtbl;
            slot.ref_count = 1;
            slot.in_use = 1;
            slot.pos = 0;
            const n = @min(initial.len, slot.data.len);
            if (n > 0) @memcpy(slot.data[0..n], initial[0..n]);
            slot.len = n;
            return slot;
        }
    }
    return null;
}

// ============================================================================
// 4. From-Scratch XmlLite Pull Parser (IXmlReader) & Serializer (IXmlWriter)
// ============================================================================

pub const XmlNodeType = enum(u32) {
    None = 0,
    Element = 1,
    Attribute = 2,
    Text = 3,
    CDATA = 4,
    ProcessingInstruction = 7,
    Comment = 8,
    DocumentType = 10,
    Whitespace = 13,
    EndElement = 15,
    XmlDeclaration = 17,
};

pub const XmlReadState = enum(u32) {
    Initial = 0,
    Interactive = 1,
    Error = 2,
    EndOfFile = 3,
    Closed = 4,
};

pub const XmlStandalone = enum(u32) {
    Omit = 0,
    Yes = 1,
    No = 2,
};

pub const XmlWriterProperty = enum(u32) {
    MultiLanguage = 0,
    Indent = 1,
    ByteOrderMark = 2,
    OmitXmlDeclaration = 3,
    ConformanceLevel = 4,
    RandomAccess = 5,
};

pub const XmlReaderProperty = enum(u32) {
    MultiLanguage = 0,
    ConformanceLevel = 1,
    RandomAccess = 2,
    XmlResolver = 3,
    DtdProcessing = 4,
    ReadState = 5,
    MaxElementDepth = 6,
    MaxEntityExpansion = 7,
};

pub const IXmlReaderVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetInput: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetProperty: *const fn (*anyopaque, u32, ?*isize) callconv(win_cc) i32,
    SetProperty: *const fn (*anyopaque, u32, isize) callconv(win_cc) i32,
    Read: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetNodeType: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    MoveToFirstAttribute: *const fn (*anyopaque) callconv(win_cc) i32,
    MoveToNextAttribute: *const fn (*anyopaque) callconv(win_cc) i32,
    MoveToAttributeByName: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    MoveToElement: *const fn (*anyopaque) callconv(win_cc) i32,
    GetQualifiedName: *const fn (*anyopaque, ?*?[*:0]const u16, ?*u32) callconv(win_cc) i32,
    GetNamespaceUri: *const fn (*anyopaque, ?*?[*:0]const u16, ?*u32) callconv(win_cc) i32,
    GetLocalName: *const fn (*anyopaque, ?*?[*:0]const u16, ?*u32) callconv(win_cc) i32,
    GetPrefix: *const fn (*anyopaque, ?*?[*:0]const u16, ?*u32) callconv(win_cc) i32,
    GetValue: *const fn (*anyopaque, ?*?[*:0]const u16, ?*u32) callconv(win_cc) i32,
    ReadValueChunk: *const fn (*anyopaque, [*]u16, u32, ?*u32) callconv(win_cc) i32,
    GetBaseUri: *const fn (*anyopaque, ?*?[*:0]const u16, ?*u32) callconv(win_cc) i32,
    IsDefault: *const fn (*anyopaque) callconv(win_cc) DllBool,
    IsEmptyElement: *const fn (*anyopaque) callconv(win_cc) DllBool,
    GetLineNumber: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetLinePosition: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetAttributeCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetDepth: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    IsEOF: *const fn (*anyopaque) callconv(win_cc) DllBool,
};

pub const IXmlWriterVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetOutput: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetProperty: *const fn (*anyopaque, u32, ?*isize) callconv(win_cc) i32,
    SetProperty: *const fn (*anyopaque, u32, isize) callconv(win_cc) i32,
    WriteAttributes: *const fn (*anyopaque, ?*anyopaque, DllBool) callconv(win_cc) i32,
    WriteAttributeString: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    WriteCData: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    WriteCharEntity: *const fn (*anyopaque, u16) callconv(win_cc) i32,
    WriteChars: *const fn (*anyopaque, ?[*]const u16, u32) callconv(win_cc) i32,
    WriteComment: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    WriteDocType: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    WriteElementString: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    WriteEndDocument: *const fn (*anyopaque) callconv(win_cc) i32,
    WriteEndElement: *const fn (*anyopaque) callconv(win_cc) i32,
    WriteEntityRef: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    WriteFullEndElement: *const fn (*anyopaque) callconv(win_cc) i32,
    WriteName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    WriteNmToken: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    WriteNode: *const fn (*anyopaque, ?*anyopaque, DllBool) callconv(win_cc) i32,
    WriteNodeShallow: *const fn (*anyopaque, ?*anyopaque, DllBool) callconv(win_cc) i32,
    WriteProcessingInstruction: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    WriteQualifiedName: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    WriteRaw: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    WriteRawChars: *const fn (*anyopaque, ?[*]const u16, u32) callconv(win_cc) i32,
    WriteStartDocument: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    WriteStartElement: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    WriteString: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    WriteSurrogateCharEntity: *const fn (*anyopaque, u16, u16) callconv(win_cc) i32,
    WriteWhitespace: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    Flush: *const fn (*anyopaque) callconv(win_cc) i32,
};

// XmlReaderInput wrapper
pub const XmlReaderInput = extern struct {
    lpVtbl: *const IUnknownVtbl = &g_xml_reader_input_vtbl,
    ref_count: u32 = 0,
    in_use: u32 = 0,
    stream: ?*anyopaque = null,
    code_page: u32 = 65001,
    encoding_hint: u32 = 0, // 0=auto/utf8, 1=utf16le
    base_uri: [128]u16 = @splat(0),
};

var g_xml_io_lock = SpinLock{};
var g_xml_input_pool: [8]XmlReaderInput = @splat(.{});

fn xmlReaderInputQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IXmlReaderInput)) {
        _ = xmlReaderInputAddRef(raw);
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn xmlReaderInputAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *XmlReaderInput = @ptrCast(@alignCast(raw));
    self.ref_count += 1;
    return self.ref_count;
}

fn xmlReaderInputRelease(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *XmlReaderInput = @ptrCast(@alignCast(raw));
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    if (self.stream) |s| {
        const obj: *ComObject = @ptrCast(@alignCast(s));
        const vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        _ = vtbl.Release(s);
    }
    self.stream = null;
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

const g_xml_reader_input_vtbl = IUnknownVtbl{
    .QueryInterface = xmlReaderInputQI,
    .AddRef = xmlReaderInputAddRef,
    .Release = xmlReaderInputRelease,
};

// XmlWriterOutput wrapper
pub const XmlWriterOutput = extern struct {
    lpVtbl: *const IUnknownVtbl = &g_xml_writer_output_vtbl,
    ref_count: u32 = 0,
    in_use: u32 = 0,
    stream: ?*anyopaque = null,
    code_page: u32 = 65001,
};

var g_xml_output_pool: [8]XmlWriterOutput = @splat(.{});

fn xmlWriterOutputQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IXmlWriterOutput)) {
        _ = xmlWriterOutputAddRef(raw);
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn xmlWriterOutputAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *XmlWriterOutput = @ptrCast(@alignCast(raw));
    self.ref_count += 1;
    return self.ref_count;
}

fn xmlWriterOutputRelease(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *XmlWriterOutput = @ptrCast(@alignCast(raw));
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    if (self.stream) |s| {
        const obj: *ComObject = @ptrCast(@alignCast(s));
        const vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        _ = vtbl.Release(s);
    }
    self.stream = null;
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

const g_xml_writer_output_vtbl = IUnknownVtbl{
    .QueryInterface = xmlWriterOutputQI,
    .AddRef = xmlWriterOutputAddRef,
    .Release = xmlWriterOutputRelease,
};

fn codePageFromEncodingName(enc: ?[*:0]const u16) u32 {
    const slice = utf16Slice(enc);
    if (slice.len == 0) return 65001;
    if (utf16.eqlUtf16IgnoreCaseAscii(slice, "utf-16") or utf16.eqlUtf16IgnoreCaseAscii(slice, "utf-16le") or utf16.eqlUtf16IgnoreCaseAscii(slice, "unicode")) return 1200;
    if (utf16.eqlUtf16IgnoreCaseAscii(slice, "utf-8")) return 65001;
    if (utf16.eqlUtf16IgnoreCaseAscii(slice, "us-ascii") or utf16.eqlUtf16IgnoreCaseAscii(slice, "ascii")) return 20127;
    if (utf16.eqlUtf16IgnoreCaseAscii(slice, "iso-8859-1") or utf16.eqlUtf16IgnoreCaseAscii(slice, "latin1")) return 28591;
    return 65001;
}

pub fn createXmlReaderInput(
    stream_unk: ?*anyopaque,
    code_page: u32,
    base_uri: ?[*:0]const u16,
    pp_input: ?*?*anyopaque,
) i32 {
    const out = pp_input orelse return E_INVALIDARG;
    out.* = null;
    const unk = stream_unk orelse return E_INVALIDARG;

    g_xml_io_lock.lock();
    defer g_xml_io_lock.unlock();
    for (&g_xml_input_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.lpVtbl = &g_xml_reader_input_vtbl;
            slot.ref_count = 1;
            slot.in_use = 1;
            slot.stream = unk;
            slot.code_page = if (code_page == 0) 65001 else code_page;
            slot.encoding_hint = if (slot.code_page == 1200) 1 else 0;
            slot.base_uri = @splat(0);
            if (base_uri) |bu| {
                const s = utf16Slice(bu);
                const n = @min(s.len, slot.base_uri.len - 1);
                @memcpy(slot.base_uri[0..n], s[0..n]);
                slot.base_uri[n] = 0;
            }
            const obj: *ComObject = @ptrCast(@alignCast(unk));
            const vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
            _ = vtbl.AddRef(unk);
            out.* = slot;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn createXmlReaderInputByName(
    stream_unk: ?*anyopaque,
    encoding_name: ?[*:0]const u16,
    base_uri: ?[*:0]const u16,
    pp_input: ?*?*anyopaque,
) i32 {
    return createXmlReaderInput(stream_unk, codePageFromEncodingName(encoding_name), base_uri, pp_input);
}

pub fn createXmlWriterOutput(
    stream_unk: ?*anyopaque,
    code_page: u32,
    pp_output: ?*?*anyopaque,
) i32 {
    const out = pp_output orelse return E_INVALIDARG;
    out.* = null;
    const unk = stream_unk orelse return E_INVALIDARG;

    g_xml_io_lock.lock();
    defer g_xml_io_lock.unlock();
    for (&g_xml_output_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.lpVtbl = &g_xml_writer_output_vtbl;
            slot.ref_count = 1;
            slot.in_use = 1;
            slot.stream = unk;
            slot.code_page = if (code_page == 0) 65001 else code_page;
            const obj: *ComObject = @ptrCast(@alignCast(unk));
            const vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
            _ = vtbl.AddRef(unk);
            out.* = slot;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn createXmlWriterOutputByName(
    stream_unk: ?*anyopaque,
    encoding_name: ?[*:0]const u16,
    pp_output: ?*?*anyopaque,
) i32 {
    return createXmlWriterOutput(stream_unk, codePageFromEncodingName(encoding_name), pp_output);
}

// --- XML Pull Tokenizer / IXmlReader ---

const XmlAttr = extern struct {
    qname_len: u16 = 0,
    qname: [64]u16 = @splat(0),
    local_offset: u16 = 0,
    prefix_len: u16 = 0,
    val_len: u16 = 0,
    val: [128]u16 = @splat(0),
};

pub const XmlReader = extern struct {
    lpVtbl: *const IXmlReaderVtbl = &g_xml_reader_vtbl,
    ref_count: u32 = 0,
    in_use: u32 = 0,
    state: u32 = @intFromEnum(XmlReadState.Initial),
    node_type: u32 = @intFromEnum(XmlNodeType.None),
    is_empty: u32 = 0,
    depth: u32 = 0,
    line_num: u32 = 1,
    line_pos: u32 = 1,
    conformance: isize = 2, // XmlConformanceLevel_Document
    dtd_processing: isize = 0,
    max_depth: isize = 256,
    max_entity: isize = 100000,

    // Input UTF-8 buffer
    src_len: usize = 0,
    src_pos: usize = 0,
    src_buf: [8192]u8 = @splat(0),

    // Current node UTF-16LE strings
    qname_len: u32 = 0,
    qname: [128]u16 = @splat(0),
    local_offset: u32 = 0,
    prefix_len: u32 = 0,
    prefix_buf: [64]u16 = @splat(0),
    val_len: u32 = 0,
    val_buf: [1024]u16 = @splat(0),
    val_read_pos: u32 = 0,
    base_uri: [128]u16 = @splat(0),
    empty_w: [1]u16 = .{0},

    // Current element attributes
    attr_count: u32 = 0,
    attr_index: i32 = -1, // -1 = positioned on element, >= 0 = on attribute
    attrs: [16]XmlAttr = @splat(.{}),

    // Depth tracking after empty or start elements
    pending_depth_inc: u32 = 0,
};

var g_xml_reader_lock = SpinLock{};
var g_xml_reader_pool: [8]XmlReader = @splat(.{});

fn decodeXmlEntities(src: []const u8, dst: []u8) usize {
    var i: usize = 0;
    var out: usize = 0;
    while (i < src.len and out < dst.len) {
        if (src[i] == '&') {
            if (std.mem.indexOfScalarPos(u8, src, i + 1, ';')) |semi| {
                const ent = src[i + 1 .. semi];
                if (std.mem.eql(u8, ent, "lt")) {
                    dst[out] = '<';
                    out += 1;
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "gt")) {
                    dst[out] = '>';
                    out += 1;
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "amp")) {
                    dst[out] = '&';
                    out += 1;
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "quot")) {
                    dst[out] = '"';
                    out += 1;
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "apos")) {
                    dst[out] = '\'';
                    out += 1;
                    i = semi + 1;
                    continue;
                } else if (ent.len >= 2 and ent[0] == '#') {
                    const num = if (ent.len >= 3 and (ent[1] == 'x' or ent[1] == 'X'))
                        std.fmt.parseInt(u32, ent[2..], 16) catch 0
                    else
                        std.fmt.parseInt(u32, ent[1..], 10) catch 0;
                    if (num > 0 and num < 0x80) {
                        dst[out] = @truncate(num);
                        out += 1;
                        i = semi + 1;
                        continue;
                    }
                }
            }
        }
        dst[out] = src[i];
        out += 1;
        i += 1;
    }
    return out;
}

fn isXmlSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == '\n';
}

fn isXmlNameChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or
        c == '_' or c == '-' or c == '.' or c == ':';
}

fn xmlReaderAdvancePos(self: *XmlReader, new_pos: usize) void {
    var i = self.src_pos;
    while (i < new_pos and i < self.src_len) : (i += 1) {
        if (self.src_buf[i] == '\n') {
            self.line_num += 1;
            self.line_pos = 1;
        } else {
            self.line_pos += 1;
        }
    }
    self.src_pos = new_pos;
}

fn xmlReaderSetQName(self: *XmlReader, raw_name: []const u8) void {
    const n = encodeUtf8ToUtf16(raw_name, &self.qname);
    self.qname_len = @intCast(n);
    self.local_offset = 0;
    self.prefix_len = 0;
    self.prefix_buf[0] = 0;
    if (std.mem.indexOfScalar(u16, self.qname[0..n], ':')) |colon| {
        const plen = @min(colon, self.prefix_buf.len - 1);
        @memcpy(self.prefix_buf[0..plen], self.qname[0..plen]);
        self.prefix_buf[plen] = 0;
        self.prefix_len = @intCast(plen);
        self.local_offset = @intCast(colon + 1);
    }
}

fn xmlReaderSetValueUtf8(self: *XmlReader, raw_val: []const u8, decode_entities: bool) void {
    self.val_read_pos = 0;
    if (decode_entities) {
        var tmp: [2048]u8 = undefined;
        const dn = decodeXmlEntities(raw_val, &tmp);
        self.val_len = @intCast(encodeUtf8ToUtf16(tmp[0..dn], &self.val_buf));
    } else {
        self.val_len = @intCast(encodeUtf8ToUtf16(raw_val, &self.val_buf));
    }
}

fn xmlReaderParseAttrs(self: *XmlReader, text: []const u8) void {
    self.attr_count = 0;
    self.attr_index = -1;
    var i: usize = 0;
    while (i < text.len and self.attr_count < self.attrs.len) {
        while (i < text.len and isXmlSpace(text[i])) : (i += 1) {}
        if (i >= text.len) break;
        const name_start = i;
        while (i < text.len and isXmlNameChar(text[i])) : (i += 1) {}
        if (i == name_start) {
            i += 1;
            continue;
        }
        const attr_name = text[name_start..i];
        while (i < text.len and isXmlSpace(text[i])) : (i += 1) {}
        if (i >= text.len or text[i] != '=') continue;
        i += 1;
        while (i < text.len and isXmlSpace(text[i])) : (i += 1) {}
        if (i >= text.len) break;
        const quote = text[i];
        if (quote != '"' and quote != '\'') break;
        i += 1;
        const val_start = i;
        while (i < text.len and text[i] != quote) : (i += 1) {}
        const raw_val = text[val_start..i];
        if (i < text.len) i += 1;

        var attr = &self.attrs[self.attr_count];
        const qn = encodeUtf8ToUtf16(attr_name, &attr.qname);
        attr.qname_len = @intCast(qn);
        attr.local_offset = 0;
        attr.prefix_len = 0;
        if (std.mem.indexOfScalar(u16, attr.qname[0..qn], ':')) |colon| {
            attr.prefix_len = @intCast(colon);
            attr.local_offset = @intCast(colon + 1);
        }
        var dec_buf: [256]u8 = undefined;
        const dn = decodeXmlEntities(raw_val, &dec_buf);
        attr.val_len = @intCast(encodeUtf8ToUtf16(dec_buf[0..dn], &attr.val));
        self.attr_count += 1;
    }
}

fn xmlReaderQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IXmlReader)) {
        _ = xmlReaderAddRef(raw);
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn xmlReaderAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    self.ref_count += 1;
    return self.ref_count;
}

fn xmlReaderRelease(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

// Reset stream state to clear (diminutive of Slavic "voda" — literally little water).
fn xmlReaderSetInput(raw: *anyopaque, pInput: ?*anyopaque) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    self.src_len = 0;
    self.src_pos = 0;
    self.node_type = @intFromEnum(XmlNodeType.None);
    self.state = @intFromEnum(XmlReadState.Initial);
    self.depth = 0;
    self.pending_depth_inc = 0;
    self.line_num = 1;
    self.line_pos = 1;
    self.attr_count = 0;
    self.attr_index = -1;
    self.is_empty = 0;
    self.qname_len = 0;
    self.qname[0] = 0;
    self.val_len = 0;
    self.val_buf[0] = 0;

    const input_unk = pInput orelse return S_OK;

    var stream_ptr: ?*anyopaque = null;
    var force_utf16 = false;

    const unk_obj: *ComObject = @ptrCast(@alignCast(input_unk));
    const unk_vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(unk_obj.lpVtbl));

    // Check if input is IXmlReaderInput
    var rinput_ptr: ?*anyopaque = null;
    if (unk_vtbl.QueryInterface(input_unk, &IID_IXmlReaderInput, &rinput_ptr) == S_OK and rinput_ptr != null) {
        const ri: *XmlReaderInput = @ptrCast(@alignCast(rinput_ptr.?));
        force_utf16 = (ri.code_page == 1200 or ri.encoding_hint == 1);
        @memcpy(&self.base_uri, &ri.base_uri);
        if (ri.stream) |inner| {
            const inner_obj: *ComObject = @ptrCast(@alignCast(inner));
            const inner_vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(inner_obj.lpVtbl));
            _ = inner_vtbl.QueryInterface(inner, &IID_ISequentialStream, &stream_ptr);
        }
        _ = xmlReaderInputRelease(rinput_ptr.?);
    } else {
        _ = unk_vtbl.QueryInterface(input_unk, &IID_ISequentialStream, &stream_ptr);
    }

    const stm = stream_ptr orelse return E_NOINTERFACE;
    const stm_obj: *ComObject = @ptrCast(@alignCast(stm));
    const stm_vtbl: *const ISequentialStreamVtbl = @ptrCast(@alignCast(stm_obj.lpVtbl));

    var raw_bytes: [8192]u8 = undefined;
    var total: usize = 0;
    while (total < raw_bytes.len) {
        var got: u32 = 0;
        const hr = stm_vtbl.Read(stm, raw_bytes[total..].ptr, @intCast(raw_bytes.len - total), &got);
        total += got;
        if (got == 0 or hr != S_OK) break;
    }
    _ = stm_vtbl.Release(stm);

    // Strip UTF-8 BOM or convert UTF-16LE to UTF-8
    var slice = raw_bytes[0..total];
    if (slice.len >= 3 and slice[0] == 0xEF and slice[1] == 0xBB and slice[2] == 0xBF) {
        slice = slice[3..];
    } else if (force_utf16 or (slice.len >= 2 and slice[0] == 0xFF and slice[1] == 0xFE)) {
        var start: usize = 0;
        if (slice.len >= 2 and slice[0] == 0xFF and slice[1] == 0xFE) start = 2;
        var wtmp: [4096]u16 = undefined;
        var wn: usize = 0;
        var idx = start;
        while (idx + 1 < slice.len and wn < wtmp.len) : (idx += 2) {
            wtmp[wn] = @as(u16, slice[idx]) | (@as(u16, slice[idx + 1]) << 8);
            wn += 1;
        }
        self.src_len = encodeUtf16ToUtf8(wtmp[0..wn], &self.src_buf);
        return S_OK;
    }

    const n = @min(slice.len, self.src_buf.len);
    if (n > 0) @memcpy(self.src_buf[0..n], slice[0..n]);
    self.src_len = n;
    return S_OK;
}

fn xmlReaderGetProperty(raw: *anyopaque, prop: u32, pVal: ?*isize) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    const out = pVal orelse return E_INVALIDARG;
    out.* = switch (prop) {
        @intFromEnum(XmlReaderProperty.ConformanceLevel) => self.conformance,
        @intFromEnum(XmlReaderProperty.DtdProcessing) => self.dtd_processing,
        @intFromEnum(XmlReaderProperty.ReadState) => @intCast(self.state),
        @intFromEnum(XmlReaderProperty.MaxElementDepth) => self.max_depth,
        @intFromEnum(XmlReaderProperty.MaxEntityExpansion) => self.max_entity,
        else => 0,
    };
    return S_OK;
}

fn xmlReaderSetProperty(raw: *anyopaque, prop: u32, val: isize) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    switch (prop) {
        @intFromEnum(XmlReaderProperty.ConformanceLevel) => self.conformance = val,
        @intFromEnum(XmlReaderProperty.DtdProcessing) => self.dtd_processing = val,
        @intFromEnum(XmlReaderProperty.MaxElementDepth) => self.max_depth = val,
        @intFromEnum(XmlReaderProperty.MaxEntityExpansion) => self.max_entity = val,
        else => {},
    }
    return S_OK;
}

fn xmlReaderRead(raw: *anyopaque, pNodeType: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    if (self.pending_depth_inc != 0) {
        self.depth += 1;
        self.pending_depth_inc = 0;
    }
    self.attr_count = 0;
    self.attr_index = -1;
    self.is_empty = 0;
    self.qname_len = 0;
    self.qname[0] = 0;
    self.local_offset = 0;
    self.prefix_len = 0;
    self.prefix_buf[0] = 0;
    self.val_len = 0;
    self.val_buf[0] = 0;
    self.val_read_pos = 0;

    if (self.src_pos >= self.src_len) {
        self.node_type = @intFromEnum(XmlNodeType.None);
        self.state = @intFromEnum(XmlReadState.EndOfFile);
        if (pNodeType) |p| p.* = self.node_type;
        return S_FALSE;
    }

    self.state = @intFromEnum(XmlReadState.Interactive);
    const s = self.src_buf[0..self.src_len];
    const pos = self.src_pos;

    if (s[pos] == '<') {
        if (pos + 1 >= s.len) {
            self.state = @intFromEnum(XmlReadState.Error);
            return WC_E_SYNTAX;
        }
        // Comment: <!-- ... -->
        if (std.mem.startsWith(u8, s[pos..], "<!--")) {
            const end_rel = std.mem.indexOf(u8, s[pos + 4 ..], "-->") orelse {
                self.state = @intFromEnum(XmlReadState.Error);
                return WC_E_SYNTAX;
            };
            self.node_type = @intFromEnum(XmlNodeType.Comment);
            xmlReaderSetValueUtf8(self, s[pos + 4 .. pos + 4 + end_rel], false);
            xmlReaderAdvancePos(self, pos + 4 + end_rel + 3);
        } else if (std.mem.startsWith(u8, s[pos..], "<![CDATA[")) {
            const end_rel = std.mem.indexOf(u8, s[pos + 9 ..], "]]>") orelse {
                self.state = @intFromEnum(XmlReadState.Error);
                return WC_E_SYNTAX;
            };
            self.node_type = @intFromEnum(XmlNodeType.CDATA);
            xmlReaderSetValueUtf8(self, s[pos + 9 .. pos + 9 + end_rel], false);
            xmlReaderAdvancePos(self, pos + 9 + end_rel + 3);
        } else if (std.mem.startsWith(u8, s[pos..], "<!DOCTYPE")) {
            const end_rel = std.mem.indexOfScalar(u8, s[pos + 9 ..], '>') orelse {
                self.state = @intFromEnum(XmlReadState.Error);
                return WC_E_SYNTAX;
            };
            self.node_type = @intFromEnum(XmlNodeType.DocumentType);
            const inner = std.mem.trim(u8, s[pos + 9 .. pos + 9 + end_rel], " \t\r\n");
            var name_end: usize = 0;
            while (name_end < inner.len and !isXmlSpace(inner[name_end])) : (name_end += 1) {}
            xmlReaderSetQName(self, inner[0..name_end]);
            xmlReaderAdvancePos(self, pos + 9 + end_rel + 1);
        } else if (s[pos + 1] == '?') {
            const end_rel = std.mem.indexOf(u8, s[pos + 2 ..], "?>") orelse {
                self.state = @intFromEnum(XmlReadState.Error);
                return WC_E_SYNTAX;
            };
            const inner = s[pos + 2 .. pos + 2 + end_rel];
            var t_end: usize = 0;
            while (t_end < inner.len and !isXmlSpace(inner[t_end])) : (t_end += 1) {}
            const target = inner[0..t_end];
            const rest = std.mem.trim(u8, inner[t_end..], " \t\r\n");
            xmlReaderSetQName(self, target);
            if (utf16.eqlAsciiIgnoreCase(target, "xml")) {
                self.node_type = @intFromEnum(XmlNodeType.XmlDeclaration);
                xmlReaderParseAttrs(self, rest);
            } else {
                self.node_type = @intFromEnum(XmlNodeType.ProcessingInstruction);
                xmlReaderSetValueUtf8(self, rest, false);
            }
            xmlReaderAdvancePos(self, pos + 2 + end_rel + 2);
        } else if (s[pos + 1] == '/') {
            const end_rel = std.mem.indexOfScalar(u8, s[pos + 2 ..], '>') orelse {
                self.state = @intFromEnum(XmlReadState.Error);
                return WC_E_SYNTAX;
            };
            const tag = std.mem.trim(u8, s[pos + 2 .. pos + 2 + end_rel], " \t\r\n");
            if (self.depth > 0) self.depth -= 1;
            self.node_type = @intFromEnum(XmlNodeType.EndElement);
            xmlReaderSetQName(self, tag);
            xmlReaderAdvancePos(self, pos + 2 + end_rel + 1);
        } else {
            // Start element <name attr="val" ... [/]>
            var i = pos + 1;
            var in_quote: u8 = 0;
            while (i < s.len) : (i += 1) {
                const c = s[i];
                if (in_quote != 0) {
                    if (c == in_quote) in_quote = 0;
                } else if (c == '"' or c == '\'') {
                    in_quote = c;
                } else if (c == '>') {
                    break;
                }
            }
            if (i >= s.len) {
                self.state = @intFromEnum(XmlReadState.Error);
                return WC_E_SYNTAX;
            }
            var body = s[pos + 1 .. i];
            var empty = false;
            if (body.len > 0 and body[body.len - 1] == '/') {
                empty = true;
                body = body[0 .. body.len - 1];
            }
            var n_end: usize = 0;
            while (n_end < body.len and !isXmlSpace(body[n_end])) : (n_end += 1) {}
            const tag_name = body[0..n_end];
            if (tag_name.len == 0) {
                self.state = @intFromEnum(XmlReadState.Error);
                return WC_E_SYNTAX;
            }
            self.node_type = @intFromEnum(XmlNodeType.Element);
            self.is_empty = if (empty) 1 else 0;
            xmlReaderSetQName(self, tag_name);
            if (n_end < body.len) {
                xmlReaderParseAttrs(self, body[n_end..]);
            }
            if (!empty) self.pending_depth_inc = 1;
            xmlReaderAdvancePos(self, i + 1);
        }
    } else {
        // Text or Whitespace until next '<'
        const next_lt = std.mem.indexOfScalarPos(u8, s, pos, '<') orelse s.len;
        const text = s[pos..next_lt];
        var all_ws = true;
        for (text) |c| {
            if (!isXmlSpace(c)) {
                all_ws = false;
                break;
            }
        }
        self.node_type = if (all_ws) @intFromEnum(XmlNodeType.Whitespace) else @intFromEnum(XmlNodeType.Text);
        xmlReaderSetValueUtf8(self, text, !all_ws);
        xmlReaderAdvancePos(self, next_lt);
    }

    if (pNodeType) |p| p.* = self.node_type;
    return S_OK;
}

fn xmlReaderGetNodeType(raw: *anyopaque, pNodeType: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    const out = pNodeType orelse return E_INVALIDARG;
    out.* = if (self.attr_index >= 0) @intFromEnum(XmlNodeType.Attribute) else self.node_type;
    return S_OK;
}

fn xmlReaderMoveToFirstAttr(raw: *anyopaque) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    if (self.attr_count == 0) return S_FALSE;
    self.attr_index = 0;
    return S_OK;
}

fn xmlReaderMoveToNextAttr(raw: *anyopaque) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    if (self.attr_index + 1 >= @as(i32, @intCast(self.attr_count))) return S_FALSE;
    self.attr_index += 1;
    return S_OK;
}

fn xmlReaderMoveToAttrByName(raw: *anyopaque, local_name: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    const target = utf16Slice(local_name);
    for (0..self.attr_count) |idx| {
        const a = &self.attrs[idx];
        const a_local = a.qname[a.local_offset..a.qname_len];
        const a_full = a.qname[0..a.qname_len];
        if (std.mem.eql(u16, a_local, target) or std.mem.eql(u16, a_full, target)) {
            self.attr_index = @intCast(idx);
            return S_OK;
        }
    }
    return S_FALSE;
}

fn xmlReaderMoveToElement(raw: *anyopaque) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    if (self.attr_index < 0) return S_FALSE;
    self.attr_index = -1;
    return S_OK;
}

fn xmlReaderGetQName(raw: *anyopaque, ppStr: ?*?[*:0]const u16, pLen: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    if (self.attr_index >= 0) {
        const a = &self.attrs[@intCast(self.attr_index)];
        if (ppStr) |p| p.* = @ptrCast(&a.qname);
        if (pLen) |l| l.* = a.qname_len;
        return S_OK;
    }
    if (ppStr) |p| p.* = @ptrCast(&self.qname);
    if (pLen) |l| l.* = self.qname_len;
    return S_OK;
}

fn xmlReaderGetNamespaceUri(raw: *anyopaque, ppStr: ?*?[*:0]const u16, pLen: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    if (ppStr) |p| p.* = @ptrCast(&self.empty_w);
    if (pLen) |l| l.* = 0;
    return S_OK;
}

fn xmlReaderGetLocalName(raw: *anyopaque, ppStr: ?*?[*:0]const u16, pLen: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    if (self.attr_index >= 0) {
        const a = &self.attrs[@intCast(self.attr_index)];
        if (ppStr) |p| p.* = @ptrCast(&a.qname[a.local_offset]);
        if (pLen) |l| l.* = a.qname_len - a.local_offset;
        return S_OK;
    }
    if (ppStr) |p| p.* = @ptrCast(&self.qname[self.local_offset]);
    if (pLen) |l| l.* = self.qname_len - self.local_offset;
    return S_OK;
}

fn xmlReaderGetPrefix(raw: *anyopaque, ppStr: ?*?[*:0]const u16, pLen: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    if (self.attr_index >= 0) {
        const a = &self.attrs[@intCast(self.attr_index)];
        const plen = @min(a.prefix_len, self.prefix_buf.len - 1);
        @memcpy(self.prefix_buf[0..plen], a.qname[0..plen]);
        self.prefix_buf[plen] = 0;
        if (ppStr) |p| p.* = @ptrCast(&self.prefix_buf);
        if (pLen) |l| l.* = plen;
        return S_OK;
    }
    if (ppStr) |p| p.* = @ptrCast(&self.prefix_buf);
    if (pLen) |l| l.* = self.prefix_len;
    return S_OK;
}

fn xmlReaderGetValue(raw: *anyopaque, ppStr: ?*?[*:0]const u16, pLen: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    if (self.attr_index >= 0) {
        const a = &self.attrs[@intCast(self.attr_index)];
        if (ppStr) |p| p.* = @ptrCast(&a.val);
        if (pLen) |l| l.* = a.val_len;
        return S_OK;
    }
    if (ppStr) |p| p.* = @ptrCast(&self.val_buf);
    if (pLen) |l| l.* = self.val_len;
    return S_OK;
}

fn xmlReaderReadValueChunk(raw: *anyopaque, buf: [*]u16, chunk_size: u32, pRead: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    const rem = if (self.val_read_pos < self.val_len) self.val_len - self.val_read_pos else 0;
    if (rem == 0) {
        if (pRead) |p| p.* = 0;
        return S_FALSE;
    }
    const n = @min(chunk_size, rem);
    @memcpy(buf[0..n], self.val_buf[self.val_read_pos .. self.val_read_pos + n]);
    self.val_read_pos += n;
    if (pRead) |p| p.* = n;
    return S_OK;
}

fn xmlReaderGetBaseUri(raw: *anyopaque, ppStr: ?*?[*:0]const u16, pLen: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    const n = utf16.lenW(@ptrCast(&self.base_uri));
    if (ppStr) |p| p.* = @ptrCast(&self.base_uri);
    if (pLen) |l| l.* = @intCast(n);
    return S_OK;
}

fn xmlReaderIsDefault(_: *anyopaque) callconv(win_cc) DllBool {
    return dllFalse();
}

fn xmlReaderIsEmptyElement(raw: *anyopaque) callconv(win_cc) DllBool {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    return if (self.is_empty != 0) dllTrue() else dllFalse();
}

fn xmlReaderGetLineNumber(raw: *anyopaque, pLine: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    const out = pLine orelse return E_INVALIDARG;
    out.* = self.line_num;
    return S_OK;
}

fn xmlReaderGetLinePos(raw: *anyopaque, pPos: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    const out = pPos orelse return E_INVALIDARG;
    out.* = self.line_pos;
    return S_OK;
}

fn xmlReaderGetAttrCount(raw: *anyopaque, pCount: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    const out = pCount orelse return E_INVALIDARG;
    out.* = self.attr_count;
    return S_OK;
}

fn xmlReaderGetDepth(raw: *anyopaque, pDepth: ?*u32) callconv(win_cc) i32 {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    const out = pDepth orelse return E_INVALIDARG;
    out.* = self.depth + @as(u32, if (self.attr_index >= 0) 1 else 0);
    return S_OK;
}

fn xmlReaderIsEOF(raw: *anyopaque) callconv(win_cc) DllBool {
    const self: *XmlReader = @ptrCast(@alignCast(raw));
    return if (self.state == @intFromEnum(XmlReadState.EndOfFile)) dllTrue() else dllFalse();
}

pub const g_xml_reader_vtbl = IXmlReaderVtbl{
    .QueryInterface = xmlReaderQI,
    .AddRef = xmlReaderAddRef,
    .Release = xmlReaderRelease,
    .SetInput = xmlReaderSetInput,
    .GetProperty = xmlReaderGetProperty,
    .SetProperty = xmlReaderSetProperty,
    .Read = xmlReaderRead,
    .GetNodeType = xmlReaderGetNodeType,
    .MoveToFirstAttribute = xmlReaderMoveToFirstAttr,
    .MoveToNextAttribute = xmlReaderMoveToNextAttr,
    .MoveToAttributeByName = xmlReaderMoveToAttrByName,
    .MoveToElement = xmlReaderMoveToElement,
    .GetQualifiedName = xmlReaderGetQName,
    .GetNamespaceUri = xmlReaderGetNamespaceUri,
    .GetLocalName = xmlReaderGetLocalName,
    .GetPrefix = xmlReaderGetPrefix,
    .GetValue = xmlReaderGetValue,
    .ReadValueChunk = xmlReaderReadValueChunk,
    .GetBaseUri = xmlReaderGetBaseUri,
    .IsDefault = xmlReaderIsDefault,
    .IsEmptyElement = xmlReaderIsEmptyElement,
    .GetLineNumber = xmlReaderGetLineNumber,
    .GetLinePosition = xmlReaderGetLinePos,
    .GetAttributeCount = xmlReaderGetAttrCount,
    .GetDepth = xmlReaderGetDepth,
    .IsEOF = xmlReaderIsEOF,
};

pub fn createXmlReader(riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_INVALIDARG;
    out.* = null;
    const id = riid orelse return E_INVALIDARG;
    if (!id.eql(IID_IUnknown) and !id.eql(IID_IXmlReader)) return E_NOINTERFACE;

    g_xml_reader_lock.lock();
    defer g_xml_reader_lock.unlock();
    for (&g_xml_reader_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{};
            slot.lpVtbl = &g_xml_reader_vtbl;
            slot.ref_count = 1;
            slot.in_use = 1;
            out.* = slot;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

// --- XML Serializer / IXmlWriter ---

const WriterTagName = extern struct {
    len: u16 = 0,
    buf: [64]u8 = @splat(0),
};

pub const XmlWriter = extern struct {
    lpVtbl: *const IXmlWriterVtbl = &g_xml_writer_vtbl,
    ref_count: u32 = 0,
    in_use: u32 = 0,
    out_stream: ?*anyopaque = null,
    code_page: u32 = 65001,
    indent: isize = 0,
    bom: isize = 0,
    omit_decl: isize = 0,
    conformance: isize = 2,
    tag_open: u32 = 0,
    wrote_bom: u32 = 0,
    stack_depth: u32 = 0,
    stack: [16]WriterTagName = @splat(.{}),
    buf_len: usize = 0,
    buf: [8192]u8 = @splat(0),
};

var g_xml_writer_lock = SpinLock{};
var g_xml_writer_pool: [8]XmlWriter = @splat(.{});

fn xmlWriterAppendBytes(self: *XmlWriter, data: []const u8) i32 {
    if (self.buf_len + data.len > self.buf.len) return E_OUTOFMEMORY;
    @memcpy(self.buf[self.buf_len .. self.buf_len + data.len], data);
    self.buf_len += data.len;
    return S_OK;
}

fn xmlWriterAppendEscaped(self: *XmlWriter, text: []const u8, in_attr: bool) i32 {
    for (text) |c| {
        const hr = switch (c) {
            '&' => xmlWriterAppendBytes(self, "&amp;"),
            '<' => xmlWriterAppendBytes(self, "&lt;"),
            '>' => xmlWriterAppendBytes(self, "&gt;"),
            '"' => if (in_attr) xmlWriterAppendBytes(self, "&quot;") else xmlWriterAppendBytes(self, "\""),
            else => xmlWriterAppendBytes(self, &[_]u8{c}),
        };
        if (hr != S_OK) return hr;
    }
    return S_OK;
}

fn xmlWriterCloseStartTagIfOpen(self: *XmlWriter) i32 {
    if (self.tag_open != 0) {
        self.tag_open = 0;
        return xmlWriterAppendBytes(self, ">");
    }
    return S_OK;
}

fn xmlWriterWriteIndent(self: *XmlWriter) i32 {
    if (self.indent == 0) return S_OK;
    if (self.buf_len > 0) {
        const hr = xmlWriterAppendBytes(self, "\r\n");
        if (hr != S_OK) return hr;
    }
    var d: u32 = 0;
    while (d < self.stack_depth) : (d += 1) {
        const hr = xmlWriterAppendBytes(self, "  ");
        if (hr != S_OK) return hr;
    }
    return S_OK;
}

fn xmlWriterQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IXmlWriter)) {
        _ = xmlWriterAddRef(raw);
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn xmlWriterAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    self.ref_count += 1;
    return self.ref_count;
}

fn xmlWriterRelease(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    _ = xmlWriterFlush(raw);
    if (self.out_stream) |s| {
        const obj: *ComObject = @ptrCast(@alignCast(s));
        const vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        _ = vtbl.Release(s);
    }
    self.out_stream = null;
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

fn xmlWriterSetOutput(raw: *anyopaque, pOutput: ?*anyopaque) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    if (self.out_stream) |old| {
        const obj: *ComObject = @ptrCast(@alignCast(old));
        const vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        _ = vtbl.Release(old);
        self.out_stream = null;
    }
    self.buf_len = 0;
    self.stack_depth = 0;
    self.tag_open = 0;
    self.wrote_bom = 0;
    self.code_page = 65001;

    const out_unk = pOutput orelse return S_OK;
    const unk_obj: *ComObject = @ptrCast(@alignCast(out_unk));
    const unk_vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(unk_obj.lpVtbl));

    var wout_ptr: ?*anyopaque = null;
    if (unk_vtbl.QueryInterface(out_unk, &IID_IXmlWriterOutput, &wout_ptr) == S_OK and wout_ptr != null) {
        const wo: *XmlWriterOutput = @ptrCast(@alignCast(wout_ptr.?));
        self.code_page = wo.code_page;
        if (wo.stream) |inner| {
            const inner_obj: *ComObject = @ptrCast(@alignCast(inner));
            const inner_vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(inner_obj.lpVtbl));
            _ = inner_vtbl.QueryInterface(inner, &IID_ISequentialStream, &self.out_stream);
        }
        _ = xmlWriterOutputRelease(wout_ptr.?);
    } else {
        _ = unk_vtbl.QueryInterface(out_unk, &IID_ISequentialStream, &self.out_stream);
    }
    return if (self.out_stream != null) S_OK else E_NOINTERFACE;
}

fn xmlWriterGetProperty(raw: *anyopaque, prop: u32, pVal: ?*isize) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    const out = pVal orelse return E_INVALIDARG;
    out.* = switch (prop) {
        @intFromEnum(XmlWriterProperty.Indent) => self.indent,
        @intFromEnum(XmlWriterProperty.ByteOrderMark) => self.bom,
        @intFromEnum(XmlWriterProperty.OmitXmlDeclaration) => self.omit_decl,
        @intFromEnum(XmlWriterProperty.ConformanceLevel) => self.conformance,
        else => 0,
    };
    return S_OK;
}

fn xmlWriterSetProperty(raw: *anyopaque, prop: u32, val: isize) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    switch (prop) {
        @intFromEnum(XmlWriterProperty.Indent) => self.indent = val,
        @intFromEnum(XmlWriterProperty.ByteOrderMark) => self.bom = val,
        @intFromEnum(XmlWriterProperty.OmitXmlDeclaration) => self.omit_decl = val,
        @intFromEnum(XmlWriterProperty.ConformanceLevel) => self.conformance = val,
        else => {},
    }
    return S_OK;
}

fn xmlWriterWriteStartDocument(raw: *anyopaque, standalone: u32) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    if (self.omit_decl != 0) return S_OK;
    const enc = if (self.code_page == 1200) "UTF-16" else "UTF-8";
    var hr = xmlWriterAppendBytes(self, "<?xml version=\"1.0\" encoding=\"");
    if (hr != S_OK) return hr;
    hr = xmlWriterAppendBytes(self, enc);
    if (hr != S_OK) return hr;
    hr = xmlWriterAppendBytes(self, "\"");
    if (hr != S_OK) return hr;
    if (standalone == @intFromEnum(XmlStandalone.Yes)) {
        hr = xmlWriterAppendBytes(self, " standalone=\"yes\"");
        if (hr != S_OK) return hr;
    } else if (standalone == @intFromEnum(XmlStandalone.No)) {
        hr = xmlWriterAppendBytes(self, " standalone=\"no\"");
        if (hr != S_OK) return hr;
    }
    return xmlWriterAppendBytes(self, "?>");
}

fn xmlWriterWriteStartElement(raw: *anyopaque, prefix: ?[*:0]const u16, local_name: ?[*:0]const u16, ns_uri: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    const lname = utf16Slice(local_name);
    if (lname.len == 0) return E_INVALIDARG;
    var hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    hr = xmlWriterWriteIndent(self);
    if (hr != S_OK) return hr;

    var qbuf: [128]u8 = undefined;
    var qlen: usize = 0;
    const pref = utf16Slice(prefix);
    if (pref.len > 0) {
        qlen += encodeUtf16ToUtf8(pref, qbuf[qlen..]);
        if (qlen < qbuf.len) {
            qbuf[qlen] = ':';
            qlen += 1;
        }
    }
    qlen += encodeUtf16ToUtf8(lname, qbuf[qlen..]);

    hr = xmlWriterAppendBytes(self, "<");
    if (hr != S_OK) return hr;
    hr = xmlWriterAppendBytes(self, qbuf[0..qlen]);
    if (hr != S_OK) return hr;

    const ns = utf16Slice(ns_uri);
    if (ns.len > 0) {
        var ns_buf: [256]u8 = undefined;
        const nsn = encodeUtf16ToUtf8(ns, &ns_buf);
        if (pref.len > 0) {
            var pbuf: [64]u8 = undefined;
            const pn = encodeUtf16ToUtf8(pref, &pbuf);
            _ = xmlWriterAppendBytes(self, " xmlns:");
            _ = xmlWriterAppendBytes(self, pbuf[0..pn]);
            _ = xmlWriterAppendBytes(self, "=\"");
        } else {
            _ = xmlWriterAppendBytes(self, " xmlns=\"");
        }
        _ = xmlWriterAppendEscaped(self, ns_buf[0..nsn], true);
        _ = xmlWriterAppendBytes(self, "\"");
    }

    if (self.stack_depth < self.stack.len) {
        var entry = &self.stack[self.stack_depth];
        const cn = @min(qlen, entry.buf.len);
        @memcpy(entry.buf[0..cn], qbuf[0..cn]);
        entry.len = @intCast(cn);
        self.stack_depth += 1;
    }
    self.tag_open = 1;
    return S_OK;
}

fn xmlWriterWriteAttributeString(raw: *anyopaque, prefix: ?[*:0]const u16, local_name: ?[*:0]const u16, _: ?[*:0]const u16, value: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    if (self.tag_open == 0) return E_UNEXPECTED;
    const lname = utf16Slice(local_name);
    if (lname.len == 0) return E_INVALIDARG;

    var hr = xmlWriterAppendBytes(self, " ");
    if (hr != S_OK) return hr;

    const pref = utf16Slice(prefix);
    if (pref.len > 0) {
        var pbuf: [64]u8 = undefined;
        const pn = encodeUtf16ToUtf8(pref, &pbuf);
        hr = xmlWriterAppendBytes(self, pbuf[0..pn]);
        if (hr != S_OK) return hr;
        hr = xmlWriterAppendBytes(self, ":");
        if (hr != S_OK) return hr;
    }
    var nbuf: [128]u8 = undefined;
    const nn = encodeUtf16ToUtf8(lname, &nbuf);
    hr = xmlWriterAppendBytes(self, nbuf[0..nn]);
    if (hr != S_OK) return hr;
    hr = xmlWriterAppendBytes(self, "=\"");
    if (hr != S_OK) return hr;
    var vbuf: [512]u8 = undefined;
    const vn = encodeUtf16ToUtf8(utf16Slice(value), &vbuf);
    hr = xmlWriterAppendEscaped(self, vbuf[0..vn], true);
    if (hr != S_OK) return hr;
    return xmlWriterAppendBytes(self, "\"");
}

fn xmlWriterWriteString(raw: *anyopaque, text: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    const hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    var tbuf: [1024]u8 = undefined;
    const tn = encodeUtf16ToUtf8(utf16Slice(text), &tbuf);
    return xmlWriterAppendEscaped(self, tbuf[0..tn], false);
}

fn xmlWriterWriteChars(raw: *anyopaque, chars: ?[*]const u16, count: u32) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    const hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    const p = chars orelse return S_OK;
    var tbuf: [1024]u8 = undefined;
    const tn = encodeUtf16ToUtf8(p[0..count], &tbuf);
    return xmlWriterAppendEscaped(self, tbuf[0..tn], false);
}

fn xmlWriterWriteElementString(raw: *anyopaque, prefix: ?[*:0]const u16, local_name: ?[*:0]const u16, ns_uri: ?[*:0]const u16, value: ?[*:0]const u16) callconv(win_cc) i32 {
    var hr = xmlWriterWriteStartElement(raw, prefix, local_name, ns_uri);
    if (hr != S_OK) return hr;
    if (value != null and utf16Slice(value).len > 0) {
        hr = xmlWriterWriteString(raw, value);
        if (hr != S_OK) return hr;
    }
    return xmlWriterWriteEndElement(raw);
}

fn xmlWriterWriteEndElement(raw: *anyopaque) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    if (self.stack_depth == 0) return E_UNEXPECTED;
    self.stack_depth -= 1;
    if (self.tag_open != 0) {
        self.tag_open = 0;
        return xmlWriterAppendBytes(self, " />");
    }
    const entry = &self.stack[self.stack_depth];
    var hr = xmlWriterAppendBytes(self, "</");
    if (hr != S_OK) return hr;
    hr = xmlWriterAppendBytes(self, entry.buf[0..entry.len]);
    if (hr != S_OK) return hr;
    return xmlWriterAppendBytes(self, ">");
}

fn xmlWriterWriteFullEndElement(raw: *anyopaque) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    if (self.stack_depth == 0) return E_UNEXPECTED;
    const hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    return xmlWriterWriteEndElement(raw);
}

fn xmlWriterWriteEndDocument(raw: *anyopaque) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    while (self.stack_depth > 0) {
        const hr = xmlWriterWriteEndElement(raw);
        if (hr != S_OK) return hr;
    }
    return S_OK;
}

fn xmlWriterWriteComment(raw: *anyopaque, comment: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    var hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    hr = xmlWriterAppendBytes(self, "<!--");
    if (hr != S_OK) return hr;
    var cbuf: [512]u8 = undefined;
    const cn = encodeUtf16ToUtf8(utf16Slice(comment), &cbuf);
    hr = xmlWriterAppendBytes(self, cbuf[0..cn]);
    if (hr != S_OK) return hr;
    return xmlWriterAppendBytes(self, "-->");
}

fn xmlWriterWriteCData(raw: *anyopaque, cdata: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    var hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    hr = xmlWriterAppendBytes(self, "<![CDATA[");
    if (hr != S_OK) return hr;
    var cbuf: [512]u8 = undefined;
    const cn = encodeUtf16ToUtf8(utf16Slice(cdata), &cbuf);
    hr = xmlWriterAppendBytes(self, cbuf[0..cn]);
    if (hr != S_OK) return hr;
    return xmlWriterAppendBytes(self, "]]>");
}

fn xmlWriterWritePI(raw: *anyopaque, name: ?[*:0]const u16, text: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    var hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    hr = xmlWriterAppendBytes(self, "<?");
    if (hr != S_OK) return hr;
    var nbuf: [128]u8 = undefined;
    const nn = encodeUtf16ToUtf8(utf16Slice(name), &nbuf);
    hr = xmlWriterAppendBytes(self, nbuf[0..nn]);
    if (hr != S_OK) return hr;
    const tslice = utf16Slice(text);
    if (tslice.len > 0) {
        hr = xmlWriterAppendBytes(self, " ");
        if (hr != S_OK) return hr;
        var tbuf: [256]u8 = undefined;
        const tn = encodeUtf16ToUtf8(tslice, &tbuf);
        hr = xmlWriterAppendBytes(self, tbuf[0..tn]);
        if (hr != S_OK) return hr;
    }
    return xmlWriterAppendBytes(self, "?>");
}

fn xmlWriterWriteDocType(raw: *anyopaque, name: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    var hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    var nbuf: [128]u8 = undefined;
    const nn = encodeUtf16ToUtf8(utf16Slice(name), &nbuf);
    hr = xmlWriterAppendBytes(self, "<!DOCTYPE ");
    if (hr != S_OK) return hr;
    hr = xmlWriterAppendBytes(self, nbuf[0..nn]);
    if (hr != S_OK) return hr;
    return xmlWriterAppendBytes(self, ">");
}

fn xmlWriterWriteRaw(raw: *anyopaque, data: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    var tbuf: [1024]u8 = undefined;
    const tn = encodeUtf16ToUtf8(utf16Slice(data), &tbuf);
    return xmlWriterAppendBytes(self, tbuf[0..tn]);
}

fn xmlWriterWriteRawChars(raw: *anyopaque, chars: ?[*]const u16, count: u32) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    const p = chars orelse return S_OK;
    var tbuf: [1024]u8 = undefined;
    const tn = encodeUtf16ToUtf8(p[0..count], &tbuf);
    return xmlWriterAppendBytes(self, tbuf[0..tn]);
}

fn xmlWriterWriteWhitespace(raw: *anyopaque, ws: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    const hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    var wbuf: [256]u8 = undefined;
    const wn = encodeUtf16ToUtf8(utf16Slice(ws), &wbuf);
    return xmlWriterAppendBytes(self, wbuf[0..wn]);
}

fn xmlWriterWriteEntityRef(raw: *anyopaque, name: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    var hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    var nbuf: [64]u8 = undefined;
    const nn = encodeUtf16ToUtf8(utf16Slice(name), &nbuf);
    hr = xmlWriterAppendBytes(self, "&");
    if (hr != S_OK) return hr;
    hr = xmlWriterAppendBytes(self, nbuf[0..nn]);
    if (hr != S_OK) return hr;
    return xmlWriterAppendBytes(self, ";");
}

fn xmlWriterWriteCharEntity(raw: *anyopaque, ch: u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    const hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    var buf: [16]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "&#x{X};", .{ch}) catch return E_FAIL;
    return xmlWriterAppendBytes(self, s);
}

fn xmlWriterWriteSurrogate(raw: *anyopaque, low: u16, high: u16) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    const hr = xmlWriterCloseStartTagIfOpen(self);
    if (hr != S_OK) return hr;
    const cp: u32 = 0x10000 + ((@as(u32, high & 0x3FF) << 10) | @as(u32, low & 0x3FF));
    var buf: [16]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "&#x{X};", .{cp}) catch return E_FAIL;
    return xmlWriterAppendBytes(self, s);
}

fn xmlWriterWriteName(raw: *anyopaque, name: ?[*:0]const u16) callconv(win_cc) i32 {
    return xmlWriterWriteString(raw, name);
}

fn xmlWriterWriteQualifiedName(raw: *anyopaque, local_name: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return xmlWriterWriteString(raw, local_name);
}

fn xmlWriterWriteAttributes(_: *anyopaque, _: ?*anyopaque, _: DllBool) callconv(win_cc) i32 {
    return S_OK;
}

fn xmlWriterWriteNode(_: *anyopaque, _: ?*anyopaque, _: DllBool) callconv(win_cc) i32 {
    return S_OK;
}

fn xmlWriterFlush(raw: *anyopaque) callconv(win_cc) i32 {
    const self: *XmlWriter = @ptrCast(@alignCast(raw));
    const stm = self.out_stream orelse return S_OK;
    if (self.buf_len == 0) return S_OK;

    const stm_obj: *ComObject = @ptrCast(@alignCast(stm));
    const stm_vtbl: *const ISequentialStreamVtbl = @ptrCast(@alignCast(stm_obj.lpVtbl));

    var written: u32 = 0;
    if (self.code_page == 1200) {
        if (self.bom != 0 and self.wrote_bom == 0) {
            const bom_bytes = [_]u8{ 0xFF, 0xFE };
            _ = stm_vtbl.Write(stm, &bom_bytes, 2, &written);
            self.wrote_bom = 1;
        }
        var wtmp: [4096]u16 = undefined;
        const wn = encodeUtf8ToUtf16(self.buf[0..self.buf_len], &wtmp);
        const bytes_ptr: [*]const u8 = @ptrCast(&wtmp);
        const hr = stm_vtbl.Write(stm, bytes_ptr, @intCast(wn * 2), &written);
        self.buf_len = 0;
        return hr;
    } else {
        if (self.bom != 0 and self.wrote_bom == 0) {
            const bom_bytes = [_]u8{ 0xEF, 0xBB, 0xBF };
            _ = stm_vtbl.Write(stm, &bom_bytes, 3, &written);
            self.wrote_bom = 1;
        }
        const hr = stm_vtbl.Write(stm, self.buf[0..self.buf_len].ptr, @intCast(self.buf_len), &written);
        self.buf_len = 0;
        return hr;
    }
}

pub const g_xml_writer_vtbl = IXmlWriterVtbl{
    .QueryInterface = xmlWriterQI,
    .AddRef = xmlWriterAddRef,
    .Release = xmlWriterRelease,
    .SetOutput = xmlWriterSetOutput,
    .GetProperty = xmlWriterGetProperty,
    .SetProperty = xmlWriterSetProperty,
    .WriteAttributes = xmlWriterWriteAttributes,
    .WriteAttributeString = xmlWriterWriteAttributeString,
    .WriteCData = xmlWriterWriteCData,
    .WriteCharEntity = xmlWriterWriteCharEntity,
    .WriteChars = xmlWriterWriteChars,
    .WriteComment = xmlWriterWriteComment,
    .WriteDocType = xmlWriterWriteDocType,
    .WriteElementString = xmlWriterWriteElementString,
    .WriteEndDocument = xmlWriterWriteEndDocument,
    .WriteEndElement = xmlWriterWriteEndElement,
    .WriteEntityRef = xmlWriterWriteEntityRef,
    .WriteFullEndElement = xmlWriterWriteFullEndElement,
    .WriteName = xmlWriterWriteName,
    .WriteNmToken = xmlWriterWriteName,
    .WriteNode = xmlWriterWriteNode,
    .WriteNodeShallow = xmlWriterWriteNode,
    .WriteProcessingInstruction = xmlWriterWritePI,
    .WriteQualifiedName = xmlWriterWriteQualifiedName,
    .WriteRaw = xmlWriterWriteRaw,
    .WriteRawChars = xmlWriterWriteRawChars,
    .WriteStartDocument = xmlWriterWriteStartDocument,
    .WriteStartElement = xmlWriterWriteStartElement,
    .WriteString = xmlWriterWriteString,
    .WriteSurrogateCharEntity = xmlWriterWriteSurrogate,
    .WriteWhitespace = xmlWriterWriteWhitespace,
    .Flush = xmlWriterFlush,
};

pub fn createXmlWriter(riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_INVALIDARG;
    out.* = null;
    const id = riid orelse return E_INVALIDARG;
    if (!id.eql(IID_IUnknown) and !id.eql(IID_IXmlWriter)) return E_NOINTERFACE;

    g_xml_writer_lock.lock();
    defer g_xml_writer_lock.unlock();
    for (&g_xml_writer_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{};
            slot.lpVtbl = &g_xml_writer_vtbl;
            slot.ref_count = 1;
            slot.in_use = 1;
            out.* = slot;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

// ============================================================================
// 5. From-Scratch MSXML 1-6 COM Servers (DOMDocument, XMLHTTP, SAXXMLReader)
// ============================================================================

pub const DomNodeRecord = extern struct {
    tag_len: u16 = 0,
    tag: [64]u8 = @splat(0),
    text_len: u16 = 0,
    text: [128]u8 = @splat(0),
    depth: u16 = 0,
};

pub const DomDocumentVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDispatch
    GetTypeInfoCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetTypeInfo: *const fn (*anyopaque, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetIDsOfNames: *const fn (*anyopaque, ?*const Guid, ?*?[*:0]const u16, u32, u32, ?*i32) callconv(win_cc) i32,
    Invoke: *const fn (*anyopaque, i32, ?*const Guid, u32, u16, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    // From-scratch DOM helpers
    loadXML: *const fn (*anyopaque, ?[*:0]const u16, ?*i16) callconv(win_cc) i32,
    get_xml: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    get_readyState: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    put_async: *const fn (*anyopaque, i16) callconv(win_cc) i32,
    get_async: *const fn (*anyopaque, ?*i16) callconv(win_cc) i32,
    get_nodeCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    get_rootTag: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
};

pub const DomDocument = extern struct {
    lpVtbl: *const DomDocumentVtbl = &g_dom_doc_vtbl,
    ref_count: u32 = 0,
    in_use: u32 = 0,
    ready_state: i32 = 4, // COMPLETED
    is_async: i16 = 0,
    parse_error: i32 = 0,
    xml_len: usize = 0,
    xml_buf: [4096]u8 = @splat(0),
    node_count: u32 = 0,
    nodes: [32]DomNodeRecord = @splat(.{}),
};

var g_msxml_lock = SpinLock{};
var g_dom_pool: [8]DomDocument = @splat(.{});

fn domDocQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDispatch) or id.eql(IID_IXMLDOMNode) or
        id.eql(IID_IXMLDOMDocument) or id.eql(IID_IXMLDOMDocument2) or id.eql(IID_IXMLDOMDocument3))
    {
        _ = domDocAddRef(raw);
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn domDocAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *DomDocument = @ptrCast(@alignCast(raw));
    self.ref_count += 1;
    return self.ref_count;
}

fn domDocRelease(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *DomDocument = @ptrCast(@alignCast(raw));
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

fn stubGetTypeInfoCount(_: *anyopaque, pctinfo: ?*u32) callconv(win_cc) i32 {
    if (pctinfo) |p| p.* = 0;
    return S_OK;
}

fn stubGetTypeInfo(_: *anyopaque, _: u32, _: u32, ppTInfo: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppTInfo) |p| p.* = null;
    return E_NOTIMPL;
}

fn stubGetIDsOfNames(_: *anyopaque, _: ?*const Guid, _: ?*?[*:0]const u16, _: u32, _: u32, rgDispId: ?*i32) callconv(win_cc) i32 {
    if (rgDispId) |p| p.* = -1;
    return DISP_E_UNKNOWNNAME;
}

fn stubInvoke(_: *anyopaque, _: i32, _: ?*const Guid, _: u32, _: u16, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*u32) callconv(win_cc) i32 {
    return DISP_E_MEMBERNOTFOUND;
}

fn domDocLoadXML(raw: *anyopaque, bstr_xml: ?[*:0]const u16, is_successful: ?*i16) callconv(win_cc) i32 {
    const self: *DomDocument = @ptrCast(@alignCast(raw));
    self.node_count = 0;
    self.parse_error = 0;
    const wslice = utf16Slice(bstr_xml);
    self.xml_len = encodeUtf16ToUtf8(wslice, &self.xml_buf);

    // Parse with our from-scratch XmlLite pull parser
    const stm = createMemStream(self.xml_buf[0..self.xml_len]) orelse {
        if (is_successful) |p| p.* = 0;
        return E_OUTOFMEMORY;
    };
    defer _ = memStreamRelease(stm);

    var rdr_ptr: ?*anyopaque = null;
    if (createXmlReader(&IID_IXmlReader, &rdr_ptr) != S_OK or rdr_ptr == null) {
        if (is_successful) |p| p.* = 0;
        return E_OUTOFMEMORY;
    }
    defer _ = xmlReaderRelease(rdr_ptr.?);

    _ = xmlReaderSetInput(rdr_ptr.?, stm);
    var open_balance: i32 = 0;
    var nt: u32 = 0;
    while (true) {
        const hr = xmlReaderRead(rdr_ptr.?, &nt);
        if (hr == S_FALSE) break;
        if (hr != S_OK) {
            self.parse_error = hr;
            if (is_successful) |p| p.* = 0;
            return S_FALSE;
        }
        if (nt == @intFromEnum(XmlNodeType.Element)) {
            if (self.node_count < self.nodes.len) {
                var rec = &self.nodes[self.node_count];
                var qptr: ?[*:0]const u16 = null;
                var qlen: u32 = 0;
                _ = xmlReaderGetQName(rdr_ptr.?, &qptr, &qlen);
                const qslice = if (qptr) |p| p[0..qlen] else &[_]u16{};
                rec.tag_len = @intCast(encodeUtf16ToUtf8(qslice, &rec.tag));
                rec.text_len = 0;
                var d: u32 = 0;
                _ = xmlReaderGetDepth(rdr_ptr.?, &d);
                rec.depth = @intCast(d);
                self.node_count += 1;
            }
            if (xmlReaderIsEmptyElement(rdr_ptr.?) == dllFalse()) {
                open_balance += 1;
            }
        } else if (nt == @intFromEnum(XmlNodeType.Text) and self.node_count > 0) {
            var vptr: ?[*:0]const u16 = null;
            var vlen: u32 = 0;
            _ = xmlReaderGetValue(rdr_ptr.?, &vptr, &vlen);
            const vslice = if (vptr) |p| p[0..vlen] else &[_]u16{};
            var rec = &self.nodes[self.node_count - 1];
            rec.text_len = @intCast(encodeUtf16ToUtf8(vslice, &rec.text));
        } else if (nt == @intFromEnum(XmlNodeType.EndElement)) {
            open_balance -= 1;
            if (open_balance < 0) {
                self.parse_error = WC_E_SYNTAX;
                if (is_successful) |p| p.* = 0;
                return S_FALSE;
            }
        }
    }

    if (open_balance != 0 or self.node_count == 0) {
        self.parse_error = WC_E_SYNTAX;
        if (is_successful) |p| p.* = 0;
        return S_FALSE;
    }

    self.ready_state = 4;
    if (is_successful) |p| p.* = -1; // VARIANT_TRUE
    return S_OK;
}

fn domDocGetXml(raw: *anyopaque, pbstr: ?*?[*]u16) callconv(win_cc) i32 {
    const self: *DomDocument = @ptrCast(@alignCast(raw));
    const out = pbstr orelse return E_INVALIDARG;
    out.* = allocBstrFromUtf8(self.xml_buf[0..self.xml_len]);
    return if (out.* != null) S_OK else E_OUTOFMEMORY;
}

fn domDocGetReadyState(raw: *anyopaque, pState: ?*i32) callconv(win_cc) i32 {
    const self: *DomDocument = @ptrCast(@alignCast(raw));
    const out = pState orelse return E_INVALIDARG;
    out.* = self.ready_state;
    return S_OK;
}

fn domDocPutAsync(raw: *anyopaque, val: i16) callconv(win_cc) i32 {
    const self: *DomDocument = @ptrCast(@alignCast(raw));
    self.is_async = val;
    return S_OK;
}

fn domDocGetAsync(raw: *anyopaque, pVal: ?*i16) callconv(win_cc) i32 {
    const self: *DomDocument = @ptrCast(@alignCast(raw));
    const out = pVal orelse return E_INVALIDARG;
    out.* = self.is_async;
    return S_OK;
}

fn domDocGetNodeCount(raw: *anyopaque, pCount: ?*u32) callconv(win_cc) i32 {
    const self: *DomDocument = @ptrCast(@alignCast(raw));
    const out = pCount orelse return E_INVALIDARG;
    out.* = self.node_count;
    return S_OK;
}

fn domDocGetRootTag(raw: *anyopaque, pbstr: ?*?[*]u16) callconv(win_cc) i32 {
    const self: *DomDocument = @ptrCast(@alignCast(raw));
    const out = pbstr orelse return E_INVALIDARG;
    if (self.node_count == 0) {
        out.* = null;
        return S_FALSE;
    }
    const root = &self.nodes[0];
    out.* = allocBstrFromUtf8(root.tag[0..root.tag_len]);
    return S_OK;
}

pub const g_dom_doc_vtbl = DomDocumentVtbl{
    .QueryInterface = domDocQI,
    .AddRef = domDocAddRef,
    .Release = domDocRelease,
    .GetTypeInfoCount = stubGetTypeInfoCount,
    .GetTypeInfo = stubGetTypeInfo,
    .GetIDsOfNames = stubGetIDsOfNames,
    .Invoke = stubInvoke,
    .loadXML = domDocLoadXML,
    .get_xml = domDocGetXml,
    .get_readyState = domDocGetReadyState,
    .put_async = domDocPutAsync,
    .get_async = domDocGetAsync,
    .get_nodeCount = domDocGetNodeCount,
    .get_rootTag = domDocGetRootTag,
};

// XMLHTTP & SAXXMLReader from-scratch COM objects
pub const XmlHttpRequestVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetTypeInfoCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetTypeInfo: *const fn (*anyopaque, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetIDsOfNames: *const fn (*anyopaque, ?*const Guid, ?*?[*:0]const u16, u32, u32, ?*i32) callconv(win_cc) i32,
    Invoke: *const fn (*anyopaque, i32, ?*const Guid, u32, u16, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    open: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    send: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    abort: *const fn (*anyopaque) callconv(win_cc) i32,
    get_status: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    get_readyState: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
};

pub const XmlHttpRequest = extern struct {
    lpVtbl: *const XmlHttpRequestVtbl = &g_xmlhttp_vtbl,
    ref_count: u32 = 0,
    in_use: u32 = 0,
    ready_state: i32 = 0,
    status: i32 = 0,
    method: [16]u8 = @splat(0),
    url: [256]u8 = @splat(0),
};

var g_xmlhttp_pool: [8]XmlHttpRequest = @splat(.{});

fn xmlHttpQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDispatch) or id.eql(IID_IXMLHTTPRequest)) {
        _ = xmlHttpAddRef(raw);
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn xmlHttpAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *XmlHttpRequest = @ptrCast(@alignCast(raw));
    self.ref_count += 1;
    return self.ref_count;
}

fn xmlHttpRelease(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *XmlHttpRequest = @ptrCast(@alignCast(raw));
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

fn xmlHttpOpen(raw: *anyopaque, method: ?[*:0]const u16, url: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlHttpRequest = @ptrCast(@alignCast(raw));
    _ = encodeUtf16ToUtf8(utf16Slice(method), &self.method);
    _ = encodeUtf16ToUtf8(utf16Slice(url), &self.url);
    self.ready_state = 1; // OPENED
    return S_OK;
}

fn xmlHttpSend(raw: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *XmlHttpRequest = @ptrCast(@alignCast(raw));
    self.status = 200;
    self.ready_state = 4; // DONE
    return S_OK;
}

fn xmlHttpAbort(raw: *anyopaque) callconv(win_cc) i32 {
    const self: *XmlHttpRequest = @ptrCast(@alignCast(raw));
    self.ready_state = 0;
    self.status = 0;
    return S_OK;
}

fn xmlHttpGetStatus(raw: *anyopaque, pStatus: ?*i32) callconv(win_cc) i32 {
    const self: *XmlHttpRequest = @ptrCast(@alignCast(raw));
    const out = pStatus orelse return E_INVALIDARG;
    out.* = self.status;
    return S_OK;
}

fn xmlHttpGetReadyState(raw: *anyopaque, pState: ?*i32) callconv(win_cc) i32 {
    const self: *XmlHttpRequest = @ptrCast(@alignCast(raw));
    const out = pState orelse return E_INVALIDARG;
    out.* = self.ready_state;
    return S_OK;
}

pub const g_xmlhttp_vtbl = XmlHttpRequestVtbl{
    .QueryInterface = xmlHttpQI,
    .AddRef = xmlHttpAddRef,
    .Release = xmlHttpRelease,
    .GetTypeInfoCount = stubGetTypeInfoCount,
    .GetTypeInfo = stubGetTypeInfo,
    .GetIDsOfNames = stubGetIDsOfNames,
    .Invoke = stubInvoke,
    .open = xmlHttpOpen,
    .send = xmlHttpSend,
    .abort = xmlHttpAbort,
    .get_status = xmlHttpGetStatus,
    .get_readyState = xmlHttpGetReadyState,
};

// SAXXMLReader
pub const SaxReaderVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    getFeature: *const fn (*anyopaque, ?[*:0]const u16, ?*i16) callconv(win_cc) i32,
    putFeature: *const fn (*anyopaque, ?[*:0]const u16, i16) callconv(win_cc) i32,
    getProperty: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque) callconv(win_cc) i32,
    putProperty: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque) callconv(win_cc) i32,
    getEntityResolver: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    putEntityResolver: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    getContentHandler: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    putContentHandler: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    getDTDHandler: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    putDTDHandler: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    getErrorHandler: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    putErrorHandler: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    getBaseURL: *const fn (*anyopaque, ?*?[*:0]const u16) callconv(win_cc) i32,
    putBaseURL: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    getSecureBaseURL: *const fn (*anyopaque, ?*?[*:0]const u16) callconv(win_cc) i32,
    putSecureBaseURL: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    parse: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    parseURL: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
};

pub const SaxXmlReader = extern struct {
    lpVtbl: *const SaxReaderVtbl = &g_sax_vtbl,
    ref_count: u32 = 0,
    in_use: u32 = 0,
    namespaces: i16 = -1,
    content_handler: ?*anyopaque = null,
    dtd_handler: ?*anyopaque = null,
    error_handler: ?*anyopaque = null,
    entity_resolver: ?*anyopaque = null,
    empty_w: [1]u16 = .{0},
};

var g_sax_pool: [4]SaxXmlReader = @splat(.{});

fn saxQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ISAXXMLReader)) {
        _ = saxAddRef(raw);
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn saxAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    self.ref_count += 1;
    return self.ref_count;
}

fn saxRelease(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

fn saxGetFeature(raw: *anyopaque, _: ?[*:0]const u16, pVal: ?*i16) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    if (pVal) |p| p.* = self.namespaces;
    return S_OK;
}

fn saxPutFeature(raw: *anyopaque, _: ?[*:0]const u16, val: i16) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    self.namespaces = val;
    return S_OK;
}

fn saxPropStub(_: *anyopaque, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn saxGetEntityResolver(raw: *anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    if (pp) |p| p.* = self.entity_resolver;
    return S_OK;
}

fn saxPutEntityResolver(raw: *anyopaque, ptr: ?*anyopaque) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    self.entity_resolver = ptr;
    return S_OK;
}

fn saxGetContentHandler(raw: *anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    if (pp) |p| p.* = self.content_handler;
    return S_OK;
}

fn saxPutContentHandler(raw: *anyopaque, ptr: ?*anyopaque) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    self.content_handler = ptr;
    return S_OK;
}

fn saxGetDtdHandler(raw: *anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    if (pp) |p| p.* = self.dtd_handler;
    return S_OK;
}

fn saxPutDtdHandler(raw: *anyopaque, ptr: ?*anyopaque) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    self.dtd_handler = ptr;
    return S_OK;
}

fn saxGetErrorHandler(raw: *anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    if (pp) |p| p.* = self.error_handler;
    return S_OK;
}

fn saxPutErrorHandler(raw: *anyopaque, ptr: ?*anyopaque) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    self.error_handler = ptr;
    return S_OK;
}

fn saxGetBaseUrl(raw: *anyopaque, pp: ?*?[*:0]const u16) callconv(win_cc) i32 {
    const self: *SaxXmlReader = @ptrCast(@alignCast(raw));
    if (pp) |p| p.* = @ptrCast(&self.empty_w);
    return S_OK;
}

fn saxPutBaseUrl(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return S_OK;
}

fn saxParse(_: *anyopaque, xml_w: ?[*:0]const u16) callconv(win_cc) i32 {
    const wslice = utf16Slice(xml_w);
    if (wslice.len == 0) return S_OK;
    var tmp: [2048]u8 = undefined;
    const n = encodeUtf16ToUtf8(wslice, &tmp);
    const stm = createMemStream(tmp[0..n]) orelse return E_OUTOFMEMORY;
    defer _ = memStreamRelease(stm);
    var rdr: ?*anyopaque = null;
    if (createXmlReader(&IID_IXmlReader, &rdr) != S_OK or rdr == null) return E_OUTOFMEMORY;
    defer _ = xmlReaderRelease(rdr.?);
    _ = xmlReaderSetInput(rdr.?, stm);
    var nt: u32 = 0;
    while (true) {
        const hr = xmlReaderRead(rdr.?, &nt);
        if (hr == S_FALSE) break;
        if (hr != S_OK) return hr;
    }
    return S_OK;
}

pub const g_sax_vtbl = SaxReaderVtbl{
    .QueryInterface = saxQI,
    .AddRef = saxAddRef,
    .Release = saxRelease,
    .getFeature = saxGetFeature,
    .putFeature = saxPutFeature,
    .getProperty = saxPropStub,
    .putProperty = saxPropStub,
    .getEntityResolver = saxGetEntityResolver,
    .putEntityResolver = saxPutEntityResolver,
    .getContentHandler = saxGetContentHandler,
    .putContentHandler = saxPutContentHandler,
    .getDTDHandler = saxGetDtdHandler,
    .putDTDHandler = saxPutDtdHandler,
    .getErrorHandler = saxGetErrorHandler,
    .putErrorHandler = saxPutErrorHandler,
    .getBaseURL = saxGetBaseUrl,
    .putBaseURL = saxPutBaseUrl,
    .getSecureBaseURL = saxGetBaseUrl,
    .putSecureBaseURL = saxPutBaseUrl,
    .parse = saxParse,
    .parseURL = saxParse,
};

// MSXML Class Factories
fn domFactoryCreate(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    g_msxml_lock.lock();
    defer g_msxml_lock.unlock();
    for (&g_dom_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{};
            slot.lpVtbl = &g_dom_doc_vtbl;
            slot.in_use = 1;
            const hr = domDocQI(slot, riid, ppv);
            if (hr != S_OK) slot.in_use = 0;
            return hr;
        }
    }
    return E_OUTOFMEMORY;
}

fn xmlHttpFactoryCreate(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    g_msxml_lock.lock();
    defer g_msxml_lock.unlock();
    for (&g_xmlhttp_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{};
            slot.lpVtbl = &g_xmlhttp_vtbl;
            slot.in_use = 1;
            const hr = xmlHttpQI(slot, riid, ppv);
            if (hr != S_OK) slot.in_use = 0;
            return hr;
        }
    }
    return E_OUTOFMEMORY;
}

fn saxFactoryCreate(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    g_msxml_lock.lock();
    defer g_msxml_lock.unlock();
    for (&g_sax_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{};
            slot.lpVtbl = &g_sax_vtbl;
            slot.in_use = 1;
            const hr = saxQI(slot, riid, ppv);
            if (hr != S_OK) slot.in_use = 0;
            return hr;
        }
    }
    return E_OUTOFMEMORY;
}

fn xmlWriterFactoryCreate(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    return createXmlWriter(riid, ppv);
}

const g_dom_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = domFactoryCreate,
    .LockServer = com_base.staticLockServer,
};
pub var g_dom_factory = ComObject{ .lpVtbl = &g_dom_factory_vtbl };

const g_xmlhttp_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = xmlHttpFactoryCreate,
    .LockServer = com_base.staticLockServer,
};
pub var g_xmlhttp_factory = ComObject{ .lpVtbl = &g_xmlhttp_factory_vtbl };

const g_sax_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = saxFactoryCreate,
    .LockServer = com_base.staticLockServer,
};
pub var g_sax_factory = ComObject{ .lpVtbl = &g_sax_factory_vtbl };

const g_mxxwriter_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = xmlWriterFactoryCreate,
    .LockServer = com_base.staticLockServer,
};
pub var g_mxxwriter_factory = ComObject{ .lpVtbl = &g_mxxwriter_factory_vtbl };

pub fn msxmlGetClassObject(rclsid: ?*const Guid, riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const servers = [_]com_base.SimpleComServer{
        .{ .clsid = CLSID_DOMDocument, .iid = IID_IXMLDOMDocument, .instance = &g_dom_factory },
        .{ .clsid = CLSID_DOMDocument26, .iid = IID_IXMLDOMDocument2, .instance = &g_dom_factory },
        .{ .clsid = CLSID_DOMDocument30, .iid = IID_IXMLDOMDocument2, .instance = &g_dom_factory },
        .{ .clsid = CLSID_DOMDocument40, .iid = IID_IXMLDOMDocument2, .instance = &g_dom_factory },
        .{ .clsid = CLSID_DOMDocument60, .iid = IID_IXMLDOMDocument3, .instance = &g_dom_factory },
        .{ .clsid = CLSID_FreeThreadedDOMDocument, .iid = IID_IXMLDOMDocument, .instance = &g_dom_factory },
        .{ .clsid = CLSID_FreeThreadedDOMDocument30, .iid = IID_IXMLDOMDocument2, .instance = &g_dom_factory },
        .{ .clsid = CLSID_FreeThreadedDOMDocument60, .iid = IID_IXMLDOMDocument3, .instance = &g_dom_factory },
        .{ .clsid = CLSID_XMLHTTPRequest, .iid = IID_IXMLHTTPRequest, .instance = &g_xmlhttp_factory },
        .{ .clsid = CLSID_XMLHTTP30, .iid = IID_IXMLHTTPRequest, .instance = &g_xmlhttp_factory },
        .{ .clsid = CLSID_XMLHTTP60, .iid = IID_IXMLHTTPRequest, .instance = &g_xmlhttp_factory },
        .{ .clsid = CLSID_ServerXMLHTTP60, .iid = IID_IXMLHTTPRequest, .instance = &g_xmlhttp_factory },
        .{ .clsid = CLSID_SAXXMLReader, .iid = IID_ISAXXMLReader, .instance = &g_sax_factory },
        .{ .clsid = CLSID_SAXXMLReader30, .iid = IID_ISAXXMLReader, .instance = &g_sax_factory },
        .{ .clsid = CLSID_SAXXMLReader60, .iid = IID_ISAXXMLReader, .instance = &g_sax_factory },
        .{ .clsid = CLSID_MXXMLWriter, .iid = IID_IXmlWriter, .instance = &g_mxxwriter_factory },
        .{ .clsid = CLSID_MXXMLWriter60, .iid = IID_IXmlWriter, .instance = &g_mxxwriter_factory },
    };
    return com_base.defaultGetClassObject(&servers, rclsid, riid, ppv);
}

// ============================================================================
// 6. From-Scratch Scripting Engine (JScript, VBScript, scrrun, scrobj, msscript, wshom)
// ============================================================================

pub const ScriptValueKind = enum(u8) {
    empty = 0,
    number = 1,
    boolean = 2,
    string = 3,
};

pub const ScriptValue = struct {
    kind: ScriptValueKind = .empty,
    num: f64 = 0,
    flag: bool = false,
    str_len: u16 = 0,
    str_buf: [256]u8 = @splat(0),

    pub fn fromNumber(v: f64) ScriptValue {
        return .{ .kind = .number, .num = v };
    }

    pub fn fromBool(b: bool) ScriptValue {
        return .{ .kind = .boolean, .flag = b };
    }

    pub fn fromString(s: []const u8) ScriptValue {
        var r = ScriptValue{ .kind = .string };
        const n = @min(s.len, r.str_buf.len);
        @memcpy(r.str_buf[0..n], s[0..n]);
        r.str_len = @intCast(n);
        return r;
    }

    pub fn slice(self: *const ScriptValue) []const u8 {
        return self.str_buf[0..self.str_len];
    }

    pub fn asNumber(self: *const ScriptValue) f64 {
        return switch (self.kind) {
            .number => self.num,
            .boolean => if (self.flag) 1.0 else 0.0,
            .string => std.fmt.parseFloat(f64, self.slice()) catch 0.0,
            .empty => 0.0,
        };
    }

    pub fn asBool(self: *const ScriptValue) bool {
        return switch (self.kind) {
            .boolean => self.flag,
            .number => self.num != 0.0,
            .string => self.str_len > 0,
            .empty => false,
        };
    }
};

pub const ScriptVar = struct {
    in_use: bool = false,
    name_len: u8 = 0,
    name: [48]u8 = @splat(0),
    val: ScriptValue = .{},
};

pub const ScriptEnv = struct {
    case_insensitive: bool = false,
    vars: [24]ScriptVar = @splat(.{}),

    pub fn get(self: *const ScriptEnv, name: []const u8) ?ScriptValue {
        for (&self.vars) |*v| {
            if (!v.in_use) continue;
            const vn = v.name[0..v.name_len];
            if (if (self.case_insensitive) utf16.eqlAsciiIgnoreCase(vn, name) else std.mem.eql(u8, vn, name)) {
                return v.val;
            }
        }
        return null;
    }

    pub fn set(self: *ScriptEnv, name: []const u8, val: ScriptValue) void {
        for (&self.vars) |*v| {
            if (!v.in_use) continue;
            const vn = v.name[0..v.name_len];
            if (if (self.case_insensitive) utf16.eqlAsciiIgnoreCase(vn, name) else std.mem.eql(u8, vn, name)) {
                v.val = val;
                return;
            }
        }
        for (&self.vars) |*v| {
            if (!v.in_use) {
                v.in_use = true;
                const n = @min(name.len, v.name.len);
                @memcpy(v.name[0..n], name[0..n]);
                v.name_len = @intCast(n);
                v.val = val;
                return;
            }
        }
    }
};

const ExprParser = struct {
    src: []const u8,
    pos: usize = 0,
    env: ?*ScriptEnv = null,
    vb_mode: bool = false,
    had_error: bool = false,

    fn skipWs(self: *ExprParser) void {
        while (self.pos < self.src.len and isXmlSpace(self.src[self.pos])) : (self.pos += 1) {}
    }

    fn startsWithWord(self: *ExprParser, kw: []const u8) bool {
        if (self.pos + kw.len > self.src.len) return false;
        const cand = self.src[self.pos .. self.pos + kw.len];
        const ok = if (self.vb_mode) utf16.eqlAsciiIgnoreCase(cand, kw) else std.mem.eql(u8, cand, kw);
        if (!ok) return false;
        if (self.pos + kw.len < self.src.len) {
            const nxt = self.src[self.pos + kw.len];
            if (std.ascii.isAlphanumeric(nxt) or nxt == '_') return false;
        }
        return true;
    }

    fn parseOr(self: *ExprParser) ScriptValue {
        var left = self.parseAnd();
        while (true) {
            self.skipWs();
            if (std.mem.startsWith(u8, self.src[self.pos..], "||")) {
                self.pos += 2;
                const right = self.parseAnd();
                left = ScriptValue.fromBool(left.asBool() or right.asBool());
            } else if (self.vb_mode and self.startsWithWord("or")) {
                self.pos += 2;
                const right = self.parseAnd();
                left = ScriptValue.fromBool(left.asBool() or right.asBool());
            } else break;
        }
        return left;
    }

    fn parseAnd(self: *ExprParser) ScriptValue {
        var left = self.parseEquality();
        while (true) {
            self.skipWs();
            if (std.mem.startsWith(u8, self.src[self.pos..], "&&")) {
                self.pos += 2;
                const right = self.parseEquality();
                left = ScriptValue.fromBool(left.asBool() and right.asBool());
            } else if (self.vb_mode and self.startsWithWord("and")) {
                self.pos += 3;
                const right = self.parseEquality();
                left = ScriptValue.fromBool(left.asBool() and right.asBool());
            } else break;
        }
        return left;
    }

    fn valuesEqual(a: ScriptValue, b: ScriptValue) bool {
        if (a.kind == .string and b.kind == .string) {
            return std.mem.eql(u8, a.slice(), b.slice());
        }
        if (a.kind == .boolean and b.kind == .boolean) {
            return a.flag == b.flag;
        }
        return a.asNumber() == b.asNumber();
    }

    fn parseEquality(self: *ExprParser) ScriptValue {
        var left = self.parseRelational();
        while (true) {
            self.skipWs();
            if (std.mem.startsWith(u8, self.src[self.pos..], "===")) {
                self.pos += 3;
                const right = self.parseRelational();
                left = ScriptValue.fromBool(left.kind == right.kind and valuesEqual(left, right));
            } else if (std.mem.startsWith(u8, self.src[self.pos..], "!==")) {
                self.pos += 3;
                const right = self.parseRelational();
                left = ScriptValue.fromBool(left.kind != right.kind or !valuesEqual(left, right));
            } else if (std.mem.startsWith(u8, self.src[self.pos..], "==")) {
                self.pos += 2;
                const right = self.parseRelational();
                left = ScriptValue.fromBool(valuesEqual(left, right));
            } else if (std.mem.startsWith(u8, self.src[self.pos..], "!=") or std.mem.startsWith(u8, self.src[self.pos..], "<>")) {
                self.pos += 2;
                const right = self.parseRelational();
                left = ScriptValue.fromBool(!valuesEqual(left, right));
            } else if (self.vb_mode and self.pos < self.src.len and self.src[self.pos] == '=') {
                self.pos += 1;
                const right = self.parseRelational();
                left = ScriptValue.fromBool(valuesEqual(left, right));
            } else break;
        }
        return left;
    }

    fn parseRelational(self: *ExprParser) ScriptValue {
        var left = self.parseAdditive();
        while (true) {
            self.skipWs();
            if (std.mem.startsWith(u8, self.src[self.pos..], "<=")) {
                self.pos += 2;
                const right = self.parseAdditive();
                left = ScriptValue.fromBool(left.asNumber() <= right.asNumber());
            } else if (std.mem.startsWith(u8, self.src[self.pos..], ">=")) {
                self.pos += 2;
                const right = self.parseAdditive();
                left = ScriptValue.fromBool(left.asNumber() >= right.asNumber());
            } else if (self.pos < self.src.len and self.src[self.pos] == '<' and
                (self.pos + 1 >= self.src.len or self.src[self.pos + 1] != '>'))
            {
                self.pos += 1;
                const right = self.parseAdditive();
                left = ScriptValue.fromBool(left.asNumber() < right.asNumber());
            } else if (self.pos < self.src.len and self.src[self.pos] == '>') {
                self.pos += 1;
                const right = self.parseAdditive();
                left = ScriptValue.fromBool(left.asNumber() > right.asNumber());
            } else break;
        }
        return left;
    }

    fn formatVal(v: *const ScriptValue, buf: []u8) []const u8 {
        return switch (v.kind) {
            .string => v.slice(),
            .boolean => if (v.flag) "true" else "false",
            .number => blk: {
                const as_i: i64 = @intFromFloat(v.num);
                if (@as(f64, @floatFromInt(as_i)) == v.num) {
                    break :blk std.fmt.bufPrint(buf, "{d}", .{as_i}) catch "0";
                }
                break :blk std.fmt.bufPrint(buf, "{d}", .{v.num}) catch "0";
            },
            .empty => "",
        };
    }

    fn concatVals(a: *const ScriptValue, b: *const ScriptValue) ScriptValue {
        var abuf: [64]u8 = undefined;
        var bbuf: [64]u8 = undefined;
        const as = formatVal(a, &abuf);
        const bs = formatVal(b, &bbuf);
        var combined: [256]u8 = undefined;
        const n1 = @min(as.len, combined.len);
        @memcpy(combined[0..n1], as[0..n1]);
        const n2 = @min(bs.len, combined.len - n1);
        @memcpy(combined[n1 .. n1 + n2], bs[0..n2]);
        return ScriptValue.fromString(combined[0 .. n1 + n2]);
    }

    fn parseAdditive(self: *ExprParser) ScriptValue {
        var left = self.parseMultiplicative();
        while (true) {
            self.skipWs();
            if (self.pos < self.src.len and self.src[self.pos] == '+') {
                self.pos += 1;
                const right = self.parseMultiplicative();
                if (left.kind == .string or right.kind == .string) {
                    left = concatVals(&left, &right);
                } else {
                    left = ScriptValue.fromNumber(left.asNumber() + right.asNumber());
                }
            } else if (self.pos < self.src.len and self.src[self.pos] == '&' and
                (self.pos + 1 >= self.src.len or self.src[self.pos + 1] != '&'))
            {
                self.pos += 1;
                const right = self.parseMultiplicative();
                left = concatVals(&left, &right);
            } else if (self.pos < self.src.len and self.src[self.pos] == '-') {
                self.pos += 1;
                const right = self.parseMultiplicative();
                left = ScriptValue.fromNumber(left.asNumber() - right.asNumber());
            } else break;
        }
        return left;
    }

    fn parseMultiplicative(self: *ExprParser) ScriptValue {
        var left = self.parseUnary();
        while (true) {
            self.skipWs();
            if (self.pos < self.src.len and self.src[self.pos] == '*') {
                self.pos += 1;
                const right = self.parseUnary();
                left = ScriptValue.fromNumber(left.asNumber() * right.asNumber());
            } else if (self.pos < self.src.len and self.src[self.pos] == '/') {
                self.pos += 1;
                const right = self.parseUnary();
                const rv = right.asNumber();
                left = ScriptValue.fromNumber(if (rv == 0.0) 0.0 else left.asNumber() / rv);
            } else if (self.pos < self.src.len and self.src[self.pos] == '%') {
                self.pos += 1;
                const right = self.parseUnary();
                const rv = right.asNumber();
                left = ScriptValue.fromNumber(if (rv == 0.0) 0.0 else @mod(left.asNumber(), rv));
            } else break;
        }
        return left;
    }

    fn parseUnary(self: *ExprParser) ScriptValue {
        self.skipWs();
        if (self.pos < self.src.len and self.src[self.pos] == '-') {
            self.pos += 1;
            return ScriptValue.fromNumber(-self.parseUnary().asNumber());
        }
        if (self.pos < self.src.len and self.src[self.pos] == '+') {
            self.pos += 1;
            return ScriptValue.fromNumber(self.parseUnary().asNumber());
        }
        if (self.pos < self.src.len and self.src[self.pos] == '!') {
            self.pos += 1;
            return ScriptValue.fromBool(!self.parseUnary().asBool());
        }
        if (self.vb_mode and self.startsWithWord("not")) {
            self.pos += 3;
            return ScriptValue.fromBool(!self.parseUnary().asBool());
        }
        return self.parsePrimary();
    }

    fn parsePrimary(self: *ExprParser) ScriptValue {
        self.skipWs();
        if (self.pos >= self.src.len) {
            self.had_error = true;
            return .{};
        }
        const c = self.src[self.pos];
        if (c == '(') {
            self.pos += 1;
            const v = self.parseOr();
            self.skipWs();
            if (self.pos < self.src.len and self.src[self.pos] == ')') self.pos += 1;
            return v;
        }
        if (c == '"' or c == '\'') {
            const q = c;
            self.pos += 1;
            var sbuf: [256]u8 = undefined;
            var slen: usize = 0;
            while (self.pos < self.src.len and self.src[self.pos] != q) {
                if (self.src[self.pos] == '\\' and !self.vb_mode and self.pos + 1 < self.src.len) {
                    self.pos += 1;
                }
                if (slen < sbuf.len) {
                    sbuf[slen] = self.src[self.pos];
                    slen += 1;
                }
                self.pos += 1;
            }
            if (self.pos < self.src.len) self.pos += 1;
            return ScriptValue.fromString(sbuf[0..slen]);
        }
        if (std.ascii.isDigit(c) or c == '.') {
            const start = self.pos;
            while (self.pos < self.src.len and (std.ascii.isDigit(self.src[self.pos]) or self.src[self.pos] == '.')) : (self.pos += 1) {}
            const num = std.fmt.parseFloat(f64, self.src[start..self.pos]) catch 0.0;
            return ScriptValue.fromNumber(num);
        }
        if (std.ascii.isAlphabetic(c) or c == '_') {
            const start = self.pos;
            while (self.pos < self.src.len and (std.ascii.isAlphanumeric(self.src[self.pos]) or self.src[self.pos] == '_')) : (self.pos += 1) {}
            const ident = self.src[start..self.pos];
            if (utf16.eqlAsciiIgnoreCase(ident, "true")) return ScriptValue.fromBool(true);
            if (utf16.eqlAsciiIgnoreCase(ident, "false")) return ScriptValue.fromBool(false);
            if (utf16.eqlAsciiIgnoreCase(ident, "null") or utf16.eqlAsciiIgnoreCase(ident, "undefined") or utf16.eqlAsciiIgnoreCase(ident, "nothing")) return .{};
            if (self.env) |env| {
                if (env.get(ident)) |val| return val;
            }
            return .{};
        }
        self.had_error = true;
        return .{};
    }
};

/// From-scratch expression & assignment statement evaluator for JScript and VBScript.
pub fn evalScriptText(src: []const u8, env: ?*ScriptEnv, vb_mode: bool) ScriptValue {
    var last = ScriptValue{};
    var iter = std.mem.splitAny(u8, src, ";\n");
    while (iter.next()) |raw_stmt| {
        var stmt = std.mem.trim(u8, raw_stmt, " \t\r");
        if (stmt.len == 0) continue;
        if (!vb_mode and std.mem.startsWith(u8, stmt, "//")) continue;
        if (vb_mode and stmt[0] == '\'') continue;

        // Strip leading `var `, `let `, `const `, or VB `dim ` / `set `
        var is_decl = false;
        if (!vb_mode) {
            if (std.mem.startsWith(u8, stmt, "var ")) {
                stmt = std.mem.trim(u8, stmt[4..], " \t");
                is_decl = true;
            } else if (std.mem.startsWith(u8, stmt, "let ")) {
                stmt = std.mem.trim(u8, stmt[4..], " \t");
                is_decl = true;
            } else if (std.mem.startsWith(u8, stmt, "const ")) {
                stmt = std.mem.trim(u8, stmt[6..], " \t");
                is_decl = true;
            }
        } else {
            if (stmt.len >= 4 and utf16.eqlAsciiIgnoreCase(stmt[0..4], "dim ")) {
                stmt = std.mem.trim(u8, stmt[4..], " \t");
                is_decl = true;
            } else if (stmt.len >= 4 and utf16.eqlAsciiIgnoreCase(stmt[0..4], "set ")) {
                stmt = std.mem.trim(u8, stmt[4..], " \t");
                is_decl = true;
            }
        }

        // Check for simple assignment `ident = expr` (not `==`, `!=`, `<=`, `>=`)
        var assigned = false;
        if (std.mem.indexOfScalar(u8, stmt, '=')) |eq| {
            const prev_ok = (eq > 0 and stmt[eq - 1] != '!' and stmt[eq - 1] != '<' and stmt[eq - 1] != '>' and stmt[eq - 1] != '=');
            const next_ok = (eq + 1 < stmt.len and stmt[eq + 1] != '=');
            if (prev_ok and next_ok) {
                const lhs = std.mem.trim(u8, stmt[0..eq], " \t");
                var valid_ident = lhs.len > 0 and (std.ascii.isAlphabetic(lhs[0]) or lhs[0] == '_');
                for (lhs) |ch| {
                    if (!std.ascii.isAlphanumeric(ch) and ch != '_') valid_ident = false;
                }
                if (valid_ident and (is_decl or !vb_mode or env != null)) {
                    // For VBScript without `dim`/`set`, distinguish `a = 5` (assignment if in statement context when LHS is identifier & no parens)
                    const rhs = std.mem.trim(u8, stmt[eq + 1 ..], " \t");
                    var p = ExprParser{ .src = rhs, .env = env, .vb_mode = vb_mode };
                    last = p.parseOr();
                    if (env) |e| e.set(lhs, last);
                    assigned = true;
                }
            }
        }
        if (!assigned) {
            if (is_decl and env != null) {
                env.?.set(stmt, .{});
            } else {
                var p = ExprParser{ .src = stmt, .env = env, .vb_mode = vb_mode };
                last = p.parseOr();
            }
        }
    }
    return last;
}

// --- IActiveScript & IActiveScriptParse COM Vtables ---

pub const ScriptState = enum(u32) {
    Uninitialized = 0,
    Started = 1,
    Connected = 2,
    Disconnected = 3,
    Closed = 4,
    Initialized = 5,
};

pub const MiniVariant = extern struct {
    vt: u16 = 0, // VT_EMPTY=0, VT_I4=3, VT_R8=5, VT_BSTR=8, VT_BOOL=11
    res1: u16 = 0,
    res2: u16 = 0,
    res3: u16 = 0,
    data: extern union {
        i4: i32,
        r8: f64,
        bstr: ?[*]u16,
        bool_val: i16,
        raw: u64,
    } = .{ .raw = 0 },
};

pub const IActiveScriptVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetScriptSite: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetScriptSite: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    SetScriptState: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetScriptState: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    Close: *const fn (*anyopaque) callconv(win_cc) i32,
    AddNamedItem: *const fn (*anyopaque, ?[*:0]const u16, u32) callconv(win_cc) i32,
    AddTypeLib: *const fn (*anyopaque, ?*const Guid, u32, u32, u32) callconv(win_cc) i32,
    GetScriptDispatch: *const fn (*anyopaque, ?[*:0]const u16, ?*?*anyopaque) callconv(win_cc) i32,
    GetCurrentScriptThreadID: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetScriptThreadID: *const fn (*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    GetScriptThreadState: *const fn (*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    InterruptScriptThread: *const fn (*anyopaque, u32, ?*const anyopaque, u32) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
};

pub const IActiveScriptParseVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    InitNew: *const fn (*anyopaque) callconv(win_cc) i32,
    AddScriptlet: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16, usize, u32, u32, ?*?[*]u16, ?*anyopaque) callconv(win_cc) i32,
    ParseScriptText: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?*anyopaque, ?[*:0]const u16, usize, u32, u32, ?*MiniVariant, ?*anyopaque) callconv(win_cc) i32,
};

pub const ActiveScriptEngine = struct {
    script_obj: ComObject = .{ .lpVtbl = &g_active_script_vtbl },
    parse_obj: ComObject = .{ .lpVtbl = &g_active_script_parse_vtbl },
    ref_count: u32 = 0,
    in_use: u32 = 0,
    vb_mode: bool = false,
    state: u32 = @intFromEnum(ScriptState.Uninitialized),
    site: ?*anyopaque = null,
    env: ScriptEnv = .{},
};

var g_script_lock = SpinLock{};
var g_script_pool: [8]ActiveScriptEngine = @splat(.{});

fn engineFromScript(raw: *anyopaque) *ActiveScriptEngine {
    const obj: *ComObject = @ptrCast(@alignCast(raw));
    return @alignCast(@fieldParentPtr("script_obj", obj));
}

fn engineFromParse(raw: *anyopaque) *ActiveScriptEngine {
    const obj: *ComObject = @ptrCast(@alignCast(raw));
    return @alignCast(@fieldParentPtr("parse_obj", obj));
}

fn activeScriptEngineQI(eng: *ActiveScriptEngine, riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IActiveScript)) {
        eng.ref_count += 1;
        ppv.* = &eng.script_obj;
        return S_OK;
    }
    if (id.eql(IID_IActiveScriptParse32) or id.eql(IID_IActiveScriptParse64)) {
        eng.ref_count += 1;
        ppv.* = &eng.parse_obj;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn activeScriptReleaseImpl(eng: *ActiveScriptEngine) u32 {
    if (eng.ref_count > 1) {
        eng.ref_count -= 1;
        return eng.ref_count;
    }
    eng.ref_count = 0;
    eng.in_use = 0;
    eng.site = null;
    return 0;
}

fn asQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    return activeScriptEngineQI(engineFromScript(raw), riid, ppv);
}
fn asAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const e = engineFromScript(raw);
    e.ref_count += 1;
    return e.ref_count;
}
fn asRelease(raw: *anyopaque) callconv(win_cc) u32 {
    return activeScriptReleaseImpl(engineFromScript(raw));
}
fn asSetScriptSite(raw: *anyopaque, site: ?*anyopaque) callconv(win_cc) i32 {
    const e = engineFromScript(raw);
    e.site = site;
    if (e.state == @intFromEnum(ScriptState.Uninitialized)) {
        e.state = @intFromEnum(ScriptState.Initialized);
    }
    return S_OK;
}
fn asGetScriptSite(raw: *anyopaque, _: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const e = engineFromScript(raw);
    const out = ppv orelse return E_POINTER;
    out.* = e.site;
    return if (e.site != null) S_OK else E_FAIL;
}
fn asSetScriptState(raw: *anyopaque, st: u32) callconv(win_cc) i32 {
    const e = engineFromScript(raw);
    e.state = st;
    return S_OK;
}
fn asGetScriptState(raw: *anyopaque, pst: ?*u32) callconv(win_cc) i32 {
    const e = engineFromScript(raw);
    const out = pst orelse return E_POINTER;
    out.* = e.state;
    return S_OK;
}
fn asClose(raw: *anyopaque) callconv(win_cc) i32 {
    const e = engineFromScript(raw);
    e.state = @intFromEnum(ScriptState.Closed);
    e.site = null;
    return S_OK;
}
fn asAddNamedItem(_: *anyopaque, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn asAddTypeLib(_: *anyopaque, _: ?*const Guid, _: u32, _: u32, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn asGetScriptDispatch(_: *anyopaque, _: ?[*:0]const u16, ppdisp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppdisp) |p| p.* = null;
    return E_NOTIMPL;
}
fn asGetCurrentThreadID(_: *anyopaque, pid: ?*u32) callconv(win_cc) i32 {
    if (pid) |p| p.* = 1;
    return S_OK;
}
fn asGetThreadID(_: *anyopaque, _: u32, pid: ?*u32) callconv(win_cc) i32 {
    if (pid) |p| p.* = 1;
    return S_OK;
}
fn asGetThreadState(_: *anyopaque, _: u32, pst: ?*u32) callconv(win_cc) i32 {
    if (pst) |p| p.* = 0; // SCRIPTTHREADSTATE_NOTINSCRIPT
    return S_OK;
}
fn asInterrupt(_: *anyopaque, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn asClone(_: *anyopaque, pp: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp) |p| p.* = null;
    return E_NOTIMPL;
}

const g_active_script_vtbl = IActiveScriptVtbl{
    .QueryInterface = asQI,
    .AddRef = asAddRef,
    .Release = asRelease,
    .SetScriptSite = asSetScriptSite,
    .GetScriptSite = asGetScriptSite,
    .SetScriptState = asSetScriptState,
    .GetScriptState = asGetScriptState,
    .Close = asClose,
    .AddNamedItem = asAddNamedItem,
    .AddTypeLib = asAddTypeLib,
    .GetScriptDispatch = asGetScriptDispatch,
    .GetCurrentScriptThreadID = asGetCurrentThreadID,
    .GetScriptThreadID = asGetThreadID,
    .GetScriptThreadState = asGetThreadState,
    .InterruptScriptThread = asInterrupt,
    .Clone = asClone,
};

fn aspQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    return activeScriptEngineQI(engineFromParse(raw), riid, ppv);
}
fn aspAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const e = engineFromParse(raw);
    e.ref_count += 1;
    return e.ref_count;
}
fn aspRelease(raw: *anyopaque) callconv(win_cc) u32 {
    return activeScriptReleaseImpl(engineFromParse(raw));
}
fn aspInitNew(raw: *anyopaque) callconv(win_cc) i32 {
    const e = engineFromParse(raw);
    e.env = .{ .case_insensitive = e.vb_mode };
    e.state = @intFromEnum(ScriptState.Initialized);
    return S_OK;
}
fn aspAddScriptlet(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: usize, _: u32, _: u32, pbstrName: ?*?[*]u16, _: ?*anyopaque) callconv(win_cc) i32 {
    if (pbstrName) |p| p.* = allocBstrFromUtf8("scriptlet");
    return S_OK;
}
fn aspParseScriptText(
    raw: *anyopaque,
    code_w: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    _: ?[*:0]const u16,
    _: usize,
    _: u32,
    _: u32,
    pvarResult: ?*MiniVariant,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    const e = engineFromParse(raw);
    var code_buf: [2048]u8 = undefined;
    const cn = encodeUtf16ToUtf8(utf16Slice(code_w), &code_buf);
    const val = evalScriptText(code_buf[0..cn], &e.env, e.vb_mode);
    if (pvarResult) |res| {
        res.* = .{};
        switch (val.kind) {
            .empty => res.vt = 0,
            .number => {
                const as_i: i32 = @intFromFloat(@max(@min(val.num, 2147483647.0), -2147483648.0));
                if (@as(f64, @floatFromInt(as_i)) == val.num) {
                    res.vt = 3; // VT_I4
                    res.data = .{ .i4 = as_i };
                } else {
                    res.vt = 5; // VT_R8
                    res.data = .{ .r8 = val.num };
                }
            },
            .boolean => {
                res.vt = 11; // VT_BOOL
                res.data = .{ .bool_val = if (val.flag) -1 else 0 };
            },
            .string => {
                res.vt = 8; // VT_BSTR
                res.data = .{ .bstr = allocBstrFromUtf8(val.slice()) };
            },
        }
    }
    return S_OK;
}

const g_active_script_parse_vtbl = IActiveScriptParseVtbl{
    .QueryInterface = aspQI,
    .AddRef = aspAddRef,
    .Release = aspRelease,
    .InitNew = aspInitNew,
    .AddScriptlet = aspAddScriptlet,
    .ParseScriptText = aspParseScriptText,
};

fn createScriptEngine(vb_mode: bool, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    g_script_lock.lock();
    defer g_script_lock.unlock();
    for (&g_script_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{
                .vb_mode = vb_mode,
                .in_use = 1,
                .env = .{ .case_insensitive = vb_mode },
            };
            const hr = activeScriptEngineQI(slot, riid, ppv);
            if (hr != S_OK) slot.in_use = 0;
            return hr;
        }
    }
    return E_OUTOFMEMORY;
}

fn jscriptFactoryCreate(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    return createScriptEngine(false, outer, riid, ppv);
}

fn vbscriptFactoryCreate(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    return createScriptEngine(true, outer, riid, ppv);
}

const g_jscript_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = jscriptFactoryCreate,
    .LockServer = com_base.staticLockServer,
};
pub var g_jscript_factory = ComObject{ .lpVtbl = &g_jscript_factory_vtbl };

const g_vbscript_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = vbscriptFactoryCreate,
    .LockServer = com_base.staticLockServer,
};
pub var g_vbscript_factory = ComObject{ .lpVtbl = &g_vbscript_factory_vtbl };

// --- scrrun: Scripting.Dictionary & Scripting.FileSystemObject ---

const DictEntry = extern struct {
    in_use: bool = false,
    key_len: u16 = 0,
    key: [64]u8 = @splat(0),
    val_len: u16 = 0,
    val: [128]u8 = @splat(0),
};

pub const IDictionaryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetTypeInfoCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetTypeInfo: *const fn (*anyopaque, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetIDsOfNames: *const fn (*anyopaque, ?*const Guid, ?*?[*:0]const u16, u32, u32, ?*i32) callconv(win_cc) i32,
    Invoke: *const fn (*anyopaque, i32, ?*const Guid, u32, u16, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    Add: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    Exists: *const fn (*anyopaque, ?[*:0]const u16, ?*i16) callconv(win_cc) i32,
    GetItem: *const fn (*anyopaque, ?[*:0]const u16, ?*?[*]u16) callconv(win_cc) i32,
    GetCount: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    Remove: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    RemoveAll: *const fn (*anyopaque) callconv(win_cc) i32,
    PutCompareMode: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetCompareMode: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
};

pub const ScriptingDictionary = extern struct {
    lpVtbl: *const IDictionaryVtbl = &g_dict_vtbl,
    ref_count: u32 = 0,
    in_use: u32 = 0,
    compare_mode: i32 = 0, // 0=BinaryCompare, 1=TextCompare
    count: i32 = 0,
    entries: [32]DictEntry = @splat(.{}),
};

var g_dict_pool: [8]ScriptingDictionary = @splat(.{});

fn dictFindIndex(self: *const ScriptingDictionary, key: []const u8) ?usize {
    for (&self.entries, 0..) |*e, idx| {
        if (!e.in_use) continue;
        const ek = e.key[0..e.key_len];
        const eq = if (self.compare_mode != 0) utf16.eqlAsciiIgnoreCase(ek, key) else std.mem.eql(u8, ek, key);
        if (eq) return idx;
    }
    return null;
}

fn dictQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDispatch) or id.eql(IID_IDictionary)) {
        _ = dictAddRef(raw);
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn dictAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *ScriptingDictionary = @ptrCast(@alignCast(raw));
    self.ref_count += 1;
    return self.ref_count;
}

fn dictRelease(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *ScriptingDictionary = @ptrCast(@alignCast(raw));
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

fn dictAdd(raw: *anyopaque, key_w: ?[*:0]const u16, val_w: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *ScriptingDictionary = @ptrCast(@alignCast(raw));
    var kbuf: [64]u8 = undefined;
    const kn = encodeUtf16ToUtf8(utf16Slice(key_w), &kbuf);
    if (dictFindIndex(self, kbuf[0..kn]) != null) return E_INVALIDARG;
    for (&self.entries) |*e| {
        if (!e.in_use) {
            e.in_use = true;
            @memcpy(e.key[0..kn], kbuf[0..kn]);
            e.key_len = @intCast(kn);
            e.val_len = @intCast(encodeUtf16ToUtf8(utf16Slice(val_w), &e.val));
            self.count += 1;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

fn dictExists(raw: *anyopaque, key_w: ?[*:0]const u16, pExists: ?*i16) callconv(win_cc) i32 {
    const self: *ScriptingDictionary = @ptrCast(@alignCast(raw));
    const out = pExists orelse return E_INVALIDARG;
    var kbuf: [64]u8 = undefined;
    const kn = encodeUtf16ToUtf8(utf16Slice(key_w), &kbuf);
    out.* = if (dictFindIndex(self, kbuf[0..kn]) != null) -1 else 0;
    return S_OK;
}

fn dictGetItem(raw: *anyopaque, key_w: ?[*:0]const u16, pVal: ?*?[*]u16) callconv(win_cc) i32 {
    const self: *ScriptingDictionary = @ptrCast(@alignCast(raw));
    const out = pVal orelse return E_INVALIDARG;
    var kbuf: [64]u8 = undefined;
    const kn = encodeUtf16ToUtf8(utf16Slice(key_w), &kbuf);
    if (dictFindIndex(self, kbuf[0..kn])) |idx| {
        const e = &self.entries[idx];
        out.* = allocBstrFromUtf8(e.val[0..e.val_len]);
        return S_OK;
    }
    out.* = null;
    return S_FALSE;
}

fn dictGetCount(raw: *anyopaque, pCount: ?*i32) callconv(win_cc) i32 {
    const self: *ScriptingDictionary = @ptrCast(@alignCast(raw));
    const out = pCount orelse return E_INVALIDARG;
    out.* = self.count;
    return S_OK;
}

fn dictRemove(raw: *anyopaque, key_w: ?[*:0]const u16) callconv(win_cc) i32 {
    const self: *ScriptingDictionary = @ptrCast(@alignCast(raw));
    var kbuf: [64]u8 = undefined;
    const kn = encodeUtf16ToUtf8(utf16Slice(key_w), &kbuf);
    const idx = dictFindIndex(self, kbuf[0..kn]) orelse return E_INVALIDARG;
    self.entries[idx].in_use = false;
    self.count -= 1;
    return S_OK;
}

fn dictRemoveAll(raw: *anyopaque) callconv(win_cc) i32 {
    const self: *ScriptingDictionary = @ptrCast(@alignCast(raw));
    for (&self.entries) |*e| e.in_use = false;
    self.count = 0;
    return S_OK;
}

fn dictPutCompareMode(raw: *anyopaque, mode: i32) callconv(win_cc) i32 {
    const self: *ScriptingDictionary = @ptrCast(@alignCast(raw));
    if (self.count > 0) return E_INVALIDARG;
    self.compare_mode = mode;
    return S_OK;
}

fn dictGetCompareMode(raw: *anyopaque, pMode: ?*i32) callconv(win_cc) i32 {
    const self: *ScriptingDictionary = @ptrCast(@alignCast(raw));
    const out = pMode orelse return E_INVALIDARG;
    out.* = self.compare_mode;
    return S_OK;
}

pub const g_dict_vtbl = IDictionaryVtbl{
    .QueryInterface = dictQI,
    .AddRef = dictAddRef,
    .Release = dictRelease,
    .GetTypeInfoCount = stubGetTypeInfoCount,
    .GetTypeInfo = stubGetTypeInfo,
    .GetIDsOfNames = stubGetIDsOfNames,
    .Invoke = stubInvoke,
    .Add = dictAdd,
    .Exists = dictExists,
    .GetItem = dictGetItem,
    .GetCount = dictGetCount,
    .Remove = dictRemove,
    .RemoveAll = dictRemoveAll,
    .PutCompareMode = dictPutCompareMode,
    .GetCompareMode = dictGetCompareMode,
};

// FileSystemObject path helpers
pub const IFileSystemVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetTypeInfoCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetTypeInfo: *const fn (*anyopaque, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetIDsOfNames: *const fn (*anyopaque, ?*const Guid, ?*?[*:0]const u16, u32, u32, ?*i32) callconv(win_cc) i32,
    Invoke: *const fn (*anyopaque, i32, ?*const Guid, u32, u16, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    BuildPath: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?*?[*]u16) callconv(win_cc) i32,
    GetFileName: *const fn (*anyopaque, ?[*:0]const u16, ?*?[*]u16) callconv(win_cc) i32,
    GetBaseName: *const fn (*anyopaque, ?[*:0]const u16, ?*?[*]u16) callconv(win_cc) i32,
    GetExtensionName: *const fn (*anyopaque, ?[*:0]const u16, ?*?[*]u16) callconv(win_cc) i32,
    GetParentFolderName: *const fn (*anyopaque, ?[*:0]const u16, ?*?[*]u16) callconv(win_cc) i32,
};

fn fsoQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDispatch) or id.eql(IID_IFileSystem3)) {
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn fsoBuildPath(_: *anyopaque, path_w: ?[*:0]const u16, name_w: ?[*:0]const u16, pbstr: ?*?[*]u16) callconv(win_cc) i32 {
    const out = pbstr orelse return E_POINTER;
    var pbuf: [256]u8 = undefined;
    var nbuf: [256]u8 = undefined;
    const p = pbuf[0..encodeUtf16ToUtf8(utf16Slice(path_w), &pbuf)];
    const n = nbuf[0..encodeUtf16ToUtf8(utf16Slice(name_w), &nbuf)];
    var res: [512]u8 = undefined;
    var len: usize = 0;
    @memcpy(res[0..p.len], p);
    len += p.len;
    if (len > 0 and res[len - 1] != '\\' and res[len - 1] != '/' and n.len > 0 and n[0] != '\\' and n[0] != '/') {
        res[len] = '\\';
        len += 1;
    }
    const cn = @min(n.len, res.len - len);
    @memcpy(res[len .. len + cn], n[0..cn]);
    len += cn;
    out.* = allocBstrFromUtf8(res[0..len]);
    return S_OK;
}

fn fsoFileNameSlice(path: []const u8) []const u8 {
    var end = path.len;
    while (end > 0 and (path[end - 1] == '\\' or path[end - 1] == '/')) : (end -= 1) {}
    var start = end;
    while (start > 0 and path[start - 1] != '\\' and path[start - 1] != '/') : (start -= 1) {}
    return path[start..end];
}

fn fsoGetFileName(_: *anyopaque, path_w: ?[*:0]const u16, pbstr: ?*?[*]u16) callconv(win_cc) i32 {
    const out = pbstr orelse return E_POINTER;
    var pbuf: [256]u8 = undefined;
    const p = pbuf[0..encodeUtf16ToUtf8(utf16Slice(path_w), &pbuf)];
    out.* = allocBstrFromUtf8(fsoFileNameSlice(p));
    return S_OK;
}

fn fsoGetBaseName(_: *anyopaque, path_w: ?[*:0]const u16, pbstr: ?*?[*]u16) callconv(win_cc) i32 {
    const out = pbstr orelse return E_POINTER;
    var pbuf: [256]u8 = undefined;
    const p = pbuf[0..encodeUtf16ToUtf8(utf16Slice(path_w), &pbuf)];
    const fname = fsoFileNameSlice(p);
    const dot = std.mem.lastIndexOfScalar(u8, fname, '.') orelse fname.len;
    out.* = allocBstrFromUtf8(fname[0..dot]);
    return S_OK;
}

fn fsoGetExtensionName(_: *anyopaque, path_w: ?[*:0]const u16, pbstr: ?*?[*]u16) callconv(win_cc) i32 {
    const out = pbstr orelse return E_POINTER;
    var pbuf: [256]u8 = undefined;
    const p = pbuf[0..encodeUtf16ToUtf8(utf16Slice(path_w), &pbuf)];
    const fname = fsoFileNameSlice(p);
    if (std.mem.lastIndexOfScalar(u8, fname, '.')) |dot| {
        out.* = allocBstrFromUtf8(fname[dot + 1 ..]);
    } else {
        out.* = allocBstrFromUtf8("");
    }
    return S_OK;
}

fn fsoGetParentFolderName(_: *anyopaque, path_w: ?[*:0]const u16, pbstr: ?*?[*]u16) callconv(win_cc) i32 {
    const out = pbstr orelse return E_POINTER;
    var pbuf: [256]u8 = undefined;
    const p = pbuf[0..encodeUtf16ToUtf8(utf16Slice(path_w), &pbuf)];
    var end = p.len;
    while (end > 0 and (p[end - 1] == '\\' or p[end - 1] == '/')) : (end -= 1) {}
    while (end > 0 and p[end - 1] != '\\' and p[end - 1] != '/') : (end -= 1) {}
    while (end > 1 and (p[end - 1] == '\\' or p[end - 1] == '/')) : (end -= 1) {}
    out.* = allocBstrFromUtf8(p[0..end]);
    return S_OK;
}

pub const g_fso_vtbl = IFileSystemVtbl{
    .QueryInterface = fsoQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .GetTypeInfoCount = stubGetTypeInfoCount,
    .GetTypeInfo = stubGetTypeInfo,
    .GetIDsOfNames = stubGetIDsOfNames,
    .Invoke = stubInvoke,
    .BuildPath = fsoBuildPath,
    .GetFileName = fsoGetFileName,
    .GetBaseName = fsoGetBaseName,
    .GetExtensionName = fsoGetExtensionName,
    .GetParentFolderName = fsoGetParentFolderName,
};
pub var g_fso_instance = ComObject{ .lpVtbl = &g_fso_vtbl };

fn dictFactoryCreate(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    g_script_lock.lock();
    defer g_script_lock.unlock();
    for (&g_dict_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{};
            slot.lpVtbl = &g_dict_vtbl;
            slot.in_use = 1;
            const hr = dictQI(slot, riid, ppv);
            if (hr != S_OK) slot.in_use = 0;
            return hr;
        }
    }
    return E_OUTOFMEMORY;
}

fn fsoFactoryCreate(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    return fsoQI(&g_fso_instance, riid, ppv);
}

const g_dict_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = dictFactoryCreate,
    .LockServer = com_base.staticLockServer,
};
pub var g_dict_factory = ComObject{ .lpVtbl = &g_dict_factory_vtbl };

const g_fso_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = fsoFactoryCreate,
    .LockServer = com_base.staticLockServer,
};
pub var g_fso_factory = ComObject{ .lpVtbl = &g_fso_factory_vtbl };

// Generic lightweight IDispatch singleton server for ScriptControl, WshShell, WshNetwork, HTMLDocument, WebBrowser, etc.
pub const DispatchComVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetTypeInfoCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetTypeInfo: *const fn (*anyopaque, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetIDsOfNames: *const fn (*anyopaque, ?*const Guid, ?*?[*:0]const u16, u32, u32, ?*i32) callconv(win_cc) i32,
    Invoke: *const fn (*anyopaque, i32, ?*const Guid, u32, u16, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
};

fn genericDispQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDispatch) or id.eql(IID_IScriptControl) or
        id.eql(IID_IWshShell3) or id.eql(IID_IHTMLDocument2) or id.eql(IID_IWebBrowser2))
    {
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

pub const g_generic_disp_vtbl = DispatchComVtbl{
    .QueryInterface = genericDispQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .GetTypeInfoCount = stubGetTypeInfoCount,
    .GetTypeInfo = stubGetTypeInfo,
    .GetIDsOfNames = stubGetIDsOfNames,
    .Invoke = stubInvoke,
};
pub var g_generic_disp_obj = ComObject{ .lpVtbl = &g_generic_disp_vtbl };

fn genericDispFactoryCreate(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    return genericDispQI(&g_generic_disp_obj, riid, ppv);
}

const g_generic_disp_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = genericDispFactoryCreate,
    .LockServer = com_base.staticLockServer,
};
pub var g_generic_disp_factory = ComObject{ .lpVtbl = &g_generic_disp_factory_vtbl };

// ============================================================================
// 7. From-Scratch RFC 3986 URI Parser & IUri / IUriBuilder (iertutil)
// ============================================================================

pub const UrlScheme = enum(u32) {
    Invalid = @bitCast(@as(i32, -1)),
    Unknown = 0,
    Ftp = 1,
    Http = 2,
    Gopher = 3,
    Mailto = 4,
    News = 5,
    Nntp = 6,
    Telnet = 7,
    Wais = 8,
    File = 9,
    Mk = 10,
    Https = 11,
    Shell = 12,
    Snews = 13,
    Local = 14,
    Javascript = 15,
    Vbscript = 16,
    About = 17,
    Res = 18,
};

pub const UriHostType = enum(u32) {
    Unknown = 0,
    Dns = 1,
    Ipv4 = 2,
    Ipv6 = 3,
    Idn = 4,
};

pub const UriProperty = enum(u32) {
    AbsoluteUri = 0,
    Authority = 1,
    DisplayUri = 2,
    Domain = 3,
    Extension = 4,
    Fragment = 5,
    Host = 6,
    Password = 7,
    Path = 8,
    PathAndQuery = 9,
    Query = 10,
    RawUri = 11,
    SchemeName = 12,
    UserInfo = 13,
    UserName = 14,
    HostType = 15,
    Port = 16,
    Scheme = 17,
    Zone = 18,
};

pub const IUriVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPropertyBSTR: *const fn (*anyopaque, u32, ?*?[*]u16, u32) callconv(win_cc) i32,
    GetPropertyLength: *const fn (*anyopaque, u32, ?*u32, u32) callconv(win_cc) i32,
    GetPropertyDWORD: *const fn (*anyopaque, u32, ?*u32, u32) callconv(win_cc) i32,
    HasProperty: *const fn (*anyopaque, u32, ?*DllBool) callconv(win_cc) i32,
    GetAbsoluteUri: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetAuthority: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetDisplayUri: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetDomain: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetExtension: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetFragment: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetHost: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetPassword: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetPath: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetPathAndQuery: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetQuery: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetRawUri: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetSchemeName: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetUserInfo: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetUserName: *const fn (*anyopaque, ?*?[*]u16) callconv(win_cc) i32,
    GetHostType: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetPort: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetScheme: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetZone: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetProperties: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    IsEqual: *const fn (*anyopaque, ?*anyopaque, ?*DllBool) callconv(win_cc) i32,
};

pub const ParsedUri = extern struct {
    lpVtbl: *const IUriVtbl = &g_iuri_vtbl,
    ref_count: u32 = 0,
    in_use: u32 = 0,
    scheme_enum: u32 = @intFromEnum(UrlScheme.Unknown),
    host_type: u32 = @intFromEnum(UriHostType.Unknown),
    port: u32 = 0,
    has_port: u32 = 0,
    zone: u32 = 3, // URLZONE_INTERNET
    raw_len: u16 = 0,
    raw: [512]u8 = @splat(0),
    scheme_len: u16 = 0,
    scheme: [32]u8 = @splat(0),
    user_len: u16 = 0,
    user: [64]u8 = @splat(0),
    pass_len: u16 = 0,
    pass: [64]u8 = @splat(0),
    host_len: u16 = 0,
    host: [128]u8 = @splat(0),
    path_len: u16 = 0,
    path: [256]u8 = @splat(0),
    query_len: u16 = 0,
    query: [128]u8 = @splat(0),
    frag_len: u16 = 0,
    frag: [128]u8 = @splat(0),
};

var g_uri_lock = SpinLock{};
var g_uri_pool: [16]ParsedUri = @splat(.{});

fn classifyScheme(s: []const u8) u32 {
    if (utf16.eqlAsciiIgnoreCase(s, "http")) return @intFromEnum(UrlScheme.Http);
    if (utf16.eqlAsciiIgnoreCase(s, "https")) return @intFromEnum(UrlScheme.Https);
    if (utf16.eqlAsciiIgnoreCase(s, "ftp")) return @intFromEnum(UrlScheme.Ftp);
    if (utf16.eqlAsciiIgnoreCase(s, "file")) return @intFromEnum(UrlScheme.File);
    if (utf16.eqlAsciiIgnoreCase(s, "mailto")) return @intFromEnum(UrlScheme.Mailto);
    if (utf16.eqlAsciiIgnoreCase(s, "about")) return @intFromEnum(UrlScheme.About);
    if (utf16.eqlAsciiIgnoreCase(s, "res")) return @intFromEnum(UrlScheme.Res);
    if (utf16.eqlAsciiIgnoreCase(s, "mk")) return @intFromEnum(UrlScheme.Mk);
    if (utf16.eqlAsciiIgnoreCase(s, "javascript")) return @intFromEnum(UrlScheme.Javascript);
    return @intFromEnum(UrlScheme.Unknown);
}

fn defaultPortForScheme(sc: u32) u32 {
    return switch (sc) {
        @intFromEnum(UrlScheme.Http) => 80,
        @intFromEnum(UrlScheme.Https) => 443,
        @intFromEnum(UrlScheme.Ftp) => 21,
        @intFromEnum(UrlScheme.Gopher) => 70,
        @intFromEnum(UrlScheme.Telnet) => 23,
        else => 0,
    };
}

fn classifyHost(h: []const u8) u32 {
    if (h.len == 0) return @intFromEnum(UriHostType.Unknown);
    if (std.mem.indexOfScalar(u8, h, ':') != null) return @intFromEnum(UriHostType.Ipv6);
    var dots: u32 = 0;
    var all_num_dots = true;
    for (h) |c| {
        if (c == '.') {
            dots += 1;
        } else if (!std.ascii.isDigit(c)) {
            all_num_dots = false;
        }
    }
    if (all_num_dots and dots == 3) return @intFromEnum(UriHostType.Ipv4);
    return @intFromEnum(UriHostType.Dns);
}

fn copyInto(dst: []u8, src: []const u8) u16 {
    const n = @min(src.len, dst.len);
    if (n > 0) @memcpy(dst[0..n], src[0..n]);
    return @intCast(n);
}

pub fn parseUriInto(u: *ParsedUri, raw_in: []const u8, extra_frag: []const u8) i32 {
    const trimmed = std.mem.trim(u8, raw_in, " \t\r\n");
    if (trimmed.len == 0) return INET_E_INVALID_URL;

    u.raw_len = copyInto(&u.raw, trimmed);
    var rest = trimmed;

    // Fragment (#...)
    if (std.mem.indexOfScalar(u8, rest, '#')) |hash| {
        u.frag_len = copyInto(&u.frag, rest[hash..]);
        rest = rest[0..hash];
    } else if (extra_frag.len > 0) {
        var fbuf: [128]u8 = undefined;
        var flen: usize = 0;
        if (extra_frag[0] != '#') {
            fbuf[0] = '#';
            flen = 1;
        }
        const cn = @min(extra_frag.len, fbuf.len - flen);
        @memcpy(fbuf[flen .. flen + cn], extra_frag[0..cn]);
        u.frag_len = copyInto(&u.frag, fbuf[0 .. flen + cn]);
    }

    // Query (?...)
    if (std.mem.indexOfScalar(u8, rest, '?')) |qpos| {
        u.query_len = copyInto(&u.query, rest[qpos..]);
        rest = rest[0..qpos];
    }

    // Scheme (scheme:...)
    if (std.mem.indexOfScalar(u8, rest, ':')) |colon| {
        var valid_scheme = colon > 0 and std.ascii.isAlphabetic(rest[0]);
        for (rest[0..colon]) |c| {
            if (!std.ascii.isAlphanumeric(c) and c != '+' and c != '-' and c != '.') valid_scheme = false;
        }
        if (valid_scheme) {
            u.scheme_len = copyInto(&u.scheme, rest[0..colon]);
            for (0..u.scheme_len) |i| u.scheme[i] = std.ascii.toLower(u.scheme[i]);
            u.scheme_enum = classifyScheme(u.scheme[0..u.scheme_len]);
            u.port = defaultPortForScheme(u.scheme_enum);
            u.has_port = if (u.port != 0) 1 else 0;
            u.zone = if (u.scheme_enum == @intFromEnum(UrlScheme.File)) 0 else 3;
            rest = rest[colon + 1 ..];
        }
    }

    // Authority (//userinfo@host:port)
    if (std.mem.startsWith(u8, rest, "//")) {
        rest = rest[2..];
        const slash = std.mem.indexOfScalar(u8, rest, '/') orelse rest.len;
        var auth = rest[0..slash];
        rest = rest[slash..];

        if (std.mem.indexOfScalar(u8, auth, '@')) |at| {
            const ui = auth[0..at];
            auth = auth[at + 1 ..];
            if (std.mem.indexOfScalar(u8, ui, ':')) |c| {
                u.user_len = copyInto(&u.user, ui[0..c]);
                u.pass_len = copyInto(&u.pass, ui[c + 1 ..]);
            } else {
                u.user_len = copyInto(&u.user, ui);
            }
        }

        if (auth.len > 0 and auth[0] == '[') {
            if (std.mem.indexOfScalar(u8, auth, ']')) |rb| {
                u.host_len = copyInto(&u.host, auth[1..rb]);
                if (rb + 2 <= auth.len and auth[rb + 1] == ':') {
                    u.port = std.fmt.parseInt(u32, auth[rb + 2 ..], 10) catch u.port;
                    u.has_port = 1;
                }
            }
        } else if (std.mem.lastIndexOfScalar(u8, auth, ':')) |colon| {
            u.host_len = copyInto(&u.host, auth[0..colon]);
            if (std.fmt.parseInt(u32, auth[colon + 1 ..], 10)) |pnum| {
                u.port = pnum;
                u.has_port = 1;
            } else |_| {}
        } else {
            u.host_len = copyInto(&u.host, auth);
        }
        u.host_type = classifyHost(u.host[0..u.host_len]);
        if (rest.len == 0 and (u.scheme_enum == @intFromEnum(UrlScheme.Http) or u.scheme_enum == @intFromEnum(UrlScheme.Https))) {
            u.path_len = copyInto(&u.path, "/");
        } else {
            u.path_len = copyInto(&u.path, rest);
        }
    } else {
        u.path_len = copyInto(&u.path, rest);
    }

    return S_OK;
}

fn uriPropertySlice(self: *const ParsedUri, prop: u32, scratch: *[512]u8) ?[]const u8 {
    return switch (prop) {
        @intFromEnum(UriProperty.RawUri), @intFromEnum(UriProperty.AbsoluteUri), @intFromEnum(UriProperty.DisplayUri) => self.raw[0..self.raw_len],
        @intFromEnum(UriProperty.SchemeName) => if (self.scheme_len > 0) self.scheme[0..self.scheme_len] else null,
        @intFromEnum(UriProperty.Host), @intFromEnum(UriProperty.Domain), @intFromEnum(UriProperty.Authority) => if (self.host_len > 0) self.host[0..self.host_len] else null,
        @intFromEnum(UriProperty.Path) => if (self.path_len > 0) self.path[0..self.path_len] else null,
        @intFromEnum(UriProperty.Query) => if (self.query_len > 0) self.query[0..self.query_len] else null,
        @intFromEnum(UriProperty.Fragment) => if (self.frag_len > 0) self.frag[0..self.frag_len] else null,
        @intFromEnum(UriProperty.UserName) => if (self.user_len > 0) self.user[0..self.user_len] else null,
        @intFromEnum(UriProperty.Password) => if (self.pass_len > 0) self.pass[0..self.pass_len] else null,
        @intFromEnum(UriProperty.UserInfo) => blk: {
            if (self.user_len == 0) break :blk null;
            var len: usize = 0;
            @memcpy(scratch[0..self.user_len], self.user[0..self.user_len]);
            len += self.user_len;
            if (self.pass_len > 0 and len + 1 + self.pass_len <= scratch.len) {
                scratch[len] = ':';
                len += 1;
                @memcpy(scratch[len .. len + self.pass_len], self.pass[0..self.pass_len]);
                len += self.pass_len;
            }
            break :blk scratch[0..len];
        },
        @intFromEnum(UriProperty.PathAndQuery) => blk: {
            var len: usize = 0;
            const pn = @min(self.path_len, scratch.len);
            @memcpy(scratch[0..pn], self.path[0..pn]);
            len += pn;
            const qn = @min(self.query_len, scratch.len - len);
            @memcpy(scratch[len .. len + qn], self.query[0..qn]);
            len += qn;
            break :blk if (len > 0) scratch[0..len] else null;
        },
        @intFromEnum(UriProperty.Extension) => blk: {
            const p = self.path[0..self.path_len];
            const fname = fsoFileNameSlice(p);
            if (std.mem.lastIndexOfScalar(u8, fname, '.')) |dot| {
                break :blk fname[dot..];
            }
            break :blk null;
        },
        else => null,
    };
}

fn uriQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IUri)) {
        _ = uriAddRef(raw);
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn uriAddRef(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *ParsedUri = @ptrCast(@alignCast(raw));
    self.ref_count += 1;
    return self.ref_count;
}

fn uriRelease(raw: *anyopaque) callconv(win_cc) u32 {
    const self: *ParsedUri = @ptrCast(@alignCast(raw));
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

fn uriGetPropBstr(raw: *anyopaque, prop: u32, pbstr: ?*?[*]u16, _: u32) callconv(win_cc) i32 {
    const self: *ParsedUri = @ptrCast(@alignCast(raw));
    const out = pbstr orelse return E_POINTER;
    var scratch: [512]u8 = undefined;
    if (uriPropertySlice(self, prop, &scratch)) |s| {
        out.* = allocBstrFromUtf8(s);
        return S_OK;
    }
    out.* = allocBstrFromUtf8("");
    return S_FALSE;
}

fn uriGetPropLen(raw: *anyopaque, prop: u32, pLen: ?*u32, _: u32) callconv(win_cc) i32 {
    const self: *ParsedUri = @ptrCast(@alignCast(raw));
    const out = pLen orelse return E_POINTER;
    var scratch: [512]u8 = undefined;
    if (uriPropertySlice(self, prop, &scratch)) |s| {
        out.* = @intCast(s.len);
        return S_OK;
    }
    out.* = 0;
    return S_FALSE;
}

fn uriGetPropDword(raw: *anyopaque, prop: u32, pVal: ?*u32, _: u32) callconv(win_cc) i32 {
    const self: *ParsedUri = @ptrCast(@alignCast(raw));
    const out = pVal orelse return E_POINTER;
    switch (prop) {
        @intFromEnum(UriProperty.HostType) => {
            out.* = self.host_type;
            return S_OK;
        },
        @intFromEnum(UriProperty.Port) => {
            out.* = self.port;
            return if (self.has_port != 0) S_OK else S_FALSE;
        },
        @intFromEnum(UriProperty.Scheme) => {
            out.* = self.scheme_enum;
            return S_OK;
        },
        @intFromEnum(UriProperty.Zone) => {
            out.* = self.zone;
            return S_OK;
        },
        else => {
            out.* = 0;
            return E_INVALIDARG;
        },
    }
}

fn uriHasProp(raw: *anyopaque, prop: u32, pHas: ?*DllBool) callconv(win_cc) i32 {
    const self: *ParsedUri = @ptrCast(@alignCast(raw));
    const out = pHas orelse return E_POINTER;
    if (prop >= @intFromEnum(UriProperty.HostType)) {
        const has = switch (prop) {
            @intFromEnum(UriProperty.Port) => self.has_port != 0,
            @intFromEnum(UriProperty.Scheme) => self.scheme_len > 0,
            @intFromEnum(UriProperty.HostType) => self.host_len > 0,
            @intFromEnum(UriProperty.Zone) => true,
            else => false,
        };
        out.* = if (has) dllTrue() else dllFalse();
        return S_OK;
    }
    var scratch: [512]u8 = undefined;
    out.* = if (uriPropertySlice(self, prop, &scratch) != null) dllTrue() else dllFalse();
    return S_OK;
}

fn uriGetAbs(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.AbsoluteUri), p, 0);
}
fn uriGetAuth(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.Authority), p, 0);
}
fn uriGetDisp(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.DisplayUri), p, 0);
}
fn uriGetDomain(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.Domain), p, 0);
}
fn uriGetExt(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.Extension), p, 0);
}
fn uriGetFrag(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.Fragment), p, 0);
}
fn uriGetHost(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.Host), p, 0);
}
fn uriGetPass(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.Password), p, 0);
}
fn uriGetPath(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.Path), p, 0);
}
fn uriGetPathQuery(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.PathAndQuery), p, 0);
}
fn uriGetQuery(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.Query), p, 0);
}
fn uriGetRaw(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.RawUri), p, 0);
}
fn uriGetSchemeName(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.SchemeName), p, 0);
}
fn uriGetUserInfo(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.UserInfo), p, 0);
}
fn uriGetUserName(r: *anyopaque, p: ?*?[*]u16) callconv(win_cc) i32 {
    return uriGetPropBstr(r, @intFromEnum(UriProperty.UserName), p, 0);
}
fn uriGetHostType(r: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    return uriGetPropDword(r, @intFromEnum(UriProperty.HostType), p, 0);
}
fn uriGetPort(r: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    return uriGetPropDword(r, @intFromEnum(UriProperty.Port), p, 0);
}
fn uriGetScheme(r: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    return uriGetPropDword(r, @intFromEnum(UriProperty.Scheme), p, 0);
}
fn uriGetZone(r: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    return uriGetPropDword(r, @intFromEnum(UriProperty.Zone), p, 0);
}

fn uriGetProperties(raw: *anyopaque, pFlags: ?*u32) callconv(win_cc) i32 {
    const self: *ParsedUri = @ptrCast(@alignCast(raw));
    const out = pFlags orelse return E_POINTER;
    var mask: u32 = 0;
    if (self.raw_len > 0) mask |= (1 << 0) | (1 << 11);
    if (self.host_len > 0) mask |= (1 << 6);
    if (self.path_len > 0) mask |= (1 << 8);
    if (self.query_len > 0) mask |= (1 << 10);
    if (self.frag_len > 0) mask |= (1 << 5);
    if (self.scheme_len > 0) mask |= (1 << 12) | (1 << 17);
    if (self.has_port != 0) mask |= (1 << 16);
    out.* = mask;
    return S_OK;
}

fn uriIsEqual(raw: *anyopaque, other_raw: ?*anyopaque, pEqual: ?*DllBool) callconv(win_cc) i32 {
    const self: *ParsedUri = @ptrCast(@alignCast(raw));
    const out = pEqual orelse return E_POINTER;
    const o = other_raw orelse {
        out.* = dllFalse();
        return S_OK;
    };
    const other: *ParsedUri = @ptrCast(@alignCast(o));
    const eq = std.mem.eql(u8, self.raw[0..self.raw_len], other.raw[0..other.raw_len]);
    out.* = if (eq) dllTrue() else dllFalse();
    return S_OK;
}

pub const g_iuri_vtbl = IUriVtbl{
    .QueryInterface = uriQI,
    .AddRef = uriAddRef,
    .Release = uriRelease,
    .GetPropertyBSTR = uriGetPropBstr,
    .GetPropertyLength = uriGetPropLen,
    .GetPropertyDWORD = uriGetPropDword,
    .HasProperty = uriHasProp,
    .GetAbsoluteUri = uriGetAbs,
    .GetAuthority = uriGetAuth,
    .GetDisplayUri = uriGetDisp,
    .GetDomain = uriGetDomain,
    .GetExtension = uriGetExt,
    .GetFragment = uriGetFrag,
    .GetHost = uriGetHost,
    .GetPassword = uriGetPass,
    .GetPath = uriGetPath,
    .GetPathAndQuery = uriGetPathQuery,
    .GetQuery = uriGetQuery,
    .GetRawUri = uriGetRaw,
    .GetSchemeName = uriGetSchemeName,
    .GetUserInfo = uriGetUserInfo,
    .GetUserName = uriGetUserName,
    .GetHostType = uriGetHostType,
    .GetPort = uriGetPort,
    .GetScheme = uriGetScheme,
    .GetZone = uriGetZone,
    .GetProperties = uriGetProperties,
    .IsEqual = uriIsEqual,
};

pub fn createUriW(pwzURI: ?[*:0]const u16, pwzFragment: ?[*:0]const u16, ppURI: ?*?*anyopaque) i32 {
    const out = ppURI orelse return E_POINTER;
    out.* = null;
    var ubuf: [512]u8 = undefined;
    var fbuf: [128]u8 = undefined;
    const un = encodeUtf16ToUtf8(utf16Slice(pwzURI), &ubuf);
    const fn_len = encodeUtf16ToUtf8(utf16Slice(pwzFragment), &fbuf);
    return createUriUtf8(ubuf[0..un], fbuf[0..fn_len], ppURI);
}

pub fn createUriUtf8(raw_uri: []const u8, frag: []const u8, ppURI: ?*?*anyopaque) i32 {
    const out = ppURI orelse return E_POINTER;
    out.* = null;
    g_uri_lock.lock();
    defer g_uri_lock.unlock();
    for (&g_uri_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{};
            slot.lpVtbl = &g_iuri_vtbl;
            slot.ref_count = 1;
            slot.in_use = 1;
            const hr = parseUriInto(slot, raw_uri, frag);
            if (hr != S_OK) {
                slot.in_use = 0;
                slot.ref_count = 0;
                return hr;
            }
            out.* = slot;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

// ============================================================================
// 8. HTML Help (hhctrl.ocx), CHM/ITSF (itss), Internet CPL (inetcpl.cpl),
//    MIME/InetComm (inetcomm), IE/SHDocVw/MSHTML/NPAPI helpers
// ============================================================================

// HTML Help command constants
pub const HH_DISPLAY_TOPIC: u32 = 0x0000;
pub const HH_HELP_FINDER: u32 = 0x0000;
pub const HH_DISPLAY_TOC: u32 = 0x0001;
pub const HH_DISPLAY_INDEX: u32 = 0x0002;
pub const HH_DISPLAY_SEARCH: u32 = 0x0003;
pub const HH_SET_WIN_TYPE: u32 = 0x0004;
pub const HH_GET_WIN_TYPE: u32 = 0x0005;
pub const HH_GET_WIN_HANDLE: u32 = 0x0006;
pub const HH_HELP_CONTEXT: u32 = 0x000F;
pub const HH_CLOSE_ALL: u32 = 0x0012;
pub const HH_INITIALIZE: u32 = 0x001C;
pub const HH_UNINITIALIZE: u32 = 0x001D;

var g_hh_cookie = std.atomic.Value(u32).init(1);
var g_net_session_count = std.atomic.Value(u32).init(0);

pub fn htmlHelpDispatch(caller: ?*anyopaque, uCommand: u32, dwData: usize) ?*anyopaque {
    switch (uCommand) {
        HH_INITIALIZE => {
            if (dwData != 0) {
                const cookie_ptr: *usize = @ptrFromInt(dwData);
                cookie_ptr.* = g_hh_cookie.fetchAdd(1, .monotonic);
            }
            return caller;
        },
        HH_UNINITIALIZE, HH_CLOSE_ALL => return null,
        HH_DISPLAY_TOPIC, HH_DISPLAY_TOC, HH_DISPLAY_INDEX, HH_DISPLAY_SEARCH, HH_HELP_CONTEXT => {
            return caller orelse @ptrFromInt(0x1000);
        },
        else => return caller,
    }
}

pub fn adjustNetSessionCount(op: i32) i32 {
    if (op > 0) {
        return @intCast(g_net_session_count.fetchAdd(1, .monotonic) + 1);
    } else if (op < 0) {
        const cur = g_net_session_count.load(.monotonic);
        if (cur > 0) {
            _ = g_net_session_count.fetchSub(1, .monotonic);
            return @intCast(cur - 1);
        }
        return 0;
    }
    return @intCast(g_net_session_count.load(.monotonic));
}

// CHM ITSF header parser helper (itss)
pub const ItsfHeader = struct {
    version: u32,
    header_len: u32,
    lang_id: u32,
};

pub fn parseItsfHeader(bytes: []const u8) ?ItsfHeader {
    if (bytes.len < 24) return null;
    if (!std.mem.eql(u8, bytes[0..4], "ITSF")) return null;
    return .{
        .version = std.mem.readInt(u32, bytes[4..8], .little),
        .header_len = std.mem.readInt(u32, bytes[8..12], .little),
        .lang_id = std.mem.readInt(u32, bytes[20..24], .little),
    };
}

// Internet Control Panel CPL messages
pub const CPL_INIT: u32 = 1;
pub const CPL_GETCOUNT: u32 = 2;
pub const CPL_INQUIRE: u32 = 3;
pub const CPL_SELECT: u32 = 4;
pub const CPL_DBLCLK: u32 = 5;
pub const CPL_STOP: u32 = 6;
pub const CPL_EXIT: u32 = 7;
pub const CPL_NEWINQUIRE: u32 = 8;

pub const CPLINFO = extern struct {
    idIcon: i32 = 0,
    idName: i32 = 0,
    idInfo: i32 = 0,
    lData: isize = 0,
};

pub fn handleInetCplApplet(_: usize, uMsg: u32, _: isize, lParam2: isize) isize {
    return switch (uMsg) {
        CPL_INIT => 1,
        CPL_GETCOUNT => 1,
        CPL_INQUIRE => blk: {
            if (lParam2 != 0) {
                const info: *CPLINFO = @ptrFromInt(@as(usize, @bitCast(lParam2)));
                info.* = .{ .idIcon = 1, .idName = 2, .idInfo = 3, .lData = 0 };
            }
            break :blk 0;
        },
        CPL_NEWINQUIRE, CPL_DBLCLK, CPL_STOP, CPL_EXIT => 0,
        else => 0,
    };
}

// --- inetcomm MIME Charset Table & COM Servers ---

pub const INETCHARSETINFO = extern struct {
    hCharset: usize = 0,
    cpiWindows: u32 = 1252,
    cpiInternet: u32 = 65001,
    szName: [32]u8 = @splat(0),
    szDescription: [64]u8 = @splat(0),
};

const CharsetEntry = struct {
    handle: usize,
    cpi_win: u32,
    cpi_inet: u32,
    name: []const u8,
};

const g_charsets = [_]CharsetEntry{
    .{ .handle = 1, .cpi_win = 65001, .cpi_inet = 65001, .name = "utf-8" },
    .{ .handle = 2, .cpi_win = 1252, .cpi_inet = 28591, .name = "iso-8859-1" },
    .{ .handle = 3, .cpi_win = 1252, .cpi_inet = 20127, .name = "us-ascii" },
    .{ .handle = 4, .cpi_win = 1252, .cpi_inet = 1252, .name = "windows-1252" },
    .{ .handle = 5, .cpi_win = 1200, .cpi_inet = 1200, .name = "utf-16" },
    .{ .handle = 6, .cpi_win = 932, .cpi_inet = 932, .name = "shift_jis" },
};

pub fn mimeFindCharset(name: ?[*:0]const u8, phCharset: ?*usize) i32 {
    const out = phCharset orelse return E_INVALIDARG;
    const s = utf8Slice(name);
    for (g_charsets) |cs| {
        if (utf16.eqlAsciiIgnoreCase(s, cs.name)) {
            out.* = cs.handle;
            return S_OK;
        }
    }
    out.* = 0;
    return MIME_E_NOT_FOUND;
}

pub fn mimeGetCharsetInfo(hCharset: usize, pInfo: ?*INETCHARSETINFO) i32 {
    const out = pInfo orelse return E_INVALIDARG;
    for (g_charsets) |cs| {
        if (cs.handle == hCharset) {
            out.* = .{
                .hCharset = cs.handle,
                .cpiWindows = cs.cpi_win,
                .cpiInternet = cs.cpi_inet,
            };
            _ = copyInto(&out.szName, cs.name);
            _ = copyInto(&out.szDescription, cs.name);
            return S_OK;
        }
    }
    return MIME_E_NOT_FOUND;
}

pub fn mimeGetDefaultCharset(phCharset: ?*usize) i32 {
    const out = phCharset orelse return E_INVALIDARG;
    out.* = g_charsets[0].handle; // utf-8
    return S_OK;
}

// IMimeAllocator / IMimeMessage / IMimeInternational from-scratch COM singletons
fn mimeComQI(raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMimeMessage) or id.eql(IID_IMimeAllocator) or id.eql(IID_IMimeInternational)) {
        ppv.* = raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

const g_mime_unk_vtbl = IUnknownVtbl{
    .QueryInterface = mimeComQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
};
pub var g_mime_allocator = ComObject{ .lpVtbl = &g_mime_unk_vtbl };
pub var g_mime_message = ComObject{ .lpVtbl = &g_mime_unk_vtbl };
pub var g_mime_internat = ComObject{ .lpVtbl = &g_mime_unk_vtbl };
pub var g_mime_security = ComObject{ .lpVtbl = &g_mime_unk_vtbl };
pub var g_mime_transport = ComObject{ .lpVtbl = &g_mime_unk_vtbl };

fn mimeFactoryCreate(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    return mimeComQI(&g_mime_message, riid, ppv);
}

const g_mime_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInstance = mimeFactoryCreate,
    .LockServer = com_base.staticLockServer,
};
pub var g_mime_factory = ComObject{ .lpVtbl = &g_mime_factory_vtbl };

// HTML title extraction helper for mshtml
pub fn extractHtmlTitle(html: []const u8, dst: []u8) usize {
    var i: usize = 0;
    while (i + 7 < html.len) : (i += 1) {
        if (html[i] == '<' and utf16.eqlAsciiIgnoreCase(html[i + 1 .. i + 6], "title")) {
            const gt = std.mem.indexOfScalarPos(u8, html, i + 6, '>') orelse return 0;
            var j = gt + 1;
            while (j + 7 < html.len) : (j += 1) {
                if (html[j] == '<' and html[j + 1] == '/' and utf16.eqlAsciiIgnoreCase(html[j + 2 .. j + 7], "title")) {
                    const inner = std.mem.trim(u8, html[gt + 1 .. j], " \t\r\n");
                    const n = @min(inner.len, dst.len);
                    @memcpy(dst[0..n], inner[0..n]);
                    return n;
                }
            }
            return 0;
        }
    }
    return 0;
}

// ============================================================================
// 9. Comprehensive Host Unit Tests
// ============================================================================

test "XmlLite pull reader parses declaration, elements, attributes, entities, comments, and end tags" {
    const sample =
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<!-- Vodka XML test -->
        \\<root id="42" ns:mode="fast">Hello &amp; &lt;World&gt;<empty k="v"/></root>
    ;
    const stm = createMemStream(sample) orelse return error.OutOfMemory;
    defer _ = memStreamRelease(stm);

    var rdr_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, createXmlReader(&IID_IXmlReader, &rdr_raw));
    const rdr: *XmlReader = @ptrCast(@alignCast(rdr_raw.?));
    defer _ = rdr.lpVtbl.Release(rdr);

    try std.testing.expectEqual(S_OK, rdr.lpVtbl.SetInput(rdr, stm));

    var nt: u32 = 0;
    // 1. XmlDeclaration
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.Read(rdr, &nt));
    try std.testing.expectEqual(@intFromEnum(XmlNodeType.XmlDeclaration), nt);

    // 2. Whitespace
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.Read(rdr, &nt));
    try std.testing.expectEqual(@intFromEnum(XmlNodeType.Whitespace), nt);

    // 3. Comment
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.Read(rdr, &nt));
    try std.testing.expectEqual(@intFromEnum(XmlNodeType.Comment), nt);
    var vptr: ?[*:0]const u16 = null;
    var vlen: u32 = 0;
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.GetValue(rdr, &vptr, &vlen));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(vptr.?[0..vlen], " Vodka XML test "));

    // 4. Whitespace
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.Read(rdr, &nt));
    try std.testing.expectEqual(@intFromEnum(XmlNodeType.Whitespace), nt);

    // 5. Element <root>
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.Read(rdr, &nt));
    try std.testing.expectEqual(@intFromEnum(XmlNodeType.Element), nt);
    var acount: u32 = 0;
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.GetAttributeCount(rdr, &acount));
    try std.testing.expectEqual(@as(u32, 2), acount);

    // Inspect attributes
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.MoveToFirstAttribute(rdr));
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.GetLocalName(rdr, &vptr, &vlen));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(vptr.?[0..vlen], "id"));
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.GetValue(rdr, &vptr, &vlen));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(vptr.?[0..vlen], "42"));

    try std.testing.expectEqual(S_OK, rdr.lpVtbl.MoveToNextAttribute(rdr));
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.GetPrefix(rdr, &vptr, &vlen));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(vptr.?[0..vlen], "ns"));
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.GetLocalName(rdr, &vptr, &vlen));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(vptr.?[0..vlen], "mode"));
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.MoveToElement(rdr));

    // 6. Text with entities decoded
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.Read(rdr, &nt));
    try std.testing.expectEqual(@intFromEnum(XmlNodeType.Text), nt);
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.GetValue(rdr, &vptr, &vlen));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(vptr.?[0..vlen], "Hello & <World>"));

    // 7. Empty element <empty k="v"/>
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.Read(rdr, &nt));
    try std.testing.expectEqual(@intFromEnum(XmlNodeType.Element), nt);
    try std.testing.expectEqual(dllTrue(), rdr.lpVtbl.IsEmptyElement(rdr));

    // 8. EndElement </root>
    try std.testing.expectEqual(S_OK, rdr.lpVtbl.Read(rdr, &nt));
    try std.testing.expectEqual(@intFromEnum(XmlNodeType.EndElement), nt);

    // 9. EOF
    try std.testing.expectEqual(S_FALSE, rdr.lpVtbl.Read(rdr, &nt));
    try std.testing.expectEqual(dllTrue(), rdr.lpVtbl.IsEOF(rdr));
}

test "XmlLite writer emits well-formed UTF-8 and UTF-16 XML" {
    const stm = createMemStream(&.{}) orelse return error.OutOfMemory;
    defer _ = memStreamRelease(stm);

    var w_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, createXmlWriter(&IID_IXmlWriter, &w_raw));
    const writer: *XmlWriter = @ptrCast(@alignCast(w_raw.?));
    defer _ = writer.lpVtbl.Release(writer);

    try std.testing.expectEqual(S_OK, writer.lpVtbl.SetOutput(writer, stm));
    try std.testing.expectEqual(S_OK, writer.lpVtbl.WriteStartDocument(writer, @intFromEnum(XmlStandalone.Omit)));

    const root_w = [_:0]u16{ 'c', 'f', 'g' };
    const attr_w = [_:0]u16{ 'v', 'e', 'r' };
    const aval_w = [_:0]u16{ '1', '.', '0' };
    const item_w = [_:0]u16{ 'm', 's', 'g' };
    const text_w = [_:0]u16{ 'a', '&', 'b' };

    try std.testing.expectEqual(S_OK, writer.lpVtbl.WriteStartElement(writer, null, &root_w, null));
    try std.testing.expectEqual(S_OK, writer.lpVtbl.WriteAttributeString(writer, null, &attr_w, null, &aval_w));
    try std.testing.expectEqual(S_OK, writer.lpVtbl.WriteElementString(writer, null, &item_w, null, &text_w));
    try std.testing.expectEqual(S_OK, writer.lpVtbl.WriteEndDocument(writer));
    try std.testing.expectEqual(S_OK, writer.lpVtbl.Flush(writer));

    try std.testing.expectEqualStrings(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?><cfg ver=\"1.0\"><msg>a&amp;b</msg></cfg>",
        stm.bytes(),
    );
}

test "MSXML DOMDocument parses XML and exposes root tag and node count" {
    var fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, msxmlGetClassObject(&CLSID_DOMDocument60, &IID_IClassFactory, &fac_raw));
    const fac: *ComObject = @ptrCast(@alignCast(fac_raw.?));
    const fvtbl: *const IClassFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));

    var doc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, fvtbl.CreateInstance(fac, null, &IID_IXMLDOMDocument3, &doc_raw));
    const doc: *DomDocument = @ptrCast(@alignCast(doc_raw.?));
    defer _ = doc.lpVtbl.Release(doc);

    var xml_w: [64]u16 = undefined;
    _ = utf16.asciiToUtf16Buf("<app><name>Vodka</name></app>", &xml_w);
    var ok: i16 = 0;
    try std.testing.expectEqual(S_OK, doc.lpVtbl.loadXML(doc, @ptrCast(&xml_w), &ok));
    try std.testing.expectEqual(@as(i16, -1), ok);

    var count: u32 = 0;
    try std.testing.expectEqual(S_OK, doc.lpVtbl.get_nodeCount(doc, &count));
    try std.testing.expectEqual(@as(u32, 2), count);

    var root_bstr: ?[*]u16 = null;
    try std.testing.expectEqual(S_OK, doc.lpVtbl.get_rootTag(doc, &root_bstr));
    defer freeBstr(root_bstr);
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(utf16Slice(@ptrCast(root_bstr.?)), "app"));
}

test "Scripting expression evaluator and IActiveScriptParse" {
    var env = ScriptEnv{};
    const v1 = evalScriptText("var a = 6; var b = 7; a * b + 1", &env, false);
    try std.testing.expectEqual(ScriptValueKind.number, v1.kind);
    try std.testing.expectEqual(@as(f64, 43.0), v1.num);

    const v2 = evalScriptText("\"Hello \" + \"Vodka\"", &env, false);
    try std.testing.expectEqual(ScriptValueKind.string, v2.kind);
    try std.testing.expectEqualStrings("Hello Vodka", v2.slice());

    const v3 = evalScriptText("10 > 5 && !(2 == 3)", &env, false);
    try std.testing.expectEqual(ScriptValueKind.boolean, v3.kind);
    try std.testing.expect(v3.flag);

    var vb_env = ScriptEnv{ .case_insensitive = true };
    const v4 = evalScriptText("Dim x\nx = 20\nX + 22", &vb_env, true);
    try std.testing.expectEqual(@as(f64, 42.0), v4.num);
}

test "RFC 3986 URI parser and IUri COM interface" {
    var uri_raw: ?*anyopaque = null;
    var url_w: [128]u16 = undefined;
    _ = utf16.asciiToUtf16Buf("https://user:pass@example.org:8443/api/v1/test.xml?a=1#sec", &url_w);
    try std.testing.expectEqual(S_OK, createUriW(@ptrCast(&url_w), null, &uri_raw));
    const uri: *ParsedUri = @ptrCast(@alignCast(uri_raw.?));
    defer _ = uri.lpVtbl.Release(uri);

    var port: u32 = 0;
    try std.testing.expectEqual(S_OK, uri.lpVtbl.GetPort(uri, &port));
    try std.testing.expectEqual(@as(u32, 8443), port);

    var scheme: u32 = 0;
    try std.testing.expectEqual(S_OK, uri.lpVtbl.GetScheme(uri, &scheme));
    try std.testing.expectEqual(@intFromEnum(UrlScheme.Https), scheme);

    var host_bstr: ?[*]u16 = null;
    try std.testing.expectEqual(S_OK, uri.lpVtbl.GetHost(uri, &host_bstr));
    defer freeBstr(host_bstr);
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(utf16Slice(@ptrCast(host_bstr.?)), "example.org"));

    var frag_bstr: ?[*]u16 = null;
    try std.testing.expectEqual(S_OK, uri.lpVtbl.GetFragment(uri, &frag_bstr));
    defer freeBstr(frag_bstr);
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(utf16Slice(@ptrCast(frag_bstr.?)), "#sec"));
}

test "HTML title extraction, ITSF header parser, and MIME charsets" {
    var title_buf: [64]u8 = undefined;
    const tn = extractHtmlTitle("<html><head><TITLE>Vodka Engine</TITLE></head></html>", &title_buf);
    try std.testing.expectEqualStrings("Vodka Engine", title_buf[0..tn]);

    var itsf_bytes: [24]u8 = @splat(0);
    @memcpy(itsf_bytes[0..4], "ITSF");
    std.mem.writeInt(u32, itsf_bytes[4..8], 3, .little);
    std.mem.writeInt(u32, itsf_bytes[8..12], 96, .little);
    std.mem.writeInt(u32, itsf_bytes[20..24], 0x0409, .little);
    const hdr = parseItsfHeader(&itsf_bytes) orelse return error.InvalidItsf;
    try std.testing.expectEqual(@as(u32, 3), hdr.version);
    try std.testing.expectEqual(@as(u32, 0x0409), hdr.lang_id);

    var hcs: usize = 0;
    try std.testing.expectEqual(S_OK, mimeFindCharset("UTF-8", &hcs));
    var info: INETCHARSETINFO = .{};
    try std.testing.expectEqual(S_OK, mimeGetCharsetInfo(hcs, &info));
    try std.testing.expectEqual(@as(u32, 65001), info.cpiInternet);
}
