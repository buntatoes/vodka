// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE msls31.dll (Microsoft Line Services).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const lserrNone: i32 = 0;
pub const lserrInvalidParameter: i32 = -1;
pub const lserrOutOfMemory: i32 = -2;
pub const lserrInvalidContext: i32 = -5;
pub const lserrInvalidLine: i32 = -6;

pub const LSDEVRES = extern struct {
    dxp_inch: u32,
    dyp_inch: u32,
    dxr_inch: u32,
    dyr_inch: u32,
};

pub const LSLINFO = extern struct {
    f_forced_break: abi.DllBool,
    f_tab_in_line: abi.DllBool,
    f_hyphenated: abi.DllBool,
    cp_lim: i32,
    cp_lim_normal: i32,
    dcp_depend: i32,
    dvp_ascent: i32,
    dvp_descent: i32,
    dur: i32,
    dur_incl_trailing: i32,
    endr: u32,
};

pub const LSQSUBINFO = extern struct {
    id_obj: u32,
    cp_first_subline: i32,
    dcp_subline: i32,
    u_start_subline: i32,
    u_offset_in_subline: i32,
};

pub const POINT = extern struct {
    x: i32,
    y: i32,
};

const LsContext = struct {
    active: bool = false,
    is_display: bool = true,
    is_ref_equal_pres: bool = true,
    dev_res: LSDEVRES = .{ .dxp_inch = 96, .dyp_inch = 96, .dxr_inch = 96, .dyr_inch = 96 },
    break_classes: u32 = 0,
    compression_enabled: bool = false,
    active_lines: u32 = 0,
};

const LsLine = struct {
    active: bool = false,
    ctx_idx: usize = 0,
    cp_first: i32 = 0,
    cp_lim: i32 = 0,
    dur: i32 = 0,
    ascent: i32 = 12,
    descent: i32 = 4,
    displayed_count: u32 = 0,
};

const MAX_CONTEXTS = 16;
const MAX_LINES = 32;
const DEFAULT_CHAR_WIDTH: i32 = 8;

var g_contexts: [MAX_CONTEXTS]LsContext = @splat(.{});
var g_lines: [MAX_LINES]LsLine = @splat(.{});

fn ctxIndex(h: ?*anyopaque) ?usize {
    const p = h orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_contexts[0]);
    if (addr < base) return null;
    const diff = addr - base;
    if (diff % @sizeOf(LsContext) != 0) return null;
    const idx = diff / @sizeOf(LsContext);
    if (idx >= MAX_CONTEXTS or !g_contexts[idx].active) return null;
    return idx;
}

fn lineIndex(h: ?*anyopaque) ?usize {
    const p = h orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_lines[0]);
    if (addr < base) return null;
    const diff = addr - base;
    if (diff % @sizeOf(LsLine) != 0) return null;
    const idx = diff / @sizeOf(LsLine);
    if (idx >= MAX_LINES or !g_lines[idx].active) return null;
    return idx;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn LsCreateContext(
    plsci: ?*const anyopaque,
    pplsc: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = plsci;
    const out = pplsc orelse return lserrInvalidParameter;
    out.* = null;
    for (&g_contexts) |*ctx| {
        if (!ctx.active) {
            ctx.* = .{ .active = true };
            out.* = @ptrCast(ctx);
            return lserrNone;
        }
    }
    return lserrOutOfMemory;
}

pub export fn LsDestroyContext(plsc: ?*anyopaque) callconv(abi.win_cc) i32 {
    const idx = ctxIndex(plsc) orelse return lserrInvalidContext;
    for (&g_lines) |*ln| {
        if (ln.active and ln.ctx_idx == idx) ln.* = .{};
    }
    g_contexts[idx] = .{};
    return lserrNone;
}

pub export fn LsSetDoc(
    plsc: ?*anyopaque,
    f_display: abi.DllBool,
    f_equal_pres_ref: abi.DllBool,
    plsdevres: ?*const LSDEVRES,
) callconv(abi.win_cc) i32 {
    const idx = ctxIndex(plsc) orelse return lserrInvalidContext;
    const res = plsdevres orelse return lserrInvalidParameter;
    if (res.dxp_inch == 0 or res.dyp_inch == 0) return lserrInvalidParameter;
    g_contexts[idx].is_display = (f_display != abi.dllFalse());
    g_contexts[idx].is_ref_equal_pres = (f_equal_pres_ref != abi.dllFalse());
    g_contexts[idx].dev_res = res.*;
    return lserrNone;
}

pub export fn LsSetBreaking(
    plsc: ?*anyopaque,
    c_brk_classes: u32,
    rg_brk_cond: ?*const anyopaque,
) callconv(abi.win_cc) i32 {
    _ = rg_brk_cond;
    const idx = ctxIndex(plsc) orelse return lserrInvalidContext;
    g_contexts[idx].break_classes = c_brk_classes;
    return lserrNone;
}

pub export fn LsSetCompression(
    plsc: ?*anyopaque,
    c_priorities: u32,
    c_mod_width_classes: u32,
    rg_mod_width_pairs: ?*const anyopaque,
) callconv(abi.win_cc) i32 {
    _ = c_mod_width_classes;
    _ = rg_mod_width_pairs;
    const idx = ctxIndex(plsc) orelse return lserrInvalidContext;
    g_contexts[idx].compression_enabled = (c_priorities > 0);
    return lserrNone;
}

pub export fn LsCreateLine(
    plsc: ?*anyopaque,
    cp_first: i32,
    dua_column: i32,
    p_break_rec_in: ?*const anyopaque,
    c_break_rec_in: u32,
    c_break_rec_out_max: u32,
    p_break_rec_out: ?*anyopaque,
    pc_break_rec_out: ?*u32,
    plslinfo: ?*LSLINFO,
    pplsl: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = p_break_rec_in;
    _ = c_break_rec_in;
    _ = c_break_rec_out_max;
    _ = p_break_rec_out;
    const cidx = ctxIndex(plsc) orelse return lserrInvalidContext;
    const out = pplsl orelse return lserrInvalidParameter;
    out.* = null;
    if (dua_column < 0) return lserrInvalidParameter;
    if (pc_break_rec_out) |pc| pc.* = 0;

    const chars_fit: i32 = @max(@as(i32, 1), @divTrunc(dua_column, DEFAULT_CHAR_WIDTH));
    const width: i32 = chars_fit * DEFAULT_CHAR_WIDTH;

    for (&g_lines) |*ln| {
        if (!ln.active) {
            ln.* = .{
                .active = true,
                .ctx_idx = cidx,
                .cp_first = cp_first,
                .cp_lim = cp_first + chars_fit,
                .dur = width,
                .ascent = 12,
                .descent = 4,
                .displayed_count = 0,
            };
            g_contexts[cidx].active_lines += 1;
            if (plslinfo) |info| {
                info.* = .{
                    .f_forced_break = abi.dllFalse(),
                    .f_tab_in_line = abi.dllFalse(),
                    .f_hyphenated = abi.dllFalse(),
                    .cp_lim = ln.cp_lim,
                    .cp_lim_normal = ln.cp_lim,
                    .dcp_depend = 0,
                    .dvp_ascent = ln.ascent,
                    .dvp_descent = ln.descent,
                    .dur = ln.dur,
                    .dur_incl_trailing = ln.dur,
                    .endr = 0,
                };
            }
            out.* = @ptrCast(ln);
            return lserrNone;
        }
    }
    return lserrOutOfMemory;
}

pub export fn LsDestroyLine(plsc: ?*anyopaque, plsl: ?*anyopaque) callconv(abi.win_cc) i32 {
    const cidx = ctxIndex(plsc) orelse return lserrInvalidContext;
    const lidx = lineIndex(plsl) orelse return lserrInvalidLine;
    if (g_lines[lidx].ctx_idx != cidx) return lserrInvalidLine;
    g_lines[lidx] = .{};
    if (g_contexts[cidx].active_lines > 0) g_contexts[cidx].active_lines -= 1;
    return lserrNone;
}

pub export fn LsDisplayLine(
    plsl: ?*anyopaque,
    ppt_start: ?*const POINT,
    u_display_mode: u32,
    prc_clip: ?*const anyopaque,
) callconv(abi.win_cc) i32 {
    _ = ppt_start;
    _ = u_display_mode;
    _ = prc_clip;
    const lidx = lineIndex(plsl) orelse return lserrInvalidLine;
    g_lines[lidx].displayed_count +%= 1;
    return lserrNone;
}

pub export fn LsQueryLineCpPpoint(
    plsl: ?*anyopaque,
    cp_query: i32,
    c_depth_max: u32,
    p_subline_info: ?[*]LSQSUBINFO,
    pc_actual_depth: ?*u32,
    p_text_cell: ?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = p_text_cell;
    const lidx = lineIndex(plsl) orelse return lserrInvalidLine;
    const ln = &g_lines[lidx];
    if (cp_query < ln.cp_first or cp_query > ln.cp_lim) return lserrInvalidParameter;

    if (pc_actual_depth) |d| d.* = 1;
    if (p_subline_info) |arr| {
        if (c_depth_max > 0) {
            arr[0] = .{
                .id_obj = 0,
                .cp_first_subline = ln.cp_first,
                .dcp_subline = ln.cp_lim - ln.cp_first,
                .u_start_subline = 0,
                .u_offset_in_subline = (cp_query - ln.cp_first) * DEFAULT_CHAR_WIDTH,
            };
        }
    }
    return lserrNone;
}

test "msls31 context, doc setup, line layout, cp query, and cleanup" {
    var ctx: ?*anyopaque = null;
    try std.testing.expectEqual(lserrNone, LsCreateContext(null, &ctx));
    try std.testing.expect(ctx != null);

    const res = LSDEVRES{ .dxp_inch = 96, .dyp_inch = 96, .dxr_inch = 96, .dyr_inch = 96 };
    try std.testing.expectEqual(lserrNone, LsSetDoc(ctx, abi.dllTrue(), abi.dllTrue(), &res));
    try std.testing.expectEqual(lserrNone, LsSetBreaking(ctx, 4, null));
    try std.testing.expectEqual(lserrNone, LsSetCompression(ctx, 2, 0, null));

    var info: LSLINFO = undefined;
    var line: ?*anyopaque = null;
    try std.testing.expectEqual(lserrNone, LsCreateLine(ctx, 10, 160, null, 0, 0, null, null, &info, &line));
    try std.testing.expectEqual(@as(i32, 30), info.cp_lim);
    try std.testing.expectEqual(@as(i32, 160), info.dur);

    var sub: [1]LSQSUBINFO = undefined;
    var depth: u32 = 0;
    try std.testing.expectEqual(lserrNone, LsQueryLineCpPpoint(line, 15, 1, &sub, &depth, null));
    try std.testing.expectEqual(@as(u32, 1), depth);
    try std.testing.expectEqual(@as(i32, 40), sub[0].u_offset_in_subline);

    const pt = POINT{ .x = 0, .y = 0 };
    try std.testing.expectEqual(lserrNone, LsDisplayLine(line, &pt, 0, null));
    try std.testing.expectEqual(lserrNone, LsDestroyLine(ctx, line));
    try std.testing.expectEqual(lserrNone, LsDestroyContext(ctx));
}
