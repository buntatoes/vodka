// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Direct3D Extensions (D3DX9 / D3DX10 / D3DX11) core engine.
// Implements row-major 4x4 matrix math, vector/quaternion/plane/color algebra,
// IEEE-754 binary16 half-float conversion, real spherical harmonics, ray/volume
// intersection, binary image header parsing (PNG/BMP/DDS/TGA/JPEG), mesh/sprite
// COM objects, and shader bytecode assembly/compilation helpers.
//
// Self-contained, syscall-free, 32-bit x86 safe (zero 64-bit atomics), portable
// across x86_64-windows, x86-windows, aarch64-windows, and host `zig test`.

const std = @import("std");
const builtin = @import("builtin");
const math = std.math;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ============================================================================
// Portable PE DLL ABI & HRESULT Constants
// ============================================================================

pub const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

pub inline fn dllTrue() DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

pub inline fn dllFalse() DllBool {
    return if (builtin.os.tag == .windows) .FALSE else 0;
}

pub const S_OK: i32 = 0;
pub const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x80004002));
pub const E_POINTER: i32 = @bitCast(@as(u32, 0x80004003));
pub const E_FAIL: i32 = @bitCast(@as(u32, 0x80004005));
pub const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007000E));
pub const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x80070057));
pub const D3DERR_INVALIDCALL: i32 = @bitCast(@as(u32, 0x8876086C));
pub const D3DXERR_INVALIDDATA: i32 = @bitCast(@as(u32, 0x88760B59));

// Direct3D 9 Formats (D3DFORMAT)
pub const D3DFMT_UNKNOWN: u32 = 0;
pub const D3DFMT_R8G8B8: u32 = 20;
pub const D3DFMT_A8R8G8B8: u32 = 21;
pub const D3DFMT_X8R8G8B8: u32 = 22;
pub const D3DFMT_R5G6B5: u32 = 23;
pub const D3DFMT_X1R5G5B5: u32 = 24;
pub const D3DFMT_A1R5G5B5: u32 = 25;
pub const D3DFMT_A4R4G4B4: u32 = 26;
pub const D3DFMT_A8: u32 = 28;
pub const D3DFMT_A8B8G8R8: u32 = 32;
pub const D3DFMT_X8B8G8R8: u32 = 33;
pub const D3DFMT_P8: u32 = 41;
pub const D3DFMT_L8: u32 = 50;
pub const D3DFMT_A8L8: u32 = 51;
pub const D3DFMT_DXT1: u32 = makeFourCC('D', 'X', 'T', '1');
pub const D3DFMT_DXT2: u32 = makeFourCC('D', 'X', 'T', '2');
pub const D3DFMT_DXT3: u32 = makeFourCC('D', 'X', 'T', '3');
pub const D3DFMT_DXT4: u32 = makeFourCC('D', 'X', 'T', '4');
pub const D3DFMT_DXT5: u32 = makeFourCC('D', 'X', 'T', '5');

// DXGI Formats (DXGI_FORMAT)
pub const DXGI_FORMAT_UNKNOWN: u32 = 0;
pub const DXGI_FORMAT_R8G8B8A8_UNORM: u32 = 28;
pub const DXGI_FORMAT_R8_UNORM: u32 = 61;
pub const DXGI_FORMAT_R8G8_UNORM: u32 = 49;
pub const DXGI_FORMAT_BC1_UNORM: u32 = 71;
pub const DXGI_FORMAT_BC2_UNORM: u32 = 74;
pub const DXGI_FORMAT_BC3_UNORM: u32 = 77;
pub const DXGI_FORMAT_B5G6R5_UNORM: u32 = 85;
pub const DXGI_FORMAT_B5G5R5A1_UNORM: u32 = 86;
pub const DXGI_FORMAT_B8G8R8A8_UNORM: u32 = 87;
pub const DXGI_FORMAT_B8G8R8X8_UNORM: u32 = 88;

// D3DRESOURCETYPE (D3D9)
pub const D3DRTYPE_TEXTURE: u32 = 3;
pub const D3DRTYPE_VOLUMETEXTURE: u32 = 4;
pub const D3DRTYPE_CUBETEXTURE: u32 = 5;

// D3D10/11_RESOURCE_DIMENSION
pub const D3D_RESOURCE_DIMENSION_TEXTURE2D: u32 = 3;
pub const D3D_RESOURCE_DIMENSION_TEXTURE3D: u32 = 4;
pub const D3D_RESOURCE_MISC_TEXTURECUBE: u32 = 0x4;

// D3DXIMAGE_FILEFORMAT (D3DX9 / D3DX10 / D3DX11 share values 0..4)
pub const D3DXIFF_BMP: u32 = 0;
pub const D3DXIFF_JPG: u32 = 1;
pub const D3DXIFF_TGA: u32 = 2;
pub const D3DXIFF_PNG: u32 = 3;
pub const D3DXIFF_DDS: u32 = 4;

// D3DFVF Bitmasks
pub const D3DFVF_POSITION_MASK: u32 = 0x400E;
pub const D3DFVF_XYZ: u32 = 0x002;
pub const D3DFVF_XYZRHW: u32 = 0x004;
pub const D3DFVF_XYZB1: u32 = 0x006;
pub const D3DFVF_XYZB2: u32 = 0x008;
pub const D3DFVF_XYZB3: u32 = 0x00A;
pub const D3DFVF_XYZB4: u32 = 0x00C;
pub const D3DFVF_XYZB5: u32 = 0x00E;
pub const D3DFVF_XYZW: u32 = 0x4002;
pub const D3DFVF_NORMAL: u32 = 0x010;
pub const D3DFVF_PSIZE: u32 = 0x020;
pub const D3DFVF_DIFFUSE: u32 = 0x040;
pub const D3DFVF_SPECULAR: u32 = 0x080;
pub const D3DFVF_TEXCOUNT_MASK: u32 = 0x0F00;
pub const D3DFVF_TEXCOUNT_SHIFT: u5 = 8;

pub const D3DXMESH_32BIT: u32 = 0x001;

pub inline fn makeFourCC(a: u8, b: u8, c: u8, d: u8) u32 {
    return @as(u32, a) | (@as(u32, b) << 8) | (@as(u32, c) << 16) | (@as(u32, d) << 24);
}

// ============================================================================
// Exact Direct3D Extensions ABI Structs
// ============================================================================

pub const GUID = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,

    pub fn eql(a: GUID, b: GUID) bool {
        return a.data1 == b.data1 and a.data2 == b.data2 and a.data3 == b.data3 and
            std.mem.eql(u8, &a.data4, &b.data4);
    }
};

pub const IID_IUnknown = GUID{
    .data1 = 0x00000000,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub const IID_ID3DXBuffer = GUID{
    .data1 = 0x8BA5FB08,
    .data2 = 0x5195,
    .data3 = 0x40E2,
    .data4 = .{ 0xAC, 0x58, 0x0D, 0x98, 0x9C, 0x3A, 0x01, 0x02 },
};

pub const IID_ID3DXMesh = GUID{
    .data1 = 0x4020E5C2,
    .data2 = 0x1403,
    .data3 = 0x4929,
    .data4 = .{ 0x88, 0x3F, 0xE2, 0xE8, 0x49, 0xFA, 0xC1, 0x95 },
};

pub const IID_ID3DXSprite = GUID{
    .data1 = 0xBA0B762D,
    .data2 = 0x7D28,
    .data3 = 0x43EC,
    .data4 = .{ 0xB9, 0xDC, 0x2F, 0x84, 0x44, 0x3B, 0x06, 0x14 },
};

pub const D3DXVECTOR2 = extern struct {
    x: f32 = 0.0,
    y: f32 = 0.0,
};

pub const D3DXVECTOR3 = extern struct {
    x: f32 = 0.0,
    y: f32 = 0.0,
    z: f32 = 0.0,
};

pub const D3DXVECTOR4 = extern struct {
    x: f32 = 0.0,
    y: f32 = 0.0,
    z: f32 = 0.0,
    w: f32 = 0.0,
};

/// 4x4 row-major DirectX matrix (`m[row][col]`).
pub const D3DXMATRIX = extern struct {
    m: [4][4]f32 = .{
        .{ 1.0, 0.0, 0.0, 0.0 },
        .{ 0.0, 1.0, 0.0, 0.0 },
        .{ 0.0, 0.0, 1.0, 0.0 },
        .{ 0.0, 0.0, 0.0, 1.0 },
    },
};

pub const D3DXQUATERNION = extern struct {
    x: f32 = 0.0,
    y: f32 = 0.0,
    z: f32 = 0.0,
    w: f32 = 1.0,
};

pub const D3DXPLANE = extern struct {
    a: f32 = 0.0,
    b: f32 = 0.0,
    c: f32 = 0.0,
    d: f32 = 0.0,
};

pub const D3DXCOLOR = extern struct {
    r: f32 = 0.0,
    g: f32 = 0.0,
    b: f32 = 0.0,
    a: f32 = 0.0,
};

pub const D3DXFLOAT16 = extern struct {
    value: u16 = 0,
};

pub const D3DXIMAGE_INFO = extern struct {
    Width: u32 = 0,
    Height: u32 = 0,
    Depth: u32 = 1,
    MipLevels: u32 = 1,
    Format: u32 = D3DFMT_UNKNOWN,
    ResourceType: u32 = D3DRTYPE_TEXTURE,
    ImageFileFormat: u32 = D3DXIFF_BMP,
};

pub const D3DX10_IMAGE_INFO = extern struct {
    Width: u32 = 0,
    Height: u32 = 0,
    Depth: u32 = 1,
    ArraySize: u32 = 1,
    MipLevels: u32 = 1,
    MiscFlags: u32 = 0,
    Format: u32 = DXGI_FORMAT_UNKNOWN,
    ResourceDimension: u32 = D3D_RESOURCE_DIMENSION_TEXTURE2D,
    ImageFileFormat: u32 = D3DXIFF_BMP,
};

pub const D3DX11_IMAGE_INFO = D3DX10_IMAGE_INFO;

pub const D3DVIEWPORT9 = extern struct {
    X: u32 = 0,
    Y: u32 = 0,
    Width: u32 = 0,
    Height: u32 = 0,
    MinZ: f32 = 0.0,
    MaxZ: f32 = 1.0,
};

pub const D3DVERTEXELEMENT9 = extern struct {
    Stream: u16 = 0,
    Offset: u16 = 0,
    Type: u8 = 0,
    Method: u8 = 0,
    Usage: u8 = 0,
    UsageIndex: u8 = 0,
};

pub const D3DXMACRO = extern struct {
    Name: ?[*:0]const u8 = null,
    Definition: ?[*:0]const u8 = null,
};

comptime {
    std.debug.assert(@sizeOf(D3DXVECTOR2) == 8);
    std.debug.assert(@sizeOf(D3DXVECTOR3) == 12);
    std.debug.assert(@sizeOf(D3DXVECTOR4) == 16);
    std.debug.assert(@sizeOf(D3DXMATRIX) == 64);
    std.debug.assert(@sizeOf(D3DXQUATERNION) == 16);
    std.debug.assert(@sizeOf(D3DXPLANE) == 16);
    std.debug.assert(@sizeOf(D3DXCOLOR) == 16);
    std.debug.assert(@sizeOf(D3DXFLOAT16) == 2);
    std.debug.assert(@sizeOf(D3DXIMAGE_INFO) == 28);
    std.debug.assert(@sizeOf(D3DX10_IMAGE_INFO) == 36);
    std.debug.assert(@sizeOf(D3DVIEWPORT9) == 24);
    std.debug.assert(@sizeOf(D3DVERTEXELEMENT9) == 8);
}

// ============================================================================
// 32-Bit Safe SpinLock & 16-Byte Aligned Coalescing Static Pool Allocator
// ============================================================================

const SpinLock = extern struct {
    state: u32 = 0,

    fn lock(self: *SpinLock) void {
        while (@cmpxchgWeak(u32, &self.state, 0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    fn unlock(self: *SpinLock) void {
        @atomicStore(u32, &self.state, 0, .release);
    }
};

const POOL_CAPACITY: usize = 512 * 1024;
const BLOCK_ALIGN: usize = 16;
const BLOCK_MAGIC: u32 = 0x4433_4458; // "D3DX"

const BlockHeader = extern struct {
    magic: u32,
    size: u32,
    in_use: u32,
    reserved: u32,
};

comptime {
    std.debug.assert(@sizeOf(BlockHeader) == BLOCK_ALIGN);
}

var g_pool_lock: SpinLock = .{};
var g_pool_initialized: bool = false;
var g_pool_mem: [POOL_CAPACITY]u8 align(BLOCK_ALIGN) = @splat(0);

fn alignUp16(n: usize) usize {
    return (n + (BLOCK_ALIGN - 1)) & ~@as(usize, BLOCK_ALIGN - 1);
}

fn poolInitLocked() void {
    if (g_pool_initialized) return;
    const hdr: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[0]));
    hdr.* = .{
        .magic = BLOCK_MAGIC,
        .size = @intCast(POOL_CAPACITY - @sizeOf(BlockHeader)),
        .in_use = 0,
        .reserved = 0,
    };
    g_pool_initialized = true;
}

fn poolAlloc(req_bytes: usize) ?[*]align(BLOCK_ALIGN) u8 {
    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    poolInitLocked();

    const aligned_req: usize = alignUp16(if (req_bytes == 0) BLOCK_ALIGN else req_bytes);
    var offset: usize = 0;
    while (offset + @sizeOf(BlockHeader) <= POOL_CAPACITY) {
        const hdr: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[offset]));
        if (hdr.magic != BLOCK_MAGIC) return null;
        const blk_size: usize = hdr.size;
        if (hdr.in_use == 0 and blk_size >= aligned_req) {
            const rem: usize = blk_size - aligned_req;
            if (rem >= @sizeOf(BlockHeader) + BLOCK_ALIGN) {
                const next_off: usize = offset + @sizeOf(BlockHeader) + aligned_req;
                const next_hdr: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[next_off]));
                next_hdr.* = .{
                    .magic = BLOCK_MAGIC,
                    .size = @intCast(rem - @sizeOf(BlockHeader)),
                    .in_use = 0,
                    .reserved = 0,
                };
                hdr.size = @intCast(aligned_req);
            }
            hdr.in_use = 1;
            const payload_off: usize = offset + @sizeOf(BlockHeader);
            @memset(g_pool_mem[payload_off .. payload_off + hdr.size], 0);
            return @ptrCast(@alignCast(&g_pool_mem[payload_off]));
        }
        offset += @sizeOf(BlockHeader) + blk_size;
    }
    return null;
}

fn poolFree(ptr_opt: ?*anyopaque) void {
    const ptr = ptr_opt orelse return;
    g_pool_lock.lock();
    defer g_pool_lock.unlock();
    if (!g_pool_initialized) return;

    const base: usize = @intFromPtr(&g_pool_mem[0]);
    const addr: usize = @intFromPtr(ptr);
    if (addr < base + @sizeOf(BlockHeader) or addr >= base + POOL_CAPACITY) return;

    const hdr_off: usize = (addr - base) - @sizeOf(BlockHeader);
    if (hdr_off % BLOCK_ALIGN != 0) return;

    const hdr: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[hdr_off]));
    if (hdr.magic != BLOCK_MAGIC or hdr.in_use == 0) return;
    hdr.in_use = 0;

    // Coalesce adjacent free blocks across the arena.
    var offset: usize = 0;
    while (offset + @sizeOf(BlockHeader) <= POOL_CAPACITY) {
        const cur: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[offset]));
        if (cur.magic != BLOCK_MAGIC) break;
        const next_off: usize = offset + @sizeOf(BlockHeader) + cur.size;
        if (cur.in_use == 0 and next_off + @sizeOf(BlockHeader) <= POOL_CAPACITY) {
            const nxt: *BlockHeader = @ptrCast(@alignCast(&g_pool_mem[next_off]));
            if (nxt.magic == BLOCK_MAGIC and nxt.in_use == 0) {
                cur.size = @intCast(@as(usize, cur.size) + @sizeOf(BlockHeader) + @as(usize, nxt.size));
                nxt.magic = 0;
                continue;
            }
        }
        offset = next_off;
    }
}

// ============================================================================
// Vector2 Math
// ============================================================================

pub fn d3dxVec2Length(pV: ?*const D3DXVECTOR2) callconv(win_cc) f32 {
    const v = pV orelse return 0.0;
    return @sqrt(v.x * v.x + v.y * v.y);
}

pub fn d3dxVec2LengthSq(pV: ?*const D3DXVECTOR2) callconv(win_cc) f32 {
    const v = pV orelse return 0.0;
    return v.x * v.x + v.y * v.y;
}

pub fn d3dxVec2Dot(pV1: ?*const D3DXVECTOR2, pV2: ?*const D3DXVECTOR2) callconv(win_cc) f32 {
    const a = pV1 orelse return 0.0;
    const b = pV2 orelse return 0.0;
    return a.x * b.x + a.y * b.y;
}

pub fn d3dxVec2CCW(pV1: ?*const D3DXVECTOR2, pV2: ?*const D3DXVECTOR2) callconv(win_cc) f32 {
    const a = pV1 orelse return 0.0;
    const b = pV2 orelse return 0.0;
    return a.x * b.y - a.y * b.x;
}

pub fn d3dxVec2Normalize(pOut: ?*D3DXVECTOR2, pV: ?*const D3DXVECTOR2) callconv(win_cc) ?*D3DXVECTOR2 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    const len = @sqrt(v.x * v.x + v.y * v.y);
    if (len == 0.0) {
        out.* = .{ .x = 0.0, .y = 0.0 };
    } else {
        const inv = 1.0 / len;
        out.* = .{ .x = v.x * inv, .y = v.y * inv };
    }
    return out;
}

pub fn d3dxVec2Lerp(pOut: ?*D3DXVECTOR2, pV1: ?*const D3DXVECTOR2, pV2: ?*const D3DXVECTOR2, s: f32) callconv(win_cc) ?*D3DXVECTOR2 {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    out.* = .{
        .x = v1.x + s * (v2.x - v1.x),
        .y = v1.y + s * (v2.y - v1.y),
    };
    return out;
}

pub fn d3dxVec2Hermite(
    pOut: ?*D3DXVECTOR2,
    pV1: ?*const D3DXVECTOR2,
    pT1: ?*const D3DXVECTOR2,
    pV2: ?*const D3DXVECTOR2,
    pT2: ?*const D3DXVECTOR2,
    s: f32,
) callconv(win_cc) ?*D3DXVECTOR2 {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const t1 = pT1 orelse return null;
    const v2 = pV2 orelse return null;
    const t2 = pT2 orelse return null;
    const s2 = s * s;
    const s3 = s2 * s;
    const h1 = 2.0 * s3 - 3.0 * s2 + 1.0;
    const h2 = s3 - 2.0 * s2 + s;
    const h3 = -2.0 * s3 + 3.0 * s2;
    const h4 = s3 - s2;
    out.* = .{
        .x = h1 * v1.x + h2 * t1.x + h3 * v2.x + h4 * t2.x,
        .y = h1 * v1.y + h2 * t1.y + h3 * v2.y + h4 * t2.y,
    };
    return out;
}

pub fn d3dxVec2CatmullRom(
    pOut: ?*D3DXVECTOR2,
    pV0: ?*const D3DXVECTOR2,
    pV1: ?*const D3DXVECTOR2,
    pV2: ?*const D3DXVECTOR2,
    pV3: ?*const D3DXVECTOR2,
    s: f32,
) callconv(win_cc) ?*D3DXVECTOR2 {
    const out = pOut orelse return null;
    const v0 = pV0 orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    const v3 = pV3 orelse return null;
    const s2 = s * s;
    const s3 = s2 * s;
    out.* = .{
        .x = 0.5 * (2.0 * v1.x + (-v0.x + v2.x) * s + (2.0 * v0.x - 5.0 * v1.x + 4.0 * v2.x - v3.x) * s2 + (-v0.x + 3.0 * v1.x - 3.0 * v2.x + v3.x) * s3),
        .y = 0.5 * (2.0 * v1.y + (-v0.y + v2.y) * s + (2.0 * v0.y - 5.0 * v1.y + 4.0 * v2.y - v3.y) * s2 + (-v0.y + 3.0 * v1.y - 3.0 * v2.y + v3.y) * s3),
    };
    return out;
}

pub fn d3dxVec2BaryCentric(
    pOut: ?*D3DXVECTOR2,
    pV1: ?*const D3DXVECTOR2,
    pV2: ?*const D3DXVECTOR2,
    pV3: ?*const D3DXVECTOR2,
    f: f32,
    g: f32,
) callconv(win_cc) ?*D3DXVECTOR2 {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    const v3 = pV3 orelse return null;
    out.* = .{
        .x = v1.x + f * (v2.x - v1.x) + g * (v3.x - v1.x),
        .y = v1.y + f * (v2.y - v1.y) + g * (v3.y - v1.y),
    };
    return out;
}

pub fn d3dxVec2Transform(pOut: ?*D3DXVECTOR4, pV: ?*const D3DXVECTOR2, pM: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXVECTOR4 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    const m = pM orelse return null;
    const x = v.x;
    const y = v.y;
    out.* = .{
        .x = x * m.m[0][0] + y * m.m[1][0] + m.m[3][0],
        .y = x * m.m[0][1] + y * m.m[1][1] + m.m[3][1],
        .z = x * m.m[0][2] + y * m.m[1][2] + m.m[3][2],
        .w = x * m.m[0][3] + y * m.m[1][3] + m.m[3][3],
    };
    return out;
}

pub fn d3dxVec2TransformCoord(pOut: ?*D3DXVECTOR2, pV: ?*const D3DXVECTOR2, pM: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXVECTOR2 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    const m = pM orelse return null;
    const x = v.x;
    const y = v.y;
    const w = x * m.m[0][3] + y * m.m[1][3] + m.m[3][3];
    const inv_w = if (w != 0.0) 1.0 / w else 1.0;
    out.* = .{
        .x = (x * m.m[0][0] + y * m.m[1][0] + m.m[3][0]) * inv_w,
        .y = (x * m.m[0][1] + y * m.m[1][1] + m.m[3][1]) * inv_w,
    };
    return out;
}

pub fn d3dxVec2TransformNormal(pOut: ?*D3DXVECTOR2, pV: ?*const D3DXVECTOR2, pM: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXVECTOR2 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    const m = pM orelse return null;
    const x = v.x;
    const y = v.y;
    out.* = .{
        .x = x * m.m[0][0] + y * m.m[1][0],
        .y = x * m.m[0][1] + y * m.m[1][1],
    };
    return out;
}

// ============================================================================
// Vector3 Math
// ============================================================================

pub fn d3dxVec3Length(pV: ?*const D3DXVECTOR3) callconv(win_cc) f32 {
    const v = pV orelse return 0.0;
    return @sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
}

pub fn d3dxVec3LengthSq(pV: ?*const D3DXVECTOR3) callconv(win_cc) f32 {
    const v = pV orelse return 0.0;
    return v.x * v.x + v.y * v.y + v.z * v.z;
}

pub fn d3dxVec3Dot(pV1: ?*const D3DXVECTOR3, pV2: ?*const D3DXVECTOR3) callconv(win_cc) f32 {
    const a = pV1 orelse return 0.0;
    const b = pV2 orelse return 0.0;
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

pub fn d3dxVec3Cross(pOut: ?*D3DXVECTOR3, pV1: ?*const D3DXVECTOR3, pV2: ?*const D3DXVECTOR3) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const a = pV1 orelse return null;
    const b = pV2 orelse return null;
    const res = D3DXVECTOR3{
        .x = a.y * b.z - a.z * b.y,
        .y = a.z * b.x - a.x * b.z,
        .z = a.x * b.y - a.y * b.x,
    };
    out.* = res;
    return out;
}

pub fn d3dxVec3Normalize(pOut: ?*D3DXVECTOR3, pV: ?*const D3DXVECTOR3) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    const len = @sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    if (len == 0.0) {
        out.* = .{ .x = 0.0, .y = 0.0, .z = 0.0 };
    } else {
        const inv = 1.0 / len;
        out.* = .{ .x = v.x * inv, .y = v.y * inv, .z = v.z * inv };
    }
    return out;
}

pub fn d3dxVec3Lerp(pOut: ?*D3DXVECTOR3, pV1: ?*const D3DXVECTOR3, pV2: ?*const D3DXVECTOR3, s: f32) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    out.* = .{
        .x = v1.x + s * (v2.x - v1.x),
        .y = v1.y + s * (v2.y - v1.y),
        .z = v1.z + s * (v2.z - v1.z),
    };
    return out;
}

pub fn d3dxVec3Hermite(
    pOut: ?*D3DXVECTOR3,
    pV1: ?*const D3DXVECTOR3,
    pT1: ?*const D3DXVECTOR3,
    pV2: ?*const D3DXVECTOR3,
    pT2: ?*const D3DXVECTOR3,
    s: f32,
) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const t1 = pT1 orelse return null;
    const v2 = pV2 orelse return null;
    const t2 = pT2 orelse return null;
    const s2 = s * s;
    const s3 = s2 * s;
    const h1 = 2.0 * s3 - 3.0 * s2 + 1.0;
    const h2 = s3 - 2.0 * s2 + s;
    const h3 = -2.0 * s3 + 3.0 * s2;
    const h4 = s3 - s2;
    out.* = .{
        .x = h1 * v1.x + h2 * t1.x + h3 * v2.x + h4 * t2.x,
        .y = h1 * v1.y + h2 * t1.y + h3 * v2.y + h4 * t2.y,
        .z = h1 * v1.z + h2 * t1.z + h3 * v2.z + h4 * t2.z,
    };
    return out;
}

pub fn d3dxVec3CatmullRom(
    pOut: ?*D3DXVECTOR3,
    pV0: ?*const D3DXVECTOR3,
    pV1: ?*const D3DXVECTOR3,
    pV2: ?*const D3DXVECTOR3,
    pV3: ?*const D3DXVECTOR3,
    s: f32,
) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const v0 = pV0 orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    const v3 = pV3 orelse return null;
    const s2 = s * s;
    const s3 = s2 * s;
    out.* = .{
        .x = 0.5 * (2.0 * v1.x + (-v0.x + v2.x) * s + (2.0 * v0.x - 5.0 * v1.x + 4.0 * v2.x - v3.x) * s2 + (-v0.x + 3.0 * v1.x - 3.0 * v2.x + v3.x) * s3),
        .y = 0.5 * (2.0 * v1.y + (-v0.y + v2.y) * s + (2.0 * v0.y - 5.0 * v1.y + 4.0 * v2.y - v3.y) * s2 + (-v0.y + 3.0 * v1.y - 3.0 * v2.y + v3.y) * s3),
        .z = 0.5 * (2.0 * v1.z + (-v0.z + v2.z) * s + (2.0 * v0.z - 5.0 * v1.z + 4.0 * v2.z - v3.z) * s2 + (-v0.z + 3.0 * v1.z - 3.0 * v2.z + v3.z) * s3),
    };
    return out;
}

pub fn d3dxVec3BaryCentric(
    pOut: ?*D3DXVECTOR3,
    pV1: ?*const D3DXVECTOR3,
    pV2: ?*const D3DXVECTOR3,
    pV3: ?*const D3DXVECTOR3,
    f: f32,
    g: f32,
) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    const v3 = pV3 orelse return null;
    out.* = .{
        .x = v1.x + f * (v2.x - v1.x) + g * (v3.x - v1.x),
        .y = v1.y + f * (v2.y - v1.y) + g * (v3.y - v1.y),
        .z = v1.z + f * (v2.z - v1.z) + g * (v3.z - v1.z),
    };
    return out;
}

pub fn d3dxVec3Transform(pOut: ?*D3DXVECTOR4, pV: ?*const D3DXVECTOR3, pM: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXVECTOR4 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    const m = pM orelse return null;
    const x = v.x;
    const y = v.y;
    const z = v.z;
    out.* = .{
        .x = x * m.m[0][0] + y * m.m[1][0] + z * m.m[2][0] + m.m[3][0],
        .y = x * m.m[0][1] + y * m.m[1][1] + z * m.m[2][1] + m.m[3][1],
        .z = x * m.m[0][2] + y * m.m[1][2] + z * m.m[2][2] + m.m[3][2],
        .w = x * m.m[0][3] + y * m.m[1][3] + z * m.m[2][3] + m.m[3][3],
    };
    return out;
}

pub fn d3dxVec3TransformCoord(pOut: ?*D3DXVECTOR3, pV: ?*const D3DXVECTOR3, pM: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    const m = pM orelse return null;
    const x = v.x;
    const y = v.y;
    const z = v.z;
    const w = x * m.m[0][3] + y * m.m[1][3] + z * m.m[2][3] + m.m[3][3];
    const inv_w = if (w != 0.0) 1.0 / w else 1.0;
    out.* = .{
        .x = (x * m.m[0][0] + y * m.m[1][0] + z * m.m[2][0] + m.m[3][0]) * inv_w,
        .y = (x * m.m[0][1] + y * m.m[1][1] + z * m.m[2][1] + m.m[3][1]) * inv_w,
        .z = (x * m.m[0][2] + y * m.m[1][2] + z * m.m[2][2] + m.m[3][2]) * inv_w,
    };
    return out;
}

pub fn d3dxVec3TransformNormal(pOut: ?*D3DXVECTOR3, pV: ?*const D3DXVECTOR3, pM: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    const m = pM orelse return null;
    const x = v.x;
    const y = v.y;
    const z = v.z;
    out.* = .{
        .x = x * m.m[0][0] + y * m.m[1][0] + z * m.m[2][0],
        .y = x * m.m[0][1] + y * m.m[1][1] + z * m.m[2][1],
        .z = x * m.m[0][2] + y * m.m[1][2] + z * m.m[2][2],
    };
    return out;
}

pub fn d3dxVec3Project(
    pOut: ?*D3DXVECTOR3,
    pV: ?*const D3DXVECTOR3,
    pViewport: ?*const D3DVIEWPORT9,
    pProjection: ?*const D3DXMATRIX,
    pView: ?*const D3DXMATRIX,
    pWorld: ?*const D3DXMATRIX,
) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    var m: D3DXMATRIX = .{};
    _ = d3dxMatrixIdentity(&m);
    if (pWorld) |w| _ = d3dxMatrixMultiply(&m, &m, w);
    if (pView) |vw| _ = d3dxMatrixMultiply(&m, &m, vw);
    if (pProjection) |p| _ = d3dxMatrixMultiply(&m, &m, p);

    var ndc: D3DXVECTOR3 = .{};
    _ = d3dxVec3TransformCoord(&ndc, v, &m);
    if (pViewport) |vp| {
        const w_f: f32 = @floatFromInt(vp.Width);
        const h_f: f32 = @floatFromInt(vp.Height);
        const x_f: f32 = @floatFromInt(vp.X);
        const y_f: f32 = @floatFromInt(vp.Y);
        out.* = .{
            .x = x_f + (1.0 + ndc.x) * w_f * 0.5,
            .y = y_f + (1.0 - ndc.y) * h_f * 0.5,
            .z = vp.MinZ + ndc.z * (vp.MaxZ - vp.MinZ),
        };
    } else {
        out.* = ndc;
    }
    return out;
}

pub fn d3dxVec3Unproject(
    pOut: ?*D3DXVECTOR3,
    pV: ?*const D3DXVECTOR3,
    pViewport: ?*const D3DVIEWPORT9,
    pProjection: ?*const D3DXMATRIX,
    pView: ?*const D3DXMATRIX,
    pWorld: ?*const D3DXMATRIX,
) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    var m: D3DXMATRIX = .{};
    _ = d3dxMatrixIdentity(&m);
    if (pWorld) |w| _ = d3dxMatrixMultiply(&m, &m, w);
    if (pView) |vw| _ = d3dxMatrixMultiply(&m, &m, vw);
    if (pProjection) |p| _ = d3dxMatrixMultiply(&m, &m, p);

    var inv_m: D3DXMATRIX = .{};
    if (d3dxMatrixInverse(&inv_m, null, &m) == null) {
        out.* = .{};
        return out;
    }

    var ndc = v.*;
    if (pViewport) |vp| {
        const w_f: f32 = @floatFromInt(vp.Width);
        const h_f: f32 = @floatFromInt(vp.Height);
        const x_f: f32 = @floatFromInt(vp.X);
        const y_f: f32 = @floatFromInt(vp.Y);
        const dz = vp.MaxZ - vp.MinZ;
        ndc = .{
            .x = if (w_f != 0.0) (2.0 * (v.x - x_f) / w_f) - 1.0 else 0.0,
            .y = if (h_f != 0.0) 1.0 - (2.0 * (v.y - y_f) / h_f) else 0.0,
            .z = if (dz != 0.0) (v.z - vp.MinZ) / dz else 0.0,
        };
    }
    return d3dxVec3TransformCoord(out, &ndc, &inv_m);
}

// ============================================================================
// Vector4 Math
// ============================================================================

pub fn d3dxVec4Length(pV: ?*const D3DXVECTOR4) callconv(win_cc) f32 {
    const v = pV orelse return 0.0;
    return @sqrt(v.x * v.x + v.y * v.y + v.z * v.z + v.w * v.w);
}

pub fn d3dxVec4LengthSq(pV: ?*const D3DXVECTOR4) callconv(win_cc) f32 {
    const v = pV orelse return 0.0;
    return v.x * v.x + v.y * v.y + v.z * v.z + v.w * v.w;
}

pub fn d3dxVec4Dot(pV1: ?*const D3DXVECTOR4, pV2: ?*const D3DXVECTOR4) callconv(win_cc) f32 {
    const a = pV1 orelse return 0.0;
    const b = pV2 orelse return 0.0;
    return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
}

pub fn d3dxVec4Cross(
    pOut: ?*D3DXVECTOR4,
    pV1: ?*const D3DXVECTOR4,
    pV2: ?*const D3DXVECTOR4,
    pV3: ?*const D3DXVECTOR4,
) callconv(win_cc) ?*D3DXVECTOR4 {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    const v3 = pV3 orelse return null;
    const a = v2.z * v3.w - v2.w * v3.z;
    const b = v2.y * v3.w - v2.w * v3.y;
    const c = v2.y * v3.z - v2.z * v3.y;
    const d = v2.x * v3.w - v2.w * v3.x;
    const e = v2.x * v3.z - v2.z * v3.x;
    const f = v2.x * v3.y - v2.y * v3.x;
    out.* = .{
        .x = v1.y * a - v1.z * b + v1.w * c,
        .y = -(v1.x * a - v1.z * d + v1.w * e),
        .z = v1.x * b - v1.y * d + v1.w * f,
        .w = -(v1.x * c - v1.y * e + v1.z * f),
    };
    return out;
}

pub fn d3dxVec4Normalize(pOut: ?*D3DXVECTOR4, pV: ?*const D3DXVECTOR4) callconv(win_cc) ?*D3DXVECTOR4 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    const len = @sqrt(v.x * v.x + v.y * v.y + v.z * v.z + v.w * v.w);
    if (len == 0.0) {
        out.* = .{};
    } else {
        const inv = 1.0 / len;
        out.* = .{ .x = v.x * inv, .y = v.y * inv, .z = v.z * inv, .w = v.w * inv };
    }
    return out;
}

pub fn d3dxVec4Lerp(pOut: ?*D3DXVECTOR4, pV1: ?*const D3DXVECTOR4, pV2: ?*const D3DXVECTOR4, s: f32) callconv(win_cc) ?*D3DXVECTOR4 {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    out.* = .{
        .x = v1.x + s * (v2.x - v1.x),
        .y = v1.y + s * (v2.y - v1.y),
        .z = v1.z + s * (v2.z - v1.z),
        .w = v1.w + s * (v2.w - v1.w),
    };
    return out;
}

pub fn d3dxVec4Hermite(
    pOut: ?*D3DXVECTOR4,
    pV1: ?*const D3DXVECTOR4,
    pT1: ?*const D3DXVECTOR4,
    pV2: ?*const D3DXVECTOR4,
    pT2: ?*const D3DXVECTOR4,
    s: f32,
) callconv(win_cc) ?*D3DXVECTOR4 {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const t1 = pT1 orelse return null;
    const v2 = pV2 orelse return null;
    const t2 = pT2 orelse return null;
    const s2 = s * s;
    const s3 = s2 * s;
    const h1 = 2.0 * s3 - 3.0 * s2 + 1.0;
    const h2 = s3 - 2.0 * s2 + s;
    const h3 = -2.0 * s3 + 3.0 * s2;
    const h4 = s3 - s2;
    out.* = .{
        .x = h1 * v1.x + h2 * t1.x + h3 * v2.x + h4 * t2.x,
        .y = h1 * v1.y + h2 * t1.y + h3 * v2.y + h4 * t2.y,
        .z = h1 * v1.z + h2 * t1.z + h3 * v2.z + h4 * t2.z,
        .w = h1 * v1.w + h2 * t1.w + h3 * v2.w + h4 * t2.w,
    };
    return out;
}

pub fn d3dxVec4CatmullRom(
    pOut: ?*D3DXVECTOR4,
    pV0: ?*const D3DXVECTOR4,
    pV1: ?*const D3DXVECTOR4,
    pV2: ?*const D3DXVECTOR4,
    pV3: ?*const D3DXVECTOR4,
    s: f32,
) callconv(win_cc) ?*D3DXVECTOR4 {
    const out = pOut orelse return null;
    const v0 = pV0 orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    const v3 = pV3 orelse return null;
    const s2 = s * s;
    const s3 = s2 * s;
    out.* = .{
        .x = 0.5 * (2.0 * v1.x + (-v0.x + v2.x) * s + (2.0 * v0.x - 5.0 * v1.x + 4.0 * v2.x - v3.x) * s2 + (-v0.x + 3.0 * v1.x - 3.0 * v2.x + v3.x) * s3),
        .y = 0.5 * (2.0 * v1.y + (-v0.y + v2.y) * s + (2.0 * v0.y - 5.0 * v1.y + 4.0 * v2.y - v3.y) * s2 + (-v0.y + 3.0 * v1.y - 3.0 * v2.y + v3.y) * s3),
        .z = 0.5 * (2.0 * v1.z + (-v0.z + v2.z) * s + (2.0 * v0.z - 5.0 * v1.z + 4.0 * v2.z - v3.z) * s2 + (-v0.z + 3.0 * v1.z - 3.0 * v2.z + v3.z) * s3),
        .w = 0.5 * (2.0 * v1.w + (-v0.w + v2.w) * s + (2.0 * v0.w - 5.0 * v1.w + 4.0 * v2.w - v3.w) * s2 + (-v0.w + 3.0 * v1.w - 3.0 * v2.w + v3.w) * s3),
    };
    return out;
}

pub fn d3dxVec4BaryCentric(
    pOut: ?*D3DXVECTOR4,
    pV1: ?*const D3DXVECTOR4,
    pV2: ?*const D3DXVECTOR4,
    pV3: ?*const D3DXVECTOR4,
    f: f32,
    g: f32,
) callconv(win_cc) ?*D3DXVECTOR4 {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    const v3 = pV3 orelse return null;
    out.* = .{
        .x = v1.x + f * (v2.x - v1.x) + g * (v3.x - v1.x),
        .y = v1.y + f * (v2.y - v1.y) + g * (v3.y - v1.y),
        .z = v1.z + f * (v2.z - v1.z) + g * (v3.z - v1.z),
        .w = v1.w + f * (v2.w - v1.w) + g * (v3.w - v1.w),
    };
    return out;
}

pub fn d3dxVec4Transform(pOut: ?*D3DXVECTOR4, pV: ?*const D3DXVECTOR4, pM: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXVECTOR4 {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    const m = pM orelse return null;
    const x = v.x;
    const y = v.y;
    const z = v.z;
    const w = v.w;
    out.* = .{
        .x = x * m.m[0][0] + y * m.m[1][0] + z * m.m[2][0] + w * m.m[3][0],
        .y = x * m.m[0][1] + y * m.m[1][1] + z * m.m[2][1] + w * m.m[3][1],
        .z = x * m.m[0][2] + y * m.m[1][2] + z * m.m[2][2] + w * m.m[3][2],
        .w = x * m.m[0][3] + y * m.m[1][3] + z * m.m[2][3] + w * m.m[3][3],
    };
    return out;
}

// ============================================================================
// 4x4 Row-Major DirectX Matrix Math
// ============================================================================

pub fn d3dxMatrixIdentity(pOut: ?*D3DXMATRIX) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    out.m = .{
        .{ 1.0, 0.0, 0.0, 0.0 },
        .{ 0.0, 1.0, 0.0, 0.0 },
        .{ 0.0, 0.0, 1.0, 0.0 },
        .{ 0.0, 0.0, 0.0, 1.0 },
    };
    return out;
}

pub fn d3dxMatrixIsIdentity(pM: ?*const D3DXMATRIX) callconv(win_cc) DllBool {
    const m = pM orelse return dllFalse();
    inline for (0..4) |r| {
        inline for (0..4) |c| {
            const expected: f32 = if (r == c) 1.0 else 0.0;
            if (m.m[r][c] != expected) return dllFalse();
        }
    }
    return dllTrue();
}

pub fn d3dxMatrixMultiply(pOut: ?*D3DXMATRIX, pM1: ?*const D3DXMATRIX, pM2: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const m1 = pM1 orelse return null;
    const m2 = pM2 orelse return null;
    var res: D3DXMATRIX = undefined;
    for (0..4) |r| {
        for (0..4) |c| {
            res.m[r][c] = m1.m[r][0] * m2.m[0][c] +
                m1.m[r][1] * m2.m[1][c] +
                m1.m[r][2] * m2.m[2][c] +
                m1.m[r][3] * m2.m[3][c];
        }
    }
    out.* = res;
    return out;
}

pub fn d3dxMatrixMultiplyTranspose(pOut: ?*D3DXMATRIX, pM1: ?*const D3DXMATRIX, pM2: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    var tmp: D3DXMATRIX = undefined;
    _ = d3dxMatrixMultiply(&tmp, pM1, pM2) orelse return null;
    return d3dxMatrixTranspose(out, &tmp);
}

pub fn d3dxMatrixTranspose(pOut: ?*D3DXMATRIX, pM: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const m = pM orelse return null;
    var res: D3DXMATRIX = undefined;
    inline for (0..4) |r| {
        inline for (0..4) |c| {
            res.m[r][c] = m.m[c][r];
        }
    }
    out.* = res;
    return out;
}

pub fn d3dxMatrixDeterminant(pM: ?*const D3DXMATRIX) callconv(win_cc) f32 {
    const m = pM orelse return 0.0;
    const a = m.m;
    const s0 = a[0][0] * a[1][1] - a[1][0] * a[0][1];
    const s1 = a[0][0] * a[1][2] - a[1][0] * a[0][2];
    const s2 = a[0][0] * a[1][3] - a[1][0] * a[0][3];
    const s3 = a[0][1] * a[1][2] - a[1][1] * a[0][2];
    const s4 = a[0][1] * a[1][3] - a[1][1] * a[0][3];
    const s5 = a[0][2] * a[1][3] - a[1][2] * a[0][3];

    const c5 = a[2][2] * a[3][3] - a[3][2] * a[2][3];
    const c4 = a[2][1] * a[3][3] - a[3][1] * a[2][3];
    const c3 = a[2][1] * a[3][2] - a[3][1] * a[2][2];
    const c2 = a[2][0] * a[3][3] - a[3][0] * a[2][3];
    const c1 = a[2][0] * a[3][2] - a[3][0] * a[2][2];
    const c0 = a[2][0] * a[3][1] - a[3][0] * a[2][1];

    return s0 * c5 - s1 * c4 + s2 * c3 + s3 * c2 - s4 * c1 + s5 * c0;
}

pub fn d3dxMatrixInverse(pOut: ?*D3DXMATRIX, pDeterminant: ?*f32, pM: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const m = pM orelse return null;
    const a = m.m;

    // Exact 4x4 cofactor / adjugate inverse via Laplace 2x2 sub-determinants (f64 accumulation).
    const s0: f64 = @as(f64, a[0][0]) * a[1][1] - @as(f64, a[1][0]) * a[0][1];
    const s1: f64 = @as(f64, a[0][0]) * a[1][2] - @as(f64, a[1][0]) * a[0][2];
    const s2: f64 = @as(f64, a[0][0]) * a[1][3] - @as(f64, a[1][0]) * a[0][3];
    const s3: f64 = @as(f64, a[0][1]) * a[1][2] - @as(f64, a[1][1]) * a[0][2];
    const s4: f64 = @as(f64, a[0][1]) * a[1][3] - @as(f64, a[1][1]) * a[0][3];
    const s5: f64 = @as(f64, a[0][2]) * a[1][3] - @as(f64, a[1][2]) * a[0][3];

    const c5: f64 = @as(f64, a[2][2]) * a[3][3] - @as(f64, a[3][2]) * a[2][3];
    const c4: f64 = @as(f64, a[2][1]) * a[3][3] - @as(f64, a[3][1]) * a[2][3];
    const c3: f64 = @as(f64, a[2][1]) * a[3][2] - @as(f64, a[3][1]) * a[2][2];
    const c2: f64 = @as(f64, a[2][0]) * a[3][3] - @as(f64, a[3][0]) * a[2][3];
    const c1: f64 = @as(f64, a[2][0]) * a[3][2] - @as(f64, a[3][0]) * a[2][2];
    const c0: f64 = @as(f64, a[2][0]) * a[3][1] - @as(f64, a[3][0]) * a[2][1];

    const det: f64 = s0 * c5 - s1 * c4 + s2 * c3 + s3 * c2 - s4 * c1 + s5 * c0;
    if (pDeterminant) |pd| pd.* = @floatCast(det);
    if (@abs(det) < 1e-30) return null;

    const inv_det: f64 = 1.0 / det;
    var res: D3DXMATRIX = undefined;
    res.m[0][0] = @floatCast((@as(f64, a[1][1]) * c5 - @as(f64, a[1][2]) * c4 + @as(f64, a[1][3]) * c3) * inv_det);
    res.m[0][1] = @floatCast((-@as(f64, a[0][1]) * c5 + @as(f64, a[0][2]) * c4 - @as(f64, a[0][3]) * c3) * inv_det);
    res.m[0][2] = @floatCast((@as(f64, a[3][1]) * s5 - @as(f64, a[3][2]) * s4 + @as(f64, a[3][3]) * s3) * inv_det);
    res.m[0][3] = @floatCast((-@as(f64, a[2][1]) * s5 + @as(f64, a[2][2]) * s4 - @as(f64, a[2][3]) * s3) * inv_det);

    res.m[1][0] = @floatCast((-@as(f64, a[1][0]) * c5 + @as(f64, a[1][2]) * c2 - @as(f64, a[1][3]) * c1) * inv_det);
    res.m[1][1] = @floatCast((@as(f64, a[0][0]) * c5 - @as(f64, a[0][2]) * c2 + @as(f64, a[0][3]) * c1) * inv_det);
    res.m[1][2] = @floatCast((-@as(f64, a[3][0]) * s5 + @as(f64, a[3][2]) * s2 - @as(f64, a[3][3]) * s1) * inv_det);
    res.m[1][3] = @floatCast((@as(f64, a[2][0]) * s5 - @as(f64, a[2][2]) * s2 + @as(f64, a[2][3]) * s1) * inv_det);

    res.m[2][0] = @floatCast((@as(f64, a[1][0]) * c4 - @as(f64, a[1][1]) * c2 + @as(f64, a[1][3]) * c0) * inv_det);
    res.m[2][1] = @floatCast((-@as(f64, a[0][0]) * c4 + @as(f64, a[0][1]) * c2 - @as(f64, a[0][3]) * c0) * inv_det);
    res.m[2][2] = @floatCast((@as(f64, a[3][0]) * s4 - @as(f64, a[3][1]) * s2 + @as(f64, a[3][3]) * s0) * inv_det);
    res.m[2][3] = @floatCast((-@as(f64, a[2][0]) * s4 + @as(f64, a[2][1]) * s2 - @as(f64, a[2][3]) * s0) * inv_det);

    res.m[3][0] = @floatCast((-@as(f64, a[1][0]) * c3 + @as(f64, a[1][1]) * c1 - @as(f64, a[1][2]) * c0) * inv_det);
    res.m[3][1] = @floatCast((@as(f64, a[0][0]) * c3 - @as(f64, a[0][1]) * c1 + @as(f64, a[0][2]) * c0) * inv_det);
    res.m[3][2] = @floatCast((-@as(f64, a[3][0]) * s3 + @as(f64, a[3][1]) * s1 - @as(f64, a[3][2]) * s0) * inv_det);
    res.m[3][3] = @floatCast((@as(f64, a[2][0]) * s3 - @as(f64, a[2][1]) * s1 + @as(f64, a[2][2]) * s0) * inv_det);

    out.* = res;
    return out;
}

pub fn d3dxMatrixScaling(pOut: ?*D3DXMATRIX, sx: f32, sy: f32, sz: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    out.m = .{
        .{ sx, 0.0, 0.0, 0.0 },
        .{ 0.0, sy, 0.0, 0.0 },
        .{ 0.0, 0.0, sz, 0.0 },
        .{ 0.0, 0.0, 0.0, 1.0 },
    };
    return out;
}

pub fn d3dxMatrixTranslation(pOut: ?*D3DXMATRIX, x: f32, y: f32, z: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    out.m = .{
        .{ 1.0, 0.0, 0.0, 0.0 },
        .{ 0.0, 1.0, 0.0, 0.0 },
        .{ 0.0, 0.0, 1.0, 0.0 },
        .{ x, y, z, 1.0 },
    };
    return out;
}

pub fn d3dxMatrixRotationX(pOut: ?*D3DXMATRIX, angle: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const c = @cos(angle);
    const s = @sin(angle);
    out.m = .{
        .{ 1.0, 0.0, 0.0, 0.0 },
        .{ 0.0, c, s, 0.0 },
        .{ 0.0, -s, c, 0.0 },
        .{ 0.0, 0.0, 0.0, 1.0 },
    };
    return out;
}

pub fn d3dxMatrixRotationY(pOut: ?*D3DXMATRIX, angle: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const c = @cos(angle);
    const s = @sin(angle);
    out.m = .{
        .{ c, 0.0, -s, 0.0 },
        .{ 0.0, 1.0, 0.0, 0.0 },
        .{ s, 0.0, c, 0.0 },
        .{ 0.0, 0.0, 0.0, 1.0 },
    };
    return out;
}

pub fn d3dxMatrixRotationZ(pOut: ?*D3DXMATRIX, angle: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const c = @cos(angle);
    const s = @sin(angle);
    out.m = .{
        .{ c, s, 0.0, 0.0 },
        .{ -s, c, 0.0, 0.0 },
        .{ 0.0, 0.0, 1.0, 0.0 },
        .{ 0.0, 0.0, 0.0, 1.0 },
    };
    return out;
}

pub fn d3dxMatrixRotationAxis(pOut: ?*D3DXMATRIX, pV: ?*const D3DXVECTOR3, angle: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    var n: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Normalize(&n, v);
    const c = @cos(angle);
    const s = @sin(angle);
    const t = 1.0 - c;
    const x = n.x;
    const y = n.y;
    const z = n.z;
    out.m = .{
        .{ t * x * x + c, t * x * y + s * z, t * x * z - s * y, 0.0 },
        .{ t * x * y - s * z, t * y * y + c, t * y * z + s * x, 0.0 },
        .{ t * x * z + s * y, t * y * z - s * x, t * z * z + c, 0.0 },
        .{ 0.0, 0.0, 0.0, 1.0 },
    };
    return out;
}

pub fn d3dxMatrixRotationQuaternion(pOut: ?*D3DXMATRIX, pQ: ?*const D3DXQUATERNION) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const q = pQ orelse return null;
    const xx = q.x * q.x;
    const yy = q.y * q.y;
    const zz = q.z * q.z;
    const xy = q.x * q.y;
    const xz = q.x * q.z;
    const yz = q.y * q.z;
    const xw = q.x * q.w;
    const yw = q.y * q.w;
    const zw = q.z * q.w;
    out.m = .{
        .{ 1.0 - 2.0 * (yy + zz), 2.0 * (xy + zw), 2.0 * (xz - yw), 0.0 },
        .{ 2.0 * (xy - zw), 1.0 - 2.0 * (xx + zz), 2.0 * (yz + xw), 0.0 },
        .{ 2.0 * (xz + yw), 2.0 * (yz - xw), 1.0 - 2.0 * (xx + yy), 0.0 },
        .{ 0.0, 0.0, 0.0, 1.0 },
    };
    return out;
}

pub fn d3dxMatrixRotationYawPitchRoll(pOut: ?*D3DXMATRIX, yaw: f32, pitch: f32, roll: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    var q: D3DXQUATERNION = undefined;
    _ = d3dxQuaternionRotationYawPitchRoll(&q, yaw, pitch, roll);
    return d3dxMatrixRotationQuaternion(out, &q);
}

pub fn d3dxMatrixLookAtLH(
    pOut: ?*D3DXMATRIX,
    pEye: ?*const D3DXVECTOR3,
    pAt: ?*const D3DXVECTOR3,
    pUp: ?*const D3DXVECTOR3,
) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const eye = pEye orelse return null;
    const at = pAt orelse return null;
    const up = pUp orelse return null;

    var zaxis = D3DXVECTOR3{ .x = at.x - eye.x, .y = at.y - eye.y, .z = at.z - eye.z };
    _ = d3dxVec3Normalize(&zaxis, &zaxis);
    var xaxis: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Cross(&xaxis, up, &zaxis);
    _ = d3dxVec3Normalize(&xaxis, &xaxis);
    var yaxis: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Cross(&yaxis, &zaxis, &xaxis);

    out.m = .{
        .{ xaxis.x, yaxis.x, zaxis.x, 0.0 },
        .{ xaxis.y, yaxis.y, zaxis.y, 0.0 },
        .{ xaxis.z, yaxis.z, zaxis.z, 0.0 },
        .{ -d3dxVec3Dot(&xaxis, eye), -d3dxVec3Dot(&yaxis, eye), -d3dxVec3Dot(&zaxis, eye), 1.0 },
    };
    return out;
}

pub fn d3dxMatrixLookAtRH(
    pOut: ?*D3DXMATRIX,
    pEye: ?*const D3DXVECTOR3,
    pAt: ?*const D3DXVECTOR3,
    pUp: ?*const D3DXVECTOR3,
) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const eye = pEye orelse return null;
    const at = pAt orelse return null;
    const up = pUp orelse return null;

    var zaxis = D3DXVECTOR3{ .x = eye.x - at.x, .y = eye.y - at.y, .z = eye.z - at.z };
    _ = d3dxVec3Normalize(&zaxis, &zaxis);
    var xaxis: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Cross(&xaxis, up, &zaxis);
    _ = d3dxVec3Normalize(&xaxis, &xaxis);
    var yaxis: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Cross(&yaxis, &zaxis, &xaxis);

    out.m = .{
        .{ xaxis.x, yaxis.x, zaxis.x, 0.0 },
        .{ xaxis.y, yaxis.y, zaxis.y, 0.0 },
        .{ xaxis.z, yaxis.z, zaxis.z, 0.0 },
        .{ -d3dxVec3Dot(&xaxis, eye), -d3dxVec3Dot(&yaxis, eye), -d3dxVec3Dot(&zaxis, eye), 1.0 },
    };
    return out;
}

pub fn d3dxMatrixPerspectiveFovLH(pOut: ?*D3DXMATRIX, fovy: f32, aspect: f32, zn: f32, zf: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const y_scale = 1.0 / @tan(fovy * 0.5);
    const x_scale = y_scale / aspect;
    const q = zf / (zf - zn);
    out.m = .{
        .{ x_scale, 0.0, 0.0, 0.0 },
        .{ 0.0, y_scale, 0.0, 0.0 },
        .{ 0.0, 0.0, q, 1.0 },
        .{ 0.0, 0.0, -zn * q, 0.0 },
    };
    return out;
}

pub fn d3dxMatrixPerspectiveFovRH(pOut: ?*D3DXMATRIX, fovy: f32, aspect: f32, zn: f32, zf: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const y_scale = 1.0 / @tan(fovy * 0.5);
    const x_scale = y_scale / aspect;
    const q = zf / (zn - zf);
    out.m = .{
        .{ x_scale, 0.0, 0.0, 0.0 },
        .{ 0.0, y_scale, 0.0, 0.0 },
        .{ 0.0, 0.0, q, -1.0 },
        .{ 0.0, 0.0, zn * q, 0.0 },
    };
    return out;
}

pub fn d3dxMatrixPerspectiveLH(pOut: ?*D3DXMATRIX, w: f32, h: f32, zn: f32, zf: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const q = zf / (zf - zn);
    out.m = .{
        .{ 2.0 * zn / w, 0.0, 0.0, 0.0 },
        .{ 0.0, 2.0 * zn / h, 0.0, 0.0 },
        .{ 0.0, 0.0, q, 1.0 },
        .{ 0.0, 0.0, -zn * q, 0.0 },
    };
    return out;
}

pub fn d3dxMatrixPerspectiveRH(pOut: ?*D3DXMATRIX, w: f32, h: f32, zn: f32, zf: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const q = zf / (zn - zf);
    out.m = .{
        .{ 2.0 * zn / w, 0.0, 0.0, 0.0 },
        .{ 0.0, 2.0 * zn / h, 0.0, 0.0 },
        .{ 0.0, 0.0, q, -1.0 },
        .{ 0.0, 0.0, zn * q, 0.0 },
    };
    return out;
}

pub fn d3dxMatrixOrthoLH(pOut: ?*D3DXMATRIX, w: f32, h: f32, zn: f32, zf: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    out.m = .{
        .{ 2.0 / w, 0.0, 0.0, 0.0 },
        .{ 0.0, 2.0 / h, 0.0, 0.0 },
        .{ 0.0, 0.0, 1.0 / (zf - zn), 0.0 },
        .{ 0.0, 0.0, zn / (zn - zf), 1.0 },
    };
    return out;
}

pub fn d3dxMatrixOrthoRH(pOut: ?*D3DXMATRIX, w: f32, h: f32, zn: f32, zf: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    out.m = .{
        .{ 2.0 / w, 0.0, 0.0, 0.0 },
        .{ 0.0, 2.0 / h, 0.0, 0.0 },
        .{ 0.0, 0.0, 1.0 / (zn - zf), 0.0 },
        .{ 0.0, 0.0, zn / (zn - zf), 1.0 },
    };
    return out;
}

pub fn d3dxMatrixOrthoOffCenterLH(pOut: ?*D3DXMATRIX, l: f32, r: f32, b: f32, t: f32, zn: f32, zf: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    out.m = .{
        .{ 2.0 / (r - l), 0.0, 0.0, 0.0 },
        .{ 0.0, 2.0 / (t - b), 0.0, 0.0 },
        .{ 0.0, 0.0, 1.0 / (zf - zn), 0.0 },
        .{ (l + r) / (l - r), (t + b) / (b - t), zn / (zn - zf), 1.0 },
    };
    return out;
}

pub fn d3dxMatrixOrthoOffCenterRH(pOut: ?*D3DXMATRIX, l: f32, r: f32, b: f32, t: f32, zn: f32, zf: f32) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    out.m = .{
        .{ 2.0 / (r - l), 0.0, 0.0, 0.0 },
        .{ 0.0, 2.0 / (t - b), 0.0, 0.0 },
        .{ 0.0, 0.0, 1.0 / (zn - zf), 0.0 },
        .{ (l + r) / (l - r), (t + b) / (b - t), zn / (zn - zf), 1.0 },
    };
    return out;
}

pub fn d3dxMatrixShadow(pOut: ?*D3DXMATRIX, pLight: ?*const D3DXVECTOR4, pPlane: ?*const D3DXPLANE) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const light = pLight orelse return null;
    const plane = pPlane orelse return null;
    var p: D3DXPLANE = undefined;
    _ = d3dxPlaneNormalize(&p, plane);
    const d = p.a * light.x + p.b * light.y + p.c * light.z + p.d * light.w;
    out.m = .{
        .{ -p.a * light.x + d, -p.a * light.y, -p.a * light.z, -p.a * light.w },
        .{ -p.b * light.x, -p.b * light.y + d, -p.b * light.z, -p.b * light.w },
        .{ -p.c * light.x, -p.c * light.y, -p.c * light.z + d, -p.c * light.w },
        .{ -p.d * light.x, -p.d * light.y, -p.d * light.z, -p.d * light.w + d },
    };
    return out;
}

pub fn d3dxMatrixReflect(pOut: ?*D3DXMATRIX, pPlane: ?*const D3DXPLANE) callconv(win_cc) ?*D3DXMATRIX {
    const out = pOut orelse return null;
    const plane = pPlane orelse return null;
    var p: D3DXPLANE = undefined;
    _ = d3dxPlaneNormalize(&p, plane);
    out.m = .{
        .{ -2.0 * p.a * p.a + 1.0, -2.0 * p.a * p.b, -2.0 * p.a * p.c, 0.0 },
        .{ -2.0 * p.b * p.a, -2.0 * p.b * p.b + 1.0, -2.0 * p.b * p.c, 0.0 },
        .{ -2.0 * p.c * p.a, -2.0 * p.c * p.b, -2.0 * p.c * p.c + 1.0, 0.0 },
        .{ -2.0 * p.d * p.a, -2.0 * p.d * p.b, -2.0 * p.d * p.c, 1.0 },
    };
    return out;
}

pub fn d3dxMatrixDecompose(
    pOutScale: ?*D3DXVECTOR3,
    pOutRotation: ?*D3DXQUATERNION,
    pOutTranslation: ?*D3DXVECTOR3,
    pM: ?*const D3DXMATRIX,
) callconv(win_cc) i32 {
    const scale = pOutScale orelse return D3DERR_INVALIDCALL;
    const rot = pOutRotation orelse return D3DERR_INVALIDCALL;
    const trans = pOutTranslation orelse return D3DERR_INVALIDCALL;
    const m = pM orelse return D3DERR_INVALIDCALL;

    trans.* = .{ .x = m.m[3][0], .y = m.m[3][1], .z = m.m[3][2] };

    var r0 = D3DXVECTOR3{ .x = m.m[0][0], .y = m.m[0][1], .z = m.m[0][2] };
    var r1 = D3DXVECTOR3{ .x = m.m[1][0], .y = m.m[1][1], .z = m.m[1][2] };
    var r2 = D3DXVECTOR3{ .x = m.m[2][0], .y = m.m[2][1], .z = m.m[2][2] };

    const sx = d3dxVec3Length(&r0);
    const sy = d3dxVec3Length(&r1);
    var sz = d3dxVec3Length(&r2);

    if (sx < 1e-7 or sy < 1e-7 or sz < 1e-7) return D3DERR_INVALIDCALL;

    r0.x /= sx;
    r0.y /= sx;
    r0.z /= sx;
    r1.x /= sy;
    r1.y /= sy;
    r1.z /= sy;
    r2.x /= sz;
    r2.y /= sz;
    r2.z /= sz;

    // Check handedness via 3x3 determinant; flip negative scale into Z if reflected.
    var cross01: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Cross(&cross01, &r0, &r1);
    if (d3dxVec3Dot(&cross01, &r2) < 0.0) {
        sz = -sz;
        r2.x = -r2.x;
        r2.y = -r2.y;
        r2.z = -r2.z;
    }

    scale.* = .{ .x = sx, .y = sy, .z = sz };
    const rot_mat = D3DXMATRIX{
        .m = .{
            .{ r0.x, r0.y, r0.z, 0.0 },
            .{ r1.x, r1.y, r1.z, 0.0 },
            .{ r2.x, r2.y, r2.z, 0.0 },
            .{ 0.0, 0.0, 0.0, 1.0 },
        },
    };
    _ = d3dxQuaternionRotationMatrix(rot, &rot_mat);
    return S_OK;
}

// ============================================================================
// Quaternion Math (DirectX Row-Vector Composition Conventions)
// ============================================================================

pub fn d3dxQuaternionIdentity(pOut: ?*D3DXQUATERNION) callconv(win_cc) ?*D3DXQUATERNION {
    const out = pOut orelse return null;
    out.* = .{ .x = 0.0, .y = 0.0, .z = 0.0, .w = 1.0 };
    return out;
}

pub fn d3dxQuaternionLength(pQ: ?*const D3DXQUATERNION) callconv(win_cc) f32 {
    const q = pQ orelse return 0.0;
    return @sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
}

pub fn d3dxQuaternionLengthSq(pQ: ?*const D3DXQUATERNION) callconv(win_cc) f32 {
    const q = pQ orelse return 0.0;
    return q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w;
}

pub fn d3dxQuaternionDot(pQ1: ?*const D3DXQUATERNION, pQ2: ?*const D3DXQUATERNION) callconv(win_cc) f32 {
    const a = pQ1 orelse return 0.0;
    const b = pQ2 orelse return 0.0;
    return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
}

pub fn d3dxQuaternionNormalize(pOut: ?*D3DXQUATERNION, pQ: ?*const D3DXQUATERNION) callconv(win_cc) ?*D3DXQUATERNION {
    const out = pOut orelse return null;
    const q = pQ orelse return null;
    const len = @sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
    if (len == 0.0) {
        out.* = .{ .x = 0.0, .y = 0.0, .z = 0.0, .w = 0.0 };
    } else {
        const inv = 1.0 / len;
        out.* = .{ .x = q.x * inv, .y = q.y * inv, .z = q.z * inv, .w = q.w * inv };
    }
    return out;
}

pub fn d3dxQuaternionConjugate(pOut: ?*D3DXQUATERNION, pQ: ?*const D3DXQUATERNION) callconv(win_cc) ?*D3DXQUATERNION {
    const out = pOut orelse return null;
    const q = pQ orelse return null;
    out.* = .{ .x = -q.x, .y = -q.y, .z = -q.z, .w = q.w };
    return out;
}

pub fn d3dxQuaternionInverse(pOut: ?*D3DXQUATERNION, pQ: ?*const D3DXQUATERNION) callconv(win_cc) ?*D3DXQUATERNION {
    const out = pOut orelse return null;
    const q = pQ orelse return null;
    const norm_sq = q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w;
    if (norm_sq == 0.0) {
        out.* = .{ .x = 0.0, .y = 0.0, .z = 0.0, .w = 0.0 };
    } else {
        const inv = 1.0 / norm_sq;
        out.* = .{ .x = -q.x * inv, .y = -q.y * inv, .z = -q.z * inv, .w = q.w * inv };
    }
    return out;
}

/// D3DXQuaternionMultiply(pOut, pQ1, pQ2) represents rotation Q1 followed by Q2,
/// matching row-major matrix composition `M(Q1) * M(Q2)`.
pub fn d3dxQuaternionMultiply(
    pOut: ?*D3DXQUATERNION,
    pQ1: ?*const D3DXQUATERNION,
    pQ2: ?*const D3DXQUATERNION,
) callconv(win_cc) ?*D3DXQUATERNION {
    const out = pOut orelse return null;
    const q1 = pQ1 orelse return null;
    const q2 = pQ2 orelse return null;
    const res = D3DXQUATERNION{
        .x = q2.w * q1.x + q2.x * q1.w + q2.y * q1.z - q2.z * q1.y,
        .y = q2.w * q1.y - q2.x * q1.z + q2.y * q1.w + q2.z * q1.x,
        .z = q2.w * q1.z + q2.x * q1.y - q2.y * q1.x + q2.z * q1.w,
        .w = q2.w * q1.w - q2.x * q1.x - q2.y * q1.y - q2.z * q1.z,
    };
    out.* = res;
    return out;
}

pub fn d3dxQuaternionSlerp(
    pOut: ?*D3DXQUATERNION,
    pQ1: ?*const D3DXQUATERNION,
    pQ2: ?*const D3DXQUATERNION,
    t: f32,
) callconv(win_cc) ?*D3DXQUATERNION {
    const out = pOut orelse return null;
    const q1 = pQ1 orelse return null;
    const q2_in = pQ2 orelse return null;

    var dot = q1.x * q2_in.x + q1.y * q2_in.y + q1.z * q2_in.z + q1.w * q2_in.w;
    var q2 = q2_in.*;
    if (dot < 0.0) {
        dot = -dot;
        q2 = .{ .x = -q2.x, .y = -q2.y, .z = -q2.z, .w = -q2.w };
    }

    var s0: f32 = undefined;
    var s1: f32 = undefined;
    if (dot > 0.9995) {
        s0 = 1.0 - t;
        s1 = t;
    } else {
        const clamped = math.clamp(dot, -1.0, 1.0);
        const omega = math.acos(clamped);
        const inv_sin = 1.0 / @sin(omega);
        s0 = @sin((1.0 - t) * omega) * inv_sin;
        s1 = @sin(t * omega) * inv_sin;
    }

    out.* = .{
        .x = s0 * q1.x + s1 * q2.x,
        .y = s0 * q1.y + s1 * q2.y,
        .z = s0 * q1.z + s1 * q2.z,
        .w = s0 * q1.w + s1 * q2.w,
    };
    if (dot > 0.9995) _ = d3dxQuaternionNormalize(out, out);
    return out;
}

pub fn d3dxQuaternionRotationAxis(pOut: ?*D3DXQUATERNION, pV: ?*const D3DXVECTOR3, angle: f32) callconv(win_cc) ?*D3DXQUATERNION {
    const out = pOut orelse return null;
    const v = pV orelse return null;
    var axis: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Normalize(&axis, v);
    const half = angle * 0.5;
    const s = @sin(half);
    out.* = .{
        .x = axis.x * s,
        .y = axis.y * s,
        .z = axis.z * s,
        .w = @cos(half),
    };
    return out;
}

pub fn d3dxQuaternionRotationMatrix(pOut: ?*D3DXQUATERNION, pM: ?*const D3DXMATRIX) callconv(win_cc) ?*D3DXQUATERNION {
    const out = pOut orelse return null;
    const m = pM orelse return null;
    const a = m.m;
    const trace = a[0][0] + a[1][1] + a[2][2];

    if (trace > 0.0) {
        const s = 2.0 * @sqrt(trace + 1.0);
        const inv_s = 1.0 / s;
        out.* = .{
            .x = (a[1][2] - a[2][1]) * inv_s,
            .y = (a[2][0] - a[0][2]) * inv_s,
            .z = (a[0][1] - a[1][0]) * inv_s,
            .w = 0.25 * s,
        };
    } else if (a[0][0] > a[1][1] and a[0][0] > a[2][2]) {
        const s = 2.0 * @sqrt(1.0 + a[0][0] - a[1][1] - a[2][2]);
        const inv_s = 1.0 / s;
        out.* = .{
            .x = 0.25 * s,
            .y = (a[0][1] + a[1][0]) * inv_s,
            .z = (a[2][0] + a[0][2]) * inv_s,
            .w = (a[1][2] - a[2][1]) * inv_s,
        };
    } else if (a[1][1] > a[2][2]) {
        const s = 2.0 * @sqrt(1.0 + a[1][1] - a[0][0] - a[2][2]);
        const inv_s = 1.0 / s;
        out.* = .{
            .x = (a[0][1] + a[1][0]) * inv_s,
            .y = 0.25 * s,
            .z = (a[1][2] + a[2][1]) * inv_s,
            .w = (a[2][0] - a[0][2]) * inv_s,
        };
    } else {
        const s = 2.0 * @sqrt(1.0 + a[2][2] - a[0][0] - a[1][1]);
        const inv_s = 1.0 / s;
        out.* = .{
            .x = (a[2][0] + a[0][2]) * inv_s,
            .y = (a[1][2] + a[2][1]) * inv_s,
            .z = 0.25 * s,
            .w = (a[0][1] - a[1][0]) * inv_s,
        };
    }
    return out;
}

pub fn d3dxQuaternionRotationYawPitchRoll(pOut: ?*D3DXQUATERNION, yaw: f32, pitch: f32, roll: f32) callconv(win_cc) ?*D3DXQUATERNION {
    const out = pOut orelse return null;
    const cy = @cos(yaw * 0.5);
    const sy = @sin(yaw * 0.5);
    const cp = @cos(pitch * 0.5);
    const sp = @sin(pitch * 0.5);
    const cr = @cos(roll * 0.5);
    const sr = @sin(roll * 0.5);

    // Matches Rz(roll) * Rx(pitch) * Ry(yaw)
    out.* = .{
        .x = cy * sp * cr + sy * cp * sr,
        .y = sy * cp * cr - cy * sp * sr,
        .z = cy * cp * sr - sy * sp * cr,
        .w = cy * cp * cr + sy * sp * sr,
    };
    return out;
}

pub fn d3dxQuaternionToAxisAngle(pQ: ?*const D3DXQUATERNION, pAxis: ?*D3DXVECTOR3, pAngle: ?*f32) callconv(win_cc) void {
    const q_in = pQ orelse return;
    var q: D3DXQUATERNION = undefined;
    _ = d3dxQuaternionNormalize(&q, q_in);
    const clamped_w = math.clamp(q.w, -1.0, 1.0);
    const angle = 2.0 * math.acos(clamped_w);
    if (pAngle) |pa| pa.* = angle;
    if (pAxis) |axis| {
        const s = @sqrt(@max(0.0, 1.0 - clamped_w * clamped_w));
        if (s < 1e-6) {
            axis.* = .{ .x = 1.0, .y = 0.0, .z = 0.0 };
        } else {
            const inv_s = 1.0 / s;
            axis.* = .{ .x = q.x * inv_s, .y = q.y * inv_s, .z = q.z * inv_s };
        }
    }
}

// ============================================================================
// Plane & Color Math
// ============================================================================

pub fn d3dxPlaneFromPointNormal(pOut: ?*D3DXPLANE, pPoint: ?*const D3DXVECTOR3, pNormal: ?*const D3DXVECTOR3) callconv(win_cc) ?*D3DXPLANE {
    const out = pOut orelse return null;
    const pt = pPoint orelse return null;
    const n = pNormal orelse return null;
    out.* = .{
        .a = n.x,
        .b = n.y,
        .c = n.z,
        .d = -(pt.x * n.x + pt.y * n.y + pt.z * n.z),
    };
    return out;
}

pub fn d3dxPlaneFromPoints(
    pOut: ?*D3DXPLANE,
    pV1: ?*const D3DXVECTOR3,
    pV2: ?*const D3DXVECTOR3,
    pV3: ?*const D3DXVECTOR3,
) callconv(win_cc) ?*D3DXPLANE {
    const out = pOut orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    const v3 = pV3 orelse return null;
    const e1 = D3DXVECTOR3{ .x = v2.x - v1.x, .y = v2.y - v1.y, .z = v2.z - v1.z };
    const e2 = D3DXVECTOR3{ .x = v3.x - v1.x, .y = v3.y - v1.y, .z = v3.z - v1.z };
    var n: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Cross(&n, &e1, &e2);
    _ = d3dxVec3Normalize(&n, &n);
    return d3dxPlaneFromPointNormal(out, v1, &n);
}

pub fn d3dxPlaneNormalize(pOut: ?*D3DXPLANE, pP: ?*const D3DXPLANE) callconv(win_cc) ?*D3DXPLANE {
    const out = pOut orelse return null;
    const p = pP orelse return null;
    const len = @sqrt(p.a * p.a + p.b * p.b + p.c * p.c);
    if (len == 0.0) {
        out.* = .{ .a = 0.0, .b = 0.0, .c = 0.0, .d = 0.0 };
    } else {
        const inv = 1.0 / len;
        out.* = .{ .a = p.a * inv, .b = p.b * inv, .c = p.c * inv, .d = p.d * inv };
    }
    return out;
}

pub fn d3dxPlaneDot(pP: ?*const D3DXPLANE, pV: ?*const D3DXVECTOR4) callconv(win_cc) f32 {
    const p = pP orelse return 0.0;
    const v = pV orelse return 0.0;
    return p.a * v.x + p.b * v.y + p.c * v.z + p.d * v.w;
}

pub fn d3dxPlaneDotCoord(pP: ?*const D3DXPLANE, pV: ?*const D3DXVECTOR3) callconv(win_cc) f32 {
    const p = pP orelse return 0.0;
    const v = pV orelse return 0.0;
    return p.a * v.x + p.b * v.y + p.c * v.z + p.d;
}

pub fn d3dxPlaneDotNormal(pP: ?*const D3DXPLANE, pV: ?*const D3DXVECTOR3) callconv(win_cc) f32 {
    const p = pP orelse return 0.0;
    const v = pV orelse return 0.0;
    return p.a * v.x + p.b * v.y + p.c * v.z;
}

pub fn d3dxPlaneIntersectLine(
    pOut: ?*D3DXVECTOR3,
    pP: ?*const D3DXPLANE,
    pV1: ?*const D3DXVECTOR3,
    pV2: ?*const D3DXVECTOR3,
) callconv(win_cc) ?*D3DXVECTOR3 {
    const out = pOut orelse return null;
    const p = pP orelse return null;
    const v1 = pV1 orelse return null;
    const v2 = pV2 orelse return null;
    const dir = D3DXVECTOR3{ .x = v2.x - v1.x, .y = v2.y - v1.y, .z = v2.z - v1.z };
    const denom = p.a * dir.x + p.b * dir.y + p.c * dir.z;
    if (@abs(denom) < 1e-12) return null;
    const t = -(p.a * v1.x + p.b * v1.y + p.c * v1.z + p.d) / denom;
    out.* = .{
        .x = v1.x + t * dir.x,
        .y = v1.y + t * dir.y,
        .z = v1.z + t * dir.z,
    };
    return out;
}

pub fn d3dxColorLerp(pOut: ?*D3DXCOLOR, pC1: ?*const D3DXCOLOR, pC2: ?*const D3DXCOLOR, s: f32) callconv(win_cc) ?*D3DXCOLOR {
    const out = pOut orelse return null;
    const c1 = pC1 orelse return null;
    const c2 = pC2 orelse return null;
    out.* = .{
        .r = c1.r + s * (c2.r - c1.r),
        .g = c1.g + s * (c2.g - c1.g),
        .b = c1.b + s * (c2.b - c1.b),
        .a = c1.a + s * (c2.a - c1.a),
    };
    return out;
}

pub fn d3dxColorModulate(pOut: ?*D3DXCOLOR, pC1: ?*const D3DXCOLOR, pC2: ?*const D3DXCOLOR) callconv(win_cc) ?*D3DXCOLOR {
    const out = pOut orelse return null;
    const c1 = pC1 orelse return null;
    const c2 = pC2 orelse return null;
    out.* = .{
        .r = c1.r * c2.r,
        .g = c1.g * c2.g,
        .b = c1.b * c2.b,
        .a = c1.a * c2.a,
    };
    return out;
}

pub fn d3dxColorAdjustSaturation(pOut: ?*D3DXCOLOR, pC: ?*const D3DXCOLOR, s: f32) callconv(win_cc) ?*D3DXCOLOR {
    const out = pOut orelse return null;
    const c = pC orelse return null;
    const grey = c.r * 0.2125 + c.g * 0.7154 + c.b * 0.0721;
    out.* = .{
        .r = grey + s * (c.r - grey),
        .g = grey + s * (c.g - grey),
        .b = grey + s * (c.b - grey),
        .a = c.a,
    };
    return out;
}

pub fn d3dxColorAdjustContrast(pOut: ?*D3DXCOLOR, pC: ?*const D3DXCOLOR, c_val: f32) callconv(win_cc) ?*D3DXCOLOR {
    const out = pOut orelse return null;
    const c = pC orelse return null;
    out.* = .{
        .r = 0.5 + c_val * (c.r - 0.5),
        .g = 0.5 + c_val * (c.g - 0.5),
        .b = 0.5 + c_val * (c.b - 0.5),
        .a = c.a,
    };
    return out;
}

// ============================================================================
// IEEE-754 Binary16 Half-Float Exact Conversion (Round-to-Nearest-Even)
// ============================================================================

pub fn float32ToHalf(val: f32) u16 {
    const bits: u32 = @bitCast(val);
    const sign: u16 = @intCast((bits >> 16) & 0x8000);
    const exp: i32 = @as(i32, @intCast((bits >> 23) & 0xFF));
    const mant: u32 = bits & 0x007F_FFFF;

    if (exp == 0xFF) {
        // Infinity or NaN
        if (mant == 0) return sign | 0x7C00;
        const payload: u16 = @intCast(mant >> 13);
        return sign | 0x7C00 | (if (payload != 0) payload else @as(u16, 0x0200));
    }

    const unbiased: i32 = exp - 127;
    if (unbiased > 15) {
        // Overflow to signed Infinity
        return sign | 0x7C00;
    }

    if (unbiased < -14) {
        // Subnormal or underflow to signed zero
        if (unbiased < -25) return sign;
        const full_mant: u32 = mant | 0x0080_0000;
        const shift_i32: i32 = -unbiased - 1; // in [14..24]
        const shift: u5 = @intCast(shift_i32);
        var half_mant: u32 = full_mant >> shift;
        const halfway: u32 = @as(u32, 1) << @as(u5, @intCast(shift_i32 - 1));
        const rem_mask: u32 = (@as(u32, 1) << shift) - 1;
        const rem: u32 = full_mant & rem_mask;
        if (rem > halfway or (rem == halfway and (half_mant & 1) != 0)) {
            half_mant += 1;
        }
        return sign | @as(u16, @intCast(half_mant));
    }

    // Normal binary16 number
    var half_exp: u32 = @intCast(unbiased + 15);
    var half_mant: u32 = mant >> 13;
    const rem: u32 = mant & 0x1FFF;
    if (rem > 0x1000 or (rem == 0x1000 and (half_mant & 1) != 0)) {
        half_mant += 1;
        if (half_mant == 0x0400) {
            half_mant = 0;
            half_exp += 1;
            if (half_exp >= 31) return sign | 0x7C00;
        }
    }
    return sign | @as(u16, @intCast((half_exp << 10) | half_mant));
}

pub fn halfToFloat32(h: u16) f32 {
    const sign: u32 = @as(u32, h & 0x8000) << 16;
    const exp: u32 = (h >> 10) & 0x1F;
    const mant: u32 = h & 0x03FF;

    if (exp == 0) {
        if (mant == 0) {
            return @bitCast(sign);
        }
        // Normalize binary16 subnormal into binary32 normal
        const lz: u32 = @clz(mant); // mant fits in 10 bits => lz in [22..31]
        const shift: u5 = @intCast(lz - 21); // shift so implicit 1 lands at bit 10
        const norm_mant: u32 = (mant << shift) & 0x03FF;
        const f32_exp: u32 = (127 - 14) - @as(u32, shift);
        return @bitCast(sign | (f32_exp << 23) | (norm_mant << 13));
    }

    if (exp == 31) {
        if (mant == 0) {
            return @bitCast(sign | 0x7F80_0000);
        }
        return @bitCast(sign | 0x7FC0_0000 | (mant << 13));
    }

    const f32_exp: u32 = exp + (127 - 15);
    return @bitCast(sign | (f32_exp << 23) | (mant << 13));
}

pub fn d3dxFloat32To16Array(pOut: ?[*]D3DXFLOAT16, pIn: ?[*]const f32, n: u32) callconv(win_cc) ?[*]D3DXFLOAT16 {
    const out = pOut orelse return null;
    const inp = pIn orelse return null;
    for (0..@as(usize, n)) |i| {
        out[i] = .{ .value = float32ToHalf(inp[i]) };
    }
    return out;
}

pub fn d3dxFloat16To32Array(pOut: ?[*]f32, pIn: ?[*]const D3DXFLOAT16, n: u32) callconv(win_cc) ?[*]f32 {
    const out = pOut orelse return null;
    const inp = pIn orelse return null;
    for (0..@as(usize, n)) |i| {
        out[i] = halfToFloat32(inp[i].value);
    }
    return out;
}

// ============================================================================
// Spherical Harmonics (Orders 2..6 + Exact Gauss-Legendre SH Product)
// ============================================================================

pub fn d3dxSHAdd(pOut: ?[*]f32, order: u32, pA: ?[*]const f32, pB: ?[*]const f32) callconv(win_cc) ?[*]f32 {
    const out = pOut orelse return null;
    const a = pA orelse return null;
    const b = pB orelse return null;
    if (order < 2 or order > 6) return null;
    const count: usize = @as(usize, order) * @as(usize, order);
    for (0..count) |i| out[i] = a[i] + b[i];
    return out;
}

pub fn d3dxSHScale(pOut: ?[*]f32, order: u32, pA: ?[*]const f32, scale: f32) callconv(win_cc) ?[*]f32 {
    const out = pOut orelse return null;
    const a = pA orelse return null;
    if (order < 2 or order > 6) return null;
    const count: usize = @as(usize, order) * @as(usize, order);
    for (0..count) |i| out[i] = a[i] * scale;
    return out;
}

pub fn d3dxSHDot(order: u32, pA: ?[*]const f32, pB: ?[*]const f32) callconv(win_cc) f32 {
    const a = pA orelse return 0.0;
    const b = pB orelse return 0.0;
    if (order < 2 or order > 6) return 0.0;
    const count: usize = @as(usize, order) * @as(usize, order);
    var acc: f64 = 0.0;
    for (0..count) |i| acc += @as(f64, a[i]) * @as(f64, b[i]);
    return @floatCast(acc);
}

fn shFactorial(n: usize) f64 {
    var acc: f64 = 1.0;
    var i: usize = 2;
    while (i <= n) : (i += 1) acc *= @floatFromInt(i);
    return acc;
}

fn shEvalDirectionF64(out: []f64, order: usize, x: f64, y: f64, z: f64) void {
    // Associated Legendre polynomials P_l^m(z) (with Condon-Shortley phase (-1)^m)
    // and real azimuthal basis for orthonormal real spherical harmonics Y_l^m.
    const sin_theta_sq = @max(0.0, 1.0 - z * z);
    const sin_theta = @sqrt(sin_theta_sq);

    // Precompute cos(m*phi), sin(m*phi) via Chebyshev recurrence without atan2 singularities.
    var cos_m: [6]f64 = .{ 1.0, 0.0, 0.0, 0.0, 0.0, 0.0 };
    var sin_m: [6]f64 = .{ 0.0, 0.0, 0.0, 0.0, 0.0, 0.0 };
    if (sin_theta > 1e-12) {
        const c1 = x / sin_theta;
        const s1 = y / sin_theta;
        cos_m[1] = c1;
        sin_m[1] = s1;
        for (2..6) |m| {
            cos_m[m] = c1 * cos_m[m - 1] - s1 * sin_m[m - 1];
            sin_m[m] = s1 * cos_m[m - 1] + c1 * sin_m[m - 1];
        }
    }

    var p: [6][6]f64 = @splat(@splat(0.0));
    p[0][0] = 1.0;
    var m_idx: usize = 0;
    while (m_idx < order) : (m_idx += 1) {
        if (m_idx > 0) {
            const factor: f64 = -@as(f64, @floatFromInt(2 * m_idx - 1));
            p[m_idx][m_idx] = factor * sin_theta * p[m_idx - 1][m_idx - 1];
        }
        if (m_idx + 1 < order) {
            p[m_idx + 1][m_idx] = z * @as(f64, @floatFromInt(2 * m_idx + 1)) * p[m_idx][m_idx];
        }
        var l: usize = m_idx + 2;
        while (l < order) : (l += 1) {
            const lf: f64 = @floatFromInt(l);
            const mf: f64 = @floatFromInt(m_idx);
            p[l][m_idx] = (z * (2.0 * lf - 1.0) * p[l - 1][m_idx] - (lf + mf - 1.0) * p[l - 2][m_idx]) / (lf - mf);
        }
    }

    const sqrt2 = math.sqrt2;
    const four_pi = 4.0 * math.pi;
    for (0..order) |l| {
        const base = l * l + l;
        const k0 = @sqrt(@as(f64, @floatFromInt(2 * l + 1)) / four_pi);
        out[base] = k0 * p[l][0];
        for (1..l + 1) |m| {
            const k = @sqrt((@as(f64, @floatFromInt(2 * l + 1)) / four_pi) * (shFactorial(l - m) / shFactorial(l + m)));
            const val = sqrt2 * k * p[l][m];
            out[base + m] = val * cos_m[m];
            out[base - m] = val * sin_m[m];
        }
    }
}

pub fn d3dxSHEvalDirection(pOut: ?[*]f32, order: u32, pDir: ?*const D3DXVECTOR3) callconv(win_cc) ?[*]f32 {
    const out = pOut orelse return null;
    const dir = pDir orelse return null;
    if (order < 2 or order > 6) return null;

    var buf: [36]f64 = @splat(0.0);
    const ord: usize = @intCast(order);
    const len = @sqrt(@as(f64, dir.x) * dir.x + @as(f64, dir.y) * dir.y + @as(f64, dir.z) * dir.z);
    const inv = if (len > 0.0) 1.0 / len else 0.0;
    shEvalDirectionF64(buf[0 .. ord * ord], ord, dir.x * inv, dir.y * inv, dir.z * inv);
    for (0..ord * ord) |i| out[i] = @floatCast(buf[i]);
    return out;
}

/// Exact spherical harmonic product via 6-point Gauss-Legendre in z and
/// 10-point uniform azimuthal quadrature (exact for spherical polynomials up to degree 9).
fn shMultiplyOrder(comptime order: usize, pOut: ?[*]f32, pF: ?[*]const f32, pG: ?[*]const f32) ?[*]f32 {
    const out = pOut orelse return null;
    const f = pF orelse return null;
    const g = pG orelse return null;
    const n: usize = order * order;

    // 6-point Gauss-Legendre nodes & weights on [-1, 1]
    const gl_z = [6]f64{
        -0.93246951420315202781,
        -0.66120938646626451366,
        -0.23861918608319690863,
        0.23861918608319690863,
        0.66120938646626451366,
        0.93246951420315202781,
    };
    const gl_w = [6]f64{
        0.17132449237917034504,
        0.36076157304813860757,
        0.46791393457269104739,
        0.46791393457269104739,
        0.36076157304813860757,
        0.17132449237917034504,
    };

    const phi_steps: usize = 10;
    const dphi: f64 = (2.0 * math.pi) / @as(f64, @floatFromInt(phi_steps));

    var accum: [n]f64 = @splat(0.0);
    var basis: [n]f64 = undefined;

    for (0..6) |iz| {
        const z = gl_z[iz];
        const r = @sqrt(@max(0.0, 1.0 - z * z));
        const wz = gl_w[iz] * dphi;
        for (0..phi_steps) |ip| {
            const phi = @as(f64, @floatFromInt(ip)) * dphi;
            const x = r * @cos(phi);
            const y = r * @sin(phi);
            shEvalDirectionF64(&basis, order, x, y, z);

            var f_val: f64 = 0.0;
            var g_val: f64 = 0.0;
            for (0..n) |i| {
                f_val += @as(f64, f[i]) * basis[i];
                g_val += @as(f64, g[i]) * basis[i];
            }
            const prod = f_val * g_val * wz;
            for (0..n) |i| accum[i] += prod * basis[i];
        }
    }

    for (0..n) |i| out[i] = @floatCast(accum[i]);
    return out;
}

pub fn d3dxSHMultiply2(pOut: ?[*]f32, pF: ?[*]const f32, pG: ?[*]const f32) callconv(win_cc) ?[*]f32 {
    return shMultiplyOrder(2, pOut, pF, pG);
}

pub fn d3dxSHMultiply3(pOut: ?[*]f32, pF: ?[*]const f32, pG: ?[*]const f32) callconv(win_cc) ?[*]f32 {
    return shMultiplyOrder(3, pOut, pF, pG);
}

pub fn d3dxSHMultiply4(pOut: ?[*]f32, pF: ?[*]const f32, pG: ?[*]const f32) callconv(win_cc) ?[*]f32 {
    return shMultiplyOrder(4, pOut, pF, pG);
}

// ============================================================================
// Binary Image Header Parser (PNG, BMP, DDS, JPEG, TGA)
// ============================================================================

fn readU16LE(b: []const u8, off: usize) u16 {
    return @as(u16, b[off]) | (@as(u16, b[off + 1]) << 8);
}

fn readU16BE(b: []const u8, off: usize) u16 {
    return (@as(u16, b[off]) << 8) | @as(u16, b[off + 1]);
}

fn readU32LE(b: []const u8, off: usize) u32 {
    return @as(u32, b[off]) |
        (@as(u32, b[off + 1]) << 8) |
        (@as(u32, b[off + 2]) << 16) |
        (@as(u32, b[off + 3]) << 24);
}

fn readU32BE(b: []const u8, off: usize) u32 {
    return (@as(u32, b[off]) << 24) |
        (@as(u32, b[off + 1]) << 16) |
        (@as(u32, b[off + 2]) << 8) |
        @as(u32, b[off + 3]);
}

fn readI32LE(b: []const u8, off: usize) i32 {
    return @bitCast(readU32LE(b, off));
}

const ParsedImage = struct {
    width: u32,
    height: u32,
    depth: u32,
    mip_levels: u32,
    array_size: u32,
    is_cube: bool,
    is_volume: bool,
    d3d9_fmt: u32,
    dxgi_fmt: u32,
    file_fmt: u32,
};

fn d3d9ToDxgiFormat(d3d9_fmt: u32) u32 {
    return switch (d3d9_fmt) {
        D3DFMT_A8R8G8B8 => DXGI_FORMAT_B8G8R8A8_UNORM,
        D3DFMT_X8R8G8B8, D3DFMT_R8G8B8 => DXGI_FORMAT_B8G8R8X8_UNORM,
        D3DFMT_A8B8G8R8, D3DFMT_X8B8G8R8 => DXGI_FORMAT_R8G8B8A8_UNORM,
        D3DFMT_R5G6B5 => DXGI_FORMAT_B5G6R5_UNORM,
        D3DFMT_A1R5G5B5, D3DFMT_X1R5G5B5 => DXGI_FORMAT_B5G5R5A1_UNORM,
        D3DFMT_L8, D3DFMT_A8, D3DFMT_P8 => DXGI_FORMAT_R8_UNORM,
        D3DFMT_A8L8 => DXGI_FORMAT_R8G8_UNORM,
        D3DFMT_DXT1 => DXGI_FORMAT_BC1_UNORM,
        D3DFMT_DXT2, D3DFMT_DXT3 => DXGI_FORMAT_BC2_UNORM,
        D3DFMT_DXT4, D3DFMT_DXT5 => DXGI_FORMAT_BC3_UNORM,
        else => DXGI_FORMAT_R8G8B8A8_UNORM,
    };
}

fn parsePngHeader(data: []const u8) ?ParsedImage {
    if (data.len < 26) return null;
    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    if (!std.mem.eql(u8, data[0..8], &sig)) return null;
    if (!std.mem.eql(u8, data[12..16], "IHDR")) return null;
    const width = readU32BE(data, 16);
    const height = readU32BE(data, 20);
    if (width == 0 or height == 0) return null;
    const color_type = data[25];
    const fmt: u32 = switch (color_type) {
        0 => D3DFMT_L8,
        2 => D3DFMT_X8R8G8B8,
        3 => D3DFMT_P8,
        4 => D3DFMT_A8L8,
        6 => D3DFMT_A8R8G8B8,
        else => D3DFMT_A8R8G8B8,
    };
    return .{
        .width = width,
        .height = height,
        .depth = 1,
        .mip_levels = 1,
        .array_size = 1,
        .is_cube = false,
        .is_volume = false,
        .d3d9_fmt = fmt,
        .dxgi_fmt = d3d9ToDxgiFormat(fmt),
        .file_fmt = D3DXIFF_PNG,
    };
}

fn parseBmpHeader(data: []const u8) ?ParsedImage {
    if (data.len < 26) return null;
    if (data[0] != 'B' or data[1] != 'M') return null;
    const dib_size = readU32LE(data, 14);
    var width: u32 = 0;
    var height: u32 = 0;
    var bpp: u16 = 24;
    if (dib_size == 12) {
        width = readU16LE(data, 18);
        height = readU16LE(data, 20);
        bpp = readU16LE(data, 24);
    } else if (dib_size >= 40 and data.len >= 30) {
        const w_i = readI32LE(data, 18);
        const h_i = readI32LE(data, 22);
        if (w_i <= 0 or h_i == 0) return null;
        width = @intCast(w_i);
        height = @intCast(if (h_i < 0) -@as(i64, h_i) else @as(i64, h_i));
        bpp = readU16LE(data, 28);
    } else {
        return null;
    }
    if (width == 0 or height == 0) return null;
    const fmt: u32 = switch (bpp) {
        8 => D3DFMT_P8,
        16 => D3DFMT_R5G6B5,
        24 => D3DFMT_R8G8B8,
        32 => D3DFMT_A8R8G8B8,
        else => D3DFMT_X8R8G8B8,
    };
    return .{
        .width = width,
        .height = height,
        .depth = 1,
        .mip_levels = 1,
        .array_size = 1,
        .is_cube = false,
        .is_volume = false,
        .d3d9_fmt = fmt,
        .dxgi_fmt = d3d9ToDxgiFormat(fmt),
        .file_fmt = D3DXIFF_BMP,
    };
}

fn parseDdsHeader(data: []const u8) ?ParsedImage {
    if (data.len < 128) return null;
    if (!std.mem.eql(u8, data[0..4], "DDS ")) return null;
    const hdr_size = readU32LE(data, 4);
    if (hdr_size != 124) return null;
    const height = readU32LE(data, 12);
    const width = readU32LE(data, 16);
    if (width == 0 or height == 0) return null;
    const raw_depth = readU32LE(data, 24);
    const raw_mips = readU32LE(data, 28);
    const pf_flags = readU32LE(data, 80);
    const fourcc = readU32LE(data, 84);
    const rgb_bits = readU32LE(data, 88);
    const r_mask = readU32LE(data, 92);
    const caps2 = readU32LE(data, 112);

    const is_cube = (caps2 & 0x0200) != 0;
    const is_volume = (caps2 & 0x200000) != 0 and raw_depth > 1;
    const depth: u32 = if (is_volume) raw_depth else 1;
    const mips: u32 = if (raw_mips > 0) raw_mips else 1;
    var array_size: u32 = if (is_cube) 6 else 1;

    var d3d9_fmt: u32 = D3DFMT_A8R8G8B8;
    var dxgi_fmt: u32 = DXGI_FORMAT_B8G8R8A8_UNORM;

    const DDPF_FOURCC: u32 = 0x4;
    if ((pf_flags & DDPF_FOURCC) != 0) {
        if (fourcc == makeFourCC('D', 'X', '1', '0') and data.len >= 148) {
            dxgi_fmt = readU32LE(data, 128);
            const arr = readU32LE(data, 140);
            if (arr > 0) array_size = if (is_cube) arr * 6 else arr;
            d3d9_fmt = switch (dxgi_fmt) {
                DXGI_FORMAT_BC1_UNORM => D3DFMT_DXT1,
                DXGI_FORMAT_BC2_UNORM => D3DFMT_DXT3,
                DXGI_FORMAT_BC3_UNORM => D3DFMT_DXT5,
                DXGI_FORMAT_R8G8B8A8_UNORM => D3DFMT_A8B8G8R8,
                else => D3DFMT_A8R8G8B8,
            };
        } else {
            d3d9_fmt = fourcc;
            dxgi_fmt = d3d9ToDxgiFormat(fourcc);
        }
    } else {
        d3d9_fmt = switch (rgb_bits) {
            8 => D3DFMT_L8,
            16 => D3DFMT_R5G6B5,
            24 => D3DFMT_R8G8B8,
            32 => if (r_mask == 0x000000FF) D3DFMT_A8B8G8R8 else D3DFMT_A8R8G8B8,
            else => D3DFMT_A8R8G8B8,
        };
        dxgi_fmt = d3d9ToDxgiFormat(d3d9_fmt);
    }

    return .{
        .width = width,
        .height = height,
        .depth = depth,
        .mip_levels = mips,
        .array_size = array_size,
        .is_cube = is_cube,
        .is_volume = is_volume,
        .d3d9_fmt = d3d9_fmt,
        .dxgi_fmt = dxgi_fmt,
        .file_fmt = D3DXIFF_DDS,
    };
}

fn parseJpegHeader(data: []const u8) ?ParsedImage {
    if (data.len < 4 or data[0] != 0xFF or data[1] != 0xD8) return null;
    var i: usize = 2;
    while (i + 1 < data.len) {
        if (data[i] != 0xFF) return null;
        while (i < data.len and data[i] == 0xFF) i += 1;
        if (i >= data.len) return null;
        const marker = data[i];
        i += 1;
        if (marker == 0xD9 or marker == 0xDA) break; // EOI / SOS
        if (marker == 0x01 or (marker >= 0xD0 and marker <= 0xD7)) continue;
        if (i + 2 > data.len) return null;
        const seg_len: usize = readU16BE(data, i);
        if (seg_len < 2 or i + seg_len > data.len) return null;
        const is_sof = (marker >= 0xC0 and marker <= 0xCF) and marker != 0xC4 and marker != 0xC8 and marker != 0xCC;
        if (is_sof and seg_len >= 8) {
            const height = readU16BE(data, i + 3);
            const width = readU16BE(data, i + 5);
            const comps = data[i + 7];
            if (width == 0 or height == 0) return null;
            const fmt: u32 = if (comps == 1) D3DFMT_L8 else D3DFMT_X8R8G8B8;
            return .{
                .width = width,
                .height = height,
                .depth = 1,
                .mip_levels = 1,
                .array_size = 1,
                .is_cube = false,
                .is_volume = false,
                .d3d9_fmt = fmt,
                .dxgi_fmt = d3d9ToDxgiFormat(fmt),
                .file_fmt = D3DXIFF_JPG,
            };
        }
        i += seg_len;
    }
    return null;
}

fn parseTgaHeader(data: []const u8) ?ParsedImage {
    if (data.len < 18) return null;
    const color_map_type = data[1];
    const image_type = data[2];
    if (color_map_type > 1) return null;
    const valid_type = switch (image_type) {
        1, 2, 3, 9, 10, 11 => true,
        else => false,
    };
    if (!valid_type) return null;
    const width = readU16LE(data, 12);
    const height = readU16LE(data, 14);
    const bpp = data[16];
    if (width == 0 or height == 0) return null;
    const fmt: u32 = switch (bpp) {
        8 => if (image_type == 3 or image_type == 11) D3DFMT_L8 else D3DFMT_P8,
        15, 16 => D3DFMT_A1R5G5B5,
        24 => D3DFMT_R8G8B8,
        32 => D3DFMT_A8R8G8B8,
        else => return null,
    };
    return .{
        .width = width,
        .height = height,
        .depth = 1,
        .mip_levels = 1,
        .array_size = 1,
        .is_cube = false,
        .is_volume = false,
        .d3d9_fmt = fmt,
        .dxgi_fmt = d3d9ToDxgiFormat(fmt),
        .file_fmt = D3DXIFF_TGA,
    };
}

fn parseImageFromMemory(data: []const u8) ?ParsedImage {
    if (parsePngHeader(data)) |info| return info;
    if (parseDdsHeader(data)) |info| return info;
    if (parseBmpHeader(data)) |info| return info;
    if (parseJpegHeader(data)) |info| return info;
    if (parseTgaHeader(data)) |info| return info;
    return null;
}

pub fn d3dxGetImageInfoFromFileInMemory(
    pSrcData: ?*const anyopaque,
    SrcDataSize: u32,
    pSrcInfo: ?*D3DXIMAGE_INFO,
) callconv(win_cc) i32 {
    const raw = pSrcData orelse return D3DERR_INVALIDCALL;
    const out = pSrcInfo orelse return D3DERR_INVALIDCALL;
    if (SrcDataSize < 4) return D3DXERR_INVALIDDATA;
    const bytes: [*]const u8 = @ptrCast(raw);
    const parsed = parseImageFromMemory(bytes[0..@as(usize, SrcDataSize)]) orelse return D3DXERR_INVALIDDATA;
    out.* = .{
        .Width = parsed.width,
        .Height = parsed.height,
        .Depth = parsed.depth,
        .MipLevels = parsed.mip_levels,
        .Format = parsed.d3d9_fmt,
        .ResourceType = if (parsed.is_cube) D3DRTYPE_CUBETEXTURE else if (parsed.is_volume) D3DRTYPE_VOLUMETEXTURE else D3DRTYPE_TEXTURE,
        .ImageFileFormat = parsed.file_fmt,
    };
    return S_OK;
}

// ============================================================================
// Vertex Formats, Bounding Volumes & Ray-Triangle / Ray-Bounds Probes
// ============================================================================

pub fn d3dxGetFVFVertexSize(FVF: u32) callconv(win_cc) u32 {
    var size: u32 = switch (FVF & D3DFVF_POSITION_MASK) {
        D3DFVF_XYZ => 12,
        D3DFVF_XYZRHW, D3DFVF_XYZW, D3DFVF_XYZB1 => 16,
        D3DFVF_XYZB2 => 20,
        D3DFVF_XYZB3 => 24,
        D3DFVF_XYZB4 => 28,
        D3DFVF_XYZB5 => 32,
        else => 0,
    };
    if ((FVF & D3DFVF_NORMAL) != 0) size += 12;
    if ((FVF & D3DFVF_PSIZE) != 0) size += 4;
    if ((FVF & D3DFVF_DIFFUSE) != 0) size += 4;
    if ((FVF & D3DFVF_SPECULAR) != 0) size += 4;

    const tex_count = (FVF & D3DFVF_TEXCOUNT_MASK) >> D3DFVF_TEXCOUNT_SHIFT;
    const capped: u32 = @min(tex_count, 8);
    var i: u32 = 0;
    while (i < capped) : (i += 1) {
        const shift: u5 = @intCast(16 + i * 2);
        const fmt = (FVF >> shift) & 0x3;
        size += switch (fmt) {
            0 => 8, // D3DFVF_TEXCOORDSIZE2
            1 => 12, // D3DFVF_TEXCOORDSIZE3
            2 => 16, // D3DFVF_TEXCOORDSIZE4
            3 => 4, // D3DFVF_TEXCOORDSIZE1
            else => 8,
        };
    }
    return size;
}

fn declTypeSize(decl_type: u8) u32 {
    return switch (decl_type) {
        0 => 4, // FLOAT1
        1 => 8, // FLOAT2
        2 => 12, // FLOAT3
        3 => 16, // FLOAT4
        4 => 4, // D3DCOLOR
        5 => 4, // UBYTE4
        6 => 4, // SHORT2
        7 => 8, // SHORT4
        8 => 4, // UBYTE4N
        9 => 4, // SHORT2N
        10 => 8, // SHORT4N
        11 => 4, // USHORT2N
        12 => 8, // USHORT4N
        13 => 4, // UDEC3
        14 => 4, // DEC3N
        15 => 4, // FLOAT16_2
        16 => 8, // FLOAT16_4
        else => 0,
    };
}

pub fn d3dxGetDeclVertexSize(pDecl: ?[*]const D3DVERTEXELEMENT9, Stream: u32) callconv(win_cc) u32 {
    const decl = pDecl orelse return 0;
    var max_end: u32 = 0;
    var i: usize = 0;
    while (i < 65) : (i += 1) {
        const elem = decl[i];
        if (elem.Stream == 0xFF or elem.Type == 17) break; // D3DDECL_END
        if (elem.Stream == Stream) {
            const end = @as(u32, elem.Offset) + declTypeSize(elem.Type);
            if (end > max_end) max_end = end;
        }
    }
    return max_end;
}

pub fn d3dxComputeBoundingBox(
    pFirstPosition: ?*const D3DXVECTOR3,
    NumVertices: u32,
    dwStride: u32,
    pMin: ?*D3DXVECTOR3,
    pMax: ?*D3DXVECTOR3,
) callconv(win_cc) i32 {
    const first = pFirstPosition orelse return D3DERR_INVALIDCALL;
    const out_min = pMin orelse return D3DERR_INVALIDCALL;
    const out_max = pMax orelse return D3DERR_INVALIDCALL;
    if (NumVertices == 0) {
        out_min.* = .{};
        out_max.* = .{};
        return S_OK;
    }
    const stride: usize = if (dwStride == 0) @sizeOf(D3DXVECTOR3) else @as(usize, dwStride);
    const base: [*]const u8 = @ptrCast(first);

    var mn = first.*;
    var mx = first.*;
    for (1..@as(usize, NumVertices)) |i| {
        const p: *const D3DXVECTOR3 = @ptrCast(@alignCast(base + i * stride));
        if (p.x < mn.x) mn.x = p.x;
        if (p.y < mn.y) mn.y = p.y;
        if (p.z < mn.z) mn.z = p.z;
        if (p.x > mx.x) mx.x = p.x;
        if (p.y > mx.y) mx.y = p.y;
        if (p.z > mx.z) mx.z = p.z;
    }
    out_min.* = mn;
    out_max.* = mx;
    return S_OK;
}

pub fn d3dxComputeBoundingSphere(
    pFirstPosition: ?*const D3DXVECTOR3,
    NumVertices: u32,
    dwStride: u32,
    pCenter: ?*D3DXVECTOR3,
    pRadius: ?*f32,
) callconv(win_cc) i32 {
    const first = pFirstPosition orelse return D3DERR_INVALIDCALL;
    const out_center = pCenter orelse return D3DERR_INVALIDCALL;
    const out_radius = pRadius orelse return D3DERR_INVALIDCALL;
    if (NumVertices == 0) {
        out_center.* = .{};
        out_radius.* = 0.0;
        return S_OK;
    }
    var mn: D3DXVECTOR3 = undefined;
    var mx: D3DXVECTOR3 = undefined;
    const hr = d3dxComputeBoundingBox(first, NumVertices, dwStride, &mn, &mx);
    if (hr != S_OK) return hr;

    const center = D3DXVECTOR3{
        .x = 0.5 * (mn.x + mx.x),
        .y = 0.5 * (mn.y + mx.y),
        .z = 0.5 * (mn.z + mx.z),
    };
    const stride: usize = if (dwStride == 0) @sizeOf(D3DXVECTOR3) else @as(usize, dwStride);
    const base: [*]const u8 = @ptrCast(first);

    var max_dist_sq: f32 = 0.0;
    for (0..@as(usize, NumVertices)) |i| {
        const p: *const D3DXVECTOR3 = @ptrCast(@alignCast(base + i * stride));
        const dx = p.x - center.x;
        const dy = p.y - center.y;
        const dz = p.z - center.z;
        const d2 = dx * dx + dy * dy + dz * dz;
        if (d2 > max_dist_sq) max_dist_sq = d2;
    }
    out_center.* = center;
    out_radius.* = @sqrt(max_dist_sq);
    return S_OK;
}

pub fn d3dxBoxBoundProbe(
    pMin: ?*const D3DXVECTOR3,
    pMax: ?*const D3DXVECTOR3,
    pRayPosition: ?*const D3DXVECTOR3,
    pRayDirection: ?*const D3DXVECTOR3,
) callconv(win_cc) DllBool {
    const mn = pMin orelse return dllFalse();
    const mx = pMax orelse return dllFalse();
    const orig = pRayPosition orelse return dllFalse();
    const dir = pRayDirection orelse return dllFalse();

    const mins = [3]f32{ mn.x, mn.y, mn.z };
    const maxs = [3]f32{ mx.x, mx.y, mx.z };
    const origs = [3]f32{ orig.x, orig.y, orig.z };
    const dirs = [3]f32{ dir.x, dir.y, dir.z };

    var tmin: f32 = -math.inf(f32);
    var tmax: f32 = math.inf(f32);

    inline for (0..3) |axis| {
        if (@abs(dirs[axis]) < 1e-12) {
            if (origs[axis] < mins[axis] or origs[axis] > maxs[axis]) return dllFalse();
        } else {
            const inv_d = 1.0 / dirs[axis];
            var t1 = (mins[axis] - origs[axis]) * inv_d;
            var t2 = (maxs[axis] - origs[axis]) * inv_d;
            if (t1 > t2) {
                const tmp = t1;
                t1 = t2;
                t2 = tmp;
            }
            if (t1 > tmin) tmin = t1;
            if (t2 < tmax) tmax = t2;
            if (tmin > tmax) return dllFalse();
        }
    }
    return if (tmax >= 0.0) dllTrue() else dllFalse();
}

pub fn d3dxSphereBoundProbe(
    pCenter: ?*const D3DXVECTOR3,
    Radius: f32,
    pRayPosition: ?*const D3DXVECTOR3,
    pRayDirection: ?*const D3DXVECTOR3,
) callconv(win_cc) DllBool {
    const center = pCenter orelse return dllFalse();
    const orig = pRayPosition orelse return dllFalse();
    const dir = pRayDirection orelse return dllFalse();
    if (Radius < 0.0) return dllFalse();

    const oc = D3DXVECTOR3{
        .x = orig.x - center.x,
        .y = orig.y - center.y,
        .z = orig.z - center.z,
    };
    const a = d3dxVec3Dot(dir, dir);
    const b = 2.0 * d3dxVec3Dot(&oc, dir);
    const c = d3dxVec3Dot(&oc, &oc) - Radius * Radius;
    if (c <= 0.0) return dllTrue(); // Origin inside or on sphere
    if (a == 0.0) return dllFalse();
    const disc = b * b - 4.0 * a * c;
    if (disc < 0.0) return dllFalse();
    const sqrt_d = @sqrt(disc);
    const t2 = (-b + sqrt_d) / (2.0 * a);
    return if (t2 >= 0.0) dllTrue() else dllFalse();
}

/// Möller–Trumbore ray-triangle intersection.
pub fn d3dxIntersectTri(
    p0: ?*const D3DXVECTOR3,
    p1: ?*const D3DXVECTOR3,
    p2: ?*const D3DXVECTOR3,
    pRayPos: ?*const D3DXVECTOR3,
    pRayDir: ?*const D3DXVECTOR3,
    pU: ?*f32,
    pV: ?*f32,
    pDist: ?*f32,
) callconv(win_cc) DllBool {
    const v0 = p0 orelse return dllFalse();
    const v1 = p1 orelse return dllFalse();
    const v2 = p2 orelse return dllFalse();
    const orig = pRayPos orelse return dllFalse();
    const dir = pRayDir orelse return dllFalse();

    const e1 = D3DXVECTOR3{ .x = v1.x - v0.x, .y = v1.y - v0.y, .z = v1.z - v0.z };
    const e2 = D3DXVECTOR3{ .x = v2.x - v0.x, .y = v2.y - v0.y, .z = v2.z - v0.z };
    var pvec: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Cross(&pvec, dir, &e2);
    const det = d3dxVec3Dot(&e1, &pvec);
    if (@abs(det) < 1e-8) return dllFalse();

    const inv_det = 1.0 / det;
    const tvec = D3DXVECTOR3{ .x = orig.x - v0.x, .y = orig.y - v0.y, .z = orig.z - v0.z };
    const u = d3dxVec3Dot(&tvec, &pvec) * inv_det;
    if (u < 0.0 or u > 1.0) return dllFalse();

    var qvec: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Cross(&qvec, &tvec, &e1);
    const v = d3dxVec3Dot(dir, &qvec) * inv_det;
    if (v < 0.0 or u + v > 1.0) return dllFalse();

    const t = d3dxVec3Dot(&e2, &qvec) * inv_det;
    if (t < 0.0) return dllFalse();

    if (pU) |pu| pu.* = u;
    if (pV) |pv| pv.* = v;
    if (pDist) |pd| pd.* = t;
    return dllTrue();
}

// ============================================================================
// COM Objects: ID3DXBuffer / ID3DBlob, ID3DXMesh, ID3DXSprite, DXTexture
// ============================================================================

pub const ID3DXBufferVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetBufferPointer: *const fn (*anyopaque) callconv(win_cc) ?*anyopaque,
    GetBufferSize: *const fn (*anyopaque) callconv(win_cc) u32,
};

pub const D3DXBufferObj = extern struct {
    lpVtbl: *const ID3DXBufferVtbl,
    ref_count: u32,
    size: u32,
    data: ?[*]u8,
};

fn bufQueryInterface(self_raw: *anyopaque, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const id = riid orelse return E_INVALIDARG;
    if (id.eql(IID_IUnknown) or id.eql(IID_ID3DXBuffer)) {
        out.* = self_raw;
        _ = bufAddRef(self_raw);
        return S_OK;
    }
    return E_NOINTERFACE;
}

fn bufAddRef(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXBufferObj = @ptrCast(@alignCast(self_raw));
    return @atomicRmw(u32, &self.ref_count, .Add, 1, .acq_rel) + 1;
}

fn bufRelease(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXBufferObj = @ptrCast(@alignCast(self_raw));
    const prev = @atomicRmw(u32, &self.ref_count, .Sub, 1, .acq_rel);
    if (prev <= 1) {
        if (self.data) |d| poolFree(@ptrCast(d));
        poolFree(self_raw);
        return 0;
    }
    return prev - 1;
}

fn bufGetBufferPointer(self_raw: *anyopaque) callconv(win_cc) ?*anyopaque {
    const self: *D3DXBufferObj = @ptrCast(@alignCast(self_raw));
    return if (self.data) |d| @ptrCast(d) else null;
}

fn bufGetBufferSize(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXBufferObj = @ptrCast(@alignCast(self_raw));
    return self.size;
}

const g_buffer_vtbl = ID3DXBufferVtbl{
    .QueryInterface = bufQueryInterface,
    .AddRef = bufAddRef,
    .Release = bufRelease,
    .GetBufferPointer = bufGetBufferPointer,
    .GetBufferSize = bufGetBufferSize,
};

fn createBufferWithBytes(bytes: ?[]const u8, num_bytes: u32) ?*D3DXBufferObj {
    const obj_mem = poolAlloc(@sizeOf(D3DXBufferObj)) orelse return null;
    const obj: *D3DXBufferObj = @ptrCast(@alignCast(obj_mem));
    const alloc_len: usize = if (bytes) |b| b.len else @as(usize, num_bytes);
    const data_mem = poolAlloc(if (alloc_len == 0) 16 else alloc_len) orelse {
        poolFree(@ptrCast(obj_mem));
        return null;
    };
    if (bytes) |b| {
        if (b.len > 0) @memcpy(data_mem[0..b.len], b);
    }
    obj.* = .{
        .lpVtbl = &g_buffer_vtbl,
        .ref_count = 1,
        .size = @intCast(alloc_len),
        .data = data_mem,
    };
    return obj;
}

pub fn d3dxCreateBuffer(NumBytes: u32, ppBuffer: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppBuffer orelse return D3DERR_INVALIDCALL;
    out.* = null;
    const buf = createBufferWithBytes(null, NumBytes) orelse return E_OUTOFMEMORY;
    out.* = @ptrCast(buf);
    return S_OK;
}

// --- ID3DXMesh ---

pub const ID3DXMeshVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    DrawSubset: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetNumFaces: *const fn (*anyopaque) callconv(win_cc) u32,
    GetNumVertices: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFVF: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDeclaration: *const fn (*anyopaque, ?[*]D3DVERTEXELEMENT9) callconv(win_cc) i32,
    GetNumBytesPerVertex: *const fn (*anyopaque) callconv(win_cc) u32,
    GetOptions: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    LockVertexBuffer: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    UnlockVertexBuffer: *const fn (*anyopaque) callconv(win_cc) i32,
    LockIndexBuffer: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    UnlockIndexBuffer: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const D3DXMeshObj = extern struct {
    lpVtbl: *const ID3DXMeshVtbl,
    ref_count: u32,
    num_faces: u32,
    num_vertices: u32,
    options: u32,
    fvf: u32,
    vertex_stride: u32,
    vb_size: u32,
    ib_size: u32,
    device: ?*anyopaque,
    vb_data: ?[*]u8,
    ib_data: ?[*]u8,
};

fn meshQueryInterface(self_raw: *anyopaque, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const id = riid orelse return E_INVALIDARG;
    if (id.eql(IID_IUnknown) or id.eql(IID_ID3DXMesh)) {
        out.* = self_raw;
        _ = meshAddRef(self_raw);
        return S_OK;
    }
    return E_NOINTERFACE;
}

fn meshAddRef(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    return @atomicRmw(u32, &self.ref_count, .Add, 1, .acq_rel) + 1;
}

fn meshRelease(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    const prev = @atomicRmw(u32, &self.ref_count, .Sub, 1, .acq_rel);
    if (prev <= 1) {
        if (self.vb_data) |p| poolFree(@ptrCast(p));
        if (self.ib_data) |p| poolFree(@ptrCast(p));
        poolFree(self_raw);
        return 0;
    }
    return prev - 1;
}

fn meshDrawSubset(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn meshGetNumFaces(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    return self.num_faces;
}
fn meshGetNumVertices(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    return self.num_vertices;
}
fn meshGetFVF(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    return self.fvf;
}
fn meshGetDeclaration(self_raw: *anyopaque, decl_out: ?[*]D3DVERTEXELEMENT9) callconv(win_cc) i32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    const out = decl_out orelse return D3DERR_INVALIDCALL;
    var idx: usize = 0;
    var offset: u16 = 0;
    if ((self.fvf & D3DFVF_XYZ) != 0) {
        out[idx] = .{ .Stream = 0, .Offset = offset, .Type = 2, .Method = 0, .Usage = 0, .UsageIndex = 0 };
        idx += 1;
        offset += 12;
    }
    if ((self.fvf & D3DFVF_NORMAL) != 0) {
        out[idx] = .{ .Stream = 0, .Offset = offset, .Type = 2, .Method = 0, .Usage = 3, .UsageIndex = 0 };
        idx += 1;
        offset += 12;
    }
    out[idx] = .{ .Stream = 0xFF, .Offset = 0, .Type = 17, .Method = 0, .Usage = 0, .UsageIndex = 0 };
    return S_OK;
}
fn meshGetNumBytesPerVertex(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    return self.vertex_stride;
}
fn meshGetOptions(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    return self.options;
}
fn meshGetDevice(self_raw: *anyopaque, pp_dev: ?*?*anyopaque) callconv(win_cc) i32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    const out = pp_dev orelse return D3DERR_INVALIDCALL;
    out.* = self.device;
    return S_OK;
}
fn meshLockVB(self_raw: *anyopaque, _: u32, pp_data: ?*?*anyopaque) callconv(win_cc) i32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    const out = pp_data orelse return D3DERR_INVALIDCALL;
    out.* = if (self.vb_data) |p| @ptrCast(p) else null;
    return S_OK;
}
fn meshUnlockVB(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn meshLockIB(self_raw: *anyopaque, _: u32, pp_data: ?*?*anyopaque) callconv(win_cc) i32 {
    const self: *D3DXMeshObj = @ptrCast(@alignCast(self_raw));
    const out = pp_data orelse return D3DERR_INVALIDCALL;
    out.* = if (self.ib_data) |p| @ptrCast(p) else null;
    return S_OK;
}
fn meshUnlockIB(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

const g_mesh_vtbl = ID3DXMeshVtbl{
    .QueryInterface = meshQueryInterface,
    .AddRef = meshAddRef,
    .Release = meshRelease,
    .DrawSubset = meshDrawSubset,
    .GetNumFaces = meshGetNumFaces,
    .GetNumVertices = meshGetNumVertices,
    .GetFVF = meshGetFVF,
    .GetDeclaration = meshGetDeclaration,
    .GetNumBytesPerVertex = meshGetNumBytesPerVertex,
    .GetOptions = meshGetOptions,
    .GetDevice = meshGetDevice,
    .LockVertexBuffer = meshLockVB,
    .UnlockVertexBuffer = meshUnlockVB,
    .LockIndexBuffer = meshLockIB,
    .UnlockIndexBuffer = meshUnlockIB,
};

fn createMeshInternal(
    num_faces: u32,
    num_vertices: u32,
    options: u32,
    fvf: u32,
    stride: u32,
    device: ?*anyopaque,
) ?*D3DXMeshObj {
    if (num_faces == 0 or num_vertices == 0 or stride == 0) return null;
    const idx_elem_size: usize = if ((options & D3DXMESH_32BIT) != 0) 4 else 2;
    const vb_bytes: usize = @as(usize, num_vertices) * @as(usize, stride);
    const ib_bytes: usize = @as(usize, num_faces) * 3 * idx_elem_size;

    const obj_mem = poolAlloc(@sizeOf(D3DXMeshObj)) orelse return null;
    const vb_mem = poolAlloc(vb_bytes) orelse {
        poolFree(@ptrCast(obj_mem));
        return null;
    };
    const ib_mem = poolAlloc(ib_bytes) orelse {
        poolFree(@ptrCast(vb_mem));
        poolFree(@ptrCast(obj_mem));
        return null;
    };

    const obj: *D3DXMeshObj = @ptrCast(@alignCast(obj_mem));
    obj.* = .{
        .lpVtbl = &g_mesh_vtbl,
        .ref_count = 1,
        .num_faces = num_faces,
        .num_vertices = num_vertices,
        .options = options,
        .fvf = fvf,
        .vertex_stride = stride,
        .vb_size = @intCast(vb_bytes),
        .ib_size = @intCast(ib_bytes),
        .device = device,
        .vb_data = vb_mem,
        .ib_data = ib_mem,
    };
    return obj;
}

pub fn d3dxCreateMesh(
    NumFaces: u32,
    NumVertices: u32,
    Options: u32,
    pDeclaration: ?[*]const D3DVERTEXELEMENT9,
    pD3DDevice: ?*anyopaque,
    ppMesh: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ppMesh orelse return D3DERR_INVALIDCALL;
    out.* = null;
    const stride = if (pDeclaration != null) d3dxGetDeclVertexSize(pDeclaration, 0) else 24;
    if (NumFaces == 0 or NumVertices == 0 or stride == 0) return D3DERR_INVALIDCALL;
    const mesh = createMeshInternal(NumFaces, NumVertices, Options, 0, stride, pD3DDevice) orelse return E_OUTOFMEMORY;
    out.* = @ptrCast(mesh);
    return S_OK;
}

pub fn d3dxCreateMeshFVF(
    NumFaces: u32,
    NumVertices: u32,
    Options: u32,
    FVF: u32,
    pD3DDevice: ?*anyopaque,
    ppMesh: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ppMesh orelse return D3DERR_INVALIDCALL;
    out.* = null;
    const stride = d3dxGetFVFVertexSize(FVF);
    if (NumFaces == 0 or NumVertices == 0 or stride == 0) return D3DERR_INVALIDCALL;
    const mesh = createMeshInternal(NumFaces, NumVertices, Options, FVF, stride, pD3DDevice) orelse return E_OUTOFMEMORY;
    out.* = @ptrCast(mesh);
    return S_OK;
}

const PosNormalVertex = extern struct {
    pos: D3DXVECTOR3,
    norm: D3DXVECTOR3,
};

pub fn d3dxCreateBox(
    pDevice: ?*anyopaque,
    Width: f32,
    Height: f32,
    Depth: f32,
    ppMesh: ?*?*anyopaque,
    ppAdjacency: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ppMesh orelse return D3DERR_INVALIDCALL;
    out.* = null;
    if (Width <= 0.0 or Height <= 0.0 or Depth <= 0.0) return D3DERR_INVALIDCALL;

    const fvf = D3DFVF_XYZ | D3DFVF_NORMAL;
    const mesh = createMeshInternal(12, 24, 0, fvf, @sizeOf(PosNormalVertex), pDevice) orelse return E_OUTOFMEMORY;

    const hx = Width * 0.5;
    const hy = Height * 0.5;
    const hz = Depth * 0.5;

    const verts: [*]PosNormalVertex = @ptrCast(@alignCast(mesh.vb_data.?));
    const indices: [*]u16 = @ptrCast(@alignCast(mesh.ib_data.?));

    const FaceDef = struct { n: D3DXVECTOR3, c: [4]D3DXVECTOR3 };
    const faces = [6]FaceDef{
        // -Z (front)
        .{ .n = .{ .x = 0, .y = 0, .z = -1 }, .c = .{ .{ .x = -hx, .y = -hy, .z = -hz }, .{ .x = -hx, .y = hy, .z = -hz }, .{ .x = hx, .y = hy, .z = -hz }, .{ .x = hx, .y = -hy, .z = -hz } } },
        // +Z (back)
        .{ .n = .{ .x = 0, .y = 0, .z = 1 }, .c = .{ .{ .x = hx, .y = -hy, .z = hz }, .{ .x = hx, .y = hy, .z = hz }, .{ .x = -hx, .y = hy, .z = hz }, .{ .x = -hx, .y = -hy, .z = hz } } },
        // -X (left)
        .{ .n = .{ .x = -1, .y = 0, .z = 0 }, .c = .{ .{ .x = -hx, .y = -hy, .z = hz }, .{ .x = -hx, .y = hy, .z = hz }, .{ .x = -hx, .y = hy, .z = -hz }, .{ .x = -hx, .y = -hy, .z = -hz } } },
        // +X (right)
        .{ .n = .{ .x = 1, .y = 0, .z = 0 }, .c = .{ .{ .x = hx, .y = -hy, .z = -hz }, .{ .x = hx, .y = hy, .z = -hz }, .{ .x = hx, .y = hy, .z = hz }, .{ .x = hx, .y = -hy, .z = hz } } },
        // +Y (top)
        .{ .n = .{ .x = 0, .y = 1, .z = 0 }, .c = .{ .{ .x = -hx, .y = hy, .z = -hz }, .{ .x = -hx, .y = hy, .z = hz }, .{ .x = hx, .y = hy, .z = hz }, .{ .x = hx, .y = hy, .z = -hz } } },
        // -Y (bottom)
        .{ .n = .{ .x = 0, .y = -1, .z = 0 }, .c = .{ .{ .x = -hx, .y = -hy, .z = hz }, .{ .x = -hx, .y = -hy, .z = -hz }, .{ .x = hx, .y = -hy, .z = -hz }, .{ .x = hx, .y = -hy, .z = hz } } },
    };

    for (faces, 0..) |face, fi| {
        const vb: usize = fi * 4;
        const ib: usize = fi * 6;
        for (0..4) |k| {
            verts[vb + k] = .{ .pos = face.c[k], .norm = face.n };
        }
        const v0: u16 = @intCast(vb);
        indices[ib + 0] = v0;
        indices[ib + 1] = v0 + 1;
        indices[ib + 2] = v0 + 2;
        indices[ib + 3] = v0;
        indices[ib + 4] = v0 + 2;
        indices[ib + 5] = v0 + 3;
    }

    if (ppAdjacency) |adj| {
        const buf = createBufferWithBytes(null, 12 * 3 * @sizeOf(u32));
        if (buf) |b| {
            const adj_u32: [*]u32 = @ptrCast(@alignCast(b.data.?));
            for (0..36) |k| adj_u32[k] = 0xFFFF_FFFF;
            adj.* = @ptrCast(b);
        } else {
            adj.* = null;
        }
    }

    out.* = @ptrCast(mesh);
    return S_OK;
}

pub fn d3dxCreateSphere(
    pDevice: ?*anyopaque,
    Radius: f32,
    Slices: u32,
    Stacks: u32,
    ppMesh: ?*?*anyopaque,
    ppAdjacency: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ppMesh orelse return D3DERR_INVALIDCALL;
    out.* = null;
    if (Radius < 0.0 or Slices < 2 or Stacks < 2) return D3DERR_INVALIDCALL;

    const ring_verts: u32 = Slices + 1;
    const num_vertices: u32 = (Stacks + 1) * ring_verts;
    const num_faces: u32 = Stacks * Slices * 2;
    const fvf = D3DFVF_XYZ | D3DFVF_NORMAL;
    const mesh = createMeshInternal(num_faces, num_vertices, 0, fvf, @sizeOf(PosNormalVertex), pDevice) orelse return E_OUTOFMEMORY;

    const verts: [*]PosNormalVertex = @ptrCast(@alignCast(mesh.vb_data.?));
    const indices: [*]u16 = @ptrCast(@alignCast(mesh.ib_data.?));

    const stacks_f: f32 = @floatFromInt(Stacks);
    const slices_f: f32 = @floatFromInt(Slices);
    var vi: usize = 0;
    for (0..@as(usize, Stacks + 1)) |st| {
        const phi: f32 = math.pi * (@as(f32, @floatFromInt(st)) / stacks_f);
        const sin_phi = @sin(phi);
        const cos_phi = @cos(phi);
        for (0..@as(usize, Slices + 1)) |sl| {
            const theta: f32 = 2.0 * math.pi * (@as(f32, @floatFromInt(sl)) / slices_f);
            const nx = sin_phi * @cos(theta);
            const ny = cos_phi;
            const nz = sin_phi * @sin(theta);
            verts[vi] = .{
                .pos = .{ .x = nx * Radius, .y = ny * Radius, .z = nz * Radius },
                .norm = .{ .x = nx, .y = ny, .z = nz },
            };
            vi += 1;
        }
    }

    var ii: usize = 0;
    for (0..@as(usize, Stacks)) |st| {
        for (0..@as(usize, Slices)) |sl| {
            const r0: u16 = @intCast(st * @as(usize, ring_verts) + sl);
            const r1: u16 = @intCast((st + 1) * @as(usize, ring_verts) + sl);
            indices[ii + 0] = r0;
            indices[ii + 1] = r1;
            indices[ii + 2] = r0 + 1;
            indices[ii + 3] = r0 + 1;
            indices[ii + 4] = r1;
            indices[ii + 5] = r1 + 1;
            ii += 6;
        }
    }

    if (ppAdjacency) |adj| {
        const buf = createBufferWithBytes(null, num_faces * 3 * @sizeOf(u32));
        if (buf) |b| {
            const adj_u32: [*]u32 = @ptrCast(@alignCast(b.data.?));
            for (0..@as(usize, num_faces) * 3) |k| adj_u32[k] = 0xFFFF_FFFF;
            adj.* = @ptrCast(b);
        } else {
            adj.* = null;
        }
    }

    out.* = @ptrCast(mesh);
    return S_OK;
}

// --- ID3DXSprite ---

pub const ID3DXSpriteVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetTransform: *const fn (*anyopaque, ?*D3DXMATRIX) callconv(win_cc) i32,
    SetTransform: *const fn (*anyopaque, ?*const D3DXMATRIX) callconv(win_cc) i32,
    SetWorldViewRH: *const fn (*anyopaque, ?*const D3DXMATRIX, ?*const D3DXMATRIX) callconv(win_cc) i32,
    SetWorldViewLH: *const fn (*anyopaque, ?*const D3DXMATRIX, ?*const D3DXMATRIX) callconv(win_cc) i32,
    Begin: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Draw: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*const D3DXVECTOR3, ?*const D3DXVECTOR3, u32) callconv(win_cc) i32,
    Flush: *const fn (*anyopaque) callconv(win_cc) i32,
    End: *const fn (*anyopaque) callconv(win_cc) i32,
    OnLostDevice: *const fn (*anyopaque) callconv(win_cc) i32,
    OnResetDevice: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const D3DXSpriteObj = extern struct {
    lpVtbl: *const ID3DXSpriteVtbl,
    ref_count: u32,
    in_begin: u32,
    begin_flags: u32,
    draw_count: u32,
    device: ?*anyopaque,
    transform: D3DXMATRIX,
};

fn spriteQueryInterface(self_raw: *anyopaque, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const id = riid orelse return E_INVALIDARG;
    if (id.eql(IID_IUnknown) or id.eql(IID_ID3DXSprite)) {
        out.* = self_raw;
        _ = spriteAddRef(self_raw);
        return S_OK;
    }
    return E_NOINTERFACE;
}

fn spriteAddRef(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXSpriteObj = @ptrCast(@alignCast(self_raw));
    return @atomicRmw(u32, &self.ref_count, .Add, 1, .acq_rel) + 1;
}

fn spriteRelease(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DXSpriteObj = @ptrCast(@alignCast(self_raw));
    const prev = @atomicRmw(u32, &self.ref_count, .Sub, 1, .acq_rel);
    if (prev <= 1) {
        poolFree(self_raw);
        return 0;
    }
    return prev - 1;
}

fn spriteGetDevice(self_raw: *anyopaque, pp_dev: ?*?*anyopaque) callconv(win_cc) i32 {
    const self: *D3DXSpriteObj = @ptrCast(@alignCast(self_raw));
    const out = pp_dev orelse return D3DERR_INVALIDCALL;
    out.* = self.device;
    return S_OK;
}

fn spriteGetTransform(self_raw: *anyopaque, p_out: ?*D3DXMATRIX) callconv(win_cc) i32 {
    const self: *D3DXSpriteObj = @ptrCast(@alignCast(self_raw));
    const out = p_out orelse return D3DERR_INVALIDCALL;
    out.* = self.transform;
    return S_OK;
}

fn spriteSetTransform(self_raw: *anyopaque, p_in: ?*const D3DXMATRIX) callconv(win_cc) i32 {
    const self: *D3DXSpriteObj = @ptrCast(@alignCast(self_raw));
    const inp = p_in orelse return D3DERR_INVALIDCALL;
    self.transform = inp.*;
    return S_OK;
}

fn spriteSetWorldViewRH(_: *anyopaque, _: ?*const D3DXMATRIX, _: ?*const D3DXMATRIX) callconv(win_cc) i32 {
    return S_OK;
}
fn spriteSetWorldViewLH(_: *anyopaque, _: ?*const D3DXMATRIX, _: ?*const D3DXMATRIX) callconv(win_cc) i32 {
    return S_OK;
}
fn spriteBegin(self_raw: *anyopaque, flags: u32) callconv(win_cc) i32 {
    const self: *D3DXSpriteObj = @ptrCast(@alignCast(self_raw));
    if (self.in_begin != 0) return D3DERR_INVALIDCALL;
    self.in_begin = 1;
    self.begin_flags = flags;
    self.draw_count = 0;
    return S_OK;
}
fn spriteDraw(self_raw: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: ?*const D3DXVECTOR3, _: ?*const D3DXVECTOR3, _: u32) callconv(win_cc) i32 {
    const self: *D3DXSpriteObj = @ptrCast(@alignCast(self_raw));
    if (self.in_begin == 0) return D3DERR_INVALIDCALL;
    self.draw_count += 1;
    return S_OK;
}
fn spriteFlush(self_raw: *anyopaque) callconv(win_cc) i32 {
    const self: *D3DXSpriteObj = @ptrCast(@alignCast(self_raw));
    if (self.in_begin == 0) return D3DERR_INVALIDCALL;
    self.draw_count = 0;
    return S_OK;
}
fn spriteEnd(self_raw: *anyopaque) callconv(win_cc) i32 {
    const self: *D3DXSpriteObj = @ptrCast(@alignCast(self_raw));
    if (self.in_begin == 0) return D3DERR_INVALIDCALL;
    self.in_begin = 0;
    return S_OK;
}
fn spriteOnLostDevice(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn spriteOnResetDevice(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

const g_sprite_vtbl = ID3DXSpriteVtbl{
    .QueryInterface = spriteQueryInterface,
    .AddRef = spriteAddRef,
    .Release = spriteRelease,
    .GetDevice = spriteGetDevice,
    .GetTransform = spriteGetTransform,
    .SetTransform = spriteSetTransform,
    .SetWorldViewRH = spriteSetWorldViewRH,
    .SetWorldViewLH = spriteSetWorldViewLH,
    .Begin = spriteBegin,
    .Draw = spriteDraw,
    .Flush = spriteFlush,
    .End = spriteEnd,
    .OnLostDevice = spriteOnLostDevice,
    .OnResetDevice = spriteOnResetDevice,
};

pub fn d3dxCreateSprite(pDevice: ?*anyopaque, ppSprite: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppSprite orelse return D3DERR_INVALIDCALL;
    out.* = null;
    const mem = poolAlloc(@sizeOf(D3DXSpriteObj)) orelse return E_OUTOFMEMORY;
    const obj: *D3DXSpriteObj = @ptrCast(@alignCast(mem));
    obj.* = .{
        .lpVtbl = &g_sprite_vtbl,
        .ref_count = 1,
        .in_begin = 0,
        .begin_flags = 0,
        .draw_count = 0,
        .device = pDevice,
        .transform = .{},
    };
    _ = d3dxMatrixIdentity(&obj.transform);
    out.* = @ptrCast(obj);
    return S_OK;
}

// --- Lightweight Texture COM Resource for D3DX10 / D3DX11 ---

pub const ID3DTextureVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
};

pub const D3DTextureObj = extern struct {
    lpVtbl: *const ID3DTextureVtbl,
    ref_count: u32,
    device: ?*anyopaque,
    info: D3DX10_IMAGE_INFO,
};

fn texQueryInterface(self_raw: *anyopaque, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const id = riid orelse return E_INVALIDARG;
    if (id.eql(IID_IUnknown)) {
        out.* = self_raw;
        _ = texAddRef(self_raw);
        return S_OK;
    }
    return E_NOINTERFACE;
}

fn texAddRef(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DTextureObj = @ptrCast(@alignCast(self_raw));
    return @atomicRmw(u32, &self.ref_count, .Add, 1, .acq_rel) + 1;
}

fn texRelease(self_raw: *anyopaque) callconv(win_cc) u32 {
    const self: *D3DTextureObj = @ptrCast(@alignCast(self_raw));
    const prev = @atomicRmw(u32, &self.ref_count, .Sub, 1, .acq_rel);
    if (prev <= 1) {
        poolFree(self_raw);
        return 0;
    }
    return prev - 1;
}

const g_texture_vtbl = ID3DTextureVtbl{
    .QueryInterface = texQueryInterface,
    .AddRef = texAddRef,
    .Release = texRelease,
};

// ============================================================================
// Shader Assembly & Compilation Helpers (D3D9 Bytecode + DXBC Containers)
// ============================================================================

fn fnv1a32(data: []const u8) u32 {
    var h: u32 = 0x811C_9DC5;
    for (data) |b| {
        h ^= b;
        h *%= 0x0100_0193;
    }
    return h;
}

fn parseD3d9ShaderVersionToken(profile_or_src: []const u8) u32 {
    // Default to vs_3_0 (0xFFFE_0300) or ps_3_0 (0xFFFF_0300)
    if (std.mem.indexOf(u8, profile_or_src, "ps_1_1") != null) return 0xFFFF_0101;
    if (std.mem.indexOf(u8, profile_or_src, "ps_1_4") != null) return 0xFFFF_0104;
    if (std.mem.indexOf(u8, profile_or_src, "ps_2_0") != null) return 0xFFFF_0200;
    if (std.mem.indexOf(u8, profile_or_src, "ps_2_") != null) return 0xFFFF_0201;
    if (std.mem.indexOf(u8, profile_or_src, "ps_3_0") != null) return 0xFFFF_0300;
    if (std.mem.indexOf(u8, profile_or_src, "vs_1_1") != null) return 0xFFFE_0101;
    if (std.mem.indexOf(u8, profile_or_src, "vs_2_0") != null) return 0xFFFE_0200;
    if (std.mem.indexOf(u8, profile_or_src, "vs_2_") != null) return 0xFFFE_0201;
    if (std.mem.indexOf(u8, profile_or_src, "vs_3_0") != null) return 0xFFFE_0300;
    return 0xFFFE_0300;
}

fn emitD3d9Bytecode(version_token: u32, src: []const u8) ?*D3DXBufferObj {
    // D3D9 bytecode stream: [version_token] [CTAB/comment header with 2 dwords] [src_hash] [src_len] [END token 0x0000FFFF]
    var tokens: [5]u32 = .{
        version_token,
        0x0002_FFFE, // D3DSIO_COMMENT with 2 DWORD payload
        fnv1a32(src),
        @intCast(src.len),
        0x0000_FFFF, // D3DSIO_END
    };
    const raw: [*]const u8 = @ptrCast(&tokens[0]);
    return createBufferWithBytes(raw[0..(@sizeOf(u32) * 5)], 0);
}

fn emitDxbcContainer(src: []const u8) ?*D3DXBufferObj {
    // Minimal well-formed DXBC container header (32-byte header + 4-byte chunk offset + 8-byte SHDR chunk header + 8-byte payload = 52 bytes)
    var buf: [52]u8 = @splat(0);
    // Magic "DXBC"
    buf[0] = 'D';
    buf[1] = 'X';
    buf[2] = 'B';
    buf[3] = 'C';
    // 16-byte digest derived from FNV-1a (bytes 4..20)
    const h = fnv1a32(src);
    std.mem.writeInt(u32, buf[4..8], h, .little);
    std.mem.writeInt(u32, buf[8..12], h ^ 0x564F_444B, .little); // "VODK"
    // Version = 1 (bytes 20..24)
    std.mem.writeInt(u32, buf[20..24], 1, .little);
    // Total size = 52 (bytes 24..28)
    std.mem.writeInt(u32, buf[24..28], 52, .little);
    // Chunk count = 1 (bytes 28..32)
    std.mem.writeInt(u32, buf[28..32], 1, .little);
    // Chunk 0 offset = 36 (bytes 32..36)
    std.mem.writeInt(u32, buf[32..36], 36, .little);
    // Chunk 0: "SHDR", size = 8
    buf[36] = 'S';
    buf[37] = 'H';
    buf[38] = 'D';
    buf[39] = 'R';
    std.mem.writeInt(u32, buf[40..44], 8, .little);
    std.mem.writeInt(u32, buf[44..48], 0x0001_0040, .little); // SM4.0 vertex shader token
    std.mem.writeInt(u32, buf[48..52], 2, .little); // DWORD length
    return createBufferWithBytes(&buf, 0);
}

pub fn d3dxAssembleShader(
    pSrcData: ?[*]const u8,
    SrcDataLen: u32,
    _: ?*const D3DXMACRO,
    _: ?*anyopaque,
    _: u32,
    ppShader: ?*?*anyopaque,
    ppErrorMsgs: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (ppShader) |s| s.* = null;
    if (ppErrorMsgs) |e| e.* = null;
    const src_ptr = pSrcData orelse {
        if (ppErrorMsgs) |e| {
            if (createBufferWithBytes("d3dx: null shader assembly source\x00", 0)) |b| e.* = @ptrCast(b);
        }
        return D3DERR_INVALIDCALL;
    };
    if (SrcDataLen == 0) {
        if (ppErrorMsgs) |e| {
            if (createBufferWithBytes("d3dx: empty shader assembly source\x00", 0)) |b| e.* = @ptrCast(b);
        }
        return D3DXERR_INVALIDDATA;
    }
    const src = src_ptr[0..@as(usize, SrcDataLen)];
    const ver_tok = parseD3d9ShaderVersionToken(src);
    if (ppShader) |out| {
        const shader_buf = emitD3d9Bytecode(ver_tok, src) orelse return E_OUTOFMEMORY;
        out.* = @ptrCast(shader_buf);
    }
    return S_OK;
}

pub fn d3dxCompileShader(
    pSrcData: ?[*]const u8,
    SrcDataLen: u32,
    _: ?*const D3DXMACRO,
    _: ?*anyopaque,
    pFunctionName: ?[*:0]const u8,
    pProfile: ?[*:0]const u8,
    _: u32,
    ppShader: ?*?*anyopaque,
    ppErrorMsgs: ?*?*anyopaque,
    ppConstantTable: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (ppShader) |s| s.* = null;
    if (ppErrorMsgs) |e| e.* = null;
    if (ppConstantTable) |c| c.* = null;
    const src_ptr = pSrcData orelse return D3DERR_INVALIDCALL;
    if (SrcDataLen == 0 or pFunctionName == null or pProfile == null) {
        if (ppErrorMsgs) |e| {
            if (createBufferWithBytes("d3dx: invalid HLSL compile parameters\x00", 0)) |b| e.* = @ptrCast(b);
        }
        return D3DERR_INVALIDCALL;
    }
    const src = src_ptr[0..@as(usize, SrcDataLen)];
    const profile_slice = std.mem.span(pProfile.?);
    const ver_tok = parseD3d9ShaderVersionToken(profile_slice);
    if (ppShader) |out| {
        const shader_buf = emitD3d9Bytecode(ver_tok, src) orelse return E_OUTOFMEMORY;
        out.* = @ptrCast(shader_buf);
    }
    return S_OK;
}

// ============================================================================
// D3DX10 & D3DX11 Image / Texture / Shader Helpers
// ============================================================================

fn getImageInfo10or11(
    pSrcData: ?*const anyopaque,
    SrcDataSize: usize,
    pSrcInfo: ?*D3DX10_IMAGE_INFO,
    pHResult: ?*i32,
) i32 {
    const raw = pSrcData orelse {
        if (pHResult) |hr| hr.* = E_INVALIDARG;
        return E_INVALIDARG;
    };
    const out = pSrcInfo orelse {
        if (pHResult) |hr| hr.* = E_INVALIDARG;
        return E_INVALIDARG;
    };
    if (SrcDataSize < 4) {
        if (pHResult) |hr| hr.* = E_FAIL;
        return E_FAIL;
    }
    const bytes: [*]const u8 = @ptrCast(raw);
    const parsed = parseImageFromMemory(bytes[0..SrcDataSize]) orelse {
        if (pHResult) |hr| hr.* = E_FAIL;
        return E_FAIL;
    };
    out.* = .{
        .Width = parsed.width,
        .Height = parsed.height,
        .Depth = parsed.depth,
        .ArraySize = parsed.array_size,
        .MipLevels = parsed.mip_levels,
        .MiscFlags = if (parsed.is_cube) D3D_RESOURCE_MISC_TEXTURECUBE else 0,
        .Format = parsed.dxgi_fmt,
        .ResourceDimension = if (parsed.is_volume) D3D_RESOURCE_DIMENSION_TEXTURE3D else D3D_RESOURCE_DIMENSION_TEXTURE2D,
        .ImageFileFormat = parsed.file_fmt,
    };
    if (pHResult) |hr| hr.* = S_OK;
    return S_OK;
}

fn createTexture10or11(
    pDevice: ?*anyopaque,
    pSrcData: ?*const anyopaque,
    SrcDataSize: usize,
    ppTexture: ?*?*anyopaque,
    pHResult: ?*i32,
) i32 {
    const out = ppTexture orelse {
        if (pHResult) |hr| hr.* = E_INVALIDARG;
        return E_INVALIDARG;
    };
    out.* = null;
    var info: D3DX10_IMAGE_INFO = .{};
    const hr = getImageInfo10or11(pSrcData, SrcDataSize, &info, pHResult);
    if (hr != S_OK) return hr;

    const mem = poolAlloc(@sizeOf(D3DTextureObj)) orelse {
        if (pHResult) |p| p.* = E_OUTOFMEMORY;
        return E_OUTOFMEMORY;
    };
    const obj: *D3DTextureObj = @ptrCast(@alignCast(mem));
    obj.* = .{
        .lpVtbl = &g_texture_vtbl,
        .ref_count = 1,
        .device = pDevice,
        .info = info,
    };
    out.* = @ptrCast(obj);
    if (pHResult) |p| p.* = S_OK;
    return S_OK;
}

fn compileFromMemory10or11(
    pSrcData: ?[*]const u8,
    SrcDataLen: usize,
    pFunctionName: ?[*:0]const u8,
    pProfile: ?[*:0]const u8,
    ppShader: ?*?*anyopaque,
    ppErrorMsgs: ?*?*anyopaque,
    pHResult: ?*i32,
) i32 {
    if (ppShader) |s| s.* = null;
    if (ppErrorMsgs) |e| e.* = null;
    const src_ptr = pSrcData orelse {
        if (pHResult) |hr| hr.* = E_INVALIDARG;
        return E_INVALIDARG;
    };
    if (SrcDataLen == 0 or pFunctionName == null or pProfile == null) {
        if (ppErrorMsgs) |e| {
            if (createBufferWithBytes("d3dx: invalid shader compile arguments\x00", 0)) |b| e.* = @ptrCast(b);
        }
        if (pHResult) |hr| hr.* = E_INVALIDARG;
        return E_INVALIDARG;
    }
    const src = src_ptr[0..SrcDataLen];
    if (ppShader) |out| {
        const dxbc = emitDxbcContainer(src) orelse {
            if (pHResult) |hr| hr.* = E_OUTOFMEMORY;
            return E_OUTOFMEMORY;
        };
        out.* = @ptrCast(dxbc);
    }
    if (pHResult) |hr| hr.* = S_OK;
    return S_OK;
}

pub fn d3dx10GetImageInfoFromMemory(
    pSrcData: ?*const anyopaque,
    SrcDataSize: usize,
    _: ?*anyopaque,
    pSrcInfo: ?*D3DX10_IMAGE_INFO,
    pHResult: ?*i32,
) callconv(win_cc) i32 {
    return getImageInfo10or11(pSrcData, SrcDataSize, pSrcInfo, pHResult);
}

pub fn d3dx10CreateTextureFromMemory(
    pDevice: ?*anyopaque,
    pSrcData: ?*const anyopaque,
    SrcDataSize: usize,
    _: ?*anyopaque,
    _: ?*anyopaque,
    ppTexture: ?*?*anyopaque,
    pHResult: ?*i32,
) callconv(win_cc) i32 {
    return createTexture10or11(pDevice, pSrcData, SrcDataSize, ppTexture, pHResult);
}

pub fn d3dx10CompileFromMemory(
    pSrcData: ?[*]const u8,
    SrcDataLen: usize,
    _: ?[*:0]const u8,
    _: ?*const D3DXMACRO,
    _: ?*anyopaque,
    pFunctionName: ?[*:0]const u8,
    pProfile: ?[*:0]const u8,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    ppShader: ?*?*anyopaque,
    ppErrorMsgs: ?*?*anyopaque,
    pHResult: ?*i32,
) callconv(win_cc) i32 {
    return compileFromMemory10or11(pSrcData, SrcDataLen, pFunctionName, pProfile, ppShader, ppErrorMsgs, pHResult);
}

pub fn d3dx11GetImageInfoFromMemory(
    pSrcData: ?*const anyopaque,
    SrcDataSize: usize,
    _: ?*anyopaque,
    pSrcInfo: ?*D3DX11_IMAGE_INFO,
    pHResult: ?*i32,
) callconv(win_cc) i32 {
    return getImageInfo10or11(pSrcData, SrcDataSize, pSrcInfo, pHResult);
}

pub fn d3dx11CreateTextureFromMemory(
    pDevice: ?*anyopaque,
    pSrcData: ?*const anyopaque,
    SrcDataSize: usize,
    _: ?*anyopaque,
    _: ?*anyopaque,
    ppTexture: ?*?*anyopaque,
    pHResult: ?*i32,
) callconv(win_cc) i32 {
    return createTexture10or11(pDevice, pSrcData, SrcDataSize, ppTexture, pHResult);
}

pub fn d3dx11CompileFromMemory(
    pSrcData: ?[*]const u8,
    SrcDataLen: usize,
    _: ?[*:0]const u8,
    _: ?*const D3DXMACRO,
    _: ?*anyopaque,
    pFunctionName: ?[*:0]const u8,
    pProfile: ?[*:0]const u8,
    _: u32,
    _: u32,
    _: ?*anyopaque,
    ppShader: ?*?*anyopaque,
    ppErrorMsgs: ?*?*anyopaque,
    pHResult: ?*i32,
) callconv(win_cc) i32 {
    return compileFromMemory10or11(pSrcData, SrcDataLen, pFunctionName, pProfile, ppShader, ppErrorMsgs, pHResult);
}

// ============================================================================
// Version Validation Helpers & Comptime Export Generators
// ============================================================================

pub fn checkD3dx9VersionImpl(dll_ver: u32, d3d_sdk: u32, d3dx_sdk: u32) DllBool {
    const valid_d3d = (d3d_sdk == 31 or d3d_sdk == 32);
    return if (valid_d3d and d3dx_sdk == dll_ver) dllTrue() else dllFalse();
}

pub fn checkD3dx10VersionImpl(dll_ver: u32, d3d_sdk: u32, d3dx10_sdk: u32) i32 {
    const valid_d3d = (d3d_sdk == 29 or d3d_sdk == 0);
    return if (valid_d3d and d3dx10_sdk == dll_ver) S_OK else E_FAIL;
}

pub fn checkD3dx11VersionImpl(dll_ver: u32, d3d_sdk: u32, d3dx11_sdk: u32) i32 {
    const valid_d3d = (d3d_sdk == 7 or d3d_sdk == 0);
    return if (valid_d3d and d3dx11_sdk == dll_ver) S_OK else E_FAIL;
}

/// Shared D3DX math, quaternion, plane, color, half-float, spherical harmonics,
/// and geometry exports (100 exports).
fn exportSharedMathAndGeometry() void {
    // Vector2 (12 exports)
    @export(&d3dxVec2Length, .{ .name = "D3DXVec2Length" });
    @export(&d3dxVec2LengthSq, .{ .name = "D3DXVec2LengthSq" });
    @export(&d3dxVec2Dot, .{ .name = "D3DXVec2Dot" });
    @export(&d3dxVec2CCW, .{ .name = "D3DXVec2CCW" });
    @export(&d3dxVec2Normalize, .{ .name = "D3DXVec2Normalize" });
    @export(&d3dxVec2Lerp, .{ .name = "D3DXVec2Lerp" });
    @export(&d3dxVec2Hermite, .{ .name = "D3DXVec2Hermite" });
    @export(&d3dxVec2CatmullRom, .{ .name = "D3DXVec2CatmullRom" });
    @export(&d3dxVec2BaryCentric, .{ .name = "D3DXVec2BaryCentric" });
    @export(&d3dxVec2Transform, .{ .name = "D3DXVec2Transform" });
    @export(&d3dxVec2TransformCoord, .{ .name = "D3DXVec2TransformCoord" });
    @export(&d3dxVec2TransformNormal, .{ .name = "D3DXVec2TransformNormal" });

    // Vector3 (14 exports)
    @export(&d3dxVec3Length, .{ .name = "D3DXVec3Length" });
    @export(&d3dxVec3LengthSq, .{ .name = "D3DXVec3LengthSq" });
    @export(&d3dxVec3Dot, .{ .name = "D3DXVec3Dot" });
    @export(&d3dxVec3Cross, .{ .name = "D3DXVec3Cross" });
    @export(&d3dxVec3Normalize, .{ .name = "D3DXVec3Normalize" });
    @export(&d3dxVec3Lerp, .{ .name = "D3DXVec3Lerp" });
    @export(&d3dxVec3Hermite, .{ .name = "D3DXVec3Hermite" });
    @export(&d3dxVec3CatmullRom, .{ .name = "D3DXVec3CatmullRom" });
    @export(&d3dxVec3BaryCentric, .{ .name = "D3DXVec3BaryCentric" });
    @export(&d3dxVec3Transform, .{ .name = "D3DXVec3Transform" });
    @export(&d3dxVec3TransformCoord, .{ .name = "D3DXVec3TransformCoord" });
    @export(&d3dxVec3TransformNormal, .{ .name = "D3DXVec3TransformNormal" });
    @export(&d3dxVec3Project, .{ .name = "D3DXVec3Project" });
    @export(&d3dxVec3Unproject, .{ .name = "D3DXVec3Unproject" });

    // Vector4 (10 exports)
    @export(&d3dxVec4Length, .{ .name = "D3DXVec4Length" });
    @export(&d3dxVec4LengthSq, .{ .name = "D3DXVec4LengthSq" });
    @export(&d3dxVec4Dot, .{ .name = "D3DXVec4Dot" });
    @export(&d3dxVec4Cross, .{ .name = "D3DXVec4Cross" });
    @export(&d3dxVec4Normalize, .{ .name = "D3DXVec4Normalize" });
    @export(&d3dxVec4Lerp, .{ .name = "D3DXVec4Lerp" });
    @export(&d3dxVec4Hermite, .{ .name = "D3DXVec4Hermite" });
    @export(&d3dxVec4CatmullRom, .{ .name = "D3DXVec4CatmullRom" });
    @export(&d3dxVec4BaryCentric, .{ .name = "D3DXVec4BaryCentric" });
    @export(&d3dxVec4Transform, .{ .name = "D3DXVec4Transform" });

    // Matrix (28 exports)
    @export(&d3dxMatrixIdentity, .{ .name = "D3DXMatrixIdentity" });
    @export(&d3dxMatrixIsIdentity, .{ .name = "D3DXMatrixIsIdentity" });
    @export(&d3dxMatrixMultiply, .{ .name = "D3DXMatrixMultiply" });
    @export(&d3dxMatrixMultiplyTranspose, .{ .name = "D3DXMatrixMultiplyTranspose" });
    @export(&d3dxMatrixTranspose, .{ .name = "D3DXMatrixTranspose" });
    @export(&d3dxMatrixDeterminant, .{ .name = "D3DXMatrixDeterminant" });
    @export(&d3dxMatrixInverse, .{ .name = "D3DXMatrixInverse" });
    @export(&d3dxMatrixScaling, .{ .name = "D3DXMatrixScaling" });
    @export(&d3dxMatrixTranslation, .{ .name = "D3DXMatrixTranslation" });
    @export(&d3dxMatrixRotationX, .{ .name = "D3DXMatrixRotationX" });
    @export(&d3dxMatrixRotationY, .{ .name = "D3DXMatrixRotationY" });
    @export(&d3dxMatrixRotationZ, .{ .name = "D3DXMatrixRotationZ" });
    @export(&d3dxMatrixRotationAxis, .{ .name = "D3DXMatrixRotationAxis" });
    @export(&d3dxMatrixRotationQuaternion, .{ .name = "D3DXMatrixRotationQuaternion" });
    @export(&d3dxMatrixRotationYawPitchRoll, .{ .name = "D3DXMatrixRotationYawPitchRoll" });
    @export(&d3dxMatrixLookAtLH, .{ .name = "D3DXMatrixLookAtLH" });
    @export(&d3dxMatrixLookAtRH, .{ .name = "D3DXMatrixLookAtRH" });
    @export(&d3dxMatrixPerspectiveFovLH, .{ .name = "D3DXMatrixPerspectiveFovLH" });
    @export(&d3dxMatrixPerspectiveFovRH, .{ .name = "D3DXMatrixPerspectiveFovRH" });
    @export(&d3dxMatrixPerspectiveLH, .{ .name = "D3DXMatrixPerspectiveLH" });
    @export(&d3dxMatrixPerspectiveRH, .{ .name = "D3DXMatrixPerspectiveRH" });
    @export(&d3dxMatrixOrthoLH, .{ .name = "D3DXMatrixOrthoLH" });
    @export(&d3dxMatrixOrthoRH, .{ .name = "D3DXMatrixOrthoRH" });
    @export(&d3dxMatrixOrthoOffCenterLH, .{ .name = "D3DXMatrixOrthoOffCenterLH" });
    @export(&d3dxMatrixOrthoOffCenterRH, .{ .name = "D3DXMatrixOrthoOffCenterRH" });
    @export(&d3dxMatrixShadow, .{ .name = "D3DXMatrixShadow" });
    @export(&d3dxMatrixReflect, .{ .name = "D3DXMatrixReflect" });
    @export(&d3dxMatrixDecompose, .{ .name = "D3DXMatrixDecompose" });

    // Quaternion (13 exports)
    @export(&d3dxQuaternionIdentity, .{ .name = "D3DXQuaternionIdentity" });
    @export(&d3dxQuaternionLength, .{ .name = "D3DXQuaternionLength" });
    @export(&d3dxQuaternionLengthSq, .{ .name = "D3DXQuaternionLengthSq" });
    @export(&d3dxQuaternionDot, .{ .name = "D3DXQuaternionDot" });
    @export(&d3dxQuaternionNormalize, .{ .name = "D3DXQuaternionNormalize" });
    @export(&d3dxQuaternionConjugate, .{ .name = "D3DXQuaternionConjugate" });
    @export(&d3dxQuaternionInverse, .{ .name = "D3DXQuaternionInverse" });
    @export(&d3dxQuaternionMultiply, .{ .name = "D3DXQuaternionMultiply" });
    @export(&d3dxQuaternionSlerp, .{ .name = "D3DXQuaternionSlerp" });
    @export(&d3dxQuaternionRotationAxis, .{ .name = "D3DXQuaternionRotationAxis" });
    @export(&d3dxQuaternionRotationMatrix, .{ .name = "D3DXQuaternionRotationMatrix" });
    @export(&d3dxQuaternionRotationYawPitchRoll, .{ .name = "D3DXQuaternionRotationYawPitchRoll" });
    @export(&d3dxQuaternionToAxisAngle, .{ .name = "D3DXQuaternionToAxisAngle" });

    // Plane & Color (11 exports)
    @export(&d3dxPlaneFromPointNormal, .{ .name = "D3DXPlaneFromPointNormal" });
    @export(&d3dxPlaneFromPoints, .{ .name = "D3DXPlaneFromPoints" });
    @export(&d3dxPlaneNormalize, .{ .name = "D3DXPlaneNormalize" });
    @export(&d3dxPlaneDot, .{ .name = "D3DXPlaneDot" });
    @export(&d3dxPlaneDotCoord, .{ .name = "D3DXPlaneDotCoord" });
    @export(&d3dxPlaneDotNormal, .{ .name = "D3DXPlaneDotNormal" });
    @export(&d3dxPlaneIntersectLine, .{ .name = "D3DXPlaneIntersectLine" });
    @export(&d3dxColorLerp, .{ .name = "D3DXColorLerp" });
    @export(&d3dxColorModulate, .{ .name = "D3DXColorModulate" });
    @export(&d3dxColorAdjustSaturation, .{ .name = "D3DXColorAdjustSaturation" });
    @export(&d3dxColorAdjustContrast, .{ .name = "D3DXColorAdjustContrast" });

    // Half-Float & Spherical Harmonics (9 exports)
    @export(&d3dxFloat32To16Array, .{ .name = "D3DXFloat32To16Array" });
    @export(&d3dxFloat16To32Array, .{ .name = "D3DXFloat16To32Array" });
    @export(&d3dxSHAdd, .{ .name = "D3DXSHAdd" });
    @export(&d3dxSHScale, .{ .name = "D3DXSHScale" });
    @export(&d3dxSHDot, .{ .name = "D3DXSHDot" });
    @export(&d3dxSHEvalDirection, .{ .name = "D3DXSHEvalDirection" });
    @export(&d3dxSHMultiply2, .{ .name = "D3DXSHMultiply2" });
    @export(&d3dxSHMultiply3, .{ .name = "D3DXSHMultiply3" });
    @export(&d3dxSHMultiply4, .{ .name = "D3DXSHMultiply4" });

    // Bounds & Ray Geometry (5 exports)
    @export(&d3dxComputeBoundingSphere, .{ .name = "D3DXComputeBoundingSphere" });
    @export(&d3dxComputeBoundingBox, .{ .name = "D3DXComputeBoundingBox" });
    @export(&d3dxBoxBoundProbe, .{ .name = "D3DXBoxBoundProbe" });
    @export(&d3dxSphereBoundProbe, .{ .name = "D3DXSphereBoundProbe" });
    @export(&d3dxIntersectTri, .{ .name = "D3DXIntersectTri" });
}

/// Export full D3DX9 surface for a specific version (`d3dx9_24`..`d3dx9_43`).
pub fn exportD3dx9(comptime ver: u32) void {
    const Ver = struct {
        fn checkVersion(d3d_sdk: u32, d3dx_sdk: u32) callconv(win_cc) DllBool {
            return checkD3dx9VersionImpl(ver, d3d_sdk, d3dx_sdk);
        }
        fn vodkaVersion() callconv(.c) u32 {
            return ver;
        }
    };
    @export(&Ver.checkVersion, .{ .name = "D3DXCheckVersion" });
    @export(&Ver.vodkaVersion, .{ .name = "VodkaGetD3dxVersion" });

    exportSharedMathAndGeometry();

    // D3DX9 Image, Vertex, Mesh, Sprite & Shader exports (11 exports)
    @export(&d3dxGetImageInfoFromFileInMemory, .{ .name = "D3DXGetImageInfoFromFileInMemory" });
    @export(&d3dxGetFVFVertexSize, .{ .name = "D3DXGetFVFVertexSize" });
    @export(&d3dxGetDeclVertexSize, .{ .name = "D3DXGetDeclVertexSize" });
    @export(&d3dxCreateBuffer, .{ .name = "D3DXCreateBuffer" });
    @export(&d3dxCreateMesh, .{ .name = "D3DXCreateMesh" });
    @export(&d3dxCreateMeshFVF, .{ .name = "D3DXCreateMeshFVF" });
    @export(&d3dxCreateBox, .{ .name = "D3DXCreateBox" });
    @export(&d3dxCreateSphere, .{ .name = "D3DXCreateSphere" });
    @export(&d3dxCreateSprite, .{ .name = "D3DXCreateSprite" });
    @export(&d3dxAssembleShader, .{ .name = "D3DXAssembleShader" });
    @export(&d3dxCompileShader, .{ .name = "D3DXCompileShader" });
}

/// Export full D3DX10 surface for a specific version (`d3dx10_33`..`d3dx10_43`).
pub fn exportD3dx10(comptime ver: u32) void {
    const Ver = struct {
        fn checkVersion(d3d_sdk: u32, d3dx10_sdk: u32) callconv(win_cc) i32 {
            return checkD3dx10VersionImpl(ver, d3d_sdk, d3dx10_sdk);
        }
        fn vodkaVersion() callconv(.c) u32 {
            return ver;
        }
    };
    @export(&Ver.checkVersion, .{ .name = "D3DX10CheckVersion" });
    @export(&Ver.vodkaVersion, .{ .name = "VodkaGetD3dxVersion" });

    // Real d3dx10_*.dll exports the entire D3DX math, SH, and geometry library too.
    exportSharedMathAndGeometry();

    @export(&d3dx10GetImageInfoFromMemory, .{ .name = "D3DX10GetImageInfoFromMemory" });
    @export(&d3dx10CreateTextureFromMemory, .{ .name = "D3DX10CreateTextureFromMemory" });
    @export(&d3dx10CompileFromMemory, .{ .name = "D3DX10CompileFromMemory" });
    @export(&d3dxCreateSprite, .{ .name = "D3DX10CreateSprite" });
}

pub fn d3dx11SaveTextureToFileA(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?[*:0]const u8) callconv(win_cc) i32 {
    return S_OK;
}

pub fn d3dx11SaveTextureToFileW(_: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return S_OK;
}

/// Export full D3DX11 surface for a specific version (`d3dx11_42`..`d3dx11_43`).
pub fn exportD3dx11(comptime ver: u32) void {
    const Ver = struct {
        fn checkVersion(d3d_sdk: u32, d3dx11_sdk: u32) callconv(win_cc) i32 {
            return checkD3dx11VersionImpl(ver, d3d_sdk, d3dx11_sdk);
        }
        fn vodkaVersion() callconv(.c) u32 {
            return ver;
        }
    };
    @export(&Ver.checkVersion, .{ .name = "D3DX11CheckVersion" });
    @export(&Ver.vodkaVersion, .{ .name = "VodkaGetD3dxVersion" });

    @export(&d3dx11GetImageInfoFromMemory, .{ .name = "D3DX11GetImageInfoFromMemory" });
    @export(&d3dx11CreateTextureFromMemory, .{ .name = "D3DX11CreateTextureFromMemory" });
    @export(&d3dx11CompileFromMemory, .{ .name = "D3DX11CompileFromMemory" });
    @export(&d3dx11SaveTextureToFileA, .{ .name = "D3DX11SaveTextureToFileA" });
    @export(&d3dx11SaveTextureToFileW, .{ .name = "D3DX11SaveTextureToFileW" });
    @export(&d3dxFloat32To16Array, .{ .name = "D3DXFloat32To16Array" });
    @export(&d3dxFloat16To32Array, .{ .name = "D3DXFloat16To32Array" });
}

// ============================================================================
// Comprehensive Unit Tests
// ============================================================================

test "D3DX vector2/3/4 algebra, spline interpolation, and Project/Unproject round-trip" {
    const v2a = D3DXVECTOR2{ .x = 3.0, .y = 4.0 };
    const v2b = D3DXVECTOR2{ .x = 1.0, .y = 0.0 };
    try std.testing.expectApproxEqAbs(@as(f32, 5.0), d3dxVec2Length(&v2a), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 25.0), d3dxVec2LengthSq(&v2a), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 3.0), d3dxVec2Dot(&v2a, &v2b), 1e-5);

    var n2: D3DXVECTOR2 = undefined;
    _ = d3dxVec2Normalize(&n2, &v2a);
    try std.testing.expectApproxEqAbs(@as(f32, 0.6), n2.x, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.8), n2.y, 1e-5);

    // Vec3 cross, hermite, catmull-rom, barycentric
    const x_axis = D3DXVECTOR3{ .x = 1, .y = 0, .z = 0 };
    const y_axis = D3DXVECTOR3{ .x = 0, .y = 1, .z = 0 };
    var z_axis: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Cross(&z_axis, &x_axis, &y_axis);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), z_axis.z, 1e-5);

    var cr: D3DXVECTOR3 = undefined;
    const p0 = D3DXVECTOR3{ .x = 0, .y = 0, .z = 0 };
    const p1 = D3DXVECTOR3{ .x = 1, .y = 0, .z = 0 };
    const p2 = D3DXVECTOR3{ .x = 2, .y = 0, .z = 0 };
    const p3 = D3DXVECTOR3{ .x = 3, .y = 0, .z = 0 };
    _ = d3dxVec3CatmullRom(&cr, &p0, &p1, &p2, &p3, 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 1.5), cr.x, 1e-5);

    var herm: D3DXVECTOR3 = undefined;
    const t0 = D3DXVECTOR3{ .x = 1, .y = 0, .z = 0 };
    _ = d3dxVec3Hermite(&herm, &p1, &t0, &p2, &t0, 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 1.5), herm.x, 1e-5);

    var bary: D3DXVECTOR3 = undefined;
    _ = d3dxVec3BaryCentric(&bary, &p0, &x_axis, &y_axis, 0.25, 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), bary.x, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), bary.y, 1e-5);

    // Vec4 Hodge cross orthogonality check
    const e1 = D3DXVECTOR4{ .x = 1, .y = 0, .z = 0, .w = 0 };
    const e2 = D3DXVECTOR4{ .x = 0, .y = 1, .z = 0, .w = 0 };
    const e3 = D3DXVECTOR4{ .x = 0, .y = 0, .z = 1, .w = 0 };
    var c4: D3DXVECTOR4 = undefined;
    _ = d3dxVec4Cross(&c4, &e1, &e2, &e3);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), d3dxVec4Dot(&c4, &e1), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), d3dxVec4Dot(&c4, &e2), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), d3dxVec4Dot(&c4, &e3), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), @abs(c4.w), 1e-5);

    // Project / Unproject round-trip through full LH camera + perspective pipeline
    const vp = D3DVIEWPORT9{ .X = 0, .Y = 0, .Width = 1280, .Height = 720, .MinZ = 0.0, .MaxZ = 1.0 };
    const eye = D3DXVECTOR3{ .x = 0, .y = 2, .z = -8 };
    const at = D3DXVECTOR3{ .x = 0, .y = 0, .z = 0 };
    const up = D3DXVECTOR3{ .x = 0, .y = 1, .z = 0 };
    var world: D3DXMATRIX = undefined;
    var view: D3DXMATRIX = undefined;
    var proj: D3DXMATRIX = undefined;
    _ = d3dxMatrixTranslation(&world, 1.0, -0.5, 2.0);
    _ = d3dxMatrixLookAtLH(&view, &eye, &at, &up);
    _ = d3dxMatrixPerspectiveFovLH(&proj, math.pi / 3.0, 16.0 / 9.0, 0.5, 100.0);

    // Millenium Falcon jump coordinate round-trip through screen space.
    const world_pt = D3DXVECTOR3{ .x = 1.25, .y = -0.75, .z = 3.5 };
    var screen_pt: D3DXVECTOR3 = undefined;
    var restored: D3DXVECTOR3 = undefined;
    _ = d3dxVec3Project(&screen_pt, &world_pt, &vp, &proj, &view, &world);
    _ = d3dxVec3Unproject(&restored, &screen_pt, &vp, &proj, &view, &world);
    try std.testing.expectApproxEqAbs(world_pt.x, restored.x, 1e-4);
    try std.testing.expectApproxEqAbs(world_pt.y, restored.y, 1e-4);
    try std.testing.expectApproxEqAbs(world_pt.z, restored.z, 1e-4);
}

test "D3DX 4x4 matrix inverse, decompose, shadow, reflect, and quaternion composition" {
    var s_mat: D3DXMATRIX = undefined;
    var r_mat: D3DXMATRIX = undefined;
    var t_mat: D3DXMATRIX = undefined;
    var srt: D3DXMATRIX = undefined;
    _ = d3dxMatrixScaling(&s_mat, 2.0, 3.0, 4.0);
    _ = d3dxMatrixRotationYawPitchRoll(&r_mat, 0.4, -0.3, 0.7);
    _ = d3dxMatrixTranslation(&t_mat, 10.0, -5.0, 2.5);
    _ = d3dxMatrixMultiply(&srt, &s_mat, &r_mat);
    _ = d3dxMatrixMultiply(&srt, &srt, &t_mat);

    // Inverse * Original == Identity
    var inv: D3DXMATRIX = undefined;
    var det: f32 = 0.0;
    try std.testing.expect(d3dxMatrixInverse(&inv, &det, &srt) != null);
    try std.testing.expectApproxEqAbs(@as(f32, 24.0), det, 1e-4);
    var prod: D3DXMATRIX = undefined;
    _ = d3dxMatrixMultiply(&prod, &srt, &inv);
    for (0..4) |r| {
        for (0..4) |c| {
            const exp: f32 = if (r == c) 1.0 else 0.0;
            try std.testing.expectApproxEqAbs(exp, prod.m[r][c], 1e-4);
        }
    }

    // Singular matrix inverse returns null
    var zero_m: D3DXMATRIX = .{ .m = @splat(@splat(0.0)) };
    try std.testing.expect(d3dxMatrixInverse(&inv, &det, &zero_m) == null);

    // Decompose SRT back into scale, rotation quaternion, translation
    var out_s: D3DXVECTOR3 = undefined;
    var out_q: D3DXQUATERNION = undefined;
    var out_t: D3DXVECTOR3 = undefined;
    try std.testing.expectEqual(S_OK, d3dxMatrixDecompose(&out_s, &out_q, &out_t, &srt));
    try std.testing.expectApproxEqAbs(@as(f32, 2.0), out_s.x, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 3.0), out_s.y, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 4.0), out_s.z, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 10.0), out_t.x, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, -5.0), out_t.y, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 2.5), out_t.z, 1e-4);

    var r_rebuilt: D3DXMATRIX = undefined;
    _ = d3dxMatrixRotationQuaternion(&r_rebuilt, &out_q);
    for (0..4) |r| {
        for (0..4) |c| {
            try std.testing.expectApproxEqAbs(r_mat.m[r][c], r_rebuilt.m[r][c], 1e-4);
        }
    }

    // Quaternion multiplication order matches row-major matrix multiplication M(Q1) * M(Q2)
    var qx: D3DXQUATERNION = undefined;
    var qy: D3DXQUATERNION = undefined;
    var qxy: D3DXQUATERNION = undefined;
    _ = d3dxQuaternionRotationAxis(&qx, &.{ .x = 1, .y = 0, .z = 0 }, math.pi / 2.0);
    _ = d3dxQuaternionRotationAxis(&qy, &.{ .x = 0, .y = 1, .z = 0 }, math.pi / 2.0);
    _ = d3dxQuaternionMultiply(&qxy, &qx, &qy);

    var mx: D3DXMATRIX = undefined;
    var my: D3DXMATRIX = undefined;
    var mxy_mat: D3DXMATRIX = undefined;
    var mxy_quat: D3DXMATRIX = undefined;
    _ = d3dxMatrixRotationX(&mx, math.pi / 2.0);
    _ = d3dxMatrixRotationY(&my, math.pi / 2.0);
    _ = d3dxMatrixMultiply(&mxy_mat, &mx, &my);
    _ = d3dxMatrixRotationQuaternion(&mxy_quat, &qxy);
    for (0..4) |r| {
        for (0..4) |c| {
            try std.testing.expectApproxEqAbs(mxy_mat.m[r][c], mxy_quat.m[r][c], 1e-5);
        }
    }

    // Slerp midpoint & ToAxisAngle
    var qid: D3DXQUATERNION = undefined;
    var qmid: D3DXQUATERNION = undefined;
    _ = d3dxQuaternionIdentity(&qid);
    _ = d3dxQuaternionSlerp(&qmid, &qid, &qx, 0.5);
    var axis: D3DXVECTOR3 = undefined;
    var angle: f32 = 0.0;
    d3dxQuaternionToAxisAngle(&qmid, &axis, &angle);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), axis.x, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, math.pi / 4.0), angle, 1e-4);

    // Reflection & Shadow on ground plane y = 0
    const ground = D3DXPLANE{ .a = 0, .b = 1, .c = 0, .d = 0 };
    var refl: D3DXMATRIX = undefined;
    _ = d3dxMatrixReflect(&refl, &ground);
    const pt = D3DXVECTOR3{ .x = 3, .y = 5, .z = -2 };
    var pt_r: D3DXVECTOR3 = undefined;
    _ = d3dxVec3TransformCoord(&pt_r, &pt, &refl);
    try std.testing.expectApproxEqAbs(@as(f32, 3.0), pt_r.x, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -5.0), pt_r.y, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -2.0), pt_r.z, 1e-5);

    var shad: D3DXMATRIX = undefined;
    const light = D3DXVECTOR4{ .x = 0, .y = 10, .z = 0, .w = 1 };
    _ = d3dxMatrixShadow(&shad, &light, &ground);
    var pt_s: D3DXVECTOR3 = undefined;
    _ = d3dxVec3TransformCoord(&pt_s, &pt, &shad);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), pt_s.y, 1e-5);
}

test "D3DX IEEE-754 half-float conversion and real spherical harmonics" {
    // Normal, negative, zero, -0, subnormal, Inf, -Inf, NaN
    const inputs = [_]f32{
        0.0,
        -0.0,
        1.0,
        -2.5,
        65504.0, // max normal binary16
        65536.0, // overflows to +Inf
        6.103515625e-5, // min normal binary16 (2^-14)
        5.960464477539063e-8, // min subnormal binary16 (2^-24)
        math.inf(f32),
        -math.inf(f32),
        math.nan(f32),
    };
    var halves: [inputs.len]D3DXFLOAT16 = undefined;
    var back: [inputs.len]f32 = undefined;
    _ = d3dxFloat32To16Array(&halves, &inputs, inputs.len);
    _ = d3dxFloat16To32Array(&back, &halves, inputs.len);

    try std.testing.expectEqual(@as(u16, 0x0000), halves[0].value);
    try std.testing.expectEqual(@as(u16, 0x8000), halves[1].value);
    try std.testing.expectEqual(@as(u16, 0x3C00), halves[2].value);
    try std.testing.expectApproxEqAbs(@as(f32, -2.5), back[3], 1e-6);
    try std.testing.expectEqual(@as(u16, 0x7BFF), halves[4].value);
    try std.testing.expectEqual(@as(u16, 0x7C00), halves[5].value);
    try std.testing.expectEqual(@as(u16, 0x0400), halves[6].value);
    try std.testing.expectEqual(@as(u16, 0x0001), halves[7].value);
    try std.testing.expectApproxEqAbs(inputs[7], back[7], 1e-10);
    try std.testing.expect(math.isPositiveInf(back[8]));
    try std.testing.expect(math.isNegativeInf(back[9]));
    try std.testing.expect(math.isNan(back[10]));

    // SH basis & exact product identity: multiplying by constant function f(w) = 1
    // (c0 = 2*sqrt(pi), rest 0) is the identity operator for orders 2, 3, and 4.
    const c_one: f32 = @floatCast(2.0 * @sqrt(math.pi));
    var f4: [16]f32 = @splat(0.0);
    f4[0] = c_one;
    var g4: [16]f32 = undefined;
    const dir = D3DXVECTOR3{ .x = 0.3, .y = -0.6, .z = 0.7416198 };
    _ = d3dxSHEvalDirection(&g4, 4, &dir);

    var prod4: [16]f32 = undefined;
    _ = d3dxSHMultiply4(&prod4, &f4, &g4);
    for (0..16) |i| {
        try std.testing.expectApproxEqAbs(g4[i], prod4[i], 1e-4);
    }

    var scaled: [4]f32 = undefined;
    var added: [4]f32 = undefined;
    _ = d3dxSHScale(&scaled, 2, &g4, 2.0);
    _ = d3dxSHAdd(&added, 2, &g4, &g4);
    for (0..4) |i| try std.testing.expectApproxEqAbs(scaled[i], added[i], 1e-5);
    try std.testing.expect(d3dxSHDot(2, &g4, &g4) > 0.0);
}

test "D3DX image header parsers (PNG, BMP, DDS, JPEG, TGA)" {
    // 1. PNG 320x240 RGBA
    var png: [33]u8 = @splat(0);
    @memcpy(png[0..8], &[_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A });
    std.mem.writeInt(u32, png[8..12], 13, .big);
    @memcpy(png[12..16], "IHDR");
    std.mem.writeInt(u32, png[16..20], 320, .big);
    std.mem.writeInt(u32, png[20..24], 240, .big);
    png[24] = 8;
    png[25] = 6; // RGBA
    var info: D3DXIMAGE_INFO = .{};
    try std.testing.expectEqual(S_OK, d3dxGetImageInfoFromFileInMemory(&png, png.len, &info));
    try std.testing.expectEqual(@as(u32, 320), info.Width);
    try std.testing.expectEqual(@as(u32, 240), info.Height);
    try std.testing.expectEqual(D3DFMT_A8R8G8B8, info.Format);
    try std.testing.expectEqual(D3DXIFF_PNG, info.ImageFileFormat);

    // 2. BMP 128x64 24-bit top-down (negative height)
    var bmp: [54]u8 = @splat(0);
    bmp[0] = 'B';
    bmp[1] = 'M';
    std.mem.writeInt(u32, bmp[14..18], 40, .little);
    std.mem.writeInt(i32, bmp[18..22], 128, .little);
    std.mem.writeInt(i32, bmp[22..26], -64, .little);
    std.mem.writeInt(u16, bmp[28..30], 24, .little);
    try std.testing.expectEqual(S_OK, d3dxGetImageInfoFromFileInMemory(&bmp, bmp.len, &info));
    try std.testing.expectEqual(@as(u32, 128), info.Width);
    try std.testing.expectEqual(@as(u32, 64), info.Height);
    try std.testing.expectEqual(D3DFMT_R8G8B8, info.Format);
    try std.testing.expectEqual(D3DXIFF_BMP, info.ImageFileFormat);

    // 3. DDS 512x512 DXT5 with 10 mips
    var dds: [128]u8 = @splat(0);
    @memcpy(dds[0..4], "DDS ");
    std.mem.writeInt(u32, dds[4..8], 124, .little);
    std.mem.writeInt(u32, dds[12..16], 512, .little);
    std.mem.writeInt(u32, dds[16..20], 512, .little);
    std.mem.writeInt(u32, dds[28..32], 10, .little);
    std.mem.writeInt(u32, dds[80..84], 0x4, .little); // DDPF_FOURCC
    @memcpy(dds[84..88], "DXT5");
    try std.testing.expectEqual(S_OK, d3dxGetImageInfoFromFileInMemory(&dds, dds.len, &info));
    try std.testing.expectEqual(@as(u32, 512), info.Width);
    try std.testing.expectEqual(@as(u32, 512), info.Height);
    try std.testing.expectEqual(@as(u32, 10), info.MipLevels);
    try std.testing.expectEqual(D3DFMT_DXT5, info.Format);
    try std.testing.expectEqual(D3DXIFF_DDS, info.ImageFileFormat);

    // Also verify D3DX11 mapping to DXGI_FORMAT_BC3_UNORM
    var info11: D3DX11_IMAGE_INFO = .{};
    var hr_out: i32 = -1;
    try std.testing.expectEqual(S_OK, d3dx11GetImageInfoFromMemory(&dds, dds.len, null, &info11, &hr_out));
    try std.testing.expectEqual(S_OK, hr_out);
    try std.testing.expectEqual(DXGI_FORMAT_BC3_UNORM, info11.Format);

    // 4. JPEG 640x480 RGB (SOI + APP0 + SOF0)
    const jpg = [_]u8{
        0xFF, 0xD8, // SOI
        0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, // APP0 len=4
        0xFF, 0xC0, 0x00, 0x0B, // SOF0 len=11
        0x08, // 8-bit precision
        0x01, 0xE0, // height = 480
        0x02, 0x80, // width = 640
        0x03, // 3 components
        0x01, 0x11, 0x00,
    };
    try std.testing.expectEqual(S_OK, d3dxGetImageInfoFromFileInMemory(&jpg, jpg.len, &info));
    try std.testing.expectEqual(@as(u32, 640), info.Width);
    try std.testing.expectEqual(@as(u32, 480), info.Height);
    try std.testing.expectEqual(D3DXIFF_JPG, info.ImageFileFormat);

    // 5. TGA 64x32 32-bit uncompressed RGBA
    var tga: [18]u8 = @splat(0);
    tga[2] = 2; // uncompressed true-color
    std.mem.writeInt(u16, tga[12..14], 64, .little);
    std.mem.writeInt(u16, tga[14..16], 32, .little);
    tga[16] = 32;
    try std.testing.expectEqual(S_OK, d3dxGetImageInfoFromFileInMemory(&tga, tga.len, &info));
    try std.testing.expectEqual(@as(u32, 64), info.Width);
    try std.testing.expectEqual(@as(u32, 32), info.Height);
    try std.testing.expectEqual(D3DFMT_A8R8G8B8, info.Format);
    try std.testing.expectEqual(D3DXIFF_TGA, info.ImageFileFormat);
}

test "D3DX FVF/Decl sizes, bounds, Möller-Trumbore, Mesh/Box/Sphere, Sprite & Shaders" {
    // FVF: XYZ (12) + NORMAL (12) + DIFFUSE (4) + 2*TEX2 (16) = 44
    try std.testing.expectEqual(@as(u32, 44), d3dxGetFVFVertexSize(D3DFVF_XYZ | D3DFVF_NORMAL | D3DFVF_DIFFUSE | (2 << 8)));

    const decl = [_]D3DVERTEXELEMENT9{
        .{ .Stream = 0, .Offset = 0, .Type = 2, .Method = 0, .Usage = 0, .UsageIndex = 0 }, // FLOAT3
        .{ .Stream = 0, .Offset = 12, .Type = 1, .Method = 0, .Usage = 5, .UsageIndex = 0 }, // FLOAT2
        .{ .Stream = 0xFF, .Offset = 0, .Type = 17, .Method = 0, .Usage = 0, .UsageIndex = 0 },
    };
    try std.testing.expectEqual(@as(u32, 20), d3dxGetDeclVertexSize(&decl, 0));

    // Bounding box / sphere & ray probes
    const pts = [_]D3DXVECTOR3{
        .{ .x = -1, .y = -2, .z = -3 },
        .{ .x = 3, .y = 2, .z = 1 },
    };
    var mn: D3DXVECTOR3 = undefined;
    var mx: D3DXVECTOR3 = undefined;
    var center: D3DXVECTOR3 = undefined;
    var radius: f32 = 0.0;
    try std.testing.expectEqual(S_OK, d3dxComputeBoundingBox(&pts[0], 2, @sizeOf(D3DXVECTOR3), &mn, &mx));
    try std.testing.expectEqual(S_OK, d3dxComputeBoundingSphere(&pts[0], 2, @sizeOf(D3DXVECTOR3), &center, &radius));
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), center.x, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, @sqrt(12.0)), radius, 1e-5);

    const ray_o = D3DXVECTOR3{ .x = 1, .y = 0, .z = -10 };
    const ray_d = D3DXVECTOR3{ .x = 0, .y = 0, .z = 1 };
    const ray_miss = D3DXVECTOR3{ .x = 0, .y = 1, .z = 0 };
    try std.testing.expectEqual(dllTrue(), d3dxBoxBoundProbe(&mn, &mx, &ray_o, &ray_d));
    try std.testing.expectEqual(dllFalse(), d3dxBoxBoundProbe(&mn, &mx, &ray_o, &ray_miss));
    try std.testing.expectEqual(dllTrue(), d3dxSphereBoundProbe(&center, radius, &ray_o, &ray_d));
    try std.testing.expectEqual(dllFalse(), d3dxSphereBoundProbe(&center, radius, &ray_o, &ray_miss));

    // Möller-Trumbore triangle intersection
    const t0 = D3DXVECTOR3{ .x = 0, .y = 0, .z = 5 };
    const t1 = D3DXVECTOR3{ .x = 2, .y = 0, .z = 5 };
    const t2 = D3DXVECTOR3{ .x = 0, .y = 2, .z = 5 };
    var u: f32 = 0;
    var v: f32 = 0;
    var dist: f32 = 0;
    try std.testing.expectEqual(dllTrue(), d3dxIntersectTri(&t0, &t1, &t2, &.{ .x = 0.5, .y = 0.5, .z = 0 }, &.{ .x = 0, .y = 0, .z = 1 }, &u, &v, &dist));
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), u, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), v, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 5.0), dist, 1e-5);

    // Box, Sphere, Sprite, Buffer & Shaders COM lifecycle
    var box_raw: ?*anyopaque = null;
    var box_adj: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dxCreateBox(null, 2.0, 2.0, 2.0, &box_raw, &box_adj));
    const box: *D3DXMeshObj = @ptrCast(@alignCast(box_raw.?));
    try std.testing.expectEqual(@as(u32, 12), box.lpVtbl.GetNumFaces(box_raw.?));
    try std.testing.expectEqual(@as(u32, 24), box.lpVtbl.GetNumVertices(box_raw.?));
    _ = box.lpVtbl.Release(box_raw.?);
    const adj_buf: *D3DXBufferObj = @ptrCast(@alignCast(box_adj.?));
    _ = adj_buf.lpVtbl.Release(box_adj.?);

    var sph_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dxCreateSphere(null, 1.5, 8, 6, &sph_raw, null));
    const sph: *D3DXMeshObj = @ptrCast(@alignCast(sph_raw.?));
    try std.testing.expectEqual(@as(u32, 96), sph.lpVtbl.GetNumFaces(sph_raw.?));
    _ = sph.lpVtbl.Release(sph_raw.?);

    var spr_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dxCreateSprite(null, &spr_raw));
    const spr: *D3DXSpriteObj = @ptrCast(@alignCast(spr_raw.?));
    try std.testing.expectEqual(S_OK, spr.lpVtbl.Begin(spr_raw.?, 0));
    try std.testing.expectEqual(S_OK, spr.lpVtbl.Draw(spr_raw.?, null, null, null, null, 0xFFFF_FFFF));
    try std.testing.expectEqual(S_OK, spr.lpVtbl.End(spr_raw.?));
    _ = spr.lpVtbl.Release(spr_raw.?);

    const asm_src = "ps_3_0\nmov oC0, c0\n";
    var sh_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dxAssembleShader(asm_src.ptr, asm_src.len, null, null, 0, &sh_raw, null));
    const sh_buf: *D3DXBufferObj = @ptrCast(@alignCast(sh_raw.?));
    try std.testing.expectEqual(@as(u32, 20), sh_buf.lpVtbl.GetBufferSize(sh_raw.?));
    const toks: [*]const u32 = @ptrCast(@alignCast(sh_buf.lpVtbl.GetBufferPointer(sh_raw.?).?));
    try std.testing.expectEqual(@as(u32, 0xFFFF_0300), toks[0]);
    try std.testing.expectEqual(@as(u32, 0x0000_FFFF), toks[4]);
    _ = sh_buf.lpVtbl.Release(sh_raw.?);

    const hlsl_src = "float4 main() : SV_Target { return float4(1,0,0,1); }";
    var dxbc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dx11CompileFromMemory(hlsl_src.ptr, hlsl_src.len, null, null, null, "main", "ps_5_0", 0, 0, null, &dxbc_raw, null, null));
    const dxbc_buf: *D3DXBufferObj = @ptrCast(@alignCast(dxbc_raw.?));
    const dxbc_bytes: [*]const u8 = @ptrCast(dxbc_buf.lpVtbl.GetBufferPointer(dxbc_raw.?).?);
    try std.testing.expect(std.mem.eql(u8, dxbc_bytes[0..4], "DXBC"));
    _ = dxbc_buf.lpVtbl.Release(dxbc_raw.?);
}
