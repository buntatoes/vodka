// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Windows Installer Localized Message Table (msimsg.dll) for Vodka.
// Covers standard Windows Installer error codes (1601..1654 and core status codes).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const MsiErrorEntry = struct {
    code: u32,
    message: [*:0]const u8,
};

const g_msi_errors = [_]MsiErrorEntry{
    .{ .code = 0, .message = "The action completed successfully." },
    .{ .code = 1601, .message = "The Windows Installer service could not be accessed." },
    .{ .code = 1602, .message = "The user cancelled installation." },
    .{ .code = 1603, .message = "A fatal error occurred during installation." },
    .{ .code = 1604, .message = "Installation suspended, incomplete." },
    .{ .code = 1605, .message = "This action is only valid for products that are currently installed." },
    .{ .code = 1606, .message = "The feature identifier is not registered." },
    .{ .code = 1607, .message = "The component identifier is not registered." },
    .{ .code = 1608, .message = "This is an unknown property." },
    .{ .code = 1609, .message = "The handle is in an invalid state." },
    .{ .code = 1610, .message = "The configuration data for this product is corrupt." },
    .{ .code = 1611, .message = "The component qualifier is not present." },
    .{ .code = 1612, .message = "The installation source for this product is not available." },
    .{ .code = 1613, .message = "This installation package cannot be installed by the Windows Installer service." },
    .{ .code = 1614, .message = "The product is uninstalled." },
    .{ .code = 1615, .message = "The SQL query syntax is invalid or unsupported." },
    .{ .code = 1616, .message = "The record field does not exist." },
    .{ .code = 1618, .message = "Another installation is already in progress." },
    .{ .code = 1619, .message = "This installation package could not be opened." },
    .{ .code = 1620, .message = "This installation package is not a valid Windows Installer package." },
    .{ .code = 1621, .message = "There was an error starting the Windows Installer service user interface." },
    .{ .code = 1622, .message = "There was an error opening installation log file." },
    .{ .code = 1623, .message = "This language of this installation package is not supported by your system." },
    .{ .code = 1624, .message = "There was an error applying transforms." },
    .{ .code = 1625, .message = "This installation is forbidden by system policy." },
    .{ .code = 1626, .message = "The function could not be executed." },
    .{ .code = 1627, .message = "The function failed during execution." },
    .{ .code = 1628, .message = "An invalid or unknown table was specified." },
    .{ .code = 1629, .message = "The data supplied is the wrong type." },
    .{ .code = 1630, .message = "Data of this type is not supported." },
    .{ .code = 1631, .message = "The Windows Installer service failed to start." },
    .{ .code = 1632, .message = "The Temp folder is either full or inaccessible." },
    .{ .code = 1633, .message = "This installation package is not supported on this platform." },
    .{ .code = 1634, .message = "Component is not used on this machine." },
    .{ .code = 1635, .message = "This patch package could not be opened." },
    .{ .code = 1636, .message = "This patch package is not a valid Windows Installer patch package." },
    .{ .code = 1637, .message = "This patch package cannot be processed by the Windows Installer service." },
    .{ .code = 1638, .message = "Another version of this product is already installed." },
    .{ .code = 1639, .message = "Invalid command line argument." },
    .{ .code = 1640, .message = "The current user is not permitted to perform installations from a client session." },
    .{ .code = 1641, .message = "The installer has initiated a restart." },
    .{ .code = 1642, .message = "The installer cannot install the upgrade patch because the target program is missing." },
    .{ .code = 1643, .message = "The patch package is not permitted by system policy." },
    .{ .code = 1644, .message = "One or more customizations are not permitted by system policy." },
    .{ .code = 1645, .message = "Windows Installer does not permit installation from a Remote Desktop Connection." },
    .{ .code = 1646, .message = "The patch package is not a removable patch package." },
    .{ .code = 1647, .message = "The patch is not applied to this product." },
    .{ .code = 1648, .message = "No valid sequence could be found for the set of patches." },
    .{ .code = 1649, .message = "Patch removal was disallowed by policy." },
    .{ .code = 1650, .message = "The XML patch data is invalid." },
    .{ .code = 1651, .message = "Administrative user failed to apply patch for a per-user managed application." },
    .{ .code = 1652, .message = "Windows Installer is not accessible when the computer is in Safe Mode." },
    .{ .code = 1653, .message = "Could not perform a multiple-package transaction because rollback has been disabled." },
    .{ .code = 1654, .message = "The application you are trying to run is not supported on this version of Windows." },
};

const g_unknown_error: [*:0]const u8 = "Unknown Windows Installer error.";

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn VodkaMsiErrorMessage(code: u32) callconv(abi.win_cc) [*:0]const u8 {
    for (g_msi_errors) |entry| {
        if (entry.code == code) return entry.message;
    }
    return g_unknown_error;
}

pub export fn VodkaMsiErrorCount() callconv(abi.win_cc) u32 {
    return g_msi_errors.len;
}

test "msimsg error table lookup and coverage" {
    try std.testing.expect(VodkaMsiErrorCount() >= 35);
    try std.testing.expectEqualStrings(
        "The Windows Installer service could not be accessed.",
        std.mem.span(VodkaMsiErrorMessage(1601)),
    );
    try std.testing.expectEqualStrings(
        "A fatal error occurred during installation.",
        std.mem.span(VodkaMsiErrorMessage(1603)),
    );
    try std.testing.expectEqualStrings(
        "Another installation is already in progress.",
        std.mem.span(VodkaMsiErrorMessage(1618)),
    );
    try std.testing.expectEqualStrings(
        "The application you are trying to run is not supported on this version of Windows.",
        std.mem.span(VodkaMsiErrorMessage(1654)),
    );
    try std.testing.expectEqualStrings(
        "Unknown Windows Installer error.",
        std.mem.span(VodkaMsiErrorMessage(99999)),
    );
}
