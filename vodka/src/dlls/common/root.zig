// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified module root for shared Vodka PE DLL ABI, COM, UTF-16, and forwarder helpers.

pub const pe_abi = @import("pe_abi.zig");
pub const com_base = @import("com_base.zig");
pub const utf16 = @import("utf16.zig");
pub const forwarder = @import("forwarder.zig");

test {
    const std = @import("std");
    std.testing.refAllDecls(@This());
}
