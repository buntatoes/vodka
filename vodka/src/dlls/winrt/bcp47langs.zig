// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE bcp47langs.dll (x86_64, i386, aarch64).
// From-scratch BCP-47 language tag parsing, normalization, and user language queries.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllGetActivationFactory(activatable_class_id: ?*anyopaque, factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const prefixes = [_][]const u8{"Windows.Globalization"};
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

pub export fn GetUserLanguages(delimiter: u16, user_languages: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.getUserLanguages(delimiter, user_languages);
}

pub export fn GetUserLanguagesForUser(_: ?*anyopaque, delimiter: u16, user_languages: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.getUserLanguages(delimiter, user_languages);
}

pub export fn GetUserLanguagesForAllUsers(delimiter: u16, user_languages: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.getUserLanguages(delimiter, user_languages);
}

pub export fn GetFontFallbackLanguageList(language_tag: ?[*:0]const u16, max_count: u32, list_buf: ?[*]u16, out_count: ?*u32) callconv(win_cc) i32 {
    return core.getFontFallbackLanguageList(language_tag, max_count, list_buf, out_count);
}

pub export fn Bcp47GetIsoLanguageCode(language_tag: ?*anyopaque, iso_out: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.bcp47GetIsoLanguageCode(language_tag, iso_out);
}

pub export fn Bcp47GetIsoScriptCode(language_tag: ?*anyopaque, script_out: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.bcp47GetIsoScriptCode(language_tag, script_out);
}

pub export fn Bcp47IsWellFormed(language_tag: ?*anyopaque, is_valid: ?*u8) callconv(win_cc) i32 {
    return core.bcp47IsWellFormed(language_tag, is_valid);
}

pub export fn Bcp47Normalize(language_tag: ?*anyopaque, normalized_out: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.bcp47Normalize(language_tag, normalized_out);
}

pub export fn Bcp47FromLcid(lcid: u32, tag_out: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.bcp47FromLcid(lcid, tag_out);
}

pub export fn LcidFromBcp47(language_tag: ?*anyopaque, lcid_out: ?*u32) callconv(win_cc) i32 {
    return core.lcidFromBcp47(language_tag, lcid_out);
}

pub export fn Bcp47GetNeutralForm(language_tag: ?*anyopaque, out_tag: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.bcp47GetIsoLanguageCode(language_tag, out_tag);
}

pub export fn Bcp47GetMuiForm(language_tag: ?*anyopaque, out_tag: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.bcp47Normalize(language_tag, out_tag);
}

pub export fn Bcp47GetNlsForm(language_tag: ?*anyopaque, out_tag: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.bcp47Normalize(language_tag, out_tag);
}

pub export fn Bcp47GetLanguageName(language_tag: ?*anyopaque, out_name: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.bcp47Normalize(language_tag, out_name);
}

pub export fn Bcp47GetDirectionality(_: ?*anyopaque, dir_out: ?*u32) callconv(win_cc) i32 {
    if (dir_out) |d| d.* = 0; // LeftToRight
    return core.S_OK;
}

pub export fn Bcp47GetDistance(tag1: ?*anyopaque, tag2: ?*anyopaque, dist_out: ?*f64) callconv(win_cc) i32 {
    const out = dist_out orelse return core.E_INVALIDARG;
    var cmp: i32 = 1;
    _ = core.windowsCompareStringOrdinal(tag1, tag2, &cmp);
    out.* = if (cmp == 0) 0.0 else 1.0;
    return core.S_OK;
}

pub export fn GetUnIsoRegionCode(_: ?*anyopaque, out_code: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.windowsCreateStringAscii("US", out_code);
}
pub export fn Bcp47GetUnIsoRegionCode(tag: ?*anyopaque, out_code: ?*?*anyopaque) callconv(win_cc) i32 {
    return GetUnIsoRegionCode(tag, out_code);
}
pub export fn GetApplicationLanguages(delimiter: u16, langs: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.getUserLanguages(delimiter, langs);
}
pub export fn GetClosestMatchingUserLanguage(_: ?*anyopaque, out_lang: ?*?*anyopaque) callconv(win_cc) i32 {
    return core.windowsCreateStringAscii("en-US", out_lang);
}

pub export fn AppendUserLanguageInputMethods() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppendUserLanguageInternal() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppendUserLanguages() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn Bcp47BufferFromLcid() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn Bcp47FindClosestLanguage() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn Bcp47FromCompactTagInternal() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn Bcp47FromHkl() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn Bcp47GetAbbreviation() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn Bcp47GetExtensionSingletons() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn Bcp47GetExtensionSubstring() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn Bcp47GetSubtagMapInternal() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ClearApplicationLanguageOverride() callconv(win_cc) i32 { return core.S_OK; }
pub export fn ClearApplicationManifestLanguages() callconv(win_cc) i32 { return core.S_OK; }
pub export fn ClearHttpAcceptLanguageOptOut() callconv(win_cc) i32 { return core.S_OK; }
pub export fn ClearUserDisplayLanguageOverride() callconv(win_cc) i32 { return core.S_OK; }
pub export fn ClearUserLocaleFromLanguageProfileOptOut() callconv(win_cc) i32 { return core.S_OK; }
pub export fn CompactTagFromBcp47Internal() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetApplicationLanguageOverride() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetApplicationManifestLanguages() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetAppropriateUserLocaleForUserLanguages() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetAppropriateUserPreferredAndDisplayLanguagesForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetDisplayLanguagesForAllUsers() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetHttpAcceptLanguageOptOut() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetInputMethodOverrideForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetPendingUserDisplayLanguage() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetRelevantLocalesFromLanguageTags() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetSerializedUserLanguageProfile() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetSerializedUserLanguagesForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetStartingUserDisplayLanguage() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetUserDisplayLanguageOverride() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetUserLanguageInputMethods() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetUserLanguageInputMethodsForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetUserLocaleFromLanguageProfileOptOut() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn IsTransientLcid(_: u32) callconv(win_cc) i32 { return 0; }
pub export fn LanguageListAsMuiForm() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn RemoveInputsForAllLanguagesInternal() callconv(win_cc) i32 { return core.S_OK; }
pub export fn RemoveUserLanguageInputMethods() callconv(win_cc) i32 { return core.S_OK; }
pub export fn ResolveLanguages() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn SetApplicationLanguageOverride() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetApplicationManifestLanguages() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetHttpAcceptLanguageOptOut() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetInputMethodOverrideForUser() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetPreviousUserDisplayLanguages() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetStartingUserDisplayLanguage() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetUserDisplayLanguageOverride() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetUserLanguageInputMethods() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetUserLanguagesInternal() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetUserLanguagesInternalCore() callconv(win_cc) i32 { return core.S_OK; }
pub export fn SetUserLocaleFromLanguageProfileOptOut() callconv(win_cc) i32 { return core.S_OK; }

test "bcp47langs GetUserLanguages and Bcp47GetIsoLanguageCode" {
    var ul: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, GetUserLanguages(';', &ul));
    defer _ = core.windowsDeleteString(ul);
    var iso: ?*anyopaque = null;
    try std.testing.expectEqual(core.S_OK, Bcp47GetIsoLanguageCode(ul, &iso));
    defer _ = core.windowsDeleteString(iso);
    try std.testing.expectEqual(@as(u32, 2), core.windowsGetStringLen(iso));
}
