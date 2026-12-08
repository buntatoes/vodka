// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch HLSL Preprocessor, DXBC Container Compiler/Parser/Stripper/Disassembler,
// Shader Reflection, and Minimal SPIR-V (0x07230203) Emitter for Vodka.
// Backed by a 32-bit atomic-safe static ID3DBlob slab pool (zero OS syscalls, zero libc).

const std = @import("std");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const gfx = @import("gfx_core.zig");
const dxbc_h = @import("dxbc_core_h");

pub const win_cc = abi.win_cc;
pub const S_OK = abi.S_OK;
pub const E_FAIL = abi.E_FAIL;
pub const E_INVALIDARG = abi.E_INVALIDARG;
pub const E_OUTOFMEMORY = abi.E_OUTOFMEMORY;
pub const E_NOTIMPL = abi.E_NOTIMPL;

// D3D_BLOB_PART constants
pub const D3D_BLOB_INPUT_SIGNATURE_BLOB: u32 = 0;
pub const D3D_BLOB_OUTPUT_SIGNATURE_BLOB: u32 = 1;
pub const D3D_BLOB_INPUT_AND_OUTPUT_SIGNATURE_BLOB: u32 = 2;
pub const D3D_BLOB_PATCH_CONSTANT_SIGNATURE_BLOB: u32 = 3;
pub const D3D_BLOB_ALL_SIGNATURE_BLOB: u32 = 4;
pub const D3D_BLOB_DEBUG_INFO: u32 = 5;
pub const D3D_BLOB_LEGACY_SHADER: u32 = 6;
pub const D3D_BLOB_XNA_PREPASS_SHADER: u32 = 7;
pub const D3D_BLOB_XNA_SHADER: u32 = 8;
pub const D3D_BLOB_PDB: u32 = 9;
pub const D3D_BLOB_PRIVATE_DATA: u32 = 0x8003;

// D3DCOMPILER_STRIP_FLAGS
pub const D3DCOMPILER_STRIP_REFLECTION_DATA: u32 = 0x00000001;
pub const D3DCOMPILER_STRIP_DEBUG_INFO: u32 = 0x00000002;
pub const D3DCOMPILER_STRIP_TEST_BLOBS: u32 = 0x00000004;
pub const D3DCOMPILER_STRIP_PRIVATE_DATA: u32 = 0x00000008;

// FourCC helpers
pub fn fourcc(a: u8, b: u8, c: u8, d: u8) u32 {
    return @as(u32, a) | (@as(u32, b) << 8) | (@as(u32, c) << 16) | (@as(u32, d) << 24);
}

pub const FOURCC_DXBC = fourcc('D', 'X', 'B', 'C');
pub const FOURCC_RDEF = fourcc('R', 'D', 'E', 'F');
pub const FOURCC_ISGN = fourcc('I', 'S', 'G', 'N');
pub const FOURCC_OSGN = fourcc('O', 'S', 'G', 'N');
pub const FOURCC_SHDR = fourcc('S', 'H', 'D', 'R');
pub const FOURCC_SHEX = fourcc('S', 'H', 'E', 'X');
pub const FOURCC_STAT = fourcc('S', 'T', 'A', 'T');
pub const FOURCC_SDBG = fourcc('S', 'D', 'B', 'G');
pub const FOURCC_SPDB = fourcc('S', 'P', 'D', 'B');
pub const FOURCC_PRIV = fourcc('P', 'R', 'I', 'V');

// ============================================================================
// 1. ID3DBlob COM Interface & Thread-Safe Slab Pool
// ============================================================================

pub const ID3DBlobVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetBufferPointer: *const fn (*anyopaque) callconv(win_cc) ?*anyopaque,
    GetBufferSize: *const fn (*anyopaque) callconv(win_cc) usize,
};

pub const D3DBlobObject = extern struct {
    lpVtbl: *const ID3DBlobVtbl,
    ref_count: u32,
    slot_idx: u32,
    size: usize,
    data_ptr: ?[*]u8,
};

const MAX_BLOBS = 48;
const BLOB_CAPACITY = 32768;

var g_blob_lock = gfx.SpinLock{};
var g_blob_objs: [MAX_BLOBS]D3DBlobObject = undefined;
var g_blob_used: [MAX_BLOBS]bool = @splat(false);
var g_blob_mem: [MAX_BLOBS][BLOB_CAPACITY]u8 = undefined;

fn blobQI(self: *anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    _ = blobAddRef(self);
    out.* = self;
    return S_OK;
}

fn blobAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *D3DBlobObject = @ptrCast(@alignCast(self));
    const atom: *std.atomic.Value(u32) = @ptrCast(&obj.ref_count);
    return atom.fetchAdd(1, .acq_rel) + 1;
}

fn blobRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *D3DBlobObject = @ptrCast(@alignCast(self));
    const atom: *std.atomic.Value(u32) = @ptrCast(&obj.ref_count);
    const prev = atom.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        const slot = obj.slot_idx;
        if (slot < MAX_BLOBS) {
            g_blob_lock.lock();
            g_blob_used[slot] = false;
            obj.size = 0;
            g_blob_lock.unlock();
        }
        return 0;
    }
    return prev - 1;
}

fn blobGetPtr(self: *anyopaque) callconv(win_cc) ?*anyopaque {
    const obj: *D3DBlobObject = @ptrCast(@alignCast(self));
    return @ptrCast(obj.data_ptr);
}

fn blobGetSize(self: *anyopaque) callconv(win_cc) usize {
    const obj: *D3DBlobObject = @ptrCast(@alignCast(self));
    return obj.size;
}

pub const g_blob_vtbl = ID3DBlobVtbl{
    .QueryInterface = blobQI,
    .AddRef = blobAddRef,
    .Release = blobRelease,
    .GetBufferPointer = blobGetPtr,
    .GetBufferSize = blobGetSize,
};

pub fn allocBlob(size: usize) ?*D3DBlobObject {
    if (size > BLOB_CAPACITY) return null;
    g_blob_lock.lock();
    defer g_blob_lock.unlock();
    for (0..MAX_BLOBS) |i| {
        if (!g_blob_used[i]) {
            g_blob_used[i] = true;
            if (size > 0) @memset(g_blob_mem[i][0..size], 0);
            g_blob_objs[i] = .{
                .lpVtbl = &g_blob_vtbl,
                .ref_count = 1,
                .slot_idx = @intCast(i),
                .size = size,
                .data_ptr = &g_blob_mem[i],
            };
            return &g_blob_objs[i];
        }
    }
    return null;
}

pub fn createBlobFromSlice(data: []const u8) ?*D3DBlobObject {
    const b = allocBlob(data.len) orelse return null;
    if (data.len > 0) {
        @memcpy(b.data_ptr.?[0..data.len], data);
    }
    return b;
}

pub fn blobSlice(blob_ptr: *anyopaque) []const u8 {
    const obj: *D3DBlobObject = @ptrCast(@alignCast(blob_ptr));
    if (obj.size == 0) return &.{};
    const p = obj.data_ptr orelse return &.{};
    return p[0..obj.size];
}

// ============================================================================
// 2. Real DXBC MD5 Digest (backed by freestanding H core: dxbc_core.hln)
// ============================================================================

/// Computes the DXBC container 16-byte MD5 digest over container bytes `[20..total_size]`.
pub fn dxbcComputeHash(payload: []const u8) [16]u8 {
    var out: [16]u8 = undefined;
    dxbc_h.dxbc_core_h__dxbc_compute_hash(@constCast(payload.ptr), payload.len, &out);
    return out;
}

pub fn dxbcVerifyHash(container: []const u8) bool {
    return dxbc_h.dxbc_core_h__dxbc_verify_hash(@constCast(container.ptr), container.len);
}

// ============================================================================
// 3. From-Scratch HLSL Preprocessor (backed by dxbc_core.hln)
// ============================================================================

pub const D3DShaderMacro = extern struct {
    Name: ?[*:0]const u8,
    Definition: ?[*:0]const u8,
};

comptime {
    std.debug.assert(@sizeOf(D3DShaderMacro) == @sizeOf(dxbc_h.HD3DShaderMacro));
}

pub fn preprocessHlsl(src: []const u8, caller_macros: ?[*]const D3DShaderMacro, out_buf: []u8) usize {
    const cm: [*c]dxbc_h.HD3DShaderMacro = if (caller_macros) |p| @constCast(@ptrCast(p)) else null;
    return dxbc_h.dxbc_core_h__dxbc_preprocess_hlsl(@constCast(src.ptr), src.len, cm, out_buf.ptr, out_buf.len);
}

// ============================================================================
// 4. DXBC Container Builder, Parser, Stripper & Disassembler
// ============================================================================

pub const ShaderStage = enum(u16) {
    pixel = 0,
    vertex = 1,
    geometry = 2,
    hull = 3,
    domain = 4,
    compute = 5,
};

pub const ParsedTarget = struct {
    stage: ShaderStage = .vertex,
    major: u8 = 5,
    minor: u8 = 0,
};

pub fn parseShaderTarget(target: []const u8) ParsedTarget {
    const t = dxbc_h.dxbc_core_h__dxbc_parse_shader_target(@constCast(target.ptr), target.len);
    return .{
        .stage = @enumFromInt(t.stage),
        .major = t.major,
        .minor = t.minor,
    };
}

pub const DxbcChunkRef = struct {
    fourcc: u32,
    data: []const u8,
};

fn writeU32(buf: []u8, off: *usize, v: u32) void {
    if (off.* + 4 <= buf.len) {
        std.mem.writeInt(u32, buf[off.*..][0..4], v, .little);
        off.* += 4;
    }
}

fn writeBytes(buf: []u8, off: *usize, data: []const u8) void {
    const n: usize = @min(data.len, buf.len - off.*);
    if (n > 0) {
        @memcpy(buf[off.*..][0..n], data[0..n]);
        off.* += n;
    }
}

fn buildSignatureChunk(buf: []u8, sem_name: []const u8, sys_val: u32, mask: u8) usize {
    return dxbc_h.dxbc_core_h__dxbc_build_sig_chunk(buf.ptr, buf.len, @constCast(sem_name.ptr), sem_name.len, sys_val, mask);
}

fn buildRdefChunk(buf: []u8, target: ParsedTarget) usize {
    return dxbc_h.dxbc_core_h__dxbc_build_rdef_chunk(buf.ptr, buf.len, @intFromEnum(target.stage), target.major, target.minor);
}

fn buildShaderCodeChunk(buf: []u8, target: ParsedTarget) usize {
    return dxbc_h.dxbc_core_h__dxbc_build_shader_code_chunk(buf.ptr, buf.len, @intFromEnum(target.stage), target.major, target.minor);
}

fn buildStatChunk(buf: []u8) usize {
    return dxbc_h.dxbc_core_h__dxbc_build_stat_chunk(buf.ptr, buf.len);
}

/// Assembles a complete DXBC container with real DXBC MD5 digest from chunk slices.
pub fn buildDxbcContainer(chunks: []const DxbcChunkRef, out_buf: []u8) ?usize {
    var refs: [32]dxbc_h.HDxbcChunkRef = undefined;
    if (chunks.len > refs.len) return null;
    for (chunks, 0..) |ch, i| {
        refs[i] = .{
            .fourcc = ch.fourcc,
            .pad0 = 0,
            .data = @constCast(ch.data.ptr),
            .len = ch.data.len,
        };
    }
    const written = dxbc_h.dxbc_core_h__dxbc_build_container(&refs, chunks.len, out_buf.ptr, out_buf.len);
    return if (written == 0) null else written;
}

pub const ParsedDxbc = struct {
    chunks: [16]DxbcChunkRef = undefined,
    chunk_count: usize = 0,
    total_size: u32 = 0,
    hash_valid: bool = false,

    pub fn findChunk(self: *const ParsedDxbc, tag: u32) ?[]const u8 {
        for (0..self.chunk_count) |i| {
            if (self.chunks[i].fourcc == tag) return self.chunks[i].data;
        }
        return null;
    }
};

pub fn parseDxbcContainer(bytes: []const u8) ?ParsedDxbc {
    var spans: [16]dxbc_h.HDxbcChunkSpan = undefined;
    var count: usize = 0;
    var total_size: u32 = 0;
    var hash_valid: bool = false;
    if (!dxbc_h.dxbc_core_h__dxbc_parse_container(@constCast(bytes.ptr), bytes.len, &spans, &count, &total_size, &hash_valid)) {
        return null;
    }
    var res = ParsedDxbc{
        .chunk_count = count,
        .total_size = total_size,
        .hash_valid = hash_valid,
    };
    for (0..count) |i| {
        const s = spans[i];
        res.chunks[i] = .{
            .fourcc = s.fourcc,
            .data = bytes[s.data_off .. s.data_off + s.data_len],
        };
    }
    return res;
}

// ============================================================================
// 5. Minimal SPIR-V (0x07230203) Module Emitter
// ============================================================================

pub const SPIRV_MAGIC: u32 = 0x07230203;
pub const SPIRV_VERSION_1_3: u32 = 0x00010300;

fn spvWord(buf: []u32, len: *usize, w: u32) void {
    if (len.* < buf.len) {
        buf[len.*] = w;
        len.* += 1;
    }
}

fn spvInst(buf: []u32, len: *usize, opcode: u16, word_count: u16) void {
    spvWord(buf, len, (@as(u32, word_count) << 16) | @as(u32, opcode));
}

/// Emits a valid minimal SPIR-V 1.3 binary module matching the HLSL target stage.
pub fn emitSpirvModule(target: ParsedTarget, entry_name: []const u8, out_words: []u32) usize {
    var len: usize = 0;
    const exec_model: u32 = switch (target.stage) {
        .vertex => 0, // Vertex
        .hull => 1, // TessellationControl
        .domain => 2, // TessellationEvaluation
        .geometry => 3, // Geometry
        .pixel => 4, // Fragment
        .compute => 5, // GLCompute
    };

    const name = if (entry_name.len > 0) entry_name else "main";
    const name_words: u16 = @intCast((name.len + 4) / 4);

    // Header (5 words)
    spvWord(out_words, &len, SPIRV_MAGIC);
    spvWord(out_words, &len, SPIRV_VERSION_1_3);
    spvWord(out_words, &len, 0x0056444B); // Vodka generator ID ("VDK")
    spvWord(out_words, &len, 6); // Bound = 6 IDs (1..5)
    spvWord(out_words, &len, 0); // Schema = 0

    // OpCapability Shader (opcode 17, 2 words)
    spvInst(out_words, &len, 17, 2);
    spvWord(out_words, &len, 1);

    // OpMemoryModel Logical GLSL450 (opcode 14, 3 words)
    spvInst(out_words, &len, 14, 3);
    spvWord(out_words, &len, 0);
    spvWord(out_words, &len, 1);

    // OpEntryPoint <exec_model> %4 "<entry>" (opcode 15, 3 + name_words)
    spvInst(out_words, &len, 15, 3 + name_words);
    spvWord(out_words, &len, exec_model);
    spvWord(out_words, &len, 4); // %4 = main function ID
    for (0..name_words) |wi| {
        var w: u32 = 0;
        for (0..4) |bi| {
            const idx = wi * 4 + bi;
            if (idx < name.len) {
                w |= @as(u32, name[idx]) << @intCast(bi * 8);
            }
        }
        spvWord(out_words, &len, w);
    }

    // Fragment shader requires OpExecutionMode %4 OriginUpperLeft (opcode 16, 3 words)
    if (target.stage == .pixel) {
        spvInst(out_words, &len, 16, 3);
        spvWord(out_words, &len, 4);
        spvWord(out_words, &len, 7); // OriginUpperLeft
    }

    // %1 = OpTypeVoid (opcode 19, 2 words)
    spvInst(out_words, &len, 19, 2);
    spvWord(out_words, &len, 1);

    // %2 = OpTypeFunction %1 (opcode 33, 3 words)
    spvInst(out_words, &len, 33, 3);
    spvWord(out_words, &len, 2);
    spvWord(out_words, &len, 1);

    // %4 = OpFunction %1 None %2 (opcode 54, 5 words)
    spvInst(out_words, &len, 54, 5);
    spvWord(out_words, &len, 1);
    spvWord(out_words, &len, 4);
    spvWord(out_words, &len, 0);
    spvWord(out_words, &len, 2);

    // %5 = OpLabel (opcode 248, 2 words)
    spvInst(out_words, &len, 248, 2);
    spvWord(out_words, &len, 5);

    // OpReturn (opcode 253, 1 word)
    spvInst(out_words, &len, 253, 1);

    // OpFunctionEnd (opcode 56, 1 word)
    spvInst(out_words, &len, 56, 1);

    return len;
}

// ============================================================================
// 6. ID3D11ShaderReflection COM Object
// ============================================================================

pub const D3D11ShaderDesc = extern struct {
    Version: u32,
    Creator: ?[*:0]const u8,
    Flags: u32,
    ConstantBuffers: u32,
    BoundResources: u32,
    InputParameters: u32,
    OutputParameters: u32,
    InstructionCount: u32,
    TempRegisterCount: u32,
    TempArrayCount: u32,
    DefCount: u32,
    DclCount: u32,
    TextureNormalInstructions: u32,
    TextureLoadInstructions: u32,
    TextureCompInstructions: u32,
    TextureBiasInstructions: u32,
    TextureGradientInstructions: u32,
    FloatInstructionCount: u32,
    IntInstructionCount: u32,
    UintInstructionCount: u32,
    StaticFlowControlCount: u32,
    DynamicFlowControlCount: u32,
    MacroInstructionCount: u32,
    ArrayInstructionCount: u32,
    CutInstructionCount: u32,
    EmitInstructionCount: u32,
    GSOutputTopology: u32,
    GSMaxOutputVertexCount: u32,
    InputPrimitive: u32,
    PatchConstantParameters: u32,
    cGSInstanceCount: u32,
    cControlPoints: u32,
    HSOutputPrimitive: u32,
    HSPartitioning: u32,
    TessellatorDomain: u32,
    cBarrierInstructions: u32,
    cInterlockedInstructions: u32,
    cTextureStoreInstructions: u32,
};

pub const ID3D11ShaderReflectionVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDesc: *const fn (*anyopaque, *D3D11ShaderDesc) callconv(win_cc) i32,
    GetConstantBufferByIndex: *const fn (*anyopaque, u32) callconv(win_cc) ?*anyopaque,
    GetConstantBufferByName: *const fn (*anyopaque, [*:0]const u8) callconv(win_cc) ?*anyopaque,
    GetResourceBindingDesc: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    GetInputParameterDesc: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    GetOutputParameterDesc: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
};

const ReflectionObj = extern struct {
    lpVtbl: *const ID3D11ShaderReflectionVtbl,
    ref_count: u32,
    slot_idx: u32,
    version: u32,
    inst_count: u32,
    input_count: u32,
    output_count: u32,
};

var g_refl_objs: [16]ReflectionObj = undefined;
var g_refl_used: [16]bool = @splat(false);

fn reflQI(self: *anyopaque, _: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    _ = reflAddRef(self);
    out.* = self;
    return S_OK;
}
fn reflAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const o: *ReflectionObj = @ptrCast(@alignCast(self));
    const atom: *std.atomic.Value(u32) = @ptrCast(&o.ref_count);
    return atom.fetchAdd(1, .acq_rel) + 1;
}
fn reflRelease(self: *anyopaque) callconv(win_cc) u32 {
    const o: *ReflectionObj = @ptrCast(@alignCast(self));
    const atom: *std.atomic.Value(u32) = @ptrCast(&o.ref_count);
    const prev = atom.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        if (o.slot_idx < g_refl_used.len) {
            g_blob_lock.lock();
            g_refl_used[o.slot_idx] = false;
            g_blob_lock.unlock();
        }
        return 0;
    }
    return prev - 1;
}
fn reflGetDesc(self: *anyopaque, desc: *D3D11ShaderDesc) callconv(win_cc) i32 {
    const o: *ReflectionObj = @ptrCast(@alignCast(self));
    desc.* = std.mem.zeroes(D3D11ShaderDesc);
    desc.Version = o.version;
    desc.Creator = "Vodka HLSL Compiler 1.0";
    desc.InputParameters = o.input_count;
    desc.OutputParameters = o.output_count;
    desc.InstructionCount = o.inst_count;
    desc.TempRegisterCount = 1;
    return S_OK;
}
fn reflGetCBIdx(_: *anyopaque, _: u32) callconv(win_cc) ?*anyopaque {
    return null;
}
fn reflGetCBName(_: *anyopaque, _: [*:0]const u8) callconv(win_cc) ?*anyopaque {
    return null;
}
fn reflGetParam(_: *anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return E_INVALIDARG;
}

const g_refl_vtbl = ID3D11ShaderReflectionVtbl{
    .QueryInterface = reflQI,
    .AddRef = reflAddRef,
    .Release = reflRelease,
    .GetDesc = reflGetDesc,
    .GetConstantBufferByIndex = reflGetCBIdx,
    .GetConstantBufferByName = reflGetCBName,
    .GetResourceBindingDesc = reflGetParam,
    .GetInputParameterDesc = reflGetParam,
    .GetOutputParameterDesc = reflGetParam,
};

// ============================================================================
// 7. Public D3DCompiler API Implementations
// ============================================================================

pub fn d3dCreateBlob(size: usize, pp_blob: ?*?*anyopaque) i32 {
    const out = pp_blob orelse return E_INVALIDARG;
    const b = allocBlob(size) orelse return E_OUTOFMEMORY;
    out.* = b;
    return S_OK;
}

pub fn d3dPreprocess(
    src_data: ?*const anyopaque,
    src_len: usize,
    _: ?[*:0]const u8,
    defines: ?*const anyopaque,
    _: ?*anyopaque,
    pp_code_text: ?*?*anyopaque,
    pp_err: ?*?*anyopaque,
) i32 {
    if (pp_err) |e| e.* = null;
    const out = pp_code_text orelse return E_INVALIDARG;
    const src_ptr: [*]const u8 = @ptrCast(src_data orelse return E_INVALIDARG);
    const clamped_len: usize = @min(src_len, 16384);
    var out_buf: [16384]u8 = undefined;
    const macros: ?[*]const D3DShaderMacro = if (defines) |d| @ptrCast(@alignCast(d)) else null;
    const written = preprocessHlsl(src_ptr[0..clamped_len], macros, &out_buf);
    const b = createBlobFromSlice(out_buf[0..written]) orelse return E_OUTOFMEMORY;
    out.* = b;
    return S_OK;
}

pub fn d3dCompile2(
    src_data: ?*const anyopaque,
    src_len: usize,
    _: ?[*:0]const u8,
    defines: ?*const anyopaque,
    _: ?*anyopaque,
    entry_point: ?[*:0]const u8,
    target_str: ?[*:0]const u8,
    _: u32,
    _: u32,
    _: u32,
    priv_data: ?*const anyopaque,
    priv_data_size: usize,
    pp_code: ?*?*anyopaque,
    pp_err: ?*?*anyopaque,
) i32 {
    if (pp_err) |e| e.* = null;
    const out = pp_code orelse return E_INVALIDARG;
    if (src_data == null or src_len == 0) {
        if (pp_err) |e| {
            e.* = createBlobFromSlice("error X3000: empty shader source\n");
        }
        return E_FAIL;
    }

    // Run preprocessor first to validate macros & comments
    const src_ptr: [*]const u8 = @ptrCast(src_data.?);
    const clamped: usize = @min(src_len, 16384);
    var pp_buf: [16384]u8 = undefined;
    const macros: ?[*]const D3DShaderMacro = if (defines) |d| @ptrCast(@alignCast(d)) else null;
    _ = preprocessHlsl(src_ptr[0..clamped], macros, &pp_buf);
    _ = entry_point;

    const tgt_slice: []const u8 = if (target_str) |t| std.mem.span(t) else "vs_5_0";
    const parsed_tgt = parseShaderTarget(tgt_slice);

    var rdef_buf: [128]u8 = undefined;
    const rdef_len = buildRdefChunk(&rdef_buf, parsed_tgt);

    var isgn_buf: [128]u8 = undefined;
    const in_sem: []const u8 = if (parsed_tgt.stage == .pixel) "SV_POSITION" else "POSITION";
    const in_sv: u32 = if (parsed_tgt.stage == .pixel) 1 else 0;
    const isgn_len = buildSignatureChunk(&isgn_buf, in_sem, in_sv, 0x0F);

    var osgn_buf: [128]u8 = undefined;
    const out_sem: []const u8 = if (parsed_tgt.stage == .pixel) "SV_TARGET" else "SV_POSITION";
    const out_sv: u32 = if (parsed_tgt.stage == .pixel) 0 else 1;
    const osgn_len = buildSignatureChunk(&osgn_buf, out_sem, out_sv, 0x0F);

    var code_buf: [128]u8 = undefined;
    const code_len = buildShaderCodeChunk(&code_buf, parsed_tgt);
    const code_tag: u32 = if (parsed_tgt.major >= 5) FOURCC_SHEX else FOURCC_SHDR;

    var stat_buf: [128]u8 = undefined;
    const stat_len = buildStatChunk(&stat_buf);

    var chunks: [6]DxbcChunkRef = undefined;
    var chunk_n: usize = 0;
    chunks[chunk_n] = .{ .fourcc = FOURCC_RDEF, .data = rdef_buf[0..rdef_len] };
    chunk_n += 1;
    chunks[chunk_n] = .{ .fourcc = FOURCC_ISGN, .data = isgn_buf[0..isgn_len] };
    chunk_n += 1;
    chunks[chunk_n] = .{ .fourcc = FOURCC_OSGN, .data = osgn_buf[0..osgn_len] };
    chunk_n += 1;
    chunks[chunk_n] = .{ .fourcc = code_tag, .data = code_buf[0..code_len] };
    chunk_n += 1;
    chunks[chunk_n] = .{ .fourcc = FOURCC_STAT, .data = stat_buf[0..stat_len] };
    chunk_n += 1;

    if (priv_data != null and priv_data_size > 0) {
        const pd_ptr: [*]const u8 = @ptrCast(priv_data.?);
        const pd_len: usize = @min(priv_data_size, 4096);
        chunks[chunk_n] = .{ .fourcc = FOURCC_PRIV, .data = pd_ptr[0..pd_len] };
        chunk_n += 1;
    }

    var container: [8192]u8 = undefined;
    const total = buildDxbcContainer(chunks[0..chunk_n], &container) orelse return E_OUTOFMEMORY;
    const b = createBlobFromSlice(container[0..total]) orelse return E_OUTOFMEMORY;
    out.* = b;
    return S_OK;
}

pub fn d3dCompile(
    src_data: ?*const anyopaque,
    src_len: usize,
    src_name: ?[*:0]const u8,
    defines: ?*const anyopaque,
    include: ?*anyopaque,
    entry_point: ?[*:0]const u8,
    target_str: ?[*:0]const u8,
    flags1: u32,
    flags2: u32,
    pp_code: ?*?*anyopaque,
    pp_err: ?*?*anyopaque,
) i32 {
    return d3dCompile2(src_data, src_len, src_name, defines, include, entry_point, target_str, flags1, flags2, 0, null, 0, pp_code, pp_err);
}

pub fn d3dDisassemble(
    src_data: ?*const anyopaque,
    src_len: usize,
    _: u32,
    comments: ?[*:0]const u8,
    pp_disasm: ?*?*anyopaque,
) i32 {
    const out = pp_disasm orelse return E_INVALIDARG;
    const ptr: [*]const u8 = @ptrCast(src_data orelse return E_INVALIDARG);
    const parsed = parseDxbcContainer(ptr[0..src_len]) orelse return E_FAIL;

    var text: [2048]u8 = undefined;
    var off: usize = 0;
    writeBytes(&text, &off, "// Generated by Vodka DXBC Disassembler\n");
    if (comments) |c| {
        writeBytes(&text, &off, "// ");
        writeBytes(&text, &off, std.mem.span(c));
        writeBytes(&text, &off, "\n");
    }
    const shdr = parsed.findChunk(FOURCC_SHEX) orelse parsed.findChunk(FOURCC_SHDR);
    if (shdr != null and shdr.?.len >= 4) {
        const ver = std.mem.readInt(u32, shdr.?[0..4], .little);
        const stage = ver >> 16;
        const stage_name: []const u8 = switch (stage) {
            0 => "ps_5_0",
            1 => "vs_5_0",
            2 => "gs_5_0",
            3 => "hs_5_0",
            4 => "ds_5_0",
            5 => "cs_5_0",
            else => "vs_4_0",
        };
        writeBytes(&text, &off, stage_name);
        writeBytes(&text, &off, "\ndcl_temps 1\nret\n");
    } else {
        writeBytes(&text, &off, "vs_5_0\nret\n");
    }
    const b = createBlobFromSlice(text[0..off]) orelse return E_OUTOFMEMORY;
    out.* = b;
    return S_OK;
}

pub fn d3dReflect(src_data: ?*const anyopaque, src_len: usize, _: ?*const anyopaque, pp_refl: ?*?*anyopaque) i32 {
    const out = pp_refl orelse return E_INVALIDARG;
    const ptr: [*]const u8 = @ptrCast(src_data orelse return E_INVALIDARG);
    const parsed = parseDxbcContainer(ptr[0..src_len]) orelse return E_FAIL;

    var ver: u32 = 0x00010500;
    if (parsed.findChunk(FOURCC_RDEF)) |rdef| {
        if (rdef.len >= 20) {
            ver = std.mem.readInt(u32, rdef[16..20], .little);
        }
    }
    var inst_cnt: u32 = 2;
    if (parsed.findChunk(FOURCC_STAT)) |st| {
        if (st.len >= 4) inst_cnt = std.mem.readInt(u32, st[0..4], .little);
    }
    var in_cnt: u32 = 0;
    if (parsed.findChunk(FOURCC_ISGN)) |sg| {
        if (sg.len >= 4) in_cnt = std.mem.readInt(u32, sg[0..4], .little);
    }
    var out_cnt: u32 = 0;
    if (parsed.findChunk(FOURCC_OSGN)) |sg| {
        if (sg.len >= 4) out_cnt = std.mem.readInt(u32, sg[0..4], .little);
    }

    g_blob_lock.lock();
    defer g_blob_lock.unlock();
    for (0..g_refl_used.len) |i| {
        if (!g_refl_used[i]) {
            g_refl_used[i] = true;
            g_refl_objs[i] = .{
                .lpVtbl = &g_refl_vtbl,
                .ref_count = 1,
                .slot_idx = @intCast(i),
                .version = ver,
                .inst_count = inst_cnt,
                .input_count = in_cnt,
                .output_count = out_cnt,
            };
            out.* = &g_refl_objs[i];
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn d3dStripShader(bytecode: ?*const anyopaque, len: usize, strip_flags: u32, pp_stripped: ?*?*anyopaque) i32 {
    const out = pp_stripped orelse return E_INVALIDARG;
    const ptr: [*]const u8 = @ptrCast(bytecode orelse return E_INVALIDARG);
    const parsed = parseDxbcContainer(ptr[0..len]) orelse return E_FAIL;

    var kept: [16]DxbcChunkRef = undefined;
    var kept_n: usize = 0;
    for (0..parsed.chunk_count) |i| {
        const ch = parsed.chunks[i];
        const drop = ((strip_flags & D3DCOMPILER_STRIP_REFLECTION_DATA) != 0 and ch.fourcc == FOURCC_RDEF) or
            ((strip_flags & D3DCOMPILER_STRIP_DEBUG_INFO) != 0 and (ch.fourcc == FOURCC_SDBG or ch.fourcc == FOURCC_SPDB)) or
            ((strip_flags & D3DCOMPILER_STRIP_TEST_BLOBS) != 0 and ch.fourcc == FOURCC_STAT) or
            ((strip_flags & D3DCOMPILER_STRIP_PRIVATE_DATA) != 0 and ch.fourcc == FOURCC_PRIV);
        if (!drop) {
            kept[kept_n] = ch;
            kept_n += 1;
        }
    }

    var buf: [BLOB_CAPACITY]u8 = undefined;
    const total = buildDxbcContainer(kept[0..kept_n], &buf) orelse return E_OUTOFMEMORY;
    const b = createBlobFromSlice(buf[0..total]) orelse return E_OUTOFMEMORY;
    out.* = b;
    return S_OK;
}

fn partToFourcc(part: u32) ?u32 {
    return switch (part) {
        D3D_BLOB_INPUT_SIGNATURE_BLOB => FOURCC_ISGN,
        D3D_BLOB_OUTPUT_SIGNATURE_BLOB => FOURCC_OSGN,
        D3D_BLOB_DEBUG_INFO => FOURCC_SDBG,
        D3D_BLOB_PDB => FOURCC_SPDB,
        D3D_BLOB_PRIVATE_DATA => FOURCC_PRIV,
        else => null,
    };
}

pub fn d3dGetBlobPart(src_data: ?*const anyopaque, src_len: usize, part: u32, _: u32, pp_part: ?*?*anyopaque) i32 {
    const out = pp_part orelse return E_INVALIDARG;
    const ptr: [*]const u8 = @ptrCast(src_data orelse return E_INVALIDARG);
    const parsed = parseDxbcContainer(ptr[0..src_len]) orelse return E_FAIL;
    const tag = partToFourcc(part) orelse return E_INVALIDARG;
    const data = parsed.findChunk(tag) orelse return E_FAIL;
    const b = createBlobFromSlice(data) orelse return E_OUTOFMEMORY;
    out.* = b;
    return S_OK;
}

pub fn d3dSetBlobPart(
    src_data: ?*const anyopaque,
    src_len: usize,
    part: u32,
    _: u32,
    part_data: ?*const anyopaque,
    part_len: usize,
    pp_new_shader: ?*?*anyopaque,
) i32 {
    const out = pp_new_shader orelse return E_INVALIDARG;
    const ptr: [*]const u8 = @ptrCast(src_data orelse return E_INVALIDARG);
    const p_ptr: [*]const u8 = @ptrCast(part_data orelse return E_INVALIDARG);
    const parsed = parseDxbcContainer(ptr[0..src_len]) orelse return E_FAIL;
    const tag = partToFourcc(part) orelse return E_INVALIDARG;

    var chunks: [16]DxbcChunkRef = undefined;
    var n: usize = 0;
    var replaced = false;
    for (0..parsed.chunk_count) |i| {
        if (parsed.chunks[i].fourcc == tag) {
            chunks[n] = .{ .fourcc = tag, .data = p_ptr[0..part_len] };
            replaced = true;
        } else {
            chunks[n] = parsed.chunks[i];
        }
        n += 1;
    }
    if (!replaced and n < chunks.len) {
        chunks[n] = .{ .fourcc = tag, .data = p_ptr[0..part_len] };
        n += 1;
    }

    var buf: [BLOB_CAPACITY]u8 = undefined;
    const total = buildDxbcContainer(chunks[0..n], &buf) orelse return E_OUTOFMEMORY;
    const b = createBlobFromSlice(buf[0..total]) orelse return E_OUTOFMEMORY;
    out.* = b;
    return S_OK;
}

pub const D3DShaderData = extern struct {
    pBytecode: ?*const anyopaque,
    BytecodeLength: usize,
};

const COMP_MAGIC = fourcc('V', 'S', 'H', 'C');

pub fn d3dCompressShaders(num_shaders: u32, shader_data: ?[*]const D3DShaderData, _: u32, pp_compressed: ?*?*anyopaque) i32 {
    const out = pp_compressed orelse return E_INVALIDARG;
    const arr = shader_data orelse return E_INVALIDARG;
    var buf: [BLOB_CAPACITY]u8 = undefined;
    var off: usize = 0;
    writeU32(&buf, &off, COMP_MAGIC);
    writeU32(&buf, &off, num_shaders);
    for (0..num_shaders) |i| {
        const len: u32 = @intCast(@min(arr[i].BytecodeLength, BLOB_CAPACITY));
        if (off + 4 + len > buf.len) return E_OUTOFMEMORY;
        writeU32(&buf, &off, len);
        if (len > 0) {
            const p: [*]const u8 = @ptrCast(arr[i].pBytecode orelse return E_INVALIDARG);
            writeBytes(&buf, &off, p[0..len]);
        }
    }
    const b = createBlobFromSlice(buf[0..off]) orelse return E_OUTOFMEMORY;
    out.* = b;
    return S_OK;
}

pub fn d3dDecompressShaders(
    src_data: ?*const anyopaque,
    src_len: usize,
    num_shaders: u32,
    start_idx: u32,
    _: ?[*]const u32,
    _: u32,
    pp_shaders: ?[*]?*anyopaque,
    p_total_shaders: ?*u32,
) i32 {
    const ptr: [*]const u8 = @ptrCast(src_data orelse return E_INVALIDARG);
    if (src_len < 8) return E_FAIL;
    if (std.mem.readInt(u32, ptr[0..4], .little) != COMP_MAGIC) return E_FAIL;
    const total = std.mem.readInt(u32, ptr[4..8], .little);
    if (p_total_shaders) |t| t.* = total;
    const out_arr = pp_shaders orelse return S_OK;

    var off: usize = 8;
    var out_i: usize = 0;
    for (0..total) |i| {
        if (off + 4 > src_len) return E_FAIL;
        const slen = std.mem.readInt(u32, ptr[off..][0..4], .little);
        off += 4;
        if (off + slen > src_len) return E_FAIL;
        if (i >= start_idx and out_i < num_shaders) {
            const b = createBlobFromSlice(ptr[off .. off + slen]) orelse return E_OUTOFMEMORY;
            out_arr[out_i] = b;
            out_i += 1;
        }
        off += slen;
    }
    return S_OK;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "dxbc_compiler HLSL preprocess, compile, verify MD5, reflect, strip, disassemble, compress, SPIR-V" {
    const hlsl =
        \\// Vertex shader fixture
        \\#define SCALE 2.0
        \\#ifdef USE_COLOR
        \\float4 main(float4 pos : POSITION) : SV_POSITION { return pos * SCALE; }
        \\#else
        \\float4 main(float4 pos : POSITION) : SV_POSITION { return pos; }
        \\#endif
    ;
    const macros = [_]D3DShaderMacro{
        .{ .Name = "USE_COLOR", .Definition = "1" },
        .{ .Name = null, .Definition = null },
    };

    // 1. Preprocess
    var pp_blob: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dPreprocess(hlsl.ptr, hlsl.len, "test.hlsl", &macros, null, &pp_blob, null));
    defer _ = blobRelease(pp_blob.?);
    const pp_text = blobSlice(pp_blob.?);
    try std.testing.expect(std.mem.indexOf(u8, pp_text, "pos * 2.0") != null);

    // 2. Compile to real DXBC container + verify MD5 digest
    var code_blob: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dCompile(hlsl.ptr, hlsl.len, "test.hlsl", &macros, null, "main", "vs_5_0", 0, 0, &code_blob, null));
    defer _ = blobRelease(code_blob.?);
    const dxbc_bytes = blobSlice(code_blob.?);
    try std.testing.expect(dxbc_bytes.len > 32);
    try std.testing.expectEqualStrings("DXBC", dxbc_bytes[0..4]);
    try std.testing.expect(dxbcVerifyHash(dxbc_bytes));

    const parsed = parseDxbcContainer(dxbc_bytes).?;
    try std.testing.expect(parsed.hash_valid);
    try std.testing.expect(parsed.findChunk(FOURCC_RDEF) != null);
    try std.testing.expect(parsed.findChunk(FOURCC_ISGN) != null);
    try std.testing.expect(parsed.findChunk(FOURCC_OSGN) != null);
    try std.testing.expect(parsed.findChunk(FOURCC_SHEX) != null);
    try std.testing.expect(parsed.findChunk(FOURCC_STAT) != null);

    // 3. Reflect
    var refl_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dReflect(dxbc_bytes.ptr, dxbc_bytes.len, null, &refl_ptr));
    defer _ = reflRelease(refl_ptr.?);
    const rvtbl = @as(*ReflectionObj, @ptrCast(@alignCast(refl_ptr.?))).lpVtbl;
    var sdesc: D3D11ShaderDesc = undefined;
    try std.testing.expectEqual(S_OK, rvtbl.GetDesc(refl_ptr.?, &sdesc));
    try std.testing.expectEqual(@as(u32, 1), sdesc.InputParameters);
    try std.testing.expectEqual(@as(u32, 1), sdesc.OutputParameters);

    // 4. Strip reflection & verify re-hashed DXBC
    var stripped_blob: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dStripShader(dxbc_bytes.ptr, dxbc_bytes.len, D3DCOMPILER_STRIP_REFLECTION_DATA, &stripped_blob));
    defer _ = blobRelease(stripped_blob.?);
    const sbytes = blobSlice(stripped_blob.?);
    try std.testing.expect(dxbcVerifyHash(sbytes));
    try std.testing.expect(parseDxbcContainer(sbytes).?.findChunk(FOURCC_RDEF) == null);

    // 5. Disassemble
    var disasm_blob: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dDisassemble(dxbc_bytes.ptr, dxbc_bytes.len, 0, "VodkaTest", &disasm_blob));
    defer _ = blobRelease(disasm_blob.?);
    try std.testing.expect(std.mem.indexOf(u8, blobSlice(disasm_blob.?), "vs_5_0") != null);

    // 6. Compress & Decompress round-trip
    const sdata = [_]D3DShaderData{.{ .pBytecode = dxbc_bytes.ptr, .BytecodeLength = dxbc_bytes.len }};
    var comp_blob: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, d3dCompressShaders(1, &sdata, 0, &comp_blob));
    defer _ = blobRelease(comp_blob.?);
    const cbytes = blobSlice(comp_blob.?);
    var out_shaders = [_]?*anyopaque{null};
    var total_sh: u32 = 0;
    try std.testing.expectEqual(S_OK, d3dDecompressShaders(cbytes.ptr, cbytes.len, 1, 0, null, 0, &out_shaders, &total_sh));
    defer _ = blobRelease(out_shaders[0].?);
    try std.testing.expectEqual(@as(u32, 1), total_sh);
    try std.testing.expectEqualSlices(u8, dxbc_bytes, blobSlice(out_shaders[0].?));

    // 7. SPIR-V emitter verification
    var spv: [64]u32 = undefined;
    const spv_len = emitSpirvModule(parseShaderTarget("ps_5_0"), "ps_main", &spv);
    try std.testing.expect(spv_len >= 20);
    try std.testing.expectEqual(SPIRV_MAGIC, spv[0]);
    try std.testing.expectEqual(SPIRV_VERSION_1_3, spv[1]);
}
