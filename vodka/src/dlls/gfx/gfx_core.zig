// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka Vulkan/Direct3D Graphics Core (gfx_core.zig).
// Provides DXGI format metadata & Vulkan VkFormat translation, 32-bit atomic-safe
// COM object pools, resource/state tracking, and authentic COM vtables for
// DXGI, D3D11, D3D12, D3D10.1, D3D9Ex, D3D8, DirectDraw7, and DirectComposition.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;

pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;
pub const dllTrue = abi.dllTrue;
pub const dllFalse = abi.dllFalse;

// Standard DXGI / D3D HRESULTs
pub const S_OK: i32 = abi.S_OK;
pub const S_FALSE: i32 = abi.S_FALSE;
pub const E_NOTIMPL: i32 = abi.E_NOTIMPL;
pub const E_NOINTERFACE: i32 = abi.E_NOINTERFACE;
pub const E_POINTER: i32 = abi.E_POINTER;
pub const E_FAIL: i32 = abi.E_FAIL;
pub const E_OUTOFMEMORY: i32 = abi.E_OUTOFMEMORY;
pub const E_INVALIDARG: i32 = abi.E_INVALIDARG;

pub const DXGI_ERROR_NOT_FOUND: i32 = @bitCast(@as(u32, 0x887A0002));
pub const DXGI_ERROR_MORE_DATA: i32 = @bitCast(@as(u32, 0x887A0003));
pub const DXGI_ERROR_UNSUPPORTED: i32 = @bitCast(@as(u32, 0x887A0004));
pub const DXGI_ERROR_INVALID_CALL: i32 = @bitCast(@as(u32, 0x887A0001));
pub const D3DERR_INVALIDCALL: i32 = @bitCast(@as(u32, 0x8876086C));
pub const D3DERR_NOTAVAILABLE: i32 = @bitCast(@as(u32, 0x8876086A));
pub const DDERR_GENERIC: i32 = E_FAIL;
pub const DDERR_INVALIDPARAMS: i32 = E_INVALIDARG;
pub const DDERR_UNSUPPORTED: i32 = E_NOTIMPL;

// D3D Feature Levels
pub const D3D_FEATURE_LEVEL_9_1: u32 = 0x9100;
pub const D3D_FEATURE_LEVEL_9_2: u32 = 0x9200;
pub const D3D_FEATURE_LEVEL_9_3: u32 = 0x9300;
pub const D3D_FEATURE_LEVEL_10_0: u32 = 0xA000;
pub const D3D_FEATURE_LEVEL_10_1: u32 = 0xA100;
pub const D3D_FEATURE_LEVEL_11_0: u32 = 0xB000;
pub const D3D_FEATURE_LEVEL_11_1: u32 = 0xB100;
pub const D3D_FEATURE_LEVEL_12_0: u32 = 0xC000;
pub const D3D_FEATURE_LEVEL_12_1: u32 = 0xC100;
pub const D3D_FEATURE_LEVEL_12_2: u32 = 0xC200;

// ============================================================================
// 1. 32-bit Atomic Spinlock (zero 64-bit atomics for i386-windows-gnu safety)
// ============================================================================

pub const SpinLock = struct {
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    pub fn lock(self: *SpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinLock) void {
        self.state.store(0, .release);
    }
};

// ============================================================================
// 2. DXGI_FORMAT Metadata & Vulkan VkFormat Mapping
// ============================================================================

pub const FormatFlags = packed struct(u16) {
    srgb: bool = false,
    depth: bool = false,
    stencil: bool = false,
    block_compressed: bool = false,
    is_float: bool = false,
    is_signed: bool = false,
    is_uint: bool = false,
    is_typeless: bool = false,
    _pad: u8 = 0,
};

pub const DxgiFormatInfo = struct {
    dxgi_format: u32,
    vk_format: u32,
    /// Bytes per pixel for uncompressed formats, or bytes per 4x4 block for BC formats.
    bytes_per_element: u8,
    block_width: u8,
    block_height: u8,
    flags: FormatFlags,
    name: []const u8,
};

// Common DXGI_FORMAT enum values
pub const DXGI_FORMAT_UNKNOWN: u32 = 0;
pub const DXGI_FORMAT_R32G32B32A32_TYPELESS: u32 = 1;
pub const DXGI_FORMAT_R32G32B32A32_FLOAT: u32 = 2;
pub const DXGI_FORMAT_R32G32B32A32_UINT: u32 = 3;
pub const DXGI_FORMAT_R32G32B32A32_SINT: u32 = 4;
pub const DXGI_FORMAT_R32G32B32_FLOAT: u32 = 6;
pub const DXGI_FORMAT_R16G16B16A16_TYPELESS: u32 = 9;
pub const DXGI_FORMAT_R16G16B16A16_FLOAT: u32 = 10;
pub const DXGI_FORMAT_R16G16B16A16_UNORM: u32 = 11;
pub const DXGI_FORMAT_R16G16B16A16_UINT: u32 = 12;
pub const DXGI_FORMAT_R32G32_FLOAT: u32 = 16;
pub const DXGI_FORMAT_D32_FLOAT_S8X24_UINT: u32 = 20;
pub const DXGI_FORMAT_R10G10B10A2_UNORM: u32 = 24;
pub const DXGI_FORMAT_R10G10B10A2_UINT: u32 = 25;
pub const DXGI_FORMAT_R11G11B10_FLOAT: u32 = 26;
pub const DXGI_FORMAT_R8G8B8A8_TYPELESS: u32 = 27;
pub const DXGI_FORMAT_R8G8B8A8_UNORM: u32 = 28;
pub const DXGI_FORMAT_R8G8B8A8_UNORM_SRGB: u32 = 29;
pub const DXGI_FORMAT_R8G8B8A8_UINT: u32 = 30;
pub const DXGI_FORMAT_R8G8B8A8_SNORM: u32 = 31;
pub const DXGI_FORMAT_R8G8B8A8_SINT: u32 = 32;
pub const DXGI_FORMAT_R16G16_FLOAT: u32 = 34;
pub const DXGI_FORMAT_R16G16_UNORM: u32 = 35;
pub const DXGI_FORMAT_D32_FLOAT: u32 = 40;
pub const DXGI_FORMAT_R32_FLOAT: u32 = 41;
pub const DXGI_FORMAT_R32_UINT: u32 = 42;
pub const DXGI_FORMAT_R32_SINT: u32 = 43;
pub const DXGI_FORMAT_D24_UNORM_S8_UINT: u32 = 45;
pub const DXGI_FORMAT_R8G8_UNORM: u32 = 49;
pub const DXGI_FORMAT_R16_FLOAT: u32 = 54;
pub const DXGI_FORMAT_D16_UNORM: u32 = 55;
pub const DXGI_FORMAT_R16_UNORM: u32 = 56;
pub const DXGI_FORMAT_R16_UINT: u32 = 57;
pub const DXGI_FORMAT_R8_UNORM: u32 = 61;
pub const DXGI_FORMAT_R8_UINT: u32 = 62;
pub const DXGI_FORMAT_A8_UNORM: u32 = 65;
pub const DXGI_FORMAT_BC1_TYPELESS: u32 = 70;
pub const DXGI_FORMAT_BC1_UNORM: u32 = 71;
pub const DXGI_FORMAT_BC1_UNORM_SRGB: u32 = 72;
pub const DXGI_FORMAT_BC2_TYPELESS: u32 = 73;
pub const DXGI_FORMAT_BC2_UNORM: u32 = 74;
pub const DXGI_FORMAT_BC2_UNORM_SRGB: u32 = 75;
pub const DXGI_FORMAT_BC3_TYPELESS: u32 = 76;
pub const DXGI_FORMAT_BC3_UNORM: u32 = 77;
pub const DXGI_FORMAT_BC3_UNORM_SRGB: u32 = 78;
pub const DXGI_FORMAT_BC4_TYPELESS: u32 = 79;
pub const DXGI_FORMAT_BC4_UNORM: u32 = 80;
pub const DXGI_FORMAT_BC4_SNORM: u32 = 81;
pub const DXGI_FORMAT_BC5_TYPELESS: u32 = 82;
pub const DXGI_FORMAT_BC5_UNORM: u32 = 83;
pub const DXGI_FORMAT_BC5_SNORM: u32 = 84;
pub const DXGI_FORMAT_B5G6R5_UNORM: u32 = 85;
pub const DXGI_FORMAT_B5G5R5A1_UNORM: u32 = 86;
pub const DXGI_FORMAT_B8G8R8A8_UNORM: u32 = 87;
pub const DXGI_FORMAT_B8G8R8X8_UNORM: u32 = 88;
pub const DXGI_FORMAT_B8G8R8A8_TYPELESS: u32 = 90;
pub const DXGI_FORMAT_B8G8R8A8_UNORM_SRGB: u32 = 91;
pub const DXGI_FORMAT_B8G8R8X8_UNORM_SRGB: u32 = 93;
pub const DXGI_FORMAT_BC6H_TYPELESS: u32 = 94;
pub const DXGI_FORMAT_BC6H_UF16: u32 = 95;
pub const DXGI_FORMAT_BC6H_SF16: u32 = 96;
pub const DXGI_FORMAT_BC7_TYPELESS: u32 = 97;
pub const DXGI_FORMAT_BC7_UNORM: u32 = 98;
pub const DXGI_FORMAT_BC7_UNORM_SRGB: u32 = 99;

// Corresponding Vulkan VkFormat constants (from Vulkan 1.3 specification)
pub const VK_FORMAT_UNDEFINED: u32 = 0;
pub const VK_FORMAT_R5G6B5_UNORM_PACK16: u32 = 4;
pub const VK_FORMAT_A1R5G5B5_UNORM_PACK16: u32 = 8;
pub const VK_FORMAT_R8_UNORM: u32 = 9;
pub const VK_FORMAT_R8_UINT: u32 = 13;
pub const VK_FORMAT_R8G8_UNORM: u32 = 16;
pub const VK_FORMAT_R8G8B8A8_UNORM: u32 = 37;
pub const VK_FORMAT_R8G8B8A8_SNORM: u32 = 38;
pub const VK_FORMAT_R8G8B8A8_UINT: u32 = 41;
pub const VK_FORMAT_R8G8B8A8_SINT: u32 = 42;
pub const VK_FORMAT_R8G8B8A8_SRGB: u32 = 43;
pub const VK_FORMAT_B8G8R8A8_UNORM: u32 = 44;
pub const VK_FORMAT_B8G8R8A8_SRGB: u32 = 50;
pub const VK_FORMAT_A2B10G10R10_UNORM_PACK32: u32 = 64;
pub const VK_FORMAT_A2B10G10R10_UINT_PACK32: u32 = 68;
pub const VK_FORMAT_R16_UNORM: u32 = 70;
pub const VK_FORMAT_R16_UINT: u32 = 74;
pub const VK_FORMAT_R16_SFLOAT: u32 = 76;
pub const VK_FORMAT_R16G16_UNORM: u32 = 77;
pub const VK_FORMAT_R16G16_SFLOAT: u32 = 83;
pub const VK_FORMAT_R16G16B16A16_UNORM: u32 = 91;
pub const VK_FORMAT_R16G16B16A16_UINT: u32 = 95;
pub const VK_FORMAT_R16G16B16A16_SFLOAT: u32 = 97;
pub const VK_FORMAT_R32_UINT: u32 = 98;
pub const VK_FORMAT_R32_SINT: u32 = 99;
pub const VK_FORMAT_R32_SFLOAT: u32 = 100;
pub const VK_FORMAT_R32G32_SFLOAT: u32 = 103;
pub const VK_FORMAT_R32G32B32_SFLOAT: u32 = 106;
pub const VK_FORMAT_R32G32B32A32_UINT: u32 = 107;
pub const VK_FORMAT_R32G32B32A32_SINT: u32 = 108;
pub const VK_FORMAT_R32G32B32A32_SFLOAT: u32 = 109;
pub const VK_FORMAT_B10G11R11_UFLOAT_PACK32: u32 = 122;
pub const VK_FORMAT_D16_UNORM: u32 = 124;
pub const VK_FORMAT_D32_SFLOAT: u32 = 126;
pub const VK_FORMAT_D24_UNORM_S8_UINT: u32 = 129;
pub const VK_FORMAT_D32_SFLOAT_S8_UINT: u32 = 130;
pub const VK_FORMAT_BC1_RGBA_UNORM_BLOCK: u32 = 133;
pub const VK_FORMAT_BC1_RGBA_SRGB_BLOCK: u32 = 134;
pub const VK_FORMAT_BC2_UNORM_BLOCK: u32 = 135;
pub const VK_FORMAT_BC2_SRGB_BLOCK: u32 = 136;
pub const VK_FORMAT_BC3_UNORM_BLOCK: u32 = 137;
pub const VK_FORMAT_BC3_SRGB_BLOCK: u32 = 138;
pub const VK_FORMAT_BC4_UNORM_BLOCK: u32 = 139;
pub const VK_FORMAT_BC4_SNORM_BLOCK: u32 = 140;
pub const VK_FORMAT_BC5_UNORM_BLOCK: u32 = 141;
pub const VK_FORMAT_BC5_SNORM_BLOCK: u32 = 142;
pub const VK_FORMAT_BC6H_UFLOAT_BLOCK: u32 = 143;
pub const VK_FORMAT_BC6H_SFLOAT_BLOCK: u32 = 144;
pub const VK_FORMAT_BC7_UNORM_BLOCK: u32 = 145;
pub const VK_FORMAT_BC7_SRGB_BLOCK: u32 = 146;

pub const dxgi_format_table = [_]DxgiFormatInfo{
    .{ .dxgi_format = DXGI_FORMAT_R32G32B32A32_TYPELESS, .vk_format = VK_FORMAT_R32G32B32A32_SFLOAT, .bytes_per_element = 16, .block_width = 1, .block_height = 1, .flags = .{ .is_typeless = true }, .name = "R32G32B32A32_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_R32G32B32A32_FLOAT, .vk_format = VK_FORMAT_R32G32B32A32_SFLOAT, .bytes_per_element = 16, .block_width = 1, .block_height = 1, .flags = .{ .is_float = true }, .name = "R32G32B32A32_FLOAT" },
    .{ .dxgi_format = DXGI_FORMAT_R32G32B32A32_UINT, .vk_format = VK_FORMAT_R32G32B32A32_UINT, .bytes_per_element = 16, .block_width = 1, .block_height = 1, .flags = .{ .is_uint = true }, .name = "R32G32B32A32_UINT" },
    .{ .dxgi_format = DXGI_FORMAT_R32G32B32A32_SINT, .vk_format = VK_FORMAT_R32G32B32A32_SINT, .bytes_per_element = 16, .block_width = 1, .block_height = 1, .flags = .{ .is_signed = true }, .name = "R32G32B32A32_SINT" },
    .{ .dxgi_format = DXGI_FORMAT_R32G32B32_FLOAT, .vk_format = VK_FORMAT_R32G32B32_SFLOAT, .bytes_per_element = 12, .block_width = 1, .block_height = 1, .flags = .{ .is_float = true }, .name = "R32G32B32_FLOAT" },
    .{ .dxgi_format = DXGI_FORMAT_R16G16B16A16_TYPELESS, .vk_format = VK_FORMAT_R16G16B16A16_SFLOAT, .bytes_per_element = 8, .block_width = 1, .block_height = 1, .flags = .{ .is_typeless = true }, .name = "R16G16B16A16_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_R16G16B16A16_FLOAT, .vk_format = VK_FORMAT_R16G16B16A16_SFLOAT, .bytes_per_element = 8, .block_width = 1, .block_height = 1, .flags = .{ .is_float = true }, .name = "R16G16B16A16_FLOAT" },
    .{ .dxgi_format = DXGI_FORMAT_R16G16B16A16_UNORM, .vk_format = VK_FORMAT_R16G16B16A16_UNORM, .bytes_per_element = 8, .block_width = 1, .block_height = 1, .flags = .{}, .name = "R16G16B16A16_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_R16G16B16A16_UINT, .vk_format = VK_FORMAT_R16G16B16A16_UINT, .bytes_per_element = 8, .block_width = 1, .block_height = 1, .flags = .{ .is_uint = true }, .name = "R16G16B16A16_UINT" },
    .{ .dxgi_format = DXGI_FORMAT_R32G32_FLOAT, .vk_format = VK_FORMAT_R32G32_SFLOAT, .bytes_per_element = 8, .block_width = 1, .block_height = 1, .flags = .{ .is_float = true }, .name = "R32G32_FLOAT" },
    .{ .dxgi_format = DXGI_FORMAT_D32_FLOAT_S8X24_UINT, .vk_format = VK_FORMAT_D32_SFLOAT_S8_UINT, .bytes_per_element = 8, .block_width = 1, .block_height = 1, .flags = .{ .depth = true, .stencil = true, .is_float = true }, .name = "D32_FLOAT_S8X24_UINT" },
    .{ .dxgi_format = DXGI_FORMAT_R10G10B10A2_UNORM, .vk_format = VK_FORMAT_A2B10G10R10_UNORM_PACK32, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{}, .name = "R10G10B10A2_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_R10G10B10A2_UINT, .vk_format = VK_FORMAT_A2B10G10R10_UINT_PACK32, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_uint = true }, .name = "R10G10B10A2_UINT" },
    .{ .dxgi_format = DXGI_FORMAT_R11G11B10_FLOAT, .vk_format = VK_FORMAT_B10G11R11_UFLOAT_PACK32, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_float = true }, .name = "R11G11B10_FLOAT" },
    .{ .dxgi_format = DXGI_FORMAT_R8G8B8A8_TYPELESS, .vk_format = VK_FORMAT_R8G8B8A8_UNORM, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_typeless = true }, .name = "R8G8B8A8_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_R8G8B8A8_UNORM, .vk_format = VK_FORMAT_R8G8B8A8_UNORM, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{}, .name = "R8G8B8A8_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_R8G8B8A8_UNORM_SRGB, .vk_format = VK_FORMAT_R8G8B8A8_SRGB, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .srgb = true }, .name = "R8G8B8A8_UNORM_SRGB" },
    .{ .dxgi_format = DXGI_FORMAT_R8G8B8A8_UINT, .vk_format = VK_FORMAT_R8G8B8A8_UINT, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_uint = true }, .name = "R8G8B8A8_UINT" },
    .{ .dxgi_format = DXGI_FORMAT_R8G8B8A8_SNORM, .vk_format = VK_FORMAT_R8G8B8A8_SNORM, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_signed = true }, .name = "R8G8B8A8_SNORM" },
    .{ .dxgi_format = DXGI_FORMAT_R8G8B8A8_SINT, .vk_format = VK_FORMAT_R8G8B8A8_SINT, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_signed = true }, .name = "R8G8B8A8_SINT" },
    .{ .dxgi_format = DXGI_FORMAT_R16G16_FLOAT, .vk_format = VK_FORMAT_R16G16_SFLOAT, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_float = true }, .name = "R16G16_FLOAT" },
    .{ .dxgi_format = DXGI_FORMAT_R16G16_UNORM, .vk_format = VK_FORMAT_R16G16_UNORM, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{}, .name = "R16G16_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_D32_FLOAT, .vk_format = VK_FORMAT_D32_SFLOAT, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .depth = true, .is_float = true }, .name = "D32_FLOAT" },
    .{ .dxgi_format = DXGI_FORMAT_R32_FLOAT, .vk_format = VK_FORMAT_R32_SFLOAT, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_float = true }, .name = "R32_FLOAT" },
    .{ .dxgi_format = DXGI_FORMAT_R32_UINT, .vk_format = VK_FORMAT_R32_UINT, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_uint = true }, .name = "R32_UINT" },
    .{ .dxgi_format = DXGI_FORMAT_R32_SINT, .vk_format = VK_FORMAT_R32_SINT, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_signed = true }, .name = "R32_SINT" },
    .{ .dxgi_format = DXGI_FORMAT_D24_UNORM_S8_UINT, .vk_format = VK_FORMAT_D24_UNORM_S8_UINT, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .depth = true, .stencil = true }, .name = "D24_UNORM_S8_UINT" },
    .{ .dxgi_format = DXGI_FORMAT_R8G8_UNORM, .vk_format = VK_FORMAT_R8G8_UNORM, .bytes_per_element = 2, .block_width = 1, .block_height = 1, .flags = .{}, .name = "R8G8_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_R16_FLOAT, .vk_format = VK_FORMAT_R16_SFLOAT, .bytes_per_element = 2, .block_width = 1, .block_height = 1, .flags = .{ .is_float = true }, .name = "R16_FLOAT" },
    .{ .dxgi_format = DXGI_FORMAT_D16_UNORM, .vk_format = VK_FORMAT_D16_UNORM, .bytes_per_element = 2, .block_width = 1, .block_height = 1, .flags = .{ .depth = true }, .name = "D16_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_R16_UNORM, .vk_format = VK_FORMAT_R16_UNORM, .bytes_per_element = 2, .block_width = 1, .block_height = 1, .flags = .{}, .name = "R16_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_R16_UINT, .vk_format = VK_FORMAT_R16_UINT, .bytes_per_element = 2, .block_width = 1, .block_height = 1, .flags = .{ .is_uint = true }, .name = "R16_UINT" },
    .{ .dxgi_format = DXGI_FORMAT_R8_UNORM, .vk_format = VK_FORMAT_R8_UNORM, .bytes_per_element = 1, .block_width = 1, .block_height = 1, .flags = .{}, .name = "R8_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_R8_UINT, .vk_format = VK_FORMAT_R8_UINT, .bytes_per_element = 1, .block_width = 1, .block_height = 1, .flags = .{ .is_uint = true }, .name = "R8_UINT" },
    .{ .dxgi_format = DXGI_FORMAT_A8_UNORM, .vk_format = VK_FORMAT_R8_UNORM, .bytes_per_element = 1, .block_width = 1, .block_height = 1, .flags = .{}, .name = "A8_UNORM" },
    // Block-compressed BC1..BC7
    .{ .dxgi_format = DXGI_FORMAT_BC1_TYPELESS, .vk_format = VK_FORMAT_BC1_RGBA_UNORM_BLOCK, .bytes_per_element = 8, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_typeless = true }, .name = "BC1_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_BC1_UNORM, .vk_format = VK_FORMAT_BC1_RGBA_UNORM_BLOCK, .bytes_per_element = 8, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true }, .name = "BC1_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_BC1_UNORM_SRGB, .vk_format = VK_FORMAT_BC1_RGBA_SRGB_BLOCK, .bytes_per_element = 8, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .srgb = true }, .name = "BC1_UNORM_SRGB" },
    .{ .dxgi_format = DXGI_FORMAT_BC2_TYPELESS, .vk_format = VK_FORMAT_BC2_UNORM_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_typeless = true }, .name = "BC2_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_BC2_UNORM, .vk_format = VK_FORMAT_BC2_UNORM_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true }, .name = "BC2_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_BC2_UNORM_SRGB, .vk_format = VK_FORMAT_BC2_SRGB_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .srgb = true }, .name = "BC2_UNORM_SRGB" },
    .{ .dxgi_format = DXGI_FORMAT_BC3_TYPELESS, .vk_format = VK_FORMAT_BC3_UNORM_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_typeless = true }, .name = "BC3_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_BC3_UNORM, .vk_format = VK_FORMAT_BC3_UNORM_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true }, .name = "BC3_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_BC3_UNORM_SRGB, .vk_format = VK_FORMAT_BC3_SRGB_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .srgb = true }, .name = "BC3_UNORM_SRGB" },
    .{ .dxgi_format = DXGI_FORMAT_BC4_TYPELESS, .vk_format = VK_FORMAT_BC4_UNORM_BLOCK, .bytes_per_element = 8, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_typeless = true }, .name = "BC4_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_BC4_UNORM, .vk_format = VK_FORMAT_BC4_UNORM_BLOCK, .bytes_per_element = 8, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true }, .name = "BC4_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_BC4_SNORM, .vk_format = VK_FORMAT_BC4_SNORM_BLOCK, .bytes_per_element = 8, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_signed = true }, .name = "BC4_SNORM" },
    .{ .dxgi_format = DXGI_FORMAT_BC5_TYPELESS, .vk_format = VK_FORMAT_BC5_UNORM_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_typeless = true }, .name = "BC5_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_BC5_UNORM, .vk_format = VK_FORMAT_BC5_UNORM_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true }, .name = "BC5_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_BC5_SNORM, .vk_format = VK_FORMAT_BC5_SNORM_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_signed = true }, .name = "BC5_SNORM" },
    .{ .dxgi_format = DXGI_FORMAT_B5G6R5_UNORM, .vk_format = VK_FORMAT_R5G6B5_UNORM_PACK16, .bytes_per_element = 2, .block_width = 1, .block_height = 1, .flags = .{}, .name = "B5G6R5_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_B5G5R5A1_UNORM, .vk_format = VK_FORMAT_A1R5G5B5_UNORM_PACK16, .bytes_per_element = 2, .block_width = 1, .block_height = 1, .flags = .{}, .name = "B5G5R5A1_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_B8G8R8A8_UNORM, .vk_format = VK_FORMAT_B8G8R8A8_UNORM, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{}, .name = "B8G8R8A8_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_B8G8R8X8_UNORM, .vk_format = VK_FORMAT_B8G8R8A8_UNORM, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{}, .name = "B8G8R8X8_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_B8G8R8A8_TYPELESS, .vk_format = VK_FORMAT_B8G8R8A8_UNORM, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .is_typeless = true }, .name = "B8G8R8A8_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_B8G8R8A8_UNORM_SRGB, .vk_format = VK_FORMAT_B8G8R8A8_SRGB, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .srgb = true }, .name = "B8G8R8A8_UNORM_SRGB" },
    .{ .dxgi_format = DXGI_FORMAT_B8G8R8X8_UNORM_SRGB, .vk_format = VK_FORMAT_B8G8R8A8_SRGB, .bytes_per_element = 4, .block_width = 1, .block_height = 1, .flags = .{ .srgb = true }, .name = "B8G8R8X8_UNORM_SRGB" },
    .{ .dxgi_format = DXGI_FORMAT_BC6H_TYPELESS, .vk_format = VK_FORMAT_BC6H_UFLOAT_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_float = true, .is_typeless = true }, .name = "BC6H_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_BC6H_UF16, .vk_format = VK_FORMAT_BC6H_UFLOAT_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_float = true }, .name = "BC6H_UF16" },
    .{ .dxgi_format = DXGI_FORMAT_BC6H_SF16, .vk_format = VK_FORMAT_BC6H_SFLOAT_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_float = true, .is_signed = true }, .name = "BC6H_SF16" },
    .{ .dxgi_format = DXGI_FORMAT_BC7_TYPELESS, .vk_format = VK_FORMAT_BC7_UNORM_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .is_typeless = true }, .name = "BC7_TYPELESS" },
    .{ .dxgi_format = DXGI_FORMAT_BC7_UNORM, .vk_format = VK_FORMAT_BC7_UNORM_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true }, .name = "BC7_UNORM" },
    .{ .dxgi_format = DXGI_FORMAT_BC7_UNORM_SRGB, .vk_format = VK_FORMAT_BC7_SRGB_BLOCK, .bytes_per_element = 16, .block_width = 4, .block_height = 4, .flags = .{ .block_compressed = true, .srgb = true }, .name = "BC7_UNORM_SRGB" },
};

pub fn lookupFormat(dxgi_fmt: u32) ?DxgiFormatInfo {
    for (dxgi_format_table) |entry| {
        if (entry.dxgi_format == dxgi_fmt) return entry;
    }
    return null;
}

pub fn dxgiFormatToVkFormat(dxgi_fmt: u32) u32 {
    if (lookupFormat(dxgi_fmt)) |info| return info.vk_format;
    return VK_FORMAT_UNDEFINED;
}

pub fn dxgiFormatBytesPerPixel(dxgi_fmt: u32) u32 {
    if (lookupFormat(dxgi_fmt)) |info| return info.bytes_per_element;
    return 0;
}

pub fn dxgiComputePitch(dxgi_fmt: u32, width: u32, height: u32) struct { row_pitch: u32, slice_pitch: u32 } {
    const info = lookupFormat(dxgi_fmt) orelse return .{ .row_pitch = 0, .slice_pitch = 0 };
    const bw: u32 = info.block_width;
    const bh: u32 = info.block_height;
    const blocks_x: u32 = @max(1, (width + bw - 1) / bw);
    const blocks_y: u32 = @max(1, (height + bh - 1) / bh);
    const row_pitch = blocks_x * @as(u32, info.bytes_per_element);
    return .{ .row_pitch = row_pitch, .slice_pitch = row_pitch * blocks_y };
}

// ============================================================================
// 3. Shared COM Object Pool & 32-bit Atomic Reference Counting
// ============================================================================

pub const ComObject = extern struct {
    lpVtbl: *const anyopaque,
};

pub const ObjKind = enum(u16) {
    free = 0,
    dxgi_factory,
    dxgi_adapter,
    dxgi_output,
    dxgi_swapchain,
    d3d11_device,
    d3d11_context,
    d3d11_buffer,
    d3d11_texture2d,
    d3d11_view,
    d3d11_shader,
    d3d11_state,
    d3d12_device,
    d3d12_command_queue,
    d3d12_command_allocator,
    d3d12_command_list,
    d3d12_root_signature,
    d3d12_fence,
    d3d12_resource,
    d3d12_pipeline_state,
    d3d12_descriptor_heap,
    d3d10_device,
    d3d9_iface,
    d3d9_device,
    d3d9_resource,
    d3d8_iface,
    d3d8_device,
    ddraw,
    ddraw_surface,
    ddraw_clipper,
    dcomp_device,
    dcomp_target,
    dcomp_visual,
};

pub const GfxComHeader = extern struct {
    lpVtbl: *const anyopaque,
    ref_count: u32,
    kind: u16,
    slot_idx: u16,
    // Generic metadata fields used by all resource/device types
    width: u32,
    height: u32,
    format: u32,
    flags: u32,
    feature_level: u32,
    misc0: u32,
    misc1: u32,
    misc2: u32,
    parent_slot: i32,
    value64_lo: u32,
    value64_hi: u32,
    hwnd: usize,
    extra_ptr: ?*anyopaque,
};

const MAX_GFX_OBJECTS = 256;
var g_pool_lock = SpinLock{};
var g_obj_pool: [MAX_GFX_OBJECTS]GfxComHeader = undefined;
var g_obj_used: [MAX_GFX_OBJECTS]bool = @splat(false);

// Small CPU-accessible backing slab for D3D11/DDraw Map/Lock operations (16 slots x 4096 bytes)
const MAX_DATA_SLOTS = 16;
const DATA_SLOT_BYTES = 4096;
var g_data_slab: [MAX_DATA_SLOTS][DATA_SLOT_BYTES]u8 = undefined;
var g_data_used: [MAX_DATA_SLOTS]bool = @splat(false);

fn allocDataSlot() i32 {
    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    for (0..MAX_DATA_SLOTS) |i| {
        if (!g_data_used[i]) {
            g_data_used[i] = true;
            @memset(&g_data_slab[i], 0);
            return @intCast(i);
        }
    }
    return -1;
}

fn freeDataSlot(idx: i32) void {
    if (idx < 0 or idx >= MAX_DATA_SLOTS) return;
    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    g_data_used[@intCast(idx)] = false;
}

pub fn allocComObject(kind: ObjKind, vtbl: *const anyopaque) ?*GfxComHeader {
    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    for (0..MAX_GFX_OBJECTS) |i| {
        if (!g_obj_used[i]) {
            g_obj_used[i] = true;
            g_obj_pool[i] = .{
                .lpVtbl = vtbl,
                .ref_count = 1,
                .kind = @intFromEnum(kind),
                .slot_idx = @intCast(i),
                .width = 0,
                .height = 0,
                .format = 0,
                .flags = 0,
                .feature_level = 0,
                .misc0 = 0,
                .misc1 = 0,
                .misc2 = 0,
                .parent_slot = -1,
                .value64_lo = 0,
                .value64_hi = 0,
                .hwnd = 0,
                .extra_ptr = null,
            };
            return &g_obj_pool[i];
        }
    }
    return null;
}

pub fn headerFromPtr(ptr: *anyopaque) *GfxComHeader {
    return @ptrCast(@alignCast(ptr));
}

pub fn comQueryInterface(self: *anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    _ = comAddRef(self);
    out.* = self;
    return S_OK;
}

pub fn comAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const hdr = headerFromPtr(self);
    const ref_atom: *std.atomic.Value(u32) = @ptrCast(&hdr.ref_count);
    return ref_atom.fetchAdd(1, .acq_rel) + 1;
}

pub fn comRelease(self: *anyopaque) callconv(win_cc) u32 {
    const hdr = headerFromPtr(self);
    const ref_atom: *std.atomic.Value(u32) = @ptrCast(&hdr.ref_count);
    const prev = ref_atom.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        if (hdr.kind == @intFromEnum(ObjKind.d3d11_buffer) or hdr.kind == @intFromEnum(ObjKind.ddraw_surface)) {
            freeDataSlot(hdr.parent_slot);
        }
        const slot = hdr.slot_idx;
        if (slot < MAX_GFX_OBJECTS) {
            g_pool_lock.lock();
            g_obj_used[slot] = false;
            hdr.kind = 0;
            g_pool_lock.unlock();
        }
        return 0;
    }
    return prev - 1;
}

fn comStubOk(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn comStubVoid(_: *anyopaque) callconv(win_cc) void {}

// ============================================================================
// 4. DXGI Structs & COM Vtables (IDXGIFactory2, IDXGIAdapter2, IDXGIOutput, IDXGISwapChain1)
// ============================================================================

pub const DxgiRational = extern struct {
    Numerator: u32,
    Denominator: u32,
};

pub const DxgiModeDesc = extern struct {
    Width: u32,
    Height: u32,
    RefreshRate: DxgiRational,
    Format: u32,
    ScanlineOrdering: u32,
    Scaling: u32,
};

pub const DxgiSampleDesc = extern struct {
    Count: u32,
    Quality: u32,
};

pub const DxgiSwapChainDesc = extern struct {
    BufferDesc: DxgiModeDesc,
    SampleDesc: DxgiSampleDesc,
    BufferUsage: u32,
    BufferCount: u32,
    OutputWindow: usize,
    Windowed: i32,
    SwapEffect: u32,
    Flags: u32,
};

pub const DxgiSwapChainDesc1 = extern struct {
    Width: u32,
    Height: u32,
    Format: u32,
    Stereo: i32,
    SampleDesc: DxgiSampleDesc,
    BufferUsage: u32,
    BufferCount: u32,
    Scaling: u32,
    SwapEffect: u32,
    AlphaMode: u32,
    Flags: u32,
};

pub const DxgiAdapterDesc1 = extern struct {
    Description: [128]u16,
    VendorId: u32,
    DeviceId: u32,
    SubSysId: u32,
    Revision: u32,
    DedicatedVideoMemory: usize,
    DedicatedSystemMemory: usize,
    SharedSystemMemory: usize,
    AdapterLuidLow: u32,
    AdapterLuidHigh: i32,
    Flags: u32,
};

pub const DxgiAdapterDesc2 = extern struct {
    Description: [128]u16,
    VendorId: u32,
    DeviceId: u32,
    SubSysId: u32,
    Revision: u32,
    DedicatedVideoMemory: usize,
    DedicatedSystemMemory: usize,
    SharedSystemMemory: usize,
    AdapterLuidLow: u32,
    AdapterLuidHigh: i32,
    Flags: u32,
    GraphicsPreemptionGranularity: u32,
    ComputePreemptionGranularity: u32,
};

pub const DxgiOutputDesc = extern struct {
    DeviceName: [32]u16,
    DesktopLeft: i32,
    DesktopTop: i32,
    DesktopRight: i32,
    DesktopBottom: i32,
    AttachedToDesktop: i32,
    Rotation: u32,
    Monitor: usize,
};

pub const IDXGIFactory2Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDXGIObject (3..6)
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    GetParent: *const fn (*anyopaque) callconv(win_cc) i32,
    // IDXGIFactory (7..11)
    EnumAdapters: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    MakeWindowAssociation: *const fn (*anyopaque, usize, u32) callconv(win_cc) i32,
    GetWindowAssociation: *const fn (*anyopaque, *usize) callconv(win_cc) i32,
    CreateSwapChain: *const fn (*anyopaque, ?*anyopaque, ?*const DxgiSwapChainDesc, *?*anyopaque) callconv(win_cc) i32,
    CreateSoftwareAdapter: *const fn (*anyopaque, usize, *?*anyopaque) callconv(win_cc) i32,
    // IDXGIFactory1 (12..13)
    EnumAdapters1: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    IsCurrent: *const fn (*anyopaque) callconv(win_cc) i32,
    // IDXGIFactory2 (14..24)
    IsWindowedStereoEnabled: *const fn (*anyopaque) callconv(win_cc) i32,
    CreateSwapChainForHwnd: *const fn (*anyopaque, ?*anyopaque, usize, ?*const DxgiSwapChainDesc1, ?*const anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateSwapChainForCoreWindow: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, ?*const DxgiSwapChainDesc1, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetSharedResourceAdapterLuid: *const fn (*anyopaque, usize, *u64) callconv(win_cc) i32,
    RegisterStereoStatusWindow: *const fn (*anyopaque) callconv(win_cc) i32,
    RegisterStereoStatusEvent: *const fn (*anyopaque) callconv(win_cc) i32,
    UnregisterStereoStatus: *const fn (*anyopaque) callconv(win_cc) void,
    RegisterOcclusionStatusWindow: *const fn (*anyopaque) callconv(win_cc) i32,
    RegisterOcclusionStatusEvent: *const fn (*anyopaque) callconv(win_cc) i32,
    UnregisterOcclusionStatus: *const fn (*anyopaque) callconv(win_cc) void,
    CreateSwapChainForComposition: *const fn (*anyopaque, ?*anyopaque, ?*const DxgiSwapChainDesc1, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const IDXGIAdapter2Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDXGIObject (3..6)
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    GetParent: *const fn (*anyopaque) callconv(win_cc) i32,
    // IDXGIAdapter (7..9)
    EnumOutputs: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *DxgiAdapterDesc1) callconv(win_cc) i32,
    CheckInterfaceSupport: *const fn (*anyopaque, ?*const anyopaque, ?*i64) callconv(win_cc) i32,
    // IDXGIAdapter1 (10)
    GetDesc1: *const fn (*anyopaque, *DxgiAdapterDesc1) callconv(win_cc) i32,
    // IDXGIAdapter2 (11)
    GetDesc2: *const fn (*anyopaque, *DxgiAdapterDesc2) callconv(win_cc) i32,
};

pub const IDXGIOutputVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    GetParent: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *DxgiOutputDesc) callconv(win_cc) i32,
    GetDisplayModeList: *const fn (*anyopaque, u32, u32, *u32, ?[*]DxgiModeDesc) callconv(win_cc) i32,
    FindClosestMatchingMode: *const fn (*anyopaque, *const DxgiModeDesc, *DxgiModeDesc, ?*anyopaque) callconv(win_cc) i32,
    WaitForVBlank: *const fn (*anyopaque) callconv(win_cc) i32,
    TakeOwnership: *const fn (*anyopaque) callconv(win_cc) i32,
    ReleaseOwnership: *const fn (*anyopaque) callconv(win_cc) void,
    GetGammaControlCapabilities: *const fn (*anyopaque) callconv(win_cc) i32,
    SetGammaControl: *const fn (*anyopaque) callconv(win_cc) i32,
    GetGammaControl: *const fn (*anyopaque) callconv(win_cc) i32,
    SetDisplaySurface: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDisplaySurfaceData: *const fn (*anyopaque) callconv(win_cc) i32,
    GetFrameStatistics: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const IDXGISwapChain1Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    GetParent: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Present: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    GetBuffer: *const fn (*anyopaque, u32, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetFullscreenState: *const fn (*anyopaque, i32, ?*anyopaque) callconv(win_cc) i32,
    GetFullscreenState: *const fn (*anyopaque, ?*i32, ?*?*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *DxgiSwapChainDesc) callconv(win_cc) i32,
    ResizeBuffers: *const fn (*anyopaque, u32, u32, u32, u32, u32) callconv(win_cc) i32,
    ResizeTarget: *const fn (*anyopaque, *const DxgiModeDesc) callconv(win_cc) i32,
    GetContainingOutput: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetFrameStatistics: *const fn (*anyopaque) callconv(win_cc) i32,
    GetLastPresentCount: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    GetDesc1: *const fn (*anyopaque, *DxgiSwapChainDesc1) callconv(win_cc) i32,
    GetFullscreenDesc: *const fn (*anyopaque) callconv(win_cc) i32,
    GetHwnd: *const fn (*anyopaque, *usize) callconv(win_cc) i32,
    GetCoreWindow: *const fn (*anyopaque) callconv(win_cc) i32,
    Present1: *const fn (*anyopaque, u32, u32, ?*const anyopaque) callconv(win_cc) i32,
    IsTemporaryMonoSupported: *const fn (*anyopaque) callconv(win_cc) i32,
    GetRestrictToOutput: *const fn (*anyopaque) callconv(win_cc) i32,
    SetBackgroundColor: *const fn (*anyopaque) callconv(win_cc) i32,
    GetBackgroundColor: *const fn (*anyopaque) callconv(win_cc) i32,
    SetRotation: *const fn (*anyopaque) callconv(win_cc) i32,
    GetRotation: *const fn (*anyopaque) callconv(win_cc) i32,
};

fn outputGetDesc(_: *anyopaque, desc: *DxgiOutputDesc) callconv(win_cc) i32 {
    desc.* = std.mem.zeroes(DxgiOutputDesc);
    _ = utf16.asciiToUtf16Buf("\\\\.\\DISPLAY1", &desc.DeviceName);
    desc.DesktopRight = 1920;
    desc.DesktopBottom = 1080;
    desc.AttachedToDesktop = 1;
    desc.Rotation = 1; // DXGI_MODE_ROTATION_IDENTITY
    desc.Monitor = 0x00010001;
    return S_OK;
}

fn outputGetDisplayModeList(_: *anyopaque, format: u32, _: u32, num_modes: *u32, desc_list: ?[*]DxgiModeDesc) callconv(win_cc) i32 {
    const modes = [_]DxgiModeDesc{
        .{ .Width = 1920, .Height = 1080, .RefreshRate = .{ .Numerator = 60, .Denominator = 1 }, .Format = format, .ScanlineOrdering = 1, .Scaling = 0 },
        .{ .Width = 1280, .Height = 720, .RefreshRate = .{ .Numerator = 60, .Denominator = 1 }, .Format = format, .ScanlineOrdering = 1, .Scaling = 0 },
    };
    if (desc_list == null) {
        num_modes.* = modes.len;
        return S_OK;
    }
    const count: usize = @min(@as(usize, num_modes.*), modes.len);
    for (0..count) |i| desc_list.?[i] = modes[i];
    num_modes.* = @intCast(count);
    return S_OK;
}

fn outputFindClosest(_: *anyopaque, mode_to_match: *const DxgiModeDesc, closest: *DxgiModeDesc, _: ?*anyopaque) callconv(win_cc) i32 {
    closest.* = mode_to_match.*;
    if (closest.Width == 0) closest.Width = 1920;
    if (closest.Height == 0) closest.Height = 1080;
    if (closest.RefreshRate.Denominator == 0) {
        closest.RefreshRate = .{ .Numerator = 60, .Denominator = 1 };
    }
    if (closest.Format == 0) closest.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
    return S_OK;
}

pub const g_dxgi_output_vtbl = IDXGIOutputVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .GetPrivateData = comStubOk,
    .GetParent = comStubOk,
    .GetDesc = outputGetDesc,
    .GetDisplayModeList = outputGetDisplayModeList,
    .FindClosestMatchingMode = outputFindClosest,
    .WaitForVBlank = comStubOk,
    .TakeOwnership = comStubOk,
    .ReleaseOwnership = comStubVoid,
    .GetGammaControlCapabilities = comStubOk,
    .SetGammaControl = comStubOk,
    .GetGammaControl = comStubOk,
    .SetDisplaySurface = comStubOk,
    .GetDisplaySurfaceData = comStubOk,
    .GetFrameStatistics = comStubOk,
};

fn adapterEnumOutputs(_: *anyopaque, idx: u32, out: *?*anyopaque) callconv(win_cc) i32 {
    if (idx != 0) {
        out.* = null;
        return DXGI_ERROR_NOT_FOUND;
    }
    const obj = allocComObject(.dxgi_output, &g_dxgi_output_vtbl) orelse return E_OUTOFMEMORY;
    obj.width = 1920;
    obj.height = 1080;
    out.* = obj;
    return S_OK;
}

fn fillAdapterDesc1(desc: *DxgiAdapterDesc1) void {
    desc.* = std.mem.zeroes(DxgiAdapterDesc1);
    _ = utf16.asciiToUtf16Buf("Vodka Vulkan DXGI Adapter", &desc.Description);
    desc.VendorId = 0x1002;
    desc.DeviceId = 0x744C;
    desc.SubSysId = 0x0E3B1002;
    desc.Revision = 0xC8;
    desc.DedicatedVideoMemory = if (@sizeOf(usize) == 8) 20 * 1024 * 1024 * 1024 else 2 * 1024 * 1024 * 1024;
    desc.DedicatedSystemMemory = 0;
    desc.SharedSystemMemory = if (@sizeOf(usize) == 8) 16 * 1024 * 1024 * 1024 else 1 * 1024 * 1024 * 1024;
    desc.AdapterLuidLow = 1;
    desc.AdapterLuidHigh = 0;
    desc.Flags = 0;
}

fn adapterGetDesc1(_: *anyopaque, desc: *DxgiAdapterDesc1) callconv(win_cc) i32 {
    fillAdapterDesc1(desc);
    return S_OK;
}

fn adapterGetDesc2(_: *anyopaque, desc: *DxgiAdapterDesc2) callconv(win_cc) i32 {
    desc.* = std.mem.zeroes(DxgiAdapterDesc2);
    var d1: DxgiAdapterDesc1 = undefined;
    fillAdapterDesc1(&d1);
    desc.Description = d1.Description;
    desc.VendorId = d1.VendorId;
    desc.DeviceId = d1.DeviceId;
    desc.SubSysId = d1.SubSysId;
    desc.Revision = d1.Revision;
    desc.DedicatedVideoMemory = d1.DedicatedVideoMemory;
    desc.DedicatedSystemMemory = d1.DedicatedSystemMemory;
    desc.SharedSystemMemory = d1.SharedSystemMemory;
    desc.AdapterLuidLow = d1.AdapterLuidLow;
    desc.AdapterLuidHigh = d1.AdapterLuidHigh;
    desc.Flags = d1.Flags;
    desc.GraphicsPreemptionGranularity = 1;
    desc.ComputePreemptionGranularity = 1;
    return S_OK;
}

fn adapterCheckInterfaceSupport(_: *anyopaque, _: ?*const anyopaque, umd_ver: ?*i64) callconv(win_cc) i32 {
    if (umd_ver) |v| v.* = (@as(i64, 31) << 48) | (@as(i64, 0) << 32) | (@as(i64, 15000) << 16) | 1;
    return S_OK;
}

pub const g_dxgi_adapter_vtbl = IDXGIAdapter2Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .GetPrivateData = comStubOk,
    .GetParent = comStubOk,
    .EnumOutputs = adapterEnumOutputs,
    .GetDesc = adapterGetDesc1,
    .CheckInterfaceSupport = adapterCheckInterfaceSupport,
    .GetDesc1 = adapterGetDesc1,
    .GetDesc2 = adapterGetDesc2,
};

fn swapchainGetDevice(self: *anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    if (hdr.extra_ptr) |dev| {
        _ = comAddRef(dev);
        out.* = dev;
        return S_OK;
    }
    out.* = null;
    return E_NOINTERFACE;
}

fn swapchainPresent(self: *anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    hdr.misc1 +%= 1; // present count
    return S_OK;
}

fn swapchainPresent1(self: *anyopaque, sync: u32, flags: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return swapchainPresent(self, sync, flags);
}

fn swapchainGetBuffer(self: *anyopaque, _: u32, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    const tex = createD3D11Texture2DInternal(hdr.width, hdr.height, hdr.format, 1, 1, 0x20) orelse return E_OUTOFMEMORY;
    out.* = tex;
    return S_OK;
}

fn swapchainSetFullscreen(self: *anyopaque, fullscreen: i32, _: ?*anyopaque) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    hdr.misc2 = if (fullscreen != 0) 1 else 0;
    return S_OK;
}

fn swapchainGetFullscreen(self: *anyopaque, p_fs: ?*i32, pp_out: ?*?*anyopaque) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    if (p_fs) |fs| fs.* = @intCast(hdr.misc2);
    if (pp_out) |o| o.* = null;
    return S_OK;
}

fn swapchainGetDesc(self: *anyopaque, desc: *DxgiSwapChainDesc) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    desc.* = std.mem.zeroes(DxgiSwapChainDesc);
    desc.BufferDesc.Width = hdr.width;
    desc.BufferDesc.Height = hdr.height;
    desc.BufferDesc.Format = hdr.format;
    desc.BufferDesc.RefreshRate = .{ .Numerator = 60, .Denominator = 1 };
    desc.SampleDesc = .{ .Count = 1, .Quality = 0 };
    desc.BufferUsage = 0x20;
    desc.BufferCount = if (hdr.misc0 != 0) hdr.misc0 else 2;
    desc.OutputWindow = hdr.hwnd;
    desc.Windowed = if (hdr.misc2 == 0) 1 else 0;
    return S_OK;
}

fn swapchainGetDesc1(self: *anyopaque, desc: *DxgiSwapChainDesc1) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    desc.* = std.mem.zeroes(DxgiSwapChainDesc1);
    desc.Width = hdr.width;
    desc.Height = hdr.height;
    desc.Format = hdr.format;
    desc.SampleDesc = .{ .Count = 1, .Quality = 0 };
    desc.BufferUsage = 0x20;
    desc.BufferCount = if (hdr.misc0 != 0) hdr.misc0 else 2;
    return S_OK;
}

fn swapchainResizeBuffers(self: *anyopaque, count: u32, w: u32, h: u32, fmt: u32, flags: u32) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    if (count != 0) hdr.misc0 = count;
    if (w != 0) hdr.width = w;
    if (h != 0) hdr.height = h;
    if (fmt != 0) hdr.format = fmt;
    hdr.flags = flags;
    return S_OK;
}

fn swapchainResizeTarget(self: *anyopaque, mode: *const DxgiModeDesc) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    if (mode.Width != 0) hdr.width = mode.Width;
    if (mode.Height != 0) hdr.height = mode.Height;
    if (mode.Format != 0) hdr.format = mode.Format;
    return S_OK;
}

fn swapchainGetContainingOutput(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const obj = allocComObject(.dxgi_output, &g_dxgi_output_vtbl) orelse return E_OUTOFMEMORY;
    obj.width = 1920;
    obj.height = 1080;
    out.* = obj;
    return S_OK;
}

fn swapchainGetLastPresentCount(self: *anyopaque, count: *u32) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    count.* = hdr.misc1;
    return S_OK;
}

fn swapchainGetHwnd(self: *anyopaque, hwnd: *usize) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    hwnd.* = hdr.hwnd;
    return S_OK;
}

fn swapchainIsMono(_: *anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub const g_dxgi_swapchain_vtbl = IDXGISwapChain1Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .GetPrivateData = comStubOk,
    .GetParent = comStubOk,
    .GetDevice = swapchainGetDevice,
    .Present = swapchainPresent,
    .GetBuffer = swapchainGetBuffer,
    .SetFullscreenState = swapchainSetFullscreen,
    .GetFullscreenState = swapchainGetFullscreen,
    .GetDesc = swapchainGetDesc,
    .ResizeBuffers = swapchainResizeBuffers,
    .ResizeTarget = swapchainResizeTarget,
    .GetContainingOutput = swapchainGetContainingOutput,
    .GetFrameStatistics = comStubOk,
    .GetLastPresentCount = swapchainGetLastPresentCount,
    .GetDesc1 = swapchainGetDesc1,
    .GetFullscreenDesc = comStubOk,
    .GetHwnd = swapchainGetHwnd,
    .GetCoreWindow = comStubOk,
    .Present1 = swapchainPresent1,
    .IsTemporaryMonoSupported = swapchainIsMono,
    .GetRestrictToOutput = comStubOk,
    .SetBackgroundColor = comStubOk,
    .GetBackgroundColor = comStubOk,
    .SetRotation = comStubOk,
    .GetRotation = comStubOk,
};

pub fn createSwapChainObject(dev: ?*anyopaque, w: u32, h: u32, fmt: u32, buf_count: u32, hwnd: usize) ?*GfxComHeader {
    const sc = allocComObject(.dxgi_swapchain, &g_dxgi_swapchain_vtbl) orelse return null;
    sc.width = if (w != 0) w else 1280;
    sc.height = if (h != 0) h else 720;
    sc.format = if (fmt != 0) fmt else DXGI_FORMAT_R8G8B8A8_UNORM;
    sc.misc0 = if (buf_count != 0) buf_count else 2;
    sc.hwnd = hwnd;
    sc.extra_ptr = dev;
    return sc;
}

fn factoryEnumAdapters1(_: *anyopaque, idx: u32, out: *?*anyopaque) callconv(win_cc) i32 {
    if (idx != 0) {
        out.* = null;
        return DXGI_ERROR_NOT_FOUND;
    }
    const adp = allocComObject(.dxgi_adapter, &g_dxgi_adapter_vtbl) orelse return E_OUTOFMEMORY;
    out.* = adp;
    return S_OK;
}

fn factoryMakeWindowAssoc(self: *anyopaque, hwnd: usize, flags: u32) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    hdr.hwnd = hwnd;
    hdr.flags = flags;
    return S_OK;
}

fn factoryGetWindowAssoc(self: *anyopaque, p_hwnd: *usize) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    p_hwnd.* = hdr.hwnd;
    return S_OK;
}

fn factoryCreateSwapChain(_: *anyopaque, dev: ?*anyopaque, desc: ?*const DxgiSwapChainDesc, out: *?*anyopaque) callconv(win_cc) i32 {
    const d = desc orelse return E_INVALIDARG;
    const sc = createSwapChainObject(dev, d.BufferDesc.Width, d.BufferDesc.Height, d.BufferDesc.Format, d.BufferCount, d.OutputWindow) orelse return E_OUTOFMEMORY;
    out.* = sc;
    return S_OK;
}

fn factoryCreateSwapChainForHwnd(_: *anyopaque, dev: ?*anyopaque, hwnd: usize, desc: ?*const DxgiSwapChainDesc1, _: ?*const anyopaque, _: ?*anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const d = desc orelse return E_INVALIDARG;
    const sc = createSwapChainObject(dev, d.Width, d.Height, d.Format, d.BufferCount, hwnd) orelse return E_OUTOFMEMORY;
    out.* = sc;
    return S_OK;
}

fn factoryCreateSwapChainForCoreWindow(_: *anyopaque, dev: ?*anyopaque, _: ?*anyopaque, desc: ?*const DxgiSwapChainDesc1, _: ?*anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const d = desc orelse return E_INVALIDARG;
    const sc = createSwapChainObject(dev, d.Width, d.Height, d.Format, d.BufferCount, 0) orelse return E_OUTOFMEMORY;
    out.* = sc;
    return S_OK;
}

fn factoryCreateSwapChainForComposition(_: *anyopaque, dev: ?*anyopaque, desc: ?*const DxgiSwapChainDesc1, _: ?*anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const d = desc orelse return E_INVALIDARG;
    const sc = createSwapChainObject(dev, d.Width, d.Height, d.Format, d.BufferCount, 0) orelse return E_OUTOFMEMORY;
    out.* = sc;
    return S_OK;
}

fn factoryCreateSoftwareAdapter(self: *anyopaque, _: usize, out: *?*anyopaque) callconv(win_cc) i32 {
    return factoryEnumAdapters1(self, 0, out);
}

fn factoryIsCurrent(_: *anyopaque) callconv(win_cc) i32 {
    return 1;
}

fn factoryIsStereo(_: *anyopaque) callconv(win_cc) i32 {
    return 0;
}

fn factoryGetSharedLuid(_: *anyopaque, _: usize, luid: *u64) callconv(win_cc) i32 {
    luid.* = 1;
    return S_OK;
}

pub const g_dxgi_factory_vtbl = IDXGIFactory2Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .GetPrivateData = comStubOk,
    .GetParent = comStubOk,
    .EnumAdapters = factoryEnumAdapters1,
    .MakeWindowAssociation = factoryMakeWindowAssoc,
    .GetWindowAssociation = factoryGetWindowAssoc,
    .CreateSwapChain = factoryCreateSwapChain,
    .CreateSoftwareAdapter = factoryCreateSoftwareAdapter,
    .EnumAdapters1 = factoryEnumAdapters1,
    .IsCurrent = factoryIsCurrent,
    .IsWindowedStereoEnabled = factoryIsStereo,
    .CreateSwapChainForHwnd = factoryCreateSwapChainForHwnd,
    .CreateSwapChainForCoreWindow = factoryCreateSwapChainForCoreWindow,
    .GetSharedResourceAdapterLuid = factoryGetSharedLuid,
    .RegisterStereoStatusWindow = comStubOk,
    .RegisterStereoStatusEvent = comStubOk,
    .UnregisterStereoStatus = comStubVoid,
    .RegisterOcclusionStatusWindow = comStubOk,
    .RegisterOcclusionStatusEvent = comStubOk,
    .UnregisterOcclusionStatus = comStubVoid,
    .CreateSwapChainForComposition = factoryCreateSwapChainForComposition,
};

pub fn createDxgiFactoryObject() ?*GfxComHeader {
    return allocComObject(.dxgi_factory, &g_dxgi_factory_vtbl);
}

// ============================================================================
// 5. Direct3D 11 COM Vtables (Device, Context, Buffer, Texture2D)
// ============================================================================

pub const D3D11BufferDesc = extern struct {
    ByteWidth: u32,
    Usage: u32,
    BindFlags: u32,
    CPUAccessFlags: u32,
    MiscFlags: u32,
    StructureByteStride: u32,
};

pub const D3D11SubresourceData = extern struct {
    pSysMem: ?*const anyopaque,
    SysMemPitch: u32,
    SysMemSlicePitch: u32,
};

pub const D3D11MappedSubresource = extern struct {
    pData: ?*anyopaque,
    RowPitch: u32,
    DepthPitch: u32,
};

pub const D3D11Texture2DDesc = extern struct {
    Width: u32,
    Height: u32,
    MipLevels: u32,
    ArraySize: u32,
    Format: u32,
    SampleDesc: DxgiSampleDesc,
    Usage: u32,
    BindFlags: u32,
    CPUAccessFlags: u32,
    MiscFlags: u32,
};

pub const ID3D11BufferVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    GetType: *const fn (*anyopaque, *u32) callconv(win_cc) void,
    SetEvictionPriority: *const fn (*anyopaque, u32) callconv(win_cc) void,
    GetEvictionPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDesc: *const fn (*anyopaque, *D3D11BufferDesc) callconv(win_cc) void,
};

pub const ID3D11Texture2DVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    GetType: *const fn (*anyopaque, *u32) callconv(win_cc) void,
    SetEvictionPriority: *const fn (*anyopaque, u32) callconv(win_cc) void,
    GetEvictionPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDesc: *const fn (*anyopaque, *D3D11Texture2DDesc) callconv(win_cc) void,
};

fn d3d11ChildGetDevice(self: *anyopaque, pp_dev: *?*anyopaque) callconv(win_cc) void {
    const hdr = headerFromPtr(self);
    if (hdr.extra_ptr) |dev| {
        _ = comAddRef(dev);
        pp_dev.* = dev;
    } else {
        pp_dev.* = null;
    }
}

fn d3d11BufGetType(_: *anyopaque, p_type: *u32) callconv(win_cc) void {
    p_type.* = 1; // D3D11_RESOURCE_DIMENSION_BUFFER
}

fn d3d11Tex2DGetType(_: *anyopaque, p_type: *u32) callconv(win_cc) void {
    p_type.* = 3; // D3D11_RESOURCE_DIMENSION_TEXTURE2D
}

fn d3d11SetEviction(_: *anyopaque, _: u32) callconv(win_cc) void {}
fn d3d11GetEviction(_: *anyopaque) callconv(win_cc) u32 {
    return 0x78000000;
}

fn d3d11BufGetDesc(self: *anyopaque, desc: *D3D11BufferDesc) callconv(win_cc) void {
    const hdr = headerFromPtr(self);
    desc.* = .{
        .ByteWidth = hdr.width,
        .Usage = hdr.misc0,
        .BindFlags = hdr.flags,
        .CPUAccessFlags = hdr.misc1,
        .MiscFlags = hdr.misc2,
        .StructureByteStride = hdr.format,
    };
}

fn d3d11Tex2DGetDesc(self: *anyopaque, desc: *D3D11Texture2DDesc) callconv(win_cc) void {
    const hdr = headerFromPtr(self);
    desc.* = .{
        .Width = hdr.width,
        .Height = hdr.height,
        .MipLevels = if (hdr.misc0 != 0) hdr.misc0 else 1,
        .ArraySize = if (hdr.misc1 != 0) hdr.misc1 else 1,
        .Format = hdr.format,
        .SampleDesc = .{ .Count = 1, .Quality = 0 },
        .Usage = 0,
        .BindFlags = hdr.flags,
        .CPUAccessFlags = 0,
        .MiscFlags = hdr.misc2,
    };
}

pub const g_d3d11_buffer_vtbl = ID3D11BufferVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetDevice = d3d11ChildGetDevice,
    .GetPrivateData = comStubOk,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .GetType = d3d11BufGetType,
    .SetEvictionPriority = d3d11SetEviction,
    .GetEvictionPriority = d3d11GetEviction,
    .GetDesc = d3d11BufGetDesc,
};

pub const g_d3d11_tex2d_vtbl = ID3D11Texture2DVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetDevice = d3d11ChildGetDevice,
    .GetPrivateData = comStubOk,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .GetType = d3d11Tex2DGetType,
    .SetEvictionPriority = d3d11SetEviction,
    .GetEvictionPriority = d3d11GetEviction,
    .GetDesc = d3d11Tex2DGetDesc,
};

// Generic child vtable for views/shaders/states
pub const ID3D11ChildVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const g_d3d11_child_vtbl = ID3D11ChildVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetDevice = d3d11ChildGetDevice,
    .GetPrivateData = comStubOk,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
};

fn createD3D11Texture2DInternal(w: u32, h: u32, fmt: u32, mips: u32, arr: u32, bind: u32) ?*GfxComHeader {
    const tex = allocComObject(.d3d11_texture2d, &g_d3d11_tex2d_vtbl) orelse return null;
    tex.width = w;
    tex.height = h;
    tex.format = fmt;
    tex.misc0 = if (mips != 0) mips else 1;
    tex.misc1 = if (arr != 0) arr else 1;
    tex.flags = bind;
    return tex;
}

pub const ID3D11DeviceContextVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    // ID3D11DeviceContext core slots (7..67)
    VSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    PSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    PSSetShader: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    PSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    VSSetShader: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    DrawIndexed: *const fn (*anyopaque, u32, u32, i32) callconv(win_cc) void,
    Draw: *const fn (*anyopaque, u32, u32) callconv(win_cc) void,
    Map: *const fn (*anyopaque, ?*anyopaque, u32, u32, u32, ?*D3D11MappedSubresource) callconv(win_cc) i32,
    Unmap: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
    PSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    IASetInputLayout: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    IASetVertexBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?[*]const u32, ?[*]const u32) callconv(win_cc) void,
    IASetIndexBuffer: *const fn (*anyopaque, ?*anyopaque, u32, u32) callconv(win_cc) void,
    DrawIndexedInstanced: *const fn (*anyopaque, u32, u32, u32, i32, u32) callconv(win_cc) void,
    DrawInstanced: *const fn (*anyopaque, u32, u32, u32, u32) callconv(win_cc) void,
    GSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    GSSetShader: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    IASetPrimitiveTopology: *const fn (*anyopaque, u32) callconv(win_cc) void,
    VSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    VSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    Begin: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    End: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    GetData: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, u32, u32) callconv(win_cc) i32,
    SetPredication: *const fn (*anyopaque, ?*anyopaque, i32) callconv(win_cc) void,
    GSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    GSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    OMSetRenderTargets: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    OMSetRenderTargetsAndUnorderedAccessViews: *const fn (*anyopaque) callconv(win_cc) void,
    OMSetBlendState: *const fn (*anyopaque, ?*anyopaque, ?*const [4]f32, u32) callconv(win_cc) void,
    OMSetDepthStencilState: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
    SOSetTargets: *const fn (*anyopaque) callconv(win_cc) void,
    DrawAuto: *const fn (*anyopaque) callconv(win_cc) void,
    DrawIndexedInstancedIndirect: *const fn (*anyopaque) callconv(win_cc) void,
    DrawInstancedIndirect: *const fn (*anyopaque) callconv(win_cc) void,
    Dispatch: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) void,
    DispatchIndirect: *const fn (*anyopaque) callconv(win_cc) void,
    CopySubresourceRegion: *const fn (*anyopaque) callconv(win_cc) void,
    CopyResource: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    UpdateSubresource: *const fn (*anyopaque, ?*anyopaque, u32, ?*const anyopaque, ?*const anyopaque, u32, u32) callconv(win_cc) void,
    CopyStructureCount: *const fn (*anyopaque) callconv(win_cc) void,
    ClearRenderTargetView: *const fn (*anyopaque, ?*anyopaque, *const [4]f32) callconv(win_cc) void,
    ClearUnorderedAccessViewUint: *const fn (*anyopaque) callconv(win_cc) void,
    ClearUnorderedAccessViewFloat: *const fn (*anyopaque) callconv(win_cc) void,
    ClearDepthStencilView: *const fn (*anyopaque, ?*anyopaque, u32, f32, u8) callconv(win_cc) void,
    GenerateMips: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    SetResourceMinLOD: *const fn (*anyopaque) callconv(win_cc) void,
    GetResourceMinLOD: *const fn (*anyopaque) callconv(win_cc) f32,
    ResolveSubresource: *const fn (*anyopaque) callconv(win_cc) void,
    ExecuteCommandList: *const fn (*anyopaque, ?*anyopaque, i32) callconv(win_cc) void,
    RSSetState: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    RSSetViewports: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) void,
    RSSetScissorRects: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) void,
    ClearState: *const fn (*anyopaque) callconv(win_cc) void,
    Flush: *const fn (*anyopaque) callconv(win_cc) void,
    GetType: *const fn (*anyopaque) callconv(win_cc) u32,
    GetContextFlags: *const fn (*anyopaque) callconv(win_cc) u32,
};

fn ctxSetBind4(_: *anyopaque, _: u32, _: u32, _: ?[*]const ?*anyopaque) callconv(win_cc) void {}
fn ctxSetShader(_: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {}
fn ctxDrawIndexed(self: *anyopaque, _: u32, _: u32, _: i32) callconv(win_cc) void {
    headerFromPtr(self).misc0 +%= 1; // draw counter
}
fn ctxDraw(self: *anyopaque, _: u32, _: u32) callconv(win_cc) void {
    headerFromPtr(self).misc0 +%= 1;
}
fn ctxDrawIndexedInstanced(self: *anyopaque, _: u32, _: u32, _: u32, _: i32, _: u32) callconv(win_cc) void {
    headerFromPtr(self).misc0 +%= 1;
}
fn ctxDrawInstanced(self: *anyopaque, _: u32, _: u32, _: u32, _: u32) callconv(win_cc) void {
    headerFromPtr(self).misc0 +%= 1;
}
fn ctxMap(_: *anyopaque, res_ptr: ?*anyopaque, _: u32, _: u32, _: u32, out_map: ?*D3D11MappedSubresource) callconv(win_cc) i32 {
    const res = res_ptr orelse return E_INVALIDARG;
    const m = out_map orelse return E_INVALIDARG;
    const hdr = headerFromPtr(res);
    if (hdr.parent_slot >= 0 and hdr.parent_slot < MAX_DATA_SLOTS) {
        m.pData = &g_data_slab[@intCast(hdr.parent_slot)];
    } else {
        m.pData = &g_data_slab[0];
    }
    m.RowPitch = hdr.width;
    m.DepthPitch = hdr.width;
    return S_OK;
}
fn ctxUnmap(_: *anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) void {}
fn ctxSetPtr1(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
fn ctxSetVB(_: *anyopaque, _: u32, _: u32, _: ?[*]const ?*anyopaque, _: ?[*]const u32, _: ?[*]const u32) callconv(win_cc) void {}
fn ctxSetIB(_: *anyopaque, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) void {}
fn ctxSetTopology(self: *anyopaque, topo: u32) callconv(win_cc) void {
    headerFromPtr(self).misc1 = topo;
}
fn ctxGetData(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn ctxSetPred(_: *anyopaque, _: ?*anyopaque, _: i32) callconv(win_cc) void {}
fn ctxOMSetRT(_: *anyopaque, _: u32, _: ?[*]const ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
fn ctxOMSetBlend(_: *anyopaque, _: ?*anyopaque, _: ?*const [4]f32, _: u32) callconv(win_cc) void {}
fn ctxOMSetDS(_: *anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) void {}
fn ctxDispatch(self: *anyopaque, _: u32, _: u32, _: u32) callconv(win_cc) void {
    headerFromPtr(self).misc2 +%= 1; // dispatch counter
}
fn ctxCopyResource(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
fn ctxUpdateSubresource(_: *anyopaque, res_ptr: ?*anyopaque, _: u32, _: ?*const anyopaque, src: ?*const anyopaque, row_pitch: u32, _: u32) callconv(win_cc) void {
    const res = res_ptr orelse return;
    const s = src orelse return;
    const hdr = headerFromPtr(res);
    if (hdr.parent_slot >= 0 and hdr.parent_slot < MAX_DATA_SLOTS) {
        const bytes: usize = @min(@as(usize, if (row_pitch != 0) row_pitch else hdr.width), DATA_SLOT_BYTES);
        const src_bytes: [*]const u8 = @ptrCast(s);
        @memcpy(g_data_slab[@intCast(hdr.parent_slot)][0..bytes], src_bytes[0..bytes]);
    }
}
fn ctxClearRTV(_: *anyopaque, _: ?*anyopaque, _: *const [4]f32) callconv(win_cc) void {}
fn ctxClearDSV(_: *anyopaque, _: ?*anyopaque, _: u32, _: f32, _: u8) callconv(win_cc) void {}
fn ctxGetMinLOD(_: *anyopaque) callconv(win_cc) f32 {
    return 0.0;
}
fn ctxExecCmdList(_: *anyopaque, _: ?*anyopaque, _: i32) callconv(win_cc) void {}
fn ctxSetVP(_: *anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
fn ctxGetType(self: *anyopaque) callconv(win_cc) u32 {
    return headerFromPtr(self).flags; // 0 = immediate, 1 = deferred
}
fn ctxGetFlags(_: *anyopaque) callconv(win_cc) u32 {
    return 0;
}

pub const g_d3d11_context_vtbl = ID3D11DeviceContextVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetDevice = d3d11ChildGetDevice,
    .GetPrivateData = comStubOk,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .VSSetConstantBuffers = ctxSetBind4,
    .PSSetShaderResources = ctxSetBind4,
    .PSSetShader = ctxSetShader,
    .PSSetSamplers = ctxSetBind4,
    .VSSetShader = ctxSetShader,
    .DrawIndexed = ctxDrawIndexed,
    .Draw = ctxDraw,
    .Map = ctxMap,
    .Unmap = ctxUnmap,
    .PSSetConstantBuffers = ctxSetBind4,
    .IASetInputLayout = ctxSetPtr1,
    .IASetVertexBuffers = ctxSetVB,
    .IASetIndexBuffer = ctxSetIB,
    .DrawIndexedInstanced = ctxDrawIndexedInstanced,
    .DrawInstanced = ctxDrawInstanced,
    .GSSetConstantBuffers = ctxSetBind4,
    .GSSetShader = ctxSetShader,
    .IASetPrimitiveTopology = ctxSetTopology,
    .VSSetShaderResources = ctxSetBind4,
    .VSSetSamplers = ctxSetBind4,
    .Begin = ctxSetPtr1,
    .End = ctxSetPtr1,
    .GetData = ctxGetData,
    .SetPredication = ctxSetPred,
    .GSSetShaderResources = ctxSetBind4,
    .GSSetSamplers = ctxSetBind4,
    .OMSetRenderTargets = ctxOMSetRT,
    .OMSetRenderTargetsAndUnorderedAccessViews = comStubVoid,
    .OMSetBlendState = ctxOMSetBlend,
    .OMSetDepthStencilState = ctxOMSetDS,
    .SOSetTargets = comStubVoid,
    .DrawAuto = comStubVoid,
    .DrawIndexedInstancedIndirect = comStubVoid,
    .DrawInstancedIndirect = comStubVoid,
    .Dispatch = ctxDispatch,
    .DispatchIndirect = comStubVoid,
    .CopySubresourceRegion = comStubVoid,
    .CopyResource = ctxCopyResource,
    .UpdateSubresource = ctxUpdateSubresource,
    .CopyStructureCount = comStubVoid,
    .ClearRenderTargetView = ctxClearRTV,
    .ClearUnorderedAccessViewUint = comStubVoid,
    .ClearUnorderedAccessViewFloat = comStubVoid,
    .ClearDepthStencilView = ctxClearDSV,
    .GenerateMips = ctxSetPtr1,
    .SetResourceMinLOD = comStubVoid,
    .GetResourceMinLOD = ctxGetMinLOD,
    .ResolveSubresource = comStubVoid,
    .ExecuteCommandList = ctxExecCmdList,
    .RSSetState = ctxSetPtr1,
    .RSSetViewports = ctxSetVP,
    .RSSetScissorRects = ctxSetVP,
    .ClearState = comStubVoid,
    .Flush = comStubVoid,
    .GetType = ctxGetType,
    .GetContextFlags = ctxGetFlags,
};

pub const ID3D11DeviceVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11Device (3..42)
    CreateBuffer: *const fn (*anyopaque, ?*const D3D11BufferDesc, ?*const D3D11SubresourceData, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture1D: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture2D: *const fn (*anyopaque, ?*const D3D11Texture2DDesc, ?*const D3D11SubresourceData, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture3D: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateShaderResourceView: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateUnorderedAccessView: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRenderTargetView: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilView: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateInputLayout: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateVertexShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateGeometryShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateGeometryShaderWithStreamOutput: *const fn (*anyopaque) callconv(win_cc) i32,
    CreatePixelShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateHullShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDomainShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateComputeShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateClassLinkage: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateBlendState: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilState: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRasterizerState: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateSamplerState: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateQuery: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreatePredicate: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateCounter: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDeferredContext: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    OpenSharedResource: *const fn (*anyopaque, usize, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CheckFormatSupport: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    CheckMultisampleQualityLevels: *const fn (*anyopaque, u32, u32, *u32) callconv(win_cc) i32,
    CheckCounterInfo: *const fn (*anyopaque) callconv(win_cc) void,
    CheckCounter: *const fn (*anyopaque) callconv(win_cc) i32,
    CheckFeatureSupport: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    GetFeatureLevel: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCreationFlags: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDeviceRemovedReason: *const fn (*anyopaque) callconv(win_cc) i32,
    GetImmediateContext: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    SetExceptionMode: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetExceptionMode: *const fn (*anyopaque) callconv(win_cc) u32,
};

fn d3d11CreateBuffer(self: *anyopaque, desc_opt: ?*const D3D11BufferDesc, init_data: ?*const D3D11SubresourceData, pp_buf: ?*?*anyopaque) callconv(win_cc) i32 {
    const d = desc_opt orelse return E_INVALIDARG;
    if (d.ByteWidth == 0) return E_INVALIDARG;
    const out = pp_buf orelse return S_FALSE;
    const buf = allocComObject(.d3d11_buffer, &g_d3d11_buffer_vtbl) orelse return E_OUTOFMEMORY;
    buf.width = d.ByteWidth;
    buf.misc0 = d.Usage;
    buf.flags = d.BindFlags;
    buf.misc1 = d.CPUAccessFlags;
    buf.misc2 = d.MiscFlags;
    buf.format = d.StructureByteStride;
    buf.extra_ptr = self;
    const slot = allocDataSlot();
    buf.parent_slot = slot;
    if (slot >= 0) {
        if (init_data) |id| {
            if (id.pSysMem) |mem| {
                const n: usize = @min(@as(usize, d.ByteWidth), DATA_SLOT_BYTES);
                const src: [*]const u8 = @ptrCast(mem);
                @memcpy(g_data_slab[@intCast(slot)][0..n], src[0..n]);
            }
        }
    }
    out.* = buf;
    return S_OK;
}

fn d3d11CreateTexture2D(self: *anyopaque, desc_opt: ?*const D3D11Texture2DDesc, _: ?*const D3D11SubresourceData, pp_tex: ?*?*anyopaque) callconv(win_cc) i32 {
    const d = desc_opt orelse return E_INVALIDARG;
    if (d.Width == 0 or d.Height == 0) return E_INVALIDARG;
    const out = pp_tex orelse return S_FALSE;
    const tex = createD3D11Texture2DInternal(d.Width, d.Height, d.Format, d.MipLevels, d.ArraySize, d.BindFlags) orelse return E_OUTOFMEMORY;
    tex.extra_ptr = self;
    out.* = tex;
    return S_OK;
}

fn d3d11CreateGenericChild3(self: *anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, pp_out: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_out orelse return S_FALSE;
    const obj = allocComObject(.d3d11_view, &g_d3d11_child_vtbl) orelse return E_OUTOFMEMORY;
    obj.extra_ptr = self;
    out.* = obj;
    return S_OK;
}

fn d3d11CreateView(self: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque, pp_out: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_out orelse return S_FALSE;
    const obj = allocComObject(.d3d11_view, &g_d3d11_child_vtbl) orelse return E_OUTOFMEMORY;
    obj.extra_ptr = self;
    out.* = obj;
    return S_OK;
}

fn d3d11CreateInputLayout(self: *anyopaque, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: usize, pp_out: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_out orelse return S_FALSE;
    const obj = allocComObject(.d3d11_state, &g_d3d11_child_vtbl) orelse return E_OUTOFMEMORY;
    obj.extra_ptr = self;
    out.* = obj;
    return S_OK;
}

fn d3d11CreateShader(self: *anyopaque, bytecode: ?*const anyopaque, len: usize, _: ?*anyopaque, pp_out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (bytecode == null or len == 0) return E_INVALIDARG;
    const out = pp_out orelse return S_FALSE;
    const obj = allocComObject(.d3d11_shader, &g_d3d11_child_vtbl) orelse return E_OUTOFMEMORY;
    obj.width = @intCast(@min(len, std.math.maxInt(u32)));
    obj.extra_ptr = self;
    out.* = obj;
    return S_OK;
}

fn d3d11CreateState2(self: *anyopaque, _: ?*const anyopaque, pp_out: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_out orelse return S_FALSE;
    const obj = allocComObject(.d3d11_state, &g_d3d11_child_vtbl) orelse return E_OUTOFMEMORY;
    obj.extra_ptr = self;
    out.* = obj;
    return S_OK;
}

fn d3d11CreateClassLinkage(self: *anyopaque, pp_out: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_out orelse return S_FALSE;
    const obj = allocComObject(.d3d11_state, &g_d3d11_child_vtbl) orelse return E_OUTOFMEMORY;
    obj.extra_ptr = self;
    out.* = obj;
    return S_OK;
}

fn d3d11CreateDeferredContext(self: *anyopaque, _: u32, pp_ctx: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_ctx orelse return S_FALSE;
    const ctx = allocComObject(.d3d11_context, &g_d3d11_context_vtbl) orelse return E_OUTOFMEMORY;
    ctx.flags = 1; // D3D11_DEVICE_CONTEXT_DEFERRED
    ctx.extra_ptr = self;
    out.* = ctx;
    return S_OK;
}

fn d3d11OpenSharedResource(self: *anyopaque, _: usize, _: ?*const anyopaque, pp_out: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_out orelse return E_INVALIDARG;
    const tex = createD3D11Texture2DInternal(256, 256, DXGI_FORMAT_R8G8B8A8_UNORM, 1, 1, 0x28) orelse return E_OUTOFMEMORY;
    tex.extra_ptr = self;
    out.* = tex;
    return S_OK;
}

fn d3d11CheckFormatSupport(_: *anyopaque, fmt: u32, p_sup: *u32) callconv(win_cc) i32 {
    if (lookupFormat(fmt)) |info| {
        var bits: u32 = 0x00000001 | 0x00000010 | 0x00000020 | 0x00000200 | 0x00001000; // BUFFER | TEX2D | TEX3D | SHADER_SAMPLE | MIP
        if (info.flags.depth or info.flags.stencil) {
            bits |= 0x00010000; // DEPTH_STENCIL
        } else if (!info.flags.block_compressed) {
            bits |= 0x00004000 | 0x00008000 | 0x00080000; // RENDER_TARGET | BLENDABLE | DISPLAY
        }
        p_sup.* = bits;
        return S_OK;
    }
    p_sup.* = 0;
    return E_FAIL;
}

fn d3d11CheckMSAA(_: *anyopaque, fmt: u32, sample_count: u32, p_qual: *u32) callconv(win_cc) i32 {
    if (lookupFormat(fmt) != null and (sample_count == 1 or sample_count == 2 or sample_count == 4 or sample_count == 8)) {
        p_qual.* = 1;
        return S_OK;
    }
    p_qual.* = 0;
    return S_OK;
}

fn d3d11CheckFeatureSupport(_: *anyopaque, _: u32, data: ?*anyopaque, size: u32) callconv(win_cc) i32 {
    if (data) |d| {
        const bytes: [*]u8 = @ptrCast(d);
        @memset(bytes[0..size], 0);
    }
    return S_OK;
}

fn d3d11GetFeatureLevel(self: *anyopaque) callconv(win_cc) u32 {
    return headerFromPtr(self).feature_level;
}

fn d3d11GetCreationFlags(self: *anyopaque) callconv(win_cc) u32 {
    return headerFromPtr(self).flags;
}

fn d3d11GetImmediateContext(self: *anyopaque, pp_ctx: *?*anyopaque) callconv(win_cc) void {
    const hdr = headerFromPtr(self);
    if (hdr.extra_ptr) |ctx| {
        _ = comAddRef(ctx);
        pp_ctx.* = ctx;
    } else {
        pp_ctx.* = null;
    }
}

fn d3d11SetExceptionMode(self: *anyopaque, flags: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc2 = flags;
    return S_OK;
}

fn d3d11GetExceptionMode(self: *anyopaque) callconv(win_cc) u32 {
    return headerFromPtr(self).misc2;
}

pub const g_d3d11_device_vtbl = ID3D11DeviceVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .CreateBuffer = d3d11CreateBuffer,
    .CreateTexture1D = d3d11CreateGenericChild3,
    .CreateTexture2D = d3d11CreateTexture2D,
    .CreateTexture3D = d3d11CreateGenericChild3,
    .CreateShaderResourceView = d3d11CreateView,
    .CreateUnorderedAccessView = d3d11CreateView,
    .CreateRenderTargetView = d3d11CreateView,
    .CreateDepthStencilView = d3d11CreateView,
    .CreateInputLayout = d3d11CreateInputLayout,
    .CreateVertexShader = d3d11CreateShader,
    .CreateGeometryShader = d3d11CreateShader,
    .CreateGeometryShaderWithStreamOutput = comStubOk,
    .CreatePixelShader = d3d11CreateShader,
    .CreateHullShader = d3d11CreateShader,
    .CreateDomainShader = d3d11CreateShader,
    .CreateComputeShader = d3d11CreateShader,
    .CreateClassLinkage = d3d11CreateClassLinkage,
    .CreateBlendState = d3d11CreateState2,
    .CreateDepthStencilState = d3d11CreateState2,
    .CreateRasterizerState = d3d11CreateState2,
    .CreateSamplerState = d3d11CreateState2,
    .CreateQuery = d3d11CreateState2,
    .CreatePredicate = d3d11CreateState2,
    .CreateCounter = d3d11CreateState2,
    .CreateDeferredContext = d3d11CreateDeferredContext,
    .OpenSharedResource = d3d11OpenSharedResource,
    .CheckFormatSupport = d3d11CheckFormatSupport,
    .CheckMultisampleQualityLevels = d3d11CheckMSAA,
    .CheckCounterInfo = comStubVoid,
    .CheckCounter = comStubOk,
    .CheckFeatureSupport = d3d11CheckFeatureSupport,
    .GetPrivateData = comStubOk,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .GetFeatureLevel = d3d11GetFeatureLevel,
    .GetCreationFlags = d3d11GetCreationFlags,
    .GetDeviceRemovedReason = comStubOk,
    .GetImmediateContext = d3d11GetImmediateContext,
    .SetExceptionMode = d3d11SetExceptionMode,
    .GetExceptionMode = d3d11GetExceptionMode,
};

pub fn createD3D11DeviceAndContext(flags: u32, requested_fl: u32) ?struct { dev: *GfxComHeader, ctx: *GfxComHeader } {
    const dev = allocComObject(.d3d11_device, &g_d3d11_device_vtbl) orelse return null;
    const ctx = allocComObject(.d3d11_context, &g_d3d11_context_vtbl) orelse {
        _ = comRelease(dev);
        return null;
    };
    dev.flags = flags;
    dev.feature_level = if (requested_fl != 0) requested_fl else D3D_FEATURE_LEVEL_11_1;
    dev.extra_ptr = ctx;
    ctx.extra_ptr = dev;
    ctx.flags = 0; // immediate
    return .{ .dev = dev, .ctx = ctx };
}

// ============================================================================
// 6. Direct3D 12 COM Vtables (Device, CommandQueue, GraphicsCommandList, RootSignature, Fence)
// ============================================================================

pub const D3D12CommandQueueDesc = extern struct {
    Type: u32,
    Priority: i32,
    Flags: u32,
    NodeMask: u32,
};

pub const ID3D12FenceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetCompletedValue: *const fn (*anyopaque) callconv(win_cc) u64,
    SetEventOnCompletion: *const fn (*anyopaque, u64, usize) callconv(win_cc) i32,
    Signal: *const fn (*anyopaque, u64) callconv(win_cc) i32,
};

pub const ID3D12RootSignatureVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const ID3D12CommandQueueVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    UpdateTileMappings: *const fn (*anyopaque) callconv(win_cc) void,
    CopyTileMappings: *const fn (*anyopaque) callconv(win_cc) void,
    ExecuteCommandLists: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    SetMarker: *const fn (*anyopaque, u32, ?*const anyopaque, u32) callconv(win_cc) void,
    BeginEvent: *const fn (*anyopaque, u32, ?*const anyopaque, u32) callconv(win_cc) void,
    EndEvent: *const fn (*anyopaque) callconv(win_cc) void,
    Signal: *const fn (*anyopaque, ?*anyopaque, u64) callconv(win_cc) i32,
    Wait: *const fn (*anyopaque, ?*anyopaque, u64) callconv(win_cc) i32,
    GetTimestampFrequency: *const fn (*anyopaque, *u64) callconv(win_cc) i32,
    GetClockCalibration: *const fn (*anyopaque, *u64, *u64) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *D3D12CommandQueueDesc) callconv(win_cc) *D3D12CommandQueueDesc,
};

pub const ID3D12GraphicsCommandListVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetType: *const fn (*anyopaque) callconv(win_cc) u32,
    Close: *const fn (*anyopaque) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    ClearState: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    DrawInstanced: *const fn (*anyopaque, u32, u32, u32, u32) callconv(win_cc) void,
    DrawIndexedInstanced: *const fn (*anyopaque, u32, u32, u32, i32, u32) callconv(win_cc) void,
    Dispatch: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) void,
    CopyBufferRegion: *const fn (*anyopaque) callconv(win_cc) void,
    CopyTextureRegion: *const fn (*anyopaque) callconv(win_cc) void,
    CopyResource: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    CopyTiles: *const fn (*anyopaque) callconv(win_cc) void,
    ResolveSubresource: *const fn (*anyopaque) callconv(win_cc) void,
    IASetPrimitiveTopology: *const fn (*anyopaque, u32) callconv(win_cc) void,
    RSSetViewports: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) void,
    RSSetScissorRects: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) void,
    OMSetBlendFactor: *const fn (*anyopaque, ?*const [4]f32) callconv(win_cc) void,
    OMSetStencilRef: *const fn (*anyopaque, u32) callconv(win_cc) void,
    SetPipelineState: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    ResourceBarrier: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) void,
    ExecuteBundle: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    SetDescriptorHeaps: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) void,
    SetComputeRootSignature: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    SetGraphicsRootSignature: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    ClearRenderTargetView: *const fn (*anyopaque) callconv(win_cc) void,
    ClearDepthStencilView: *const fn (*anyopaque) callconv(win_cc) void,
};

pub const ID3D12DeviceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetNodeCount: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateCommandQueue: *const fn (*anyopaque, ?*const D3D12CommandQueueDesc, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateCommandAllocator: *const fn (*anyopaque, u32, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateGraphicsPipelineState: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateComputePipelineState: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateCommandList: *const fn (*anyopaque, u32, u32, ?*anyopaque, ?*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CheckFeatureSupport: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    CreateDescriptorHeap: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDescriptorHandleIncrementSize: *const fn (*anyopaque, u32) callconv(win_cc) u32,
    CreateRootSignature: *const fn (*anyopaque, u32, ?*const anyopaque, usize, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateConstantBufferView: *const fn (*anyopaque) callconv(win_cc) void,
    CreateShaderResourceView: *const fn (*anyopaque) callconv(win_cc) void,
    CreateUnorderedAccessView: *const fn (*anyopaque) callconv(win_cc) void,
    CreateRenderTargetView: *const fn (*anyopaque) callconv(win_cc) void,
    CreateDepthStencilView: *const fn (*anyopaque) callconv(win_cc) void,
    CreateSampler: *const fn (*anyopaque) callconv(win_cc) void,
    CopyDescriptors: *const fn (*anyopaque) callconv(win_cc) void,
    CopyDescriptorsSimple: *const fn (*anyopaque) callconv(win_cc) void,
    CreateCommittedResource: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque, u32, ?*const anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateFence: *const fn (*anyopaque, u64, u32, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDeviceRemovedReason: *const fn (*anyopaque) callconv(win_cc) i32,
    GetAdapterLuid: *const fn (*anyopaque, *u64) callconv(win_cc) *u64,
};

fn d3d12SetName(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return S_OK;
}

fn d3d12ChildGetDevice(self: *anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    if (hdr.extra_ptr) |dev| {
        _ = comAddRef(dev);
        out.* = dev;
        return S_OK;
    }
    out.* = null;
    return E_NOINTERFACE;
}

fn d3d12FenceGetCompletedValue(self: *anyopaque) callconv(win_cc) u64 {
    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    const hdr = headerFromPtr(self);
    return (@as(u64, hdr.value64_hi) << 32) | @as(u64, hdr.value64_lo);
}

fn d3d12FenceSetEvent(_: *anyopaque, _: u64, _: usize) callconv(win_cc) i32 {
    return S_OK;
}

fn d3d12FenceSignal(self: *anyopaque, value: u64) callconv(win_cc) i32 {
    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    const hdr = headerFromPtr(self);
    hdr.value64_lo = @truncate(value);
    hdr.value64_hi = @truncate(value >> 32);
    return S_OK;
}

pub const g_d3d12_fence_vtbl = ID3D12FenceVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetPrivateData = comStubOk,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .SetName = d3d12SetName,
    .GetDevice = d3d12ChildGetDevice,
    .GetCompletedValue = d3d12FenceGetCompletedValue,
    .SetEventOnCompletion = d3d12FenceSetEvent,
    .Signal = d3d12FenceSignal,
};

pub const g_d3d12_rootsig_vtbl = ID3D12RootSignatureVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetPrivateData = comStubOk,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .SetName = d3d12SetName,
    .GetDevice = d3d12ChildGetDevice,
};

fn d3d12QueueExec(self: *anyopaque, num: u32, _: ?[*]const ?*anyopaque) callconv(win_cc) void {
    headerFromPtr(self).misc1 +%= num;
}

fn d3d12QueueMarker(_: *anyopaque, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) void {}

fn d3d12QueueSignal(_: *anyopaque, fence_opt: ?*anyopaque, val: u64) callconv(win_cc) i32 {
    if (fence_opt) |f| return d3d12FenceSignal(f, val);
    return E_INVALIDARG;
}

fn d3d12QueueWait(_: *anyopaque, _: ?*anyopaque, _: u64) callconv(win_cc) i32 {
    return S_OK;
}

fn d3d12QueueTimestamp(_: *anyopaque, p_freq: *u64) callconv(win_cc) i32 {
    p_freq.* = 1_000_000_000;
    return S_OK;
}

fn d3d12QueueClock(_: *anyopaque, p_gpu: *u64, p_cpu: *u64) callconv(win_cc) i32 {
    p_gpu.* = 1;
    p_cpu.* = 1;
    return S_OK;
}

fn d3d12QueueGetDesc(self: *anyopaque, out: *D3D12CommandQueueDesc) callconv(win_cc) *D3D12CommandQueueDesc {
    const hdr = headerFromPtr(self);
    out.* = .{ .Type = hdr.misc0, .Priority = 0, .Flags = hdr.flags, .NodeMask = 1 };
    return out;
}

pub const g_d3d12_queue_vtbl = ID3D12CommandQueueVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetPrivateData = comStubOk,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .SetName = d3d12SetName,
    .GetDevice = d3d12ChildGetDevice,
    .UpdateTileMappings = comStubVoid,
    .CopyTileMappings = comStubVoid,
    .ExecuteCommandLists = d3d12QueueExec,
    .SetMarker = d3d12QueueMarker,
    .BeginEvent = d3d12QueueMarker,
    .EndEvent = comStubVoid,
    .Signal = d3d12QueueSignal,
    .Wait = d3d12QueueWait,
    .GetTimestampFrequency = d3d12QueueTimestamp,
    .GetClockCalibration = d3d12QueueClock,
    .GetDesc = d3d12QueueGetDesc,
};

fn d3d12CmdListGetType(self: *anyopaque) callconv(win_cc) u32 {
    return headerFromPtr(self).misc0;
}

fn d3d12CmdListClose(self: *anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).flags = 1; // closed
    return S_OK;
}

fn d3d12CmdListReset(self: *anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).flags = 0; // recording
    return S_OK;
}

fn d3d12CmdListSetBlend(_: *anyopaque, _: ?*const [4]f32) callconv(win_cc) void {}
fn d3d12CmdListSetU32(_: *anyopaque, _: u32) callconv(win_cc) void {}

pub const g_d3d12_cmdlist_vtbl = ID3D12GraphicsCommandListVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetPrivateData = comStubOk,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .SetName = d3d12SetName,
    .GetDevice = d3d12ChildGetDevice,
    .GetType = d3d12CmdListGetType,
    .Close = d3d12CmdListClose,
    .Reset = d3d12CmdListReset,
    .ClearState = ctxSetPtr1,
    .DrawInstanced = ctxDrawInstanced,
    .DrawIndexedInstanced = ctxDrawIndexedInstanced,
    .Dispatch = ctxDispatch,
    .CopyBufferRegion = comStubVoid,
    .CopyTextureRegion = comStubVoid,
    .CopyResource = ctxCopyResource,
    .CopyTiles = comStubVoid,
    .ResolveSubresource = comStubVoid,
    .IASetPrimitiveTopology = ctxSetTopology,
    .RSSetViewports = ctxSetVP,
    .RSSetScissorRects = ctxSetVP,
    .OMSetBlendFactor = d3d12CmdListSetBlend,
    .OMSetStencilRef = d3d12CmdListSetU32,
    .SetPipelineState = ctxSetPtr1,
    .ResourceBarrier = ctxSetVP,
    .ExecuteBundle = ctxSetPtr1,
    .SetDescriptorHeaps = ctxSetVP,
    .SetComputeRootSignature = ctxSetPtr1,
    .SetGraphicsRootSignature = ctxSetPtr1,
    .ClearRenderTargetView = comStubVoid,
    .ClearDepthStencilView = comStubVoid,
};

fn d3d12GetNodeCount(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

fn d3d12CreateCommandQueue(self: *anyopaque, desc_opt: ?*const D3D12CommandQueueDesc, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const q = allocComObject(.d3d12_command_queue, &g_d3d12_queue_vtbl) orelse return E_OUTOFMEMORY;
    q.extra_ptr = self;
    if (desc_opt) |d| {
        q.misc0 = d.Type;
        q.flags = d.Flags;
    }
    out.* = q;
    return S_OK;
}

fn d3d12CreateCommandAllocator(self: *anyopaque, list_type: u32, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const a = allocComObject(.d3d12_command_allocator, &g_d3d12_rootsig_vtbl) orelse return E_OUTOFMEMORY;
    a.extra_ptr = self;
    a.misc0 = list_type;
    out.* = a;
    return S_OK;
}

fn d3d12CreatePSO(self: *anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const p = allocComObject(.d3d12_pipeline_state, &g_d3d12_rootsig_vtbl) orelse return E_OUTOFMEMORY;
    p.extra_ptr = self;
    out.* = p;
    return S_OK;
}

fn d3d12CreateCommandList(self: *anyopaque, _: u32, list_type: u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const cl = allocComObject(.d3d12_command_list, &g_d3d12_cmdlist_vtbl) orelse return E_OUTOFMEMORY;
    cl.extra_ptr = self;
    cl.misc0 = list_type;
    out.* = cl;
    return S_OK;
}

fn d3d12CreateDescriptorHeap(self: *anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const h = allocComObject(.d3d12_descriptor_heap, &g_d3d12_rootsig_vtbl) orelse return E_OUTOFMEMORY;
    h.extra_ptr = self;
    out.* = h;
    return S_OK;
}

fn d3d12GetDescriptorInc(_: *anyopaque, _: u32) callconv(win_cc) u32 {
    return 32;
}

fn d3d12CreateRootSignature(self: *anyopaque, _: u32, blob: ?*const anyopaque, len: usize, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    if (blob == null or len == 0) return E_INVALIDARG;
    const rs = allocComObject(.d3d12_root_signature, &g_d3d12_rootsig_vtbl) orelse return E_OUTOFMEMORY;
    rs.extra_ptr = self;
    rs.width = @intCast(@min(len, std.math.maxInt(u32)));
    out.* = rs;
    return S_OK;
}

fn d3d12CreateCommittedResource(self: *anyopaque, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const r = allocComObject(.d3d12_resource, &g_d3d12_rootsig_vtbl) orelse return E_OUTOFMEMORY;
    r.extra_ptr = self;
    out.* = r;
    return S_OK;
}

fn d3d12CreateFence(self: *anyopaque, initial: u64, flags: u32, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const f = allocComObject(.d3d12_fence, &g_d3d12_fence_vtbl) orelse return E_OUTOFMEMORY;
    f.extra_ptr = self;
    f.flags = flags;
    f.value64_lo = @truncate(initial);
    f.value64_hi = @truncate(initial >> 32);
    out.* = f;
    return S_OK;
}

fn d3d12GetAdapterLuid(_: *anyopaque, out: *u64) callconv(win_cc) *u64 {
    out.* = 1;
    return out;
}

pub const g_d3d12_device_vtbl = ID3D12DeviceVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetPrivateData = comStubOk,
    .SetPrivateData = comStubOk,
    .SetPrivateDataInterface = comStubOk,
    .SetName = d3d12SetName,
    .GetNodeCount = d3d12GetNodeCount,
    .CreateCommandQueue = d3d12CreateCommandQueue,
    .CreateCommandAllocator = d3d12CreateCommandAllocator,
    .CreateGraphicsPipelineState = d3d12CreatePSO,
    .CreateComputePipelineState = d3d12CreatePSO,
    .CreateCommandList = d3d12CreateCommandList,
    .CheckFeatureSupport = d3d11CheckFeatureSupport,
    .CreateDescriptorHeap = d3d12CreateDescriptorHeap,
    .GetDescriptorHandleIncrementSize = d3d12GetDescriptorInc,
    .CreateRootSignature = d3d12CreateRootSignature,
    .CreateConstantBufferView = comStubVoid,
    .CreateShaderResourceView = comStubVoid,
    .CreateUnorderedAccessView = comStubVoid,
    .CreateRenderTargetView = comStubVoid,
    .CreateDepthStencilView = comStubVoid,
    .CreateSampler = comStubVoid,
    .CopyDescriptors = comStubVoid,
    .CopyDescriptorsSimple = comStubVoid,
    .CreateCommittedResource = d3d12CreateCommittedResource,
    .CreateFence = d3d12CreateFence,
    .GetDeviceRemovedReason = comStubOk,
    .GetAdapterLuid = d3d12GetAdapterLuid,
};

pub fn createD3D12DeviceObject(min_fl: u32) ?*GfxComHeader {
    const dev = allocComObject(.d3d12_device, &g_d3d12_device_vtbl) orelse return null;
    dev.feature_level = if (min_fl != 0) min_fl else D3D_FEATURE_LEVEL_12_1;
    return dev;
}

// ============================================================================
// 7. Direct3D 10.1 COM Vtable (ID3D10Device1)
// ============================================================================

pub const ID3D10Device1Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    VSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    PSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    PSSetShader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    PSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    VSSetShader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    DrawIndexed: *const fn (*anyopaque, u32, u32, i32) callconv(win_cc) void,
    Draw: *const fn (*anyopaque, u32, u32) callconv(win_cc) void,
    ClearRenderTargetView: *const fn (*anyopaque, ?*anyopaque, *const [4]f32) callconv(win_cc) void,
    ClearDepthStencilView: *const fn (*anyopaque, ?*anyopaque, u32, f32, u8) callconv(win_cc) void,
    ClearState: *const fn (*anyopaque) callconv(win_cc) void,
    Flush: *const fn (*anyopaque) callconv(win_cc) void,
    CreateBuffer: *const fn (*anyopaque, ?*const D3D11BufferDesc, ?*const D3D11SubresourceData, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture2D: *const fn (*anyopaque, ?*const D3D11Texture2DDesc, ?*const D3D11SubresourceData, ?*?*anyopaque) callconv(win_cc) i32,
    CreateShaderResourceView: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRenderTargetView: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilView: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CheckFormatSupport: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    GetCreationFlags: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDeviceRemovedReason: *const fn (*anyopaque) callconv(win_cc) i32,
    CreateShaderResourceView1: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateBlendState1: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetFeatureLevel: *const fn (*anyopaque) callconv(win_cc) u32,
};

pub const g_d3d10_device_vtbl = ID3D10Device1Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .VSSetConstantBuffers = ctxSetBind4,
    .PSSetShaderResources = ctxSetBind4,
    .PSSetShader = ctxSetPtr1,
    .PSSetSamplers = ctxSetBind4,
    .VSSetShader = ctxSetPtr1,
    .DrawIndexed = ctxDrawIndexed,
    .Draw = ctxDraw,
    .ClearRenderTargetView = ctxClearRTV,
    .ClearDepthStencilView = ctxClearDSV,
    .ClearState = comStubVoid,
    .Flush = comStubVoid,
    .CreateBuffer = d3d11CreateBuffer,
    .CreateTexture2D = d3d11CreateTexture2D,
    .CreateShaderResourceView = d3d11CreateView,
    .CreateRenderTargetView = d3d11CreateView,
    .CreateDepthStencilView = d3d11CreateView,
    .CheckFormatSupport = d3d11CheckFormatSupport,
    .GetCreationFlags = d3d11GetCreationFlags,
    .GetDeviceRemovedReason = comStubOk,
    .CreateShaderResourceView1 = d3d11CreateView,
    .CreateBlendState1 = d3d11CreateState2,
    .GetFeatureLevel = d3d11GetFeatureLevel,
};

pub fn createD3D10DeviceObject(flags: u32, fl: u32) ?*GfxComHeader {
    const dev = allocComObject(.d3d10_device, &g_d3d10_device_vtbl) orelse return null;
    dev.flags = flags;
    dev.feature_level = if (fl != 0) fl else D3D_FEATURE_LEVEL_10_1;
    return dev;
}

// ============================================================================
// 8. Direct3D 9Ex & Direct3D 8 COM Vtables
// ============================================================================

pub const D3DAdapterIdentifier9 = extern struct {
    Driver: [512]u8,
    Description: [512]u8,
    DeviceName: [32]u8,
    DriverVersionLow: u32,
    DriverVersionHigh: u32,
    VendorId: u32,
    DeviceId: u32,
    SubSysId: u32,
    Revision: u32,
    DeviceIdentifier: abi.Guid,
    WHQLLevel: u32,
};

pub const D3DDisplayMode = extern struct {
    Width: u32,
    Height: u32,
    RefreshRate: u32,
    Format: u32,
};

pub const D3DCaps9 = extern struct {
    DeviceType: u32,
    AdapterOrdinal: u32,
    Caps: u32,
    Caps2: u32,
    Caps3: u32,
    PresentationIntervals: u32,
    CursorCaps: u32,
    DevCaps: u32,
    PrimitiveMiscCaps: u32,
    RasterCaps: u32,
    ZCmpCaps: u32,
    SrcBlendCaps: u32,
    DestBlendCaps: u32,
    AlphaCmpCaps: u32,
    ShadeCaps: u32,
    TextureCaps: u32,
    TextureFilterCaps: u32,
    CubeTextureFilterCaps: u32,
    VolumeTextureFilterCaps: u32,
    TextureAddressCaps: u32,
    VolumeTextureAddressCaps: u32,
    LineCaps: u32,
    MaxTextureWidth: u32,
    MaxTextureHeight: u32,
    MaxVolumeExtent: u32,
    MaxTextureRepeat: u32,
    MaxTextureAspectRatio: u32,
    MaxAnisotropy: u32,
    MaxVertexW: f32,
    GuardBandLeft: f32,
    GuardBandTop: f32,
    GuardBandRight: f32,
    GuardBandBottom: f32,
    ExtentsAdjust: f32,
    StencilCaps: u32,
    FVFCaps: u32,
    TextureOpCaps: u32,
    MaxTextureBlendStages: u32,
    MaxSimultaneousTextures: u32,
    VertexProcessingCaps: u32,
    MaxActiveLights: u32,
    MaxUserClipPlanes: u32,
    MaxVertexBlendMatrices: u32,
    MaxVertexBlendMatrixIndex: u32,
    MaxPointSize: f32,
    MaxPrimitiveCount: u32,
    MaxVertexIndex: u32,
    MaxStreams: u32,
    MaxStreamStride: u32,
    VertexShaderVersion: u32,
    MaxVertexShaderConst: u32,
    PixelShaderVersion: u32,
    PixelShader1xMaxValue: f32,
    DevCaps2: u32,
    MaxNpatchTessellationLevel: f32,
    Reserved5: u32,
    MasterAdapterOrdinal: u32,
    AdapterOrdinalInGroup: u32,
    NumberOfAdaptersInGroup: u32,
    DeclTypes: u32,
    NumSimultaneousRTs: u32,
    StretchRectFilterCaps: u32,
    VS20Caps: [4]u32,
    PS20Caps: [5]u32,
    VertexTextureFilterCaps: u32,
    MaxVShaderInstructionsExecuted: u32,
    MaxPShaderInstructionsExecuted: u32,
    MaxVertexShader30InstructionSlots: u32,
    MaxPixelShader30InstructionSlots: u32,
};

pub fn fillD3DAdapterIdentifier9(ident: *D3DAdapterIdentifier9) void {
    ident.* = std.mem.zeroes(D3DAdapterIdentifier9);
    const drv = "vodkad3d.dll";
    const desc = "Vodka Vulkan Direct3D Adapter";
    const dev = "\\\\.\\DISPLAY1";
    @memcpy(ident.Driver[0..drv.len], drv);
    @memcpy(ident.Description[0..desc.len], desc);
    @memcpy(ident.DeviceName[0..dev.len], dev);
    ident.DriverVersionHigh = (31 << 16) | 0;
    ident.DriverVersionLow = (15000 << 16) | 1;
    ident.VendorId = 0x1002;
    ident.DeviceId = 0x744C;
    ident.SubSysId = 0x0E3B1002;
    ident.Revision = 0xC8;
    ident.WHQLLevel = 1;
}

pub fn fillD3DCaps9(caps: *D3DCaps9, dev_type: u32) void {
    caps.* = std.mem.zeroes(D3DCaps9);
    caps.DeviceType = dev_type;
    caps.AdapterOrdinal = 0;
    caps.PresentationIntervals = 0x80000001; // IMMEDIATE | ONE
    caps.DevCaps = 0x0019AE50; // HWTRANSFORMANDLIGHT | PUREDEVICE | TEXTUREVIDEOMEMORY
    caps.MaxTextureWidth = 16384;
    caps.MaxTextureHeight = 16384;
    caps.MaxVolumeExtent = 2048;
    caps.MaxTextureRepeat = 8192;
    caps.MaxTextureAspectRatio = 16384;
    caps.MaxAnisotropy = 16;
    caps.MaxTextureBlendStages = 8;
    caps.MaxSimultaneousTextures = 8;
    caps.MaxActiveLights = 8;
    caps.MaxPrimitiveCount = 0x00FFFFFF;
    caps.MaxVertexIndex = 0x00FFFFFF;
    caps.MaxStreams = 16;
    caps.MaxStreamStride = 255;
    caps.VertexShaderVersion = 0xFFFE0300; // vs_3_0
    caps.MaxVertexShaderConst = 256;
    caps.PixelShaderVersion = 0xFFFF0300; // ps_3_0
    caps.PixelShader1xMaxValue = 65504.0;
    caps.NumSimultaneousRTs = 4;
    caps.MaxVShaderInstructionsExecuted = 65535;
    caps.MaxPShaderInstructionsExecuted = 65535;
    caps.MaxVertexShader30InstructionSlots = 512;
    caps.MaxPixelShader30InstructionSlots = 512;
}

pub const IDirect3DDevice9ExVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    TestCooperativeLevel: *const fn (*anyopaque) callconv(win_cc) i32,
    GetAvailableTextureMem: *const fn (*anyopaque) callconv(win_cc) u32,
    EvictManagedResources: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDirect3D: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDeviceCaps: *const fn (*anyopaque, *D3DCaps9) callconv(win_cc) i32,
    GetDisplayMode: *const fn (*anyopaque, u32, *D3DDisplayMode) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    Present: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, usize, ?*const anyopaque) callconv(win_cc) i32,
    BeginScene: *const fn (*anyopaque) callconv(win_cc) i32,
    EndScene: *const fn (*anyopaque) callconv(win_cc) i32,
    Clear: *const fn (*anyopaque, u32, ?*const anyopaque, u32, u32, f32, u32) callconv(win_cc) i32,
    SetRenderState: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    GetRenderState: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    DrawPrimitive: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) i32,
    DrawIndexedPrimitive: *const fn (*anyopaque, u32, i32, u32, u32, u32, u32) callconv(win_cc) i32,
    CreateTexture: *const fn (*anyopaque, u32, u32, u32, u32, u32, u32, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreateVertexBuffer: *const fn (*anyopaque, u32, u32, u32, u32, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreateIndexBuffer: *const fn (*anyopaque, u32, u32, u32, u32, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    PresentEx: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, usize, ?*const anyopaque, u32) callconv(win_cc) i32,
    CheckDeviceState: *const fn (*anyopaque, usize) callconv(win_cc) i32,
};

var g_d3d9_render_states: [256]u32 = @splat(0);

fn d3d9DevAvailMem(_: *anyopaque) callconv(win_cc) u32 {
    return 2048 * 1024 * 1024;
}
fn d3d9DevGetDirect3D(self: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    if (hdr.extra_ptr) |p| {
        _ = comAddRef(p);
        pp.* = p;
        return S_OK;
    }
    pp.* = null;
    return E_FAIL;
}
fn d3d9DevGetCaps(_: *anyopaque, caps: *D3DCaps9) callconv(win_cc) i32 {
    fillD3DCaps9(caps, 1);
    return S_OK;
}
fn d3d9DevGetMode(_: *anyopaque, _: u32, mode: *D3DDisplayMode) callconv(win_cc) i32 {
    mode.* = .{ .Width = 1920, .Height = 1080, .RefreshRate = 60, .Format = 22 }; // D3DFMT_X8R8G8B8
    return S_OK;
}
fn d3d9DevReset(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn d3d9DevPresent(self: *anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).misc1 +%= 1;
    return S_OK;
}
fn d3d9DevPresentEx(self: *anyopaque, a: ?*const anyopaque, b: ?*const anyopaque, h: usize, c: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return d3d9DevPresent(self, a, b, h, c);
}
fn d3d9DevClear(_: *anyopaque, _: u32, _: ?*const anyopaque, _: u32, _: u32, _: f32, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn d3d9DevSetRS(_: *anyopaque, state: u32, val: u32) callconv(win_cc) i32 {
    if (state < g_d3d9_render_states.len) g_d3d9_render_states[state] = val;
    return S_OK;
}
fn d3d9DevGetRS(_: *anyopaque, state: u32, val: *u32) callconv(win_cc) i32 {
    val.* = if (state < g_d3d9_render_states.len) g_d3d9_render_states[state] else 0;
    return S_OK;
}
fn d3d9DevDrawPrim(self: *anyopaque, _: u32, _: u32, _: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc0 +%= 1;
    return S_OK;
}
fn d3d9DevDrawIdxPrim(self: *anyopaque, _: u32, _: i32, _: u32, _: u32, _: u32, _: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc0 +%= 1;
    return S_OK;
}
fn d3d9DevCreateTex(self: *anyopaque, w: u32, h: u32, levels: u32, usage: u32, fmt: u32, _: u32, out: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const r = allocComObject(.d3d9_resource, &g_d3d11_child_vtbl) orelse return E_OUTOFMEMORY;
    r.width = w;
    r.height = h;
    r.misc0 = levels;
    r.flags = usage;
    r.format = fmt;
    r.extra_ptr = self;
    out.* = r;
    return S_OK;
}
fn d3d9DevCreateBuf(self: *anyopaque, len: u32, usage: u32, fvf: u32, _: u32, out: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const r = allocComObject(.d3d9_resource, &g_d3d11_child_vtbl) orelse return E_OUTOFMEMORY;
    r.width = len;
    r.flags = usage;
    r.format = fvf;
    r.extra_ptr = self;
    out.* = r;
    return S_OK;
}
fn d3d9DevCheckState(_: *anyopaque, _: usize) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_d3d9_device_vtbl = IDirect3DDevice9ExVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .TestCooperativeLevel = comStubOk,
    .GetAvailableTextureMem = d3d9DevAvailMem,
    .EvictManagedResources = comStubOk,
    .GetDirect3D = d3d9DevGetDirect3D,
    .GetDeviceCaps = d3d9DevGetCaps,
    .GetDisplayMode = d3d9DevGetMode,
    .Reset = d3d9DevReset,
    .Present = d3d9DevPresent,
    .BeginScene = comStubOk,
    .EndScene = comStubOk,
    .Clear = d3d9DevClear,
    .SetRenderState = d3d9DevSetRS,
    .GetRenderState = d3d9DevGetRS,
    .DrawPrimitive = d3d9DevDrawPrim,
    .DrawIndexedPrimitive = d3d9DevDrawIdxPrim,
    .CreateTexture = d3d9DevCreateTex,
    .CreateVertexBuffer = d3d9DevCreateBuf,
    .CreateIndexBuffer = d3d9DevCreateBuf,
    .PresentEx = d3d9DevPresentEx,
    .CheckDeviceState = d3d9DevCheckState,
};

pub const IDirect3D9ExVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    RegisterSoftwareDevice: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetAdapterCount: *const fn (*anyopaque) callconv(win_cc) u32,
    GetAdapterIdentifier: *const fn (*anyopaque, u32, u32, *D3DAdapterIdentifier9) callconv(win_cc) i32,
    GetAdapterModeCount: *const fn (*anyopaque, u32, u32) callconv(win_cc) u32,
    EnumAdapterModes: *const fn (*anyopaque, u32, u32, u32, *D3DDisplayMode) callconv(win_cc) i32,
    GetAdapterDisplayMode: *const fn (*anyopaque, u32, *D3DDisplayMode) callconv(win_cc) i32,
    CheckDeviceType: *const fn (*anyopaque, u32, u32, u32, u32, i32) callconv(win_cc) i32,
    CheckDeviceFormat: *const fn (*anyopaque, u32, u32, u32, u32, u32, u32) callconv(win_cc) i32,
    CheckDeviceMultiSampleType: *const fn (*anyopaque, u32, u32, u32, i32, u32, ?*u32) callconv(win_cc) i32,
    CheckDepthStencilMatch: *const fn (*anyopaque, u32, u32, u32, u32, u32) callconv(win_cc) i32,
    CheckDeviceFormatConversion: *const fn (*anyopaque, u32, u32, u32, u32) callconv(win_cc) i32,
    GetDeviceCaps: *const fn (*anyopaque, u32, u32, *D3DCaps9) callconv(win_cc) i32,
    GetAdapterMonitor: *const fn (*anyopaque, u32) callconv(win_cc) usize,
    CreateDevice: *const fn (*anyopaque, u32, u32, usize, u32, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetAdapterModeCountEx: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) u32,
    EnumAdapterModesEx: *const fn (*anyopaque, u32, ?*const anyopaque, u32, *D3DDisplayMode) callconv(win_cc) i32,
    GetAdapterDisplayModeEx: *const fn (*anyopaque, u32, *D3DDisplayMode, ?*anyopaque) callconv(win_cc) i32,
    CreateDeviceEx: *const fn (*anyopaque, u32, u32, usize, u32, ?*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetAdapterLUID: *const fn (*anyopaque, u32, *u64) callconv(win_cc) i32,
};

fn d3d9RegSw(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn d3d9GetAdapterCount(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn d3d9GetAdapterIdent(_: *anyopaque, adp: u32, _: u32, ident: *D3DAdapterIdentifier9) callconv(win_cc) i32 {
    if (adp != 0) return D3DERR_INVALIDCALL;
    fillD3DAdapterIdentifier9(ident);
    return S_OK;
}
fn d3d9GetModeCount(_: *anyopaque, adp: u32, _: u32) callconv(win_cc) u32 {
    return if (adp == 0) 2 else 0;
}
fn d3d9EnumModes(_: *anyopaque, adp: u32, fmt: u32, mode_idx: u32, mode: *D3DDisplayMode) callconv(win_cc) i32 {
    if (adp != 0 or mode_idx >= 2) return D3DERR_INVALIDCALL;
    mode.* = if (mode_idx == 0)
        .{ .Width = 1920, .Height = 1080, .RefreshRate = 60, .Format = fmt }
    else
        .{ .Width = 1280, .Height = 720, .RefreshRate = 60, .Format = fmt };
    return S_OK;
}
fn d3d9GetDisplayMode(_: *anyopaque, adp: u32, mode: *D3DDisplayMode) callconv(win_cc) i32 {
    if (adp != 0) return D3DERR_INVALIDCALL;
    mode.* = .{ .Width = 1920, .Height = 1080, .RefreshRate = 60, .Format = 22 };
    return S_OK;
}
fn d3d9CheckDevType(_: *anyopaque, adp: u32, _: u32, _: u32, _: u32, _: i32) callconv(win_cc) i32 {
    return if (adp == 0) S_OK else D3DERR_INVALIDCALL;
}
fn d3d9CheckDevFmt(_: *anyopaque, adp: u32, _: u32, _: u32, _: u32, _: u32, _: u32) callconv(win_cc) i32 {
    return if (adp == 0) S_OK else D3DERR_INVALIDCALL;
}
fn d3d9CheckMSAA(_: *anyopaque, adp: u32, _: u32, _: u32, _: i32, _: u32, p_qual: ?*u32) callconv(win_cc) i32 {
    if (adp != 0) return D3DERR_INVALIDCALL;
    if (p_qual) |q| q.* = 1;
    return S_OK;
}
fn d3d9CheckDSMatch(_: *anyopaque, adp: u32, _: u32, _: u32, _: u32, _: u32) callconv(win_cc) i32 {
    return if (adp == 0) S_OK else D3DERR_INVALIDCALL;
}
fn d3d9CheckConv(_: *anyopaque, adp: u32, _: u32, _: u32, _: u32) callconv(win_cc) i32 {
    return if (adp == 0) S_OK else D3DERR_INVALIDCALL;
}
fn d3d9GetCaps(_: *anyopaque, adp: u32, dev_type: u32, caps: *D3DCaps9) callconv(win_cc) i32 {
    if (adp != 0) return D3DERR_INVALIDCALL;
    fillD3DCaps9(caps, dev_type);
    return S_OK;
}
fn d3d9GetMonitor(_: *anyopaque, adp: u32) callconv(win_cc) usize {
    return if (adp == 0) 0x00010001 else 0;
}
fn d3d9CreateDevice(self: *anyopaque, adp: u32, _: u32, hwnd: usize, flags: u32, _: ?*anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    if (adp != 0) return D3DERR_INVALIDCALL;
    const dev = allocComObject(.d3d9_device, &g_d3d9_device_vtbl) orelse return E_OUTOFMEMORY;
    dev.hwnd = hwnd;
    dev.flags = flags;
    dev.extra_ptr = self;
    out.* = dev;
    return S_OK;
}
fn d3d9GetModeCountEx(_: *anyopaque, adp: u32, _: ?*const anyopaque) callconv(win_cc) u32 {
    return if (adp == 0) 2 else 0;
}
fn d3d9EnumModesEx(_: *anyopaque, adp: u32, _: ?*const anyopaque, idx: u32, mode: *D3DDisplayMode) callconv(win_cc) i32 {
    return d3d9EnumModes(mode, adp, 22, idx, mode);
}
fn d3d9GetDisplayModeEx(_: *anyopaque, adp: u32, mode: *D3DDisplayMode, _: ?*anyopaque) callconv(win_cc) i32 {
    return d3d9GetDisplayMode(mode, adp, mode);
}
fn d3d9CreateDeviceEx(self: *anyopaque, adp: u32, dt: u32, hwnd: usize, flags: u32, pp: ?*anyopaque, _: ?*anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    return d3d9CreateDevice(self, adp, dt, hwnd, flags, pp, out);
}
fn d3d9GetLuid(_: *anyopaque, adp: u32, luid: *u64) callconv(win_cc) i32 {
    if (adp != 0) return D3DERR_INVALIDCALL;
    luid.* = 1;
    return S_OK;
}

pub const g_d3d9_vtbl = IDirect3D9ExVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .RegisterSoftwareDevice = d3d9RegSw,
    .GetAdapterCount = d3d9GetAdapterCount,
    .GetAdapterIdentifier = d3d9GetAdapterIdent,
    .GetAdapterModeCount = d3d9GetModeCount,
    .EnumAdapterModes = d3d9EnumModes,
    .GetAdapterDisplayMode = d3d9GetDisplayMode,
    .CheckDeviceType = d3d9CheckDevType,
    .CheckDeviceFormat = d3d9CheckDevFmt,
    .CheckDeviceMultiSampleType = d3d9CheckMSAA,
    .CheckDepthStencilMatch = d3d9CheckDSMatch,
    .CheckDeviceFormatConversion = d3d9CheckConv,
    .GetDeviceCaps = d3d9GetCaps,
    .GetAdapterMonitor = d3d9GetMonitor,
    .CreateDevice = d3d9CreateDevice,
    .GetAdapterModeCountEx = d3d9GetModeCountEx,
    .EnumAdapterModesEx = d3d9EnumModesEx,
    .GetAdapterDisplayModeEx = d3d9GetDisplayModeEx,
    .CreateDeviceEx = d3d9CreateDeviceEx,
    .GetAdapterLUID = d3d9GetLuid,
};

pub fn createD3D9Object(sdk_ver: u32, is_ex: bool) ?*GfxComHeader {
    const obj = allocComObject(.d3d9_iface, &g_d3d9_vtbl) orelse return null;
    obj.misc0 = sdk_ver;
    obj.flags = if (is_ex) 1 else 0;
    return obj;
}

// Direct3D 8 COM Vtables
pub const IDirect3DDevice8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    TestCooperativeLevel: *const fn (*anyopaque) callconv(win_cc) i32,
    GetAvailableTextureMem: *const fn (*anyopaque) callconv(win_cc) u32,
    ResourceManagerDiscardBytes: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetDirect3D: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDeviceCaps: *const fn (*anyopaque, *D3DCaps9) callconv(win_cc) i32,
    GetDisplayMode: *const fn (*anyopaque, *D3DDisplayMode) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    Present: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, usize, ?*const anyopaque) callconv(win_cc) i32,
    BeginScene: *const fn (*anyopaque) callconv(win_cc) i32,
    EndScene: *const fn (*anyopaque) callconv(win_cc) i32,
    Clear: *const fn (*anyopaque, u32, ?*const anyopaque, u32, u32, f32, u32) callconv(win_cc) i32,
    SetRenderState: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    GetRenderState: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    DrawPrimitive: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) i32,
};

fn d3d8Discard(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn d3d8DevGetMode(_: *anyopaque, mode: *D3DDisplayMode) callconv(win_cc) i32 {
    mode.* = .{ .Width = 1024, .Height = 768, .RefreshRate = 60, .Format = 22 };
    return S_OK;
}

pub const g_d3d8_device_vtbl = IDirect3DDevice8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .TestCooperativeLevel = comStubOk,
    .GetAvailableTextureMem = d3d9DevAvailMem,
    .ResourceManagerDiscardBytes = d3d8Discard,
    .GetDirect3D = d3d9DevGetDirect3D,
    .GetDeviceCaps = d3d9DevGetCaps,
    .GetDisplayMode = d3d8DevGetMode,
    .Reset = d3d9DevReset,
    .Present = d3d9DevPresent,
    .BeginScene = comStubOk,
    .EndScene = comStubOk,
    .Clear = d3d9DevClear,
    .SetRenderState = d3d9DevSetRS,
    .GetRenderState = d3d9DevGetRS,
    .DrawPrimitive = d3d9DevDrawPrim,
};

pub const IDirect3D8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    RegisterSoftwareDevice: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetAdapterCount: *const fn (*anyopaque) callconv(win_cc) u32,
    GetAdapterIdentifier: *const fn (*anyopaque, u32, u32, *D3DAdapterIdentifier9) callconv(win_cc) i32,
    GetAdapterModeCount: *const fn (*anyopaque, u32) callconv(win_cc) u32,
    EnumAdapterModes: *const fn (*anyopaque, u32, u32, *D3DDisplayMode) callconv(win_cc) i32,
    GetAdapterDisplayMode: *const fn (*anyopaque, u32, *D3DDisplayMode) callconv(win_cc) i32,
    CheckDeviceType: *const fn (*anyopaque, u32, u32, u32, u32, i32) callconv(win_cc) i32,
    CheckDeviceFormat: *const fn (*anyopaque, u32, u32, u32, u32, u32, u32) callconv(win_cc) i32,
    CheckDeviceMultiSampleType: *const fn (*anyopaque, u32, u32, u32, i32, u32) callconv(win_cc) i32,
    CheckDepthStencilMatch: *const fn (*anyopaque, u32, u32, u32, u32, u32) callconv(win_cc) i32,
    GetDeviceCaps: *const fn (*anyopaque, u32, u32, *D3DCaps9) callconv(win_cc) i32,
    GetAdapterMonitor: *const fn (*anyopaque, u32) callconv(win_cc) usize,
    CreateDevice: *const fn (*anyopaque, u32, u32, usize, u32, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

fn d3d8GetModeCount(_: *anyopaque, adp: u32) callconv(win_cc) u32 {
    return if (adp == 0) 2 else 0;
}
fn d3d8EnumModes(_: *anyopaque, adp: u32, idx: u32, mode: *D3DDisplayMode) callconv(win_cc) i32 {
    return d3d9EnumModes(mode, adp, 22, idx, mode);
}
fn d3d8CheckMSAA(_: *anyopaque, adp: u32, _: u32, _: u32, _: i32, _: u32) callconv(win_cc) i32 {
    return if (adp == 0) S_OK else D3DERR_INVALIDCALL;
}
fn d3d8CreateDevice(self: *anyopaque, adp: u32, _: u32, hwnd: usize, flags: u32, _: ?*anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    if (adp != 0) return D3DERR_INVALIDCALL;
    const dev = allocComObject(.d3d8_device, &g_d3d8_device_vtbl) orelse return E_OUTOFMEMORY;
    dev.hwnd = hwnd;
    dev.flags = flags;
    dev.extra_ptr = self;
    out.* = dev;
    return S_OK;
}

pub const g_d3d8_vtbl = IDirect3D8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .RegisterSoftwareDevice = d3d9RegSw,
    .GetAdapterCount = d3d9GetAdapterCount,
    .GetAdapterIdentifier = d3d9GetAdapterIdent,
    .GetAdapterModeCount = d3d8GetModeCount,
    .EnumAdapterModes = d3d8EnumModes,
    .GetAdapterDisplayMode = d3d9GetDisplayMode,
    .CheckDeviceType = d3d9CheckDevType,
    .CheckDeviceFormat = d3d9CheckDevFmt,
    .CheckDeviceMultiSampleType = d3d8CheckMSAA,
    .CheckDepthStencilMatch = d3d9CheckDSMatch,
    .GetDeviceCaps = d3d9GetCaps,
    .GetAdapterMonitor = d3d9GetMonitor,
    .CreateDevice = d3d8CreateDevice,
};

pub fn createD3D8Object(sdk_ver: u32) ?*GfxComHeader {
    const obj = allocComObject(.d3d8_iface, &g_d3d8_vtbl) orelse return null;
    obj.misc0 = sdk_ver;
    return obj;
}

// ============================================================================
// 9. DirectDraw 7 COM Vtables (IDirectDraw7, IDirectDrawSurface7, Clipper)
// ============================================================================

pub const DDSurfaceDesc2 = extern struct {
    dwSize: u32,
    dwFlags: u32,
    dwHeight: u32,
    dwWidth: u32,
    lPitch: i32,
    dwBackBufferCount: u32,
    dwRefreshRate: u32,
    dwAlphaBitDepth: u32,
    dwReserved: u32,
    lpSurface: ?*anyopaque,
};

pub const IDirectDrawSurface7Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    AddAttachedSurface: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    Blt: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, ?*const anyopaque, u32, ?*const anyopaque) callconv(win_cc) i32,
    BltFast: *const fn (*anyopaque, u32, u32, ?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) i32,
    Flip: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    GetCaps: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    GetSurfaceDesc: *const fn (*anyopaque, *DDSurfaceDesc2) callconv(win_cc) i32,
    Lock: *const fn (*anyopaque, ?*const anyopaque, *DDSurfaceDesc2, u32, usize) callconv(win_cc) i32,
    Unlock: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    Restore: *const fn (*anyopaque) callconv(win_cc) i32,
    SetClipper: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

fn ddsAttach(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn ddsBlt(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn ddsBltFast(_: *anyopaque, _: u32, _: u32, _: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn ddsFlip(self: *anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc1 +%= 1;
    return S_OK;
}
fn ddsGetCaps(self: *anyopaque, caps: *u32) callconv(win_cc) i32 {
    caps.* = headerFromPtr(self).flags;
    return S_OK;
}
fn ddsGetDesc(self: *anyopaque, desc: *DDSurfaceDesc2) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    desc.dwWidth = hdr.width;
    desc.dwHeight = hdr.height;
    desc.lPitch = @intCast(hdr.width * 4);
    desc.dwFlags = 0x00000007; // CAPS | HEIGHT | WIDTH
    return S_OK;
}
fn ddsLock(self: *anyopaque, _: ?*const anyopaque, desc: *DDSurfaceDesc2, _: u32, _: usize) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    desc.dwWidth = hdr.width;
    desc.dwHeight = hdr.height;
    desc.lPitch = @intCast(hdr.width * 4);
    desc.lpSurface = if (hdr.parent_slot >= 0 and hdr.parent_slot < MAX_DATA_SLOTS)
        &g_data_slab[@intCast(hdr.parent_slot)]
    else
        &g_data_slab[0];
    return S_OK;
}
fn ddsUnlock(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn ddsSetClipper(self: *anyopaque, clip: ?*anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).extra_ptr = clip;
    return S_OK;
}

pub const g_ddraw_surface_vtbl = IDirectDrawSurface7Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .AddAttachedSurface = ddsAttach,
    .Blt = ddsBlt,
    .BltFast = ddsBltFast,
    .Flip = ddsFlip,
    .GetCaps = ddsGetCaps,
    .GetSurfaceDesc = ddsGetDesc,
    .Lock = ddsLock,
    .Unlock = ddsUnlock,
    .Restore = comStubOk,
    .SetClipper = ddsSetClipper,
};

pub const IDirectDraw7Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Compact: *const fn (*anyopaque) callconv(win_cc) i32,
    CreateClipper: *const fn (*anyopaque, u32, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreatePalette: *const fn (*anyopaque, u32, ?*anyopaque, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreateSurface: *const fn (*anyopaque, ?*const DDSurfaceDesc2, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    FlipToGDISurface: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDisplayMode: *const fn (*anyopaque, *DDSurfaceDesc2) callconv(win_cc) i32,
    SetCooperativeLevel: *const fn (*anyopaque, usize, u32) callconv(win_cc) i32,
    SetDisplayMode: *const fn (*anyopaque, u32, u32, u32, u32, u32) callconv(win_cc) i32,
    WaitForVerticalBlank: *const fn (*anyopaque, u32, usize) callconv(win_cc) i32,
    GetAvailableVidMem: *const fn (*anyopaque, ?*const anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
};

fn ddCreateClipper(_: *anyopaque, flags: u32, out: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const c = createDDrawClipperObject(flags) orelse return E_OUTOFMEMORY;
    out.* = c;
    return S_OK;
}
fn ddCreatePalette(_: *anyopaque, flags: u32, _: ?*anyopaque, out: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const p = allocComObject(.ddraw_clipper, &g_d3d11_child_vtbl) orelse return E_OUTOFMEMORY;
    p.flags = flags;
    out.* = p;
    return S_OK;
}
fn ddCreateSurface(self: *anyopaque, desc_opt: ?*const DDSurfaceDesc2, out: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const s = allocComObject(.ddraw_surface, &g_ddraw_surface_vtbl) orelse return E_OUTOFMEMORY;
    if (desc_opt) |d| {
        s.width = if (d.dwWidth != 0) d.dwWidth else headerFromPtr(self).width;
        s.height = if (d.dwHeight != 0) d.dwHeight else headerFromPtr(self).height;
        s.flags = d.dwFlags;
    } else {
        s.width = 640;
        s.height = 480;
    }
    if (s.width == 0) s.width = 640;
    if (s.height == 0) s.height = 480;
    s.parent_slot = allocDataSlot();
    out.* = s;
    return S_OK;
}
fn ddGetDisplayMode(self: *anyopaque, desc: *DDSurfaceDesc2) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    desc.dwWidth = if (hdr.width != 0) hdr.width else 1920;
    desc.dwHeight = if (hdr.height != 0) hdr.height else 1080;
    desc.dwRefreshRate = 60;
    return S_OK;
}
fn ddSetCoop(self: *anyopaque, hwnd: usize, flags: u32) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    hdr.hwnd = hwnd;
    hdr.flags = flags;
    return S_OK;
}
fn ddSetDisplayMode(self: *anyopaque, w: u32, h: u32, bpp: u32, _: u32, _: u32) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    hdr.width = w;
    hdr.height = h;
    hdr.format = bpp;
    return S_OK;
}
fn ddWaitVBlank(_: *anyopaque, _: u32, _: usize) callconv(win_cc) i32 {
    return S_OK;
}
fn ddGetAvailVidMem(_: *anyopaque, _: ?*const anyopaque, total: ?*u32, free: ?*u32) callconv(win_cc) i32 {
    if (total) |t| t.* = 1024 * 1024 * 1024;
    if (free) |f| f.* = 960 * 1024 * 1024;
    return S_OK;
}

pub const g_ddraw_vtbl = IDirectDraw7Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .Compact = comStubOk,
    .CreateClipper = ddCreateClipper,
    .CreatePalette = ddCreatePalette,
    .CreateSurface = ddCreateSurface,
    .FlipToGDISurface = comStubOk,
    .GetDisplayMode = ddGetDisplayMode,
    .SetCooperativeLevel = ddSetCoop,
    .SetDisplayMode = ddSetDisplayMode,
    .WaitForVerticalBlank = ddWaitVBlank,
    .GetAvailableVidMem = ddGetAvailVidMem,
};

pub fn createDDrawObject() ?*GfxComHeader {
    const dd = allocComObject(.ddraw, &g_ddraw_vtbl) orelse return null;
    dd.width = 1920;
    dd.height = 1080;
    dd.format = 32;
    return dd;
}

pub fn createDDrawClipperObject(flags: u32) ?*GfxComHeader {
    const c = allocComObject(.ddraw_clipper, &g_d3d11_child_vtbl) orelse return null;
    c.flags = flags;
    return c;
}

// ============================================================================
// 10. DirectComposition COM Vtables (Device, Target, Visual)
// ============================================================================

pub const IDCompositionVisualVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetOffsetX: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    SetOffsetY: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    SetContent: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    AddVisual: *const fn (*anyopaque, ?*anyopaque, i32, ?*anyopaque) callconv(win_cc) i32,
    RemoveVisual: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    RemoveAllVisuals: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const IDCompositionTargetVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetRoot: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

pub const IDCompositionDeviceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Commit: *const fn (*anyopaque) callconv(win_cc) i32,
    WaitForCommitCompletion: *const fn (*anyopaque) callconv(win_cc) i32,
    GetFrameStatistics: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreateTargetForHwnd: *const fn (*anyopaque, usize, i32, *?*anyopaque) callconv(win_cc) i32,
    CreateVisual: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateSurface: *const fn (*anyopaque, u32, u32, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateSurfaceFromHandle: *const fn (*anyopaque, usize, *?*anyopaque) callconv(win_cc) i32,
};

fn dcompSetOffsetX(self: *anyopaque, x: f32) callconv(win_cc) i32 {
    headerFromPtr(self).misc0 = @bitCast(x);
    return S_OK;
}
fn dcompSetOffsetY(self: *anyopaque, y: f32) callconv(win_cc) i32 {
    headerFromPtr(self).misc1 = @bitCast(y);
    return S_OK;
}
fn dcompSetContent(self: *anyopaque, content: ?*anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).extra_ptr = content;
    return S_OK;
}
fn dcompAddVisual(self: *anyopaque, _: ?*anyopaque, _: i32, _: ?*anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).misc2 +%= 1;
    return S_OK;
}
fn dcompRemoveVisual(self: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    if (hdr.misc2 > 0) hdr.misc2 -= 1;
    return S_OK;
}
fn dcompRemoveAll(self: *anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).misc2 = 0;
    return S_OK;
}

pub const g_dcomp_visual_vtbl = IDCompositionVisualVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .SetOffsetX = dcompSetOffsetX,
    .SetOffsetY = dcompSetOffsetY,
    .SetContent = dcompSetContent,
    .AddVisual = dcompAddVisual,
    .RemoveVisual = dcompRemoveVisual,
    .RemoveAllVisuals = dcompRemoveAll,
};

fn dcompTargetSetRoot(self: *anyopaque, visual: ?*anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).extra_ptr = visual;
    return S_OK;
}

pub const g_dcomp_target_vtbl = IDCompositionTargetVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .SetRoot = dcompTargetSetRoot,
};

fn dcompCommit(self: *anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).misc0 +%= 1; // commit generation
    return S_OK;
}
fn dcompGetStats(_: *anyopaque, stats: ?*anyopaque) callconv(win_cc) i32 {
    if (stats) |s| {
        const b: [*]u8 = @ptrCast(s);
        @memset(b[0..32], 0);
    }
    return S_OK;
}
fn dcompCreateTarget(self: *anyopaque, hwnd: usize, topmost: i32, out: *?*anyopaque) callconv(win_cc) i32 {
    const t = allocComObject(.dcomp_target, &g_dcomp_target_vtbl) orelse return E_OUTOFMEMORY;
    t.hwnd = hwnd;
    t.flags = if (topmost != 0) 1 else 0;
    t.extra_ptr = self;
    out.* = t;
    return S_OK;
}
fn dcompCreateVisual(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    const v = allocComObject(.dcomp_visual, &g_dcomp_visual_vtbl) orelse return E_OUTOFMEMORY;
    out.* = v;
    return S_OK;
}
fn dcompCreateSurface(_: *anyopaque, w: u32, h: u32, fmt: u32, alpha: u32, out: *?*anyopaque) callconv(win_cc) i32 {
    const s = createD3D11Texture2DInternal(w, h, fmt, 1, 1, alpha) orelse return E_OUTOFMEMORY;
    out.* = s;
    return S_OK;
}
fn dcompCreateSurfaceFromHandle(_: *anyopaque, _: usize, out: *?*anyopaque) callconv(win_cc) i32 {
    const s = createD3D11Texture2DInternal(256, 256, DXGI_FORMAT_B8G8R8A8_UNORM, 1, 1, 0) orelse return E_OUTOFMEMORY;
    out.* = s;
    return S_OK;
}

pub const g_dcomp_device_vtbl = IDCompositionDeviceVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .Commit = dcompCommit,
    .WaitForCommitCompletion = comStubOk,
    .GetFrameStatistics = dcompGetStats,
    .CreateTargetForHwnd = dcompCreateTarget,
    .CreateVisual = dcompCreateVisual,
    .CreateSurface = dcompCreateSurface,
    .CreateSurfaceFromHandle = dcompCreateSurfaceFromHandle,
};

pub fn createDCompDeviceObject(dxgi_dev: ?*anyopaque) ?*GfxComHeader {
    const d = allocComObject(.dcomp_device, &g_dcomp_device_vtbl) orelse return null;
    d.extra_ptr = dxgi_dev;
    return d;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "gfx_core DXGI format table & Vulkan translation" {
    try std.testing.expectEqual(VK_FORMAT_R8G8B8A8_UNORM, dxgiFormatToVkFormat(DXGI_FORMAT_R8G8B8A8_UNORM));
    try std.testing.expectEqual(VK_FORMAT_R8G8B8A8_SRGB, dxgiFormatToVkFormat(DXGI_FORMAT_R8G8B8A8_UNORM_SRGB));
    try std.testing.expectEqual(VK_FORMAT_BC7_SRGB_BLOCK, dxgiFormatToVkFormat(DXGI_FORMAT_BC7_UNORM_SRGB));
    try std.testing.expectEqual(VK_FORMAT_D24_UNORM_S8_UINT, dxgiFormatToVkFormat(DXGI_FORMAT_D24_UNORM_S8_UINT));
    try std.testing.expectEqual(@as(u32, 4), dxgiFormatBytesPerPixel(DXGI_FORMAT_B8G8R8A8_UNORM));
    try std.testing.expectEqual(@as(u32, 8), dxgiFormatBytesPerPixel(DXGI_FORMAT_BC1_UNORM));
    try std.testing.expectEqual(@as(u32, 16), dxgiFormatBytesPerPixel(DXGI_FORMAT_BC7_UNORM));

    const bc7_pitch = dxgiComputePitch(DXGI_FORMAT_BC7_UNORM, 256, 128);
    try std.testing.expectEqual(@as(u32, 64 * 16), bc7_pitch.row_pitch);
    try std.testing.expectEqual(@as(u32, 64 * 16 * 32), bc7_pitch.slice_pitch);
}

test "gfx_core COM vtables lifecycle across DXGI, D3D11, D3D12, D3D9, DDraw, DComp" {
    // DXGI Factory2 -> Adapter2 -> Output & SwapChain1
    const fac = createDxgiFactoryObject().?;
    defer _ = comRelease(fac);
    const fvtbl: *const IDXGIFactory2Vtbl = @ptrCast(@alignCast(fac.lpVtbl));
    var adp_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, fvtbl.EnumAdapters1(fac, 0, &adp_ptr));
    defer _ = comRelease(adp_ptr.?);
    const avtbl: *const IDXGIAdapter2Vtbl = @ptrCast(@alignCast(headerFromPtr(adp_ptr.?).lpVtbl));
    var desc2: DxgiAdapterDesc2 = undefined;
    try std.testing.expectEqual(S_OK, avtbl.GetDesc2(adp_ptr.?, &desc2));
    try std.testing.expectEqual(@as(u32, 0x1002), desc2.VendorId);

    var out_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, avtbl.EnumOutputs(adp_ptr.?, 0, &out_ptr));
    defer _ = comRelease(out_ptr.?);
    const ovtbl: *const IDXGIOutputVtbl = @ptrCast(@alignCast(headerFromPtr(out_ptr.?).lpVtbl));
    var odesc: DxgiOutputDesc = undefined;
    try std.testing.expectEqual(S_OK, ovtbl.GetDesc(out_ptr.?, &odesc));
    try std.testing.expectEqual(@as(i32, 1920), odesc.DesktopRight);

    // D3D11 Device + Context + Buffer Map/Update
    const d11 = createD3D11DeviceAndContext(0, D3D_FEATURE_LEVEL_11_1).?;
    defer _ = comRelease(d11.ctx);
    defer _ = comRelease(d11.dev);
    const d11vtbl: *const ID3D11DeviceVtbl = @ptrCast(@alignCast(d11.dev.lpVtbl));
    const c11vtbl: *const ID3D11DeviceContextVtbl = @ptrCast(@alignCast(d11.ctx.lpVtbl));
    const seed = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
    const bdesc = D3D11BufferDesc{ .ByteWidth = 4, .Usage = 2, .BindFlags = 1, .CPUAccessFlags = 0x10000, .MiscFlags = 0, .StructureByteStride = 0 };
    const init_d = D3D11SubresourceData{ .pSysMem = &seed, .SysMemPitch = 4, .SysMemSlicePitch = 4 };
    var buf_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d11vtbl.CreateBuffer(d11.dev, &bdesc, &init_d, &buf_ptr));
    defer _ = comRelease(buf_ptr.?);
    var mapped: D3D11MappedSubresource = undefined;
    try std.testing.expectEqual(S_OK, c11vtbl.Map(d11.ctx, buf_ptr, 0, 1, 0, &mapped));
    const mb: [*]const u8 = @ptrCast(mapped.pData.?);
    try std.testing.expectEqual(@as(u8, 0xDE), mb[0]);
    try std.testing.expectEqual(@as(u8, 0xEF), mb[3]);
    c11vtbl.Unmap(d11.ctx, buf_ptr, 0);

    // D3D12 Device + CommandQueue + Fence (32-bit atomic safe)
    const d12 = createD3D12DeviceObject(D3D_FEATURE_LEVEL_12_1).?;
    defer _ = comRelease(d12);
    const d12vtbl: *const ID3D12DeviceVtbl = @ptrCast(@alignCast(d12.lpVtbl));
    var fence_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d12vtbl.CreateFence(d12, 41, 0, null, &fence_ptr));
    defer _ = comRelease(fence_ptr.?);
    const f12vtbl: *const ID3D12FenceVtbl = @ptrCast(@alignCast(headerFromPtr(fence_ptr.?).lpVtbl));
    try std.testing.expectEqual(@as(u64, 41), f12vtbl.GetCompletedValue(fence_ptr.?));
    try std.testing.expectEqual(S_OK, f12vtbl.Signal(fence_ptr.?, 0x00000002_0000002A));
    try std.testing.expectEqual(@as(u64, 0x00000002_0000002A), f12vtbl.GetCompletedValue(fence_ptr.?));

    // DirectComposition Device -> Target -> Visual
    const dc = createDCompDeviceObject(null).?;
    defer _ = comRelease(dc);
    const dcvtbl: *const IDCompositionDeviceVtbl = @ptrCast(@alignCast(dc.lpVtbl));
    var vis: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, dcvtbl.CreateVisual(dc, &vis));
    defer _ = comRelease(vis.?);
    try std.testing.expectEqual(S_OK, dcvtbl.Commit(dc));
}
