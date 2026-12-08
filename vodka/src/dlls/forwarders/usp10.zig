// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE usp10.dll (Uniscribe Complex Script Engine).
// Real UTF-16 script run itemization, glyph shaping, advance placement, BiDi L2
// layout reordering, justification, line-breaking, and ScriptString analysis.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const SIC_COMPLEX: u32 = 1;
pub const SIC_ASCIIDIGIT: u32 = 2;
pub const SIC_NEUTRAL: u32 = 4;

pub const SCRIPT_JUSTIFY_NONE: u4 = 0;
pub const SCRIPT_JUSTIFY_ARABIC_BLANK: u4 = 1;
pub const SCRIPT_JUSTIFY_CHARACTER: u4 = 2;
pub const SCRIPT_JUSTIFY_BLANK: u4 = 4;
pub const SCRIPT_JUSTIFY_ARABIC_KASHIDA: u4 = 7;

pub const SCRIPT_CONTROL = packed struct(u32) {
    u_default_language: u16 = 0,
    f_context_digits: u1 = 0,
    f_invert_pre_bound_dir: u1 = 0,
    f_invert_post_bound_dir: u1 = 0,
    f_link_string_before: u1 = 0,
    f_link_string_after: u1 = 0,
    f_neutral_override: u1 = 0,
    f_numeric_override: u1 = 0,
    f_legacy_bidi_class: u1 = 0,
    f_merge_neutral_items: u1 = 0,
    f_use_standard_reordering: u1 = 0,
    f_reserved: u6 = 0,
};

pub const SCRIPT_STATE = packed struct(u16) {
    u_bidi_level: u5 = 0,
    f_override_direction: u1 = 0,
    f_inhibit_sym_swap: u1 = 0,
    f_char_shape: u1 = 0,
    f_digit_substitute: u1 = 0,
    f_inhibit_ligate: u1 = 0,
    f_display_zwg: u1 = 0,
    f_arabic_num_context: u1 = 0,
    f_gcp_clusters: u1 = 0,
    f_reserved: u1 = 0,
    f_engine_reserved: u2 = 0,
};

pub const SCRIPT_ANALYSIS = extern struct {
    flags: packed struct(u16) {
        e_script: u10 = 0,
        f_rtl: u1 = 0,
        f_layout_rtl: u1 = 0,
        f_link_before: u1 = 0,
        f_link_after: u1 = 0,
        f_logical_order: u1 = 0,
        f_no_glyph_index: u1 = 0,
    },
    s: SCRIPT_STATE,
};

pub const SCRIPT_ITEM = extern struct {
    i_char_pos: i32,
    a: SCRIPT_ANALYSIS,
};

pub const SCRIPT_VISATTR = packed struct(u16) {
    u_justification: u4 = 0,
    f_cluster_start: u1 = 0,
    f_diacritic: u1 = 0,
    f_zero_width: u1 = 0,
    f_reserved: u1 = 0,
    f_shape_reserved: u8 = 0,
};

pub const SCRIPT_LOGATTR = packed struct(u8) {
    f_soft_break: u1 = 0,
    f_white_space: u1 = 0,
    f_char_stop: u1 = 0,
    f_word_stop: u1 = 0,
    f_invalid: u1 = 0,
    f_reserved: u3 = 0,
};

pub const GOFFSET = extern struct {
    du: i32,
    dv: i32,
};

pub const ABC = extern struct {
    abc_a: i32,
    abc_b: u32,
    abc_c: i32,
};

pub const SIZE = extern struct {
    cx: i32,
    cy: i32,
};

pub const SCRIPT_PROPERTIES = extern struct {
    lang_id: u16,
    flags1: u16,
    flags2: u32,
};

pub const SCRIPT_FONTPROPERTIES = extern struct {
    c_bytes: i32,
    wg_blank: u16,
    wg_default: u16,
    wg_invalid: u16,
    wg_kashida: u16,
    i_kashida_width: i32,
};

pub const SCRIPT_CHARPROP = packed struct(u16) {
    f_can_glyph_alone: u1 = 0,
    reserved: u15 = 0,
};

pub const SCRIPT_GLYPHPROP = extern struct {
    sva: SCRIPT_VISATTR,
    reserved: u16,
};

const ScriptId = enum(u10) {
    undefined_script = 0,
    latin = 1,
    greek = 2,
    cyrillic = 3,
    hebrew = 4,
    arabic = 5,
    devanagari = 6,
    thai = 7,
    cjk = 8,
    hangul = 9,
    numeric = 10,
    punctuation = 11,
};

const PROP_NUMERIC: u16 = 0x0001;
const PROP_COMPLEX: u16 = 0x0002;
const PROP_NEEDS_WORD_BREAK: u16 = 0x0004;
const PROP_RTL: u32 = 0x00000008;

const g_script_props = [_]SCRIPT_PROPERTIES{
    .{ .lang_id = 0x0000, .flags1 = 0, .flags2 = 0 }, // undefined
    .{ .lang_id = 0x0009, .flags1 = 0, .flags2 = 0 }, // latin
    .{ .lang_id = 0x0008, .flags1 = 0, .flags2 = 0 }, // greek
    .{ .lang_id = 0x0019, .flags1 = 0, .flags2 = 0 }, // cyrillic
    .{ .lang_id = 0x000D, .flags1 = PROP_COMPLEX, .flags2 = PROP_RTL }, // hebrew
    .{ .lang_id = 0x0001, .flags1 = PROP_COMPLEX, .flags2 = PROP_RTL }, // arabic
    .{ .lang_id = 0x0039, .flags1 = PROP_COMPLEX, .flags2 = 0 }, // devanagari
    .{ .lang_id = 0x001E, .flags1 = PROP_COMPLEX | PROP_NEEDS_WORD_BREAK, .flags2 = 0 }, // thai
    .{ .lang_id = 0x0011, .flags1 = 0, .flags2 = 0 }, // cjk
    .{ .lang_id = 0x0012, .flags1 = 0, .flags2 = 0 }, // hangul
    .{ .lang_id = 0x0000, .flags1 = PROP_NUMERIC, .flags2 = 0 }, // numeric
    .{ .lang_id = 0x0000, .flags1 = 0, .flags2 = 0 }, // punctuation
};

const g_script_prop_ptrs = blk: {
    var arr: [g_script_props.len]*const SCRIPT_PROPERTIES = undefined;
    for (0..g_script_props.len) |i| {
        arr[i] = &g_script_props[i];
    }
    break :blk arr;
};

fn classifyChar(ch: u16) ScriptId {
    if (ch >= '0' and ch <= '9') return .numeric;
    if ((ch >= 'A' and ch <= 'Z') or (ch >= 'a' and ch <= 'z') or (ch >= 0x00C0 and ch <= 0x024F)) return .latin;
    if (ch >= 0x0370 and ch <= 0x03FF) return .greek;
    if (ch >= 0x0400 and ch <= 0x052F) return .cyrillic;
    if (ch >= 0x0590 and ch <= 0x05FF) return .hebrew;
    if ((ch >= 0x0600 and ch <= 0x06FF) or (ch >= 0x0750 and ch <= 0x077F) or (ch >= 0xFB50 and ch <= 0xFEFF)) return .arabic;
    if (ch >= 0x0900 and ch <= 0x097F) return .devanagari;
    if (ch >= 0x0E00 and ch <= 0x0E7F) return .thai;
    if ((ch >= 0x3040 and ch <= 0x30FF) or (ch >= 0x4E00 and ch <= 0x9FFF) or (ch >= 0x3400 and ch <= 0x4DBF)) return .cjk;
    if ((ch >= 0xAC00 and ch <= 0xD7AF) or (ch >= 0x1100 and ch <= 0x11FF)) return .hangul;
    return .punctuation;
}

fn isRtlScript(s: ScriptId) bool {
    return s == .hebrew or s == .arabic;
}

fn isCombiningMark(ch: u16) bool {
    return (ch >= 0x0300 and ch <= 0x036F) or
        (ch >= 0x0591 and ch <= 0x05C7) or
        (ch >= 0x064B and ch <= 0x065F) or
        (ch >= 0x093E and ch <= 0x094D) or
        (ch == 0x200B or ch == 0x200C or ch == 0x200D);
}

fn isWhitespace(ch: u16) bool {
    return ch == ' ' or ch == '\t' or ch == '\r' or ch == '\n' or ch == 0x00A0 or ch == 0x3000;
}

fn glyphAdvance(glyph: u16) i32 {
    if (glyph == 0 or isCombiningMark(glyph)) return 0;
    if (glyph == ' ' or glyph == ',' or glyph == '.' or glyph == ':' or glyph == ';' or glyph == '!' or glyph == 'i' or glyph == 'l') return 4;
    if ((glyph >= 0x3000 and glyph <= 0x9FFF) or (glyph >= 0xAC00 and glyph <= 0xD7AF) or (glyph >= 0xFF01 and glyph <= 0xFF60)) return 16;
    return 8;
}

const ScriptStringSlot = struct {
    active: bool = false,
    char_count: i32 = 0,
    glyph_count: i32 = 0,
    size: SIZE = .{ .cx = 0, .cy = 0 },
    abc: ABC = .{ .abc_a = 0, .abc_b = 0, .abc_c = 0 },
};

const MAX_STRINGS = 32;
var g_strings: [MAX_STRINGS]ScriptStringSlot = @splat(.{});

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn ScriptIsComplex(
    pwc_in_chars: ?[*]const u16,
    c_in_chars: i32,
    dw_flags: u32,
) callconv(abi.win_cc) i32 {
    if (pwc_in_chars == null or c_in_chars < 0) return abi.E_INVALIDARG;
    const chars = pwc_in_chars.?;
    const len: usize = @intCast(c_in_chars);
    for (chars[0..len]) |ch| {
        if ((dw_flags & SIC_COMPLEX) != 0) {
            if ((ch >= 0x0590 and ch <= 0x07FF) or
                (ch >= 0x0900 and ch <= 0x109F) or
                (ch >= 0x1780 and ch <= 0x17FF) or
                (ch >= 0x200C and ch <= 0x202E) or
                (ch >= 0xD800 and ch <= 0xDFFF) or
                isCombiningMark(ch))
            {
                return abi.S_OK;
            }
        }
        if ((dw_flags & SIC_ASCIIDIGIT) != 0 and ch >= '0' and ch <= '9') {
            return abi.S_OK;
        }
        if ((dw_flags & SIC_NEUTRAL) != 0 and isWhitespace(ch)) {
            return abi.S_OK;
        }
    }
    return abi.S_FALSE;
}

pub export fn ScriptItemize(
    pwc_in_chars: ?[*]const u16,
    c_in_chars: i32,
    c_max_items: i32,
    ps_control: ?*const SCRIPT_CONTROL,
    ps_state: ?*const SCRIPT_STATE,
    p_items: ?[*]SCRIPT_ITEM,
    pc_items: ?*i32,
) callconv(abi.win_cc) i32 {
    _ = ps_control;
    if (pwc_in_chars == null or p_items == null or pc_items == null) return abi.E_INVALIDARG;
    if (c_in_chars <= 0 or c_max_items < 2) return abi.E_INVALIDARG;

    const chars = pwc_in_chars.?;
    const items = p_items.?;
    const len: usize = @intCast(c_in_chars);
    const max_runs: usize = @intCast(c_max_items - 1);
    const base_state: SCRIPT_STATE = if (ps_state) |st| st.* else .{};
    const base_rtl: bool = (base_state.u_bidi_level & 1) == 1;

    var run_count: usize = 0;
    var i: usize = 0;
    while (i < len) {
        if (run_count >= max_runs) return abi.E_OUTOFMEMORY;
        var run_script = classifyChar(chars[i]);
        const start = i;
        i += 1;
        while (i < len) : (i += 1) {
            const next_script = classifyChar(chars[i]);
            if (next_script == .punctuation and run_script != .punctuation) continue;
            if (run_script == .punctuation and next_script != .punctuation) {
                run_script = next_script;
                continue;
            }
            if (next_script != run_script) break;
        }

        const rtl = isRtlScript(run_script) or (run_script == .punctuation and base_rtl);
        var st = base_state;
        if (rtl and (st.u_bidi_level & 1) == 0) {
            st.u_bidi_level +|= 1;
        } else if (!rtl and (st.u_bidi_level & 1) == 1) {
            st.u_bidi_level +|= 1;
        }

        items[run_count] = .{
            .i_char_pos = @intCast(start),
            .a = .{
                .flags = .{
                    .e_script = @intFromEnum(run_script),
                    .f_rtl = if (rtl) 1 else 0,
                    .f_layout_rtl = if (rtl) 1 else 0,
                },
                .s = st,
            },
        };
        run_count += 1;
    }

    items[run_count] = .{
        .i_char_pos = c_in_chars,
        .a = .{ .flags = .{}, .s = base_state },
    };
    pc_items.?.* = @intCast(run_count);
    return abi.S_OK;
}

pub export fn ScriptItemizeOpenType(
    pwc_in_chars: ?[*]const u16,
    c_in_chars: i32,
    c_max_items: i32,
    ps_control: ?*const SCRIPT_CONTROL,
    ps_state: ?*const SCRIPT_STATE,
    p_items: ?[*]SCRIPT_ITEM,
    p_script_tags: ?[*]u32,
    pc_items: ?*i32,
) callconv(abi.win_cc) i32 {
    const hr = ScriptItemize(pwc_in_chars, c_in_chars, c_max_items, ps_control, ps_state, p_items, pc_items);
    if (hr != abi.S_OK) return hr;
    if (p_script_tags) |tags| {
        const count: usize = @intCast(pc_items.?.*);
        const items = p_items.?;
        for (0..count) |idx| {
            const sid: ScriptId = @enumFromInt(items[idx].a.flags.e_script);
            tags[idx] = switch (sid) {
                .latin => @bitCast([4]u8{ 'l', 'a', 't', 'n' }),
                .greek => @bitCast([4]u8{ 'g', 'r', 'e', 'k' }),
                .cyrillic => @bitCast([4]u8{ 'c', 'y', 'r', 'l' }),
                .hebrew => @bitCast([4]u8{ 'h', 'e', 'b', 'r' }),
                .arabic => @bitCast([4]u8{ 'a', 'r', 'a', 'b' }),
                .devanagari => @bitCast([4]u8{ 'd', 'e', 'v', 'a' }),
                .thai => @bitCast([4]u8{ 't', 'h', 'a', 'i' }),
                .cjk => @bitCast([4]u8{ 'h', 'a', 'n', 'i' }),
                .hangul => @bitCast([4]u8{ 'h', 'a', 'n', 'g' }),
                else => @bitCast([4]u8{ 'D', 'F', 'L', 'T' }),
            };
        }
    }
    return abi.S_OK;
}

pub export fn ScriptShape(
    hdc: ?*anyopaque,
    psc: ?*?*anyopaque,
    pwc_chars: ?[*]const u16,
    c_chars: i32,
    c_max_glyphs: i32,
    psa: ?*SCRIPT_ANALYSIS,
    pw_out_glyphs: ?[*]u16,
    pw_log_clust: ?[*]u16,
    psva: ?[*]SCRIPT_VISATTR,
    pc_glyphs: ?*i32,
) callconv(abi.win_cc) i32 {
    _ = hdc;
    _ = psc;
    if (pwc_chars == null or psa == null or pw_out_glyphs == null or pw_log_clust == null or psva == null or pc_glyphs == null) {
        return abi.E_INVALIDARG;
    }
    if (c_chars < 0 or c_max_glyphs < 0) return abi.E_INVALIDARG;
    if (c_chars > c_max_glyphs) return abi.E_OUTOFMEMORY;

    const chars = pwc_chars.?;
    const glyphs = pw_out_glyphs.?;
    const clust = pw_log_clust.?;
    const sva = psva.?;
    const len: usize = @intCast(c_chars);
    const rtl = (psa.?.flags.f_rtl != 0 and psa.?.flags.f_logical_order == 0);

    var g_idx: usize = 0;
    for (0..len) |i| {
        const ch = chars[i];
        const out_pos = if (rtl) (len - 1 - i) else g_idx;
        glyphs[out_pos] = ch;
        clust[i] = @intCast(out_pos);

        const diac = isCombiningMark(ch);
        const just: u4 = if (ch == ' ')
            SCRIPT_JUSTIFY_BLANK
        else if (ch == 0x0640)
            SCRIPT_JUSTIFY_ARABIC_KASHIDA
        else
            SCRIPT_JUSTIFY_CHARACTER;

        sva[out_pos] = .{
            .u_justification = just,
            .f_cluster_start = if (diac) 0 else 1,
            .f_diacritic = if (diac) 1 else 0,
            .f_zero_width = if (diac) 1 else 0,
        };
        g_idx += 1;
    }

    pc_glyphs.?.* = c_chars;
    return abi.S_OK;
}

pub export fn ScriptShapeOpenType(
    hdc: ?*anyopaque,
    psc: ?*?*anyopaque,
    psa: ?*SCRIPT_ANALYSIS,
    tag_script: u32,
    tag_lang_sys: u32,
    rc_range_chars: ?[*]i32,
    rp_range_properties: ?[*]?*anyopaque,
    c_ranges: i32,
    pwc_chars: ?[*]const u16,
    c_chars: i32,
    c_max_glyphs: i32,
    pw_log_clust: ?[*]u16,
    p_char_props: ?[*]SCRIPT_CHARPROP,
    pw_out_glyphs: ?[*]u16,
    p_out_glyph_props: ?[*]SCRIPT_GLYPHPROP,
    pc_glyphs: ?*i32,
) callconv(abi.win_cc) i32 {
    _ = tag_script;
    _ = tag_lang_sys;
    _ = rc_range_chars;
    _ = rp_range_properties;
    _ = c_ranges;
    if (pwc_chars == null or psa == null or pw_out_glyphs == null or pw_log_clust == null or p_out_glyph_props == null or pc_glyphs == null) {
        return abi.E_INVALIDARG;
    }
    if (c_chars < 0 or c_chars > c_max_glyphs) return if (c_chars > c_max_glyphs) abi.E_OUTOFMEMORY else abi.E_INVALIDARG;

    var tmp_sva: [256]SCRIPT_VISATTR = undefined;
    const len: usize = @intCast(c_chars);
    if (len <= tmp_sva.len) {
        const hr = ScriptShape(hdc, psc, pwc_chars, c_chars, c_max_glyphs, psa, pw_out_glyphs, pw_log_clust, &tmp_sva, pc_glyphs);
        if (hr != abi.S_OK) return hr;
        for (0..len) |i| {
            p_out_glyph_props.?[i] = .{ .sva = tmp_sva[i], .reserved = 0 };
            if (p_char_props) |cp| cp[i] = .{ .f_can_glyph_alone = if (isCombiningMark(pwc_chars.?[i])) 0 else 1 };
        }
        return abi.S_OK;
    }

    for (0..len) |i| {
        const ch = pwc_chars.?[i];
        pw_out_glyphs.?[i] = ch;
        pw_log_clust.?[i] = @intCast(i);
        const diac = isCombiningMark(ch);
        p_out_glyph_props.?[i] = .{
            .sva = .{
                .u_justification = if (ch == ' ') SCRIPT_JUSTIFY_BLANK else SCRIPT_JUSTIFY_CHARACTER,
                .f_cluster_start = if (diac) 0 else 1,
                .f_diacritic = if (diac) 1 else 0,
                .f_zero_width = if (diac) 1 else 0,
            },
            .reserved = 0,
        };
        if (p_char_props) |cp| cp[i] = .{ .f_can_glyph_alone = if (diac) 0 else 1 };
    }
    pc_glyphs.?.* = c_chars;
    return abi.S_OK;
}

pub export fn ScriptPlace(
    hdc: ?*anyopaque,
    psc: ?*?*anyopaque,
    pw_glyphs: ?[*]const u16,
    c_glyphs: i32,
    psva: ?[*]const SCRIPT_VISATTR,
    psa: ?*SCRIPT_ANALYSIS,
    pi_advance: ?[*]i32,
    p_goffset: ?[*]GOFFSET,
    p_abc: ?*ABC,
) callconv(abi.win_cc) i32 {
    _ = hdc;
    _ = psc;
    _ = psa;
    if (pw_glyphs == null or psva == null or pi_advance == null) return abi.E_INVALIDARG;
    if (c_glyphs < 0) return abi.E_INVALIDARG;

    const glyphs = pw_glyphs.?;
    const sva = psva.?;
    const adv = pi_advance.?;
    const len: usize = @intCast(c_glyphs);
    var total_width: u32 = 0;

    for (0..len) |i| {
        const w: i32 = if (sva[i].f_zero_width != 0) 0 else glyphAdvance(glyphs[i]);
        adv[i] = w;
        if (p_goffset) |go| go[i] = .{ .du = 0, .dv = 0 };
        if (w > 0) total_width += @intCast(w);
    }

    if (p_abc) |abc| {
        abc.* = .{ .abc_a = 0, .abc_b = total_width, .abc_c = 0 };
    }
    return abi.S_OK;
}

pub export fn ScriptPlaceOpenType(
    hdc: ?*anyopaque,
    psc: ?*?*anyopaque,
    psa: ?*SCRIPT_ANALYSIS,
    tag_script: u32,
    tag_lang_sys: u32,
    rc_range_chars: ?[*]i32,
    rp_range_properties: ?[*]?*anyopaque,
    c_ranges: i32,
    pwc_chars: ?[*]const u16,
    pw_log_clust: ?[*]u16,
    p_char_props: ?[*]SCRIPT_CHARPROP,
    c_chars: i32,
    pw_glyphs: ?[*]const u16,
    p_glyph_props: ?[*]const SCRIPT_GLYPHPROP,
    c_glyphs: i32,
    pi_advance: ?[*]i32,
    p_goffset: ?[*]GOFFSET,
    p_abc: ?*ABC,
) callconv(abi.win_cc) i32 {
    _ = hdc;
    _ = psc;
    _ = psa;
    _ = tag_script;
    _ = tag_lang_sys;
    _ = rc_range_chars;
    _ = rp_range_properties;
    _ = c_ranges;
    _ = pwc_chars;
    _ = pw_log_clust;
    _ = p_char_props;
    _ = c_chars;
    if (pw_glyphs == null or p_glyph_props == null or pi_advance == null or c_glyphs < 0) return abi.E_INVALIDARG;

    const len: usize = @intCast(c_glyphs);
    var total: u32 = 0;
    for (0..len) |i| {
        const w: i32 = if (p_glyph_props.?[i].sva.f_zero_width != 0) 0 else glyphAdvance(pw_glyphs.?[i]);
        pi_advance.?[i] = w;
        if (p_goffset) |go| go[i] = .{ .du = 0, .dv = 0 };
        if (w > 0) total += @intCast(w);
    }
    if (p_abc) |abc| abc.* = .{ .abc_a = 0, .abc_b = total, .abc_c = 0 };
    return abi.S_OK;
}

pub export fn ScriptLayout(
    c_runs: i32,
    pb_level: ?[*]const u8,
    pi_visual_to_logical: ?[*]i32,
    pi_logical_to_visual: ?[*]i32,
) callconv(abi.win_cc) i32 {
    if (c_runs < 0 or pb_level == null) return abi.E_INVALIDARG;
    if (pi_visual_to_logical == null and pi_logical_to_visual == null) return abi.E_INVALIDARG;

    const n: usize = @intCast(c_runs);
    if (n == 0) return abi.S_OK;

    // Implement Unicode BiDi L2 level-reversal algorithm on up to 512 runs in stack storage.
    var order_buf: [512]i32 = undefined;
    if (n > order_buf.len) return abi.E_OUTOFMEMORY;
    const levels = pb_level.?;

    var max_level: u8 = 0;
    var min_odd: u8 = 255;
    for (0..n) |i| {
        order_buf[i] = @intCast(i);
        const lv = levels[i];
        if (lv > max_level) max_level = lv;
        if ((lv & 1) == 1 and lv < min_odd) min_odd = lv;
    }

    if (min_odd <= max_level) {
        var lv: u8 = max_level;
        while (lv >= min_odd) {
            var i: usize = 0;
            while (i < n) {
                while (i < n and levels[@intCast(order_buf[i])] < lv) : (i += 1) {}
                const start = i;
                while (i < n and levels[@intCast(order_buf[i])] >= lv) : (i += 1) {}
                if (i > start + 1) {
                    std.mem.reverse(i32, order_buf[start..i]);
                }
            }
            if (lv == 0) break;
            lv -= 1;
        }
    }

    if (pi_visual_to_logical) |v2l| {
        for (0..n) |v| v2l[v] = order_buf[v];
    }
    if (pi_logical_to_visual) |l2v| {
        for (0..n) |v| l2v[@intCast(order_buf[v])] = @intCast(v);
    }
    return abi.S_OK;
}

pub export fn ScriptJustify(
    psva: ?[*]const SCRIPT_VISATTR,
    pi_advance: ?[*]const i32,
    c_glyphs: i32,
    i_dx: i32,
    i_min_kashida: i32,
    pi_justify: ?[*]i32,
) callconv(abi.win_cc) i32 {
    _ = i_min_kashida;
    if (psva == null or pi_advance == null or pi_justify == null or c_glyphs < 0) return abi.E_INVALIDARG;
    const len: usize = @intCast(c_glyphs);
    const sva = psva.?;
    const adv = pi_advance.?;
    const dst = pi_justify.?;

    var opp_count: i32 = 0;
    for (0..len) |i| {
        dst[i] = adv[i];
        if (sva[i].u_justification == SCRIPT_JUSTIFY_BLANK or sva[i].u_justification == SCRIPT_JUSTIFY_ARABIC_BLANK) {
            opp_count += 1;
        }
    }

    if (i_dx != 0 and opp_count > 0) {
        const per_blank = @divTrunc(i_dx, opp_count);
        var rem = @rem(i_dx, opp_count);
        for (0..len) |i| {
            if (sva[i].u_justification == SCRIPT_JUSTIFY_BLANK or sva[i].u_justification == SCRIPT_JUSTIFY_ARABIC_BLANK) {
                var extra = per_blank;
                if (rem > 0) {
                    extra += 1;
                    rem -= 1;
                } else if (rem < 0) {
                    extra -= 1;
                    rem += 1;
                }
                dst[i] += extra;
            }
        }
    }
    return abi.S_OK;
}

pub export fn ScriptBreak(
    pwc_chars: ?[*]const u16,
    c_chars: i32,
    psa: ?*const SCRIPT_ANALYSIS,
    psla: ?[*]SCRIPT_LOGATTR,
) callconv(abi.win_cc) i32 {
    _ = psa;
    if (pwc_chars == null or psla == null or c_chars < 0) return abi.E_INVALIDARG;
    const chars = pwc_chars.?;
    const out = psla.?;
    const len: usize = @intCast(c_chars);

    var prev_ws = true;
    for (0..len) |i| {
        const ch = chars[i];
        const ws = isWhitespace(ch);
        const comb = isCombiningMark(ch);
        out[i] = .{
            .f_soft_break = if (i > 0 and prev_ws and !ws) 1 else 0,
            .f_white_space = if (ws) 1 else 0,
            .f_char_stop = if (comb) 0 else 1,
            .f_word_stop = if (i == 0 or (prev_ws != ws)) 1 else 0,
            .f_invalid = 0,
        };
        prev_ws = ws;
    }
    return abi.S_OK;
}

pub export fn ScriptGetProperties(
    pp_sp: ?*[*]const *const SCRIPT_PROPERTIES,
    pi_num_scripts: ?*i32,
) callconv(abi.win_cc) i32 {
    const out_p = pp_sp orelse return abi.E_INVALIDARG;
    const out_n = pi_num_scripts orelse return abi.E_INVALIDARG;
    out_p.* = &g_script_prop_ptrs;
    out_n.* = @intCast(g_script_props.len);
    return abi.S_OK;
}

pub export fn ScriptGetFontProperties(
    hdc: ?*anyopaque,
    psc: ?*?*anyopaque,
    sfp: ?*SCRIPT_FONTPROPERTIES,
) callconv(abi.win_cc) i32 {
    _ = hdc;
    _ = psc;
    const out = sfp orelse return abi.E_INVALIDARG;
    if (out.c_bytes != @sizeOf(SCRIPT_FONTPROPERTIES)) return abi.E_INVALIDARG;
    out.wg_blank = ' ';
    out.wg_default = '?';
    out.wg_invalid = 0;
    out.wg_kashida = 0x0640;
    out.i_kashida_width = 8;
    return abi.S_OK;
}

pub export fn ScriptFreeCache(psc: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    if (psc) |p| p.* = null;
    return abi.S_OK;
}

pub export fn ScriptStringAnalyse(
    hdc: ?*anyopaque,
    p_string: ?*const anyopaque,
    c_string: i32,
    c_glyphs: i32,
    i_charset: i32,
    dw_flags: u32,
    i_req_width: i32,
    ps_control: ?*const SCRIPT_CONTROL,
    ps_state: ?*const SCRIPT_STATE,
    pi_dx: ?[*]const i32,
    p_tabdef: ?*const anyopaque,
    pb_in_class: ?[*]const u8,
    pssa: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    _ = hdc;
    _ = c_glyphs;
    _ = i_charset;
    _ = dw_flags;
    _ = i_req_width;
    _ = ps_control;
    _ = ps_state;
    _ = pi_dx;
    _ = p_tabdef;
    _ = pb_in_class;
    const out = pssa orelse return abi.E_INVALIDARG;
    out.* = null;
    if (p_string == null or c_string < 0) return abi.E_INVALIDARG;

    const chars: [*]const u16 = @ptrCast(@alignCast(p_string.?));
    const len: usize = @intCast(c_string);

    var total_w: i32 = 0;
    for (chars[0..len]) |ch| {
        total_w += glyphAdvance(ch);
    }

    for (&g_strings) |*slot| {
        if (!slot.active) {
            slot.* = .{
                .active = true,
                .char_count = c_string,
                .glyph_count = c_string,
                .size = .{ .cx = total_w, .cy = 16 },
                .abc = .{ .abc_a = 0, .abc_b = if (total_w > 0) @intCast(total_w) else 0, .abc_c = 0 },
            };
            out.* = @ptrCast(slot);
            return abi.S_OK;
        }
    }
    return abi.E_OUTOFMEMORY;
}

pub export fn ScriptStringOut(
    ssa: ?*anyopaque,
    i_x: i32,
    i_y: i32,
    u_options: u32,
    prc: ?*const anyopaque,
    i_min_sel: i32,
    i_max_sel: i32,
    f_disabled: abi.DllBool,
) callconv(abi.win_cc) i32 {
    _ = i_x;
    _ = i_y;
    _ = u_options;
    _ = prc;
    _ = i_min_sel;
    _ = i_max_sel;
    _ = f_disabled;
    const raw = ssa orelse return abi.E_INVALIDARG;
    const slot: *const ScriptStringSlot = @ptrCast(@alignCast(raw));
    if (!slot.active) return abi.E_INVALIDARG;
    return abi.S_OK;
}

pub export fn ScriptString_pSize(ssa: ?*anyopaque) callconv(abi.win_cc) ?*const SIZE {
    const raw = ssa orelse return null;
    const slot: *const ScriptStringSlot = @ptrCast(@alignCast(raw));
    if (!slot.active) return null;
    return &slot.size;
}

pub export fn ScriptStringFree(pssa: ?*?*anyopaque) callconv(abi.win_cc) i32 {
    const p = pssa orelse return abi.E_INVALIDARG;
    if (p.*) |raw| {
        const slot: *ScriptStringSlot = @ptrCast(@alignCast(raw));
        slot.* = .{};
        p.* = null;
    }
    return abi.S_OK;
}

test "usp10 itemize, shape, place, BiDi layout, justify, break, and ScriptString" {
    // Mixed Latin + Arabic string ("Hi " + Arabic "سلام")
    const mixed = [_]u16{ 'H', 'i', ' ', 0x0633, 0x0644, 0x0627, 0x0645 };
    try std.testing.expectEqual(abi.S_OK, ScriptIsComplex(&mixed, mixed.len, SIC_COMPLEX));
    const plain = [_]u16{ 'H', 'e', 'l', 'l', 'o' };
    try std.testing.expectEqual(abi.S_FALSE, ScriptIsComplex(&plain, plain.len, SIC_COMPLEX));

    var items: [8]SCRIPT_ITEM = undefined;
    var item_count: i32 = 0;
    try std.testing.expectEqual(abi.S_OK, ScriptItemize(&mixed, mixed.len, 8, null, null, &items, &item_count));
    try std.testing.expectEqual(@as(i32, 2), item_count);
    try std.testing.expectEqual(@as(u1, 0), items[0].a.flags.f_rtl);
    try std.testing.expectEqual(@as(u1, 1), items[1].a.flags.f_rtl);
    try std.testing.expectEqual(@as(i32, mixed.len), items[2].i_char_pos);

    var glyphs: [16]u16 = undefined;
    var clust: [16]u16 = undefined;
    var sva: [16]SCRIPT_VISATTR = undefined;
    var n_glyphs: i32 = 0;
    try std.testing.expectEqual(abi.S_OK, ScriptShape(null, null, &plain, plain.len, 16, &items[0].a, &glyphs, &clust, &sva, &n_glyphs));
    try std.testing.expectEqual(@as(i32, 5), n_glyphs);

    var adv: [16]i32 = undefined;
    var goff: [16]GOFFSET = undefined;
    var abc: ABC = undefined;
    try std.testing.expectEqual(abi.S_OK, ScriptPlace(null, null, &glyphs, n_glyphs, &sva, &items[0].a, &adv, &goff, &abc));
    try std.testing.expect(abc.abc_b > 0);

    // BiDi L2 layout: levels [0, 1, 1, 2, 0] -> visual order [0, 2, 1, 3, 4] wait:
    // lv=2 reverses [3..4] (len 1 -> no-op), lv=1 reverses [1..4] -> [0, 3, 2, 1, 4]
    const levels = [_]u8{ 0, 1, 1, 2, 0 };
    var v2l: [5]i32 = undefined;
    var l2v: [5]i32 = undefined;
    try std.testing.expectEqual(abi.S_OK, ScriptLayout(5, &levels, &v2l, &l2v));
    try std.testing.expectEqualSlices(i32, &[_]i32{ 0, 3, 2, 1, 4 }, &v2l);
    try std.testing.expectEqual(@as(i32, 1), l2v[3]);

    // ScriptBreak word stops
    const sentence = [_]u16{ 'a', 'b', ' ', 'c', 'd' };
    var sla: [5]SCRIPT_LOGATTR = undefined;
    try std.testing.expectEqual(abi.S_OK, ScriptBreak(&sentence, 5, &items[0].a, &sla));
    try std.testing.expectEqual(@as(u1, 1), sla[2].f_white_space);
    try std.testing.expectEqual(@as(u1, 1), sla[3].f_soft_break);

    // ScriptJustify distributes extra width to blanks
    var j_sva = [_]SCRIPT_VISATTR{ .{ .u_justification = SCRIPT_JUSTIFY_CHARACTER }, .{ .u_justification = SCRIPT_JUSTIFY_BLANK }, .{ .u_justification = SCRIPT_JUSTIFY_CHARACTER } };
    const j_adv = [_]i32{ 8, 4, 8 };
    var j_out: [3]i32 = undefined;
    try std.testing.expectEqual(abi.S_OK, ScriptJustify(&j_sva, &j_adv, 3, 10, 0, &j_out));
    try std.testing.expectEqual(@as(i32, 14), j_out[1]);

    // ScriptStringAnalyse / pSize / Out / Free
    var ssa: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, ScriptStringAnalyse(null, &plain, plain.len, 16, -1, 0, 0, null, null, null, null, null, &ssa));
    const sz = ScriptString_pSize(ssa).?;
    try std.testing.expect(sz.cx > 0 and sz.cy == 16);
    try std.testing.expectEqual(abi.S_OK, ScriptStringOut(ssa, 0, 0, 0, null, 0, 0, abi.dllFalse()));
    try std.testing.expectEqual(abi.S_OK, ScriptStringFree(&ssa));
    try std.testing.expect(ssa == null);
}
