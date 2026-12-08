// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE d3dcompiler_47.dll (x86_64, i386, aarch64).
// Full from-scratch HLSL/DXBC compiler, preprocessor, disassembler, reflector,
// stripper, blob-part inspector, and shader compressor backed by gfx/dxbc_compiler.zig.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx/gfx_core.zig");
const dxbc = @import("gfx/dxbc_compiler.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn VodkaGetD3dCompilerVersion() callconv(win_cc) u32 {
    return 47;
}

pub export fn D3DCreateBlob(size: usize, pp_blob: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dCreateBlob(size, pp_blob);
}

pub export fn D3DCompile(
    src_data: ?*const anyopaque,
    src_len: usize,
    src_name: ?[*:0]const u8,
    defines: ?*const anyopaque,
    include: ?*anyopaque,
    entry_point: ?[*:0]const u8,
    target: ?[*:0]const u8,
    flags1: u32,
    flags2: u32,
    pp_code: ?*?*anyopaque,
    pp_err: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dxbc.d3dCompile(src_data, src_len, src_name, defines, include, entry_point, target, flags1, flags2, pp_code, pp_err);
}

pub export fn D3DCompile2(
    src_data: ?*const anyopaque,
    src_len: usize,
    src_name: ?[*:0]const u8,
    defines: ?*const anyopaque,
    include: ?*anyopaque,
    entry_point: ?[*:0]const u8,
    target: ?[*:0]const u8,
    flags1: u32,
    flags2: u32,
    secondary_flags: u32,
    secondary_data: ?*const anyopaque,
    secondary_data_size: usize,
    pp_code: ?*?*anyopaque,
    pp_err: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dxbc.d3dCompile2(src_data, src_len, src_name, defines, include, entry_point, target, flags1, flags2, secondary_flags, secondary_data, secondary_data_size, pp_code, pp_err);
}

pub export fn D3DPreprocess(
    src_data: ?*const anyopaque,
    src_len: usize,
    src_name: ?[*:0]const u8,
    defines: ?*const anyopaque,
    include: ?*anyopaque,
    pp_code_text: ?*?*anyopaque,
    pp_err: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dxbc.d3dPreprocess(src_data, src_len, src_name, defines, include, pp_code_text, pp_err);
}

pub export fn D3DDisassemble(
    src_data: ?*const anyopaque,
    src_len: usize,
    flags: u32,
    comments: ?[*:0]const u8,
    pp_disasm: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dxbc.d3dDisassemble(src_data, src_len, flags, comments, pp_disasm);
}

pub export fn D3DReflect(src_data: ?*const anyopaque, src_len: usize, iid: ?*const anyopaque, pp_refl: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dReflect(src_data, src_len, iid, pp_refl);
}

pub export fn D3DStripShader(bytecode: ?*const anyopaque, len: usize, strip_flags: u32, pp_stripped: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dStripShader(bytecode, len, strip_flags, pp_stripped);
}

pub export fn D3DGetBlobPart(src_data: ?*const anyopaque, src_len: usize, part: u32, flags: u32, pp_part: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dGetBlobPart(src_data, src_len, part, flags, pp_part);
}

pub export fn D3DSetBlobPart(
    src_data: ?*const anyopaque,
    src_len: usize,
    part: u32,
    flags: u32,
    part_data: ?*const anyopaque,
    part_len: usize,
    pp_new_shader: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dxbc.d3dSetBlobPart(src_data, src_len, part, flags, part_data, part_len, pp_new_shader);
}

pub export fn D3DGetInputSignatureBlob(src_data: ?*const anyopaque, src_len: usize, pp_sig: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dGetBlobPart(src_data, src_len, dxbc.D3D_BLOB_INPUT_SIGNATURE_BLOB, 0, pp_sig);
}

pub export fn D3DGetOutputSignatureBlob(src_data: ?*const anyopaque, src_len: usize, pp_sig: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dGetBlobPart(src_data, src_len, dxbc.D3D_BLOB_OUTPUT_SIGNATURE_BLOB, 0, pp_sig);
}

pub export fn D3DGetDebugInfo(src_data: ?*const anyopaque, src_len: usize, pp_dbg: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dGetBlobPart(src_data, src_len, dxbc.D3D_BLOB_DEBUG_INFO, 0, pp_dbg);
}

pub export fn D3DCompressShaders(num_shaders: u32, shader_data: ?[*]const dxbc.D3DShaderData, flags: u32, pp_compressed: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dCompressShaders(num_shaders, shader_data, flags, pp_compressed);
}

pub export fn D3DDecompressShaders(
    src_data: ?*const anyopaque,
    src_len: usize,
    num_shaders: u32,
    start_idx: u32,
    indices: ?[*]const u32,
    flags: u32,
    pp_shaders: ?[*]?*anyopaque,
    p_total_shaders: ?*u32,
) callconv(win_cc) i32 {
    return dxbc.d3dDecompressShaders(src_data, src_len, num_shaders, start_idx, indices, flags, pp_shaders, p_total_shaders);
}

test "Vodka PE d3dcompiler_47 D3DCreateBlob" {
    var blob: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), D3DCreateBlob(64, &blob));
    try std.testing.expect(blob != null);
    defer _ = dxbc.g_blob_vtbl.Release(blob.?);
    try std.testing.expectEqual(@as(usize, 64), dxbc.g_blob_vtbl.GetBufferSize(blob.?));

    const hlsl = "float4 main(float4 p : POSITION) : SV_POSITION { return p; }";
    var code: ?*anyopaque = null;
    try std.testing.expectEqual(@as(i32, 0), D3DCompile(hlsl.ptr, hlsl.len, "v.hlsl", null, null, "main", "vs_5_0", 0, 0, &code, null));
    defer _ = dxbc.g_blob_vtbl.Release(code.?);
    try std.testing.expect(dxbc.dxbcVerifyHash(dxbc.blobSlice(code.?)));
    try std.testing.expectEqual(@as(u32, 47), VodkaGetD3dCompilerVersion());
}
