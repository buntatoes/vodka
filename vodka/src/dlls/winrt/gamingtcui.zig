// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE gamingtcui.dll (x86_64, i386, aarch64).
// From-scratch Xbox Live / Gaming TCUI overlay dialog APIs.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn ProcessPendingGameUI(_: i32) callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn TryCancelPendingGameUI() callconv(win_cc) i32 {
    return core.S_OK;
}

pub export fn ShowPlayerPickerUI(
    _: ?*anyopaque,
    _: ?*const anyopaque,
    _: usize,
    _: ?*const anyopaque,
    _: usize,
    _: usize,
    _: usize,
    _: ?*const anyopaque,
    _: ?*anyopaque,
) callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}

pub export fn ShowPlayerPickerUIForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }

pub export fn ShowProfileCardUI(_: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return core.E_NOTIMPL;
}

pub export fn ShowProfileCardUIForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn CheckGamingPrivilegeSilently() callconv(win_cc) i32 { return core.S_OK; }
pub export fn CheckGamingPrivilegeSilentlyForUser() callconv(win_cc) i32 { return core.S_OK; }
pub export fn CheckGamingPrivilegeWithUI() callconv(win_cc) i32 { return core.S_OK; }
pub export fn CheckGamingPrivilegeWithUIForUser() callconv(win_cc) i32 { return core.S_OK; }
pub export fn ShowChangeFriendRelationshipUI() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowChangeFriendRelationshipUIForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowCustomizeUserProfileUI() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowCustomizeUserProfileUIForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowFindFriendsUI() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowFindFriendsUIForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowGameInfoUI() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowGameInfoUIForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowGameInviteUI() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowGameInviteUIForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowGameInviteUIWithContext() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowGameInviteUIWithContextForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowTitleAchievementsUI() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowTitleAchievementsUIForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowUserSettingsUI() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ShowUserSettingsUIForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
