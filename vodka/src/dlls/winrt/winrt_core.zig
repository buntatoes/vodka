// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka WinRT, UWP, Text Services, GameInput, HRTF APO,
// CoreMessaging, BCP-47, NInput, and UI Automation Core Engine (winrt_core.zig).
// Portable across x86_64-windows, i386-windows, aarch64-windows, and host zig test
// with link_libc = false and zero 64-bit atomics.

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

// ============================================================================
// Standard HRESULT / WinRT Error Constants
// ============================================================================

pub const S_OK: i32 = abi.S_OK;
pub const S_FALSE: i32 = abi.S_FALSE;
pub const E_NOTIMPL: i32 = abi.E_NOTIMPL;
pub const E_NOINTERFACE: i32 = abi.E_NOINTERFACE;
pub const E_POINTER: i32 = abi.E_POINTER;
pub const E_ABORT: i32 = abi.E_ABORT;
pub const E_FAIL: i32 = abi.E_FAIL;
pub const E_UNEXPECTED: i32 = abi.E_UNEXPECTED;
pub const E_ACCESSDENIED: i32 = abi.E_ACCESSDENIED;
pub const E_HANDLE: i32 = abi.E_HANDLE;
pub const E_OUTOFMEMORY: i32 = abi.E_OUTOFMEMORY;
pub const E_INVALIDARG: i32 = abi.E_INVALIDARG;
pub const E_BOUNDS: i32 = @bitCast(@as(u32, 0x8000000B));
pub const E_CHANGED_STATE: i32 = @bitCast(@as(u32, 0x8000000C));
pub const E_ILLEGAL_METHOD_CALL: i32 = @bitCast(@as(u32, 0x8000000E));
pub const RO_E_METADATA_NAME_NOT_FOUND: i32 = @bitCast(@as(u32, 0x8000000F));
pub const RO_E_METADATA_NAME_IS_NAMESPACE: i32 = @bitCast(@as(u32, 0x80000010));
pub const RO_E_METADATA_INVALID_TYPE_FORMAT: i32 = @bitCast(@as(u32, 0x80000011));
pub const CLASS_E_CLASSNOTAVAILABLE: i32 = abi.CLASS_E_CLASSNOTAVAILABLE;
pub const CLASS_E_NOAGGREGATION: i32 = abi.CLASS_E_NOAGGREGATION;
pub const REGDB_E_CLASSNOTREG: i32 = @bitCast(@as(u32, 0x80040154));
pub const CO_E_NOTINITIALIZED: i32 = @bitCast(@as(u32, 0x800401F0));
pub const UIA_E_ELEMENTNOTENABLED: i32 = @bitCast(@as(u32, 0x80040200));
pub const UIA_E_ELEMENTNOTAVAILABLE: i32 = @bitCast(@as(u32, 0x80040201));
pub const UIA_E_NOCLICKABLEPOINT: i32 = @bitCast(@as(u32, 0x80040202));
pub const GAMEINPUT_E_DEVICE_DISCONNECTED: i32 = @bitCast(@as(u32, 0x838A0001));
pub const GAMEINPUT_E_READING_NOT_FOUND: i32 = @bitCast(@as(u32, 0x838A0002));
pub const GAMEINPUT_E_REFERENCE_READING_TOO_OLD: i32 = @bitCast(@as(u32, 0x838A0003));
pub const GAMEINPUT_E_TIMESTAMP_OUT_OF_RANGE: i32 = @bitCast(@as(u32, 0x838A0004));
pub const GAMEINPUT_E_INSUFFICIENT_FORCE_FEEDBACK_RESOURCES: i32 = @bitCast(@as(u32, 0x838A0005));

pub const ERROR_SUCCESS: u32 = abi.ERROR_SUCCESS;
pub const ERROR_INVALID_PARAMETER: u32 = abi.ERROR_INVALID_PARAMETER;
pub const ERROR_INSUFFICIENT_BUFFER: u32 = abi.ERROR_INSUFFICIENT_BUFFER;
pub const ERROR_NOT_FOUND: u32 = 1168;

// ============================================================================
// Portable 32-bit SpinLock (zero 64-bit atomics for i386 compatibility)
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

// ============================================================================
// Well-Known WinRT / COM IIDs and CLSIDs
// ============================================================================

pub const IID_IUnknown = abi.IID_IUnknown;
pub const IID_IClassFactory = abi.IID_IClassFactory;
pub const IID_IDispatch = abi.IID_IDispatch;

pub const IID_IInspectable = Guid{
    .data1 = 0xAF86E2E0,
    .data2 = 0xB12D,
    .data3 = 0x4C6A,
    .data4 = .{ 0x9C, 0x5A, 0xD7, 0xAA, 0x65, 0x10, 0x1E, 0x90 },
};

pub const IID_IActivationFactory = Guid{
    .data1 = 0x00000035,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub const IID_IAgileObject = Guid{
    .data1 = 0x94EA2B94,
    .data2 = 0xE9CC,
    .data3 = 0x49E0,
    .data4 = .{ 0xC0, 0xFF, 0xEE, 0x64, 0xCA, 0x8F, 0x5B, 0x90 },
};

pub const IID_IClosable = Guid{
    .data1 = 0x30D5A829,
    .data2 = 0x7FA4,
    .data3 = 0x4026,
    .data4 = .{ 0x83, 0xBB, 0xD7, 0x5B, 0xAE, 0x4E, 0xA9, 0x9E },
};

pub const IID_IMetaDataDispenser = Guid{
    .data1 = 0x809C652E,
    .data2 = 0x7396,
    .data3 = 0x11D2,
    .data4 = .{ 0x97, 0x71, 0x00, 0xA0, 0xC9, 0xB4, 0xD5, 0x0C },
};

pub const IID_IMetaDataDispenserEx = Guid{
    .data1 = 0x31BCFCE2,
    .data2 = 0xDAFB,
    .data3 = 0x11D2,
    .data4 = .{ 0x9F, 0x81, 0x00, 0xC0, 0x4F, 0x79, 0xA0, 0xA3 },
};

pub const CLSID_CorMetaDataDispenser = Guid{
    .data1 = 0xE5CB7A31,
    .data2 = 0x7512,
    .data3 = 0x11D2,
    .data4 = .{ 0x89, 0xCE, 0x00, 0x80, 0xC7, 0x92, 0xE5, 0xD8 },
};

pub const IID_IDispatcherQueueController = Guid{
    .data1 = 0x22F34E66,
    .data2 = 0x50DB,
    .data3 = 0x4E36,
    .data4 = .{ 0xA9, 0x8D, 0x61, 0xC0, 0x1B, 0x38, 0x4D, 0x20 },
};

pub const IID_IDispatcherQueue = Guid{
    .data1 = 0x603E88E4,
    .data2 = 0xA338,
    .data3 = 0x4FFE,
    .data4 = .{ 0xA4, 0x57, 0xA5, 0xCF, 0xB9, 0xCE, 0xB8, 0x99 },
};

pub const IID_IGameInput = Guid{
    .data1 = 0x11BE2A7E,
    .data2 = 0x4254,
    .data3 = 0x445A,
    .data4 = .{ 0x9C, 0x09, 0xFF, 0xC4, 0x0F, 0x00, 0x69, 0x18 },
};

pub const IID_IGameInputDispatcher = Guid{
    .data1 = 0x415EED2E,
    .data2 = 0x98CB,
    .data3 = 0x42C2,
    .data4 = .{ 0x8F, 0x28, 0xB9, 0x46, 0x01, 0x07, 0x4E, 0x31 },
};

pub const IID_IXAPO = Guid{
    .data1 = 0xA410B984,
    .data2 = 0x9839,
    .data3 = 0x4819,
    .data4 = .{ 0xA0, 0xBE, 0x28, 0x56, 0xAE, 0x6B, 0x3A, 0xDB },
};

pub const IID_IXAPOHrtfParameters = Guid{
    .data1 = 0x15B3CD66,
    .data2 = 0xE9DE,
    .data3 = 0x4464,
    .data4 = .{ 0xB6, 0xE6, 0xBC, 0x2B, 0xA4, 0x63, 0x3C, 0xB7 },
};

pub const IID_IDirect3DDxgiInterfaceAccess = Guid{
    .data1 = 0xA9B3D012,
    .data2 = 0x3DF2,
    .data3 = 0x4EE3,
    .data4 = .{ 0xB8, 0xD1, 0x86, 0x95, 0xF4, 0x57, 0xD3, 0xC1 },
};

pub const IID_IGraphicsCaptureItemInterop = Guid{
    .data1 = 0x3628E81B,
    .data2 = 0x3CAC,
    .data3 = 0x4C60,
    .data4 = .{ 0xB7, 0xF4, 0x23, 0xCE, 0x0E, 0x0C, 0x33, 0x56 },
};

pub const IID_ITfThreadMgr = Guid{
    .data1 = 0xAA80E801,
    .data2 = 0x2021,
    .data3 = 0x11D2,
    .data4 = .{ 0x93, 0xE0, 0x00, 0x60, 0xB0, 0x67, 0xB8, 0x6E },
};

pub const IID_ITfThreadMgrEx = Guid{
    .data1 = 0x3E90ADE3,
    .data2 = 0x7594,
    .data3 = 0x4CB0,
    .data4 = .{ 0xBB, 0x58, 0x69, 0x62, 0x8F, 0x5F, 0x45, 0x8C },
};

pub const IID_ITfInputProcessorProfiles = Guid{
    .data1 = 0x1F02B6C5,
    .data2 = 0x7842,
    .data3 = 0x4EE6,
    .data4 = .{ 0x8A, 0x0B, 0x9A, 0x24, 0x18, 0x3A, 0x95, 0xCA },
};

pub const IID_ITfCategoryMgr = Guid{
    .data1 = 0xC3ACEFB5,
    .data2 = 0xF69D,
    .data3 = 0x4905,
    .data4 = .{ 0x93, 0x8F, 0xFC, 0xAD, 0xCF, 0x4B, 0xE8, 0x30 },
};

pub const IID_ITfDisplayAttributeMgr = Guid{
    .data1 = 0x8DED7393,
    .data2 = 0x5DB1,
    .data3 = 0x4E5C,
    .data4 = .{ 0x9C, 0xC9, 0x91, 0x6D, 0xC1, 0xAC, 0x29, 0x27 },
};

pub const IID_ITfLangBarMgr = Guid{
    .data1 = 0x87955690,
    .data2 = 0xE627,
    .data3 = 0x11D3,
    .data4 = .{ 0x8D, 0xDB, 0x00, 0x10, 0x5A, 0x27, 0x99, 0xB5 },
};

pub const IID_ITfLangBarItemMgr = Guid{
    .data1 = 0xBA468C55,
    .data2 = 0x9956,
    .data3 = 0x4FB1,
    .data4 = .{ 0xA5, 0x9D, 0x52, 0xA7, 0xDD, 0x7C, 0xC6, 0xAA },
};

pub const CLSID_TF_ThreadMgr = Guid{
    .data1 = 0x529A9E6B,
    .data2 = 0x6587,
    .data3 = 0x4F23,
    .data4 = .{ 0xAB, 0x9E, 0x9C, 0x7D, 0x68, 0x3E, 0x3C, 0x50 },
};

pub const CLSID_TF_InputProcessorProfiles = Guid{
    .data1 = 0x33C53A50,
    .data2 = 0xF456,
    .data3 = 0x4884,
    .data4 = .{ 0xB0, 0x49, 0x85, 0xFD, 0x64, 0x3E, 0xCF, 0xED },
};

pub const CLSID_TF_CategoryMgr = Guid{
    .data1 = 0xA4B544A1,
    .data2 = 0x438D,
    .data3 = 0x4B41,
    .data4 = .{ 0x93, 0x25, 0x86, 0x95, 0x23, 0xE2, 0xD6, 0xC7 },
};

pub const CLSID_TF_DisplayAttributeMgr = Guid{
    .data1 = 0x3CE74DE4,
    .data2 = 0x53D3,
    .data3 = 0x4D74,
    .data4 = .{ 0x8B, 0x83, 0x43, 0x1B, 0x38, 0x28, 0xBA, 0x53 },
};

pub const CLSID_CUIAutomation = Guid{
    .data1 = 0xFF48DBA4,
    .data2 = 0x60EF,
    .data3 = 0x4201,
    .data4 = .{ 0xAA, 0x87, 0x54, 0x10, 0x3E, 0xEF, 0x59, 0x4E },
};

pub const CLSID_CUIAutomation8 = Guid{
    .data1 = 0xE22AD333,
    .data2 = 0xB25F,
    .data3 = 0x460C,
    .data4 = .{ 0x83, 0xD0, 0x05, 0x81, 0x10, 0x73, 0x95, 0xC9 },
};

pub const IID_IUIAutomation = Guid{
    .data1 = 0x30CBE57D,
    .data2 = 0xD9D0,
    .data3 = 0x452A,
    .data4 = .{ 0xAB, 0x13, 0x7A, 0xC5, 0xAC, 0x48, 0x25, 0xEE },
};

pub const IID_IRawElementProviderSimple = Guid{
    .data1 = 0xD6DD68D1,
    .data2 = 0x86FD,
    .data3 = 0x4332,
    .data4 = .{ 0x86, 0x66, 0x9A, 0xBE, 0xDE, 0xA2, 0xD2, 0x4C },
};

pub const CLSID_UIAnimationManager = Guid{
    .data1 = 0x4C1FC63A,
    .data2 = 0x695C,
    .data3 = 0x47E8,
    .data4 = .{ 0xA3, 0x39, 0x1A, 0x19, 0x4B, 0xE3, 0xD0, 0xB8 },
};

pub const CLSID_UIAnimationTransitionLibrary = Guid{
    .data1 = 0x1D6322AD,
    .data2 = 0xAA85,
    .data3 = 0x4EF5,
    .data4 = .{ 0xA8, 0x28, 0x86, 0xD7, 0x10, 0x67, 0xD1, 0x45 },
};

pub const CLSID_UIAnimationTimer = Guid{
    .data1 = 0xBFCD4A0C,
    .data2 = 0x06B6,
    .data3 = 0x4384,
    .data4 = .{ 0xB7, 0x68, 0x0D, 0xAA, 0x79, 0x2C, 0x38, 0x0E },
};

pub const CLSID_UIRibbonFramework = Guid{
    .data1 = 0x926749FA,
    .data2 = 0x2615,
    .data3 = 0x4987,
    .data4 = .{ 0x88, 0x45, 0xC3, 0x3E, 0x65, 0xF2, 0xB9, 0x57 },
};

pub const CLSID_GameExplorer = Guid{
    .data1 = 0x9A5EA990,
    .data2 = 0x3034,
    .data3 = 0x4D6F,
    .data4 = .{ 0x91, 0x28, 0x01, 0xF3, 0xC6, 0x10, 0x22, 0xBC },
};

pub const CLSID_GameStatistics = Guid{
    .data1 = 0xDBC85A2C,
    .data2 = 0xC0DC,
    .data3 = 0x4961,
    .data4 = .{ 0xB6, 0xE2, 0xD2, 0x8B, 0x62, 0xC1, 0x1A, 0xD4 },
};

pub const CLSID_DirectManipulationManager = Guid{
    .data1 = 0x54E211B6,
    .data2 = 0x3650,
    .data3 = 0x4F75,
    .data4 = .{ 0x83, 0x34, 0xFA, 0x35, 0x95, 0x98, 0xE1, 0xC5 },
};

// ============================================================================
// 1. From-Scratch HSTRING Pool (binary-compatible with combase.dll HSTRING)
// ============================================================================

pub const HSTRING_HEADER = extern struct {
    flags: u32 = 0,
    length: u32 = 0,
    padding1: u32 = 0,
    padding2: u32 = 0,
    data: ?[*]const u16 = null,
};

const HSTRING_MAGIC: u32 = 0x48535452; // 'HSTR'
const HSTRING_FLAG_REFERENCE: u32 = 0x00000001;
const HSTRING_FLAG_PREALLOC: u32 = 0x00000004;

pub const HStringImpl = extern struct {
    magic: u32 = 0,
    flags: u32 = 0,
    length: u32 = 0,
    ref_count: u32 = 0,
    data: [*]const u16 = &g_empty_wstr,
};

const HSTRING_POOL_SLOTS: usize = 128;
const HSTRING_MAX_CHARS: usize = 512;

const HStringSlot = struct {
    hdr: HStringImpl = .{},
    in_use: bool = false,
    buf: [HSTRING_MAX_CHARS + 1]u16 = @splat(0),
};

var g_hstr_lock = SpinLock{};
var g_hstr_pool: [HSTRING_POOL_SLOTS]HStringSlot = @splat(.{});
var g_empty_wstr: [1]u16 = .{0};

fn allocHStringSlot(length: u32) ?*HStringSlot {
    if (length > HSTRING_MAX_CHARS) return null;
    g_hstr_lock.lock();
    defer g_hstr_lock.unlock();
    for (&g_hstr_pool) |*slot| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.hdr = .{
                .magic = HSTRING_MAGIC,
                .flags = 0,
                .length = length,
                .ref_count = 1,
                .data = &slot.buf,
            };
            slot.buf[length] = 0;
            return slot;
        }
    }
    return null;
}

fn findSlotFromPtr(p: *anyopaque) ?*HStringSlot {
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_hstr_pool[0]);
    const end = base + @sizeOf(@TypeOf(g_hstr_pool));
    if (addr < base or addr >= end) return null;
    const offset = addr - base;
    if (offset % @sizeOf(HStringSlot) != 0) return null;
    return &g_hstr_pool[offset / @sizeOf(HStringSlot)];
}

pub fn windowsCreateString(source: ?[*]const u16, length: u32, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    if (length == 0) return S_OK;
    const src = source orelse return E_POINTER;
    const slot = allocHStringSlot(length) orelse return E_OUTOFMEMORY;
    @memcpy(slot.buf[0..length], src[0..length]);
    slot.buf[length] = 0;
    out.* = &slot.hdr;
    return S_OK;
}

pub fn windowsCreateStringAscii(ascii: []const u8, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    if (ascii.len == 0) return S_OK;
    if (ascii.len > HSTRING_MAX_CHARS) return E_OUTOFMEMORY;
    const slot = allocHStringSlot(@intCast(ascii.len)) orelse return E_OUTOFMEMORY;
    for (ascii, 0..) |c, i| slot.buf[i] = c;
    slot.buf[ascii.len] = 0;
    out.* = &slot.hdr;
    return S_OK;
}

pub fn windowsCreateStringReference(
    source: ?[*]const u16,
    length: u32,
    header: ?*HSTRING_HEADER,
    out_str: ?*?*anyopaque,
) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    const hdr = header orelse return E_INVALIDARG;
    if (length == 0) {
        hdr.* = .{};
        return S_OK;
    }
    const src = source orelse return E_POINTER;
    if (src[length] != 0) return E_INVALIDARG;
    hdr.* = .{
        .flags = HSTRING_FLAG_REFERENCE,
        .length = length,
        .padding1 = HSTRING_MAGIC,
        .padding2 = 1,
        .data = src,
    };
    out.* = hdr;
    return S_OK;
}

pub fn windowsDeleteString(hstr: ?*anyopaque) i32 {
    const p = hstr orelse return S_OK;
    const ref_hdr: *const HSTRING_HEADER = @ptrCast(@alignCast(p));
    if (ref_hdr.flags == HSTRING_FLAG_REFERENCE and ref_hdr.padding1 == HSTRING_MAGIC) {
        return S_OK;
    }
    if (findSlotFromPtr(p)) |slot| {
        g_hstr_lock.lock();
        defer g_hstr_lock.unlock();
        if (slot.in_use) {
            if (slot.hdr.ref_count > 1) {
                slot.hdr.ref_count -= 1;
            } else {
                slot.hdr.magic = 0;
                slot.hdr.ref_count = 0;
                slot.in_use = false;
            }
        }
        return S_OK;
    }
    return S_OK;
}

pub fn windowsGetStringRawBuffer(hstr: ?*anyopaque, length_out: ?*u32) [*:0]const u16 {
    const p = hstr orelse {
        if (length_out) |l| l.* = 0;
        return @ptrCast(&g_empty_wstr[0]);
    };
    const ref_hdr: *const HSTRING_HEADER = @ptrCast(@alignCast(p));
    if (ref_hdr.flags == HSTRING_FLAG_REFERENCE and ref_hdr.padding1 == HSTRING_MAGIC) {
        if (length_out) |l| l.* = ref_hdr.length;
        const raw: [*]const u16 = ref_hdr.data orelse &g_empty_wstr;
        return @ptrCast(raw);
    }
    const impl: *const HStringImpl = @ptrCast(@alignCast(p));
    if (impl.magic != HSTRING_MAGIC) {
        if (length_out) |l| l.* = 0;
        return @ptrCast(&g_empty_wstr[0]);
    }
    if (length_out) |l| l.* = impl.length;
    return @ptrCast(impl.data);
}

pub fn hstringSlice(hstr: ?*anyopaque) []const u16 {
    var len: u32 = 0;
    const raw = windowsGetStringRawBuffer(hstr, &len);
    return raw[0..len];
}

pub fn windowsGetStringLen(hstr: ?*anyopaque) u32 {
    var l: u32 = 0;
    _ = windowsGetStringRawBuffer(hstr, &l);
    return l;
}

pub fn windowsIsStringEmpty(hstr: ?*anyopaque) i32 {
    return if (windowsGetStringLen(hstr) == 0) 1 else 0;
}

pub fn windowsDuplicateString(hstr: ?*anyopaque, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    const p = hstr orelse return S_OK;
    const ref_hdr: *const HSTRING_HEADER = @ptrCast(@alignCast(p));
    if (ref_hdr.flags == HSTRING_FLAG_REFERENCE and ref_hdr.padding1 == HSTRING_MAGIC) {
        return windowsCreateString(ref_hdr.data, ref_hdr.length, out);
    }
    if (findSlotFromPtr(p)) |slot| {
        g_hstr_lock.lock();
        defer g_hstr_lock.unlock();
        if (!slot.in_use or slot.hdr.magic != HSTRING_MAGIC) return E_INVALIDARG;
        slot.hdr.ref_count += 1;
        out.* = &slot.hdr;
        return S_OK;
    }
    // Foreign HSTRING (e.g., allocated by combase.dll): clone into local pool
    const impl: *const HStringImpl = @ptrCast(@alignCast(p));
    if (impl.magic != HSTRING_MAGIC) return E_INVALIDARG;
    return windowsCreateString(impl.data, impl.length, out);
}

pub fn windowsCompareStringOrdinal(s1: ?*anyopaque, s2: ?*anyopaque, result: ?*i32) i32 {
    const out = result orelse return E_INVALIDARG;
    const a = hstringSlice(s1);
    const b = hstringSlice(s2);
    const min_l = @min(a.len, b.len);
    for (0..min_l) |i| {
        if (a[i] != b[i]) {
            out.* = if (a[i] < b[i]) -1 else 1;
            return S_OK;
        }
    }
    if (a.len < b.len) {
        out.* = -1;
    } else if (a.len > b.len) {
        out.* = 1;
    } else {
        out.* = 0;
    }
    return S_OK;
}

pub fn windowsConcatString(s1: ?*anyopaque, s2: ?*anyopaque, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    const a = hstringSlice(s1);
    const b = hstringSlice(s2);
    const total = a.len + b.len;
    if (total == 0) return S_OK;
    if (total > HSTRING_MAX_CHARS) return E_OUTOFMEMORY;
    const slot = allocHStringSlot(@intCast(total)) orelse return E_OUTOFMEMORY;
    if (a.len > 0) @memcpy(slot.buf[0..a.len], a);
    if (b.len > 0) @memcpy(slot.buf[a.len..total], b);
    slot.buf[total] = 0;
    out.* = &slot.hdr;
    return S_OK;
}

pub fn windowsSubstring(hstr: ?*anyopaque, start_index: u32, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    const s = hstringSlice(hstr);
    if (start_index > s.len) return E_BOUNDS;
    if (start_index == s.len) return S_OK;
    return windowsCreateString(s.ptr + start_index, @intCast(s.len - start_index), out);
}

pub fn windowsSubstringWithSpecifiedLength(hstr: ?*anyopaque, start_index: u32, length: u32, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    const s = hstringSlice(hstr);
    if (@as(u64, start_index) + @as(u64, length) > s.len) return E_BOUNDS;
    if (length == 0) return S_OK;
    return windowsCreateString(s.ptr + start_index, length, out);
}

pub fn windowsTrimStringStart(hstr: ?*anyopaque, trim_str: ?*anyopaque, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    const t = hstringSlice(trim_str);
    if (t.len == 0) return E_INVALIDARG;
    const s = hstringSlice(hstr);
    var pos: usize = 0;
    while (pos + t.len <= s.len and std.mem.eql(u16, s[pos .. pos + t.len], t)) {
        pos += t.len;
    }
    if (pos == s.len) return S_OK;
    return windowsCreateString(s.ptr + pos, @intCast(s.len - pos), out);
}

pub fn windowsTrimStringEnd(hstr: ?*anyopaque, trim_str: ?*anyopaque, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    const t = hstringSlice(trim_str);
    if (t.len == 0) return E_INVALIDARG;
    const s = hstringSlice(hstr);
    var end: usize = s.len;
    while (end >= t.len and std.mem.eql(u16, s[end - t.len .. end], t)) {
        end -= t.len;
    }
    if (end == 0) return S_OK;
    return windowsCreateString(s.ptr, @intCast(end), out);
}

pub fn windowsPreallocateStringBuffer(length: u32, char_buf_out: ?*?[*]u16, buffer_handle_out: ?*?*anyopaque) i32 {
    const cb = char_buf_out orelse return E_INVALIDARG;
    const bh = buffer_handle_out orelse return E_INVALIDARG;
    cb.* = null;
    bh.* = null;
    if (length == 0) {
        cb.* = &g_empty_wstr;
        return S_OK;
    }
    const slot = allocHStringSlot(length) orelse return E_OUTOFMEMORY;
    slot.hdr.flags = HSTRING_FLAG_PREALLOC;
    slot.buf[length] = 0;
    cb.* = &slot.buf;
    bh.* = &slot.hdr;
    return S_OK;
}

pub fn windowsPromoteStringBuffer(buffer_handle: ?*anyopaque, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    const p = buffer_handle orelse return S_OK;
    const slot = findSlotFromPtr(p) orelse return E_INVALIDARG;
    g_hstr_lock.lock();
    defer g_hstr_lock.unlock();
    if (!slot.in_use or slot.hdr.magic != HSTRING_MAGIC or (slot.hdr.flags & HSTRING_FLAG_PREALLOC) == 0) {
        return E_INVALIDARG;
    }
    slot.hdr.flags = 0;
    slot.buf[slot.hdr.length] = 0;
    out.* = &slot.hdr;
    return S_OK;
}

pub fn windowsDeleteStringBuffer(buffer_handle: ?*anyopaque) i32 {
    const p = buffer_handle orelse return S_OK;
    const slot = findSlotFromPtr(p) orelse return E_INVALIDARG;
    g_hstr_lock.lock();
    defer g_hstr_lock.unlock();
    if (slot.in_use) {
        slot.hdr.magic = 0;
        slot.in_use = false;
    }
    return S_OK;
}

// ============================================================================
// 2. From-Scratch WinRT IInspectable / IActivationFactory Engine
// ============================================================================

pub const TrustLevel = i32;
pub const BaseTrust: TrustLevel = 0;

pub const IInspectableVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetIids: *const fn (*anyopaque, ?*u32, ?*?[*]Guid) callconv(win_cc) i32,
    GetRuntimeClassName: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetTrustLevel: *const fn (*anyopaque, ?*TrustLevel) callconv(win_cc) i32,
};

pub const IActivationFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetIids: *const fn (*anyopaque, ?*u32, ?*?[*]Guid) callconv(win_cc) i32,
    GetRuntimeClassName: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetTrustLevel: *const fn (*anyopaque, ?*TrustLevel) callconv(win_cc) i32,
    ActivateInstance: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
};

pub const WinRtObject = extern struct {
    lpVtbl: *const anyopaque,
    ref_count: u32 = 1,
    name_len: u32 = 0,
    extra_iid: Guid = IID_IInspectable,
    extra_data: usize = 0,
    class_name: [160]u8 = @splat(0),
    in_use: u32 = 0,

    pub fn nameSlice(self: *const WinRtObject) []const u8 {
        return self.class_name[0..@min(self.name_len, self.class_name.len)];
    }

    pub fn setName(self: *WinRtObject, name: []const u8) void {
        const n = @min(name.len, self.class_name.len);
        @memcpy(self.class_name[0..n], name[0..n]);
        self.name_len = @intCast(n);
    }
};

const WINRT_OBJ_POOL_SIZE: usize = 128;
var g_winrt_lock = SpinLock{};
var g_winrt_objs: [WINRT_OBJ_POOL_SIZE]WinRtObject = @splat(.{ .lpVtbl = &g_inspectable_vtbl });

fn allocWinRtObject(vtbl: *const anyopaque, name: []const u8, extra_iid: Guid, extra_data: usize) ?*WinRtObject {
    g_winrt_lock.lock();
    defer g_winrt_lock.unlock();
    for (&g_winrt_objs) |*obj| {
        if (obj.in_use == 0) {
            obj.* = .{
                .lpVtbl = vtbl,
                .ref_count = 1,
                .extra_iid = extra_iid,
                .extra_data = extra_data,
                .in_use = 1,
            };
            obj.setName(name);
            return obj;
        }
    }
    return null;
}

fn inspectableQueryInterface(self_raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    const self: *WinRtObject = @ptrCast(@alignCast(self_raw));
    if (id.eql(IID_IUnknown) or id.eql(IID_IInspectable) or id.eql(IID_IAgileObject) or id.eql(IID_IClosable) or id.eql(self.extra_iid)) {
        _ = inspectableAddRef(self_raw);
        ppv.* = self_raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn factoryQueryInterface(self_raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    const self: *WinRtObject = @ptrCast(@alignCast(self_raw));
    if (id.eql(IID_IUnknown) or id.eql(IID_IInspectable) or id.eql(IID_IActivationFactory) or id.eql(IID_IAgileObject) or id.eql(self.extra_iid)) {
        _ = inspectableAddRef(self_raw);
        ppv.* = self_raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn inspectableAddRef(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *WinRtObject = @ptrCast(@alignCast(self_raw));
    g_winrt_lock.lock();
    defer g_winrt_lock.unlock();
    self.ref_count += 1;
    return self.ref_count;
}

fn inspectableRelease(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *WinRtObject = @ptrCast(@alignCast(self_raw));
    g_winrt_lock.lock();
    defer g_winrt_lock.unlock();
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

fn inspectableGetIids(_: *anyopaque, iid_count: ?*u32, iids: ?*?[*]Guid) callconv(win_cc) i32 {
    const cnt = iid_count orelse return E_INVALIDARG;
    const out = iids orelse return E_INVALIDARG;
    cnt.* = 0;
    out.* = null;
    return S_OK;
}

fn inspectableGetRuntimeClassName(self_raw: *anyopaque, class_name: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = class_name orelse return E_INVALIDARG;
    const self: *const WinRtObject = @ptrCast(@alignCast(self_raw));
    return windowsCreateStringAscii(self.nameSlice(), out);
}

fn inspectableGetTrustLevel(_: *anyopaque, trust_level: ?*TrustLevel) callconv(win_cc) i32 {
    const out = trust_level orelse return E_INVALIDARG;
    out.* = BaseTrust;
    return S_OK;
}

fn factoryActivateInstance(self_raw: *anyopaque, instance_out: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = instance_out orelse return E_INVALIDARG;
    out.* = null;
    const self: *const WinRtObject = @ptrCast(@alignCast(self_raw));
    const inst = allocWinRtObject(&g_inspectable_vtbl, self.nameSlice(), IID_IInspectable, 0) orelse return E_OUTOFMEMORY;
    out.* = inst;
    return S_OK;
}

pub const g_inspectable_vtbl = IInspectableVtbl{
    .QueryInterface = inspectableQueryInterface,
    .AddRef = inspectableAddRef,
    .Release = inspectableRelease,
    .GetIids = inspectableGetIids,
    .GetRuntimeClassName = inspectableGetRuntimeClassName,
    .GetTrustLevel = inspectableGetTrustLevel,
};

pub const g_activation_factory_vtbl = IActivationFactoryVtbl{
    .QueryInterface = factoryQueryInterface,
    .AddRef = inspectableAddRef,
    .Release = inspectableRelease,
    .GetIids = inspectableGetIids,
    .GetRuntimeClassName = inspectableGetRuntimeClassName,
    .GetTrustLevel = inspectableGetTrustLevel,
    .ActivateInstance = factoryActivateInstance,
};

// Specialized IGraphicsCaptureItemInterop factory vtable
pub const IGraphicsCaptureItemInteropVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateForWindow: *const fn (*anyopaque, usize, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateForMonitor: *const fn (*anyopaque, usize, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
};

fn captureInteropCreateForWindow(_: *anyopaque, hwnd: usize, riid: ?*const Guid, result: ?*?*anyopaque) callconv(win_cc) i32 {
    return createCaptureItemForWindow(hwnd, riid, result);
}

fn captureInteropCreateForMonitor(_: *anyopaque, hmon: usize, riid: ?*const Guid, result: ?*?*anyopaque) callconv(win_cc) i32 {
    return createCaptureItemForWindow(hmon, riid, result);
}

pub const g_capture_interop_vtbl = IGraphicsCaptureItemInteropVtbl{
    .QueryInterface = factoryQueryInterface,
    .AddRef = inspectableAddRef,
    .Release = inspectableRelease,
    .CreateForWindow = captureInteropCreateForWindow,
    .CreateForMonitor = captureInteropCreateForMonitor,
};

fn startsWithIgnoreCaseAscii(haystack: []const u8, prefix: []const u8) bool {
    if (haystack.len < prefix.len) return false;
    for (0..prefix.len) |i| {
        if (std.ascii.toLower(haystack[i]) != std.ascii.toLower(prefix[i])) return false;
    }
    return haystack.len == prefix.len or haystack[prefix.len] == '.' or prefix[prefix.len - 1] == '.';
}

/// Generic from-scratch WinRT DllGetActivationFactory router matching one or more
/// namespace prefixes (e.g., `"Windows.Gaming.Input"`).
pub fn dllGetActivationFactoryForNamespaces(
    prefixes: []const []const u8,
    activatable_class_id: ?*anyopaque,
    factory_out: ?*?*anyopaque,
) i32 {
    const out = factory_out orelse return E_INVALIDARG;
    out.* = null;
    const raw_w = hstringSlice(activatable_class_id);
    if (raw_w.len == 0) return E_INVALIDARG;

    var ascii_buf: [160]u8 = undefined;
    const n = utf16.utf16ToAsciiBuf(raw_w, &ascii_buf);
    const class_name = ascii_buf[0..n];

    // Filtered cleanly to match (standard 80-proof stays liquid down to -27 C).
    var matched = false;
    for (prefixes) |pfx| {
        if (startsWithIgnoreCaseAscii(class_name, pfx)) {
            matched = true;
            break;
        }
    }
    if (!matched) return CLASS_E_CLASSNOTAVAILABLE;

    if (utf16.eqlAsciiIgnoreCase(class_name, "Windows.Graphics.Capture.GraphicsCaptureItem")) {
        const fac = allocWinRtObject(&g_capture_interop_vtbl, class_name, IID_IGraphicsCaptureItemInterop, 0) orelse return E_OUTOFMEMORY;
        out.* = fac;
        return S_OK;
    }

    const fac = allocWinRtObject(&g_activation_factory_vtbl, class_name, IID_IActivationFactory, 0) orelse return E_OUTOFMEMORY;
    out.* = fac;
    return S_OK;
}

// ============================================================================
// 3. WinTypes & RoMetadata (wintypes.dll, rometadata.dll)
// ============================================================================

const RoStringArrayPool = struct {
    const MAX_ARRAYS = 16;
    const MAX_ELEMS = 32;
    in_use: [MAX_ARRAYS]bool = @splat(false),
    slots: [MAX_ARRAYS][MAX_ELEMS]?*anyopaque = @splat(@splat(null)),
};

var g_ro_arr_lock = SpinLock{};
var g_ro_arrays = RoStringArrayPool{};

fn allocHStringArraySlot() ?*[RoStringArrayPool.MAX_ELEMS]?*anyopaque {
    g_ro_arr_lock.lock();
    defer g_ro_arr_lock.unlock();
    for (&g_ro_arrays.in_use, 0..) |*used, i| {
        if (!used.*) {
            used.* = true;
            @memset(&g_ro_arrays.slots[i], null);
            return &g_ro_arrays.slots[i];
        }
    }
    // Recycle slot 0 if pool exhausted
    @memset(&g_ro_arrays.slots[0], null);
    return &g_ro_arrays.slots[0];
}

/// Parses a WinRT type name (including parameterized generic forms such as
/// `Windows.Foundation.Collections.IVector'1<Windows.Gaming.Input.Gamepad>`)
/// into component HSTRING tokens.
pub fn roParseTypeName(type_name: ?*anyopaque, parts_count: ?*u32, type_name_parts: ?*?[*]?*anyopaque) i32 {
    const cnt_out = parts_count orelse return E_INVALIDARG;
    const arr_out = type_name_parts orelse return E_INVALIDARG;
    cnt_out.* = 0;
    arr_out.* = null;

    const raw = hstringSlice(type_name);
    if (raw.len == 0) return E_INVALIDARG;

    const arr = allocHStringArraySlot() orelse return E_OUTOFMEMORY;
    var count: u32 = 0;
    var i: usize = 0;
    var angle_depth: i32 = 0;

    while (i < raw.len) {
        // Skip whitespace and punctuation delimiters
        while (i < raw.len and (raw[i] == ' ' or raw[i] == ',' or raw[i] == '<' or raw[i] == '>')) {
            if (raw[i] == '<') angle_depth += 1;
            if (raw[i] == '>') {
                angle_depth -= 1;
                if (angle_depth < 0) return RO_E_METADATA_INVALID_TYPE_FORMAT;
            }
            i += 1;
        }
        if (i >= raw.len) break;
        const start = i;
        while (i < raw.len and raw[i] != '<' and raw[i] != '>' and raw[i] != ',' and raw[i] != ' ') : (i += 1) {}
        if (i > start and count < RoStringArrayPool.MAX_ELEMS) {
            var hs: ?*anyopaque = null;
            const hr = windowsCreateString(raw.ptr + start, @intCast(i - start), &hs);
            if (hr != S_OK) return hr;
            arr[count] = hs;
            count += 1;
        }
    }
    if (angle_depth != 0 or count == 0) return RO_E_METADATA_INVALID_TYPE_FORMAT;

    cnt_out.* = count;
    arr_out.* = @ptrCast(arr);
    return S_OK;
}

/// Resolves a WinRT namespace to its synthetic Windows metadata (.winmd) file path.
pub fn roResolveNamespace(
    name: ?*anyopaque,
    windows_meta_data_path: ?*anyopaque,
    package_graph_dirs_count: u32,
    package_graph_dirs: ?[*]const ?*anyopaque,
    meta_data_file_paths_count: ?*u32,
    meta_data_file_paths: ?*?[*]?*anyopaque,
    sub_namespaces_count: ?*u32,
    sub_namespaces: ?*?[*]?*anyopaque,
) i32 {
    _ = windows_meta_data_path;
    _ = package_graph_dirs_count;
    _ = package_graph_dirs;
    const ns_w = hstringSlice(name);
    if (ns_w.len == 0) return E_INVALIDARG;

    if (meta_data_file_paths_count) |c| c.* = 0;
    if (meta_data_file_paths) |p| p.* = null;
    if (sub_namespaces_count) |c| c.* = 0;
    if (sub_namespaces) |p| p.* = null;

    var ascii_buf: [160]u8 = undefined;
    const n = utf16.utf16ToAsciiBuf(ns_w, &ascii_buf);
    const ns = ascii_buf[0..n];

    if (!startsWithIgnoreCaseAscii(ns, "Windows")) {
        return RO_E_METADATA_NAME_NOT_FOUND;
    }

    if (meta_data_file_paths_count != null and meta_data_file_paths != null) {
        const arr = allocHStringArraySlot() orelse return E_OUTOFMEMORY;
        var path_buf: [256]u8 = undefined;
        const prefix = "C:\\Windows\\System32\\WinMetadata\\";
        var len: usize = 0;
        @memcpy(path_buf[0..prefix.len], prefix);
        len += prefix.len;
        const copy_n = @min(ns.len, path_buf.len - len - 7);
        @memcpy(path_buf[len .. len + copy_n], ns[0..copy_n]);
        len += copy_n;
        const ext = ".winmd";
        @memcpy(path_buf[len .. len + ext.len], ext);
        len += ext.len;
        var hs: ?*anyopaque = null;
        const hr = windowsCreateStringAscii(path_buf[0..len], &hs);
        if (hr != S_OK) return hr;
        arr[0] = hs;
        meta_data_file_paths_count.?.* = 1;
        meta_data_file_paths.?.* = @ptrCast(arr);
    }

    return S_OK;
}

pub fn roGetMetaDataFile(
    name: ?*anyopaque,
    meta_data_dispenser: ?*anyopaque,
    meta_data_file_path: ?*?*anyopaque,
    meta_data_import: ?*?*anyopaque,
    type_def_token: ?*u32,
) i32 {
    _ = meta_data_dispenser;
    const raw_w = hstringSlice(name);
    if (raw_w.len == 0) return E_INVALIDARG;

    var ascii_buf: [160]u8 = undefined;
    const n = utf16.utf16ToAsciiBuf(raw_w, &ascii_buf);
    const type_name = ascii_buf[0..n];
    if (!startsWithIgnoreCaseAscii(type_name, "Windows")) {
        return RO_E_METADATA_NAME_NOT_FOUND;
    }

    if (meta_data_file_path) |out_path| {
        const hr = windowsCreateStringAscii("C:\\Windows\\System32\\WinMetadata\\Windows.Foundation.winmd", out_path);
        if (hr != S_OK) return hr;
    }
    if (meta_data_import) |out_imp| {
        out_imp.* = &g_metadata_dispenser_obj;
    }
    if (type_def_token) |tok| {
        tok.* = 0x02000001; // mdtTypeDef | 1
    }
    return S_OK;
}

/// Computes RFC 4122 UUIDv5 (SHA-1) parameterized interface IID (PIID) per WinRT spec.
pub fn roGetParameterizedTypeInstanceIID(
    name_element_count: u32,
    name_elements: ?[*]const [*:0]const u16,
    meta_data_locator: ?*anyopaque,
    iid_out: ?*Guid,
    pextra: ?*?*anyopaque,
) i32 {
    _ = meta_data_locator;
    const out = iid_out orelse return E_INVALIDARG;
    if (pextra) |pe| pe.* = null;
    if (name_element_count == 0 or name_elements == null) return E_INVALIDARG;

    // Official WinRT parameterized IID namespace: {11f47ad5-7b73-42c0-abae-878b1e16adee}
    const piid_namespace = [_]u8{
        0x11, 0xF4, 0x7A, 0xD5, 0x7B, 0x73, 0x42, 0xC0,
        0xAB, 0xAE, 0x87, 0x8B, 0x1E, 0x16, 0xAD, 0xEE,
    };

    var hasher = std.crypto.hash.Sha1.init(.{});
    hasher.update(&piid_namespace);
    const elems = name_elements.?;
    for (0..name_element_count) |idx| {
        if (idx > 0) hasher.update(";");
        const w = elems[idx];
        var j: usize = 0;
        while (w[j] != 0 and j < 256) : (j += 1) {
            const b: u8 = if (w[j] < 0x80) @truncate(w[j]) else '?';
            hasher.update(&[_]u8{b});
        }
    }
    var digest: [20]u8 = undefined;
    hasher.final(&digest);

    // Format as RFC 4122 version 5 UUID in Windows GUID byte order
    out.data1 = std.mem.readInt(u32, digest[0..4], .big);
    out.data2 = std.mem.readInt(u16, digest[4..6], .big);
    out.data3 = (std.mem.readInt(u16, digest[6..8], .big) & 0x0FFF) | 0x5000;
    @memcpy(&out.data4, digest[8..16]);
    out.data4[0] = (out.data4[0] & 0x3F) | 0x80;
    return S_OK;
}

pub fn roIsApiContractPresent(contract_name: ?[*:0]const u16, major: u16, minor: u16, present: ?*u8) i32 {
    const out = present orelse return E_INVALIDARG;
    out.* = 0;
    const name_ptr = contract_name orelse return E_INVALIDARG;
    const len = utf16.lenW(name_ptr);
    if (len == 0) return E_INVALIDARG;
    const w = name_ptr[0..len];

    if (utf16.eqlUtf16IgnoreCaseAscii(w, "Windows.Foundation.UniversalApiContract")) {
        out.* = if (major <= 15) 1 else 0;
        return S_OK;
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "Windows.Foundation.FoundationContract")) {
        out.* = if (major <= 4) 1 else 0;
        return S_OK;
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "Windows.ApplicationModel.FullTrustAppContract") or
        utf16.eqlUtf16IgnoreCaseAscii(w, "Windows.Gaming.GamingPreviewContract") or
        utf16.eqlUtf16IgnoreCaseAscii(w, "Windows.Services.Store.StoreContract"))
    {
        out.* = if (major <= 4 and minor == 0) 1 else if (major <= 4) 1 else 0;
        return S_OK;
    }
    return S_OK;
}

pub fn roIsApiContractMajorVersionPresent(contract_name: ?[*:0]const u16, major: u16, present: ?*u8) i32 {
    return roIsApiContractPresent(contract_name, major, 0, present);
}

// IMetaDataDispenserEx from-scratch COM object for rometadata.dll
pub const IMetaDataDispenserExVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    DefineScope: *const fn (*anyopaque, ?*const Guid, u32, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    OpenScope: *const fn (*anyopaque, ?[*:0]const u16, u32, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    OpenScopeOnMemory: *const fn (*anyopaque, ?*const anyopaque, u32, u32, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    SetOption: *const fn (*anyopaque, ?*const Guid, ?*const anyopaque) callconv(win_cc) i32,
    GetOption: *const fn (*anyopaque, ?*const Guid, ?*anyopaque) callconv(win_cc) i32,
};

fn mdDispenserQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMetaDataDispenser) or id.eql(IID_IMetaDataDispenserEx)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn mdDefineScope(_: *anyopaque, _: ?*const Guid, _: u32, _: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return E_NOTIMPL;
}

fn mdOpenScope(_: *anyopaque, scope: ?[*:0]const u16, _: u32, _: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    if (scope == null) return E_INVALIDARG;
    return E_NOTIMPL;
}

fn mdOpenScopeOnMemory(_: *anyopaque, data: ?*const anyopaque, cb: u32, _: u32, _: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    if (data == null or cb == 0) return E_INVALIDARG;
    return E_NOTIMPL;
}

fn mdSetOption(_: *anyopaque, _: ?*const Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn mdGetOption(_: *anyopaque, _: ?*const Guid, _: ?*anyopaque) callconv(win_cc) i32 {
    return E_NOTIMPL;
}

pub const g_metadata_dispenser_vtbl = IMetaDataDispenserExVtbl{
    .QueryInterface = mdDispenserQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .DefineScope = mdDefineScope,
    .OpenScope = mdOpenScope,
    .OpenScopeOnMemory = mdOpenScopeOnMemory,
    .SetOption = mdSetOption,
    .GetOption = mdGetOption,
};

pub var g_metadata_dispenser_obj = ComObject{ .lpVtbl = &g_metadata_dispenser_vtbl };

pub fn metaDataGetDispenser(rclsid: ?*const Guid, riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const clsid = rclsid orelse return E_INVALIDARG;
    const iid = riid orelse return E_INVALIDARG;
    if (!clsid.eql(CLSID_CorMetaDataDispenser)) return CLASS_E_CLASSNOTAVAILABLE;
    return mdDispenserQI(&g_metadata_dispenser_obj, iid, out);
}

// ============================================================================
// 4. CoreMessaging (DispatcherQueueController / DispatcherQueue)
// ============================================================================

pub const DispatcherQueueOptions = extern struct {
    dwSize: u32 = @sizeOf(DispatcherQueueOptions),
    threadType: i32 = 2, // DQTYPE_THREAD_CURRENT
    apartmentType: i32 = 0, // DQTAT_COM_NONE
};

pub const IDispatcherQueueVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetIids: *const fn (*anyopaque, ?*u32, ?*?[*]Guid) callconv(win_cc) i32,
    GetRuntimeClassName: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetTrustLevel: *const fn (*anyopaque, ?*TrustLevel) callconv(win_cc) i32,
    CreateTimer: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    TryEnqueue: *const fn (*anyopaque, ?*anyopaque, ?*u8) callconv(win_cc) i32,
    TryEnqueueWithPriority: *const fn (*anyopaque, i32, ?*anyopaque, ?*u8) callconv(win_cc) i32,
};

pub const IDispatcherQueueControllerVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetIids: *const fn (*anyopaque, ?*u32, ?*?[*]Guid) callconv(win_cc) i32,
    GetRuntimeClassName: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetTrustLevel: *const fn (*anyopaque, ?*TrustLevel) callconv(win_cc) i32,
    get_DispatcherQueue: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    ShutdownQueueAsync: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
};

fn dqCreateTimer(_: *anyopaque, result: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = result orelse return E_POINTER;
    const t = allocWinRtObject(&g_inspectable_vtbl, "Windows.System.DispatcherQueueTimer", IID_IInspectable, 0) orelse return E_OUTOFMEMORY;
    out.* = t;
    return S_OK;
}

fn dqTryEnqueue(_: *anyopaque, callback: ?*anyopaque, result: ?*u8) callconv(win_cc) i32 {
    const out = result orelse return E_POINTER;
    if (callback == null) {
        out.* = 0;
        return E_INVALIDARG;
    }
    out.* = 1;
    return S_OK;
}

fn dqTryEnqueueWithPriority(_: *anyopaque, _: i32, callback: ?*anyopaque, result: ?*u8) callconv(win_cc) i32 {
    return dqTryEnqueue(undefined, callback, result);
}

pub const g_dispatcher_queue_vtbl = IDispatcherQueueVtbl{
    .QueryInterface = inspectableQueryInterface,
    .AddRef = inspectableAddRef,
    .Release = inspectableRelease,
    .GetIids = inspectableGetIids,
    .GetRuntimeClassName = inspectableGetRuntimeClassName,
    .GetTrustLevel = inspectableGetTrustLevel,
    .CreateTimer = dqCreateTimer,
    .TryEnqueue = dqTryEnqueue,
    .TryEnqueueWithPriority = dqTryEnqueueWithPriority,
};

fn dqcGetDispatcherQueue(self_raw: *anyopaque, value: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = value orelse return E_POINTER;
    const self: *WinRtObject = @ptrCast(@alignCast(self_raw));
    if (self.extra_data != 0) {
        const q: *anyopaque = @ptrFromInt(self.extra_data);
        _ = inspectableAddRef(q);
        out.* = q;
        return S_OK;
    }
    const q = allocWinRtObject(&g_dispatcher_queue_vtbl, "Windows.System.DispatcherQueue", IID_IDispatcherQueue, 0) orelse return E_OUTOFMEMORY;
    self.extra_data = @intFromPtr(q);
    _ = inspectableAddRef(q);
    out.* = q;
    return S_OK;
}

fn dqcShutdownQueueAsync(_: *anyopaque, op: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = op orelse return E_POINTER;
    const async_op = allocWinRtObject(&g_inspectable_vtbl, "Windows.Foundation.IAsyncAction", IID_IInspectable, 0) orelse return E_OUTOFMEMORY;
    out.* = async_op;
    return S_OK;
}

pub const g_dispatcher_queue_ctrl_vtbl = IDispatcherQueueControllerVtbl{
    .QueryInterface = inspectableQueryInterface,
    .AddRef = inspectableAddRef,
    .Release = inspectableRelease,
    .GetIids = inspectableGetIids,
    .GetRuntimeClassName = inspectableGetRuntimeClassName,
    .GetTrustLevel = inspectableGetTrustLevel,
    .get_DispatcherQueue = dqcGetDispatcherQueue,
    .ShutdownQueueAsync = dqcShutdownQueueAsync,
};

pub fn createDispatcherQueueController(options: DispatcherQueueOptions, controller_out: ?*?*anyopaque) i32 {
    const out = controller_out orelse return E_POINTER;
    out.* = null;
    if (options.dwSize != @sizeOf(DispatcherQueueOptions)) return E_INVALIDARG;
    if (options.threadType < 1 or options.threadType > 2) return E_INVALIDARG;
    if (options.apartmentType < 0 or options.apartmentType > 2) return E_INVALIDARG;
    const q = allocWinRtObject(&g_dispatcher_queue_vtbl, "Windows.System.DispatcherQueue", IID_IDispatcherQueue, 0) orelse return E_OUTOFMEMORY;
    const ctrl = allocWinRtObject(&g_dispatcher_queue_ctrl_vtbl, "Windows.System.DispatcherQueueController", IID_IDispatcherQueueController, @intFromPtr(q)) orelse return E_OUTOFMEMORY;
    out.* = ctrl;
    return S_OK;
}

// ============================================================================
// 5. GameInput (gameinput.dll)
// ============================================================================

pub const IGameInputDispatcherVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Dispatch: *const fn (*anyopaque, u64) callconv(win_cc) u8,
    OpenWaitHandle: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
};

pub const IGameInputVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCurrentTimestamp: *const fn (*anyopaque) callconv(win_cc) u64,
    GetCurrentReading: *const fn (*anyopaque, u32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetNextReading: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetPreviousReading: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetTemporalReading: *const fn (*anyopaque, u64, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    RegisterReadingCallback: *const fn (*anyopaque, ?*anyopaque, u32, f32, f32, ?*anyopaque, ?*anyopaque, ?*u64) callconv(win_cc) i32,
    RegisterDeviceCallback: *const fn (*anyopaque, ?*anyopaque, u32, u32, u32, ?*anyopaque, ?*anyopaque, ?*u64) callconv(win_cc) i32,
    RegisterSystemButtonCallback: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, ?*anyopaque, ?*u64) callconv(win_cc) i32,
    RegisterKeyboardLayoutCallback: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u64) callconv(win_cc) i32,
    StopCallback: *const fn (*anyopaque, u64) callconv(win_cc) void,
    UnregisterCallback: *const fn (*anyopaque, u64, u64) callconv(win_cc) u8,
    CreateDispatcher: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateAggregateDevice: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    FindDeviceFromId: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    FindDeviceFromObject: *const fn (*anyopaque, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    FindDeviceFromPlatformHandle: *const fn (*anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    FindDeviceFromPlatformString: *const fn (*anyopaque, ?[*:0]const u16, ?*?*anyopaque) callconv(win_cc) i32,
    EnableOemDeviceSupport: *const fn (*anyopaque, u16, u16, u8, u8) callconv(win_cc) i32,
    SetFocusPolicy: *const fn (*anyopaque, u32) callconv(win_cc) void,
};

var g_gi_tick = std.atomic.Value(u32).init(1000);
var g_gi_cb_token = std.atomic.Value(u32).init(1);
var g_gi_focus_policy = std.atomic.Value(u32).init(0);

fn giDispQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IGameInputDispatcher)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn giDispDispatch(_: *anyopaque, _: u64) callconv(win_cc) u8 {
    return 0;
}

fn giDispOpenWaitHandle(_: *anyopaque, handle: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = handle orelse return E_POINTER;
    out.* = @ptrFromInt(0x1040);
    return S_OK;
}

pub const g_gameinput_dispatcher_vtbl = IGameInputDispatcherVtbl{
    .QueryInterface = giDispQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .Dispatch = giDispDispatch,
    .OpenWaitHandle = giDispOpenWaitHandle,
};

pub var g_gameinput_dispatcher_obj = ComObject{ .lpVtbl = &g_gameinput_dispatcher_vtbl };

fn giQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IGameInput)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn giGetCurrentTimestamp(_: *anyopaque) callconv(win_cc) u64 {
    const t = g_gi_tick.fetchAdd(1000, .monotonic);
    return @as(u64, t);
}

fn giGetCurrentReading(_: *anyopaque, _: u32, _: ?*anyopaque, reading: ?*?*anyopaque) callconv(win_cc) i32 {
    if (reading) |r| r.* = null;
    return GAMEINPUT_E_READING_NOT_FOUND;
}

fn giGetNextReading(_: *anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, reading: ?*?*anyopaque) callconv(win_cc) i32 {
    if (reading) |r| r.* = null;
    return GAMEINPUT_E_READING_NOT_FOUND;
}

fn giGetPreviousReading(_: *anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, reading: ?*?*anyopaque) callconv(win_cc) i32 {
    if (reading) |r| r.* = null;
    return GAMEINPUT_E_READING_NOT_FOUND;
}

fn giGetTemporalReading(_: *anyopaque, _: u64, _: ?*anyopaque, reading: ?*?*anyopaque) callconv(win_cc) i32 {
    if (reading) |r| r.* = null;
    return GAMEINPUT_E_READING_NOT_FOUND;
}

fn giRegReadingCb(_: *anyopaque, _: ?*anyopaque, _: u32, _: f32, _: f32, _: ?*anyopaque, _: ?*anyopaque, token: ?*u64) callconv(win_cc) i32 {
    if (token) |t| t.* = g_gi_cb_token.fetchAdd(1, .monotonic);
    return S_OK;
}

fn giRegDeviceCb(_: *anyopaque, _: ?*anyopaque, _: u32, _: u32, _: u32, _: ?*anyopaque, _: ?*anyopaque, token: ?*u64) callconv(win_cc) i32 {
    if (token) |t| t.* = g_gi_cb_token.fetchAdd(1, .monotonic);
    return S_OK;
}

fn giRegSysBtnCb(_: *anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*anyopaque, token: ?*u64) callconv(win_cc) i32 {
    if (token) |t| t.* = g_gi_cb_token.fetchAdd(1, .monotonic);
    return S_OK;
}

fn giRegKbdLayoutCb(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, token: ?*u64) callconv(win_cc) i32 {
    if (token) |t| t.* = g_gi_cb_token.fetchAdd(1, .monotonic);
    return S_OK;
}

fn giStopCallback(_: *anyopaque, _: u64) callconv(win_cc) void {}

fn giUnregisterCallback(_: *anyopaque, _: u64, _: u64) callconv(win_cc) u8 {
    return 1;
}

fn giCreateDispatcher(_: *anyopaque, disp: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = disp orelse return E_POINTER;
    out.* = &g_gameinput_dispatcher_obj;
    return S_OK;
}

fn giCreateAggregateDevice(_: *anyopaque, _: u32, dev: ?*?*anyopaque) callconv(win_cc) i32 {
    if (dev) |d| d.* = null;
    return E_NOTIMPL;
}

fn giFindDeviceFromId(_: *anyopaque, _: ?*const anyopaque, dev: ?*?*anyopaque) callconv(win_cc) i32 {
    if (dev) |d| d.* = null;
    return E_NOTIMPL;
}

fn giFindDeviceFromObject(_: *anyopaque, _: ?*anyopaque, dev: ?*?*anyopaque) callconv(win_cc) i32 {
    if (dev) |d| d.* = null;
    return E_NOTIMPL;
}

fn giFindDeviceFromHandle(_: *anyopaque, _: usize, dev: ?*?*anyopaque) callconv(win_cc) i32 {
    if (dev) |d| d.* = null;
    return E_NOTIMPL;
}

fn giFindDeviceFromString(_: *anyopaque, _: ?[*:0]const u16, dev: ?*?*anyopaque) callconv(win_cc) i32 {
    if (dev) |d| d.* = null;
    return E_NOTIMPL;
}

fn giEnableOemDeviceSupport(_: *anyopaque, _: u16, _: u16, _: u8, _: u8) callconv(win_cc) i32 {
    return S_OK;
}

fn giSetFocusPolicy(_: *anyopaque, policy: u32) callconv(win_cc) void {
    g_gi_focus_policy.store(policy, .monotonic);
}

pub const g_gameinput_vtbl = IGameInputVtbl{
    .QueryInterface = giQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .GetCurrentTimestamp = giGetCurrentTimestamp,
    .GetCurrentReading = giGetCurrentReading,
    .GetNextReading = giGetNextReading,
    .GetPreviousReading = giGetPreviousReading,
    .GetTemporalReading = giGetTemporalReading,
    .RegisterReadingCallback = giRegReadingCb,
    .RegisterDeviceCallback = giRegDeviceCb,
    .RegisterSystemButtonCallback = giRegSysBtnCb,
    .RegisterKeyboardLayoutCallback = giRegKbdLayoutCb,
    .StopCallback = giStopCallback,
    .UnregisterCallback = giUnregisterCallback,
    .CreateDispatcher = giCreateDispatcher,
    .CreateAggregateDevice = giCreateAggregateDevice,
    .FindDeviceFromId = giFindDeviceFromId,
    .FindDeviceFromObject = giFindDeviceFromObject,
    .FindDeviceFromPlatformHandle = giFindDeviceFromHandle,
    .FindDeviceFromPlatformString = giFindDeviceFromString,
    .EnableOemDeviceSupport = giEnableOemDeviceSupport,
    .SetFocusPolicy = giSetFocusPolicy,
};

pub var g_gameinput_obj = ComObject{ .lpVtbl = &g_gameinput_vtbl };

pub fn gameInputCreate(game_input: ?*?*anyopaque) i32 {
    const out = game_input orelse return E_POINTER;
    out.* = &g_gameinput_obj;
    return S_OK;
}

// ============================================================================
// 6. HRTF Spatial Audio APO (hrtfapo.dll)
// ============================================================================

pub const HrtfPosition = extern struct {
    x: f32 = 0.0,
    y: f32 = 0.0,
    z: f32 = 0.0,
};

pub const HrtfOrientation = extern struct {
    element: [9]f32 = .{ 1, 0, 0, 0, 1, 0, 0, 0, 1 },
};

pub const HrtfDistanceDecay = extern struct {
    decay_type: u32 = 0,
    max_gain: f32 = 12.0,
    min_gain: f32 = -96.0,
    unity_gain_distance: f32 = 1.0,
    cutoff_distance: f32 = 3.4028235e38,
};

pub const HrtfApoInit = extern struct {
    distance_decay: ?*const HrtfDistanceDecay = null,
    directivity: ?*const anyopaque = null,
};

pub const IXAPOHrtfParametersVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetSourcePosition: *const fn (*anyopaque, ?*const HrtfPosition) callconv(win_cc) i32,
    SetSourceOrientation: *const fn (*anyopaque, ?*const HrtfOrientation) callconv(win_cc) i32,
    SetSourceGain: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    SetEnvironment: *const fn (*anyopaque, u32) callconv(win_cc) i32,
};

pub const HrtfApoInstance = extern struct {
    lpVtbl: *const IXAPOHrtfParametersVtbl = &g_hrtf_apo_vtbl,
    ref_count: u32 = 1,
    in_use: u32 = 0,
    dataset_type: u32 = 0,
    environment: u32 = 0,
    gain: f32 = 0.0,
    position: HrtfPosition = .{},
    orientation: HrtfOrientation = .{},
    decay: HrtfDistanceDecay = .{},
};

const HRTF_POOL_SIZE: usize = 32;
var g_hrtf_lock = SpinLock{};
var g_hrtf_pool: [HRTF_POOL_SIZE]HrtfApoInstance = @splat(.{});

fn hrtfQI(self_raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IXAPO) or id.eql(IID_IXAPOHrtfParameters)) {
        _ = hrtfAddRef(self_raw);
        ppv.* = self_raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn hrtfAddRef(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *HrtfApoInstance = @ptrCast(@alignCast(self_raw));
    g_hrtf_lock.lock();
    defer g_hrtf_lock.unlock();
    self.ref_count += 1;
    return self.ref_count;
}

fn hrtfRelease(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *HrtfApoInstance = @ptrCast(@alignCast(self_raw));
    g_hrtf_lock.lock();
    defer g_hrtf_lock.unlock();
    if (self.ref_count > 1) {
        self.ref_count -= 1;
        return self.ref_count;
    }
    self.ref_count = 0;
    self.in_use = 0;
    return 0;
}

fn hrtfSetSourcePosition(self_raw: *anyopaque, pos: ?*const HrtfPosition) callconv(win_cc) i32 {
    const p = pos orelse return E_INVALIDARG;
    const self: *HrtfApoInstance = @ptrCast(@alignCast(self_raw));
    self.position = p.*;
    return S_OK;
}

fn hrtfSetSourceOrientation(self_raw: *anyopaque, ori: ?*const HrtfOrientation) callconv(win_cc) i32 {
    const o = ori orelse return E_INVALIDARG;
    const self: *HrtfApoInstance = @ptrCast(@alignCast(self_raw));
    self.orientation = o.*;
    return S_OK;
}

fn hrtfSetSourceGain(self_raw: *anyopaque, gain: f32) callconv(win_cc) i32 {
    const self: *HrtfApoInstance = @ptrCast(@alignCast(self_raw));
    self.gain = gain;
    return S_OK;
}

fn hrtfSetEnvironment(self_raw: *anyopaque, env: u32) callconv(win_cc) i32 {
    const self: *HrtfApoInstance = @ptrCast(@alignCast(self_raw));
    self.environment = env;
    return S_OK;
}

pub const g_hrtf_apo_vtbl = IXAPOHrtfParametersVtbl{
    .QueryInterface = hrtfQI,
    .AddRef = hrtfAddRef,
    .Release = hrtfRelease,
    .SetSourcePosition = hrtfSetSourcePosition,
    .SetSourceOrientation = hrtfSetSourceOrientation,
    .SetSourceGain = hrtfSetSourceGain,
    .SetEnvironment = hrtfSetEnvironment,
};

pub fn createHrtfApoWithDatasetType(init: ?*const HrtfApoInit, dataset_type: u32, xapo: ?*?*anyopaque) i32 {
    const out = xapo orelse return E_POINTER;
    out.* = null;
    g_hrtf_lock.lock();
    defer g_hrtf_lock.unlock();
    for (&g_hrtf_pool) |*slot| {
        if (slot.in_use == 0) {
            slot.* = .{
                .lpVtbl = &g_hrtf_apo_vtbl,
                .ref_count = 1,
                .in_use = 1,
                .dataset_type = dataset_type,
            };
            if (init) |cfg| {
                if (cfg.distance_decay) |dd| slot.decay = dd.*;
            }
            out.* = slot;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn createHrtfApo(init: ?*const HrtfApoInit, xapo: ?*?*anyopaque) i32 {
    return createHrtfApoWithDatasetType(init, 0, xapo);
}

// ============================================================================
// 7. Graphics Capture Interop (graphicscapture.dll)
// ============================================================================

pub const IDirect3DDxgiInterfaceAccessVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetInterface: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
};

fn dxgiAccessGetInterface(self_raw: *anyopaque, _: ?*const Guid, out_iface: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = out_iface orelse return E_POINTER;
    const self: *const WinRtObject = @ptrCast(@alignCast(self_raw));
    if (self.extra_data == 0) {
        out.* = null;
        return E_NOINTERFACE;
    }
    out.* = @ptrFromInt(self.extra_data);
    return S_OK;
}

pub const g_dxgi_access_vtbl = IDirect3DDxgiInterfaceAccessVtbl{
    .QueryInterface = inspectableQueryInterface,
    .AddRef = inspectableAddRef,
    .Release = inspectableRelease,
    .GetInterface = dxgiAccessGetInterface,
};

pub fn createDirect3D11DeviceFromDXGIDevice(dxgi_device: ?*anyopaque, graphics_device: ?*?*anyopaque) i32 {
    const out = graphics_device orelse return E_POINTER;
    out.* = null;
    const dev = dxgi_device orelse return E_INVALIDARG;
    const obj = allocWinRtObject(&g_dxgi_access_vtbl, "Windows.Graphics.DirectX.Direct3D11.IDirect3DDevice", IID_IDirect3DDxgiInterfaceAccess, @intFromPtr(dev)) orelse return E_OUTOFMEMORY;
    out.* = obj;
    return S_OK;
}

pub fn createCaptureItemForWindow(hwnd: usize, _: ?*const Guid, result: ?*?*anyopaque) i32 {
    const out = result orelse return E_POINTER;
    out.* = null;
    if (hwnd == 0) return E_INVALIDARG;
    const obj = allocWinRtObject(&g_inspectable_vtbl, "Windows.Graphics.Capture.GraphicsCaptureItem", IID_IInspectable, hwnd) orelse return E_OUTOFMEMORY;
    out.* = obj;
    return S_OK;
}

// ============================================================================
// 8. BCP-47 Language Tags (bcp47langs.dll)
// ============================================================================

pub fn getUserLanguages(delimiter: u16, user_languages: ?*?*anyopaque) i32 {
    _ = delimiter;
    const out = user_languages orelse return E_INVALIDARG;
    return windowsCreateStringAscii("en-US", out);
}

pub fn getFontFallbackLanguageList(language_tag: ?[*:0]const u16, max_count: u32, list_buf: ?[*]u16, out_count: ?*u32) i32 {
    _ = language_tag;
    const fallback = "en-US";
    const needed: u32 = @intCast(fallback.len + 2); // double null-terminated
    if (out_count) |c| c.* = needed;
    if (list_buf) |buf| {
        if (max_count < needed) return E_INVALIDARG;
        for (fallback, 0..) |ch, i| buf[i] = ch;
        buf[fallback.len] = 0;
        buf[fallback.len + 1] = 0;
    }
    return S_OK;
}

pub fn bcp47GetIsoLanguageCode(language_tag: ?*anyopaque, iso_out: ?*?*anyopaque) i32 {
    const out = iso_out orelse return E_INVALIDARG;
    out.* = null;
    const w = hstringSlice(language_tag);
    if (w.len == 0) return E_INVALIDARG;

    var end: usize = 0;
    while (end < w.len and w[end] != '-' and w[end] != '_') : (end += 1) {}
    if (end < 2 or end > 8) return E_INVALIDARG;

    var buf: [16]u8 = undefined;
    for (0..end) |i| {
        if (w[i] >= 0x80) return E_INVALIDARG;
        buf[i] = std.ascii.toLower(@as(u8, @truncate(w[i])));
    }
    return windowsCreateStringAscii(buf[0..end], out);
}

pub fn bcp47GetIsoScriptCode(language_tag: ?*anyopaque, script_out: ?*?*anyopaque) i32 {
    const out = script_out orelse return E_INVALIDARG;
    out.* = null;
    const w = hstringSlice(language_tag);
    if (w.len == 0) return E_INVALIDARG;

    // Look for a 4-letter subtag (ISO-15924 script)
    var i: usize = 0;
    while (i < w.len) {
        while (i < w.len and (w[i] == '-' or w[i] == '_')) : (i += 1) {}
        const start = i;
        while (i < w.len and w[i] != '-' and w[i] != '_') : (i += 1) {}
        const seg_len = i - start;
        if (start > 0 and seg_len == 4) {
            var buf: [4]u8 = undefined;
            for (0..4) |k| {
                const c: u8 = if (w[start + k] < 0x80) @truncate(w[start + k]) else return E_INVALIDARG;
                buf[k] = if (k == 0) std.ascii.toUpper(c) else std.ascii.toLower(c);
            }
            return windowsCreateStringAscii(&buf, out);
        }
    }
    return windowsCreateStringAscii("Latn", out);
}

pub fn bcp47IsWellFormed(language_tag: ?*anyopaque, is_valid: ?*u8) i32 {
    const out = is_valid orelse return E_INVALIDARG;
    out.* = 0;
    const w = hstringSlice(language_tag);
    if (w.len < 2 or w.len > 85) return S_OK;
    var seg_len: usize = 0;
    var seg_idx: usize = 0;
    for (w) |ch| {
        if (ch == '-') {
            if (seg_len == 0 or (seg_idx == 0 and seg_len < 2)) return S_OK;
            seg_len = 0;
            seg_idx += 1;
        } else if (ch < 0x80 and std.ascii.isAlphanumeric(@as(u8, @truncate(ch)))) {
            seg_len += 1;
            if (seg_len > 8) return S_OK;
        } else {
            return S_OK;
        }
    }
    if (seg_len == 0 or (seg_idx == 0 and seg_len < 2)) return S_OK;
    out.* = 1;
    return S_OK;
}

pub fn bcp47Normalize(language_tag: ?*anyopaque, normalized_out: ?*?*anyopaque) i32 {
    const out = normalized_out orelse return E_INVALIDARG;
    out.* = null;
    const w = hstringSlice(language_tag);
    if (w.len == 0 or w.len > 85) return E_INVALIDARG;

    var buf: [96]u8 = undefined;
    var out_len: usize = 0;
    var i: usize = 0;
    var seg_idx: usize = 0;

    while (i < w.len) {
        if (seg_idx > 0) {
            buf[out_len] = '-';
            out_len += 1;
        }
        const start = i;
        while (i < w.len and w[i] != '-' and w[i] != '_') : (i += 1) {}
        const seg_len = i - start;
        for (0..seg_len) |k| {
            const c: u8 = if (w[start + k] < 0x80) @truncate(w[start + k]) else return E_INVALIDARG;
            buf[out_len] = if (seg_idx == 0)
                std.ascii.toLower(c)
            else if (seg_len == 4)
                (if (k == 0) std.ascii.toUpper(c) else std.ascii.toLower(c))
            else if (seg_len == 2)
                std.ascii.toUpper(c)
            else
                std.ascii.toLower(c);
            out_len += 1;
        }
        if (i < w.len) i += 1;
        seg_idx += 1;
    }
    return windowsCreateStringAscii(buf[0..out_len], out);
}

pub fn bcp47FromLcid(lcid: u32, tag_out: ?*?*anyopaque) i32 {
    const tag = switch (lcid & 0xFFFF) {
        0x0409 => "en-US",
        0x0809 => "en-GB",
        0x0407 => "de-DE",
        0x040C => "fr-FR",
        0x0411 => "ja-JP",
        0x0412 => "ko-KR",
        0x0804 => "zh-CN",
        0x0404 => "zh-TW",
        0x0C0A, 0x040A => "es-ES",
        0x0410 => "it-IT",
        0x0416 => "pt-BR",
        0x0419 => "ru-RU",
        else => "en-US",
    };
    return windowsCreateStringAscii(tag, tag_out);
}

pub fn lcidFromBcp47(language_tag: ?*anyopaque, lcid_out: ?*u32) i32 {
    const out = lcid_out orelse return E_INVALIDARG;
    const w = hstringSlice(language_tag);
    if (utf16.eqlUtf16IgnoreCaseAscii(w, "en-GB")) {
        out.* = 0x0809;
    } else if (utf16.eqlUtf16IgnoreCaseAscii(w, "de-DE")) {
        out.* = 0x0407;
    } else if (utf16.eqlUtf16IgnoreCaseAscii(w, "fr-FR")) {
        out.* = 0x040C;
    } else if (utf16.eqlUtf16IgnoreCaseAscii(w, "ja-JP")) {
        out.* = 0x0411;
    } else if (utf16.eqlUtf16IgnoreCaseAscii(w, "ko-KR")) {
        out.* = 0x0412;
    } else if (utf16.eqlUtf16IgnoreCaseAscii(w, "zh-CN")) {
        out.* = 0x0804;
    } else if (utf16.eqlUtf16IgnoreCaseAscii(w, "zh-TW")) {
        out.* = 0x0404;
    } else if (utf16.eqlUtf16IgnoreCaseAscii(w, "es-ES")) {
        out.* = 0x0C0A;
    } else {
        out.* = 0x0409;
    }
    return S_OK;
}

// ============================================================================
// 9. Text Services Framework (msctf.dll, msctfmonitor.dll, msimtf.dll)
// ============================================================================

pub const ITfThreadMgrVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Activate: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    Deactivate: *const fn (*anyopaque) callconv(win_cc) i32,
    CreateDocumentMgr: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    EnumDocumentMgrs: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetFocus: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    SetFocus: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    AssociateFocus: *const fn (*anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    IsThreadFocus: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    GetFunctionProvider: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    EnumFunctionProviders: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetGlobalCompartment: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
};

pub const ITfInputProcessorProfilesVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Register: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    Unregister: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    AddLanguageProfile: *const fn (*anyopaque, ?*const Guid, u16, ?*const Guid, ?[*]const u16, u32, ?[*]const u16, u32, u32) callconv(win_cc) i32,
    RemoveLanguageProfile: *const fn (*anyopaque, ?*const Guid, u16, ?*const Guid) callconv(win_cc) i32,
    EnumInputProcessorInfo: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetDefaultLanguageProfile: *const fn (*anyopaque, u16, ?*const Guid, ?*Guid, ?*Guid) callconv(win_cc) i32,
    SetDefaultLanguageProfile: *const fn (*anyopaque, u16, ?*const Guid, ?*const Guid) callconv(win_cc) i32,
    ActivateLanguageProfile: *const fn (*anyopaque, ?*const Guid, u16, ?*const Guid) callconv(win_cc) i32,
    GetActiveLanguageProfile: *const fn (*anyopaque, ?*const Guid, ?*u16, ?*Guid) callconv(win_cc) i32,
    GetLanguageProfileDescription: *const fn (*anyopaque, ?*const Guid, u16, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    GetCurrentLanguage: *const fn (*anyopaque, ?*u16) callconv(win_cc) i32,
    ChangeCurrentLanguage: *const fn (*anyopaque, u16) callconv(win_cc) i32,
    GetLanguageList: *const fn (*anyopaque, ?*?[*]u16, ?*u32) callconv(win_cc) i32,
};

pub const ITfCategoryMgrVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    RegisterCategory: *const fn (*anyopaque, ?*const Guid, ?*const Guid, ?*const Guid) callconv(win_cc) i32,
    UnregisterCategory: *const fn (*anyopaque, ?*const Guid, ?*const Guid, ?*const Guid) callconv(win_cc) i32,
    EnumCategoriesInItem: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    EnumItemsInCategory: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    FindClosestCategory: *const fn (*anyopaque, ?*const Guid, ?*Guid, ?[*]const *const Guid, u32) callconv(win_cc) i32,
    RegisterGUIDDescription: *const fn (*anyopaque, ?*const Guid, ?*const Guid, ?[*]const u16, u32) callconv(win_cc) i32,
    UnregisterGUIDDescription: *const fn (*anyopaque, ?*const Guid, ?*const Guid) callconv(win_cc) i32,
    GetGUIDDescription: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    RegisterGUIDDWORD: *const fn (*anyopaque, ?*const Guid, ?*const Guid, u32) callconv(win_cc) i32,
    UnregisterGUIDDWORD: *const fn (*anyopaque, ?*const Guid, ?*const Guid) callconv(win_cc) i32,
    GetGUIDDWORD: *const fn (*anyopaque, ?*const Guid, ?*u32) callconv(win_cc) i32,
    RegisterGUID: *const fn (*anyopaque, ?*const Guid, ?*u32) callconv(win_cc) i32,
    GetGUID: *const fn (*anyopaque, u32, ?*Guid) callconv(win_cc) i32,
    IsEqualTfGuidAtom: *const fn (*anyopaque, u32, ?*const Guid, ?*i32) callconv(win_cc) i32,
};

var g_tf_lock = SpinLock{};
var g_tf_client_id = std.atomic.Value(u32).init(1);
var g_tf_active_count = std.atomic.Value(u32).init(0);
var g_tf_focus_doc: ?*anyopaque = null;
var g_tf_current_lang: u16 = 0x0409; // en-US
var g_tf_guid_atoms: [64]Guid = @splat(.{ .data1 = 0, .data2 = 0, .data3 = 0, .data4 = .{ 0, 0, 0, 0, 0, 0, 0, 0 } });
var g_tf_guid_atom_count: usize = 0;

const InputScopeEntry = struct {
    hwnd: usize = 0,
    scope: i32 = 0,
};
var g_input_scopes: [32]InputScopeEntry = @splat(.{});

fn tfThreadMgrQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ITfThreadMgr) or id.eql(IID_ITfThreadMgrEx)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn tfActivate(_: *anyopaque, client_id: ?*u32) callconv(win_cc) i32 {
    const out = client_id orelse return E_INVALIDARG;
    _ = g_tf_active_count.fetchAdd(1, .monotonic);
    out.* = g_tf_client_id.fetchAdd(1, .monotonic);
    return S_OK;
}

fn tfDeactivate(_: *anyopaque) callconv(win_cc) i32 {
    g_tf_lock.lock();
    defer g_tf_lock.unlock();
    const cur = g_tf_active_count.load(.monotonic);
    if (cur == 0) return E_UNEXPECTED;
    g_tf_active_count.store(cur - 1, .monotonic);
    return S_OK;
}

fn tfCreateDocumentMgr(_: *anyopaque, doc_mgr: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = doc_mgr orelse return E_INVALIDARG;
    const obj = allocWinRtObject(&g_inspectable_vtbl, "ITfDocumentMgr", IID_IUnknown, 0) orelse return E_OUTOFMEMORY;
    out.* = obj;
    return S_OK;
}

fn tfEnumDocumentMgrs(_: *anyopaque, enum_out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (enum_out) |e| e.* = null;
    return E_NOTIMPL;
}

fn tfGetFocus(_: *anyopaque, doc_mgr: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = doc_mgr orelse return E_INVALIDARG;
    g_tf_lock.lock();
    defer g_tf_lock.unlock();
    out.* = g_tf_focus_doc;
    return S_OK;
}

fn tfSetFocus(_: *anyopaque, doc_mgr: ?*anyopaque) callconv(win_cc) i32 {
    g_tf_lock.lock();
    defer g_tf_lock.unlock();
    g_tf_focus_doc = doc_mgr;
    return S_OK;
}

fn tfAssociateFocus(_: *anyopaque, _: usize, doc_mgr: ?*anyopaque, prev_doc: ?*?*anyopaque) callconv(win_cc) i32 {
    g_tf_lock.lock();
    defer g_tf_lock.unlock();
    if (prev_doc) |p| p.* = g_tf_focus_doc;
    g_tf_focus_doc = doc_mgr;
    return S_OK;
}

fn tfIsThreadFocus(_: *anyopaque, is_focus: ?*i32) callconv(win_cc) i32 {
    const out = is_focus orelse return E_INVALIDARG;
    out.* = 1;
    return S_OK;
}

fn tfGetFunctionProvider(_: *anyopaque, _: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return E_FAIL;
}

fn tfEnumFunctionProviders(_: *anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return E_NOTIMPL;
}

fn tfGetGlobalCompartment(_: *anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_INVALIDARG;
    out.* = &g_tf_display_attr_mgr_obj;
    return S_OK;
}

pub const g_tf_thread_mgr_vtbl = ITfThreadMgrVtbl{
    .QueryInterface = tfThreadMgrQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .Activate = tfActivate,
    .Deactivate = tfDeactivate,
    .CreateDocumentMgr = tfCreateDocumentMgr,
    .EnumDocumentMgrs = tfEnumDocumentMgrs,
    .GetFocus = tfGetFocus,
    .SetFocus = tfSetFocus,
    .AssociateFocus = tfAssociateFocus,
    .IsThreadFocus = tfIsThreadFocus,
    .GetFunctionProvider = tfGetFunctionProvider,
    .EnumFunctionProviders = tfEnumFunctionProviders,
    .GetGlobalCompartment = tfGetGlobalCompartment,
};

pub var g_tf_thread_mgr_obj = ComObject{ .lpVtbl = &g_tf_thread_mgr_vtbl };

fn tfIppQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ITfInputProcessorProfiles)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn tfIppRegister(_: *anyopaque, _: ?*const Guid) callconv(win_cc) i32 {
    return S_OK;
}
fn tfIppUnregister(_: *anyopaque, _: ?*const Guid) callconv(win_cc) i32 {
    return S_OK;
}
fn tfIppAddLangProfile(_: *anyopaque, _: ?*const Guid, _: u16, _: ?*const Guid, _: ?[*]const u16, _: u32, _: ?[*]const u16, _: u32, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn tfIppRemoveLangProfile(_: *anyopaque, _: ?*const Guid, _: u16, _: ?*const Guid) callconv(win_cc) i32 {
    return S_OK;
}
fn tfIppEnumInfo(_: *anyopaque, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return E_NOTIMPL;
}
fn tfIppGetDefLangProfile(_: *anyopaque, _: u16, _: ?*const Guid, _: ?*Guid, _: ?*Guid) callconv(win_cc) i32 {
    return S_FALSE;
}
fn tfIppSetDefLangProfile(_: *anyopaque, _: u16, _: ?*const Guid, _: ?*const Guid) callconv(win_cc) i32 {
    return S_OK;
}
fn tfIppActivateLangProfile(_: *anyopaque, _: ?*const Guid, langid: u16, _: ?*const Guid) callconv(win_cc) i32 {
    g_tf_current_lang = langid;
    return S_OK;
}
fn tfIppGetActiveLangProfile(_: *anyopaque, _: ?*const Guid, langid: ?*u16, _: ?*Guid) callconv(win_cc) i32 {
    if (langid) |l| l.* = g_tf_current_lang;
    return S_FALSE;
}
fn tfIppGetLangProfileDesc(_: *anyopaque, _: ?*const Guid, _: u16, _: ?*const Guid, desc: ?*?*anyopaque) callconv(win_cc) i32 {
    if (desc) |d| d.* = null;
    return E_FAIL;
}
fn tfIppGetCurrentLang(_: *anyopaque, langid: ?*u16) callconv(win_cc) i32 {
    const out = langid orelse return E_INVALIDARG;
    out.* = g_tf_current_lang;
    return S_OK;
}
fn tfIppChangeCurrentLang(_: *anyopaque, langid: u16) callconv(win_cc) i32 {
    g_tf_current_lang = langid;
    return S_OK;
}
fn tfIppGetLanguageList(_: *anyopaque, langs: ?*?[*]u16, count: ?*u32) callconv(win_cc) i32 {
    if (count) |c| c.* = 1;
    if (langs) |l| l.* = @ptrCast(&g_tf_current_lang);
    return S_OK;
}

pub const g_tf_ipp_vtbl = ITfInputProcessorProfilesVtbl{
    .QueryInterface = tfIppQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .Register = tfIppRegister,
    .Unregister = tfIppUnregister,
    .AddLanguageProfile = tfIppAddLangProfile,
    .RemoveLanguageProfile = tfIppRemoveLangProfile,
    .EnumInputProcessorInfo = tfIppEnumInfo,
    .GetDefaultLanguageProfile = tfIppGetDefLangProfile,
    .SetDefaultLanguageProfile = tfIppSetDefLangProfile,
    .ActivateLanguageProfile = tfIppActivateLangProfile,
    .GetActiveLanguageProfile = tfIppGetActiveLangProfile,
    .GetLanguageProfileDescription = tfIppGetLangProfileDesc,
    .GetCurrentLanguage = tfIppGetCurrentLang,
    .ChangeCurrentLanguage = tfIppChangeCurrentLang,
    .GetLanguageList = tfIppGetLanguageList,
};

pub var g_tf_ipp_obj = ComObject{ .lpVtbl = &g_tf_ipp_vtbl };

fn tfCatQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ITfCategoryMgr)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn tfCatReg(_: *anyopaque, _: ?*const Guid, _: ?*const Guid, _: ?*const Guid) callconv(win_cc) i32 {
    return S_OK;
}
fn tfCatUnreg(_: *anyopaque, _: ?*const Guid, _: ?*const Guid, _: ?*const Guid) callconv(win_cc) i32 {
    return S_OK;
}
fn tfCatEnum(_: *anyopaque, _: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return E_NOTIMPL;
}
fn tfCatFindClosest(_: *anyopaque, _: ?*const Guid, out_guid: ?*Guid, _: ?[*]const *const Guid, _: u32) callconv(win_cc) i32 {
    if (out_guid) |g| g.* = .{ .data1 = 0, .data2 = 0, .data3 = 0, .data4 = .{ 0, 0, 0, 0, 0, 0, 0, 0 } };
    return S_FALSE;
}
fn tfCatRegDesc(_: *anyopaque, _: ?*const Guid, _: ?*const Guid, _: ?[*]const u16, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn tfCatUnregDesc(_: *anyopaque, _: ?*const Guid, _: ?*const Guid) callconv(win_cc) i32 {
    return S_OK;
}
fn tfCatGetDesc(_: *anyopaque, _: ?*const Guid, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |o| o.* = null;
    return E_FAIL;
}
fn tfCatRegDword(_: *anyopaque, _: ?*const Guid, _: ?*const Guid, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn tfCatUnregDword(_: *anyopaque, _: ?*const Guid, _: ?*const Guid) callconv(win_cc) i32 {
    return S_OK;
}
fn tfCatGetDword(_: *anyopaque, _: ?*const Guid, out: ?*u32) callconv(win_cc) i32 {
    if (out) |o| o.* = 0;
    return S_FALSE;
}
fn tfCatRegisterGUID(_: *anyopaque, rguid: ?*const Guid, atom_out: ?*u32) callconv(win_cc) i32 {
    const g = rguid orelse return E_INVALIDARG;
    const out = atom_out orelse return E_INVALIDARG;
    g_tf_lock.lock();
    defer g_tf_lock.unlock();
    for (0..g_tf_guid_atom_count) |i| {
        if (g_tf_guid_atoms[i].eql(g.*)) {
            out.* = @intCast(i + 1);
            return S_OK;
        }
    }
    if (g_tf_guid_atom_count >= g_tf_guid_atoms.len) return E_OUTOFMEMORY;
    g_tf_guid_atoms[g_tf_guid_atom_count] = g.*;
    g_tf_guid_atom_count += 1;
    out.* = @intCast(g_tf_guid_atom_count);
    return S_OK;
}
fn tfCatGetGUID(_: *anyopaque, atom: u32, rguid_out: ?*Guid) callconv(win_cc) i32 {
    const out = rguid_out orelse return E_INVALIDARG;
    g_tf_lock.lock();
    defer g_tf_lock.unlock();
    if (atom == 0 or atom > g_tf_guid_atom_count) return E_INVALIDARG;
    out.* = g_tf_guid_atoms[atom - 1];
    return S_OK;
}
fn tfCatIsEqualTfGuidAtom(_: *anyopaque, atom: u32, rguid: ?*const Guid, equal: ?*i32) callconv(win_cc) i32 {
    const g = rguid orelse return E_INVALIDARG;
    const out = equal orelse return E_INVALIDARG;
    g_tf_lock.lock();
    defer g_tf_lock.unlock();
    if (atom == 0 or atom > g_tf_guid_atom_count) {
        out.* = 0;
        return S_OK;
    }
    out.* = if (g_tf_guid_atoms[atom - 1].eql(g.*)) 1 else 0;
    return S_OK;
}

pub const g_tf_cat_mgr_vtbl = ITfCategoryMgrVtbl{
    .QueryInterface = tfCatQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .RegisterCategory = tfCatReg,
    .UnregisterCategory = tfCatUnreg,
    .EnumCategoriesInItem = tfCatEnum,
    .EnumItemsInCategory = tfCatEnum,
    .FindClosestCategory = tfCatFindClosest,
    .RegisterGUIDDescription = tfCatRegDesc,
    .UnregisterGUIDDescription = tfCatUnregDesc,
    .GetGUIDDescription = tfCatGetDesc,
    .RegisterGUIDDWORD = tfCatRegDword,
    .UnregisterGUIDDWORD = tfCatUnregDword,
    .GetGUIDDWORD = tfCatGetDword,
    .RegisterGUID = tfCatRegisterGUID,
    .GetGUID = tfCatGetGUID,
    .IsEqualTfGuidAtom = tfCatIsEqualTfGuidAtom,
};

pub var g_tf_cat_mgr_obj = ComObject{ .lpVtbl = &g_tf_cat_mgr_vtbl };

pub const g_tf_display_attr_mgr_vtbl = com_base.IUnknownVtbl{
    .QueryInterface = com_base.staticQueryInterface,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
};

pub var g_tf_display_attr_mgr_obj = ComObject{ .lpVtbl = &g_tf_display_attr_mgr_vtbl };
pub var g_tf_langbar_mgr_obj = ComObject{ .lpVtbl = &g_tf_display_attr_mgr_vtbl };
pub var g_tf_langbar_item_mgr_obj = ComObject{ .lpVtbl = &g_tf_display_attr_mgr_vtbl };

pub fn tfCreateThreadMgr(pptim: ?*?*anyopaque) i32 {
    const out = pptim orelse return E_INVALIDARG;
    out.* = &g_tf_thread_mgr_obj;
    return S_OK;
}

pub fn tfGetThreadMgr(pptim: ?*?*anyopaque) i32 {
    return tfCreateThreadMgr(pptim);
}

pub fn tfCreateInputProcessorProfiles(ppipr: ?*?*anyopaque) i32 {
    const out = ppipr orelse return E_INVALIDARG;
    out.* = &g_tf_ipp_obj;
    return S_OK;
}

pub fn tfCreateCategoryMgr(ppcat: ?*?*anyopaque) i32 {
    const out = ppcat orelse return E_INVALIDARG;
    out.* = &g_tf_cat_mgr_obj;
    return S_OK;
}

pub fn tfCreateDisplayAttributeMgr(ppdam: ?*?*anyopaque) i32 {
    const out = ppdam orelse return E_INVALIDARG;
    out.* = &g_tf_display_attr_mgr_obj;
    return S_OK;
}

pub fn tfCreateLangBarMgr(pppbm: ?*?*anyopaque) i32 {
    const out = pppbm orelse return E_INVALIDARG;
    out.* = &g_tf_langbar_mgr_obj;
    return S_OK;
}

pub fn tfCreateLangBarItemMgr(pplbim: ?*?*anyopaque) i32 {
    const out = pplbim orelse return E_INVALIDARG;
    out.* = &g_tf_langbar_item_mgr_obj;
    return S_OK;
}

pub fn setInputScope(hwnd: usize, scope: i32) i32 {
    if (hwnd == 0) return E_INVALIDARG;
    g_tf_lock.lock();
    defer g_tf_lock.unlock();
    for (&g_input_scopes) |*entry| {
        if (entry.hwnd == hwnd or entry.hwnd == 0) {
            entry.hwnd = hwnd;
            entry.scope = scope;
            return S_OK;
        }
    }
    return S_OK;
}

pub fn getInputScope(hwnd: usize) i32 {
    g_tf_lock.lock();
    defer g_tf_lock.unlock();
    for (g_input_scopes) |entry| {
        if (entry.hwnd == hwnd) return entry.scope;
    }
    return 0;
}

// ============================================================================
// 10. UI Automation Core (uiautomationcore.dll)
// ============================================================================

pub const IRawElementProviderSimpleVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    get_ProviderOptions: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetPatternProvider: *const fn (*anyopaque, i32, ?*?*anyopaque) callconv(win_cc) i32,
    GetPropertyValue: *const fn (*anyopaque, i32, ?*anyopaque) callconv(win_cc) i32,
    get_HostRawElementProvider: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
};

fn rawProvQI(self_raw: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IRawElementProviderSimple)) {
        _ = inspectableAddRef(self_raw);
        ppv.* = self_raw;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn rawProvGetOptions(_: *anyopaque, opts: ?*u32) callconv(win_cc) i32 {
    const out = opts orelse return E_POINTER;
    out.* = 0x2; // ProviderOptions_ServerSideProvider
    return S_OK;
}

fn rawProvGetPattern(_: *anyopaque, _: i32, out_pat: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = out_pat orelse return E_POINTER;
    out.* = null;
    return S_OK;
}

fn rawProvGetProp(_: *anyopaque, _: i32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn rawProvGetHost(_: *anyopaque, out_host: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = out_host orelse return E_POINTER;
    out.* = null;
    return S_OK;
}

pub const g_raw_provider_vtbl = IRawElementProviderSimpleVtbl{
    .QueryInterface = rawProvQI,
    .AddRef = inspectableAddRef,
    .Release = inspectableRelease,
    .get_ProviderOptions = rawProvGetOptions,
    .GetPatternProvider = rawProvGetPattern,
    .GetPropertyValue = rawProvGetProp,
    .get_HostRawElementProvider = rawProvGetHost,
};

var g_uia_lock = SpinLock{};
var g_uia_listener_count = std.atomic.Value(u32).init(0);
var g_uia_events_raised = std.atomic.Value(u32).init(0);
var g_uia_provider_cb: ?*const anyopaque = null;
var g_uia_next_token = std.atomic.Value(u32).init(0x2000);

const UiaIdEntry = struct {
    id_type: i32,
    guid: Guid,
    id: i32,
};

const g_uia_builtin_ids = [_]UiaIdEntry{
    // Property IDs (AutomationIdentifierType_Property = 0)
    .{ .id_type = 0, .guid = .{ .data1 = 0x92953708, .data2 = 0x2959, .data3 = 0x4C55, .data4 = .{ 0x8F, 0x51, 0xA8, 0x62, 0x69, 0x05, 0x35, 0x84 } }, .id = 30000 }, // RuntimeId
    .{ .id_type = 0, .guid = .{ .data1 = 0xE7497700, .data2 = 0xA9A8, .data3 = 0x4580, .data4 = .{ 0x9C, 0xE8, 0x05, 0xEE, 0x8C, 0x8C, 0x60, 0x22 } }, .id = 30003 }, // ControlType
    .{ .id_type = 0, .guid = .{ .data1 = 0xC309025A, .data2 = 0x4895, .data3 = 0x4B6F, .data4 = .{ 0xAE, 0x5C, 0x76, 0xAD, 0x3F, 0x8B, 0x2B, 0xB8 } }, .id = 30005 }, // Name
    // Pattern IDs (AutomationIdentifierType_Pattern = 1)
    .{ .id_type = 1, .guid = .{ .data1 = 0xD976C2FC, .data2 = 0x66EA, .data3 = 0x4A6E, .data4 = .{ 0xB2, 0x8F, 0xC2, 0x4C, 0x75, 0x46, 0xAD, 0x37 } }, .id = 10000 }, // Invoke
    .{ .id_type = 1, .guid = .{ .data1 = 0xC03A7FE4, .data2 = 0x9431, .data3 = 0x409F, .data4 = .{ 0xBE, 0xD8, 0xAE, 0x7C, 0x22, 0x99, 0xBC, 0x8D } }, .id = 10002 }, // Value
    // Event IDs (AutomationIdentifierType_Event = 2)
    .{ .id_type = 2, .guid = .{ .data1 = 0xDFD18140, .data2 = 0x0407, .data3 = 0x4221, .data4 = .{ 0xB0, 0xA2, 0x7B, 0xE1, 0x92, 0xEB, 0x2D, 0x04 } }, .id = 20005 }, // AutomationFocusChanged
    // ControlType IDs (AutomationIdentifierType_ControlType = 3)
    .{ .id_type = 3, .guid = .{ .data1 = 0x5A1C376E, .data2 = 0x2201, .data3 = 0x4F7D, .data4 = .{ 0x9E, 0x8A, 0x3B, 0x68, 0xA2, 0x4C, 0x91, 0x10 } }, .id = 50000 }, // Button
};

var g_uia_dynamic_ids: [32]UiaIdEntry = undefined;
var g_uia_dynamic_count: usize = 0;

pub var g_uia_not_supported_sentinel = ComObject{ .lpVtbl = &g_tf_display_attr_mgr_vtbl };
pub var g_uia_mixed_attr_sentinel = ComObject{ .lpVtbl = &g_tf_display_attr_mgr_vtbl };
pub var g_uia_automation_obj = ComObject{ .lpVtbl = &g_tf_display_attr_mgr_vtbl };

pub fn uiaClientsAreListening() i32 {
    return if (g_uia_listener_count.load(.monotonic) > 0) 1 else 0;
}

pub fn uiaHostProviderFromHwnd(hwnd: usize, pp_provider: ?*?*anyopaque) i32 {
    const out = pp_provider orelse return E_POINTER;
    out.* = null;
    if (hwnd == 0) return E_INVALIDARG;
    const obj = allocWinRtObject(&g_raw_provider_vtbl, "UiaHostProvider", IID_IRawElementProviderSimple, hwnd) orelse return E_OUTOFMEMORY;
    out.* = obj;
    return S_OK;
}

pub fn uiaReturnRawElementProvider(hwnd: usize, wparam: usize, lparam: isize, provider: ?*anyopaque) isize {
    _ = hwnd;
    _ = wparam;
    _ = lparam;
    if (provider == null) return 0;
    const tok = g_uia_next_token.fetchAdd(1, .monotonic);
    return @intCast(tok);
}

pub fn uiaRaiseAutomationEvent(provider: ?*anyopaque, event_id: i32) i32 {
    _ = event_id;
    if (provider == null) return E_INVALIDARG;
    _ = g_uia_events_raised.fetchAdd(1, .monotonic);
    return S_OK;
}

pub fn uiaLookupId(id_type: i32, guid_ptr: ?*const Guid) i32 {
    const g = guid_ptr orelse return 0;
    for (g_uia_builtin_ids) |entry| {
        if (entry.id_type == id_type and entry.guid.eql(g.*)) return entry.id;
    }
    g_uia_lock.lock();
    defer g_uia_lock.unlock();
    for (0..g_uia_dynamic_count) |i| {
        if (g_uia_dynamic_ids[i].id_type == id_type and g_uia_dynamic_ids[i].guid.eql(g.*)) {
            return g_uia_dynamic_ids[i].id;
        }
    }
    if (g_uia_dynamic_count < g_uia_dynamic_ids.len) {
        const base: i32 = switch (id_type) {
            0 => 30500,
            1 => 10500,
            2 => 20500,
            3 => 50500,
            else => 60000,
        };
        const new_id = base + @as(i32, @intCast(g_uia_dynamic_count));
        g_uia_dynamic_ids[g_uia_dynamic_count] = .{ .id_type = id_type, .guid = g.*, .id = new_id };
        g_uia_dynamic_count += 1;
        return new_id;
    }
    return 0;
}

pub fn uiaRegisterProviderCallback(cb: ?*const anyopaque) void {
    g_uia_lock.lock();
    defer g_uia_lock.unlock();
    g_uia_provider_cb = cb;
}

pub fn uiaGetReservedNotSupportedValue(out_unk: ?*?*anyopaque) i32 {
    const out = out_unk orelse return E_POINTER;
    out.* = &g_uia_not_supported_sentinel;
    return S_OK;
}

pub fn uiaGetReservedMixedAttributeValue(out_unk: ?*?*anyopaque) i32 {
    const out = out_unk orelse return E_POINTER;
    out.* = &g_uia_mixed_attr_sentinel;
    return S_OK;
}

pub fn uiaAddEventListener() u32 {
    return g_uia_listener_count.fetchAdd(1, .monotonic) + 1;
}

pub fn uiaRemoveEventListener() void {
    g_uia_lock.lock();
    defer g_uia_lock.unlock();
    const cur = g_uia_listener_count.load(.monotonic);
    if (cur > 0) g_uia_listener_count.store(cur - 1, .monotonic);
}

// ============================================================================
// 11. NInput Interaction Context Pool (ninput.dll)
// ============================================================================

const InteractionContextSlot = struct {
    in_use: bool = false,
    props: [16]u32 = @splat(0),
    callback: ?*const anyopaque = null,
    client_data: ?*anyopaque = null,
    state: u32 = 0,
};

var g_ninput_lock = SpinLock{};
var g_ninput_slots: [32]InteractionContextSlot = @splat(.{});

pub fn createInteractionContext(ctx_out: ?*?*anyopaque) i32 {
    const out = ctx_out orelse return E_POINTER;
    out.* = null;
    g_ninput_lock.lock();
    defer g_ninput_lock.unlock();
    for (&g_ninput_slots) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true };
            out.* = slot;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

fn validateInteractionContext(ctx: ?*anyopaque) ?*InteractionContextSlot {
    const p = ctx orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_ninput_slots[0]);
    const end = base + @sizeOf(@TypeOf(g_ninput_slots));
    if (addr < base or addr >= end) return null;
    const offset = addr - base;
    if (offset % @sizeOf(InteractionContextSlot) != 0) return null;
    const slot = &g_ninput_slots[offset / @sizeOf(InteractionContextSlot)];
    return if (slot.in_use) slot else null;
}

pub fn destroyInteractionContext(ctx: ?*anyopaque) i32 {
    g_ninput_lock.lock();
    defer g_ninput_lock.unlock();
    const slot = validateInteractionContext(ctx) orelse return E_HANDLE;
    slot.in_use = false;
    return S_OK;
}

pub fn setPropertyInteractionContext(ctx: ?*anyopaque, prop_id: u32, value: u32) i32 {
    g_ninput_lock.lock();
    defer g_ninput_lock.unlock();
    const slot = validateInteractionContext(ctx) orelse return E_HANDLE;
    if (prop_id >= slot.props.len) return E_INVALIDARG;
    slot.props[prop_id] = value;
    return S_OK;
}

pub fn getPropertyInteractionContext(ctx: ?*anyopaque, prop_id: u32, value_out: ?*u32) i32 {
    const out = value_out orelse return E_POINTER;
    g_ninput_lock.lock();
    defer g_ninput_lock.unlock();
    const slot = validateInteractionContext(ctx) orelse return E_HANDLE;
    if (prop_id >= slot.props.len) return E_INVALIDARG;
    out.* = slot.props[prop_id];
    return S_OK;
}

pub fn registerOutputCallbackInteractionContext(ctx: ?*anyopaque, cb: ?*const anyopaque, client_data: ?*anyopaque) i32 {
    g_ninput_lock.lock();
    defer g_ninput_lock.unlock();
    const slot = validateInteractionContext(ctx) orelse return E_HANDLE;
    slot.callback = cb;
    slot.client_data = client_data;
    return S_OK;
}

// ============================================================================
// 12. TwinAPI AppCore State Notifications (twinapi.appcore.dll)
// ============================================================================

var g_app_notify_token = std.atomic.Value(u32).init(0x3000);

pub fn registerAppStateChangeNotification(cb: ?*const anyopaque, ctx: ?*anyopaque, reg_out: ?*?*anyopaque) u32 {
    _ = ctx;
    if (cb == null or reg_out == null) return ERROR_INVALID_PARAMETER;
    const tok = g_app_notify_token.fetchAdd(1, .monotonic);
    reg_out.?.* = @ptrFromInt(tok);
    return ERROR_SUCCESS;
}

pub fn unregisterAppStateChangeNotification(reg: ?*anyopaque) void {
    _ = reg;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "winrt_core HSTRING pool full lifecycle, concat, substring, trim, prealloc" {
    const s1_w = [_:0]u16{ 'W', 'i', 'n', 'd', 'o', 'w', 's' };
    const s2_w = [_:0]u16{ '.', 'U', 'I' };
    var h1: ?*anyopaque = null;
    var h2: ?*anyopaque = null;
    var hdr = HSTRING_HEADER{};
    try std.testing.expectEqual(S_OK, windowsCreateString(&s1_w, 7, &h1));
    try std.testing.expectEqual(S_OK, windowsCreateStringReference(&s2_w, 3, &hdr, &h2));
    try std.testing.expectEqual(@as(u32, 7), windowsGetStringLen(h1));
    try std.testing.expectEqual(@as(i32, 0), windowsIsStringEmpty(h1));
    try std.testing.expectEqual(@as(i32, 1), windowsIsStringEmpty(null));

    var hcat: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, windowsConcatString(h1, h2, &hcat));
    try std.testing.expectEqual(@as(u32, 10), windowsGetStringLen(hcat));

    var hsub: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, windowsSubstring(hcat, 7, &hsub));
    var cmp: i32 = 99;
    try std.testing.expectEqual(S_OK, windowsCompareStringOrdinal(hsub, h2, &cmp));
    try std.testing.expectEqual(@as(i32, 0), cmp);

    var htrim_end: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, windowsTrimStringEnd(hcat, h2, &htrim_end));
    try std.testing.expectEqual(S_OK, windowsCompareStringOrdinal(htrim_end, h1, &cmp));
    try std.testing.expectEqual(@as(i32, 0), cmp);

    var htrim_start: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, windowsTrimStringStart(hcat, h1, &htrim_start));
    try std.testing.expectEqual(S_OK, windowsCompareStringOrdinal(htrim_start, h2, &cmp));
    try std.testing.expectEqual(@as(i32, 0), cmp);

    var raw_buf: ?[*]u16 = null;
    var pre_handle: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, windowsPreallocateStringBuffer(2, &raw_buf, &pre_handle));
    raw_buf.?[0] = 'O';
    raw_buf.?[1] = 'K';
    var hprom: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, windowsPromoteStringBuffer(pre_handle, &hprom));
    try std.testing.expectEqual(@as(u32, 2), windowsGetStringLen(hprom));

    var hdup: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, windowsDuplicateString(h1, &hdup));
    try std.testing.expectEqual(S_OK, windowsDeleteString(hdup));
    try std.testing.expectEqual(S_OK, windowsDeleteString(h1));
    try std.testing.expectEqual(S_OK, windowsDeleteString(h2));
    try std.testing.expectEqual(S_OK, windowsDeleteString(hcat));
    try std.testing.expectEqual(S_OK, windowsDeleteString(hsub));
    try std.testing.expectEqual(S_OK, windowsDeleteString(htrim_end));
    try std.testing.expectEqual(S_OK, windowsDeleteString(htrim_start));
    try std.testing.expectEqual(S_OK, windowsDeleteString(hprom));
}

test "winrt_core WinRT activation factory, RoParseTypeName, PIID, and contracts" {
    var hs: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, windowsCreateStringAscii("Windows.Gaming.Input.Gamepad", &hs));
    defer _ = windowsDeleteString(hs);

    var fac_ptr: ?*anyopaque = null;
    const pfx = [_][]const u8{"Windows.Gaming.Input"};
    try std.testing.expectEqual(S_OK, dllGetActivationFactoryForNamespaces(&pfx, hs, &fac_ptr));
    try std.testing.expect(fac_ptr != null);

    const fac: *WinRtObject = @ptrCast(@alignCast(fac_ptr.?));
    const vtbl: *const IActivationFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));
    var inst_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, vtbl.ActivateInstance(fac, &inst_ptr));
    try std.testing.expect(inst_ptr != null);

    const inst: *WinRtObject = @ptrCast(@alignCast(inst_ptr.?));
    const ivtbl: *const IInspectableVtbl = @ptrCast(@alignCast(inst.lpVtbl));
    var cls_hs: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, ivtbl.GetRuntimeClassName(inst, &cls_hs));
    try std.testing.expectEqual(@as(u32, 28), windowsGetStringLen(cls_hs));
    _ = windowsDeleteString(cls_hs);
    _ = ivtbl.Release(inst);
    _ = vtbl.Release(fac);

    // RoParseTypeName parameterized type
    var gen_hs: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, windowsCreateStringAscii("Windows.Foundation.Collections.IVector'1<Windows.Gaming.Input.Gamepad>", &gen_hs));
    defer _ = windowsDeleteString(gen_hs);
    var pcnt: u32 = 0;
    var parts: ?[*]?*anyopaque = null;
    try std.testing.expectEqual(S_OK, roParseTypeName(gen_hs, &pcnt, &parts));
    try std.testing.expectEqual(@as(u32, 2), pcnt);
    for (0..pcnt) |i| _ = windowsDeleteString(parts.?[i]);

    // PIID generation determinism
    const e0 = [_:0]u16{ 'I', 'V', 'e', 'c', 't', 'o', 'r' };
    const e1 = [_:0]u16{ 'u', '3', '2' };
    const elems = [_][*:0]const u16{ &e0, &e1 };
    var g1: Guid = undefined;
    var g2: Guid = undefined;
    try std.testing.expectEqual(S_OK, roGetParameterizedTypeInstanceIID(2, &elems, null, &g1, null));
    try std.testing.expectEqual(S_OK, roGetParameterizedTypeInstanceIID(2, &elems, null, &g2, null));
    try std.testing.expect(g1.eql(g2));
    try std.testing.expectEqual(@as(u16, 0x5000), g1.data3 & 0xF000);

    // API Contract check
    const uac = [_:0]u16{ 'W', 'i', 'n', 'd', 'o', 'w', 's', '.', 'F', 'o', 'u', 'n', 'd', 'a', 't', 'i', 'o', 'n', '.', 'U', 'n', 'i', 'v', 'e', 'r', 's', 'a', 'l', 'A', 'p', 'i', 'C', 'o', 'n', 't', 'r', 'a', 'c', 't' };
    var present: u8 = 0;
    try std.testing.expectEqual(S_OK, roIsApiContractMajorVersionPresent(&uac, 14, &present));
    try std.testing.expectEqual(@as(u8, 1), present);
}

test "winrt_core CoreMessaging, GameInput, HRTF APO, BCP47, MSCTF, UIA, NInput" {
    // CoreMessaging
    var ctrl_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, createDispatcherQueueController(.{}, &ctrl_ptr));
    const ctrl: *WinRtObject = @ptrCast(@alignCast(ctrl_ptr.?));
    const cvtbl: *const IDispatcherQueueControllerVtbl = @ptrCast(@alignCast(ctrl.lpVtbl));
    var q_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, cvtbl.get_DispatcherQueue(ctrl, &q_ptr));
    try std.testing.expect(q_ptr != null);

    // GameInput
    var gi_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, gameInputCreate(&gi_ptr));
    const gi: *ComObject = @ptrCast(@alignCast(gi_ptr.?));
    const givtbl: *const IGameInputVtbl = @ptrCast(@alignCast(gi.lpVtbl));
    const ts1 = givtbl.GetCurrentTimestamp(gi);
    const ts2 = givtbl.GetCurrentTimestamp(gi);
    try std.testing.expect(ts2 > ts1);

    // HRTF APO
    var apo_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, createHrtfApo(null, &apo_ptr));
    const apo: *HrtfApoInstance = @ptrCast(@alignCast(apo_ptr.?));
    const pos = HrtfPosition{ .x = 1.5, .y = 0.0, .z = -2.0 };
    try std.testing.expectEqual(S_OK, apo.lpVtbl.SetSourcePosition(apo, &pos));
    try std.testing.expectEqual(@as(f32, 1.5), apo.position.x);
    _ = apo.lpVtbl.Release(apo);

    // BCP47
    var tag_hs: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, windowsCreateStringAscii("zh-hans-cn", &tag_hs));
    defer _ = windowsDeleteString(tag_hs);
    var iso_hs: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, bcp47GetIsoLanguageCode(tag_hs, &iso_hs));
    defer _ = windowsDeleteString(iso_hs);
    try std.testing.expectEqual(@as(u32, 2), windowsGetStringLen(iso_hs));
    var norm_hs: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, bcp47Normalize(tag_hs, &norm_hs));
    defer _ = windowsDeleteString(norm_hs);
    try std.testing.expectEqual(@as(u32, 10), windowsGetStringLen(norm_hs));

    // MSCTF
    var tm_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, tfCreateThreadMgr(&tm_ptr));
    const tm: *ComObject = @ptrCast(@alignCast(tm_ptr.?));
    const tmvtbl: *const ITfThreadMgrVtbl = @ptrCast(@alignCast(tm.lpVtbl));
    var cid: u32 = 0;
    try std.testing.expectEqual(S_OK, tmvtbl.Activate(tm, &cid));
    try std.testing.expect(cid > 0);
    try std.testing.expectEqual(S_OK, tmvtbl.Deactivate(tm));

    // UIA
    try std.testing.expectEqual(@as(i32, 0), uiaClientsAreListening());
    var host_prov: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, uiaHostProviderFromHwnd(0x1234, &host_prov));
    try std.testing.expect(host_prov != null);
    try std.testing.expectEqual(S_OK, uiaRaiseAutomationEvent(host_prov, 20005));

    // NInput
    var nctx: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, createInteractionContext(&nctx));
    try std.testing.expectEqual(S_OK, setPropertyInteractionContext(nctx, 1, 42));
    var pval: u32 = 0;
    try std.testing.expectEqual(S_OK, getPropertyInteractionContext(nctx, 1, &pval));
    try std.testing.expectEqual(@as(u32, 42), pval);
    try std.testing.expectEqual(S_OK, destroyInteractionContext(nctx));
}
