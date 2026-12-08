// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE d3dcompiler_46.dll (x86_64, i386, aarch64).
// From-scratch HLSL/DXBC compiler v46 backed by dxbc_compiler.zig.

const std = @import("std");
const builtin = @import("builtin");
const gfx = @import("gfx_core.zig");
const dxbc = @import("dxbc_compiler.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = gfx.win_cc;
const DllBool = gfx.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return gfx.dllTrue();
}

pub export fn VodkaGetD3dCompilerVersion() callconv(win_cc) u32 {
    return 46;
}

pub export fn D3DCreateBlob(size: usize, pp_blob: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dCreateBlob(size, pp_blob);
}

pub export fn D3DCompile(src: ?*const anyopaque, len: usize, name: ?[*:0]const u8, defs: ?*const anyopaque, inc: ?*anyopaque, entry: ?[*:0]const u8, tgt: ?[*:0]const u8, f1: u32, f2: u32, pp_code: ?*?*anyopaque, pp_err: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dCompile(src, len, name, defs, inc, entry, tgt, f1, f2, pp_code, pp_err);
}

pub export fn D3DCompile2(src: ?*const anyopaque, len: usize, name: ?[*:0]const u8, defs: ?*const anyopaque, inc: ?*anyopaque, entry: ?[*:0]const u8, tgt: ?[*:0]const u8, f1: u32, f2: u32, sf: u32, sd: ?*const anyopaque, sl: usize, pp_code: ?*?*anyopaque, pp_err: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dCompile2(src, len, name, defs, inc, entry, tgt, f1, f2, sf, sd, sl, pp_code, pp_err);
}

pub export fn D3DPreprocess(src: ?*const anyopaque, len: usize, name: ?[*:0]const u8, defs: ?*const anyopaque, inc: ?*anyopaque, pp_text: ?*?*anyopaque, pp_err: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dPreprocess(src, len, name, defs, inc, pp_text, pp_err);
}

pub export fn D3DDisassemble(src: ?*const anyopaque, len: usize, flags: u32, comments: ?[*:0]const u8, pp_disasm: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dDisassemble(src, len, flags, comments, pp_disasm);
}

pub export fn D3DReflect(src: ?*const anyopaque, len: usize, iid: ?*const anyopaque, pp_refl: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dReflect(src, len, iid, pp_refl);
}

pub export fn D3DStripShader(src: ?*const anyopaque, len: usize, flags: u32, pp_out: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dStripShader(src, len, flags, pp_out);
}

pub export fn D3DGetBlobPart(src: ?*const anyopaque, len: usize, part: u32, flags: u32, pp_part: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dGetBlobPart(src, len, part, flags, pp_part);
}

pub export fn D3DSetBlobPart(src: ?*const anyopaque, len: usize, part: u32, flags: u32, pdata: ?*const anyopaque, plen: usize, pp_out: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dSetBlobPart(src, len, part, flags, pdata, plen, pp_out);
}

pub export fn D3DGetInputSignatureBlob(src: ?*const anyopaque, len: usize, pp_sig: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dGetBlobPart(src, len, dxbc.D3D_BLOB_INPUT_SIGNATURE_BLOB, 0, pp_sig);
}

pub export fn D3DGetOutputSignatureBlob(src: ?*const anyopaque, len: usize, pp_sig: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dGetBlobPart(src, len, dxbc.D3D_BLOB_OUTPUT_SIGNATURE_BLOB, 0, pp_sig);
}

pub export fn D3DGetDebugInfo(src: ?*const anyopaque, len: usize, pp_dbg: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxbc.d3dGetBlobPart(src, len, dxbc.D3D_BLOB_DEBUG_INFO, 0, pp_dbg);
}

test "Vodka PE d3dcompiler_46 compile and version" {
    try std.testing.expectEqual(@as(u32, 46), VodkaGetD3dCompilerVersion());
    const src = "float4 main() : SV_TARGET { return float4(1,0,0,1); }";
    var code: ?*anyopaque = null;
    try std.testing.expectEqual(gfx.S_OK, D3DCompile(src.ptr, src.len, null, null, null, "main", "ps_5_0", 0, 0, &code, null));
    defer _ = dxbc.g_blob_vtbl.Release(code.?);
    try std.testing.expect(dxbc.dxbcVerifyHash(dxbc.blobSlice(code.?)));
}
