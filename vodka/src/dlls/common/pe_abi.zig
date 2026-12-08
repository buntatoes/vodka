// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Shared Win32 / Win64 PE DLL ABI primitives for Vodka from-scratch DLLs.
// Portable across x86_64-windows, i386-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");

pub const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

pub fn dllTrue() DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

pub fn dllFalse() DllBool {
    return if (builtin.os.tag == .windows) .FALSE else 0;
}

pub const S_OK: i32 = 0;
pub const S_FALSE: i32 = 1;
pub const E_NOTIMPL: i32 = @bitCast(@as(u32, 0x80004001));
pub const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x80004002));
pub const E_POINTER: i32 = @bitCast(@as(u32, 0x80004003));
pub const E_ABORT: i32 = @bitCast(@as(u32, 0x80004004));
pub const E_FAIL: i32 = @bitCast(@as(u32, 0x80004005));
pub const E_UNEXPECTED: i32 = @bitCast(@as(u32, 0x8000FFFF));
// By order of the Peaky Blinders: no unauthorized handle passes Garrison Lane.
pub const E_ACCESSDENIED: i32 = @bitCast(@as(u32, 0x80070005));
pub const E_HANDLE: i32 = @bitCast(@as(u32, 0x80070006));
pub const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007000E));
pub const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x80070057));
pub const CLASS_E_CLASSNOTAVAILABLE: i32 = @bitCast(@as(u32, 0x80040111));
pub const CLASS_E_NOAGGREGATION: i32 = @bitCast(@as(u32, 0x80040110));
pub const SELFREG_E_CLASS: i32 = @bitCast(@as(u32, 0x80040201));

pub const ERROR_SUCCESS: u32 = 0;
pub const ERROR_INVALID_FUNCTION: u32 = 1;
pub const ERROR_FILE_NOT_FOUND: u32 = 2;
pub const ERROR_ACCESS_DENIED: u32 = 5;
pub const ERROR_INVALID_HANDLE: u32 = 6;
pub const ERROR_NOT_ENOUGH_MEMORY: u32 = 8;
pub const ERROR_OUTOFMEMORY: u32 = 14;
pub const ERROR_NOT_SUPPORTED: u32 = 50;
pub const ERROR_INVALID_PARAMETER: u32 = 87;
pub const ERROR_CALL_NOT_IMPLEMENTED: u32 = 120;
pub const ERROR_INSUFFICIENT_BUFFER: u32 = 122;
pub const ERROR_MOD_NOT_FOUND: u32 = 126;
pub const ERROR_PROC_NOT_FOUND: u32 = 127;
pub const ERROR_NO_MORE_ITEMS: u32 = 259;

pub const STATUS_SUCCESS: i32 = 0;
pub const STATUS_NOT_IMPLEMENTED: i32 = @bitCast(@as(u32, 0xC0000002));
pub const STATUS_INVALID_PARAMETER: i32 = @bitCast(@as(u32, 0xC000000D));
pub const STATUS_NO_MEMORY: i32 = @bitCast(@as(u32, 0xC0000017));
pub const STATUS_ACCESS_DENIED: i32 = @bitCast(@as(u32, 0xC0000022));
pub const STATUS_BUFFER_TOO_SMALL: i32 = @bitCast(@as(u32, 0xC0000023));
pub const STATUS_OBJECT_NAME_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC0000034));

pub const Guid = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,

    pub fn eql(a: Guid, b: Guid) bool {
        return a.data1 == b.data1 and a.data2 == b.data2 and a.data3 == b.data3 and
            std.mem.eql(u8, &a.data4, &b.data4);
    }
};

pub const IID_IUnknown = Guid{
    .data1 = 0x00000000,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub const IID_IClassFactory = Guid{
    .data1 = 0x00000001,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub const IID_IDispatch = Guid{
    .data1 = 0x00020400,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

test "pe_abi GUID equality and HRESULT constants" {
    try std.testing.expect(IID_IUnknown.eql(IID_IUnknown));
    try std.testing.expect(!IID_IUnknown.eql(IID_IClassFactory));
    try std.testing.expectEqual(@as(u32, 0x80004001), @as(u32, @bitCast(E_NOTIMPL)));
    try std.testing.expectEqual(@as(u32, 0x80040111), @as(u32, @bitCast(CLASS_E_CLASSNOTAVAILABLE)));
}
