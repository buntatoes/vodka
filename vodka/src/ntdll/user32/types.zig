// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Canonical Win32 User32 geometry, message, window-border, and presentation-mode types.
// Separating `swapchain_scaled` (Vulkan/DXGI via Bitters) from `opengl_drawable` (GLX/WGL)
// ensures OpenGL windows track real X11/XWayland framebuffer dimensions via WM_SIZE while
// DX11/DX12 swapchain windows preserve virtualized client dimensions and scaled pointer coords.

const std = @import("std");

pub const Point = extern struct {
    x: i32,
    y: i32,
};

pub const Rect = extern struct {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
};

pub const Msg = extern struct {
    hwnd: usize,
    message: u32,
    _pad0: u32 = 0,
    wParam: usize,
    lParam: isize,
    time: u32,
    pt_x: i32,
    pt_y: i32,
    lPrivate: u32 = 0,
};

pub const WindowPos = extern struct {
    hwnd: usize,
    hwndInsertAfter: usize,
    x: i32,
    y: i32,
    cx: i32,
    cy: i32,
    flags: u32,
    _pad: u32 = 0,
};

comptime {
    if (@sizeOf(Msg) != 48) @compileError("Win64 MSG must be 48 bytes");
    if (@sizeOf(WindowPos) != 40) @compileError("Win64 WINDOWPOS must be 40 bytes");
}

pub const PresentationMode = enum(u8) {
    /// Window has not bound a swapchain or OpenGL context yet.
    none = 0,
    /// DXGI / Vulkan WSI swapchain (Bitters scales backbuffer to physical window extent).
    swapchain_scaled = 1,
    /// OpenGL / WGL direct drawable (GLX FBO 0 has the exact X11 window pixel dimensions).
    opengl_drawable = 2,
};

pub const WindowBorders = struct {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
};

pub fn windowBorderDelta(style: u32, ex_style: u32) WindowBorders {
    var bx: i32 = 0;
    var by: i32 = 0;
    if ((style & 0x00040000) != 0) { // WS_THICKFRAME
        bx += 8;
        by += 8;
    } else if ((style & 0x00400000) != 0 or (ex_style & 0x00000001) != 0) { // WS_DLGFRAME | WS_EX_DLGMODALFRAME
        bx += 3;
        by += 3;
    } else if ((style & 0x00800000) != 0) { // WS_BORDER
        bx += 1;
        by += 1;
    }
    if ((ex_style & 0x00000200) != 0) { // WS_EX_CLIENTEDGE
        bx += 2;
        by += 2;
    } else if ((ex_style & 0x00020000) != 0) { // WS_EX_STATICEDGE
        bx += 1;
        by += 1;
    }
    var cap: i32 = 0;
    if ((style & 0x00C00000) == 0x00C00000) { // WS_CAPTION
        cap = if ((ex_style & 0x00000080) != 0) 18 else 23;
    }
    return .{ .left = bx, .top = by + cap, .right = bx, .bottom = by };
}

pub fn mapSurfaceToClientCoords(
    raw_x: i32,
    raw_y: i32,
    client_w: i32,
    client_h: i32,
    surf_w: i32,
    surf_h: i32,
    mode: PresentationMode,
) Point {
    if (client_w <= 0 or client_h <= 0) return .{ .x = raw_x, .y = raw_y };
    if (mode != .opengl_drawable and surf_w > 0 and surf_h > 0 and (surf_w != client_w or surf_h != client_h)) {
        const mx: i32 = @intCast(@divTrunc(@as(i64, raw_x) * @as(i64, client_w), @as(i64, surf_w)));
        const my: i32 = @intCast(@divTrunc(@as(i64, raw_y) * @as(i64, client_h), @as(i64, surf_h)));
        return .{
            .x = std.math.clamp(mx, 0, @max(client_w - 1, 0)),
            .y = std.math.clamp(my, 0, @max(client_h - 1, 0)),
        };
    }
    return .{
        .x = std.math.clamp(raw_x, 0, @max(client_w - 1, 0)),
        .y = std.math.clamp(raw_y, 0, @max(client_h - 1, 0)),
    };
}

pub fn mapClientToSurfaceCoords(
    cx: i32,
    cy: i32,
    client_w: i32,
    client_h: i32,
    surf_w: i32,
    surf_h: i32,
    mode: PresentationMode,
) Point {
    if (mode != .opengl_drawable and client_w > 0 and client_h > 0 and surf_w > 0 and surf_h > 0 and
        (surf_w != client_w or surf_h != client_h))
    {
        return .{
            .x = @intCast(@divTrunc(@as(i64, cx) * @as(i64, surf_w), @as(i64, client_w))),
            .y = @intCast(@divTrunc(@as(i64, cy) * @as(i64, surf_h), @as(i64, client_h))),
        };
    }
    return .{ .x = cx, .y = cy };
}

/// True only for real interactive presentation windows (ignores tiny SDL2/DXGI probe windows
/// and non-surface helper windows like Unity's hidden COM/input message windows).
pub fn isPrimarySurfaceWindow(
    has_surface: bool,
    has_presented: bool,
    visible: bool,
    is_message_only: bool,
    width: i32,
    height: i32,
) bool {
    if (is_message_only) return false;
    if (width < 64 or height < 64) return false;
    return has_presented or (has_surface and visible);
}
