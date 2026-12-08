// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch msvcp140_codecvt_ids.dll — MSVC C++ locale codecvt facet IDs
// for codecvt<char16_t>, codecvt<char32_t>, codecvt<wchar_t>, codecvt<unsigned short>,
// and C++20 codecvt<char8_t>.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("stl_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VodkaGetStlVersion() callconv(.c) u32 {
    return 1403;
}

// Exported MSVC std::locale::id facet ID structs (distinct non-zero IDs)
pub export var _Codecvt_char16_id: core.LocaleFacetId = .{ .id = 1001 };
pub export var _Codecvt_char32_id: core.LocaleFacetId = .{ .id = 1002 };
pub export var _Codecvt_wchar_id: core.LocaleFacetId = .{ .id = 1003 };
pub export var _Codecvt_ushort_id: core.LocaleFacetId = .{ .id = 1004 };
pub export var _Codecvt_char8_id: core.LocaleFacetId = .{ .id = 1005 };

pub export fn _Get_codecvt_char16_id() callconv(.c) *core.LocaleFacetId {
    _ = core.localeIdEnsure(&_Codecvt_char16_id);
    return &_Codecvt_char16_id;
}

pub export fn _Get_codecvt_char32_id() callconv(.c) *core.LocaleFacetId {
    _ = core.localeIdEnsure(&_Codecvt_char32_id);
    return &_Codecvt_char32_id;
}

pub export fn _Get_codecvt_wchar_id() callconv(.c) *core.LocaleFacetId {
    _ = core.localeIdEnsure(&_Codecvt_wchar_id);
    return &_Codecvt_wchar_id;
}

pub export fn _Get_codecvt_ushort_id() callconv(.c) *core.LocaleFacetId {
    _ = core.localeIdEnsure(&_Codecvt_ushort_id);
    return &_Codecvt_ushort_id;
}

pub export fn _Get_codecvt_char8_id() callconv(.c) *core.LocaleFacetId {
    _ = core.localeIdEnsure(&_Codecvt_char8_id);
    return &_Codecvt_char8_id;
}

pub export fn _Locale_id_ensure(facet_id: ?*core.LocaleFacetId) callconv(.c) usize {
    return core.localeIdEnsure(facet_id);
}

test "msvcp140_codecvt_ids distinct facet IDs" {
    try std.testing.expectEqual(@as(u32, 1403), VodkaGetStlVersion());
    const id16 = _Get_codecvt_char16_id();
    const id32 = _Get_codecvt_char32_id();
    const idw = _Get_codecvt_wchar_id();
    try std.testing.expect(id16.id != 0);
    try std.testing.expect(id16.id != id32.id);
    try std.testing.expect(id32.id != idw.id);

    var custom = core.LocaleFacetId{ .id = 0 };
    const assigned = _Locale_id_ensure(&custom);
    try std.testing.expect(assigned != 0);
    try std.testing.expectEqual(assigned, custom.id);
}
