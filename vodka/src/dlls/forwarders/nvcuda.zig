// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Vodka native Windows PE nvcuda.dll (CUDA Driver API shim).
// Honestly reports CUDA_ERROR_NO_DEVICE on systems without NVIDIA CUDA hardware.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const CUDA_SUCCESS: u32 = 0;
pub const CUDA_ERROR_INVALID_VALUE: u32 = 1;
pub const CUDA_ERROR_OUT_OF_MEMORY: u32 = 2;
pub const CUDA_ERROR_NOT_INITIALIZED: u32 = 3;
pub const CUDA_ERROR_DEINITIALIZED: u32 = 4;
pub const CUDA_ERROR_NO_DEVICE: u32 = 100;
pub const CUDA_ERROR_INVALID_DEVICE: u32 = 101;
pub const CUDA_ERROR_INVALID_IMAGE: u32 = 200;
pub const CUDA_ERROR_INVALID_CONTEXT: u32 = 201;
pub const CUDA_ERROR_NOT_FOUND: u32 = 500;
pub const CUDA_ERROR_NOT_READY: u32 = 600;
pub const CUDA_ERROR_NOT_SUPPORTED: u32 = 801;
pub const CUDA_ERROR_UNKNOWN: u32 = 999;

const CudaErrEntry = struct {
    code: u32,
    name: [*:0]const u8,
    desc: [*:0]const u8,
};

const g_cuda_errors = [_]CudaErrEntry{
    .{ .code = CUDA_SUCCESS, .name = "CUDA_SUCCESS", .desc = "no error" },
    .{ .code = CUDA_ERROR_INVALID_VALUE, .name = "CUDA_ERROR_INVALID_VALUE", .desc = "invalid argument" },
    .{ .code = CUDA_ERROR_OUT_OF_MEMORY, .name = "CUDA_ERROR_OUT_OF_MEMORY", .desc = "out of memory" },
    .{ .code = CUDA_ERROR_NOT_INITIALIZED, .name = "CUDA_ERROR_NOT_INITIALIZED", .desc = "initialization error" },
    .{ .code = CUDA_ERROR_DEINITIALIZED, .name = "CUDA_ERROR_DEINITIALIZED", .desc = "driver shutting down" },
    .{ .code = CUDA_ERROR_NO_DEVICE, .name = "CUDA_ERROR_NO_DEVICE", .desc = "no CUDA-capable device is detected" },
    .{ .code = CUDA_ERROR_INVALID_DEVICE, .name = "CUDA_ERROR_INVALID_DEVICE", .desc = "invalid device ordinal" },
    .{ .code = CUDA_ERROR_INVALID_IMAGE, .name = "CUDA_ERROR_INVALID_IMAGE", .desc = "device kernel image is invalid" },
    .{ .code = CUDA_ERROR_INVALID_CONTEXT, .name = "CUDA_ERROR_INVALID_CONTEXT", .desc = "invalid device context" },
    .{ .code = CUDA_ERROR_NOT_FOUND, .name = "CUDA_ERROR_NOT_FOUND", .desc = "named symbol not found" },
    .{ .code = CUDA_ERROR_NOT_READY, .name = "CUDA_ERROR_NOT_READY", .desc = "device not ready" },
    .{ .code = CUDA_ERROR_NOT_SUPPORTED, .name = "CUDA_ERROR_NOT_SUPPORTED", .desc = "operation not supported" },
    .{ .code = CUDA_ERROR_UNKNOWN, .name = "CUDA_ERROR_UNKNOWN", .desc = "unknown error" },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn cuInit(flags: u32) callconv(abi.win_cc) u32 {
    if (flags != 0) return CUDA_ERROR_INVALID_VALUE;
    return CUDA_ERROR_NO_DEVICE;
}

pub export fn cuDriverGetVersion(driver_version: ?*i32) callconv(abi.win_cc) u32 {
    const out = driver_version orelse return CUDA_ERROR_INVALID_VALUE;
    out.* = 12040; // CUDA 12.4 ABI version
    return CUDA_SUCCESS;
}

pub export fn cuDeviceGetCount(count: ?*i32) callconv(abi.win_cc) u32 {
    const out = count orelse return CUDA_ERROR_INVALID_VALUE;
    out.* = 0;
    return CUDA_SUCCESS;
}

pub export fn cuDeviceGet(device: ?*i32, ordinal: i32) callconv(abi.win_cc) u32 {
    _ = ordinal;
    if (device == null) return CUDA_ERROR_INVALID_VALUE;
    return CUDA_ERROR_NO_DEVICE;
}

pub export fn cuDeviceGetName(name: ?[*]u8, len: i32, dev: i32) callconv(abi.win_cc) u32 {
    _ = dev;
    if (name == null or len <= 0) return CUDA_ERROR_INVALID_VALUE;
    return CUDA_ERROR_INVALID_DEVICE;
}

pub export fn cuCtxCreate_v2(pctx: ?*?*anyopaque, flags: u32, dev: i32) callconv(abi.win_cc) u32 {
    _ = flags;
    _ = dev;
    const out = pctx orelse return CUDA_ERROR_INVALID_VALUE;
    out.* = null;
    return CUDA_ERROR_NO_DEVICE;
}

pub export fn cuCtxDestroy_v2(ctx: ?*anyopaque) callconv(abi.win_cc) u32 {
    if (ctx == null) return CUDA_ERROR_INVALID_VALUE;
    return CUDA_ERROR_INVALID_CONTEXT;
}

pub export fn cuMemAlloc_v2(dptr: ?*u64, bytesize: usize) callconv(abi.win_cc) u32 {
    if (dptr == null or bytesize == 0) return CUDA_ERROR_INVALID_VALUE;
    dptr.?.* = 0;
    return CUDA_ERROR_INVALID_CONTEXT;
}

pub export fn cuMemFree_v2(dptr: u64) callconv(abi.win_cc) u32 {
    if (dptr == 0) return CUDA_SUCCESS;
    return CUDA_ERROR_INVALID_CONTEXT;
}

pub export fn cuGetErrorName(err: u32, p_str: ?*?[*:0]const u8) callconv(abi.win_cc) u32 {
    const out = p_str orelse return CUDA_ERROR_INVALID_VALUE;
    for (g_cuda_errors) |entry| {
        if (entry.code == err) {
            out.* = entry.name;
            return CUDA_SUCCESS;
        }
    }
    out.* = null;
    return CUDA_ERROR_INVALID_VALUE;
}

pub export fn cuGetErrorString(err: u32, p_str: ?*?[*:0]const u8) callconv(abi.win_cc) u32 {
    const out = p_str orelse return CUDA_ERROR_INVALID_VALUE;
    for (g_cuda_errors) |entry| {
        if (entry.code == err) {
            out.* = entry.desc;
            return CUDA_SUCCESS;
        }
    }
    out.* = null;
    return CUDA_ERROR_INVALID_VALUE;
}

test "nvcuda honest no-device reporting and error strings" {
    try std.testing.expectEqual(CUDA_ERROR_NO_DEVICE, cuInit(0));
    try std.testing.expectEqual(CUDA_ERROR_INVALID_VALUE, cuInit(1));

    var ver: i32 = 0;
    try std.testing.expectEqual(CUDA_SUCCESS, cuDriverGetVersion(&ver));
    try std.testing.expectEqual(@as(i32, 12040), ver);

    var count: i32 = -1;
    try std.testing.expectEqual(CUDA_SUCCESS, cuDeviceGetCount(&count));
    try std.testing.expectEqual(@as(i32, 0), count);

    var name_ptr: ?[*:0]const u8 = null;
    var desc_ptr: ?[*:0]const u8 = null;
    try std.testing.expectEqual(CUDA_SUCCESS, cuGetErrorName(CUDA_ERROR_NO_DEVICE, &name_ptr));
    try std.testing.expectEqualStrings("CUDA_ERROR_NO_DEVICE", std.mem.span(name_ptr.?));
    try std.testing.expectEqual(CUDA_SUCCESS, cuGetErrorString(CUDA_ERROR_NO_DEVICE, &desc_ptr));
    try std.testing.expectEqualStrings("no CUDA-capable device is detected", std.mem.span(desc_ptr.?));

    var ctx: ?*anyopaque = null;
    try std.testing.expectEqual(CUDA_ERROR_NO_DEVICE, cuCtxCreate_v2(&ctx, 0, 0));
    var dev_ptr: u64 = 1;
    try std.testing.expectEqual(CUDA_ERROR_INVALID_CONTEXT, cuMemAlloc_v2(&dev_ptr, 4096));
    try std.testing.expectEqual(@as(u64, 0), dev_ptr);
}
