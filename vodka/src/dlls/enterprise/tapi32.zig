// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE tapi32.dll (x86_64, i386, aarch64).
// From-scratch Telephony API (TAPI 2.2) Line & Phone Manager.

const std = @import("std");
const builtin = @import("builtin");
const ec = @import("enterprise_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = ec.win_cc;
const DllBool = ec.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return ec.dllTrue();
}

// Line Initialize / Shutdown / Version Negotiation
pub export fn lineInitialize(h_app: ?*usize, _: usize, _: ?*anyopaque, _: ?[*:0]const u8, num_devs: ?*u32) callconv(win_cc) i32 {
    return ec.tapiLineInitialize(h_app, num_devs, null);
}

pub export fn lineInitializeExA(h_app: ?*usize, _: usize, _: ?*anyopaque, _: ?[*:0]const u8, num_devs: ?*u32, api_ver: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.tapiLineInitialize(h_app, num_devs, api_ver);
}

pub export fn lineInitializeExW(h_app: ?*usize, _: usize, _: ?*anyopaque, _: ?[*:0]const u16, num_devs: ?*u32, api_ver: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.tapiLineInitialize(h_app, num_devs, api_ver);
}

pub export fn lineShutdown(h_app: usize) callconv(win_cc) i32 {
    return ec.tapiLineShutdown(h_app);
}

pub export fn lineNegotiateAPIVersion(_: usize, _: u32, low_ver: u32, high_ver: u32, out_ver: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (out_ver) |v| v.* = @min(high_ver, @max(low_ver, 0x00020002));
    return ec.LINEERR_NONE;
}

pub export fn lineNegotiateExtVersion(_: usize, _: u32, _: u32, _: u32, _: u32, out_ext: ?*u32) callconv(win_cc) i32 {
    if (out_ext) |v| v.* = 0;
    return ec.LINEERR_NONE;
}

// Line Operations
pub export fn lineOpen(_: usize, _: u32, out_line: ?*usize, _: u32, _: u32, _: usize, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (out_line) |l| l.* = 0;
    return ec.LINEERR_NODEVICE;
}
pub export fn lineOpenA(a: usize, b: u32, c: ?*usize, d: u32, e: u32, f: usize, g: u32, h: u32, i: ?*anyopaque) callconv(win_cc) i32 {
    return lineOpen(a, b, c, d, e, f, g, h, i);
}
pub export fn lineOpenW(a: usize, b: u32, c: ?*usize, d: u32, e: u32, f: usize, g: u32, h: u32, i: ?*anyopaque) callconv(win_cc) i32 {
    return lineOpen(a, b, c, d, e, f, g, h, i);
}
pub export fn lineClose(_: usize) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineAccept(_: usize, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineAnswer(_: usize, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineAddProvider(_: ?[*:0]const u8, _: usize, _: ?*u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineAddProviderA(a: ?[*:0]const u8, b: usize, c: ?*u32) callconv(win_cc) i32 {
    return lineAddProvider(a, b, c);
}
pub export fn lineAddProviderW(_: ?[*:0]const u16, _: usize, _: ?*u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineAddToConference(_: usize, _: usize) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineBlindTransfer(_: usize, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineBlindTransferA(a: usize, b: ?[*:0]const u8, c: u32) callconv(win_cc) i32 {
    return lineBlindTransfer(a, b, c);
}
pub export fn lineCompleteCall(_: usize, _: ?*u32, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineCompleteTransfer(_: usize, _: usize, _: ?*usize, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineConfigDialog(_: u32, _: usize, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineConfigDialogA(a: u32, b: usize, c: ?[*:0]const u8) callconv(win_cc) i32 {
    return lineConfigDialog(a, b, c);
}
pub export fn lineConfigDialogW(_: u32, _: usize, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineConfigDialogEdit(_: u32, _: usize, _: ?[*:0]const u8, _: ?*const anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineConfigDialogEditA(a: u32, b: usize, c: ?[*:0]const u8, d: ?*const anyopaque, e: u32, f: ?*anyopaque) callconv(win_cc) i32 {
    return lineConfigDialogEdit(a, b, c, d, e, f);
}
pub export fn lineConfigProvider(_: usize, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineDeallocateCall(_: usize) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineDevSpecific(_: usize, _: u32, _: usize, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineDevSpecificFeature(_: usize, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineDial(_: usize, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineDialA(a: usize, b: ?[*:0]const u8, c: u32) callconv(win_cc) i32 {
    return lineDial(a, b, c);
}
pub export fn lineDialW(_: usize, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineDrop(_: usize, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineForward(_: usize, _: u32, _: u32, _: ?*anyopaque, _: u32, _: ?*usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineForwardA(a: usize, b: u32, c: u32, d: ?*anyopaque, e: u32, f: ?*usize, g: ?*anyopaque) callconv(win_cc) i32 {
    return lineForward(a, b, c, d, e, f, g);
}
pub export fn lineGatherDigits(_: usize, _: u32, _: ?[*]u8, _: u32, _: ?[*:0]const u8, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGatherDigitsA(a: usize, b: u32, c: ?[*]u8, d: u32, e: ?[*:0]const u8, f: u32, g: u32) callconv(win_cc) i32 {
    return lineGatherDigits(a, b, c, d, e, f, g);
}
pub export fn lineGenerateDigits(_: usize, _: u32, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGenerateDigitsA(a: usize, b: u32, c: ?[*:0]const u8, d: u32) callconv(win_cc) i32 {
    return lineGenerateDigits(a, b, c, d);
}
pub export fn lineGenerateTone(_: usize, _: u32, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGetAddressCaps(_: usize, _: u32, _: u32, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetAddressCapsA(a: usize, b: u32, c: u32, d: u32, e: u32, f: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetAddressCaps(a, b, c, d, e, f);
}
pub export fn lineGetAddressID(_: usize, _: ?*u32, _: u32, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetAddressIDA(a: usize, b: ?*u32, c: u32, d: ?[*:0]const u8, e: u32) callconv(win_cc) i32 {
    return lineGetAddressID(a, b, c, d, e);
}
pub export fn lineGetAddressStatus(_: usize, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetAddressStatusA(a: usize, b: u32, c: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetAddressStatus(a, b, c);
}
pub export fn lineGetAppPriority(_: ?[*:0]const u8, _: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGetAppPriorityA(a: ?[*:0]const u8, b: u32, c: ?*anyopaque, d: u32, e: ?*anyopaque, f: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetAppPriority(a, b, c, d, e, f);
}
pub export fn lineGetCallInfo(_: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGetCallInfoA(a: usize, b: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetCallInfo(a, b);
}
pub export fn lineGetCallInfoW(a: usize, b: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetCallInfo(a, b);
}
pub export fn lineGetCallStatus(_: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGetConfRelatedCalls(_: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGetCountry(_: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGetCountryA(a: u32, b: u32, c: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetCountry(a, b, c);
}
pub export fn lineGetCountryW(a: u32, b: u32, c: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetCountry(a, b, c);
}
pub export fn lineGetDevCaps(_: usize, _: u32, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetDevCapsA(a: usize, b: u32, c: u32, d: u32, e: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetDevCaps(a, b, c, d, e);
}
pub export fn lineGetDevCapsW(a: usize, b: u32, c: u32, d: u32, e: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetDevCaps(a, b, c, d, e);
}
pub export fn lineGetDevConfig(_: u32, _: ?*anyopaque, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetDevConfigA(a: u32, b: ?*anyopaque, c: ?[*:0]const u8) callconv(win_cc) i32 {
    return lineGetDevConfig(a, b, c);
}
pub export fn lineGetDevConfigW(_: u32, _: ?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetID(_: usize, _: u32, _: usize, _: u32, _: ?*anyopaque, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetIDA(a: usize, b: u32, c: usize, d: u32, e: ?*anyopaque, f: ?[*:0]const u8) callconv(win_cc) i32 {
    return lineGetID(a, b, c, d, e, f);
}
pub export fn lineGetIDW(_: usize, _: u32, _: usize, _: u32, _: ?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetIcon(_: u32, _: ?[*:0]const u8, out_icon: ?*usize) callconv(win_cc) i32 {
    if (out_icon) |p| p.* = 0;
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetIconA(a: u32, b: ?[*:0]const u8, c: ?*usize) callconv(win_cc) i32 {
    return lineGetIcon(a, b, c);
}
pub export fn lineGetIconW(_: u32, _: ?[*:0]const u16, out_icon: ?*usize) callconv(win_cc) i32 {
    if (out_icon) |p| p.* = 0;
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetLineDevStatus(_: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineGetLineDevStatusA(a: usize, b: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetLineDevStatus(a, b);
}
pub export fn lineGetMessage(_: usize, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGetNewCalls(_: usize, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGetNumRings(_: usize, _: u32, rings: ?*u32) callconv(win_cc) i32 {
    if (rings) |r| r.* = 0;
    return ec.LINEERR_NONE;
}
pub export fn lineGetProviderList(_: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineGetProviderListA(a: u32, b: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetProviderList(a, b);
}
pub export fn lineGetProviderListW(a: u32, b: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetProviderList(a, b);
}
pub export fn lineGetRequest(_: usize, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGetRequestA(a: usize, b: u32, c: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetRequest(a, b, c);
}
pub export fn lineGetStatusMessages(_: usize, s1: ?*u32, s2: ?*u32) callconv(win_cc) i32 {
    if (s1) |p| p.* = 0;
    if (s2) |p| p.* = 0;
    return ec.LINEERR_NONE;
}
pub export fn lineGetTranslateCaps(_: usize, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineGetTranslateCapsA(a: usize, b: u32, c: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetTranslateCaps(a, b, c);
}
pub export fn lineGetTranslateCapsW(a: usize, b: u32, c: ?*anyopaque) callconv(win_cc) i32 {
    return lineGetTranslateCaps(a, b, c);
}
pub export fn lineHandoff(_: usize, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineHandoffA(a: usize, b: ?[*:0]const u8, c: u32) callconv(win_cc) i32 {
    return lineHandoff(a, b, c);
}
pub export fn lineHold(_: usize) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineMakeCall(_: usize, out_call: ?*usize, _: ?[*:0]const u8, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (out_call) |c| c.* = 0;
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineMakeCallA(a: usize, b: ?*usize, c: ?[*:0]const u8, d: u32, e: ?*anyopaque) callconv(win_cc) i32 {
    return lineMakeCall(a, b, c, d, e);
}
pub export fn lineMakeCallW(_: usize, out_call: ?*usize, _: ?[*:0]const u16, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (out_call) |c| c.* = 0;
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineMonitorDigits(_: usize, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineMonitorMedia(_: usize, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineMonitorTones(_: usize, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn linePark(_: usize, _: u32, _: ?[*:0]const u8, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineParkA(a: usize, b: u32, c: ?[*:0]const u8, d: ?*anyopaque) callconv(win_cc) i32 {
    return linePark(a, b, c, d);
}
pub export fn linePickup(_: usize, _: u32, _: ?*usize, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn linePickupA(a: usize, b: u32, c: ?*usize, d: ?[*:0]const u8, e: ?[*:0]const u8) callconv(win_cc) i32 {
    return linePickup(a, b, c, d, e);
}
pub export fn linePrepareAddToConference(_: usize, _: ?*usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn linePrepareAddToConferenceA(a: usize, b: ?*usize, c: ?*anyopaque) callconv(win_cc) i32 {
    return linePrepareAddToConference(a, b, c);
}
pub export fn lineRedirect(_: usize, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineRedirectA(a: usize, b: ?[*:0]const u8, c: u32) callconv(win_cc) i32 {
    return lineRedirect(a, b, c);
}
pub export fn lineRegisterRequestRecipient(_: usize, _: usize, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineReleaseUserUserInfo(_: usize) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineRemoveFromConference(_: usize) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineRemoveProvider(_: u32, _: usize) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineSecureCall(_: usize) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSendUserUserInfo(_: usize, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetAppPriority(_: ?[*:0]const u8, _: u32, _: ?*anyopaque, _: u32, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetAppPriorityA(a: ?[*:0]const u8, b: u32, c: ?*anyopaque, d: u32, e: ?[*:0]const u8, f: u32) callconv(win_cc) i32 {
    return lineSetAppPriority(a, b, c, d, e, f);
}
pub export fn lineSetAppSpecific(_: usize, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetCallParams(_: usize, _: u32, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetCallPrivilege(_: usize, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetCurrentLocation(_: usize, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetDevConfig(_: u32, _: ?*const anyopaque, _: u32, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineSetDevConfigA(a: u32, b: ?*const anyopaque, c: u32, d: ?[*:0]const u8) callconv(win_cc) i32 {
    return lineSetDevConfig(a, b, c, d);
}
pub export fn lineSetDevConfigW(_: u32, _: ?*const anyopaque, _: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return ec.LINEERR_NODEVICE;
}
pub export fn lineSetMediaControl(_: usize, _: u32, _: usize, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetMediaMode(_: usize, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetNumRings(_: usize, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetStatusMessages(_: usize, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetTerminal(_: usize, _: u32, _: usize, _: u32, _: u32, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetTollList(_: usize, _: u32, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineSetTollListA(a: usize, b: u32, c: ?[*:0]const u8, d: u32) callconv(win_cc) i32 {
    return lineSetTollList(a, b, c, d);
}
pub export fn lineSetupConference(_: usize, _: usize, _: ?*usize, _: ?*usize, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineSetupConferenceA(a: usize, b: usize, c: ?*usize, d: ?*usize, e: u32, f: ?*anyopaque) callconv(win_cc) i32 {
    return lineSetupConference(a, b, c, d, e, f);
}
pub export fn lineSetupTransfer(_: usize, _: ?*usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineSetupTransferA(a: usize, b: ?*usize, c: ?*anyopaque) callconv(win_cc) i32 {
    return lineSetupTransfer(a, b, c);
}
pub export fn lineSwapHold(_: usize, _: usize) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineTranslateAddress(_: usize, _: u32, _: u32, _: ?[*:0]const u8, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineTranslateAddressA(a: usize, b: u32, c: u32, d: ?[*:0]const u8, e: u32, f: u32, g: ?*anyopaque) callconv(win_cc) i32 {
    return lineTranslateAddress(a, b, c, d, e, f, g);
}
pub export fn lineTranslateAddressW(_: usize, _: u32, _: u32, _: ?[*:0]const u16, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineTranslateDialog(_: usize, _: u32, _: u32, _: usize, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineTranslateDialogA(a: usize, b: u32, c: u32, d: usize, e: ?[*:0]const u8) callconv(win_cc) i32 {
    return lineTranslateDialog(a, b, c, d, e);
}
pub export fn lineTranslateDialogW(_: usize, _: u32, _: u32, _: usize, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineUncompleteCall(_: usize, _: u32) callconv(win_cc) i32 {
    return ec.LINEERR_NONE;
}
pub export fn lineUnhold(_: usize) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineUnpark(_: usize, _: u32, _: ?*usize, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn lineUnparkA(a: usize, b: u32, c: ?*usize, d: ?[*:0]const u8) callconv(win_cc) i32 {
    return lineUnpark(a, b, c, d);
}

// Phone APIs
pub export fn phoneInitialize(h_app: ?*usize, _: usize, _: ?*anyopaque, _: ?[*:0]const u8, num_devs: ?*u32) callconv(win_cc) i32 {
    return ec.tapiPhoneInitialize(h_app, num_devs, null);
}
pub export fn phoneInitializeExA(h_app: ?*usize, _: usize, _: ?*anyopaque, _: ?[*:0]const u8, num_devs: ?*u32, api_ver: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.tapiPhoneInitialize(h_app, num_devs, api_ver);
}
pub export fn phoneInitializeExW(h_app: ?*usize, _: usize, _: ?*anyopaque, _: ?[*:0]const u16, num_devs: ?*u32, api_ver: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.tapiPhoneInitialize(h_app, num_devs, api_ver);
}
pub export fn phoneShutdown(h_app: usize) callconv(win_cc) i32 {
    return ec.tapiPhoneShutdown(h_app);
}
pub export fn phoneNegotiateAPIVersion(_: usize, _: u32, low_ver: u32, high_ver: u32, out_ver: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (out_ver) |v| v.* = @min(high_ver, @max(low_ver, 0x00020002));
    return ec.PHONEERR_NONE;
}
pub export fn phoneNegotiateExtVersion(_: usize, _: u32, _: u32, _: u32, _: u32, out_ext: ?*u32) callconv(win_cc) i32 {
    if (out_ext) |v| v.* = 0;
    return ec.PHONEERR_NONE;
}
pub export fn phoneOpen(_: usize, _: u32, out_phone: ?*usize, _: u32, _: u32, _: usize, _: u32) callconv(win_cc) i32 {
    if (out_phone) |p| p.* = 0;
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneClose(_: usize) callconv(win_cc) i32 {
    return ec.PHONEERR_NONE;
}
pub export fn phoneConfigDialog(_: u32, _: usize, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneConfigDialogA(a: u32, b: usize, c: ?[*:0]const u8) callconv(win_cc) i32 {
    return phoneConfigDialog(a, b, c);
}
pub export fn phoneDevSpecific(_: usize, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetButtonInfo(_: usize, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetButtonInfoA(a: usize, b: u32, c: ?*anyopaque) callconv(win_cc) i32 {
    return phoneGetButtonInfo(a, b, c);
}
pub export fn phoneGetData(_: usize, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetDevCaps(_: usize, _: u32, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetDevCapsA(a: usize, b: u32, c: u32, d: u32, e: ?*anyopaque) callconv(win_cc) i32 {
    return phoneGetDevCaps(a, b, c, d, e);
}
pub export fn phoneGetDisplay(_: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetGain(_: usize, _: u32, _: ?*u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetHookSwitch(_: usize, _: ?*u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetID(_: usize, _: ?*anyopaque, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetIDA(a: usize, b: ?*anyopaque, c: ?[*:0]const u8) callconv(win_cc) i32 {
    return phoneGetID(a, b, c);
}
pub export fn phoneGetIcon(_: u32, _: ?[*:0]const u8, _: ?*usize) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetIconA(a: u32, b: ?[*:0]const u8, c: ?*usize) callconv(win_cc) i32 {
    return phoneGetIcon(a, b, c);
}
pub export fn phoneGetLamp(_: usize, _: u32, _: ?*u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetMessage(_: usize, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetRing(_: usize, _: ?*u32, _: ?*u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetStatus(_: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneGetStatusA(a: usize, b: ?*anyopaque) callconv(win_cc) i32 {
    return phoneGetStatus(a, b);
}
pub export fn phoneGetStatusMessages(_: usize, _: ?*u32, _: ?*u32, _: ?*u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NONE;
}
pub export fn phoneGetVolume(_: usize, _: u32, _: ?*u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneSetButtonInfo(_: usize, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneSetButtonInfoA(a: usize, b: u32, c: ?*const anyopaque) callconv(win_cc) i32 {
    return phoneSetButtonInfo(a, b, c);
}
pub export fn phoneSetData(_: usize, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneSetDisplay(_: usize, _: u32, _: u32, _: ?[*:0]const u8, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneSetGain(_: usize, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneSetHookSwitch(_: usize, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneSetLamp(_: usize, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneSetRing(_: usize, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}
pub export fn phoneSetStatusMessages(_: usize, _: u32, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NONE;
}
pub export fn phoneSetVolume(_: usize, _: u32, _: u32) callconv(win_cc) i32 {
    return ec.PHONEERR_NODEVICE;
}

// Assisted TAPI
pub export fn tapiGetLocationInfo(country: ?[*]u8, city: ?[*]u8) callconv(win_cc) i32 {
    if (country) |c| _ = ec.copyCString(c[0..8], "1");
    if (city) |c| _ = ec.copyCString(c[0..8], "000");
    return 0;
}
pub export fn tapiGetLocationInfoA(a: ?[*]u8, b: ?[*]u8) callconv(win_cc) i32 {
    return tapiGetLocationInfo(a, b);
}
pub export fn tapiGetLocationInfoW(country: ?[*]u16, city: ?[*]u16) callconv(win_cc) i32 {
    if (country) |c| _ = ec.copyWStringFromAscii(c[0..8], "1");
    if (city) |c| _ = ec.copyWStringFromAscii(c[0..8], "000");
    return 0;
}
pub export fn tapiRequestMakeCall(_: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return ec.LINEERR_OPERATIONUNAVAIL;
}
pub export fn tapiRequestMakeCallA(a: ?[*:0]const u8, b: ?[*:0]const u8, c: ?[*:0]const u8, d: ?[*:0]const u8) callconv(win_cc) i32 {
    return tapiRequestMakeCall(a, b, c, d);
}

test "tapi32 lineInitialize/Ex/Shutdown and phoneInitialize/Shutdown" {
    var happ: usize = 0;
    var devs: u32 = 42;
    try std.testing.expectEqual(ec.LINEERR_NONE, lineInitialize(&happ, 0, null, "VodkaApp", &devs));
    try std.testing.expect(happ != 0 and devs == 0);
    try std.testing.expectEqual(ec.LINEERR_NONE, lineShutdown(happ));

    var ver: u32 = 0;
    try std.testing.expectEqual(ec.LINEERR_NONE, lineInitializeExA(&happ, 0, null, "VodkaApp", &devs, &ver, null));
    try std.testing.expectEqual(@as(u32, 0x00020002), ver);
    try std.testing.expectEqual(ec.LINEERR_NONE, lineShutdown(happ));

    var papp: usize = 0;
    try std.testing.expectEqual(ec.PHONEERR_NONE, phoneInitialize(&papp, 0, null, "VodkaApp", &devs));
    try std.testing.expectEqual(ec.PHONEERR_NONE, phoneShutdown(papp));
}
