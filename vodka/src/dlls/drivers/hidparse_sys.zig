// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows HID Parser kernel driver (hidparse.sys).
// Implements full USB HID 1.11 report descriptor parsing, preparsed data
// capability queries, bit-level usage/button/value extraction and encoding,
// usage list diffing, and HID Keyboard Usage -> i8042 Set 1 scancode translation.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// HIDP Collection Description ABI Structures
// ---------------------------------------------------------------------------
pub const HIDP_COLLECTION_DESC = extern struct {
    usage_page: u16 = 0,
    usage: u16 = 0,
    collection_number: u8 = 0,
    reserved: [15]u8 = @splat(0),
    input_length: u16 = 0,
    output_length: u16 = 0,
    feature_length: u16 = 0,
    preparsed_data_length: u16 = 0,
    preparsed_data: ?*drv.HidPreparsedData = null,
};

pub const HIDP_REPORT_IDS = extern struct {
    report_id: u8 = 0,
    collection_number: u8 = 0,
    input_length: u16 = 0,
    output_length: u16 = 0,
    feature_length: u16 = 0,
};

pub const HIDP_DEVICE_DESC = extern struct {
    collection_desc: ?[*]HIDP_COLLECTION_DESC = null,
    collection_desc_length: u32 = 0,
    report_ids: ?[*]HIDP_REPORT_IDS = null,
    report_ids_length: u32 = 0,
    dbg: [12]u32 = @splat(0),
};

pub const InsertScancodesFn = *const fn (context: ?*anyopaque, new_scan_codes: [*]const u8, length: u32) callconv(win_cc) u8;

const DescAllocSlot = struct {
    in_use: bool = false,
    ppd: drv.HidPreparsedData = .{},
    coll_desc: [1]HIDP_COLLECTION_DESC = @splat(.{}),
    report_ids: [1]HIDP_REPORT_IDS = @splat(.{}),
};

var g_lock: drv.SpinLock = .{};
var g_desc_slots: [8]DescAllocSlot = @splat(.{});

fn validatePpd(raw: ?*const anyopaque) ?*const drv.HidPreparsedData {
    const p = raw orelse return null;
    const ppd: *const drv.HidPreparsedData = @ptrCast(@alignCast(p));
    if (!ppd.isValid()) return null;
    return ppd;
}

fn rtypeToU8(rt: u32) ?u8 {
    return if (rt <= 2) @intCast(rt) else null;
}

fn expectedReportLen(ppd: *const drv.HidPreparsedData, rt: u8) u16 {
    return switch (rt) {
        0 => ppd.caps.input_report_byte_length,
        1 => ppd.caps.output_report_byte_length,
        2 => ppd.caps.feature_report_byte_length,
        else => 0,
    };
}

fn fieldToButtonCaps(f: drv.HidFieldEntry) drv.HIDP_BUTTON_CAPS {
    return .{
        .usage_page = f.usage_page,
        .report_id = f.report_id,
        .bit_field = f.bit_field,
        .link_collection = f.link_collection,
        .link_usage = f.link_usage,
        .link_usage_page = f.link_usage_page,
        .is_range = f.is_range,
        .is_absolute = f.is_absolute,
        .report_count = f.report_count,
        .usage_min = f.usage_min,
        .usage_max = f.usage_max,
        .data_index_min = f.data_index_min,
        .data_index_max = f.data_index_max,
    };
}

fn fieldToValueCaps(f: drv.HidFieldEntry) drv.HIDP_VALUE_CAPS {
    return .{
        .usage_page = f.usage_page,
        .report_id = f.report_id,
        .bit_field = f.bit_field,
        .link_collection = f.link_collection,
        .link_usage = f.link_usage,
        .link_usage_page = f.link_usage_page,
        .is_range = f.is_range,
        .is_absolute = f.is_absolute,
        .has_null = f.has_null,
        .bit_size = f.bit_size,
        .report_count = f.report_count,
        .units_exp = f.units_exp,
        .units = f.units,
        .logical_min = f.logical_min,
        .logical_max = f.logical_max,
        .physical_min = f.physical_min,
        .physical_max = f.physical_max,
        .usage_min = f.usage_min,
        .usage_max = f.usage_max,
        .data_index_min = f.data_index_min,
        .data_index_max = f.data_index_max,
    };
}

// USB HID Keyboard Usage Page (0x07) -> i8042 Set 1 make scancode
fn hidUsageToI8042(usage: u16) ?u8 {
    return switch (usage) {
        0x04 => 0x1E, // A
        0x05 => 0x30, // B
        0x06 => 0x2E, // C
        0x07 => 0x20, // D
        0x08 => 0x12, // E
        0x09 => 0x21, // F
        0x0A => 0x22, // G
        0x0B => 0x23, // H
        0x0C => 0x17, // I
        0x0D => 0x24, // J
        0x0E => 0x25, // K
        0x0F => 0x26, // L
        0x10 => 0x32, // M
        0x11 => 0x31, // N
        0x12 => 0x18, // O
        0x13 => 0x19, // P
        0x14 => 0x10, // Q
        0x15 => 0x13, // R
        0x16 => 0x1F, // S
        0x17 => 0x14, // T
        0x18 => 0x16, // U
        0x19 => 0x2F, // V
        0x1A => 0x11, // W
        0x1B => 0x2D, // X
        0x1C => 0x15, // Y
        0x1D => 0x2C, // Z
        0x1E => 0x02, // 1
        0x1F => 0x03, // 2
        0x20 => 0x04, // 3
        0x21 => 0x05, // 4
        0x22 => 0x06, // 5
        0x23 => 0x07, // 6
        0x24 => 0x08, // 7
        0x25 => 0x09, // 8
        0x26 => 0x0A, // 9
        0x27 => 0x0B, // 0
        0x28 => 0x1C, // Enter
        0x29 => 0x01, // Escape
        0x2A => 0x0E, // Backspace
        0x2B => 0x0F, // Tab
        0x2C => 0x39, // Space
        0x3A => 0x3B, // F1
        0x3B => 0x3C, // F2
        0x3C => 0x3D, // F3
        0x3D => 0x3E, // F4
        0xE0 => 0x1D, // Left Control
        0xE1 => 0x2A, // Left Shift
        0xE2 => 0x38, // Left Alt
        else => null,
    };
}

// ---------------------------------------------------------------------------
// Exported HIDPARSE API (26 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DllInitialize(_: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn DllUnload() callconv(win_cc) i32 {
    return drv.STATUS_SUCCESS;
}

pub export fn HidP_GetCaps(preparsed_data: ?*const anyopaque, capabilities: ?*drv.HIDP_CAPS) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const caps = capabilities orelse return drv.STATUS_INVALID_PARAMETER;
    caps.* = ppd.caps;
    return drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_GetSpecificButtonCaps(
    report_type: u32,
    usage_page: u16,
    link_collection: u16,
    usage: u16,
    button_caps: ?[*]drv.HIDP_BUTTON_CAPS,
    button_caps_length: ?*u16,
    preparsed_data: ?*const anyopaque,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const len_ptr = button_caps_length orelse return drv.STATUS_INVALID_PARAMETER;
    const cap: usize = len_ptr.*;
    const dst = button_caps orelse return drv.STATUS_INVALID_PARAMETER;

    var count: usize = 0;
    for (0..ppd.field_count) |i| {
        const f = ppd.fields[i];
        if (f.report_type != rt or f.is_button == 0) continue;
        if (usage_page != 0 and f.usage_page != usage_page) continue;
        if (link_collection != 0 and f.link_collection != link_collection) continue;
        if (usage != 0 and (usage < f.usage_min or usage > f.usage_max)) continue;
        if (count < cap) {
            dst[count] = fieldToButtonCaps(f);
        }
        count += 1;
    }
    len_ptr.* = @intCast(count);
    return if (count > cap) drv.HIDP_STATUS_BUFFER_TOO_SMALL else drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_GetButtonCaps(
    report_type: u32,
    button_caps: ?[*]drv.HIDP_BUTTON_CAPS,
    button_caps_length: ?*u16,
    preparsed_data: ?*const anyopaque,
) callconv(win_cc) i32 {
    return HidP_GetSpecificButtonCaps(report_type, 0, 0, 0, button_caps, button_caps_length, preparsed_data);
}

pub export fn HidP_GetSpecificValueCaps(
    report_type: u32,
    usage_page: u16,
    link_collection: u16,
    usage: u16,
    value_caps: ?[*]drv.HIDP_VALUE_CAPS,
    value_caps_length: ?*u16,
    preparsed_data: ?*const anyopaque,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const len_ptr = value_caps_length orelse return drv.STATUS_INVALID_PARAMETER;
    const cap: usize = len_ptr.*;
    const dst = value_caps orelse return drv.STATUS_INVALID_PARAMETER;

    var count: usize = 0;
    for (0..ppd.field_count) |i| {
        const f = ppd.fields[i];
        if (f.report_type != rt or f.is_button != 0) continue;
        if (usage_page != 0 and f.usage_page != usage_page) continue;
        if (link_collection != 0 and f.link_collection != link_collection) continue;
        if (usage != 0 and (usage < f.usage_min or usage > f.usage_max)) continue;
        if (count < cap) {
            dst[count] = fieldToValueCaps(f);
        }
        count += 1;
    }
    len_ptr.* = @intCast(count);
    return if (count > cap) drv.HIDP_STATUS_BUFFER_TOO_SMALL else drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_GetValueCaps(
    report_type: u32,
    value_caps: ?[*]drv.HIDP_VALUE_CAPS,
    value_caps_length: ?*u16,
    preparsed_data: ?*const anyopaque,
) callconv(win_cc) i32 {
    return HidP_GetSpecificValueCaps(report_type, 0, 0, 0, value_caps, value_caps_length, preparsed_data);
}

pub export fn HidP_GetLinkCollectionNodes(
    link_collection_nodes: ?[*]drv.HIDP_LINK_COLLECTION_NODE,
    link_collection_nodes_length: ?*u32,
    preparsed_data: ?*const anyopaque,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const len_ptr = link_collection_nodes_length orelse return drv.STATUS_INVALID_PARAMETER;
    const cap: usize = len_ptr.*;
    const total: usize = ppd.collection_count;
    len_ptr.* = @intCast(total);
    if (link_collection_nodes == null or cap < total) return drv.HIDP_STATUS_BUFFER_TOO_SMALL;
    const dst = link_collection_nodes.?;
    for (0..total) |i| dst[i] = ppd.collections[i];
    return drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_GetUsages(
    report_type: u32,
    usage_page: u16,
    link_collection: u16,
    usage_list: ?[*]u16,
    usage_length: ?*u32,
    preparsed_data: ?*const anyopaque,
    report: ?[*]const u8,
    report_length: u32,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const ulen_ptr = usage_length orelse return drv.STATUS_INVALID_PARAMETER;
    const rep = report orelse return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    const exp_len = expectedReportLen(ppd, rt);
    if (report_length < exp_len or report_length == 0) return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;

    const rep_id = rep[0];
    const body = rep[1..report_length];
    const cap: usize = ulen_ptr.*;
    var written: usize = 0;

    for (0..ppd.field_count) |i| {
        const f = ppd.fields[i];
        if (f.report_type != rt or f.is_button == 0 or f.report_id != rep_id) continue;
        if (usage_page != 0 and f.usage_page != usage_page) continue;
        if (link_collection != 0 and f.link_collection != link_collection) continue;

        if (f.bit_size == 1) {
            for (0..f.report_count) |b| {
                if (drv.readHidBits(body, f.bit_offset + b, 1) != 0) {
                    const u_val: u16 = f.usage_min +| @as(u16, @intCast(b));
                    if (usage_list) |ul| {
                        if (written < cap) ul[written] = u_val;
                    }
                    written += 1;
                }
            }
        } else {
            // Array item (e.g., keyboard keycode array)
            for (0..f.report_count) |k| {
                const raw = drv.readHidBits(body, f.bit_offset + k * f.bit_size, f.bit_size);
                if (raw != 0) {
                    if (usage_list) |ul| {
                        if (written < cap) ul[written] = @truncate(raw);
                    }
                    written += 1;
                }
            }
        }
    }
    ulen_ptr.* = @intCast(written);
    return if (written > cap) drv.HIDP_STATUS_BUFFER_TOO_SMALL else drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_GetUsagesEx(
    report_type: u32,
    link_collection: u16,
    button_list: ?[*]drv.USAGE_AND_PAGE,
    usage_length: ?*u32,
    preparsed_data: ?*const anyopaque,
    report: ?[*]const u8,
    report_length: u32,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const ulen_ptr = usage_length orelse return drv.STATUS_INVALID_PARAMETER;
    const rep = report orelse return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (report_length < expectedReportLen(ppd, rt) or report_length == 0) return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;

    const rep_id = rep[0];
    const body = rep[1..report_length];
    const cap: usize = ulen_ptr.*;
    var written: usize = 0;

    for (0..ppd.field_count) |i| {
        const f = ppd.fields[i];
        if (f.report_type != rt or f.is_button == 0 or f.report_id != rep_id) continue;
        if (link_collection != 0 and f.link_collection != link_collection) continue;
        if (f.bit_size == 1) {
            for (0..f.report_count) |b| {
                if (drv.readHidBits(body, f.bit_offset + b, 1) != 0) {
                    if (button_list) |bl| {
                        if (written < cap) {
                            bl[written] = .{ .usage = f.usage_min +| @as(u16, @intCast(b)), .usage_page = f.usage_page };
                        }
                    }
                    written += 1;
                }
            }
        }
    }
    ulen_ptr.* = @intCast(written);
    return if (written > cap) drv.HIDP_STATUS_BUFFER_TOO_SMALL else drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_GetUsageValue(
    report_type: u32,
    usage_page: u16,
    link_collection: u16,
    usage: u16,
    usage_value: ?*u32,
    preparsed_data: ?*const anyopaque,
    report: ?[*]const u8,
    report_length: u32,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const out = usage_value orelse return drv.STATUS_INVALID_PARAMETER;
    const rep = report orelse return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (report_length < expectedReportLen(ppd, rt) or report_length == 0) return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;

    const rep_id = rep[0];
    const body = rep[1..report_length];
    for (0..ppd.field_count) |i| {
        const f = ppd.fields[i];
        if (f.report_type != rt or f.is_button != 0) continue;
        if (f.usage_page != usage_page) continue;
        if (link_collection != 0 and f.link_collection != link_collection) continue;
        if (usage < f.usage_min or usage > f.usage_max) continue;
        if (f.report_id != rep_id) return drv.HIDP_STATUS_INCOMPATIBLE_REPORT_ID;
        const elem: usize = usage - f.usage_min;
        out.* = drv.readHidBits(body, f.bit_offset + elem * f.bit_size, f.bit_size);
        return drv.HIDP_STATUS_SUCCESS;
    }
    return drv.HIDP_STATUS_USAGE_NOT_FOUND;
}

pub export fn HidP_GetScaledUsageValue(
    report_type: u32,
    usage_page: u16,
    link_collection: u16,
    usage: u16,
    usage_value: ?*i32,
    preparsed_data: ?*const anyopaque,
    report: ?[*]const u8,
    report_length: u32,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const out = usage_value orelse return drv.STATUS_INVALID_PARAMETER;
    const rep = report orelse return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (report_length < expectedReportLen(ppd, rt) or report_length == 0) return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;

    const rep_id = rep[0];
    const body = rep[1..report_length];
    for (0..ppd.field_count) |i| {
        const f = ppd.fields[i];
        if (f.report_type != rt or f.is_button != 0) continue;
        if (f.usage_page != usage_page) continue;
        if (link_collection != 0 and f.link_collection != link_collection) continue;
        if (usage < f.usage_min or usage > f.usage_max) continue;
        if (f.report_id != rep_id) return drv.HIDP_STATUS_INCOMPATIBLE_REPORT_ID;
        const elem: usize = usage - f.usage_min;
        const raw = drv.readHidBits(body, f.bit_offset + elem * f.bit_size, f.bit_size);
        const val: i32 = if (f.logical_min < 0) drv.signExtendHid(raw, f.bit_size) else @bitCast(raw);
        if (f.physical_min != 0 or f.physical_max != 0) {
            const lspan: i64 = @as(i64, f.logical_max) - @as(i64, f.logical_min);
            const pspan: i64 = @as(i64, f.physical_max) - @as(i64, f.physical_min);
            if (lspan > 0) {
                const scaled: i64 = @as(i64, f.physical_min) + @divTrunc((@as(i64, val) - @as(i64, f.logical_min)) * pspan, lspan);
                out.* = @intCast(scaled);
                return drv.HIDP_STATUS_SUCCESS;
            }
        }
        out.* = val;
        return drv.HIDP_STATUS_SUCCESS;
    }
    return drv.HIDP_STATUS_USAGE_NOT_FOUND;
}

pub export fn HidP_GetUsageValueArray(
    report_type: u32,
    usage_page: u16,
    link_collection: u16,
    usage: u16,
    usage_value: ?[*]u8,
    usage_value_byte_length: u16,
    preparsed_data: ?*const anyopaque,
    report: ?[*]const u8,
    report_length: u32,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const dst = usage_value orelse return drv.STATUS_INVALID_PARAMETER;
    const rep = report orelse return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (report_length < expectedReportLen(ppd, rt) or report_length == 0) return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;

    const body = rep[1..report_length];
    for (0..ppd.field_count) |i| {
        const f = ppd.fields[i];
        if (f.report_type != rt or f.is_button != 0) continue;
        if (f.usage_page != usage_page) continue;
        if (link_collection != 0 and f.link_collection != link_collection) continue;
        if (usage < f.usage_min or usage > f.usage_max) continue;
        const total_bits: usize = @as(usize, f.bit_size) * @as(usize, f.report_count);
        const total_bytes: usize = (total_bits + 7) / 8;
        if (usage_value_byte_length < total_bytes) return drv.HIDP_STATUS_BUFFER_TOO_SMALL;
        @memset(dst[0..total_bytes], 0);
        for (0..total_bits) |b| {
            const bit = drv.readHidBits(body, f.bit_offset + b, 1);
            if (bit != 0) dst[b / 8] |= @as(u8, 1) << @as(u3, @intCast(b % 8));
        }
        return drv.HIDP_STATUS_SUCCESS;
    }
    return drv.HIDP_STATUS_USAGE_NOT_FOUND;
}

fn mutateButtons(
    report_type: u32,
    usage_page: u16,
    link_collection: u16,
    usage_list: ?[*]const u16,
    usage_length: ?*u32,
    preparsed_data: ?*const anyopaque,
    report: ?[*]u8,
    report_length: u32,
    set_bit: u32,
) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const ulen_ptr = usage_length orelse return drv.STATUS_INVALID_PARAMETER;
    const ulist = usage_list orelse return drv.STATUS_INVALID_PARAMETER;
    const rep = report orelse return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (report_length < expectedReportLen(ppd, rt) or report_length == 0) return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;

    const body = rep[1..report_length];
    var done: u32 = 0;
    for (0..ulen_ptr.*) |k| {
        const u = ulist[k];
        var found = false;
        for (0..ppd.field_count) |i| {
            const f = ppd.fields[i];
            if (f.report_type != rt or f.is_button == 0 or f.bit_size != 1) continue;
            if (f.usage_page != usage_page) continue;
            if (link_collection != 0 and f.link_collection != link_collection) continue;
            if (u >= f.usage_min and u <= f.usage_max) {
                rep[0] = f.report_id;
                drv.writeHidBits(body, f.bit_offset + (u - f.usage_min), 1, set_bit);
                found = true;
                done += 1;
                break;
            }
        }
        if (!found) {
            ulen_ptr.* = done;
            return drv.HIDP_STATUS_USAGE_NOT_FOUND;
        }
    }
    return drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_SetUsages(
    report_type: u32,
    usage_page: u16,
    link_collection: u16,
    usage_list: ?[*]const u16,
    usage_length: ?*u32,
    preparsed_data: ?*const anyopaque,
    report: ?[*]u8,
    report_length: u32,
) callconv(win_cc) i32 {
    return mutateButtons(report_type, usage_page, link_collection, usage_list, usage_length, preparsed_data, report, report_length, 1);
}

pub export fn HidP_UnsetUsages(
    report_type: u32,
    usage_page: u16,
    link_collection: u16,
    usage_list: ?[*]const u16,
    usage_length: ?*u32,
    preparsed_data: ?*const anyopaque,
    report: ?[*]u8,
    report_length: u32,
) callconv(win_cc) i32 {
    return mutateButtons(report_type, usage_page, link_collection, usage_list, usage_length, preparsed_data, report, report_length, 0);
}

pub export fn HidP_SetUsageValue(
    report_type: u32,
    usage_page: u16,
    link_collection: u16,
    usage: u16,
    usage_value: u32,
    preparsed_data: ?*const anyopaque,
    report: ?[*]u8,
    report_length: u32,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const rep = report orelse return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (report_length < expectedReportLen(ppd, rt) or report_length == 0) return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;

    const body = rep[1..report_length];
    for (0..ppd.field_count) |i| {
        const f = ppd.fields[i];
        if (f.report_type != rt or f.is_button != 0) continue;
        if (f.usage_page != usage_page) continue;
        if (link_collection != 0 and f.link_collection != link_collection) continue;
        if (usage < f.usage_min or usage > f.usage_max) continue;
        rep[0] = f.report_id;
        const elem: usize = usage - f.usage_min;
        drv.writeHidBits(body, f.bit_offset + elem * f.bit_size, f.bit_size, usage_value);
        return drv.HIDP_STATUS_SUCCESS;
    }
    return drv.HIDP_STATUS_USAGE_NOT_FOUND;
}

pub export fn HidP_GetData(
    report_type: u32,
    data_list: ?[*]drv.HIDP_DATA,
    data_length: ?*u32,
    preparsed_data: ?*const anyopaque,
    report: ?[*]const u8,
    report_length: u32,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const dlen = data_length orelse return drv.STATUS_INVALID_PARAMETER;
    const rep = report orelse return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (report_length < expectedReportLen(ppd, rt) or report_length == 0) return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;

    const rep_id = rep[0];
    const body = rep[1..report_length];
    const cap: usize = dlen.*;
    var written: usize = 0;

    for (0..ppd.field_count) |i| {
        const f = ppd.fields[i];
        if (f.report_type != rt or f.report_id != rep_id) continue;
        if (f.is_button != 0 and f.bit_size == 1) {
            for (0..f.report_count) |b| {
                if (drv.readHidBits(body, f.bit_offset + b, 1) != 0) {
                    if (data_list) |dl| {
                        if (written < cap) dl[written] = .{ .data_index = f.data_index_min +| @as(u16, @intCast(b)), .raw_value = 1 };
                    }
                    written += 1;
                }
            }
        } else if (f.is_button == 0) {
            const val = drv.readHidBits(body, f.bit_offset, f.bit_size);
            if (data_list) |dl| {
                if (written < cap) dl[written] = .{ .data_index = f.data_index_min, .raw_value = val };
            }
            written += 1;
        }
    }
    dlen.* = @intCast(written);
    return if (written > cap) drv.HIDP_STATUS_BUFFER_TOO_SMALL else drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_SetData(
    report_type: u32,
    data_list: ?[*]const drv.HIDP_DATA,
    data_length: ?*u32,
    preparsed_data: ?*const anyopaque,
    report: ?[*]u8,
    report_length: u32,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const dlen = data_length orelse return drv.STATUS_INVALID_PARAMETER;
    const dl = data_list orelse return drv.STATUS_INVALID_PARAMETER;
    const rep = report orelse return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    if (report_length < expectedReportLen(ppd, rt) or report_length == 0) return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;

    const body = rep[1..report_length];
    for (0..dlen.*) |k| {
        const item = dl[k];
        var found = false;
        for (0..ppd.field_count) |i| {
            const f = ppd.fields[i];
            if (f.report_type != rt) continue;
            if (item.data_index >= f.data_index_min and item.data_index <= f.data_index_max) {
                rep[0] = f.report_id;
                const elem: usize = item.data_index - f.data_index_min;
                drv.writeHidBits(body, f.bit_offset + elem * f.bit_size, f.bit_size, item.raw_value);
                found = true;
                break;
            }
        }
        if (!found) return drv.HIDP_STATUS_DATA_INDEX_NOT_FOUND;
    }
    return drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_MaxUsageListLength(
    report_type: u32,
    usage_page: u16,
    preparsed_data: ?*const anyopaque,
) callconv(win_cc) u32 {
    const ppd = validatePpd(preparsed_data) orelse return 0;
    const rt = rtypeToU8(report_type) orelse return 0;
    var total: u32 = 0;
    for (0..ppd.field_count) |i| {
        const f = ppd.fields[i];
        if (f.report_type != rt or f.is_button == 0) continue;
        if (usage_page != 0 and f.usage_page != usage_page) continue;
        total += f.report_count;
    }
    return total;
}

pub export fn HidP_MaxDataListLength(report_type: u32, preparsed_data: ?*const anyopaque) callconv(win_cc) u32 {
    const ppd = validatePpd(preparsed_data) orelse return 0;
    const rt = rtypeToU8(report_type) orelse return 0;
    return switch (rt) {
        0 => ppd.caps.number_input_data_indices,
        1 => ppd.caps.number_output_data_indices,
        2 => ppd.caps.number_feature_data_indices,
        else => 0,
    };
}

pub export fn HidP_InitializeReportForID(
    report_type: u32,
    report_id: u8,
    preparsed_data: ?*const anyopaque,
    report: ?[*]u8,
    report_length: u32,
) callconv(win_cc) i32 {
    const ppd = validatePpd(preparsed_data) orelse return drv.HIDP_STATUS_INVALID_PREPARSED_DATA;
    const rt = rtypeToU8(report_type) orelse return drv.HIDP_STATUS_INVALID_REPORT_TYPE;
    const rep = report orelse return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    const exp_len = expectedReportLen(ppd, rt);
    if (exp_len == 0) return drv.HIDP_STATUS_REPORT_DOES_NOT_EXIST;
    if (report_length < exp_len) return drv.HIDP_STATUS_INVALID_REPORT_LENGTH;
    @memset(rep[0..report_length], 0);
    rep[0] = report_id;
    return drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_GetCollectionDescription(
    report_desc: ?[*]const u8,
    desc_length: u32,
    _: u32,
    device_description: ?*HIDP_DEVICE_DESC,
) callconv(win_cc) i32 {
    const rdesc = report_desc orelse return drv.STATUS_INVALID_PARAMETER;
    const out = device_description orelse return drv.STATUS_INVALID_PARAMETER;
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_desc_slots) |*slot| {
        if (!slot.in_use) {
            const st = drv.parseHidReportDescriptor(rdesc[0..desc_length], &slot.ppd);
            if (st != drv.HIDP_STATUS_SUCCESS) return st;
            slot.in_use = true;
            slot.coll_desc[0] = .{
                .usage_page = slot.ppd.caps.usage_page,
                .usage = slot.ppd.caps.usage,
                .collection_number = 1,
                .input_length = slot.ppd.caps.input_report_byte_length,
                .output_length = slot.ppd.caps.output_report_byte_length,
                .feature_length = slot.ppd.caps.feature_report_byte_length,
                .preparsed_data_length = @sizeOf(drv.HidPreparsedData),
                .preparsed_data = &slot.ppd,
            };
            slot.report_ids[0] = .{
                .report_id = 0,
                .collection_number = 1,
                .input_length = slot.ppd.caps.input_report_byte_length,
                .output_length = slot.ppd.caps.output_report_byte_length,
                .feature_length = slot.ppd.caps.feature_report_byte_length,
            };
            out.* = .{
                .collection_desc = &slot.coll_desc,
                .collection_desc_length = 1,
                .report_ids = &slot.report_ids,
                .report_ids_length = 1,
            };
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn HidP_FreeCollectionDescription(device_description: ?*HIDP_DEVICE_DESC) callconv(win_cc) void {
    const dd = device_description orelse return;
    const ptr = dd.collection_desc orelse return;
    const addr = @intFromPtr(ptr);
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_desc_slots) |*slot| {
        if (slot.in_use and @intFromPtr(&slot.coll_desc[0]) == addr) {
            slot.in_use = false;
            dd.* = .{};
            return;
        }
    }
}

pub export fn HidP_UsageListDifference(
    previous_usage_list: ?[*]const u16,
    current_usage_list: ?[*]const u16,
    break_usage_list: ?[*]u16,
    make_usage_list: ?[*]u16,
    usage_list_length: u32,
) callconv(win_cc) i32 {
    const prev = previous_usage_list orelse return drv.STATUS_INVALID_PARAMETER;
    const curr = current_usage_list orelse return drv.STATUS_INVALID_PARAMETER;
    const brk = break_usage_list orelse return drv.STATUS_INVALID_PARAMETER;
    const mk = make_usage_list orelse return drv.STATUS_INVALID_PARAMETER;

    const len: usize = usage_list_length;
    @memset(brk[0..len], 0);
    @memset(mk[0..len], 0);

    var b_idx: usize = 0;
    for (0..len) |i| {
        const u = prev[i];
        if (u == 0) continue;
        var in_curr = false;
        for (0..len) |j| {
            if (curr[j] == u) {
                in_curr = true;
                break;
            }
        }
        if (!in_curr and b_idx < len) {
            brk[b_idx] = u;
            b_idx += 1;
        }
    }

    var m_idx: usize = 0;
    for (0..len) |i| {
        const u = curr[i];
        if (u == 0) continue;
        var in_prev = false;
        for (0..len) |j| {
            if (prev[j] == u) {
                in_prev = true;
                break;
            }
        }
        if (!in_prev and m_idx < len) {
            mk[m_idx] = u;
            m_idx += 1;
        }
    }
    return drv.HIDP_STATUS_SUCCESS;
}

pub export fn HidP_TranslateUsagesToI8042ScanCodes(
    changed_usage_list: ?[*]const u16,
    usage_list_length: u32,
    key_action: u32, // 0=Break (key up), 1=Make (key down)
    _: ?*anyopaque,
    insert_codes_procedure: ?InsertScancodesFn,
    insert_codes_context: ?*anyopaque,
) callconv(win_cc) i32 {
    const ulist = changed_usage_list orelse return drv.STATUS_INVALID_PARAMETER;
    const cb = insert_codes_procedure orelse return drv.STATUS_INVALID_PARAMETER;

    var status: i32 = drv.HIDP_STATUS_SUCCESS;
    for (0..usage_list_length) |i| {
        const u = ulist[i];
        if (u == 0) break;
        if (hidUsageToI8042(u)) |make_code| {
            const code: u8 = if (key_action == 0) (make_code | 0x80) else make_code;
            const buf = [_]u8{code};
            _ = cb(insert_codes_context, &buf, 1);
        } else {
            status = drv.HIDP_STATUS_I8042_TRANS_UNKNOWN;
        }
    }
    return status;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
const ScanCollect = struct {
    codes: [8]u8 = @splat(0),
    count: usize = 0,
};

fn testScanCb(ctx: ?*anyopaque, codes: [*]const u8, len: u32) callconv(win_cc) u8 {
    const sc: *ScanCollect = @ptrCast(@alignCast(ctx.?));
    for (0..len) |i| {
        if (sc.count < sc.codes.len) {
            sc.codes[sc.count] = codes[i];
            sc.count += 1;
        }
    }
    return 1;
}

test "hidparse end-to-end collection descriptor, bit report R/W, diff, and i8042 scancodes" {
    const mouse_desc = [_]u8{
        0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x09, 0x01, 0xA1, 0x00,
        0x05, 0x09, 0x19, 0x01, 0x29, 0x03, 0x15, 0x00, 0x25, 0x01,
        0x95, 0x03, 0x75, 0x01, 0x81, 0x02, 0x95, 0x01, 0x75, 0x05,
        0x81, 0x03, 0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x15, 0x81,
        0x25, 0x7F, 0x75, 0x08, 0x95, 0x02, 0x81, 0x06, 0xC0, 0xC0,
    };
    var dev_desc: HIDP_DEVICE_DESC = .{};
    try std.testing.expectEqual(drv.STATUS_SUCCESS, HidP_GetCollectionDescription(&mouse_desc, mouse_desc.len, 0, &dev_desc));
    defer HidP_FreeCollectionDescription(&dev_desc);

    const ppd = dev_desc.collection_desc.?[0].preparsed_data.?;
    var caps: drv.HIDP_CAPS = .{};
    try std.testing.expectEqual(drv.HIDP_STATUS_SUCCESS, HidP_GetCaps(ppd, &caps));
    try std.testing.expectEqual(@as(u16, 4), caps.input_report_byte_length);

    var report: [4]u8 = undefined;
    try std.testing.expectEqual(drv.HIDP_STATUS_SUCCESS, HidP_InitializeReportForID(0, 0, ppd, &report, 4));
    const press = [_]u16{ 1, 3 };
    var plen: u32 = 2;
    try std.testing.expectEqual(drv.HIDP_STATUS_SUCCESS, HidP_SetUsages(0, 0x09, 0, &press, &plen, ppd, &report, 4));
    try std.testing.expectEqual(drv.HIDP_STATUS_SUCCESS, HidP_SetUsageValue(0, 0x01, 0, 0x30, @bitCast(@as(i32, -12)), ppd, &report, 4));

    var read_u: [4]u16 = @splat(0);
    var rlen: u32 = 4;
    try std.testing.expectEqual(drv.HIDP_STATUS_SUCCESS, HidP_GetUsages(0, 0x09, 0, &read_u, &rlen, ppd, &report, 4));
    try std.testing.expectEqual(@as(u32, 2), rlen);
    try std.testing.expectEqual(@as(u16, 1), read_u[0]);
    try std.testing.expectEqual(@as(u16, 3), read_u[1]);

    var scaled_x: i32 = 0;
    try std.testing.expectEqual(drv.HIDP_STATUS_SUCCESS, HidP_GetScaledUsageValue(0, 0x01, 0, 0x30, &scaled_x, ppd, &report, 4));
    try std.testing.expectEqual(@as(i32, -12), scaled_x);

    // UsageListDifference + i8042 scancode translation (A=0x04 -> 0x1E, Enter=0x28 -> 0x1C)
    const prev_u = [_]u16{ 0x04, 0, 0, 0 };
    const curr_u = [_]u16{ 0x28, 0, 0, 0 };
    var brk_u: [4]u16 = @splat(0);
    var mk_u: [4]u16 = @splat(0);
    try std.testing.expectEqual(drv.HIDP_STATUS_SUCCESS, HidP_UsageListDifference(&prev_u, &curr_u, &brk_u, &mk_u, 4));
    try std.testing.expectEqual(@as(u16, 0x04), brk_u[0]);
    try std.testing.expectEqual(@as(u16, 0x28), mk_u[0]);

    var sc: ScanCollect = .{};
    try std.testing.expectEqual(drv.HIDP_STATUS_SUCCESS, HidP_TranslateUsagesToI8042ScanCodes(&mk_u, 4, 1, null, &testScanCb, &sc));
    try std.testing.expectEqual(@as(usize, 1), sc.count);
    try std.testing.expectEqual(@as(u8, 0x1C), sc.codes[0]);
}
