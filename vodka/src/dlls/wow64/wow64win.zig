// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch wow64win.dll — Win32k 32-bit <-> 64-bit system service
// thunk descriptor table (`sdwhwin32`) and dispatcher.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const NTSTATUS = i32;
pub const STATUS_SUCCESS: NTSTATUS = abi.STATUS_SUCCESS;
pub const STATUS_INVALID_PARAMETER: NTSTATUS = abi.STATUS_INVALID_PARAMETER;
pub const STATUS_INVALID_SYSTEM_SERVICE: NTSTATUS = @bitCast(@as(u32, 0xC000001C));

pub const WIN32K_THUNK_TABLE_SIZE: usize = 64;

const Win32kThunkFn = *const fn (args32: ?[*]const u32) NTSTATUS;

const Win32kThreadState = struct {
    dispatch_count: u64 = 0,
    last_syscall_id: u32 = 0,
    focus_hwnd: u32 = 0,
    active_hwnd: u32 = 0,
    cursor_x: i32 = 0,
    cursor_y: i32 = 0,
    next_handle: u32 = 0x1001,
    dc_alloc_count: u32 = 0,
    window_count: u32 = 0,
    message_posted_count: u32 = 0,
};

threadlocal var tls_win32k: Win32kThreadState = .{};

fn thunkOk(_: ?[*]const u32) NTSTATUS {
    return STATUS_SUCCESS;
}

fn thunkRequireArg0(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0) return STATUS_INVALID_PARAMETER;
    return STATUS_SUCCESS;
}

fn thunkNtUserGetDC(args32: ?[*]const u32) NTSTATUS {
    _ = args32;
    tls_win32k.dc_alloc_count += 1;
    tls_win32k.next_handle += 4;
    return @bitCast(tls_win32k.next_handle);
}

fn thunkNtUserReleaseDC(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[1] == 0) return STATUS_INVALID_PARAMETER;
    if (tls_win32k.dc_alloc_count > 0) tls_win32k.dc_alloc_count -= 1;
    return 1;
}

fn thunkNtUserCreateWindowEx(args32: ?[*]const u32) NTSTATUS {
    _ = args32;
    tls_win32k.window_count += 1;
    tls_win32k.next_handle += 4;
    tls_win32k.active_hwnd = tls_win32k.next_handle;
    return @bitCast(tls_win32k.next_handle);
}

fn thunkNtUserDestroyWindow(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0) return STATUS_INVALID_PARAMETER;
    if (tls_win32k.window_count > 0) tls_win32k.window_count -= 1;
    if (tls_win32k.focus_hwnd == args[0]) tls_win32k.focus_hwnd = 0;
    if (tls_win32k.active_hwnd == args[0]) tls_win32k.active_hwnd = 0;
    return 1;
}

fn thunkNtUserSetFocus(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    const prev = tls_win32k.focus_hwnd;
    tls_win32k.focus_hwnd = args[0];
    return @bitCast(prev);
}

fn thunkNtUserGetFocus(_: ?[*]const u32) NTSTATUS {
    return @bitCast(tls_win32k.focus_hwnd);
}

fn thunkNtUserPostMessage(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0) return STATUS_INVALID_PARAMETER;
    tls_win32k.message_posted_count += 1;
    return 1;
}

fn thunkNtUserGetSystemMetrics(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    return switch (args[0]) {
        0 => 1920, // SM_CXSCREEN
        1 => 1080, // SM_CYSCREEN
        80 => 1, // SM_CMONITORS
        else => 0,
    };
}

fn thunkNtUserSetCursorPos(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    tls_win32k.cursor_x = @bitCast(args[0]);
    tls_win32k.cursor_y = @bitCast(args[1]);
    return 1;
}

fn thunkNtUserGetCursorPos(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0) return STATUS_INVALID_PARAMETER;
    return 1;
}

fn thunkNtGdiCreateCompatibleDC(args32: ?[*]const u32) NTSTATUS {
    _ = args32;
    tls_win32k.dc_alloc_count += 1;
    tls_win32k.next_handle += 4;
    return @bitCast(tls_win32k.next_handle);
}

fn thunkNtGdiDeleteObjectApp(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    if (args[0] == 0) return 0;
    return 1;
}

fn thunkNtGdiGetDeviceCaps(args32: ?[*]const u32) NTSTATUS {
    const args = args32 orelse return STATUS_INVALID_PARAMETER;
    return switch (args[1]) {
        8 => 1920, // HORZRES
        10 => 1080, // VERTRES
        12 => 32, // BITSPIXEL
        88, 90 => 96, // LOGPIXELSX / LOGPIXELSY
        else => 0,
    };
}

const win32k_handlers = [WIN32K_THUNK_TABLE_SIZE]Win32kThunkFn{
    &thunkNtUserGetDC, // 0: NtUserGetDC
    &thunkNtUserReleaseDC, // 1: NtUserReleaseDC
    &thunkNtUserCreateWindowEx, // 2: NtUserCreateWindowEx
    &thunkNtUserDestroyWindow, // 3: NtUserDestroyWindow
    &thunkOk, // 4: NtUserShowWindow
    &thunkOk, // 5: NtUserGetMessage
    &thunkOk, // 6: NtUserPeekMessage
    &thunkOk, // 7: NtUserDispatchMessage
    &thunkNtUserPostMessage, // 8: NtUserPostMessage
    &thunkOk, // 9: NtUserSendMessage
    &thunkNtUserGetSystemMetrics, // 10: NtUserGetSystemMetrics
    &thunkRequireArg0, // 11: NtUserGetWindowRect
    &thunkRequireArg0, // 12: NtUserGetClientRect
    &thunkNtUserSetFocus, // 13: NtUserSetFocus
    &thunkNtUserGetFocus, // 14: NtUserGetFocus
    &thunkOk, // 15: NtUserGetKeyState
    &thunkNtUserGetCursorPos, // 16: NtUserGetCursorPos
    &thunkNtUserSetCursorPos, // 17: NtUserSetCursorPos
    &thunkOk, // 18: NtUserMoveWindow
    &thunkOk, // 19: NtUserSetWindowPos
    &thunkOk, // 20: NtUserBeginPaint
    &thunkOk, // 21: NtUserEndPaint
    &thunkOk, // 22: NtUserInvalidateRect
    &thunkOk, // 23: NtUserUpdateWindow
    &thunkOk, // 24: NtUserRegisterClassExWOW
    &thunkOk, // 25: NtUserUnregisterClass
    &thunkOk, // 26: NtUserSetTimer
    &thunkOk, // 27: NtUserKillTimer
    &thunkOk, // 28: NtUserGetWindowLong
    &thunkOk, // 29: NtUserSetWindowLong
    &thunkOk, // 30: NtUserDefWindowProc
    &thunkOk, // 31: NtUserEnumDisplayMonitors
    &thunkNtGdiCreateCompatibleDC, // 32: NtGdiCreateCompatibleDC
    &thunkNtGdiDeleteObjectApp, // 33: NtGdiDeleteObjectApp
    &thunkOk, // 34: NtGdiBitBlt
    &thunkOk, // 35: NtGdiStretchBlt
    &thunkNtGdiGetDeviceCaps, // 36: NtGdiGetDeviceCaps
    &thunkOk, // 37: NtGdiCreateCompatibleBitmap
    &thunkOk, // 38: NtGdiCreateDIBSection
    &thunkOk, // 39: NtGdiSelectObject
    &thunkOk, // 40: NtGdiCreateSolidBrush
    &thunkOk, // 41: NtGdiCreatePen
    &thunkOk, // 42: NtGdiCreateFontIndirectW
    &thunkOk, // 43: NtGdiExtTextOutW
    &thunkOk, // 44: NtGdiPatBlt
    &thunkOk, // 45: NtGdiRectangle
    &thunkOk, // 46: NtGdiLineTo
    &thunkOk, // 47: NtGdiMoveToEx
    &thunkOk, // 48: NtGdiSetPixel
    &thunkOk, // 49: NtGdiGetPixel
    &thunkOk, // 50: NtGdiCreateRectRgn
    &thunkOk, // 51: NtGdiCombineRgn
    &thunkOk, // 52: NtGdiSelectClipRgn
    &thunkOk, // 53: NtGdiGetClipBox
    &thunkOk, // 54: NtGdiSaveDC
    &thunkOk, // 55: NtGdiRestoreDC
    &thunkOk, // 56: NtGdiSetBkColor
    &thunkOk, // 57: NtGdiSetTextColor
    &thunkOk, // 58: NtGdiSetBkMode
    &thunkOk, // 59: NtGdiFlush
    &thunkOk, // 60: NtGdiGetStockObject
    &thunkOk, // 61: NtGdiGetObjectW
    &thunkOk, // 62: NtGdiSetDIBitsToDeviceInternal
    &thunkOk, // 63: NtGdiGetDIBitsInternal
};

fn buildDescriptorTable() [WIN32K_THUNK_TABLE_SIZE]usize {
    var tbl: [WIN32K_THUNK_TABLE_SIZE]usize = undefined;
    for (0..WIN32K_THUNK_TABLE_SIZE) |i| {
        // Descriptor tag: high marker 0x5732_0000 ('W2') | Win32k syscall index (0x1000 + i)
        tbl[i] = 0x5732_1000 + i;
    }
    return tbl;
}

/// Exported Win32k WoW64 service descriptor table.
pub export var sdwhwin32: [WIN32K_THUNK_TABLE_SIZE]usize = buildDescriptorTable();

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn Wow64Win32Dispatch(syscall_id: u32, args32: ?[*]const u32) callconv(win_cc) NTSTATUS {
    tls_win32k.dispatch_count += 1;
    tls_win32k.last_syscall_id = syscall_id;

    // Accept either raw Win32k syscall IDs (0x1000..0x103F) or 0-based indices (0..63).
    const idx: usize = @intCast(syscall_id & 0x0FFF);
    if (idx >= WIN32K_THUNK_TABLE_SIZE) {
        return STATUS_INVALID_SYSTEM_SERVICE;
    }
    return win32k_handlers[idx](args32);
}

pub export fn Wow64Win32GetTableSize() callconv(win_cc) u32 {
    return @intCast(WIN32K_THUNK_TABLE_SIZE);
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

test "wow64win sdwhwin32 descriptor table and Win32k syscall dispatch" {
    try std.testing.expectEqual(@as(u32, 64), Wow64Win32GetTableSize());
    try std.testing.expectEqual(@as(usize, 0x5732_1000), sdwhwin32[0]);
    try std.testing.expectEqual(@as(usize, 0x5732_103F), sdwhwin32[63]);

    // NtUserCreateWindowEx (id 0x1002)
    const hwnd: u32 = @bitCast(Wow64Win32Dispatch(0x1002, null));
    try std.testing.expect(hwnd != 0);

    // NtUserSetFocus / NtUserGetFocus
    const focus_args = [_]u32{hwnd};
    _ = Wow64Win32Dispatch(0x100D, &focus_args);
    const cur_focus: u32 = @bitCast(Wow64Win32Dispatch(0x100E, null));
    try std.testing.expectEqual(hwnd, cur_focus);

    // NtUserGetSystemMetrics(SM_CXSCREEN=0)
    const sm_args = [_]u32{0};
    try std.testing.expectEqual(@as(i32, 1920), Wow64Win32Dispatch(0x100A, &sm_args));

    // NtGdiGetDeviceCaps(hdc, LOGPIXELSX=88)
    const caps_args = [_]u32{ 1, 88 };
    try std.testing.expectEqual(@as(i32, 96), Wow64Win32Dispatch(0x1024, &caps_args));

    // Out-of-range service ID
    try std.testing.expectEqual(STATUS_INVALID_SYSTEM_SERVICE, Wow64Win32Dispatch(0x1FFF, null));
}
