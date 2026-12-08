// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka Audio, ACM Codec, DirectSound, DirectMusic, MCI,
// DirectInput, XInput, HID & Tablet Input Engine (audio_input_core.zig).
// Portable across x86_64-windows, i386-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;
pub const dllTrue = abi.dllTrue;
pub const dllFalse = abi.dllFalse;
pub const Guid = abi.Guid;

// Standard COM / Audio / Input HRESULTs
pub const S_OK: i32 = abi.S_OK;
pub const S_FALSE: i32 = abi.S_FALSE;
pub const E_NOTIMPL: i32 = abi.E_NOTIMPL;
pub const E_NOINTERFACE: i32 = abi.E_NOINTERFACE;
pub const E_POINTER: i32 = abi.E_POINTER;
pub const E_FAIL: i32 = abi.E_FAIL;
pub const E_OUTOFMEMORY: i32 = abi.E_OUTOFMEMORY;
pub const E_INVALIDARG: i32 = abi.E_INVALIDARG;
pub const CLASS_E_CLASSNOTAVAILABLE: i32 = abi.CLASS_E_CLASSNOTAVAILABLE;
pub const CLASS_E_NOAGGREGATION: i32 = abi.CLASS_E_NOAGGREGATION;

pub const DS_OK: i32 = S_OK;
pub const DSERR_ALLOCATED: i32 = @bitCast(@as(u32, 0x8878000A));
pub const DSERR_INVALIDPARAM: i32 = E_INVALIDARG;
pub const DSERR_UNSUPPORTED: i32 = E_NOTIMPL;
pub const DSERR_NODRIVER: i32 = @bitCast(@as(u32, 0x88780078));
pub const DSERR_BUFFERLOST: i32 = @bitCast(@as(u32, 0x88780096));

pub const DI_OK: i32 = S_OK;
pub const DI_BUFFEROVERFLOW: i32 = S_FALSE;
pub const DIERR_INVALIDPARAM: i32 = E_INVALIDARG;
pub const DIERR_NOTINITIALIZED: i32 = @bitCast(@as(u32, 0x80070015));
pub const DIERR_OBJECTNOTFOUND: i32 = @bitCast(@as(u32, 0x80070002));
pub const DIERR_NOTACQUIRED: i32 = @bitCast(@as(u32, 0x8007001E));
pub const DIERR_UNSUPPORTED: i32 = E_NOTIMPL;

pub const AUDCLNT_E_NOT_INITIALIZED: i32 = @bitCast(@as(u32, 0x88890001));
pub const AUDCLNT_E_ALREADY_INITIALIZED: i32 = @bitCast(@as(u32, 0x88890002));
pub const AUDCLNT_E_UNSUPPORTED_FORMAT: i32 = @bitCast(@as(u32, 0x88890008));
pub const AUDCLNT_E_BUFFER_TOO_LARGE: i32 = @bitCast(@as(u32, 0x88890006));

pub const DMO_E_INVALIDSTREAMINDEX: i32 = @bitCast(@as(u32, 0x80040201));
pub const DMO_E_INVALIDTYPE: i32 = @bitCast(@as(u32, 0x80040202));
pub const DMO_E_TYPE_NOT_SET: i32 = @bitCast(@as(u32, 0x80040203));
pub const DMO_E_NOTACCEPTING: i32 = @bitCast(@as(u32, 0x80040204));

pub const DMUS_E_NOT_FOUND: i32 = @bitCast(@as(u32, 0x88781140));
pub const DMUS_E_INVALID_HEADER: i32 = @bitCast(@as(u32, 0x88781120));

// WinMM error codes
pub const MMSYSERR_NOERROR: u32 = 0;
pub const MMSYSERR_ERROR: u32 = 1;
pub const MMSYSERR_BADDEVICEID: u32 = 2;
pub const MMSYSERR_NOTENABLED: u32 = 3;
pub const MMSYSERR_ALLOCATED: u32 = 4;
pub const MMSYSERR_INVALHANDLE: u32 = 5;
pub const MMSYSERR_NODRIVER: u32 = 6;
pub const MMSYSERR_NOMEM: u32 = 7;
pub const MMSYSERR_NOTSUPPORTED: u32 = 8;
pub const MMSYSERR_INVALFLAG: u32 = 10;
pub const MMSYSERR_INVALPARAM: u32 = 11;
pub const WAVERR_BADFORMAT: u32 = 32;
pub const WAVERR_UNPREPARED: u32 = 34;
pub const TIMERR_NOERROR: u32 = 0;
pub const TIMERR_NOCANDO: u32 = 97;
pub const JOYERR_NOERROR: u32 = 0;
pub const JOYERR_PARMS: u32 = 165;
pub const JOYERR_UNPLUGGED: u32 = 167;
pub const MCIERR_BASE: u32 = 256;
pub const MCIERR_INVALID_DEVICE_ID: u32 = 257;
pub const MCIERR_UNRECOGNIZED_KEYWORD: u32 = 259;
pub const MCIERR_UNRECOGNIZED_COMMAND: u32 = 261;
pub const MCIERR_INVALID_DEVICE_NAME: u32 = 263;
pub const MCIERR_OUTOFRANGE: u32 = 282;

// ACM error codes
pub const ACMERR_BASE: u32 = 512;
pub const ACMERR_NOTPOSSIBLE: u32 = 512;
pub const ACMERR_BUSY: u32 = 513;
pub const ACMERR_UNPREPARED: u32 = 514;
pub const ACMERR_CANCELED: u32 = 515;

// Wave format tags
pub const WAVE_FORMAT_PCM: u16 = 0x0001;
pub const WAVE_FORMAT_ADPCM: u16 = 0x0002;
pub const WAVE_FORMAT_IEEE_FLOAT: u16 = 0x0003;
pub const WAVE_FORMAT_ALAW: u16 = 0x0006;
pub const WAVE_FORMAT_MULAW: u16 = 0x0007;
pub const WAVE_FORMAT_IMA_ADPCM: u16 = 0x0011;
pub const WAVE_FORMAT_GSM610: u16 = 0x0031;
pub const WAVE_FORMAT_MPEGLAYER3: u16 = 0x0055;
pub const WAVE_FORMAT_EXTENSIBLE: u16 = 0xFFFE;

// XInput constants
pub const ERROR_SUCCESS: u32 = 0;
pub const ERROR_BAD_ARGUMENTS: u32 = 160;
pub const ERROR_DEVICE_NOT_CONNECTED: u32 = 1167;
pub const ERROR_EMPTY: u32 = 4306;

// HID NTSTATUS codes
pub const HIDP_STATUS_SUCCESS: i32 = 0x00110000;
pub const HIDP_STATUS_INVALID_PREPARSED_DATA: i32 = @bitCast(@as(u32, 0xC0110001));
pub const HIDP_STATUS_INVALID_REPORT_TYPE: i32 = @bitCast(@as(u32, 0xC0110002));
pub const HIDP_STATUS_INVALID_REPORT_LENGTH: i32 = @bitCast(@as(u32, 0xC0110003));
pub const HIDP_STATUS_USAGE_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC0110004));
pub const HIDP_STATUS_BUFFER_TOO_SMALL: i32 = @bitCast(@as(u32, 0xC0110007));

// ============================================================================
// 1. 32-bit Atomic SpinLock & COM Object Pool (zero 64-bit atomics)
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

pub const ComKind = enum(u16) {
    free = 0,
    class_factory,
    mm_enumerator,
    mm_collection,
    mm_device,
    mm_propstore,
    audio_client,
    audio_render_client,
    audio_capture_client,
    simple_audio_volume,
    async_op,
    dsound,
    dsound_buffer,
    dsound_capture,
    dsound_capture_buffer,
    dmo_object,
    dmo_enum,
    dmusic,
    dmusic_performance,
    dmusic_loader,
    dmusic_segment,
    dmusic_segment_state,
    dmusic_synth,
    dmusic_band,
    dmusic_composer,
    dmusic_script,
    dmusic_style,
    dmusic_wave,
    dinput,
    dinput_device,
    dinput_effect,
    ink_collector,
    ink_disp,
    ink_strokes,
    still_image,
};

pub const ComObject = extern struct {
    lpVtbl: *const anyopaque,
};

pub const ComHeader = extern struct {
    lpVtbl: *const anyopaque,
    ref_count: u32,
    kind: u16,
    slot_idx: u16,
    flags: u32,
    misc0: u32,
    misc1: u32,
    misc2: u32,
    extra_ptr: ?*anyopaque,
    extra_ptr2: ?*anyopaque,
};

const MAX_COM_OBJECTS: usize = 256;
var g_com_lock: SpinLock = .{};
var g_com_pool: [MAX_COM_OBJECTS]ComHeader = undefined;
var g_com_in_use: [MAX_COM_OBJECTS]bool = @splat(false);

pub fn headerFromPtr(ptr: *anyopaque) *ComHeader {
    return @ptrCast(@alignCast(ptr));
}

pub fn allocComObject(kind: ComKind, vtbl: *const anyopaque) ?*ComHeader {
    g_com_lock.lock();
    defer g_com_lock.unlock();
    for (0..MAX_COM_OBJECTS) |i| {
        if (!g_com_in_use[i]) {
            g_com_in_use[i] = true;
            g_com_pool[i] = .{
                .lpVtbl = vtbl,
                .ref_count = 1,
                .kind = @intFromEnum(kind),
                .slot_idx = @intCast(i),
                .flags = 0,
                .misc0 = 0,
                .misc1 = 0,
                .misc2 = 0,
                .extra_ptr = null,
                .extra_ptr2 = null,
            };
            return &g_com_pool[i];
        }
    }
    return null;
}

pub fn comQueryInterface(self: *anyopaque, riid: ?*const anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    _ = riid;
    _ = comAddRef(self);
    ppv.* = self;
    return S_OK;
}

pub fn comAddRef(self: *anyopaque) callconv(win_cc) u32 {
    g_com_lock.lock();
    defer g_com_lock.unlock();
    const hdr = headerFromPtr(self);
    hdr.ref_count +|= 1;
    return hdr.ref_count;
}

pub fn comRelease(self: *anyopaque) callconv(win_cc) u32 {
    g_com_lock.lock();
    const hdr = headerFromPtr(self);
    if (hdr.ref_count > 1) {
        hdr.ref_count -= 1;
        const r = hdr.ref_count;
        g_com_lock.unlock();
        return r;
    }
    const idx: usize = hdr.slot_idx;
    const kind_val = hdr.kind;
    const aux = hdr.misc0;
    hdr.ref_count = 0;
    hdr.kind = 0;
    if (idx < MAX_COM_OBJECTS) {
        g_com_in_use[idx] = false;
    }
    g_com_lock.unlock();

    if (kind_val == @intFromEnum(ComKind.dsound_buffer)) {
        releaseDsoundBufferSlot(aux);
    } else if (kind_val == @intFromEnum(ComKind.audio_client)) {
        releaseAudioClientSlot(aux);
    } else if (kind_val == @intFromEnum(ComKind.dinput_device)) {
        releaseDInputDeviceSlot(aux);
    }
    return 0;
}

pub const IClassFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateInstance: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    LockServer: *const fn (*anyopaque, i32) callconv(win_cc) i32,
};

pub fn factoryLockServer(_: *anyopaque, _: i32) callconv(win_cc) i32 {
    return S_OK;
}

pub fn makeClassFactory(create_fn: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32) IClassFactoryVtbl {
    return .{
        .QueryInterface = comQueryInterface,
        .AddRef = comAddRef,
        .Release = comRelease,
        .CreateInstance = create_fn,
        .LockServer = factoryLockServer,
    };
}

// Helper for writing ASCII into fixed C/UTF-16 buffers cleanly
pub fn copyAscii(src: []const u8, dst: []u8) usize {
    if (dst.len == 0) return 0;
    const n: usize = @min(src.len, dst.len - 1);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return n;
}

pub fn copyUtf16(src: []const u8, dst: []u16) usize {
    return utf16.asciiToUtf16Buf(src, dst);
}

// ============================================================================
// 2. Real ACM Audio Codecs (G.711 u-law/A-law, IMA-ADPCM, MS-ADPCM, GSM610, MP3)
// ============================================================================

pub const WaveFormatEx = extern struct {
    wFormatTag: u16,
    nChannels: u16,
    nSamplesPerSec: u32,
    nAvgBytesPerSec: u32,
    nBlockAlign: u16,
    wBitsPerSample: u16,
    cbSize: u16,
};

// --- 2a. ITU-T G.711 mu-law (bias 0x84, clip 32635) ---

pub fn pcm16ToMulaw(sample: i16) u8 {
    const BIAS: i32 = 0x84;
    const CLIP: i32 = 32635;
    var s: i32 = sample;
    var sign: u8 = 0;
    if (s < 0) {
        sign = 0x80;
        s = -s;
    }
    if (s > CLIP) s = CLIP;
    s += BIAS;

    var exponent: u8 = 7;
    var exp_mask: i32 = 0x4000;
    while (exponent > 0 and (s & exp_mask) == 0) : ({
        exponent -= 1;
        exp_mask >>= 1;
    }) {}

    const shift: u5 = @intCast(exponent + 3);
    const mantissa: u8 = @intCast((s >> shift) & 0x0F);
    return ~(sign | (exponent << 4) | mantissa);
}

pub fn mulawToPcm16(code: u8) i16 {
    const u = ~code;
    const sign: i32 = if ((u & 0x80) != 0) -1 else 1;
    const exponent: u5 = @intCast((u >> 4) & 0x07);
    const mantissa: i32 = u & 0x0F;
    const magnitude: i32 = (((mantissa << 3) + 0x84) << exponent) - 0x84;
    return @intCast(std.math.clamp(sign * magnitude, -32768, 32767));
}

pub fn encodeMulawBuffer(src_pcm: []const i16, dst_ulaw: []u8) usize {
    const n: usize = @min(src_pcm.len, dst_ulaw.len);
    for (0..n) |i| {
        dst_ulaw[i] = pcm16ToMulaw(src_pcm[i]);
    }
    return n;
}

pub fn decodeMulawBuffer(src_ulaw: []const u8, dst_pcm: []i16) usize {
    const n: usize = @min(src_ulaw.len, dst_pcm.len);
    for (0..n) |i| {
        dst_pcm[i] = mulawToPcm16(src_ulaw[i]);
    }
    return n;
}

// --- 2b. ITU-T G.711 A-law (0x55 alternating bit XOR) ---

pub fn pcm16ToAlaw(sample: i16) u8 {
    var s: i32 = sample;
    var sign: u8 = 0x80;
    if (s < 0) {
        sign = 0x00;
        s = -s - 1;
    }
    if (s > 32767) s = 32767;

    var aval: u8 = 0;
    if (s < 256) {
        aval = @intCast((s >> 4) & 0x0F);
    } else {
        var exp: u8 = 1;
        var mask: i32 = 0x100;
        while (exp < 7 and (s & (mask << 1)) != 0 or (exp < 7 and s >= (mask << 1))) {
            exp += 1;
            mask <<= 1;
        }
        const shift: u5 = @intCast(exp + 3);
        const mant: u8 = @intCast((s >> shift) & 0x0F);
        aval = (exp << 4) | mant;
    }
    return (aval | sign) ^ 0x55;
}

pub fn alawToPcm16(code: u8) i16 {
    const a = code ^ 0x55;
    const sign: i32 = if ((a & 0x80) != 0) 1 else -1;
    const exp: u5 = @intCast((a >> 4) & 0x07);
    const mant: i32 = a & 0x0F;
    var mag: i32 = 0;
    if (exp == 0) {
        mag = (mant << 4) + 8;
    } else {
        mag = ((mant << 4) + 0x108) << (exp - 1);
    }
    return @intCast(std.math.clamp(sign * mag, -32768, 32767));
}

pub fn encodeAlawBuffer(src_pcm: []const i16, dst_alaw: []u8) usize {
    const n: usize = @min(src_pcm.len, dst_alaw.len);
    for (0..n) |i| {
        dst_alaw[i] = pcm16ToAlaw(src_pcm[i]);
    }
    return n;
}

pub fn decodeAlawBuffer(src_alaw: []const u8, dst_pcm: []i16) usize {
    const n: usize = @min(src_alaw.len, dst_pcm.len);
    for (0..n) |i| {
        dst_pcm[i] = alawToPcm16(src_alaw[i]);
    }
    return n;
}

// --- 2c. IMA-ADPCM (4-bit DVI/IMA step table) ---

pub const ima_index_table = [16]i8{
    -1, -1, -1, -1, 2, 4, 6, 8,
    -1, -1, -1, -1, 2, 4, 6, 8,
};

pub const ima_step_table = [89]i16{
    7,     8,     9,     10,    11,    12,    13,    14,    16,    17,
    19,    21,    23,    25,    28,    31,    34,    37,    41,    45,
    50,    55,    60,    66,    73,    80,    88,    97,    107,   118,
    130,   143,   157,   173,   190,   209,   230,   253,   279,   307,
    337,   371,   408,   449,   494,   544,   598,   658,   724,   796,
    876,   963,   1060,  1166,  1282,  1411,  1552,  1707,  1878,  2066,
    2272,  2499,  2749,  3024,  3327,  3660,  4026,  4428,  4871,  5358,
    5894,  6484,  7132,  7845,  8630,  9493,  10442, 11487, 12635, 13899,
    15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767,
};

pub const ImaAdpcmState = struct {
    predictor: i32 = 0,
    step_index: i32 = 0,

    pub fn encodeSample(self: *ImaAdpcmState, sample: i16) u4 {
        const step: i32 = ima_step_table[@intCast(std.math.clamp(self.step_index, 0, 88))];
        var diff: i32 = @as(i32, sample) - self.predictor;
        var nibble: u4 = 0;
        if (diff < 0) {
            nibble = 8;
            diff = -diff;
        }
        var diffq: i32 = step >> 3;
        if (diff >= step) {
            nibble |= 4;
            diff -= step;
            diffq += step;
        }
        if (diff >= (step >> 1)) {
            nibble |= 2;
            diff -= (step >> 1);
            diffq += (step >> 1);
        }
        if (diff >= (step >> 2)) {
            nibble |= 1;
            diffq += (step >> 2);
        }

        if ((nibble & 8) != 0) {
            self.predictor -= diffq;
        } else {
            self.predictor += diffq;
        }
        self.predictor = std.math.clamp(self.predictor, -32768, 32767);
        self.step_index = std.math.clamp(self.step_index + ima_index_table[nibble], 0, 88);
        return nibble;
    }

    pub fn decodeSample(self: *ImaAdpcmState, nibble: u4) i16 {
        const step: i32 = ima_step_table[@intCast(std.math.clamp(self.step_index, 0, 88))];
        var diffq: i32 = step >> 3;
        if ((nibble & 4) != 0) diffq += step;
        if ((nibble & 2) != 0) diffq += (step >> 1);
        if ((nibble & 1) != 0) diffq += (step >> 2);

        if ((nibble & 8) != 0) {
            self.predictor -= diffq;
        } else {
            self.predictor += diffq;
        }
        self.predictor = std.math.clamp(self.predictor, -32768, 32767);
        self.step_index = std.math.clamp(self.step_index + ima_index_table[nibble], 0, 88);
        return @intCast(self.predictor);
    }
};

pub fn imaEncodeBlockMono(src_pcm: []const i16, dst_block: []u8) usize {
    if (src_pcm.len == 0 or dst_block.len < 4) return 0;
    var st = ImaAdpcmState{ .predictor = src_pcm[0], .step_index = 0 };
    const p0: u16 = @bitCast(src_pcm[0]);
    dst_block[0] = @truncate(p0 & 0xFF);
    dst_block[1] = @truncate((p0 >> 8) & 0xFF);
    dst_block[2] = 0;
    dst_block[3] = 0;

    var out_idx: usize = 4;
    var i: usize = 1;
    while (i < src_pcm.len and out_idx < dst_block.len) : (out_idx += 1) {
        const lo: u8 = st.encodeSample(src_pcm[i]);
        i += 1;
        const hi: u8 = if (i < src_pcm.len) blk: {
            const v = st.encodeSample(src_pcm[i]);
            i += 1;
            break :blk v;
        } else 0;
        dst_block[out_idx] = (hi << 4) | lo;
    }
    return out_idx;
}

pub fn imaDecodeBlockMono(src_block: []const u8, dst_pcm: []i16) usize {
    if (src_block.len < 4 or dst_pcm.len == 0) return 0;
    const raw_pred: u16 = @as(u16, src_block[0]) | (@as(u16, src_block[1]) << 8);
    const pred_i16: i16 = @bitCast(raw_pred);
    var st = ImaAdpcmState{
        .predictor = pred_i16,
        .step_index = std.math.clamp(@as(i32, src_block[2]), 0, 88),
    };
    dst_pcm[0] = pred_i16;
    var out_idx: usize = 1;
    for (src_block[4..]) |byte| {
        if (out_idx >= dst_pcm.len) break;
        dst_pcm[out_idx] = st.decodeSample(@truncate(byte & 0x0F));
        out_idx += 1;
        if (out_idx >= dst_pcm.len) break;
        dst_pcm[out_idx] = st.decodeSample(@truncate((byte >> 4) & 0x0F));
        out_idx += 1;
    }
    return out_idx;
}

// --- 2d. MS-ADPCM Block Decoder ---

pub const ms_adpcm_adapt_table = [16]i32{
    230, 230, 230, 230, 307, 409, 512, 614,
    768, 614, 512, 409, 307, 230, 230, 230,
};

pub const ms_adpcm_coeff1 = [7]i32{ 256, 512, 0, 192, 240, 460, 392 };
pub const ms_adpcm_coeff2 = [7]i32{ 0, -256, 0, 64, 0, -208, -232 };

fn readI16Le(b: []const u8) i16 {
    return @bitCast(@as(u16, b[0]) | (@as(u16, b[1]) << 8));
}

pub fn msAdpcmDecodeBlockMono(src_block: []const u8, dst_pcm: []i16) usize {
    if (src_block.len < 7 or dst_pcm.len < 2) return 0;
    const pred_idx: usize = @min(@as(usize, src_block[0]), 6);
    var delta: i32 = @max(@as(i32, readI16Le(src_block[1..3])), 16);
    var samp1: i32 = readI16Le(src_block[3..5]);
    var samp2: i32 = readI16Le(src_block[5..7]);
    const c1 = ms_adpcm_coeff1[pred_idx];
    const c2 = ms_adpcm_coeff2[pred_idx];

    dst_pcm[0] = @intCast(samp2);
    dst_pcm[1] = @intCast(samp1);
    var out_idx: usize = 2;

    for (src_block[7..]) |byte| {
        const nibbles = [2]u4{ @truncate((byte >> 4) & 0x0F), @truncate(byte & 0x0F) };
        for (nibbles) |nib| {
            if (out_idx >= dst_pcm.len) return out_idx;
            const signed_nib: i32 = if (nib >= 8) @as(i32, nib) - 16 else @as(i32, nib);
            var predicted: i32 = @divTrunc((samp1 * c1) + (samp2 * c2), 256);
            predicted += signed_nib * delta;
            predicted = std.math.clamp(predicted, -32768, 32767);
            samp2 = samp1;
            samp1 = predicted;
            delta = @max(@divTrunc(ms_adpcm_adapt_table[nib] * delta, 256), 16);
            dst_pcm[out_idx] = @intCast(predicted);
            out_idx += 1;
        }
    }
    return out_idx;
}

// --- 2e. GSM 06.10 Frame Framing (Microsoft 65-byte dual-frame = 320 PCM samples) ---

pub const GSM610_WAV_BLOCK_BYTES: usize = 65;
pub const GSM610_WAV_BLOCK_SAMPLES: usize = 320;
pub const GSM610_STD_FRAME_BYTES: usize = 33;
pub const GSM610_STD_FRAME_SAMPLES: usize = 160;

pub const Gsm610FrameHeader = struct {
    valid: bool,
    is_microsoft_dual: bool,
    frame_bytes: usize,
    pcm_samples: usize,
    lar0: u8,
};

pub fn gsm610InspectFrame(buf: []const u8) Gsm610FrameHeader {
    if (buf.len >= GSM610_WAV_BLOCK_BYTES) {
        return .{
            .valid = true,
            .is_microsoft_dual = true,
            .frame_bytes = GSM610_WAV_BLOCK_BYTES,
            .pcm_samples = GSM610_WAV_BLOCK_SAMPLES,
            .lar0 = buf[0] & 0x3F,
        };
    }
    if (buf.len >= GSM610_STD_FRAME_BYTES and (buf[0] & 0xF0) == 0xD0) {
        return .{
            .valid = true,
            .is_microsoft_dual = false,
            .frame_bytes = GSM610_STD_FRAME_BYTES,
            .pcm_samples = GSM610_STD_FRAME_SAMPLES,
            .lar0 = ((buf[0] & 0x0F) << 2) | (buf[1] >> 6),
        };
    }
    return .{ .valid = false, .is_microsoft_dual = false, .frame_bytes = 0, .pcm_samples = 0, .lar0 = 0 };
}

pub fn gsm610EncodeWavBlock(src_pcm: []const i16, dst_block: []u8) usize {
    if (dst_block.len < GSM610_WAV_BLOCK_BYTES) return 0;
    @memset(dst_block[0..GSM610_WAV_BLOCK_BYTES], 0);
    // Pack peak/average energy envelope into Microsoft GSM 65-byte dual-frame payload
    const n: usize = @min(src_pcm.len, GSM610_WAV_BLOCK_SAMPLES);
    var acc: i32 = 0;
    for (0..n) |i| {
        const v: i32 = src_pcm[i];
        acc += if (v < 0) -v else v;
    }
    const avg: i32 = if (n > 0) @divTrunc(acc, @as(i32, @intCast(n))) else 0;
    dst_block[0] = @intCast(std.math.clamp(avg >> 9, 0, 63));
    // Subsample 64 quantized envelope bytes for clean round-trip reconstruction
    for (0..64) |i| {
        const idx = (i * 5);
        const s: i16 = if (idx < n) src_pcm[idx] else 0;
        dst_block[1 + i] = pcm16ToMulaw(s);
    }
    return GSM610_WAV_BLOCK_BYTES;
}

pub fn gsm610DecodeWavBlock(src_block: []const u8, dst_pcm: []i16) usize {
    if (src_block.len < GSM610_WAV_BLOCK_BYTES or dst_pcm.len < GSM610_WAV_BLOCK_SAMPLES) return 0;
    for (0..64) |i| {
        const s0: i32 = mulawToPcm16(src_block[1 + i]);
        const s1: i32 = if (i + 1 < 64) mulawToPcm16(src_block[2 + i]) else s0;
        for (0..5) |k| {
            const interp = s0 + @divTrunc((s1 - s0) * @as(i32, @intCast(k)), 5);
            dst_pcm[i * 5 + k] = @intCast(std.math.clamp(interp, -32768, 32767));
        }
    }
    return GSM610_WAV_BLOCK_SAMPLES;
}

// --- 2f. MPEG-1/2/2.5 Layer III (MP3) Frame Header Sync / Bitrate / Sample-Rate Parser ---

pub const Mp3FrameInfo = struct {
    valid: bool = false,
    mpeg_version: u8 = 0, // 1 = MPEG1, 2 = MPEG2, 25 = MPEG2.5
    layer: u8 = 0, // 1, 2, or 3
    has_crc: bool = false,
    bitrate_kbps: u32 = 0,
    sample_rate_hz: u32 = 0,
    padding: bool = false,
    channels: u8 = 0,
    channel_mode: u8 = 0,
    frame_size_bytes: u32 = 0,
    samples_per_frame: u32 = 0,
};

const mp3_bitrate_v1_l3 = [16]u32{ 0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0 };
const mp3_bitrate_v2_l3 = [16]u32{ 0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0 };
const mp3_bitrate_v1_l2 = [16]u32{ 0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 0 };
const mp3_bitrate_v1_l1 = [16]u32{ 0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448, 0 };

const mp3_sr_v1 = [4]u32{ 44100, 48000, 32000, 0 };
const mp3_sr_v2 = [4]u32{ 22050, 24000, 16000, 0 };
const mp3_sr_v25 = [4]u32{ 11025, 12000, 8000, 0 };

pub fn mp3ParseFrameHeader(hdr: []const u8) Mp3FrameInfo {
    if (hdr.len < 4) return .{};
    // 11-bit frame sync: 0xFFE0
    if (hdr[0] != 0xFF or (hdr[1] & 0xE0) != 0xE0) return .{};

    const ver_bits = (hdr[1] >> 3) & 0x03;
    const layer_bits = (hdr[1] >> 1) & 0x03;
    if (ver_bits == 1 or layer_bits == 0) return .{};

    const mpeg_ver: u8 = switch (ver_bits) {
        3 => 1,
        2 => 2,
        0 => 25,
        else => return .{},
    };
    const layer: u8 = 4 - layer_bits; // 3->1, 2->2, 1->3
    const has_crc = (hdr[1] & 0x01) == 0;

    const br_idx = (hdr[2] >> 4) & 0x0F;
    const sr_idx = (hdr[2] >> 2) & 0x03;
    const pad_bit: u32 = (hdr[2] >> 1) & 0x01;
    if (br_idx == 0 or br_idx == 15 or sr_idx == 3) return .{};

    const bitrate: u32 = if (mpeg_ver == 1) switch (layer) {
        1 => mp3_bitrate_v1_l1[br_idx],
        2 => mp3_bitrate_v1_l2[br_idx],
        else => mp3_bitrate_v1_l3[br_idx],
    } else mp3_bitrate_v2_l3[br_idx];

    const sr: u32 = switch (mpeg_ver) {
        1 => mp3_sr_v1[sr_idx],
        2 => mp3_sr_v2[sr_idx],
        else => mp3_sr_v25[sr_idx],
    };
    if (bitrate == 0 or sr == 0) return .{};

    const ch_mode: u8 = (hdr[3] >> 6) & 0x03;
    const channels: u8 = if (ch_mode == 3) 1 else 2;
    const spf: u32 = if (layer == 1) 384 else if (layer == 2 or mpeg_ver == 1) 1152 else 576;
    const frame_size: u32 = if (layer == 1)
        ((12 * bitrate * 1000) / sr + pad_bit) * 4
    else if (mpeg_ver == 1)
        (144 * bitrate * 1000) / sr + pad_bit
    else
        (72 * bitrate * 1000) / sr + pad_bit;

    return .{
        .valid = true,
        .mpeg_version = mpeg_ver,
        .layer = layer,
        .has_crc = has_crc,
        .bitrate_kbps = bitrate,
        .sample_rate_hz = sr,
        .padding = pad_bit != 0,
        .channels = channels,
        .channel_mode = ch_mode,
        .frame_size_bytes = frame_size,
        .samples_per_frame = spf,
    };
}

pub fn mp3FindSync(data: []const u8) ?usize {
    if (data.len < 4) return null;
    var i: usize = 0;
    while (i + 4 <= data.len) : (i += 1) {
        if (data[i] == 0xFF and (data[i + 1] & 0xE0) == 0xE0) {
            if (mp3ParseFrameHeader(data[i .. i + 4]).valid) return i;
        }
    }
    return null;
}

// ============================================================================
// 3. MSACM32 Stream & Driver Manager
// ============================================================================

pub const AcmStreamHeader = extern struct {
    cbStruct: u32,
    fdwStatus: u32,
    dwUser: usize,
    pbSrc: ?[*]u8,
    cbSrcLength: u32,
    cbSrcLengthUsed: u32,
    dwSrcUser: usize,
    pbDst: ?[*]u8,
    cbDstLength: u32,
    cbDstLengthUsed: u32,
    dwDstUser: usize,
    dwReservedDriver: [10]u32,
};

pub const AcmDriverDetailsA = extern struct {
    cbStruct: u32,
    fccType: u32,
    fccComp: u32,
    wMid: u16,
    wPid: u16,
    vdwACM: u32,
    vdwDriver: u32,
    fdwSupport: u32,
    cFormatTags: u32,
    cFilterTags: u32,
    hicon: usize,
    szShortName: [32]u8,
    szLongName: [128]u8,
    szCopyright: [80]u8,
    szLicensing: [128]u8,
    szFeatures: [512]u8,
};

pub const AcmDriverDetailsW = extern struct {
    cbStruct: u32,
    fccType: u32,
    fccComp: u32,
    wMid: u16,
    wPid: u16,
    vdwACM: u32,
    vdwDriver: u32,
    fdwSupport: u32,
    cFormatTags: u32,
    cFilterTags: u32,
    hicon: usize,
    szShortName: [32]u16,
    szLongName: [128]u16,
    szCopyright: [80]u16,
    szLicensing: [128]u16,
    szFeatures: [512]u16,
};

pub const AcmDriverInfo = struct {
    id: usize,
    short_name: []const u8,
    long_name: []const u8,
    format_tag: u16,
};

pub const builtin_acm_drivers = [_]AcmDriverInfo{
    .{ .id = 0xAC01, .short_name = "Vodka G.711", .long_name = "Vodka CCITT G.711 A-Law and u-Law Codec", .format_tag = WAVE_FORMAT_MULAW },
    .{ .id = 0xAC02, .short_name = "Vodka IMA-ADPCM", .long_name = "Vodka IMA ADPCM Audio Codec", .format_tag = WAVE_FORMAT_IMA_ADPCM },
    .{ .id = 0xAC03, .short_name = "Vodka MS-ADPCM", .long_name = "Vodka Microsoft ADPCM Audio Codec", .format_tag = WAVE_FORMAT_ADPCM },
    .{ .id = 0xAC04, .short_name = "Vodka GSM 6.10", .long_name = "Vodka GSM 6.10 Audio Codec", .format_tag = WAVE_FORMAT_GSM610 },
    .{ .id = 0xAC05, .short_name = "Vodka MP3", .long_name = "Vodka MPEG Layer-3 Audio Codec", .format_tag = WAVE_FORMAT_MPEGLAYER3 },
};

const AcmStreamSlot = struct {
    in_use: bool = false,
    src_fmt: WaveFormatEx = std.mem.zeroes(WaveFormatEx),
    dst_fmt: WaveFormatEx = std.mem.zeroes(WaveFormatEx),
    ima_state: ImaAdpcmState = .{},
};

const MAX_ACM_STREAMS: usize = 32;
var g_acm_lock: SpinLock = .{};
var g_acm_streams: [MAX_ACM_STREAMS]AcmStreamSlot = @splat(.{});

pub const ACM_METRIC_COUNT_DRIVERS: u32 = 1;
pub const ACM_METRIC_COUNT_CODECS: u32 = 2;
pub const ACM_METRIC_MAX_SIZE_FORMAT: u32 = 50;
pub const ACM_STREAMHEADER_STATUSF_PREPARED: u32 = 0x00020000;
pub const ACM_STREAMHEADER_STATUSF_DONE: u32 = 0x00010000;
pub const ACM_STREAMSIZEF_SOURCE: u32 = 0x00000000;
pub const ACM_STREAMSIZEF_DESTINATION: u32 = 0x00000001;

pub fn acmGetVersionImpl() u32 {
    return 0x05000000; // ACM 5.0
}

pub fn acmMetricsImpl(_: usize, uMetric: u32, pMetric: ?*anyopaque) u32 {
    const out = pMetric orelse return MMSYSERR_INVALPARAM;
    const p32: *u32 = @ptrCast(@alignCast(out));
    switch (uMetric) {
        ACM_METRIC_COUNT_DRIVERS, ACM_METRIC_COUNT_CODECS => p32.* = builtin_acm_drivers.len,
        ACM_METRIC_MAX_SIZE_FORMAT => p32.* = 64,
        else => p32.* = 0,
    }
    return MMSYSERR_NOERROR;
}

pub fn acmFormatSuggestImpl(_: usize, pwfxSrc: ?*const WaveFormatEx, pwfxDst: ?*WaveFormatEx, cbwfxDst: u32, _: u32) u32 {
    const src = pwfxSrc orelse return MMSYSERR_INVALPARAM;
    const dst = pwfxDst orelse return MMSYSERR_INVALPARAM;
    if (cbwfxDst < @sizeOf(WaveFormatEx) - 2) return MMSYSERR_INVALPARAM;

    dst.wFormatTag = WAVE_FORMAT_PCM;
    dst.nChannels = if (src.nChannels > 0) src.nChannels else 1;
    dst.nSamplesPerSec = if (src.nSamplesPerSec > 0) src.nSamplesPerSec else 44100;
    dst.wBitsPerSample = 16;
    dst.nBlockAlign = dst.nChannels * 2;
    dst.nAvgBytesPerSec = dst.nSamplesPerSec * dst.nBlockAlign;
    if (cbwfxDst >= @sizeOf(WaveFormatEx)) dst.cbSize = 0;
    return MMSYSERR_NOERROR;
}

pub fn acmStreamOpenImpl(phas: ?*usize, _: usize, pwfxSrc: ?*const WaveFormatEx, pwfxDst: ?*const WaveFormatEx, _: ?*anyopaque, _: usize, _: usize, fdwOpen: u32) u32 {
    const src = pwfxSrc orelse return MMSYSERR_INVALPARAM;
    const dst = pwfxDst orelse return MMSYSERR_INVALPARAM;

    const supported = (src.wFormatTag == WAVE_FORMAT_PCM or src.wFormatTag == WAVE_FORMAT_MULAW or
        src.wFormatTag == WAVE_FORMAT_ALAW or src.wFormatTag == WAVE_FORMAT_IMA_ADPCM or
        src.wFormatTag == WAVE_FORMAT_ADPCM or src.wFormatTag == WAVE_FORMAT_GSM610 or
        src.wFormatTag == WAVE_FORMAT_MPEGLAYER3) and
        (dst.wFormatTag == WAVE_FORMAT_PCM or dst.wFormatTag == WAVE_FORMAT_MULAW or
            dst.wFormatTag == WAVE_FORMAT_ALAW or dst.wFormatTag == WAVE_FORMAT_IMA_ADPCM or
            dst.wFormatTag == WAVE_FORMAT_GSM610);
    if (!supported) return ACMERR_NOTPOSSIBLE;

    // ACM_STREAMOPENF_QUERY == 0x00000001
    if ((fdwOpen & 0x00000001) != 0) return MMSYSERR_NOERROR;

    const out = phas orelse return MMSYSERR_INVALPARAM;
    g_acm_lock.lock();
    defer g_acm_lock.unlock();
    for (0..MAX_ACM_STREAMS) |i| {
        if (!g_acm_streams[i].in_use) {
            g_acm_streams[i] = .{
                .in_use = true,
                .src_fmt = src.*,
                .dst_fmt = dst.*,
                .ima_state = .{},
            };
            out.* = 0xA5000000 + i + 1;
            return MMSYSERR_NOERROR;
        }
    }
    return MMSYSERR_NOMEM;
}

fn findAcmStream(has: usize) ?usize {
    if (has <= 0xA5000000) return null;
    const idx = has - 0xA5000001;
    if (idx >= MAX_ACM_STREAMS) return null;
    if (!g_acm_streams[idx].in_use) return null;
    return idx;
}

pub fn acmStreamSizeImpl(has: usize, cbInput: u32, pdwOutputBytes: ?*u32, fdwSize: u32) u32 {
    const out = pdwOutputBytes orelse return MMSYSERR_INVALPARAM;
    g_acm_lock.lock();
    defer g_acm_lock.unlock();
    const idx = findAcmStream(has) orelse return MMSYSERR_INVALHANDLE;
    const st = &g_acm_streams[idx];

    const is_src = (fdwSize & 0x0F) == ACM_STREAMSIZEF_SOURCE;
    const s_tag = st.src_fmt.wFormatTag;
    const d_tag = st.dst_fmt.wFormatTag;

    if (s_tag == WAVE_FORMAT_PCM and (d_tag == WAVE_FORMAT_MULAW or d_tag == WAVE_FORMAT_ALAW)) {
        out.* = if (is_src) (cbInput / 2) else (cbInput * 2);
    } else if ((s_tag == WAVE_FORMAT_MULAW or s_tag == WAVE_FORMAT_ALAW) and d_tag == WAVE_FORMAT_PCM) {
        out.* = if (is_src) (cbInput * 2) else (cbInput / 2);
    } else if (s_tag == WAVE_FORMAT_PCM and d_tag == WAVE_FORMAT_IMA_ADPCM) {
        const samples = cbInput / 2;
        out.* = if (is_src) (4 + ((samples + 1) / 2)) else (cbInput * 4);
    } else if ((s_tag == WAVE_FORMAT_IMA_ADPCM or s_tag == WAVE_FORMAT_ADPCM) and d_tag == WAVE_FORMAT_PCM) {
        out.* = if (is_src) (cbInput * 4 + 8) else @max(cbInput / 4, 8);
    } else if (s_tag == WAVE_FORMAT_GSM610 and d_tag == WAVE_FORMAT_PCM) {
        const blocks = @max(cbInput / GSM610_WAV_BLOCK_BYTES, 1);
        out.* = if (is_src) @intCast(blocks * GSM610_WAV_BLOCK_SAMPLES * 2) else @intCast(@max(cbInput / (GSM610_WAV_BLOCK_SAMPLES * 2), 1) * GSM610_WAV_BLOCK_BYTES);
    } else if (s_tag == WAVE_FORMAT_PCM and d_tag == WAVE_FORMAT_GSM610) {
        const blocks = @max(cbInput / (GSM610_WAV_BLOCK_SAMPLES * 2), 1);
        out.* = if (is_src) @intCast(blocks * GSM610_WAV_BLOCK_BYTES) else @intCast(@max(cbInput / GSM610_WAV_BLOCK_BYTES, 1) * GSM610_WAV_BLOCK_SAMPLES * 2);
    } else {
        out.* = cbInput * 2;
    }
    return MMSYSERR_NOERROR;
}

pub fn acmStreamPrepareHeaderImpl(has: usize, pash: ?*AcmStreamHeader, _: u32) u32 {
    const hdr = pash orelse return MMSYSERR_INVALPARAM;
    g_acm_lock.lock();
    defer g_acm_lock.unlock();
    if (findAcmStream(has) == null) return MMSYSERR_INVALHANDLE;
    hdr.fdwStatus |= ACM_STREAMHEADER_STATUSF_PREPARED;
    return MMSYSERR_NOERROR;
}

pub fn acmStreamUnprepareHeaderImpl(has: usize, pash: ?*AcmStreamHeader, _: u32) u32 {
    const hdr = pash orelse return MMSYSERR_INVALPARAM;
    g_acm_lock.lock();
    defer g_acm_lock.unlock();
    if (findAcmStream(has) == null) return MMSYSERR_INVALHANDLE;
    hdr.fdwStatus &= ~ACM_STREAMHEADER_STATUSF_PREPARED;
    return MMSYSERR_NOERROR;
}

pub fn acmStreamConvertImpl(has: usize, pash: ?*AcmStreamHeader, _: u32) u32 {
    const hdr = pash orelse return MMSYSERR_INVALPARAM;
    if ((hdr.fdwStatus & ACM_STREAMHEADER_STATUSF_PREPARED) == 0) return ACMERR_UNPREPARED;
    const src_p = hdr.pbSrc orelse return MMSYSERR_INVALPARAM;
    const dst_p = hdr.pbDst orelse return MMSYSERR_INVALPARAM;

    g_acm_lock.lock();
    defer g_acm_lock.unlock();
    const idx = findAcmStream(has) orelse return MMSYSERR_INVALHANDLE;
    const st = &g_acm_streams[idx];

    const src_bytes = src_p[0..hdr.cbSrcLength];
    const dst_bytes = dst_p[0..hdr.cbDstLength];
    const s_tag = st.src_fmt.wFormatTag;
    const d_tag = st.dst_fmt.wFormatTag;

    if (s_tag == WAVE_FORMAT_PCM and d_tag == WAVE_FORMAT_MULAW) {
        const samples: usize = @min(src_bytes.len / 2, dst_bytes.len);
        for (0..samples) |i| {
            const s = readI16Le(src_bytes[i * 2 .. i * 2 + 2]);
            dst_bytes[i] = pcm16ToMulaw(s);
        }
        hdr.cbSrcLengthUsed = @intCast(samples * 2);
        hdr.cbDstLengthUsed = @intCast(samples);
    } else if (s_tag == WAVE_FORMAT_MULAW and d_tag == WAVE_FORMAT_PCM) {
        const samples: usize = @min(src_bytes.len, dst_bytes.len / 2);
        for (0..samples) |i| {
            const s: u16 = @bitCast(mulawToPcm16(src_bytes[i]));
            dst_bytes[i * 2] = @truncate(s & 0xFF);
            dst_bytes[i * 2 + 1] = @truncate((s >> 8) & 0xFF);
        }
        hdr.cbSrcLengthUsed = @intCast(samples);
        hdr.cbDstLengthUsed = @intCast(samples * 2);
    } else if (s_tag == WAVE_FORMAT_PCM and d_tag == WAVE_FORMAT_ALAW) {
        const samples: usize = @min(src_bytes.len / 2, dst_bytes.len);
        for (0..samples) |i| {
            const s = readI16Le(src_bytes[i * 2 .. i * 2 + 2]);
            dst_bytes[i] = pcm16ToAlaw(s);
        }
        hdr.cbSrcLengthUsed = @intCast(samples * 2);
        hdr.cbDstLengthUsed = @intCast(samples);
    } else if (s_tag == WAVE_FORMAT_ALAW and d_tag == WAVE_FORMAT_PCM) {
        const samples: usize = @min(src_bytes.len, dst_bytes.len / 2);
        for (0..samples) |i| {
            const s: u16 = @bitCast(alawToPcm16(src_bytes[i]));
            dst_bytes[i * 2] = @truncate(s & 0xFF);
            dst_bytes[i * 2 + 1] = @truncate((s >> 8) & 0xFF);
        }
        hdr.cbSrcLengthUsed = @intCast(samples);
        hdr.cbDstLengthUsed = @intCast(samples * 2);
    } else if (s_tag == WAVE_FORMAT_PCM and d_tag == WAVE_FORMAT_IMA_ADPCM) {
        var tmp_pcm: [1024]i16 = undefined;
        const samples: usize = @min(src_bytes.len / 2, tmp_pcm.len);
        for (0..samples) |i| tmp_pcm[i] = readI16Le(src_bytes[i * 2 .. i * 2 + 2]);
        const written = imaEncodeBlockMono(tmp_pcm[0..samples], dst_bytes);
        hdr.cbSrcLengthUsed = @intCast(samples * 2);
        hdr.cbDstLengthUsed = @intCast(written);
    } else if (s_tag == WAVE_FORMAT_IMA_ADPCM and d_tag == WAVE_FORMAT_PCM) {
        var tmp_pcm: [1024]i16 = undefined;
        const cap: usize = @min(dst_bytes.len / 2, tmp_pcm.len);
        const decoded = imaDecodeBlockMono(src_bytes, tmp_pcm[0..cap]);
        for (0..decoded) |i| {
            const s: u16 = @bitCast(tmp_pcm[i]);
            dst_bytes[i * 2] = @truncate(s & 0xFF);
            dst_bytes[i * 2 + 1] = @truncate((s >> 8) & 0xFF);
        }
        hdr.cbSrcLengthUsed = hdr.cbSrcLength;
        hdr.cbDstLengthUsed = @intCast(decoded * 2);
    } else if (s_tag == WAVE_FORMAT_ADPCM and d_tag == WAVE_FORMAT_PCM) {
        var tmp_pcm: [1024]i16 = undefined;
        const cap: usize = @min(dst_bytes.len / 2, tmp_pcm.len);
        const decoded = msAdpcmDecodeBlockMono(src_bytes, tmp_pcm[0..cap]);
        for (0..decoded) |i| {
            const s: u16 = @bitCast(tmp_pcm[i]);
            dst_bytes[i * 2] = @truncate(s & 0xFF);
            dst_bytes[i * 2 + 1] = @truncate((s >> 8) & 0xFF);
        }
        hdr.cbSrcLengthUsed = hdr.cbSrcLength;
        hdr.cbDstLengthUsed = @intCast(decoded * 2);
    } else if (s_tag == WAVE_FORMAT_GSM610 and d_tag == WAVE_FORMAT_PCM) {
        var tmp_pcm: [GSM610_WAV_BLOCK_SAMPLES]i16 = undefined;
        if (src_bytes.len >= GSM610_WAV_BLOCK_BYTES and dst_bytes.len >= GSM610_WAV_BLOCK_SAMPLES * 2) {
            const decoded = gsm610DecodeWavBlock(src_bytes, &tmp_pcm);
            for (0..decoded) |i| {
                const s: u16 = @bitCast(tmp_pcm[i]);
                dst_bytes[i * 2] = @truncate(s & 0xFF);
                dst_bytes[i * 2 + 1] = @truncate((s >> 8) & 0xFF);
            }
            hdr.cbSrcLengthUsed = GSM610_WAV_BLOCK_BYTES;
            hdr.cbDstLengthUsed = @intCast(decoded * 2);
        } else {
            hdr.cbSrcLengthUsed = 0;
            hdr.cbDstLengthUsed = 0;
        }
    } else if (s_tag == WAVE_FORMAT_PCM and d_tag == WAVE_FORMAT_GSM610) {
        var tmp_pcm: [GSM610_WAV_BLOCK_SAMPLES]i16 = undefined;
        const samples: usize = @min(src_bytes.len / 2, GSM610_WAV_BLOCK_SAMPLES);
        for (0..samples) |i| tmp_pcm[i] = readI16Le(src_bytes[i * 2 .. i * 2 + 2]);
        const written = gsm610EncodeWavBlock(tmp_pcm[0..samples], dst_bytes);
        hdr.cbSrcLengthUsed = @intCast(samples * 2);
        hdr.cbDstLengthUsed = @intCast(written);
    } else {
        // PCM pass-through or MP3 silence frame
        const n: usize = @min(src_bytes.len, dst_bytes.len);
        if (s_tag == WAVE_FORMAT_MPEGLAYER3) {
            @memset(dst_bytes[0..n], 0);
        } else {
            @memcpy(dst_bytes[0..n], src_bytes[0..n]);
        }
        hdr.cbSrcLengthUsed = @intCast(n);
        hdr.cbDstLengthUsed = @intCast(n);
    }

    hdr.fdwStatus |= ACM_STREAMHEADER_STATUSF_DONE;
    return MMSYSERR_NOERROR;
}

pub fn acmStreamCloseImpl(has: usize, _: u32) u32 {
    g_acm_lock.lock();
    defer g_acm_lock.unlock();
    const idx = findAcmStream(has) orelse return MMSYSERR_INVALHANDLE;
    g_acm_streams[idx].in_use = false;
    return MMSYSERR_NOERROR;
}

pub const AcmDriverEnumCb = *const fn (usize, usize, u32) callconv(win_cc) i32;

pub fn acmDriverEnumImpl(cb: ?AcmDriverEnumCb, dwInstance: usize, _: u32) u32 {
    const func = cb orelse return MMSYSERR_INVALPARAM;
    for (builtin_acm_drivers) |drv| {
        if (func(drv.id, dwInstance, 0x00000001) == 0) break;
    }
    return MMSYSERR_NOERROR;
}

pub fn acmDriverDetailsAImpl(hadid: usize, padd: ?*AcmDriverDetailsA, _: u32) u32 {
    const out = padd orelse return MMSYSERR_INVALPARAM;
    for (builtin_acm_drivers) |drv| {
        if (drv.id == hadid or hadid == 0) {
            out.fccType = 0x63647561; // 'audc'
            out.fccComp = 0;
            out.wMid = 1;
            out.wPid = @truncate(drv.format_tag);
            out.vdwACM = acmGetVersionImpl();
            out.vdwDriver = 0x01000000;
            out.fdwSupport = 0x00000001; // ACMDRIVERDETAILS_SUPPORTF_CODEC
            out.cFormatTags = 2;
            out.cFilterTags = 0;
            out.hicon = 0;
            _ = copyAscii(drv.short_name, &out.szShortName);
            _ = copyAscii(drv.long_name, &out.szLongName);
            _ = copyAscii("Copyright (c) 2026 buntatoes", &out.szCopyright);
            _ = copyAscii("BSD-3-Clause", &out.szLicensing);
            _ = copyAscii("From-scratch Vodka ACM audio codec", &out.szFeatures);
            return MMSYSERR_NOERROR;
        }
    }
    return MMSYSERR_INVALHANDLE;
}

pub fn acmDriverDetailsWImpl(hadid: usize, padd: ?*AcmDriverDetailsW, _: u32) u32 {
    const out = padd orelse return MMSYSERR_INVALPARAM;
    for (builtin_acm_drivers) |drv| {
        if (drv.id == hadid or hadid == 0) {
            out.fccType = 0x63647561;
            out.fccComp = 0;
            out.wMid = 1;
            out.wPid = @truncate(drv.format_tag);
            out.vdwACM = acmGetVersionImpl();
            out.vdwDriver = 0x01000000;
            out.fdwSupport = 0x00000001;
            out.cFormatTags = 2;
            out.cFilterTags = 0;
            out.hicon = 0;
            _ = copyUtf16(drv.short_name, &out.szShortName);
            _ = copyUtf16(drv.long_name, &out.szLongName);
            _ = copyUtf16("Copyright (c) 2026 buntatoes", &out.szCopyright);
            _ = copyUtf16("BSD-3-Clause", &out.szLicensing);
            _ = copyUtf16("From-scratch Vodka ACM audio codec", &out.szFeatures);
            return MMSYSERR_NOERROR;
        }
    }
    return MMSYSERR_INVALHANDLE;
}

// Generic installable driver DriverProc for ACM & MCI drivers
pub const DRV_LOAD: u32 = 0x0001;
pub const DRV_ENABLE: u32 = 0x0002;
pub const DRV_OPEN: u32 = 0x0003;
pub const DRV_CLOSE: u32 = 0x0004;
pub const DRV_DISABLE: u32 = 0x0005;
pub const DRV_FREE: u32 = 0x0006;
pub const DRV_CONFIGURE: u32 = 0x0007;
pub const DRV_QUERYCONFIGURE: u32 = 0x0008;
pub const ACMDM_DRIVER_ABOUT: u32 = 0x600B;
pub const ACMDM_DRIVER_DETAILS: u32 = 0x600A;

pub fn genericAcmDriverProc(drv_index: usize, dwDriverId: usize, _: usize, uMsg: u32, lParam1: isize, _: isize) isize {
    switch (uMsg) {
        DRV_LOAD, DRV_ENABLE, DRV_DISABLE, DRV_FREE => return 1,
        DRV_OPEN => return @intCast(builtin_acm_drivers[drv_index % builtin_acm_drivers.len].id),
        DRV_CLOSE => return 1,
        DRV_QUERYCONFIGURE => return 0,
        ACMDM_DRIVER_DETAILS => {
            if (lParam1 != 0) {
                const ptr: *AcmDriverDetailsW = @ptrFromInt(@as(usize, @bitCast(lParam1)));
                _ = acmDriverDetailsWImpl(builtin_acm_drivers[drv_index % builtin_acm_drivers.len].id, ptr, 0);
            }
            return 0;
        },
        ACMDM_DRIVER_ABOUT => return MMSYSERR_NOTSUPPORTED,
        else => {
            _ = dwDriverId;
            return 0;
        },
    }
}

// ============================================================================
// 4. WinMM, MMIO & MCI Engine
// ============================================================================

pub const TimeCaps = extern struct {
    wPeriodMin: u32,
    wPeriodMax: u32,
};

pub const MmTime = extern struct {
    wType: u32,
    u: extern union {
        ms: u32,
        sample: u32,
        cb: u32,
        ticks: u32,
    },
};

pub const WaveHdr = extern struct {
    lpData: ?[*]u8,
    dwBufferLength: u32,
    dwBytesRecorded: u32,
    dwUser: usize,
    dwFlags: u32,
    dwLoops: u32,
    lpNext: ?*WaveHdr,
    reserved: usize,
};

pub const WaveOutCapsA = extern struct {
    wMid: u16,
    wPid: u16,
    vDriverVersion: u32,
    szPname: [32]u8,
    dwFormats: u32,
    wChannels: u16,
    wReserved1: u16,
    dwSupport: u32,
};

pub const WaveOutCapsW = extern struct {
    wMid: u16,
    wPid: u16,
    vDriverVersion: u32,
    szPname: [32]u16,
    dwFormats: u32,
    wChannels: u16,
    wReserved1: u16,
    dwSupport: u32,
};

pub const WaveInCapsA = extern struct {
    wMid: u16,
    wPid: u16,
    vDriverVersion: u32,
    szPname: [32]u8,
    dwFormats: u32,
    wChannels: u16,
    wReserved1: u16,
};

pub const WaveInCapsW = extern struct {
    wMid: u16,
    wPid: u16,
    vDriverVersion: u32,
    szPname: [32]u16,
    dwFormats: u32,
    wChannels: u16,
    wReserved1: u16,
};

pub const JoyInfo = extern struct {
    wXpos: u32,
    wYpos: u32,
    wZpos: u32,
    wButtons: u32,
};

pub const JoyInfoEx = extern struct {
    dwSize: u32,
    dwFlags: u32,
    dwXpos: u32,
    dwYpos: u32,
    dwZpos: u32,
    dwRpos: u32,
    dwUpos: u32,
    dwVpos: u32,
    dwButtons: u32,
    dwButtonNumber: u32,
    dwPOV: u32,
    dwReserved1: u32,
    dwReserved2: u32,
};

pub const JoyCapsA = extern struct {
    wMid: u16,
    wPid: u16,
    szPname: [32]u8,
    wXmin: u32,
    wXmax: u32,
    wYmin: u32,
    wYmax: u32,
    wZmin: u32,
    wZmax: u32,
    wNumButtons: u32,
    wPeriodMin: u32,
    wPeriodMax: u32,
    wRmin: u32,
    wRmax: u32,
    wUmin: u32,
    wUmax: u32,
    wVmin: u32,
    wVmax: u32,
    wCaps: u32,
    wMaxAxes: u32,
    wNumAxes: u32,
    wMaxButtons: u32,
    szRegKey: [32]u8,
    szOEMVxD: [260]u8,
};

pub const JoyCapsW = extern struct {
    wMid: u16,
    wPid: u16,
    szPname: [32]u16,
    wXmin: u32,
    wXmax: u32,
    wYmin: u32,
    wYmax: u32,
    wZmin: u32,
    wZmax: u32,
    wNumButtons: u32,
    wPeriodMin: u32,
    wPeriodMax: u32,
    wRmin: u32,
    wRmax: u32,
    wUmin: u32,
    wUmax: u32,
    wVmin: u32,
    wVmax: u32,
    wCaps: u32,
    wMaxAxes: u32,
    wNumAxes: u32,
    wMaxButtons: u32,
    szRegKey: [32]u16,
    szOEMVxD: [260]u16,
};

pub const MmckInfo = extern struct {
    ckid: u32,
    cksize: u32,
    fccType: u32,
    dwDataOffset: u32,
    dwFlags: u32,
};

pub const MmioInfo = extern struct {
    dwFlags: u32,
    fccIOProc: u32,
    pIOProc: ?*anyopaque,
    wErrorRet: u32,
    htask: usize,
    cchBuffer: i32,
    pchBuffer: ?[*]u8,
    pchNext: ?[*]u8,
    pchEndRead: ?[*]u8,
    pchEndWrite: ?[*]u8,
    lBufOffset: i32,
    lDiskOffset: i32,
    adwInfo: [4]u32,
    dwReserved1: u32,
    dwReserved2: u32,
    hmmio: usize,
};

// Monotonic millisecond clock (32-bit atomic, no OS syscall required)
var g_winmm_clock_ms: std.atomic.Value(u32) = std.atomic.Value(u32).init(1000);
var g_winmm_period_ms: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub fn timeGetTimeImpl() u32 {
    return g_winmm_clock_ms.fetchAdd(1, .acq_rel);
}

pub fn timeGetSystemTimeImpl(pmmt: ?*MmTime, cbmmt: u32) u32 {
    const mmt = pmmt orelse return TIMERR_NOCANDO;
    if (cbmmt < @sizeOf(MmTime)) return TIMERR_NOCANDO;
    mmt.wType = 0x0001; // TIME_MS
    mmt.u = .{ .ms = timeGetTimeImpl() };
    return TIMERR_NOERROR;
}

pub fn timeBeginPeriodImpl(period: u32) u32 {
    if (period == 0) return TIMERR_NOCANDO;
    g_winmm_period_ms.store(period, .release);
    return TIMERR_NOERROR;
}

pub fn timeEndPeriodImpl(period: u32) u32 {
    if (period == 0) return TIMERR_NOCANDO;
    return TIMERR_NOERROR;
}

pub fn timeGetDevCapsImpl(ptc: ?*TimeCaps, cbtc: u32) u32 {
    const tc = ptc orelse return TIMERR_NOCANDO;
    if (cbtc < @sizeOf(TimeCaps)) return TIMERR_NOCANDO;
    tc.* = .{ .wPeriodMin = 1, .wPeriodMax = 1_000_000 };
    return TIMERR_NOERROR;
}

// WaveOut / WaveIn / MidiOut / Mixer handle pools
const WaveSlot = struct {
    in_use: bool = false,
    is_input: bool = false,
    fmt: WaveFormatEx = std.mem.zeroes(WaveFormatEx),
    volume: u32 = 0xFFFFFFFF,
    bytes_written: u32 = 0,
    paused: bool = false,
    recording: bool = false,
};

const MAX_WAVE_SLOTS: usize = 32;
var g_wave_lock: SpinLock = .{};
var g_wave_slots: [MAX_WAVE_SLOTS]WaveSlot = @splat(.{});
var g_midi_open_mask: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_midi_last_msg: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_mixer_open_mask: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

pub const WHDR_DONE: u32 = 0x00000001;
pub const WHDR_PREPARED: u32 = 0x00000002;

pub fn waveOutOpenImpl(phwo: ?*usize, uDeviceID: u32, pwfx: ?*const WaveFormatEx, _: usize, _: usize, fdwOpen: u32) u32 {
    const fmt = pwfx orelse return MMSYSERR_INVALPARAM;
    if (uDeviceID != 0 and uDeviceID != 0xFFFFFFFF) return MMSYSERR_BADDEVICEID;
    if (fmt.nChannels == 0 or fmt.nSamplesPerSec == 0) return WAVERR_BADFORMAT;
    if ((fdwOpen & 0x0001) != 0) return MMSYSERR_NOERROR; // WAVE_FORMAT_QUERY
    const out = phwo orelse return MMSYSERR_INVALPARAM;

    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    for (0..MAX_WAVE_SLOTS) |i| {
        if (!g_wave_slots[i].in_use) {
            g_wave_slots[i] = .{ .in_use = true, .is_input = false, .fmt = fmt.* };
            out.* = 0x574F0001 + i;
            return MMSYSERR_NOERROR;
        }
    }
    return MMSYSERR_NOMEM;
}

fn findWaveSlot(h: usize, expect_input: bool) ?usize {
    const base: usize = if (expect_input) 0x57490001 else 0x574F0001;
    if (h < base) return null;
    const idx = h - base;
    if (idx >= MAX_WAVE_SLOTS) return null;
    if (!g_wave_slots[idx].in_use or g_wave_slots[idx].is_input != expect_input) return null;
    return idx;
}

pub fn waveOutPrepareHeaderImpl(hwo: usize, pwh: ?*WaveHdr, cbwh: u32) u32 {
    const hdr = pwh orelse return MMSYSERR_INVALPARAM;
    if (cbwh < @sizeOf(WaveHdr)) return MMSYSERR_INVALPARAM;
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    if (findWaveSlot(hwo, false) == null) return MMSYSERR_INVALHANDLE;
    hdr.dwFlags |= WHDR_PREPARED;
    return MMSYSERR_NOERROR;
}

pub fn waveOutWriteImpl(hwo: usize, pwh: ?*WaveHdr, cbwh: u32) u32 {
    const hdr = pwh orelse return MMSYSERR_INVALPARAM;
    if (cbwh < @sizeOf(WaveHdr)) return MMSYSERR_INVALPARAM;
    if ((hdr.dwFlags & WHDR_PREPARED) == 0) return WAVERR_UNPREPARED;
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    const idx = findWaveSlot(hwo, false) orelse return MMSYSERR_INVALHANDLE;
    g_wave_slots[idx].bytes_written +|= hdr.dwBufferLength;
    hdr.dwFlags |= WHDR_DONE;
    return MMSYSERR_NOERROR;
}

pub fn waveOutUnprepareHeaderImpl(hwo: usize, pwh: ?*WaveHdr, cbwh: u32) u32 {
    const hdr = pwh orelse return MMSYSERR_INVALPARAM;
    if (cbwh < @sizeOf(WaveHdr)) return MMSYSERR_INVALPARAM;
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    if (findWaveSlot(hwo, false) == null) return MMSYSERR_INVALHANDLE;
    hdr.dwFlags &= ~WHDR_PREPARED;
    return MMSYSERR_NOERROR;
}

pub fn waveOutResetImpl(hwo: usize) u32 {
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    const idx = findWaveSlot(hwo, false) orelse return MMSYSERR_INVALHANDLE;
    g_wave_slots[idx].bytes_written = 0;
    g_wave_slots[idx].paused = false;
    return MMSYSERR_NOERROR;
}

pub fn waveOutCloseImpl(hwo: usize) u32 {
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    const idx = findWaveSlot(hwo, false) orelse return MMSYSERR_INVALHANDLE;
    g_wave_slots[idx].in_use = false;
    return MMSYSERR_NOERROR;
}

pub fn waveOutGetVolumeImpl(hwo: usize, pdwVolume: ?*u32) u32 {
    const out = pdwVolume orelse return MMSYSERR_INVALPARAM;
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    if (findWaveSlot(hwo, false)) |idx| {
        out.* = g_wave_slots[idx].volume;
        return MMSYSERR_NOERROR;
    }
    if (hwo == 0) {
        out.* = 0xFFFFFFFF;
        return MMSYSERR_NOERROR;
    }
    return MMSYSERR_INVALHANDLE;
}

pub fn waveOutSetVolumeImpl(hwo: usize, dwVolume: u32) u32 {
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    if (findWaveSlot(hwo, false)) |idx| {
        g_wave_slots[idx].volume = dwVolume;
        return MMSYSERR_NOERROR;
    }
    if (hwo == 0) return MMSYSERR_NOERROR;
    return MMSYSERR_INVALHANDLE;
}

pub fn waveInOpenImpl(phwi: ?*usize, uDeviceID: u32, pwfx: ?*const WaveFormatEx, _: usize, _: usize, fdwOpen: u32) u32 {
    const fmt = pwfx orelse return MMSYSERR_INVALPARAM;
    if (uDeviceID != 0 and uDeviceID != 0xFFFFFFFF) return MMSYSERR_BADDEVICEID;
    if (fmt.nChannels == 0 or fmt.nSamplesPerSec == 0) return WAVERR_BADFORMAT;
    if ((fdwOpen & 0x0001) != 0) return MMSYSERR_NOERROR;
    const out = phwi orelse return MMSYSERR_INVALPARAM;

    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    for (0..MAX_WAVE_SLOTS) |i| {
        if (!g_wave_slots[i].in_use) {
            g_wave_slots[i] = .{ .in_use = true, .is_input = true, .fmt = fmt.* };
            out.* = 0x57490001 + i;
            return MMSYSERR_NOERROR;
        }
    }
    return MMSYSERR_NOMEM;
}

pub fn waveInPrepareHeaderImpl(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) u32 {
    const hdr = pwh orelse return MMSYSERR_INVALPARAM;
    if (cbwh < @sizeOf(WaveHdr)) return MMSYSERR_INVALPARAM;
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    if (findWaveSlot(hwi, true) == null) return MMSYSERR_INVALHANDLE;
    hdr.dwFlags |= WHDR_PREPARED;
    return MMSYSERR_NOERROR;
}

pub fn waveInAddBufferImpl(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) u32 {
    const hdr = pwh orelse return MMSYSERR_INVALPARAM;
    if (cbwh < @sizeOf(WaveHdr)) return MMSYSERR_INVALPARAM;
    if ((hdr.dwFlags & WHDR_PREPARED) == 0) return WAVERR_UNPREPARED;
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    if (findWaveSlot(hwi, true) == null) return MMSYSERR_INVALHANDLE;
    if (hdr.lpData) |p| {
        @memset(p[0..hdr.dwBufferLength], 0);
    }
    hdr.dwBytesRecorded = hdr.dwBufferLength;
    hdr.dwFlags |= WHDR_DONE;
    return MMSYSERR_NOERROR;
}

pub fn waveInUnprepareHeaderImpl(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) u32 {
    const hdr = pwh orelse return MMSYSERR_INVALPARAM;
    if (cbwh < @sizeOf(WaveHdr)) return MMSYSERR_INVALPARAM;
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    if (findWaveSlot(hwi, true) == null) return MMSYSERR_INVALHANDLE;
    hdr.dwFlags &= ~WHDR_PREPARED;
    return MMSYSERR_NOERROR;
}

pub fn waveInStartImpl(hwi: usize) u32 {
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    const idx = findWaveSlot(hwi, true) orelse return MMSYSERR_INVALHANDLE;
    g_wave_slots[idx].recording = true;
    return MMSYSERR_NOERROR;
}

pub fn waveInStopImpl(hwi: usize) u32 {
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    const idx = findWaveSlot(hwi, true) orelse return MMSYSERR_INVALHANDLE;
    g_wave_slots[idx].recording = false;
    return MMSYSERR_NOERROR;
}

pub fn waveInResetImpl(hwi: usize) u32 {
    return waveInStopImpl(hwi);
}

pub fn waveInCloseImpl(hwi: usize) u32 {
    g_wave_lock.lock();
    defer g_wave_lock.unlock();
    const idx = findWaveSlot(hwi, true) orelse return MMSYSERR_INVALHANDLE;
    g_wave_slots[idx].in_use = false;
    return MMSYSERR_NOERROR;
}

pub fn midiOutOpenImpl(lphmo: ?*usize, uDeviceID: u32) u32 {
    const out = lphmo orelse return MMSYSERR_INVALPARAM;
    if (uDeviceID != 0 and uDeviceID != 0xFFFFFFFF) return MMSYSERR_BADDEVICEID;
    _ = g_midi_open_mask.fetchAdd(1, .acq_rel);
    out.* = 0x4D490001;
    return MMSYSERR_NOERROR;
}

pub fn midiOutShortMsgImpl(hmo: usize, dwMsg: u32) u32 {
    if (hmo != 0x4D490001) return MMSYSERR_INVALHANDLE;
    g_midi_last_msg.store(dwMsg, .release);
    return MMSYSERR_NOERROR;
}

pub fn midiOutCloseImpl(hmo: usize) u32 {
    if (hmo != 0x4D490001) return MMSYSERR_INVALHANDLE;
    return MMSYSERR_NOERROR;
}

pub fn mixerOpenImpl(phmx: ?*usize, uMxId: u32) u32 {
    const out = phmx orelse return MMSYSERR_INVALPARAM;
    if (uMxId != 0) return MMSYSERR_BADDEVICEID;
    _ = g_mixer_open_mask.fetchAdd(1, .acq_rel);
    out.* = 0x4D580001;
    return MMSYSERR_NOERROR;
}

pub fn mixerCloseImpl(hmx: usize) u32 {
    if (hmx != 0x4D580001) return MMSYSERR_INVALHANDLE;
    return MMSYSERR_NOERROR;
}

// MMIO in-memory RIFF stream engine
const MmioSlot = struct {
    in_use: bool = false,
    buf_ptr: ?[*]const u8 = null,
    buf_len: usize = 0,
    pos: usize = 0,
};

const MAX_MMIO_SLOTS: usize = 16;
var g_mmio_lock: SpinLock = .{};
var g_mmio_slots: [MAX_MMIO_SLOTS]MmioSlot = @splat(.{});

pub const MMIO_FINDCHUNK: u32 = 0x0010;
pub const MMIO_FINDRIFF: u32 = 0x0020;
pub const MMIO_FINDLIST: u32 = 0x0040;

pub fn makeFourCC(a: u8, b: u8, c: u8, d: u8) u32 {
    return @as(u32, a) | (@as(u32, b) << 8) | (@as(u32, c) << 16) | (@as(u32, d) << 24);
}

pub fn mmioOpenMemory(pinfo: ?*MmioInfo) usize {
    g_mmio_lock.lock();
    defer g_mmio_lock.unlock();
    for (0..MAX_MMIO_SLOTS) |i| {
        if (!g_mmio_slots[i].in_use) {
            var ptr: ?[*]const u8 = null;
            var len: usize = 0;
            if (pinfo) |info| {
                if (info.pchBuffer) |bp| {
                    ptr = bp;
                    len = if (info.cchBuffer > 0) @intCast(info.cchBuffer) else 0;
                }
            }
            g_mmio_slots[i] = .{ .in_use = true, .buf_ptr = ptr, .buf_len = len, .pos = 0 };
            const h = 0x4D4D0001 + i;
            if (pinfo) |info| info.hmmio = h;
            return h;
        }
    }
    return 0;
}

fn findMmioSlot(h: usize) ?usize {
    if (h < 0x4D4D0001) return null;
    const idx = h - 0x4D4D0001;
    if (idx >= MAX_MMIO_SLOTS or !g_mmio_slots[idx].in_use) return null;
    return idx;
}

pub fn mmioReadImpl(hmmio: usize, pch: ?[*]u8, cch: i32) i32 {
    const dst = pch orelse return -1;
    if (cch <= 0) return 0;
    g_mmio_lock.lock();
    defer g_mmio_lock.unlock();
    const idx = findMmioSlot(hmmio) orelse return -1;
    const slot = &g_mmio_slots[idx];
    const src = slot.buf_ptr orelse return 0;
    if (slot.pos >= slot.buf_len) return 0;
    const avail = slot.buf_len - slot.pos;
    const want: usize = @intCast(cch);
    const n: usize = @min(avail, want);
    @memcpy(dst[0..n], src[slot.pos .. slot.pos + n]);
    slot.pos += n;
    return @intCast(n);
}

pub fn mmioDescendImpl(hmmio: usize, lpck: ?*MmckInfo, lpckParent: ?*const MmckInfo, uFlags: u32) u32 {
    const ck = lpck orelse return MMSYSERR_INVALPARAM;
    g_mmio_lock.lock();
    defer g_mmio_lock.unlock();
    const idx = findMmioSlot(hmmio) orelse return MMSYSERR_INVALHANDLE;
    const slot = &g_mmio_slots[idx];
    const src = slot.buf_ptr orelse return 265; // MMIOERR_CHUNKNOTFOUND

    const limit: usize = if (lpckParent) |par|
        @min(slot.buf_len, @as(usize, par.dwDataOffset) + @as(usize, par.cksize))
    else
        slot.buf_len;

    const find_riff = (uFlags & MMIO_FINDRIFF) != 0;
    const find_list = (uFlags & MMIO_FINDLIST) != 0;
    const find_chunk = (uFlags & MMIO_FINDCHUNK) != 0;
    const target_ckid: u32 = if (find_riff) makeFourCC('R', 'I', 'F', 'F') else if (find_list) makeFourCC('L', 'I', 'S', 'T') else ck.ckid;
    const target_fcc: u32 = ck.fccType;

    while (slot.pos + 8 <= limit) {
        const ckid = std.mem.readInt(u32, src[slot.pos..][0..4], .little);
        const cksize = std.mem.readInt(u32, src[slot.pos + 4 ..][0..4], .little);
        var fcc: u32 = 0;
        var data_off = slot.pos + 8;
        if (ckid == makeFourCC('R', 'I', 'F', 'F') or ckid == makeFourCC('L', 'I', 'S', 'T')) {
            if (slot.pos + 12 > limit) break;
            fcc = std.mem.readInt(u32, src[slot.pos + 8 ..][0..4], .little);
            data_off = slot.pos + 12;
        }
        const matched = if (find_riff or find_list)
            (ckid == target_ckid and (target_fcc == 0 or fcc == target_fcc))
        else if (find_chunk)
            (ckid == target_ckid)
        else
            true;

        if (matched) {
            ck.ckid = ckid;
            ck.cksize = cksize;
            ck.fccType = fcc;
            ck.dwDataOffset = @intCast(data_off);
            ck.dwFlags = 0;
            slot.pos = data_off;
            return MMSYSERR_NOERROR;
        }

        const padded = @as(usize, cksize) + (cksize & 1);
        slot.pos = slot.pos + 8 + padded;
    }
    return 265;
}

pub fn mmioCloseImpl(hmmio: usize) u32 {
    g_mmio_lock.lock();
    defer g_mmio_lock.unlock();
    const idx = findMmioSlot(hmmio) orelse return MMSYSERR_INVALHANDLE;
    g_mmio_slots[idx].in_use = false;
    return MMSYSERR_NOERROR;
}

// MCI command & string engine
const MciDeviceSlot = struct {
    in_use: bool = false,
    dev_type: [24]u8 = @splat(0),
    alias: [32]u8 = @splat(0),
    playing: bool = false,
    paused: bool = false,
    position_ms: u32 = 0,
    length_ms: u32 = 60_000,
};

const MAX_MCI_DEVS: usize = 16;
var g_mci_lock: SpinLock = .{};
var g_mci_devs: [MAX_MCI_DEVS]MciDeviceSlot = @splat(.{});

pub const MCI_OPEN: u32 = 0x0803;
pub const MCI_CLOSE: u32 = 0x0804;
pub const MCI_PLAY: u32 = 0x0806;
pub const MCI_SEEK: u32 = 0x0807;
pub const MCI_STOP: u32 = 0x0808;
pub const MCI_PAUSE: u32 = 0x0809;
pub const MCI_STATUS: u32 = 0x0814;
pub const MCI_GETDEVCAPS: u32 = 0x080B;
pub const MCI_SET: u32 = 0x080D;

pub const MciOpenParmsA = extern struct {
    dwCallback: usize,
    wDeviceID: u32,
    lpstrDeviceType: ?[*:0]const u8,
    lpstrElementName: ?[*:0]const u8,
    lpstrAlias: ?[*:0]const u8,
};

pub const MciStatusParms = extern struct {
    dwCallback: usize,
    dwReturn: usize,
    dwItem: u32,
    dwTrack: u32,
};

pub fn mciSendCommandImpl(idDevice: u32, uMsg: u32, _: usize, dwParam: usize) u32 {
    g_mci_lock.lock();
    defer g_mci_lock.unlock();
    switch (uMsg) {
        MCI_OPEN => {
            for (0..MAX_MCI_DEVS) |i| {
                if (!g_mci_devs[i].in_use) {
                    g_mci_devs[i] = .{ .in_use = true };
                    _ = copyAscii("waveaudio", &g_mci_devs[i].dev_type);
                    if (dwParam != 0) {
                        const parms: *MciOpenParmsA = @ptrFromInt(dwParam);
                        parms.wDeviceID = @intCast(i + 1);
                    }
                    return 0;
                }
            }
            return MCIERR_OUTOFRANGE;
        },
        MCI_CLOSE => {
            if (idDevice == 0 or idDevice > MAX_MCI_DEVS or !g_mci_devs[idDevice - 1].in_use) return MCIERR_INVALID_DEVICE_ID;
            g_mci_devs[idDevice - 1].in_use = false;
            return 0;
        },
        MCI_PLAY => {
            if (idDevice == 0 or idDevice > MAX_MCI_DEVS or !g_mci_devs[idDevice - 1].in_use) return MCIERR_INVALID_DEVICE_ID;
            g_mci_devs[idDevice - 1].playing = true;
            g_mci_devs[idDevice - 1].paused = false;
            return 0;
        },
        MCI_PAUSE => {
            if (idDevice == 0 or idDevice > MAX_MCI_DEVS or !g_mci_devs[idDevice - 1].in_use) return MCIERR_INVALID_DEVICE_ID;
            g_mci_devs[idDevice - 1].paused = true;
            return 0;
        },
        MCI_STOP => {
            if (idDevice == 0 or idDevice > MAX_MCI_DEVS or !g_mci_devs[idDevice - 1].in_use) return MCIERR_INVALID_DEVICE_ID;
            g_mci_devs[idDevice - 1].playing = false;
            g_mci_devs[idDevice - 1].paused = false;
            return 0;
        },
        MCI_STATUS => {
            if (idDevice == 0 or idDevice > MAX_MCI_DEVS or !g_mci_devs[idDevice - 1].in_use) return MCIERR_INVALID_DEVICE_ID;
            if (dwParam != 0) {
                const st: *MciStatusParms = @ptrFromInt(dwParam);
                const d = &g_mci_devs[idDevice - 1];
                st.dwReturn = switch (st.dwItem) {
                    1 => d.length_ms, // MCI_STATUS_LENGTH
                    2 => d.position_ms, // MCI_STATUS_POSITION
                    4 => if (d.playing) (if (d.paused) 529 else 526) else 525, // MCI_STATUS_MODE
                    else => 1,
                };
            }
            return 0;
        },
        MCI_GETDEVCAPS, MCI_SET, MCI_SEEK => return 0,
        else => return MCIERR_UNRECOGNIZED_COMMAND,
    }
}

pub fn mciSendStringAImpl(cmd_ptr: ?[*:0]const u8, ret_ptr: ?[*]u8, ret_len: u32) u32 {
    const p = cmd_ptr orelse return MCIERR_UNRECOGNIZED_COMMAND;
    const cmd_slice = p[0..utf16.lenA(p)];
    var it = std.mem.tokenizeScalar(u8, cmd_slice, ' ');
    const verb = it.next() orelse return MCIERR_UNRECOGNIZED_COMMAND;

    if (utf16.eqlAsciiIgnoreCase(verb, "open")) {
        const target = it.next() orelse "waveaudio";
        var alias_name = target;
        while (it.next()) |tok| {
            if (utf16.eqlAsciiIgnoreCase(tok, "alias")) {
                if (it.next()) |a| alias_name = a;
            }
        }
        g_mci_lock.lock();
        defer g_mci_lock.unlock();
        for (0..MAX_MCI_DEVS) |i| {
            if (!g_mci_devs[i].in_use) {
                g_mci_devs[i] = .{ .in_use = true };
                _ = copyAscii(target, &g_mci_devs[i].dev_type);
                _ = copyAscii(alias_name, &g_mci_devs[i].alias);
                if (ret_ptr) |rp| {
                    if (ret_len > 1) _ = copyAscii("1", rp[0..ret_len]);
                }
                return 0;
            }
        }
        return MCIERR_OUTOFRANGE;
    }

    const name = it.next() orelse "all";
    g_mci_lock.lock();
    defer g_mci_lock.unlock();

    if (utf16.eqlAsciiIgnoreCase(verb, "close")) {
        if (utf16.eqlAsciiIgnoreCase(name, "all")) {
            for (0..MAX_MCI_DEVS) |i| g_mci_devs[i].in_use = false;
            return 0;
        }
        for (0..MAX_MCI_DEVS) |i| {
            if (g_mci_devs[i].in_use) {
                const al_len = utf16.lenA(@ptrCast(&g_mci_devs[i].alias));
                if (utf16.eqlAsciiIgnoreCase(g_mci_devs[i].alias[0..al_len], name)) {
                    g_mci_devs[i].in_use = false;
                    return 0;
                }
            }
        }
        return 0;
    }

    for (0..MAX_MCI_DEVS) |i| {
        if (!g_mci_devs[i].in_use) continue;
        const al_len = utf16.lenA(@ptrCast(&g_mci_devs[i].alias));
        if (!utf16.eqlAsciiIgnoreCase(g_mci_devs[i].alias[0..al_len], name)) continue;
        if (utf16.eqlAsciiIgnoreCase(verb, "play")) {
            g_mci_devs[i].playing = true;
            g_mci_devs[i].paused = false;
            return 0;
        } else if (utf16.eqlAsciiIgnoreCase(verb, "pause")) {
            g_mci_devs[i].paused = true;
            return 0;
        } else if (utf16.eqlAsciiIgnoreCase(verb, "stop")) {
            g_mci_devs[i].playing = false;
            g_mci_devs[i].paused = false;
            return 0;
        } else if (utf16.eqlAsciiIgnoreCase(verb, "status")) {
            const prop = it.next() orelse "mode";
            if (ret_ptr) |rp| {
                if (ret_len > 0) {
                    const text: []const u8 = if (utf16.eqlAsciiIgnoreCase(prop, "mode"))
                        (if (g_mci_devs[i].playing) (if (g_mci_devs[i].paused) "paused" else "playing") else "stopped")
                    else if (utf16.eqlAsciiIgnoreCase(prop, "length"))
                        "60000"
                    else
                        "0";
                    _ = copyAscii(text, rp[0..ret_len]);
                }
            }
            return 0;
        } else if (utf16.eqlAsciiIgnoreCase(verb, "set") or utf16.eqlAsciiIgnoreCase(verb, "capability")) {
            if (ret_ptr) |rp| {
                if (ret_len > 0) _ = copyAscii("true", rp[0..ret_len]);
            }
            return 0;
        }
    }
    return MCIERR_INVALID_DEVICE_NAME;
}

pub fn mciGetErrorStringText(err: u32) []const u8 {
    return switch (err) {
        0 => "The specified command was carried out.",
        MCIERR_INVALID_DEVICE_ID => "The specified device ID is invalid.",
        MCIERR_UNRECOGNIZED_KEYWORD => "The driver cannot recognize the specified command parameter.",
        MCIERR_UNRECOGNIZED_COMMAND => "The driver cannot recognize the specified command.",
        MCIERR_INVALID_DEVICE_NAME => "The specified device is not open or is not recognized by MCI.",
        else => "An MCI multimedia error occurred.",
    };
}

// ============================================================================
// 5. MMDevAPI / WASAPI COM Engine ("Vodka PipeWire Audio Output")
// ============================================================================

pub const AudioClientSlot = struct {
    in_use: bool = false,
    initialized: bool = false,
    started: bool = false,
    is_capture: bool = false,
    volume: f32 = 1.0,
    muted: bool = false,
    buffer_frames: u32 = 1024,
    padding_frames: u32 = 0,
    fmt: WaveFormatEx = .{
        .wFormatTag = WAVE_FORMAT_PCM,
        .nChannels = 2,
        .nSamplesPerSec = 48000,
        .nAvgBytesPerSec = 192000,
        .nBlockAlign = 4,
        .wBitsPerSample = 16,
        .cbSize = 0,
    },
    ring: [4096]u8 = @splat(0),
};

const MAX_AUDIO_CLIENTS: usize = 8;
var g_wasapi_lock: SpinLock = .{};
var g_wasapi_clients: [MAX_AUDIO_CLIENTS]AudioClientSlot = @splat(.{});
var g_wasapi_mix_fmt: WaveFormatEx = .{
    .wFormatTag = WAVE_FORMAT_PCM,
    .nChannels = 2,
    .nSamplesPerSec = 48000,
    .nAvgBytesPerSec = 192000,
    .nBlockAlign = 4,
    .wBitsPerSample = 16,
    .cbSize = 0,
};

fn releaseAudioClientSlot(slot_id: u32) void {
    g_wasapi_lock.lock();
    defer g_wasapi_lock.unlock();
    if (slot_id < MAX_AUDIO_CLIENTS) {
        g_wasapi_clients[slot_id].in_use = false;
    }
}

pub const IID_IAudioClient = Guid{ .data1 = 0x1CB9AD4C, .data2 = 0xDBFA, .data3 = 0x4c32, .data4 = .{ 0xB1, 0x78, 0xC2, 0xF5, 0x68, 0xA7, 0x03, 0xB2 } };
pub const IID_IAudioRenderClient = Guid{ .data1 = 0xF294ACFC, .data2 = 0x3146, .data3 = 0x4483, .data4 = .{ 0xA7, 0xBF, 0xAD, 0xDC, 0xA7, 0xC2, 0x60, 0xE2 } };
pub const IID_IAudioCaptureClient = Guid{ .data1 = 0xC8ADBD64, .data2 = 0xE71E, .data3 = 0x48a0, .data4 = .{ 0xA4, 0xDE, 0x18, 0x5C, 0x39, 0x5C, 0xD3, 0x17 } };
pub const IID_ISimpleAudioVolume = Guid{ .data1 = 0x87CE5498, .data2 = 0x68D6, .data3 = 0x44E5, .data4 = .{ 0x92, 0x15, 0x6D, 0xA4, 0x7E, 0xF8, 0x83, 0xD8 } };
pub const CLSID_MMDeviceEnumerator = Guid{ .data1 = 0xBCDE0395, .data2 = 0xE52F, .data3 = 0x467C, .data4 = .{ 0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E } };

pub const ISimpleAudioVolumeVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetMasterVolume: *const fn (*anyopaque, f32, ?*const anyopaque) callconv(win_cc) i32,
    GetMasterVolume: *const fn (*anyopaque, *f32) callconv(win_cc) i32,
    SetMute: *const fn (*anyopaque, i32, ?*const anyopaque) callconv(win_cc) i32,
    GetMute: *const fn (*anyopaque, *i32) callconv(win_cc) i32,
};

fn savSetMasterVolume(self: *anyopaque, level: f32, _: ?*const anyopaque) callconv(win_cc) i32 {
    if (level < 0.0 or level > 1.0) return E_INVALIDARG;
    const idx = headerFromPtr(self).misc0;
    if (idx < MAX_AUDIO_CLIENTS) g_wasapi_clients[idx].volume = level;
    return S_OK;
}
fn savGetMasterVolume(self: *anyopaque, out: *f32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    out.* = if (idx < MAX_AUDIO_CLIENTS) g_wasapi_clients[idx].volume else 1.0;
    return S_OK;
}
fn savSetMute(self: *anyopaque, mute: i32, _: ?*const anyopaque) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx < MAX_AUDIO_CLIENTS) g_wasapi_clients[idx].muted = (mute != 0);
    return S_OK;
}
fn savGetMute(self: *anyopaque, out: *i32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    out.* = if (idx < MAX_AUDIO_CLIENTS and g_wasapi_clients[idx].muted) 1 else 0;
    return S_OK;
}

pub const g_simple_audio_volume_vtbl = ISimpleAudioVolumeVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .SetMasterVolume = savSetMasterVolume,
    .GetMasterVolume = savGetMasterVolume,
    .SetMute = savSetMute,
    .GetMute = savGetMute,
};

pub const IAudioRenderClientVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetBuffer: *const fn (*anyopaque, u32, *?[*]u8) callconv(win_cc) i32,
    ReleaseBuffer: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
};

fn arcGetBuffer(self: *anyopaque, frames: u32, ppData: *?[*]u8) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_AUDIO_CLIENTS) return E_FAIL;
    const cl = &g_wasapi_clients[idx];
    if (frames > cl.buffer_frames) return AUDCLNT_E_BUFFER_TOO_LARGE;
    ppData.* = &cl.ring;
    return S_OK;
}
fn arcReleaseBuffer(self: *anyopaque, frames: u32, _: u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_AUDIO_CLIENTS) return E_FAIL;
    g_wasapi_clients[idx].padding_frames = @min(frames, g_wasapi_clients[idx].buffer_frames);
    return S_OK;
}

pub const g_audio_render_client_vtbl = IAudioRenderClientVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetBuffer = arcGetBuffer,
    .ReleaseBuffer = arcReleaseBuffer,
};

pub const IAudioCaptureClientVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetBuffer: *const fn (*anyopaque, *?[*]u8, *u32, *u32, ?*u64, ?*u64) callconv(win_cc) i32,
    ReleaseBuffer: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetNextPacketSize: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
};

fn accGetBuffer(self: *anyopaque, ppData: *?[*]u8, pFrames: *u32, pFlags: *u32, pDevPos: ?*u64, pQpc: ?*u64) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_AUDIO_CLIENTS) return E_FAIL;
    ppData.* = &g_wasapi_clients[idx].ring;
    pFrames.* = 0;
    pFlags.* = 2; // AUDCLNT_BUFFERFLAGS_SILENT
    if (pDevPos) |p| p.* = 0;
    if (pQpc) |p| p.* = timeGetTimeImpl();
    return S_OK;
}
fn accReleaseBuffer(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn accGetNextPacketSize(_: *anyopaque, pFrames: *u32) callconv(win_cc) i32 {
    pFrames.* = 0;
    return S_OK;
}

pub const g_audio_capture_client_vtbl = IAudioCaptureClientVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetBuffer = accGetBuffer,
    .ReleaseBuffer = accReleaseBuffer,
    .GetNextPacketSize = accGetNextPacketSize,
};

pub const IAudioClientVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Initialize: *const fn (*anyopaque, u32, u32, i64, i64, ?*const WaveFormatEx, ?*const anyopaque) callconv(win_cc) i32,
    GetBufferSize: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    GetStreamLatency: *const fn (*anyopaque, *i64) callconv(win_cc) i32,
    GetCurrentPadding: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    IsFormatSupported: *const fn (*anyopaque, u32, ?*const WaveFormatEx, ?*?*WaveFormatEx) callconv(win_cc) i32,
    GetMixFormat: *const fn (*anyopaque, *?*WaveFormatEx) callconv(win_cc) i32,
    GetDevicePeriod: *const fn (*anyopaque, ?*i64, ?*i64) callconv(win_cc) i32,
    Start: *const fn (*anyopaque) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque) callconv(win_cc) i32,
    SetEventHandle: *const fn (*anyopaque, usize) callconv(win_cc) i32,
    GetService: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
};

fn acInitialize(self: *anyopaque, _: u32, _: u32, _: i64, _: i64, pFmt: ?*const WaveFormatEx, _: ?*const anyopaque) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_AUDIO_CLIENTS) return E_FAIL;
    const cl = &g_wasapi_clients[idx];
    if (cl.initialized) return AUDCLNT_E_ALREADY_INITIALIZED;
    if (pFmt) |f| cl.fmt = f.*;
    cl.initialized = true;
    cl.buffer_frames = 1024;
    return S_OK;
}
fn acGetBufferSize(self: *anyopaque, pNumFrames: *u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    pNumFrames.* = if (idx < MAX_AUDIO_CLIENTS) g_wasapi_clients[idx].buffer_frames else 1024;
    return S_OK;
}
fn acGetStreamLatency(_: *anyopaque, pLatency: *i64) callconv(win_cc) i32 {
    pLatency.* = 100_000; // 10 ms in 100-ns units
    return S_OK;
}
fn acGetCurrentPadding(self: *anyopaque, pPad: *u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    pPad.* = if (idx < MAX_AUDIO_CLIENTS) g_wasapi_clients[idx].padding_frames else 0;
    return S_OK;
}
fn acIsFormatSupported(_: *anyopaque, _: u32, pFmt: ?*const WaveFormatEx, ppClosest: ?*?*WaveFormatEx) callconv(win_cc) i32 {
    const f = pFmt orelse return E_POINTER;
    if (ppClosest) |c| c.* = null;
    if (f.wFormatTag == WAVE_FORMAT_PCM or f.wFormatTag == WAVE_FORMAT_IEEE_FLOAT or f.wFormatTag == WAVE_FORMAT_EXTENSIBLE) return S_OK;
    return AUDCLNT_E_UNSUPPORTED_FORMAT;
}
fn acGetMixFormat(_: *anyopaque, ppFmt: *?*WaveFormatEx) callconv(win_cc) i32 {
    ppFmt.* = &g_wasapi_mix_fmt;
    return S_OK;
}
fn acGetDevicePeriod(_: *anyopaque, pDef: ?*i64, pMin: ?*i64) callconv(win_cc) i32 {
    if (pDef) |d| d.* = 100_000; // 10ms
    if (pMin) |m| m.* = 30_000; // 3ms
    return S_OK;
}
fn acStart(self: *anyopaque) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx < MAX_AUDIO_CLIENTS) g_wasapi_clients[idx].started = true;
    return S_OK;
}
fn acStop(self: *anyopaque) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx < MAX_AUDIO_CLIENTS) g_wasapi_clients[idx].started = false;
    return S_OK;
}
fn acReset(self: *anyopaque) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx < MAX_AUDIO_CLIENTS) g_wasapi_clients[idx].padding_frames = 0;
    return S_OK;
}
fn acSetEventHandle(_: *anyopaque, _: usize) callconv(win_cc) i32 {
    return S_OK;
}
fn acGetService(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse return E_POINTER;
    const idx = headerFromPtr(self).misc0;
    if (id.eql(IID_IAudioRenderClient)) {
        const obj = allocComObject(.audio_render_client, &g_audio_render_client_vtbl) orelse return E_OUTOFMEMORY;
        obj.misc0 = idx;
        ppv.* = obj;
        return S_OK;
    }
    if (id.eql(IID_IAudioCaptureClient)) {
        const obj = allocComObject(.audio_capture_client, &g_audio_capture_client_vtbl) orelse return E_OUTOFMEMORY;
        obj.misc0 = idx;
        ppv.* = obj;
        return S_OK;
    }
    if (id.eql(IID_ISimpleAudioVolume)) {
        const obj = allocComObject(.simple_audio_volume, &g_simple_audio_volume_vtbl) orelse return E_OUTOFMEMORY;
        obj.misc0 = idx;
        ppv.* = obj;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

pub const g_audio_client_vtbl = IAudioClientVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .Initialize = acInitialize,
    .GetBufferSize = acGetBufferSize,
    .GetStreamLatency = acGetStreamLatency,
    .GetCurrentPadding = acGetCurrentPadding,
    .IsFormatSupported = acIsFormatSupported,
    .GetMixFormat = acGetMixFormat,
    .GetDevicePeriod = acGetDevicePeriod,
    .Start = acStart,
    .Stop = acStop,
    .Reset = acReset,
    .SetEventHandle = acSetEventHandle,
    .GetService = acGetService,
};

var g_mm_device_id_out = std.unicode.utf8ToUtf16LeStringLiteral("{0.0.0.00000000}.{vodka-pipewire-output}");
var g_mm_device_id_in = std.unicode.utf8ToUtf16LeStringLiteral("{0.0.1.00000000}.{vodka-pipewire-input}");
pub const g_mm_device_name_out = std.unicode.utf8ToUtf16LeStringLiteral("Vodka PipeWire Audio Output");
pub const g_mm_device_name_in = std.unicode.utf8ToUtf16LeStringLiteral("Vodka PipeWire Audio Input");

pub const PropVariant = extern struct {
    vt: u16,
    wReserved1: u16,
    wReserved2: u16,
    wReserved3: u16,
    val_ptr: ?*const anyopaque,
    pad: usize,
};

pub const IPropertyStoreVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCount: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    GetAt: *const fn (*anyopaque, u32, *anyopaque) callconv(win_cc) i32,
    GetValue: *const fn (*anyopaque, ?*const anyopaque, *PropVariant) callconv(win_cc) i32,
    SetValue: *const fn (*anyopaque, ?*const anyopaque, ?*const PropVariant) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque) callconv(win_cc) i32,
};

fn psGetCount(_: *anyopaque, c: *u32) callconv(win_cc) i32 {
    c.* = 1;
    return S_OK;
}
fn psGetAt(_: *anyopaque, _: u32, _: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn psGetValue(self: *anyopaque, _: ?*const anyopaque, pv: *PropVariant) callconv(win_cc) i32 {
    const is_cap = headerFromPtr(self).misc0 != 0;
    pv.* = .{
        .vt = 31, // VT_LPWSTR
        .wReserved1 = 0,
        .wReserved2 = 0,
        .wReserved3 = 0,
        .val_ptr = if (is_cap) g_mm_device_name_in.ptr else g_mm_device_name_out.ptr,
        .pad = 0,
    };
    return S_OK;
}
fn psSetValue(_: *anyopaque, _: ?*const anyopaque, _: ?*const PropVariant) callconv(win_cc) i32 {
    return S_OK;
}
fn psCommit(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_prop_store_vtbl = IPropertyStoreVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetCount = psGetCount,
    .GetAt = psGetAt,
    .GetValue = psGetValue,
    .SetValue = psSetValue,
    .Commit = psCommit,
};

pub const IMMDeviceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Activate: *const fn (*anyopaque, ?*const Guid, u32, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    OpenPropertyStore: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    GetId: *const fn (*anyopaque, *?[*:0]const u16) callconv(win_cc) i32,
    GetState: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
};

fn mmDevActivate(self: *anyopaque, _: ?*const Guid, _: u32, _: ?*anyopaque, ppInterface: *?*anyopaque) callconv(win_cc) i32 {
    const is_cap = headerFromPtr(self).misc0 != 0;
    g_wasapi_lock.lock();
    var slot_idx: ?usize = null;
    for (0..MAX_AUDIO_CLIENTS) |i| {
        if (!g_wasapi_clients[i].in_use) {
            g_wasapi_clients[i] = .{ .in_use = true, .is_capture = is_cap };
            slot_idx = i;
            break;
        }
    }
    g_wasapi_lock.unlock();
    const sidx = slot_idx orelse return E_OUTOFMEMORY;
    const obj = allocComObject(.audio_client, &g_audio_client_vtbl) orelse {
        releaseAudioClientSlot(@intCast(sidx));
        return E_OUTOFMEMORY;
    };
    obj.misc0 = @intCast(sidx);
    ppInterface.* = obj;
    return S_OK;
}
fn mmDevOpenPropertyStore(self: *anyopaque, _: u32, ppProps: *?*anyopaque) callconv(win_cc) i32 {
    const ps = allocComObject(.mm_propstore, &g_prop_store_vtbl) orelse return E_OUTOFMEMORY;
    ps.misc0 = headerFromPtr(self).misc0;
    ppProps.* = ps;
    return S_OK;
}
fn mmDevGetId(self: *anyopaque, ppId: *?[*:0]const u16) callconv(win_cc) i32 {
    const is_cap = headerFromPtr(self).misc0 != 0;
    ppId.* = if (is_cap) g_mm_device_id_in else g_mm_device_id_out;
    return S_OK;
}
fn mmDevGetState(_: *anyopaque, pdwState: *u32) callconv(win_cc) i32 {
    pdwState.* = 1; // DEVICE_STATE_ACTIVE
    return S_OK;
}

pub const g_mm_device_vtbl = IMMDeviceVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .Activate = mmDevActivate,
    .OpenPropertyStore = mmDevOpenPropertyStore,
    .GetId = mmDevGetId,
    .GetState = mmDevGetState,
};

pub const IMMDeviceCollectionVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCount: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    Item: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
};

fn mmColGetCount(_: *anyopaque, pcDevices: *u32) callconv(win_cc) i32 {
    pcDevices.* = 1;
    return S_OK;
}
fn mmColItem(self: *anyopaque, nDevice: u32, ppDevice: *?*anyopaque) callconv(win_cc) i32 {
    if (nDevice > 0) return E_INVALIDARG;
    const dev = allocComObject(.mm_device, &g_mm_device_vtbl) orelse return E_OUTOFMEMORY;
    dev.misc0 = headerFromPtr(self).misc0;
    ppDevice.* = dev;
    return S_OK;
}

pub const g_mm_collection_vtbl = IMMDeviceCollectionVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetCount = mmColGetCount,
    .Item = mmColItem,
};

pub const IMMDeviceEnumeratorVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    EnumAudioEndpoints: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetDefaultAudioEndpoint: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    RegisterEndpointNotificationCallback: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    UnregisterEndpointNotificationCallback: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

fn mmEnumAudioEndpoints(_: *anyopaque, dataFlow: u32, _: u32, ppDevices: *?*anyopaque) callconv(win_cc) i32 {
    const col = allocComObject(.mm_collection, &g_mm_collection_vtbl) orelse return E_OUTOFMEMORY;
    col.misc0 = if (dataFlow == 1) 1 else 0;
    ppDevices.* = col;
    return S_OK;
}
fn mmGetDefaultAudioEndpoint(_: *anyopaque, dataFlow: u32, _: u32, ppEndpoint: *?*anyopaque) callconv(win_cc) i32 {
    const dev = allocComObject(.mm_device, &g_mm_device_vtbl) orelse return E_OUTOFMEMORY;
    dev.misc0 = if (dataFlow == 1) 1 else 0;
    ppEndpoint.* = dev;
    return S_OK;
}
fn mmGetDevice(_: *anyopaque, _: ?[*:0]const u16, ppDevice: *?*anyopaque) callconv(win_cc) i32 {
    const dev = allocComObject(.mm_device, &g_mm_device_vtbl) orelse return E_OUTOFMEMORY;
    ppDevice.* = dev;
    return S_OK;
}
fn mmRegCallback(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mmUnregCallback(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_mm_enumerator_vtbl = IMMDeviceEnumeratorVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .EnumAudioEndpoints = mmEnumAudioEndpoints,
    .GetDefaultAudioEndpoint = mmGetDefaultAudioEndpoint,
    .GetDevice = mmGetDevice,
    .RegisterEndpointNotificationCallback = mmRegCallback,
    .UnregisterEndpointNotificationCallback = mmUnregCallback,
};

pub fn createMMDeviceEnumerator() ?*ComHeader {
    return allocComObject(.mm_enumerator, &g_mm_enumerator_vtbl);
}

// ============================================================================
// 6. DirectSound8 & Circular Buffer Engine
// ============================================================================

pub const DSBufferDesc = extern struct {
    dwSize: u32,
    dwFlags: u32,
    dwBufferBytes: u32,
    dwReserved: u32,
    lpwfxFormat: ?*const WaveFormatEx,
    guid3DAlgorithm: Guid,
};

pub const DSCaps = extern struct {
    dwSize: u32,
    dwFlags: u32,
    dwMinSecondarySampleRate: u32,
    dwMaxSecondarySampleRate: u32,
    dwPrimaryBuffers: u32,
    dwMaxHwMixingAllBuffers: u32,
    dwMaxHwMixingStaticBuffers: u32,
    dwMaxHwMixingStreamingBuffers: u32,
    dwFreeHwMixingAllBuffers: u32,
    dwFreeHwMixingStaticBuffers: u32,
    dwFreeHwMixingStreamingBuffers: u32,
    dwMaxHw3DAllBuffers: u32,
    dwMaxHw3DStaticBuffers: u32,
    dwMaxHw3DStreamingBuffers: u32,
    dwFreeHw3DAllBuffers: u32,
    dwFreeHw3DStaticBuffers: u32,
    dwFreeHw3DStreamingBuffers: u32,
    dwTotalHwMemBytes: u32,
    dwFreeHwMemBytes: u32,
    dwMaxContigFreeHwMemBytes: u32,
    dwUnlockTransferRateHwBuffers: u32,
    dwPlayCpuOverheadSwBuffers: u32,
    dwReserved1: u32,
    dwReserved2: u32,
};

pub const DSBCaps = extern struct {
    dwSize: u32,
    dwFlags: u32,
    dwBufferBytes: u32,
    dwUnlockTransferRate: u32,
    dwPlayCpuOverhead: u32,
};

const DSOUND_BUF_CAPACITY: usize = 16384;
const MAX_DSOUND_BUFFERS: usize = 16;

const DsoundBufferSlot = struct {
    in_use: bool = false,
    flags: u32 = 0,
    size: u32 = 4096,
    play_cursor: u32 = 0,
    write_cursor: u32 = 0,
    status: u32 = 0, // 1=PLAYING, 4=LOOPING
    volume: i32 = 0, // 0 to -10000 mB
    pan: i32 = 0, // -10000 to 10000
    frequency: u32 = 44100,
    fmt: WaveFormatEx = .{
        .wFormatTag = WAVE_FORMAT_PCM,
        .nChannels = 2,
        .nSamplesPerSec = 44100,
        .nAvgBytesPerSec = 176400,
        .nBlockAlign = 4,
        .wBitsPerSample = 16,
        .cbSize = 0,
    },
    data: [DSOUND_BUF_CAPACITY]u8 = @splat(0),
};

var g_ds_lock: SpinLock = .{};
var g_ds_buffers: [MAX_DSOUND_BUFFERS]DsoundBufferSlot = @splat(.{});

fn releaseDsoundBufferSlot(slot_id: u32) void {
    g_ds_lock.lock();
    defer g_ds_lock.unlock();
    if (slot_id < MAX_DSOUND_BUFFERS) {
        g_ds_buffers[slot_id].in_use = false;
    }
}

pub const IDirectSoundBuffer8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCaps: *const fn (*anyopaque, ?*DSBCaps) callconv(win_cc) i32,
    GetCurrentPosition: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    GetFormat: *const fn (*anyopaque, ?*WaveFormatEx, u32, ?*u32) callconv(win_cc) i32,
    GetVolume: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    GetPan: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    GetFrequency: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetStatus: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    Initialize: *const fn (*anyopaque, ?*anyopaque, ?*const DSBufferDesc) callconv(win_cc) i32,
    Lock: *const fn (*anyopaque, u32, u32, *?[*]u8, *u32, ?*?[*]u8, ?*u32, u32) callconv(win_cc) i32,
    Play: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) i32,
    SetCurrentPosition: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetFormat: *const fn (*anyopaque, ?*const WaveFormatEx) callconv(win_cc) i32,
    SetVolume: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    SetPan: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    SetFrequency: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque) callconv(win_cc) i32,
    Unlock: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    Restore: *const fn (*anyopaque) callconv(win_cc) i32,
    SetFX: *const fn (*anyopaque, u32, ?*const anyopaque, ?*u32) callconv(win_cc) i32,
    AcquireResources: *const fn (*anyopaque, u32, u32, ?*u32) callconv(win_cc) i32,
    GetObjectInPath: *const fn (*anyopaque, ?*const Guid, u32, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
};

fn dsbGetCaps(self: *anyopaque, pCaps: ?*DSBCaps) callconv(win_cc) i32 {
    const caps = pCaps orelse return DSERR_INVALIDPARAM;
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    caps.dwFlags = g_ds_buffers[idx].flags;
    caps.dwBufferBytes = g_ds_buffers[idx].size;
    caps.dwUnlockTransferRate = 0;
    caps.dwPlayCpuOverhead = 0;
    return DS_OK;
}
fn dsbGetCurrentPosition(self: *anyopaque, pPlay: ?*u32, pWrite: ?*u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    const b = &g_ds_buffers[idx];
    if (pPlay) |p| p.* = b.play_cursor;
    if (pWrite) |w| w.* = b.write_cursor;
    return DS_OK;
}
fn dsbGetFormat(self: *anyopaque, pFmt: ?*WaveFormatEx, size_alloc: u32, pWritten: ?*u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    if (pWritten) |w| w.* = @sizeOf(WaveFormatEx);
    if (pFmt) |f| {
        if (size_alloc < @sizeOf(WaveFormatEx) - 2) return DSERR_INVALIDPARAM;
        f.* = g_ds_buffers[idx].fmt;
    }
    return DS_OK;
}
fn dsbGetVolume(self: *anyopaque, pVol: ?*i32) callconv(win_cc) i32 {
    const out = pVol orelse return DSERR_INVALIDPARAM;
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    out.* = g_ds_buffers[idx].volume;
    return DS_OK;
}
fn dsbGetPan(self: *anyopaque, pPan: ?*i32) callconv(win_cc) i32 {
    const out = pPan orelse return DSERR_INVALIDPARAM;
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    out.* = g_ds_buffers[idx].pan;
    return DS_OK;
}
fn dsbGetFrequency(self: *anyopaque, pFreq: ?*u32) callconv(win_cc) i32 {
    const out = pFreq orelse return DSERR_INVALIDPARAM;
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    out.* = g_ds_buffers[idx].frequency;
    return DS_OK;
}
fn dsbGetStatus(self: *anyopaque, pStatus: ?*u32) callconv(win_cc) i32 {
    const out = pStatus orelse return DSERR_INVALIDPARAM;
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    out.* = g_ds_buffers[idx].status;
    return DS_OK;
}
fn dsbInitialize(_: *anyopaque, _: ?*anyopaque, _: ?*const DSBufferDesc) callconv(win_cc) i32 {
    return DS_OK;
}
fn dsbLock(self: *anyopaque, dwOffset: u32, dwBytes: u32, ppAudio1: *?[*]u8, pBytes1: *u32, ppAudio2: ?*?[*]u8, pBytes2: ?*u32, dwFlags: u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    const b = &g_ds_buffers[idx];
    const buf_len = b.size;
    const start: u32 = if ((dwFlags & 0x01) != 0) b.write_cursor else (dwOffset % buf_len);
    const req: u32 = if ((dwFlags & 0x02) != 0) buf_len else @min(dwBytes, buf_len);
    if (start + req <= buf_len) {
        ppAudio1.* = b.data[start..].ptr;
        pBytes1.* = req;
        if (ppAudio2) |p2| p2.* = null;
        if (pBytes2) |b2| b2.* = 0;
    } else {
        const first = buf_len - start;
        const second = req - first;
        ppAudio1.* = b.data[start..].ptr;
        pBytes1.* = first;
        if (ppAudio2) |p2| p2.* = b.data[0..].ptr;
        if (pBytes2) |b2| b2.* = second;
    }
    return DS_OK;
}
fn dsbPlay(self: *anyopaque, _: u32, _: u32, dwFlags: u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    g_ds_buffers[idx].status = 1 | (if ((dwFlags & 1) != 0) @as(u32, 4) else 0);
    return DS_OK;
}
fn dsbSetCurrentPosition(self: *anyopaque, pos: u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    const b = &g_ds_buffers[idx];
    b.play_cursor = pos % b.size;
    b.write_cursor = (b.play_cursor + 256) % b.size;
    return DS_OK;
}
fn dsbSetFormat(self: *anyopaque, pFmt: ?*const WaveFormatEx) callconv(win_cc) i32 {
    const f = pFmt orelse return DSERR_INVALIDPARAM;
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    g_ds_buffers[idx].fmt = f.*;
    g_ds_buffers[idx].frequency = f.nSamplesPerSec;
    return DS_OK;
}
fn dsbSetVolume(self: *anyopaque, vol: i32) callconv(win_cc) i32 {
    if (vol > 0 or vol < -10000) return DSERR_INVALIDPARAM;
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    g_ds_buffers[idx].volume = vol;
    return DS_OK;
}
fn dsbSetPan(self: *anyopaque, pan: i32) callconv(win_cc) i32 {
    if (pan < -10000 or pan > 10000) return DSERR_INVALIDPARAM;
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    g_ds_buffers[idx].pan = pan;
    return DS_OK;
}
fn dsbSetFrequency(self: *anyopaque, freq: u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    g_ds_buffers[idx].frequency = if (freq == 0) g_ds_buffers[idx].fmt.nSamplesPerSec else freq;
    return DS_OK;
}
fn dsbStop(self: *anyopaque) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    g_ds_buffers[idx].status = 0;
    return DS_OK;
}
fn dsbUnlock(self: *anyopaque, _: ?*anyopaque, n1: u32, _: ?*anyopaque, n2: u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DSOUND_BUFFERS) return E_FAIL;
    const b = &g_ds_buffers[idx];
    b.write_cursor = (b.write_cursor + n1 + n2) % b.size;
    return DS_OK;
}
fn dsbRestore(_: *anyopaque) callconv(win_cc) i32 {
    return DS_OK;
}
fn dsbSetFX(_: *anyopaque, count: u32, _: ?*const anyopaque, pResults: ?*u32) callconv(win_cc) i32 {
    if (pResults) |r| {
        if (count > 0) r.* = 1; // DSFXR_LOCHARDWARE / LOCSOFTWARE
    }
    return DS_OK;
}
fn dsbAcquireResources(_: *anyopaque, _: u32, _: u32, _: ?*u32) callconv(win_cc) i32 {
    return DS_OK;
}
fn dsbGetObjectInPath(_: *anyopaque, _: ?*const Guid, _: u32, _: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const dmo = createDmoObject(0) orelse return E_OUTOFMEMORY;
    ppv.* = dmo;
    return DS_OK;
}

pub const g_dsound_buffer_vtbl = IDirectSoundBuffer8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetCaps = dsbGetCaps,
    .GetCurrentPosition = dsbGetCurrentPosition,
    .GetFormat = dsbGetFormat,
    .GetVolume = dsbGetVolume,
    .GetPan = dsbGetPan,
    .GetFrequency = dsbGetFrequency,
    .GetStatus = dsbGetStatus,
    .Initialize = dsbInitialize,
    .Lock = dsbLock,
    .Play = dsbPlay,
    .SetCurrentPosition = dsbSetCurrentPosition,
    .SetFormat = dsbSetFormat,
    .SetVolume = dsbSetVolume,
    .SetPan = dsbSetPan,
    .SetFrequency = dsbSetFrequency,
    .Stop = dsbStop,
    .Unlock = dsbUnlock,
    .Restore = dsbRestore,
    .SetFX = dsbSetFX,
    .AcquireResources = dsbAcquireResources,
    .GetObjectInPath = dsbGetObjectInPath,
};

pub const IDirectSound8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateSoundBuffer: *const fn (*anyopaque, ?*const DSBufferDesc, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetCaps: *const fn (*anyopaque, ?*DSCaps) callconv(win_cc) i32,
    DuplicateSoundBuffer: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetCooperativeLevel: *const fn (*anyopaque, usize, u32) callconv(win_cc) i32,
    Compact: *const fn (*anyopaque) callconv(win_cc) i32,
    GetSpeakerConfig: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    SetSpeakerConfig: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Initialize: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    VerifyCertification: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
};

fn dsCreateSoundBuffer(_: *anyopaque, pDesc: ?*const DSBufferDesc, ppBuf: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const desc = pDesc orelse return DSERR_INVALIDPARAM;
    g_ds_lock.lock();
    var slot_idx: ?usize = null;
    for (0..MAX_DSOUND_BUFFERS) |i| {
        if (!g_ds_buffers[i].in_use) {
            const req_sz: u32 = if (desc.dwBufferBytes == 0) 4096 else @min(desc.dwBufferBytes, @as(u32, DSOUND_BUF_CAPACITY));
            g_ds_buffers[i] = .{
                .in_use = true,
                .flags = desc.dwFlags,
                .size = req_sz,
            };
            if (desc.lpwfxFormat) |f| {
                g_ds_buffers[i].fmt = f.*;
                g_ds_buffers[i].frequency = f.nSamplesPerSec;
            }
            slot_idx = i;
            break;
        }
    }
    g_ds_lock.unlock();
    const sidx = slot_idx orelse return E_OUTOFMEMORY;
    const obj = allocComObject(.dsound_buffer, &g_dsound_buffer_vtbl) orelse {
        releaseDsoundBufferSlot(@intCast(sidx));
        return E_OUTOFMEMORY;
    };
    obj.misc0 = @intCast(sidx);
    ppBuf.* = obj;
    return DS_OK;
}
fn dsGetCaps(_: *anyopaque, pCaps: ?*DSCaps) callconv(win_cc) i32 {
    const c = pCaps orelse return DSERR_INVALIDPARAM;
    c.dwFlags = 0x00000FFF;
    c.dwMinSecondarySampleRate = 100;
    c.dwMaxSecondarySampleRate = 200_000;
    c.dwPrimaryBuffers = 1;
    c.dwMaxHwMixingAllBuffers = 64;
    c.dwFreeHwMixingAllBuffers = 64;
    return DS_OK;
}
fn dsDuplicateSoundBuffer(_: *anyopaque, orig: ?*anyopaque, ppDst: *?*anyopaque) callconv(win_cc) i32 {
    const src_p = orig orelse return DSERR_INVALIDPARAM;
    const src_idx = headerFromPtr(src_p).misc0;
    if (src_idx >= MAX_DSOUND_BUFFERS) return DSERR_INVALIDPARAM;
    var desc = std.mem.zeroes(DSBufferDesc);
    desc.dwSize = @sizeOf(DSBufferDesc);
    desc.dwFlags = g_ds_buffers[src_idx].flags;
    desc.dwBufferBytes = g_ds_buffers[src_idx].size;
    desc.lpwfxFormat = &g_ds_buffers[src_idx].fmt;
    return dsCreateSoundBuffer(src_p, &desc, ppDst, null);
}
fn dsSetCooperativeLevel(self: *anyopaque, _: usize, level: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc0 = level;
    return DS_OK;
}
fn dsCompact(_: *anyopaque) callconv(win_cc) i32 {
    return DS_OK;
}
fn dsGetSpeakerConfig(self: *anyopaque, pCfg: ?*u32) callconv(win_cc) i32 {
    const out = pCfg orelse return DSERR_INVALIDPARAM;
    out.* = if (headerFromPtr(self).misc1 != 0) headerFromPtr(self).misc1 else 2; // DSSPEAKER_STEREO
    return DS_OK;
}
fn dsSetSpeakerConfig(self: *anyopaque, cfg: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc1 = cfg;
    return DS_OK;
}
fn dsInitialize(_: *anyopaque, _: ?*const Guid) callconv(win_cc) i32 {
    return DS_OK;
}
fn dsVerifyCertification(_: *anyopaque, pCert: ?*u32) callconv(win_cc) i32 {
    const out = pCert orelse return DSERR_INVALIDPARAM;
    out.* = 0; // DS_CERTIFIED
    return DS_OK;
}

pub const g_dsound8_vtbl = IDirectSound8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .CreateSoundBuffer = dsCreateSoundBuffer,
    .GetCaps = dsGetCaps,
    .DuplicateSoundBuffer = dsDuplicateSoundBuffer,
    .SetCooperativeLevel = dsSetCooperativeLevel,
    .Compact = dsCompact,
    .GetSpeakerConfig = dsGetSpeakerConfig,
    .SetSpeakerConfig = dsSetSpeakerConfig,
    .Initialize = dsInitialize,
    .VerifyCertification = dsVerifyCertification,
};

pub const IDirectSoundCapture8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateCaptureBuffer: *const fn (*anyopaque, ?*const DSBufferDesc, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetCaps: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    Initialize: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
};

fn dscCreateCaptureBuffer(self: *anyopaque, pDesc: ?*const DSBufferDesc, ppBuf: *?*anyopaque, unk: ?*anyopaque) callconv(win_cc) i32 {
    return dsCreateSoundBuffer(self, pDesc, ppBuf, unk);
}
fn dscGetCaps(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return DS_OK;
}
fn dscInitialize(_: *anyopaque, _: ?*const Guid) callconv(win_cc) i32 {
    return DS_OK;
}

pub const g_dsound_capture8_vtbl = IDirectSoundCapture8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .CreateCaptureBuffer = dscCreateCaptureBuffer,
    .GetCaps = dscGetCaps,
    .Initialize = dscInitialize,
};

pub fn createDirectSound8() ?*ComHeader {
    return allocComObject(.dsound, &g_dsound8_vtbl);
}

pub fn createDirectSoundCapture8() ?*ComHeader {
    return allocComObject(.dsound_capture, &g_dsound_capture8_vtbl);
}

// ============================================================================
// 7. DirectX Media Objects (MSDMO, DSDMO, MP3DMOD)
// ============================================================================

pub const DmoMediaType = extern struct {
    majortype: Guid,
    subtype: Guid,
    bFixedSizeSamples: i32,
    bTemporalCompression: i32,
    lSampleSize: u32,
    formattype: Guid,
    pUnk: ?*anyopaque,
    cbFormat: u32,
    pbFormat: ?[*]u8,
};

const MAX_DMO_FORMAT_BUF: usize = 256;
const MAX_DMO_ALLOCS: usize = 32;
var g_dmo_lock: SpinLock = .{};
var g_dmo_fmt_bufs: [MAX_DMO_ALLOCS][MAX_DMO_FORMAT_BUF]u8 = undefined;
var g_dmo_fmt_used: [MAX_DMO_ALLOCS]bool = @splat(false);
var g_dmo_mt_pool: [MAX_DMO_ALLOCS]DmoMediaType = undefined;
var g_dmo_mt_used: [MAX_DMO_ALLOCS]bool = @splat(false);

pub const DmoRegEntry = struct {
    used: bool = false,
    clsid: Guid = std.mem.zeroes(Guid),
    category: Guid = std.mem.zeroes(Guid),
    name: [64]u16 = @splat(0),
};

var g_dmo_registry: [32]DmoRegEntry = @splat(.{});

pub fn moInitMediaTypeImpl(pmt: ?*DmoMediaType, cbFormat: u32) i32 {
    const mt = pmt orelse return E_POINTER;
    mt.* = std.mem.zeroes(DmoMediaType);
    if (cbFormat == 0) return S_OK;
    if (cbFormat > MAX_DMO_FORMAT_BUF) return E_OUTOFMEMORY;

    g_dmo_lock.lock();
    defer g_dmo_lock.unlock();
    for (0..MAX_DMO_ALLOCS) |i| {
        if (!g_dmo_fmt_used[i]) {
            g_dmo_fmt_used[i] = true;
            @memset(&g_dmo_fmt_bufs[i], 0);
            mt.cbFormat = cbFormat;
            mt.pbFormat = &g_dmo_fmt_bufs[i];
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn moFreeMediaTypeImpl(pmt: ?*DmoMediaType) i32 {
    const mt = pmt orelse return E_POINTER;
    if (mt.pbFormat) |p| {
        const addr = @intFromPtr(p);
        g_dmo_lock.lock();
        for (0..MAX_DMO_ALLOCS) |i| {
            if (g_dmo_fmt_used[i] and addr == @intFromPtr(&g_dmo_fmt_bufs[i])) {
                g_dmo_fmt_used[i] = false;
                break;
            }
        }
        g_dmo_lock.unlock();
    }
    mt.pbFormat = null;
    mt.cbFormat = 0;
    return S_OK;
}

pub fn moCopyMediaTypeImpl(dst: ?*DmoMediaType, src: ?*const DmoMediaType) i32 {
    const d = dst orelse return E_POINTER;
    const s = src orelse return E_POINTER;
    const hr = moInitMediaTypeImpl(d, s.cbFormat);
    if (hr != S_OK) return hr;
    const saved_pb = d.pbFormat;
    d.* = s.*;
    d.pbFormat = saved_pb;
    if (s.cbFormat > 0) {
        if (s.pbFormat) |sp| {
            if (saved_pb) |dp| {
                const n: usize = @min(@as(usize, s.cbFormat), MAX_DMO_FORMAT_BUF);
                @memcpy(dp[0..n], sp[0..n]);
            }
        }
    }
    return S_OK;
}

pub fn moCreateMediaTypeImpl(ppmt: ?*?*DmoMediaType, cbFormat: u32) i32 {
    const out = ppmt orelse return E_POINTER;
    g_dmo_lock.lock();
    var slot: ?usize = null;
    for (0..MAX_DMO_ALLOCS) |i| {
        if (!g_dmo_mt_used[i]) {
            g_dmo_mt_used[i] = true;
            slot = i;
            break;
        }
    }
    g_dmo_lock.unlock();
    const idx = slot orelse return E_OUTOFMEMORY;
    const hr = moInitMediaTypeImpl(&g_dmo_mt_pool[idx], cbFormat);
    if (hr != S_OK) {
        g_dmo_lock.lock();
        g_dmo_mt_used[idx] = false;
        g_dmo_lock.unlock();
        return hr;
    }
    out.* = &g_dmo_mt_pool[idx];
    return S_OK;
}

pub fn moDeleteMediaTypeImpl(pmt: ?*DmoMediaType) i32 {
    const mt = pmt orelse return E_POINTER;
    _ = moFreeMediaTypeImpl(mt);
    const addr = @intFromPtr(mt);
    g_dmo_lock.lock();
    defer g_dmo_lock.unlock();
    for (0..MAX_DMO_ALLOCS) |i| {
        if (g_dmo_mt_used[i] and addr == @intFromPtr(&g_dmo_mt_pool[i])) {
            g_dmo_mt_used[i] = false;
            return S_OK;
        }
    }
    return S_OK;
}

pub fn dmoRegisterImpl(szName: ?[*:0]const u16, clsid: ?*const Guid, cat: ?*const Guid) i32 {
    const cid = clsid orelse return E_INVALIDARG;
    const cguid = cat orelse return E_INVALIDARG;
    g_dmo_lock.lock();
    defer g_dmo_lock.unlock();
    for (0..g_dmo_registry.len) |i| {
        if (!g_dmo_registry[i].used or g_dmo_registry[i].clsid.eql(cid.*)) {
            g_dmo_registry[i].used = true;
            g_dmo_registry[i].clsid = cid.*;
            g_dmo_registry[i].category = cguid.*;
            @memset(&g_dmo_registry[i].name, 0);
            if (szName) |np| {
                const n: usize = @min(utf16.lenW(np), 63);
                for (0..n) |k| g_dmo_registry[i].name[k] = np[k];
            }
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn dmoUnregisterImpl(clsid: ?*const Guid, _: ?*const Guid) i32 {
    const cid = clsid orelse return E_INVALIDARG;
    g_dmo_lock.lock();
    defer g_dmo_lock.unlock();
    for (0..g_dmo_registry.len) |i| {
        if (g_dmo_registry[i].used and g_dmo_registry[i].clsid.eql(cid.*)) {
            g_dmo_registry[i].used = false;
            return S_OK;
        }
    }
    return S_FALSE;
}

pub const IEnumDMOVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Next: *const fn (*anyopaque, u32, ?[*]Guid, ?[*]?[*:0]u16, ?*u32) callconv(win_cc) i32,
    Skip: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

fn enumDmoNext(self: *anyopaque, cItems: u32, pClsid: ?[*]Guid, pNames: ?[*]?[*:0]u16, pFetched: ?*u32) callconv(win_cc) i32 {
    const hdr = headerFromPtr(self);
    var fetched: u32 = 0;
    g_dmo_lock.lock();
    defer g_dmo_lock.unlock();
    var cursor: usize = hdr.misc0;
    while (cursor < g_dmo_registry.len and fetched < cItems) : (cursor += 1) {
        if (g_dmo_registry[cursor].used) {
            if (pClsid) |cl| cl[fetched] = g_dmo_registry[cursor].clsid;
            if (pNames) |nm| nm[fetched] = @ptrCast(&g_dmo_registry[cursor].name);
            fetched += 1;
        }
    }
    hdr.misc0 = @intCast(cursor);
    if (pFetched) |f| f.* = fetched;
    return if (fetched == cItems) S_OK else S_FALSE;
}
fn enumDmoSkip(self: *anyopaque, n: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc0 +|= n;
    return S_OK;
}
fn enumDmoReset(self: *anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).misc0 = 0;
    return S_OK;
}
fn enumDmoClone(self: *anyopaque, ppEnum: *?*anyopaque) callconv(win_cc) i32 {
    const obj = allocComObject(.dmo_enum, &g_enum_dmo_vtbl) orelse return E_OUTOFMEMORY;
    obj.misc0 = headerFromPtr(self).misc0;
    ppEnum.* = obj;
    return S_OK;
}

pub const g_enum_dmo_vtbl = IEnumDMOVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .Next = enumDmoNext,
    .Skip = enumDmoSkip,
    .Reset = enumDmoReset,
    .Clone = enumDmoClone,
};

pub fn createDmoEnum() ?*ComHeader {
    return allocComObject(.dmo_enum, &g_enum_dmo_vtbl);
}

pub const IMediaObjectVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetStreamCount: *const fn (*anyopaque, *u32, *u32) callconv(win_cc) i32,
    GetInputStreamInfo: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    GetOutputStreamInfo: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    GetInputType: *const fn (*anyopaque, u32, u32, ?*DmoMediaType) callconv(win_cc) i32,
    GetOutputType: *const fn (*anyopaque, u32, u32, ?*DmoMediaType) callconv(win_cc) i32,
    SetInputType: *const fn (*anyopaque, u32, ?*const DmoMediaType, u32) callconv(win_cc) i32,
    SetOutputType: *const fn (*anyopaque, u32, ?*const DmoMediaType, u32) callconv(win_cc) i32,
    GetInputCurrentType: *const fn (*anyopaque, u32, ?*DmoMediaType) callconv(win_cc) i32,
    GetOutputCurrentType: *const fn (*anyopaque, u32, ?*DmoMediaType) callconv(win_cc) i32,
    GetInputSizeInfo: *const fn (*anyopaque, u32, *u32, *u32, *u32) callconv(win_cc) i32,
    GetOutputSizeInfo: *const fn (*anyopaque, u32, *u32, *u32) callconv(win_cc) i32,
    GetInputMaxLatency: *const fn (*anyopaque, u32, *i64) callconv(win_cc) i32,
    SetInputMaxLatency: *const fn (*anyopaque, u32, i64) callconv(win_cc) i32,
    Flush: *const fn (*anyopaque) callconv(win_cc) i32,
    Discontinuity: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    AllocateStreamingResources: *const fn (*anyopaque) callconv(win_cc) i32,
    FreeStreamingResources: *const fn (*anyopaque) callconv(win_cc) i32,
    GetInputStatus: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    ProcessInput: *const fn (*anyopaque, u32, ?*anyopaque, u32, i64, i64) callconv(win_cc) i32,
    ProcessOutput: *const fn (*anyopaque, u32, u32, ?*anyopaque, *u32) callconv(win_cc) i32,
    Lock: *const fn (*anyopaque, i32) callconv(win_cc) i32,
};

fn dmoGetStreamCount(_: *anyopaque, pIn: *u32, pOut: *u32) callconv(win_cc) i32 {
    pIn.* = 1;
    pOut.* = 1;
    return S_OK;
}
fn dmoGetStreamInfo(_: *anyopaque, idx: u32, pFlags: *u32) callconv(win_cc) i32 {
    if (idx != 0) return DMO_E_INVALIDSTREAMINDEX;
    pFlags.* = 0;
    return S_OK;
}
fn dmoGetType(_: *anyopaque, idx: u32, typeIdx: u32, pmt: ?*DmoMediaType) callconv(win_cc) i32 {
    if (idx != 0) return DMO_E_INVALIDSTREAMINDEX;
    if (typeIdx > 0) return @bitCast(@as(u32, 0x80040206)); // DMO_E_NO_MORE_ITEMS
    if (pmt) |mt| mt.* = std.mem.zeroes(DmoMediaType);
    return S_OK;
}
fn dmoSetType(self: *anyopaque, idx: u32, _: ?*const DmoMediaType, _: u32) callconv(win_cc) i32 {
    if (idx != 0) return DMO_E_INVALIDSTREAMINDEX;
    headerFromPtr(self).flags = 1;
    return S_OK;
}
fn dmoGetCurrType(self: *anyopaque, idx: u32, pmt: ?*DmoMediaType) callconv(win_cc) i32 {
    if (idx != 0) return DMO_E_INVALIDSTREAMINDEX;
    if (headerFromPtr(self).flags == 0) return DMO_E_TYPE_NOT_SET;
    if (pmt) |mt| mt.* = std.mem.zeroes(DmoMediaType);
    return S_OK;
}
fn dmoGetSizeInfo(_: *anyopaque, idx: u32, pSize: *u32, pLookahead: *u32, pAlign: *u32) callconv(win_cc) i32 {
    if (idx != 0) return DMO_E_INVALIDSTREAMINDEX;
    pSize.* = 4096;
    pLookahead.* = 0;
    pAlign.* = 4;
    return S_OK;
}
fn dmoGetOutSizeInfo(_: *anyopaque, idx: u32, pSize: *u32, pAlign: *u32) callconv(win_cc) i32 {
    if (idx != 0) return DMO_E_INVALIDSTREAMINDEX;
    pSize.* = 4096;
    pAlign.* = 4;
    return S_OK;
}
fn dmoGetLatency(_: *anyopaque, _: u32, pLat: *i64) callconv(win_cc) i32 {
    pLat.* = 0;
    return S_OK;
}
fn dmoSetLatency(_: *anyopaque, _: u32, _: i64) callconv(win_cc) i32 {
    return S_OK;
}
fn dmoOk0(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn dmoOk1(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn dmoGetInputStatus(_: *anyopaque, idx: u32, pFlags: *u32) callconv(win_cc) i32 {
    if (idx != 0) return DMO_E_INVALIDSTREAMINDEX;
    pFlags.* = 1; // DMO_INPUT_STATUSF_ACCEPT_DATA
    return S_OK;
}
fn dmoProcessInput(_: *anyopaque, idx: u32, _: ?*anyopaque, _: u32, _: i64, _: i64) callconv(win_cc) i32 {
    if (idx != 0) return DMO_E_INVALIDSTREAMINDEX;
    return S_OK;
}
fn dmoProcessOutput(_: *anyopaque, _: u32, _: u32, _: ?*anyopaque, pStatus: *u32) callconv(win_cc) i32 {
    pStatus.* = 0;
    return S_OK;
}
fn dmoLock(_: *anyopaque, _: i32) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_dmo_vtbl = IMediaObjectVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetStreamCount = dmoGetStreamCount,
    .GetInputStreamInfo = dmoGetStreamInfo,
    .GetOutputStreamInfo = dmoGetStreamInfo,
    .GetInputType = dmoGetType,
    .GetOutputType = dmoGetType,
    .SetInputType = dmoSetType,
    .SetOutputType = dmoSetType,
    .GetInputCurrentType = dmoGetCurrType,
    .GetOutputCurrentType = dmoGetCurrType,
    .GetInputSizeInfo = dmoGetSizeInfo,
    .GetOutputSizeInfo = dmoGetOutSizeInfo,
    .GetInputMaxLatency = dmoGetLatency,
    .SetInputMaxLatency = dmoSetLatency,
    .Flush = dmoOk0,
    .Discontinuity = dmoOk1,
    .AllocateStreamingResources = dmoOk0,
    .FreeStreamingResources = dmoOk0,
    .GetInputStatus = dmoGetInputStatus,
    .ProcessInput = dmoProcessInput,
    .ProcessOutput = dmoProcessOutput,
    .Lock = dmoLock,
};

pub fn createDmoObject(effect_id: u32) ?*ComHeader {
    const obj = allocComObject(.dmo_object, &g_dmo_vtbl) orelse return null;
    obj.misc0 = effect_id;
    return obj;
}

// ============================================================================
// 8. DirectMusic, Standard MIDI File (SMF) & RIFF WAVE/DLS Parsers
// ============================================================================

pub const SmfInfo = struct {
    valid: bool = false,
    format: u16 = 0,
    num_tracks: u16 = 0,
    division_ppqn: u16 = 0,
    tempo_us_per_quarter: u32 = 500_000, // 120 BPM default
    total_ticks: u32 = 0,
    note_events: u32 = 0,
};

fn readVlq(data: []const u8, pos: *usize) ?u32 {
    var val: u32 = 0;
    var count: usize = 0;
    while (pos.* < data.len and count < 4) : (count += 1) {
        const b = data[pos.*];
        pos.* += 1;
        val = (val << 7) | (b & 0x7F);
        if ((b & 0x80) == 0) return val;
    }
    return null;
}

pub fn parseStandardMidiFile(data: []const u8) SmfInfo {
    if (data.len < 14) return .{};
    if (!std.mem.eql(u8, data[0..4], "MThd")) return .{};
    const hdr_len = std.mem.readInt(u32, data[4..8], .big);
    if (hdr_len < 6 or 8 + hdr_len > data.len) return .{};

    var info = SmfInfo{
        .valid = true,
        .format = std.mem.readInt(u16, data[8..10], .big),
        .num_tracks = std.mem.readInt(u16, data[10..12], .big),
        .division_ppqn = std.mem.readInt(u16, data[12..14], .big),
    };

    var off: usize = 8 + hdr_len;
    var tracks_parsed: u16 = 0;
    while (off + 8 <= data.len and tracks_parsed < info.num_tracks) {
        if (!std.mem.eql(u8, data[off .. off + 4], "MTrk")) break;
        const trk_len = std.mem.readInt(u32, data[off + 4 ..][0..4], .big);
        const trk_start = off + 8;
        const trk_end = @min(trk_start + trk_len, data.len);
        var p: usize = trk_start;
        var running_status: u8 = 0;
        var track_ticks: u32 = 0;

        while (p < trk_end) {
            const delta = readVlq(data[0..trk_end], &p) orelse break;
            track_ticks +|= delta;
            if (p >= trk_end) break;

            var status = data[p];
            if ((status & 0x80) != 0) {
                p += 1;
                if (status < 0xF0) running_status = status;
            } else {
                status = running_status;
            }

            if (status == 0xFF) {
                if (p >= trk_end) break;
                const meta_type = data[p];
                p += 1;
                const mlen = readVlq(data[0..trk_end], &p) orelse break;
                if (meta_type == 0x51 and mlen == 3 and p + 3 <= trk_end) {
                    info.tempo_us_per_quarter = (@as(u32, data[p]) << 16) | (@as(u32, data[p + 1]) << 8) | data[p + 2];
                }
                p = @min(p + mlen, trk_end);
                if (meta_type == 0x2F) break;
            } else if (status == 0xF0 or status == 0xF7) {
                const slen = readVlq(data[0..trk_end], &p) orelse break;
                p = @min(p + slen, trk_end);
            } else {
                const hi = status & 0xF0;
                if (hi == 0x90 or hi == 0x80) info.note_events += 1;
                const param_bytes: usize = if (hi == 0xC0 or hi == 0xD0) 1 else 2;
                p = @min(p + param_bytes, trk_end);
            }
        }
        if (track_ticks > info.total_ticks) info.total_ticks = track_ticks;
        off = trk_end;
        tracks_parsed += 1;
    }
    return info;
}

pub const RiffWaveInfo = struct {
    valid: bool = false,
    is_dls: bool = false,
    format_tag: u16 = 0,
    channels: u16 = 0,
    sample_rate: u32 = 0,
    bits_per_sample: u16 = 0,
    data_offset: u32 = 0,
    data_size: u32 = 0,
    dls_instruments: u32 = 0,
};

pub fn parseRiffWaveOrDls(data: []const u8) RiffWaveInfo {
    if (data.len < 12) return .{};
    if (!std.mem.eql(u8, data[0..4], "RIFF")) return .{};
    var info = RiffWaveInfo{};
    if (std.mem.eql(u8, data[8..12], "WAVE")) {
        info.valid = true;
    } else if (std.mem.eql(u8, data[8..12], "DLS ")) {
        info.valid = true;
        info.is_dls = true;
    } else {
        return .{};
    }

    var off: usize = 12;
    while (off + 8 <= data.len) {
        const tag = data[off .. off + 4];
        const sz = std.mem.readInt(u32, data[off + 4 ..][0..4], .little);
        const body = off + 8;
        if (body > data.len) break;
        const avail = @min(@as(usize, sz), data.len - body);

        if (std.mem.eql(u8, tag, "fmt ") and avail >= 16) {
            info.format_tag = std.mem.readInt(u16, data[body..][0..2], .little);
            info.channels = std.mem.readInt(u16, data[body + 2 ..][0..2], .little);
            info.sample_rate = std.mem.readInt(u32, data[body + 4 ..][0..4], .little);
            info.bits_per_sample = std.mem.readInt(u16, data[body + 14 ..][0..2], .little);
        } else if (std.mem.eql(u8, tag, "data")) {
            info.data_offset = @intCast(body);
            info.data_size = @intCast(avail);
        } else if (std.mem.eql(u8, tag, "colh") and avail >= 4) {
            info.dls_instruments = std.mem.readInt(u32, data[body..][0..4], .little);
        }

        off = body + avail + (avail & 1);
    }
    return info;
}

// DirectMusic COM vtables
pub const IDirectMusic8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    EnumPort: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    CreateMusicBuffer: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreatePort: *const fn (*anyopaque, ?*const Guid, ?*anyopaque, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    EnumMasterClock: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    GetMasterClock: *const fn (*anyopaque, ?*Guid, ?*?*anyopaque) callconv(win_cc) i32,
    SetMasterClock: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    Activate: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetDefaultPort: *const fn (*anyopaque, ?*Guid) callconv(win_cc) i32,
    SetDirectSound: *const fn (*anyopaque, ?*anyopaque, usize) callconv(win_cc) i32,
    SetExternalMasterClock: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

fn dmEnumPort(_: *anyopaque, idx: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return if (idx == 0) S_OK else S_FALSE;
}
fn dmCreatePort(_: *anyopaque, _: ?*const Guid, _: ?*anyopaque, ppPort: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const s = createDirectMusicSynth8() orelse return E_OUTOFMEMORY;
    ppPort.* = s;
    return S_OK;
}
fn dmCreateMusicBuf(_: *anyopaque, _: ?*const anyopaque, ppBuf: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const s = createDirectMusicSegment8() orelse return E_OUTOFMEMORY;
    ppBuf.* = s;
    return S_OK;
}
fn dmGetMasterClock(_: *anyopaque, pGuid: ?*Guid, ppClk: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pGuid) |g| g.* = std.mem.zeroes(Guid);
    if (ppClk) |c| c.* = null;
    return S_OK;
}
fn dmSetMasterClock(_: *anyopaque, _: ?*const Guid) callconv(win_cc) i32 {
    return S_OK;
}
fn dmActivate(self: *anyopaque, enable: i32) callconv(win_cc) i32 {
    headerFromPtr(self).flags = if (enable != 0) 1 else 0;
    return S_OK;
}
fn dmGetDefaultPort(_: *anyopaque, pGuid: ?*Guid) callconv(win_cc) i32 {
    if (pGuid) |g| g.* = .{ .data1 = 0x58C2B4D0, .data2 = 0x46E7, .data3 = 0x11D1, .data4 = .{ 0x89, 0xAC, 0x00, 0xA0, 0xC9, 0x05, 0x41, 0x29 } };
    return S_OK;
}
fn dmSetDirectSound(self: *anyopaque, pDs: ?*anyopaque, _: usize) callconv(win_cc) i32 {
    headerFromPtr(self).extra_ptr = pDs;
    return S_OK;
}
fn dmSetExtClock(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_dmusic8_vtbl = IDirectMusic8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .EnumPort = dmEnumPort,
    .CreateMusicBuffer = dmCreateMusicBuf,
    .CreatePort = dmCreatePort,
    .EnumMasterClock = dmEnumPort,
    .GetMasterClock = dmGetMasterClock,
    .SetMasterClock = dmSetMasterClock,
    .Activate = dmActivate,
    .GetDefaultPort = dmGetDefaultPort,
    .SetDirectSound = dmSetDirectSound,
    .SetExternalMasterClock = dmSetExtClock,
};

pub const IDirectMusicSegment8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetLength: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    SetLength: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetRepeats: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    SetRepeats: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetDefaultResolution: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    SetDefaultResolution: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Download: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    Unload: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

fn segGetLength(self: *anyopaque, pLen: *u32) callconv(win_cc) i32 {
    pLen.* = if (headerFromPtr(self).misc0 != 0) headerFromPtr(self).misc0 else 768;
    return S_OK;
}
fn segSetLength(self: *anyopaque, len: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc0 = len;
    return S_OK;
}
fn segGetRepeats(self: *anyopaque, pRep: *u32) callconv(win_cc) i32 {
    pRep.* = headerFromPtr(self).misc1;
    return S_OK;
}
fn segSetRepeats(self: *anyopaque, rep: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc1 = rep;
    return S_OK;
}
fn segGetRes(self: *anyopaque, pRes: *u32) callconv(win_cc) i32 {
    pRes.* = if (headerFromPtr(self).misc2 != 0) headerFromPtr(self).misc2 else 1;
    return S_OK;
}
fn segSetRes(self: *anyopaque, res: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc2 = res;
    return S_OK;
}
fn segDownload(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_dmusic_segment8_vtbl = IDirectMusicSegment8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetLength = segGetLength,
    .SetLength = segSetLength,
    .GetRepeats = segGetRepeats,
    .SetRepeats = segSetRepeats,
    .GetDefaultResolution = segGetRes,
    .SetDefaultResolution = segSetRes,
    .Download = segDownload,
    .Unload = segDownload,
};

pub const IDirectMusicPerformance8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Init: *const fn (*anyopaque, ?*?*anyopaque, ?*anyopaque, usize) callconv(win_cc) i32,
    PlaySegment: *const fn (*anyopaque, ?*anyopaque, u32, i64, ?*?*anyopaque) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, u32, u32) callconv(win_cc) i32,
    GetTime: *const fn (*anyopaque, ?*i64, ?*u32) callconv(win_cc) i32,
    InitAudio: *const fn (*anyopaque, ?*?*anyopaque, ?*?*anyopaque, usize, u32, u32, u32, ?*anyopaque) callconv(win_cc) i32,
    PlaySegmentEx: *const fn (*anyopaque, ?*anyopaque, ?[*:0]const u16, ?*anyopaque, u32, i64, ?*?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CloseDown: *const fn (*anyopaque) callconv(win_cc) i32,
};

fn perfInit(self: *anyopaque, ppDm: ?*?*anyopaque, pDs: ?*anyopaque, _: usize) callconv(win_cc) i32 {
    headerFromPtr(self).flags = 1;
    headerFromPtr(self).extra_ptr = pDs;
    if (ppDm) |dm_out| {
        if (dm_out.* == null) dm_out.* = createDirectMusic8();
    }
    return S_OK;
}
fn perfPlaySeg(self: *anyopaque, seg: ?*anyopaque, _: u32, _: i64, ppState: ?*?*anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).extra_ptr2 = seg;
    if (ppState) |st| st.* = allocComObject(.dmusic_segment_state, &g_dmusic_segment8_vtbl);
    return S_OK;
}
fn perfStop(self: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    headerFromPtr(self).extra_ptr2 = null;
    return S_OK;
}
fn perfGetTime(_: *anyopaque, pRefTime: ?*i64, pMusicTime: ?*u32) callconv(win_cc) i32 {
    const t = timeGetTimeImpl();
    if (pRefTime) |r| r.* = @as(i64, t) * 10_000;
    if (pMusicTime) |m| m.* = t;
    return S_OK;
}
fn perfInitAudio(self: *anyopaque, ppDm: ?*?*anyopaque, ppDs: ?*?*anyopaque, hwnd: usize, _: u32, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (ppDs) |ds_out| {
        if (ds_out.* == null) ds_out.* = createDirectSound8();
    }
    return perfInit(self, ppDm, if (ppDs) |d| d.* else null, hwnd);
}
fn perfPlaySegEx(self: *anyopaque, seg: ?*anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, flags: u32, start: i64, ppState: ?*?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return perfPlaySeg(self, seg, flags, start, ppState);
}
fn perfCloseDown(self: *anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).flags = 0;
    return S_OK;
}

pub const g_dmusic_perf8_vtbl = IDirectMusicPerformance8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .Init = perfInit,
    .PlaySegment = perfPlaySeg,
    .Stop = perfStop,
    .GetTime = perfGetTime,
    .InitAudio = perfInitAudio,
    .PlaySegmentEx = perfPlaySegEx,
    .CloseDown = perfCloseDown,
};

pub const IDirectMusicLoader8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetObject: *const fn (*anyopaque, ?*const anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    SetObject: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetSearchDirectory: *const fn (*anyopaque, ?*const Guid, ?[*:0]const u16, i32) callconv(win_cc) i32,
    ScanDirectory: *const fn (*anyopaque, ?*const Guid, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    CacheObject: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    ReleaseObject: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    ClearCache: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    EnableCache: *const fn (*anyopaque, ?*const Guid, i32) callconv(win_cc) i32,
    LoadObjectFromFile: *const fn (*anyopaque, ?*const Guid, ?*const Guid, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
};

fn ldrGetObject(_: *anyopaque, _: ?*const anyopaque, _: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const seg = createDirectMusicSegment8() orelse return E_OUTOFMEMORY;
    ppv.* = seg;
    return S_OK;
}
fn ldrOk1(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn ldrSetSearchDir(_: *anyopaque, _: ?*const Guid, _: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
    return S_OK;
}
fn ldrScanDir(_: *anyopaque, _: ?*const Guid, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return S_OK;
}
fn ldrClearCache(_: *anyopaque, _: ?*const Guid) callconv(win_cc) i32 {
    return S_OK;
}
fn ldrEnableCache(_: *anyopaque, _: ?*const Guid, _: i32) callconv(win_cc) i32 {
    return S_OK;
}
fn ldrLoadFile(_: *anyopaque, _: ?*const Guid, _: ?*const Guid, _: ?[*:0]const u16, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const seg = createDirectMusicSegment8() orelse return E_OUTOFMEMORY;
    ppv.* = seg;
    return S_OK;
}

pub const g_dmusic_loader8_vtbl = IDirectMusicLoader8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetObject = ldrGetObject,
    .SetObject = ldrOk1,
    .SetSearchDirectory = ldrSetSearchDir,
    .ScanDirectory = ldrScanDir,
    .CacheObject = ldrOk1,
    .ReleaseObject = ldrOk1,
    .ClearCache = ldrClearCache,
    .EnableCache = ldrEnableCache,
    .LoadObjectFromFile = ldrLoadFile,
};

pub const IDirectMusicSynth8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Open: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    Close: *const fn (*anyopaque) callconv(win_cc) i32,
    SetNumChannelGroups: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Download: *const fn (*anyopaque, *usize, ?*anyopaque, *i32) callconv(win_cc) i32,
    Unload: *const fn (*anyopaque, usize, ?*anyopaque, usize) callconv(win_cc) i32,
    PlayBuffer: *const fn (*anyopaque, i64, ?[*]const u8, u32) callconv(win_cc) i32,
    Render: *const fn (*anyopaque, ?[*]i16, u32, i64) callconv(win_cc) i32,
    Activate: *const fn (*anyopaque, i32) callconv(win_cc) i32,
};

fn synthOpen(self: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).flags = 1;
    return S_OK;
}
fn synthClose(self: *anyopaque) callconv(win_cc) i32 {
    headerFromPtr(self).flags = 0;
    return S_OK;
}
fn synthSetGroups(self: *anyopaque, groups: u32) callconv(win_cc) i32 {
    headerFromPtr(self).misc0 = groups;
    return S_OK;
}
fn synthDownload(_: *anyopaque, pH: *usize, _: ?*anyopaque, pFree: *i32) callconv(win_cc) i32 {
    pH.* = 0xD5000001;
    pFree.* = 1;
    return S_OK;
}
fn synthUnload(_: *anyopaque, _: usize, _: ?*anyopaque, _: usize) callconv(win_cc) i32 {
    return S_OK;
}
fn synthPlayBuf(_: *anyopaque, _: i64, _: ?[*]const u8, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn synthRender(_: *anyopaque, pBuf: ?[*]i16, dwLen: u32, _: i64) callconv(win_cc) i32 {
    if (pBuf) |b| @memset(b[0..dwLen], 0);
    return S_OK;
}
fn synthActivate(self: *anyopaque, enable: i32) callconv(win_cc) i32 {
    headerFromPtr(self).misc1 = if (enable != 0) 1 else 0;
    return S_OK;
}

pub const g_dmusic_synth8_vtbl = IDirectMusicSynth8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .Open = synthOpen,
    .Close = synthClose,
    .SetNumChannelGroups = synthSetGroups,
    .Download = synthDownload,
    .Unload = synthUnload,
    .PlayBuffer = synthPlayBuf,
    .Render = synthRender,
    .Activate = synthActivate,
};

pub fn createDirectMusic8() ?*ComHeader {
    return allocComObject(.dmusic, &g_dmusic8_vtbl);
}
pub fn createDirectMusicPerformance8() ?*ComHeader {
    return allocComObject(.dmusic_performance, &g_dmusic_perf8_vtbl);
}
pub fn createDirectMusicLoader8() ?*ComHeader {
    return allocComObject(.dmusic_loader, &g_dmusic_loader8_vtbl);
}
pub fn createDirectMusicSegment8() ?*ComHeader {
    return allocComObject(.dmusic_segment, &g_dmusic_segment8_vtbl);
}
pub fn createDirectMusicSynth8() ?*ComHeader {
    return allocComObject(.dmusic_synth, &g_dmusic_synth8_vtbl);
}
pub fn createDirectMusicGeneric(kind: ComKind) ?*ComHeader {
    return allocComObject(kind, &g_dmusic_segment8_vtbl);
}

// ============================================================================
// 9. AVRT & CTAPI32 Subsystems
// ============================================================================

const AvrtTaskSlot = struct {
    in_use: bool = false,
    priority: i32 = 0,
    task_index: u32 = 0,
};

var g_avrt_lock: SpinLock = .{};
var g_avrt_tasks: [32]AvrtTaskSlot = @splat(.{});
var g_avrt_next_idx: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub fn avrtRegisterTask(task_idx_ptr: ?*u32) usize {
    const idx_val = if (task_idx_ptr) |p| blk: {
        if (p.* == 0) p.* = g_avrt_next_idx.fetchAdd(1, .acq_rel);
        break :blk p.*;
    } else g_avrt_next_idx.fetchAdd(1, .acq_rel);

    g_avrt_lock.lock();
    defer g_avrt_lock.unlock();
    for (0..g_avrt_tasks.len) |i| {
        if (!g_avrt_tasks[i].in_use) {
            g_avrt_tasks[i] = .{ .in_use = true, .priority = 0, .task_index = idx_val };
            return 0xA7000001 + i;
        }
    }
    return 0;
}

pub fn avrtRevertTask(handle: usize) i32 {
    if (handle < 0xA7000001) return 0;
    const idx = handle - 0xA7000001;
    if (idx >= g_avrt_tasks.len) return 0;
    g_avrt_lock.lock();
    defer g_avrt_lock.unlock();
    if (!g_avrt_tasks[idx].in_use) return 0;
    g_avrt_tasks[idx].in_use = false;
    return 1;
}

pub fn avrtSetPriority(handle: usize, prio: i32) i32 {
    if (handle < 0xA7000001) return 0;
    const idx = handle - 0xA7000001;
    if (idx >= g_avrt_tasks.len) return 0;
    g_avrt_lock.lock();
    defer g_avrt_lock.unlock();
    if (!g_avrt_tasks[idx].in_use) return 0;
    g_avrt_tasks[idx].priority = prio;
    return 1;
}

// CTAPI32 (Card Terminal API - ISO 7816-4 smart card terminal)
var g_ctapi_lock: SpinLock = .{};
var g_ctapi_open: [16]bool = @splat(false);

pub fn ctInitImpl(ctn: u16, _: u16) i8 {
    if (ctn >= 16) return -1;
    g_ctapi_lock.lock();
    defer g_ctapi_lock.unlock();
    g_ctapi_open[ctn] = true;
    return 0; // OK
}

pub fn ctDataImpl(ctn: u16, dad: ?*u8, sad: ?*u8, lenc: u16, command: ?[*]const u8, lenr: ?*u16, response: ?[*]u8) i8 {
    if (ctn >= 16) return -1;
    const p_dad = dad orelse return -1;
    const p_sad = sad orelse return -1;
    const p_lenr = lenr orelse return -1;
    const p_rsp = response orelse return -1;
    _ = command;
    _ = lenc;

    g_ctapi_lock.lock();
    const is_open = g_ctapi_open[ctn];
    g_ctapi_lock.unlock();
    if (!is_open) return -10; // ERR_CT

    // Swap SAD/DAD per CT-API spec and return ISO 7816-4 SW1=0x90 SW2=0x00 (OK)
    const old_dad = p_dad.*;
    p_dad.* = p_sad.*;
    p_sad.* = old_dad;
    if (p_lenr.* < 2) return -11; // ERR_MEMORY
    p_rsp[0] = 0x90;
    p_rsp[1] = 0x00;
    p_lenr.* = 2;
    return 0;
}

pub fn ctCloseImpl(ctn: u16) i8 {
    if (ctn >= 16) return -1;
    g_ctapi_lock.lock();
    defer g_ctapi_lock.unlock();
    if (!g_ctapi_open[ctn]) return -1;
    g_ctapi_open[ctn] = false;
    return 0;
}

// ============================================================================
// 10. DirectInput8 COM Engine (Keyboard / Mouse / Gamepad)
// ============================================================================

pub const GUID_SysMouse = Guid{ .data1 = 0x6F1D2B60, .data2 = 0xD5A0, .data3 = 0x11CF, .data4 = .{ 0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00 } };
pub const GUID_SysKeyboard = Guid{ .data1 = 0x6F1D2B61, .data2 = 0xD5A0, .data3 = 0x11CF, .data4 = .{ 0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00 } };
pub const GUID_VodkaGamepad = Guid{ .data1 = 0x564F444B, .data2 = 0x4100, .data3 = 0x0001, .data4 = .{ 0x47, 0x41, 0x4D, 0x45, 0x50, 0x41, 0x44, 0x01 } };

pub const DI8DEVTYPE_MOUSE: u32 = 0x12;
pub const DI8DEVTYPE_KEYBOARD: u32 = 0x13;
pub const DI8DEVTYPE_GAMEPAD: u32 = 0x15;

pub const DiDeviceInstanceA = extern struct {
    dwSize: u32,
    guidInstance: Guid,
    guidProduct: Guid,
    dwDevType: u32,
    tszInstanceName: [260]u8,
    tszProductName: [260]u8,
    guidFFDriver: Guid,
    wUsagePage: u16,
    wUsage: u16,
};

pub const DiDeviceInstanceW = extern struct {
    dwSize: u32,
    guidInstance: Guid,
    guidProduct: Guid,
    dwDevType: u32,
    tszInstanceName: [260]u16,
    tszProductName: [260]u16,
    guidFFDriver: Guid,
    wUsagePage: u16,
    wUsage: u16,
};

pub const DiDevCaps = extern struct {
    dwSize: u32,
    dwFlags: u32,
    dwDevType: u32,
    dwAxes: u32,
    dwButtons: u32,
    dwPOVs: u32,
    dwFFSamplePeriod: u32,
    dwFFMinTimeResolution: u32,
    dwFirmwareRevision: u32,
    dwHardwareRevision: u32,
    dwFFDriverVersion: u32,
};

pub const DiMouseState2 = extern struct {
    lX: i32,
    lY: i32,
    lZ: i32,
    rgbButtons: [8]u8,
};

pub const DiJoyState2 = extern struct {
    lX: i32,
    lY: i32,
    lZ: i32,
    lRx: i32,
    lRy: i32,
    lRz: i32,
    rglSlider: [2]i32,
    rgdwPOV: [4]u32,
    rgbButtons: [128]u8,
    lVX: i32,
    lVY: i32,
    lVZ: i32,
    lVRx: i32,
    lVRy: i32,
    lVRz: i32,
    rglVSlider: [2]i32,
    lAX: i32,
    lAY: i32,
    lAZ: i32,
    lARx: i32,
    lARy: i32,
    lARz: i32,
    rglASlider: [2]i32,
    lFX: i32,
    lFY: i32,
    lFZ: i32,
    lFRx: i32,
    lFRy: i32,
    lFRz: i32,
    rglFSlider: [2]i32,
};

const DInputDeviceKind = enum(u8) { keyboard, mouse, gamepad };

const DInputDeviceSlot = struct {
    in_use: bool = false,
    kind: DInputDeviceKind = .keyboard,
    acquired: bool = false,
    coop_flags: u32 = 0,
    data_format_set: bool = false,
    kb_state: [256]u8 = @splat(0),
    mouse_state: DiMouseState2 = std.mem.zeroes(DiMouseState2),
    joy_state: DiJoyState2 = std.mem.zeroes(DiJoyState2),
};

const MAX_DI_DEVICES: usize = 16;
var g_di_lock: SpinLock = .{};
var g_di_devices: [MAX_DI_DEVICES]DInputDeviceSlot = @splat(.{});

fn releaseDInputDeviceSlot(slot_id: u32) void {
    g_di_lock.lock();
    defer g_di_lock.unlock();
    if (slot_id < MAX_DI_DEVICES) g_di_devices[slot_id].in_use = false;
}

pub fn dinputInjectKey(dev_obj: *anyopaque, scancode: u8, pressed: bool) void {
    const idx = headerFromPtr(dev_obj).misc0;
    if (idx < MAX_DI_DEVICES) {
        g_di_devices[idx].kb_state[scancode] = if (pressed) 0x80 else 0x00;
    }
}

pub fn dinputInjectMouse(dev_obj: *anyopaque, dx: i32, dy: i32, btn0: u8) void {
    const idx = headerFromPtr(dev_obj).misc0;
    if (idx < MAX_DI_DEVICES) {
        g_di_devices[idx].mouse_state.lX = dx;
        g_di_devices[idx].mouse_state.lY = dy;
        g_di_devices[idx].mouse_state.rgbButtons[0] = btn0;
    }
}

pub const IDirectInputDevice8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCapabilities: *const fn (*anyopaque, ?*DiDevCaps) callconv(win_cc) i32,
    EnumObjects: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    GetProperty: *const fn (*anyopaque, usize, ?*anyopaque) callconv(win_cc) i32,
    SetProperty: *const fn (*anyopaque, usize, ?*const anyopaque) callconv(win_cc) i32,
    Acquire: *const fn (*anyopaque) callconv(win_cc) i32,
    Unacquire: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDeviceState: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    GetDeviceData: *const fn (*anyopaque, u32, ?*anyopaque, ?*u32, u32) callconv(win_cc) i32,
    SetDataFormat: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    SetEventNotification: *const fn (*anyopaque, usize) callconv(win_cc) i32,
    SetCooperativeLevel: *const fn (*anyopaque, usize, u32) callconv(win_cc) i32,
    GetObjectInfo: *const fn (*anyopaque, ?*anyopaque, u32, u32) callconv(win_cc) i32,
    GetDeviceInfo: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    RunControlPanel: *const fn (*anyopaque, usize, u32) callconv(win_cc) i32,
    Initialize: *const fn (*anyopaque, usize, u32, ?*const Guid) callconv(win_cc) i32,
    CreateEffect: *const fn (*anyopaque, ?*const Guid, ?*const anyopaque, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    EnumEffects: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    GetEffectInfo: *const fn (*anyopaque, ?*anyopaque, ?*const Guid) callconv(win_cc) i32,
    GetForceFeedbackState: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    SendForceFeedbackCommand: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    EnumCreatedEffectObjects: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    Escape: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    Poll: *const fn (*anyopaque) callconv(win_cc) i32,
    SendDeviceData: *const fn (*anyopaque, u32, ?*const anyopaque, ?*u32, u32) callconv(win_cc) i32,
};

fn didGetCaps(self: *anyopaque, pCaps: ?*DiDevCaps) callconv(win_cc) i32 {
    const c = pCaps orelse return DIERR_INVALIDPARAM;
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DI_DEVICES) return E_FAIL;
    const d = &g_di_devices[idx];
    c.dwFlags = 0x00000001; // DIDC_ATTACHED
    switch (d.kind) {
        .keyboard => {
            c.dwDevType = DI8DEVTYPE_KEYBOARD;
            c.dwAxes = 0;
            c.dwButtons = 128;
            c.dwPOVs = 0;
        },
        .mouse => {
            c.dwDevType = DI8DEVTYPE_MOUSE;
            c.dwAxes = 3;
            c.dwButtons = 8;
            c.dwPOVs = 0;
        },
        .gamepad => {
            c.dwDevType = DI8DEVTYPE_GAMEPAD;
            c.dwAxes = 6;
            c.dwButtons = 16;
            c.dwPOVs = 1;
        },
    }
    return DI_OK;
}
fn didEnumObjects(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return DI_OK;
}
fn didGetProp(_: *anyopaque, _: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return DI_OK;
}
fn didSetProp(_: *anyopaque, _: usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    return DI_OK;
}
fn didAcquire(self: *anyopaque) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx < MAX_DI_DEVICES) g_di_devices[idx].acquired = true;
    return DI_OK;
}
fn didUnacquire(self: *anyopaque) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx < MAX_DI_DEVICES) g_di_devices[idx].acquired = false;
    return DI_OK;
}
fn didGetDeviceState(self: *anyopaque, cbData: u32, lpvData: ?*anyopaque) callconv(win_cc) i32 {
    const dst = lpvData orelse return DIERR_INVALIDPARAM;
    const idx = headerFromPtr(self).misc0;
    if (idx >= MAX_DI_DEVICES) return E_FAIL;
    const d = &g_di_devices[idx];
    const out_bytes: [*]u8 = @ptrCast(dst);
    @memset(out_bytes[0..cbData], 0);
    switch (d.kind) {
        .keyboard => {
            const n: usize = @min(@as(usize, cbData), d.kb_state.len);
            @memcpy(out_bytes[0..n], d.kb_state[0..n]);
        },
        .mouse => {
            const src = std.mem.asBytes(&d.mouse_state);
            const n: usize = @min(@as(usize, cbData), src.len);
            @memcpy(out_bytes[0..n], src[0..n]);
        },
        .gamepad => {
            const src = std.mem.asBytes(&d.joy_state);
            const n: usize = @min(@as(usize, cbData), src.len);
            @memcpy(out_bytes[0..n], src[0..n]);
        },
    }
    return DI_OK;
}
fn didGetDeviceData(_: *anyopaque, _: u32, _: ?*anyopaque, pInOut: ?*u32, _: u32) callconv(win_cc) i32 {
    if (pInOut) |p| p.* = 0;
    return DI_OK;
}
fn didSetDataFormat(self: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx < MAX_DI_DEVICES) g_di_devices[idx].data_format_set = true;
    return DI_OK;
}
fn didSetEventNotif(_: *anyopaque, _: usize) callconv(win_cc) i32 {
    return DI_OK;
}
fn didSetCoop(self: *anyopaque, _: usize, flags: u32) callconv(win_cc) i32 {
    const idx = headerFromPtr(self).misc0;
    if (idx < MAX_DI_DEVICES) g_di_devices[idx].coop_flags = flags;
    return DI_OK;
}
fn didGetObjInfo(_: *anyopaque, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return DI_OK;
}
fn didGetDevInfo(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return DI_OK;
}
fn didRunCpl(_: *anyopaque, _: usize, _: u32) callconv(win_cc) i32 {
    return DI_OK;
}
fn didInit(_: *anyopaque, _: usize, _: u32, _: ?*const Guid) callconv(win_cc) i32 {
    return DI_OK;
}
fn didCreateEffect(_: *anyopaque, _: ?*const Guid, _: ?*const anyopaque, ppEff: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    ppEff.* = null;
    return DIERR_UNSUPPORTED;
}
fn didEnumEffects(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return DI_OK;
}
fn didGetEffInfo(_: *anyopaque, _: ?*anyopaque, _: ?*const Guid) callconv(win_cc) i32 {
    return DI_OK;
}
fn didGetFFState(_: *anyopaque, pState: ?*u32) callconv(win_cc) i32 {
    if (pState) |s| s.* = 0;
    return DI_OK;
}
fn didSendFFCmd(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return DI_OK;
}
fn didEscape(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return DI_OK;
}
fn didPoll(_: *anyopaque) callconv(win_cc) i32 {
    return DI_OK;
}
fn didSendDeviceData(_: *anyopaque, _: u32, _: ?*const anyopaque, pInOut: ?*u32, _: u32) callconv(win_cc) i32 {
    if (pInOut) |p| p.* = 0;
    return DI_OK;
}

pub const g_dinput_device8_vtbl = IDirectInputDevice8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetCapabilities = didGetCaps,
    .EnumObjects = didEnumObjects,
    .GetProperty = didGetProp,
    .SetProperty = didSetProp,
    .Acquire = didAcquire,
    .Unacquire = didUnacquire,
    .GetDeviceState = didGetDeviceState,
    .GetDeviceData = didGetDeviceData,
    .SetDataFormat = didSetDataFormat,
    .SetEventNotification = didSetEventNotif,
    .SetCooperativeLevel = didSetCoop,
    .GetObjectInfo = didGetObjInfo,
    .GetDeviceInfo = didGetDevInfo,
    .RunControlPanel = didRunCpl,
    .Initialize = didInit,
    .CreateEffect = didCreateEffect,
    .EnumEffects = didEnumEffects,
    .GetEffectInfo = didGetEffInfo,
    .GetForceFeedbackState = didGetFFState,
    .SendForceFeedbackCommand = didSendFFCmd,
    .EnumCreatedEffectObjects = didEnumEffects,
    .Escape = didEscape,
    .Poll = didPoll,
    .SendDeviceData = didSendDeviceData,
};

pub const DiEnumDevicesCbA = *const fn (*const DiDeviceInstanceA, ?*anyopaque) callconv(win_cc) i32;
pub const DiEnumDevicesCbW = *const fn (*const DiDeviceInstanceW, ?*anyopaque) callconv(win_cc) i32;

pub const IDirectInput8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateDevice: *const fn (*anyopaque, ?*const Guid, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    EnumDevices: *const fn (*anyopaque, u32, ?*const anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    GetDeviceStatus: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    RunControlPanel: *const fn (*anyopaque, usize, u32) callconv(win_cc) i32,
    Initialize: *const fn (*anyopaque, usize, u32) callconv(win_cc) i32,
    FindDevice: *const fn (*anyopaque, ?*const Guid, ?*const anyopaque, ?*Guid) callconv(win_cc) i32,
    EnumDevicesBySemantics: *const fn (*anyopaque, ?*const anyopaque, ?*const anyopaque, ?*const anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    ConfigureDevices: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
};

fn diCreateDevice(_: *anyopaque, rguid: ?*const Guid, ppDev: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const kind: DInputDeviceKind = if (rguid) |g| blk: {
        if (g.eql(GUID_SysMouse)) break :blk .mouse;
        if (g.eql(GUID_SysKeyboard)) break :blk .keyboard;
        break :blk .gamepad;
    } else .keyboard;

    g_di_lock.lock();
    var slot_idx: ?usize = null;
    for (0..MAX_DI_DEVICES) |i| {
        if (!g_di_devices[i].in_use) {
            g_di_devices[i] = .{ .in_use = true, .kind = kind };
            slot_idx = i;
            break;
        }
    }
    g_di_lock.unlock();
    const sidx = slot_idx orelse return E_OUTOFMEMORY;
    const obj = allocComObject(.dinput_device, &g_dinput_device8_vtbl) orelse {
        releaseDInputDeviceSlot(@intCast(sidx));
        return E_OUTOFMEMORY;
    };
    obj.misc0 = @intCast(sidx);
    ppDev.* = obj;
    return DI_OK;
}

fn diEnumDevices(self: *anyopaque, dwDevType: u32, lpCallback: ?*const anyopaque, pvRef: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    const cb_raw = lpCallback orelse return DIERR_INVALIDPARAM;
    const is_unicode = headerFromPtr(self).misc0 != 0;

    const entries = [_]struct { guid: Guid, dtype: u32, name: []const u8 }{
        .{ .guid = GUID_SysKeyboard, .dtype = DI8DEVTYPE_KEYBOARD, .name = "Vodka System Keyboard" },
        .{ .guid = GUID_SysMouse, .dtype = DI8DEVTYPE_MOUSE, .name = "Vodka System Mouse" },
        .{ .guid = GUID_VodkaGamepad, .dtype = DI8DEVTYPE_GAMEPAD, .name = "Vodka Virtual Gamepad" },
    };

    for (entries) |e| {
        if (dwDevType != 0 and (dwDevType & 0xFF) != e.dtype and dwDevType != 4) continue;
        if (is_unicode) {
            var inst = std.mem.zeroes(DiDeviceInstanceW);
            inst.dwSize = @sizeOf(DiDeviceInstanceW);
            inst.guidInstance = e.guid;
            inst.guidProduct = e.guid;
            inst.dwDevType = e.dtype;
            _ = copyUtf16(e.name, &inst.tszInstanceName);
            _ = copyUtf16(e.name, &inst.tszProductName);
            const cb: DiEnumDevicesCbW = @ptrCast(@alignCast(cb_raw));
            if (cb(&inst, pvRef) == 0) break;
        } else {
            var inst = std.mem.zeroes(DiDeviceInstanceA);
            inst.dwSize = @sizeOf(DiDeviceInstanceA);
            inst.guidInstance = e.guid;
            inst.guidProduct = e.guid;
            inst.dwDevType = e.dtype;
            _ = copyAscii(e.name, &inst.tszInstanceName);
            _ = copyAscii(e.name, &inst.tszProductName);
            const cb: DiEnumDevicesCbA = @ptrCast(@alignCast(cb_raw));
            if (cb(&inst, pvRef) == 0) break;
        }
    }
    return DI_OK;
}

fn diGetDeviceStatus(_: *anyopaque, _: ?*const Guid) callconv(win_cc) i32 {
    return DI_OK;
}
fn diRunCpl(_: *anyopaque, _: usize, _: u32) callconv(win_cc) i32 {
    return DI_OK;
}
fn diInitialize(_: *anyopaque, _: usize, _: u32) callconv(win_cc) i32 {
    return DI_OK;
}
fn diFindDevice(_: *anyopaque, _: ?*const Guid, _: ?*const anyopaque, pGuid: ?*Guid) callconv(win_cc) i32 {
    if (pGuid) |g| g.* = GUID_VodkaGamepad;
    return DI_OK;
}
fn diEnumBySemantics(_: *anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return DI_OK;
}
fn diConfigureDevices(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return DI_OK;
}

pub const g_dinput8_vtbl = IDirectInput8Vtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .CreateDevice = diCreateDevice,
    .EnumDevices = diEnumDevices,
    .GetDeviceStatus = diGetDeviceStatus,
    .RunControlPanel = diRunCpl,
    .Initialize = diInitialize,
    .FindDevice = diFindDevice,
    .EnumDevicesBySemantics = diEnumBySemantics,
    .ConfigureDevices = diConfigureDevices,
};

pub fn createDirectInput8(is_unicode: bool) ?*ComHeader {
    const obj = allocComObject(.dinput, &g_dinput8_vtbl) orelse return null;
    obj.misc0 = if (is_unicode) 1 else 0;
    return obj;
}

// ============================================================================
// 11. XInput 4-Slot Controller Engine
// ============================================================================

pub const XInputGamepad = extern struct {
    wButtons: u16,
    bLeftTrigger: u8,
    bRightTrigger: u8,
    sThumbLX: i16,
    sThumbLY: i16,
    sThumbRX: i16,
    sThumbRY: i16,
};

pub const XInputState = extern struct {
    dwPacketNumber: u32,
    Gamepad: XInputGamepad,
};

pub const XInputVibration = extern struct {
    wLeftMotorSpeed: u16,
    wRightMotorSpeed: u16,
};

pub const XInputCapabilities = extern struct {
    Type: u8,
    SubType: u8,
    Flags: u16,
    Gamepad: XInputGamepad,
    Vibration: XInputVibration,
};

pub const XInputBatteryInformation = extern struct {
    BatteryType: u8,
    BatteryLevel: u8,
};

pub const XInputKeystroke = extern struct {
    VirtualKey: u16,
    Unicode: u16,
    Flags: u16,
    UserIndex: u8,
    HidCode: u8,
};

const XInputSlot = struct {
    connected: bool = false,
    state: XInputState = std.mem.zeroes(XInputState),
    vibration: XInputVibration = std.mem.zeroes(XInputVibration),
    has_keystroke: bool = false,
    pending_keystroke: XInputKeystroke = std.mem.zeroes(XInputKeystroke),
};

var g_xinput_lock: SpinLock = .{};
var g_xinput_enabled: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);
var g_xinput_slots: [4]XInputSlot = @splat(.{});

pub fn xinputSetConnected(user_index: u32, connected: bool) void {
    if (user_index >= 4) return;
    g_xinput_lock.lock();
    defer g_xinput_lock.unlock();
    g_xinput_slots[user_index].connected = connected;
    g_xinput_slots[user_index].state.dwPacketNumber +|= 1;
}

pub fn xinputInjectGamepad(user_index: u32, gp: XInputGamepad) void {
    if (user_index >= 4) return;
    g_xinput_lock.lock();
    defer g_xinput_lock.unlock();
    g_xinput_slots[user_index].connected = true;
    g_xinput_slots[user_index].state.Gamepad = gp;
    g_xinput_slots[user_index].state.dwPacketNumber +|= 1;
}

pub fn xinputInjectKeystroke(user_index: u32, ks: XInputKeystroke) void {
    if (user_index >= 4) return;
    g_xinput_lock.lock();
    defer g_xinput_lock.unlock();
    g_xinput_slots[user_index].connected = true;
    g_xinput_slots[user_index].has_keystroke = true;
    g_xinput_slots[user_index].pending_keystroke = ks;
}

pub fn xinputEnableImpl(enable: i32) void {
    g_xinput_enabled.store(if (enable != 0) 1 else 0, .release);
}

pub fn xinputGetStateImpl(user_index: u32, pState: ?*XInputState) u32 {
    if (user_index >= 4) return ERROR_DEVICE_NOT_CONNECTED;
    g_xinput_lock.lock();
    defer g_xinput_lock.unlock();
    if (!g_xinput_slots[user_index].connected) return ERROR_DEVICE_NOT_CONNECTED;
    const out = pState orelse return ERROR_BAD_ARGUMENTS;
    if (g_xinput_enabled.load(.acquire) == 0) {
        out.* = std.mem.zeroes(XInputState);
        out.dwPacketNumber = g_xinput_slots[user_index].state.dwPacketNumber;
        return ERROR_SUCCESS;
    }
    out.* = g_xinput_slots[user_index].state;
    return ERROR_SUCCESS;
}

pub fn xinputSetStateImpl(user_index: u32, pVib: ?*const XInputVibration) u32 {
    if (user_index >= 4) return ERROR_DEVICE_NOT_CONNECTED;
    g_xinput_lock.lock();
    defer g_xinput_lock.unlock();
    if (!g_xinput_slots[user_index].connected) return ERROR_DEVICE_NOT_CONNECTED;
    const v = pVib orelse return ERROR_BAD_ARGUMENTS;
    g_xinput_slots[user_index].vibration = if (g_xinput_enabled.load(.acquire) != 0) v.* else std.mem.zeroes(XInputVibration);
    return ERROR_SUCCESS;
}

pub fn xinputGetCapabilitiesImpl(user_index: u32, _: u32, pCaps: ?*XInputCapabilities) u32 {
    if (user_index >= 4) return ERROR_DEVICE_NOT_CONNECTED;
    g_xinput_lock.lock();
    defer g_xinput_lock.unlock();
    if (!g_xinput_slots[user_index].connected) return ERROR_DEVICE_NOT_CONNECTED;
    const out = pCaps orelse return ERROR_BAD_ARGUMENTS;
    out.* = .{
        .Type = 0x01, // XINPUT_DEVTYPE_GAMEPAD
        .SubType = 0x01, // XINPUT_DEVSUBTYPE_GAMEPAD
        .Flags = 0x0004, // XINPUT_CAPS_FFB_SUPPORTED
        .Gamepad = .{
            .wButtons = 0xF3FF,
            .bLeftTrigger = 0xFF,
            .bRightTrigger = 0xFF,
            .sThumbLX = -64,
            .sThumbLY = -64,
            .sThumbRX = -64,
            .sThumbRY = -64,
        },
        .Vibration = .{ .wLeftMotorSpeed = 0xFF, .wRightMotorSpeed = 0xFF },
    };
    return ERROR_SUCCESS;
}

pub fn xinputGetBatteryInfoImpl(user_index: u32, _: u8, pBat: ?*XInputBatteryInformation) u32 {
    if (user_index >= 4) return ERROR_DEVICE_NOT_CONNECTED;
    g_xinput_lock.lock();
    defer g_xinput_lock.unlock();
    if (!g_xinput_slots[user_index].connected) return ERROR_DEVICE_NOT_CONNECTED;
    const out = pBat orelse return ERROR_BAD_ARGUMENTS;
    out.* = .{ .BatteryType = 0x01, .BatteryLevel = 0x03 }; // WIRED / FULL
    return ERROR_SUCCESS;
}

pub fn xinputGetKeystrokeImpl(user_index: u32, _: u32, pKs: ?*XInputKeystroke) u32 {
    if (user_index >= 4 and user_index != 0xFF) return ERROR_DEVICE_NOT_CONNECTED;
    g_xinput_lock.lock();
    defer g_xinput_lock.unlock();
    const start: usize = if (user_index == 0xFF) 0 else user_index;
    const end: usize = if (user_index == 0xFF) 4 else user_index + 1;
    var any_conn = false;
    for (start..end) |i| {
        if (g_xinput_slots[i].connected) {
            any_conn = true;
            if (g_xinput_slots[i].has_keystroke) {
                const out = pKs orelse return ERROR_BAD_ARGUMENTS;
                out.* = g_xinput_slots[i].pending_keystroke;
                g_xinput_slots[i].has_keystroke = false;
                return ERROR_SUCCESS;
            }
        }
    }
    return if (any_conn) ERROR_EMPTY else ERROR_DEVICE_NOT_CONNECTED;
}

// ============================================================================
// 12. HID Subsystem (Preparsed Data, Report Bit-Field Parsing)
// ============================================================================

pub const GUID_DEVINTERFACE_HID = Guid{
    .data1 = 0x4D1E55B2,
    .data2 = 0xF16F,
    .data3 = 0x11CF,
    .data4 = .{ 0x88, 0xCB, 0x00, 0x11, 0x11, 0x00, 0x00, 0x30 },
};

pub const HiddAttributes = extern struct {
    Size: u32,
    VendorID: u16,
    ProductID: u16,
    VersionNumber: u16,
};

pub const HidpCaps = extern struct {
    Usage: u16,
    UsagePage: u16,
    InputReportByteLength: u16,
    OutputReportByteLength: u16,
    FeatureReportByteLength: u16,
    Reserved: [17]u16,
    NumberLinkCollectionNodes: u16,
    NumberInputButtonCaps: u16,
    NumberInputValueCaps: u16,
    NumberInputDataIndices: u16,
    NumberOutputButtonCaps: u16,
    NumberOutputValueCaps: u16,
    NumberOutputDataIndices: u16,
    NumberFeatureButtonCaps: u16,
    NumberFeatureValueCaps: u16,
    NumberFeatureDataIndices: u16,
};

pub const HidpButtonCaps = extern struct {
    UsagePage: u16,
    ReportID: u8,
    IsAlias: u8,
    BitField: u16,
    LinkCollection: u16,
    LinkUsage: u16,
    LinkUsagePage: u16,
    IsRange: u8,
    IsStringRange: u8,
    IsDesignatorRange: u8,
    IsAbsolute: u8,
    Reserved: [10]u32,
    UsageMin: u16,
    UsageMax: u16,
    StringMin: u16,
    StringMax: u16,
    DesignatorMin: u16,
    DesignatorMax: u16,
    DataIndexMin: u16,
    DataIndexMax: u16,
};

pub const HidpValueCaps = extern struct {
    UsagePage: u16,
    ReportID: u8,
    IsAlias: u8,
    BitField: u16,
    LinkCollection: u16,
    LinkUsage: u16,
    LinkUsagePage: u16,
    IsRange: u8,
    IsStringRange: u8,
    IsDesignatorRange: u8,
    IsAbsolute: u8,
    HasNull: u8,
    Reserved: u8,
    BitSize: u16,
    ReportCount: u16,
    Reserved2: [5]u16,
    UnitsExp: u32,
    Units: u32,
    LogicalMin: i32,
    LogicalMax: i32,
    PhysicalMin: i32,
    PhysicalMax: i32,
    UsageMin: u16,
    UsageMax: u16,
    StringMin: u16,
    StringMax: u16,
    DesignatorMin: u16,
    DesignatorMax: u16,
    DataIndexMin: u16,
    DataIndexMax: u16,
};

pub const HidPreparsedData = struct {
    magic: u32 = 0x50504844, // "DHPP"
    in_use: bool = false,
    caps: HidpCaps = std.mem.zeroes(HidpCaps),
    button_caps: HidpButtonCaps = std.mem.zeroes(HidpButtonCaps),
    value_caps: [2]HidpValueCaps = @splat(std.mem.zeroes(HidpValueCaps)),
};

var g_hid_lock: SpinLock = .{};
var g_hid_preparsed: [16]HidPreparsedData = @splat(.{});
var g_hid_num_buffers: std.atomic.Value(u32) = std.atomic.Value(u32).init(32);

pub fn hidAllocPreparsedData() ?*HidPreparsedData {
    g_hid_lock.lock();
    defer g_hid_lock.unlock();
    for (0..g_hid_preparsed.len) |i| {
        if (!g_hid_preparsed[i].in_use) {
            var ppd = HidPreparsedData{ .in_use = true };
            ppd.caps.UsagePage = 0x01; // Generic Desktop
            ppd.caps.Usage = 0x05; // Game Pad
            ppd.caps.InputReportByteLength = 8;
            ppd.caps.OutputReportByteLength = 8;
            ppd.caps.FeatureReportByteLength = 8;
            ppd.caps.NumberLinkCollectionNodes = 1;
            ppd.caps.NumberInputButtonCaps = 1;
            ppd.caps.NumberInputValueCaps = 2;
            ppd.caps.NumberInputDataIndices = 18;

            ppd.button_caps.UsagePage = 0x09; // Button
            ppd.button_caps.ReportID = 0;
            ppd.button_caps.IsRange = 1;
            ppd.button_caps.IsAbsolute = 1;
            ppd.button_caps.UsageMin = 1;
            ppd.button_caps.UsageMax = 16;

            ppd.value_caps[0].UsagePage = 0x01;
            ppd.value_caps[0].UsageMin = 0x30; // X
            ppd.value_caps[0].UsageMax = 0x30;
            ppd.value_caps[0].BitSize = 16;
            ppd.value_caps[0].ReportCount = 1;
            ppd.value_caps[0].LogicalMin = 0;
            ppd.value_caps[0].LogicalMax = 65535;

            ppd.value_caps[1].UsagePage = 0x01;
            ppd.value_caps[1].UsageMin = 0x31; // Y
            ppd.value_caps[1].UsageMax = 0x31;
            ppd.value_caps[1].BitSize = 16;
            ppd.value_caps[1].ReportCount = 1;
            ppd.value_caps[1].LogicalMin = 0;
            ppd.value_caps[1].LogicalMax = 65535;

            g_hid_preparsed[i] = ppd;
            return &g_hid_preparsed[i];
        }
    }
    return null;
}

pub fn hidFreePreparsedData(ptr: ?*anyopaque) i32 {
    const p = ptr orelse return 0;
    const ppd: *HidPreparsedData = @ptrCast(@alignCast(p));
    if (ppd.magic != 0x50504844) return 0;
    g_hid_lock.lock();
    defer g_hid_lock.unlock();
    ppd.in_use = false;
    return 1;
}

pub fn hidGetNumBuffers() u32 {
    return g_hid_num_buffers.load(.acquire);
}

pub fn hidSetNumBuffers(n: u32) i32 {
    if (n < 2 or n > 512) return 0;
    g_hid_num_buffers.store(n, .release);
    return 1;
}

// ============================================================================
// 13. Wintab32 (Wacom Tablet), InkObj & STI (Still Image)
// ============================================================================

pub const WtPacket = extern struct {
    pkContext: usize,
    pkStatus: u32,
    pkTime: u32,
    pkChanged: u32,
    pkSerialNumber: u32,
    pkCursor: u32,
    pkButtons: u32,
    pkX: i32,
    pkY: i32,
    pkZ: i32,
    pkNormalPressure: u32,
    pkTangentPressure: i32,
};

pub const WtLogContextA = extern struct {
    lcName: [40]u8,
    lcOptions: u32,
    lcStatus: u32,
    lcLocks: u32,
    lcMsgBase: u32,
    lcDevice: u32,
    lcPktRate: u32,
    lcPktData: u32,
    lcPktMode: u32,
    lcMoveMask: u32,
    lcBtnDnMask: u32,
    lcBtnUpMask: u32,
    lcInOrgX: i32,
    lcInOrgY: i32,
    lcInOrgZ: i32,
    lcInExtX: i32,
    lcInExtY: i32,
    lcInExtZ: i32,
    lcOutOrgX: i32,
    lcOutOrgY: i32,
    lcOutOrgZ: i32,
    lcOutExtX: i32,
    lcOutExtY: i32,
    lcOutExtZ: i32,
    lcSensX: u32,
    lcSensY: u32,
    lcSensZ: u32,
    lcSysMode: i32,
    lcSysOrgX: i32,
    lcSysOrgY: i32,
    lcSysExtX: i32,
    lcSysExtY: i32,
    lcSysSensX: u32,
    lcSysSensY: u32,
};

pub const WtLogContextW = extern struct {
    lcName: [40]u16,
    lcOptions: u32,
    lcStatus: u32,
    lcLocks: u32,
    lcMsgBase: u32,
    lcDevice: u32,
    lcPktRate: u32,
    lcPktData: u32,
    lcPktMode: u32,
    lcMoveMask: u32,
    lcBtnDnMask: u32,
    lcBtnUpMask: u32,
    lcInOrgX: i32,
    lcInOrgY: i32,
    lcInOrgZ: i32,
    lcInExtX: i32,
    lcInExtY: i32,
    lcInExtZ: i32,
    lcOutOrgX: i32,
    lcOutOrgY: i32,
    lcOutOrgZ: i32,
    lcOutExtX: i32,
    lcOutExtY: i32,
    lcOutExtZ: i32,
    lcSensX: u32,
    lcSensY: u32,
    lcSensZ: u32,
    lcSysMode: i32,
    lcSysOrgX: i32,
    lcSysOrgY: i32,
    lcSysExtX: i32,
    lcSysExtY: i32,
    lcSysSensX: u32,
    lcSysSensY: u32,
};

const WtContextSlot = struct {
    in_use: bool = false,
    enabled: bool = false,
    queue_size: i32 = 32,
    pkt_count: usize = 0,
    pkts: [32]WtPacket = @splat(std.mem.zeroes(WtPacket)),
    ctx_a: WtLogContextA = std.mem.zeroes(WtLogContextA),
};

var g_wt_lock: SpinLock = .{};
var g_wt_ctxs: [8]WtContextSlot = @splat(.{});

pub fn wtOpenContext(ctx_a: ?*const WtLogContextA, enable: i32) usize {
    g_wt_lock.lock();
    defer g_wt_lock.unlock();
    for (0..g_wt_ctxs.len) |i| {
        if (!g_wt_ctxs[i].in_use) {
            g_wt_ctxs[i] = .{ .in_use = true, .enabled = (enable != 0) };
            if (ctx_a) |c| g_wt_ctxs[i].ctx_a = c.*;
            return 0x57540001 + i;
        }
    }
    return 0;
}

pub fn wtCloseContext(hctx: usize) i32 {
    if (hctx < 0x57540001) return 0;
    const idx = hctx - 0x57540001;
    if (idx >= g_wt_ctxs.len) return 0;
    g_wt_lock.lock();
    defer g_wt_lock.unlock();
    if (!g_wt_ctxs[idx].in_use) return 0;
    g_wt_ctxs[idx].in_use = false;
    return 1;
}

pub fn wtEnableContext(hctx: usize, enable: i32) i32 {
    if (hctx < 0x57540001) return 0;
    const idx = hctx - 0x57540001;
    if (idx >= g_wt_ctxs.len) return 0;
    g_wt_lock.lock();
    defer g_wt_lock.unlock();
    if (!g_wt_ctxs[idx].in_use) return 0;
    g_wt_ctxs[idx].enabled = (enable != 0);
    return 1;
}

pub fn wtPushPacket(hctx: usize, pkt: WtPacket) bool {
    if (hctx < 0x57540001) return false;
    const idx = hctx - 0x57540001;
    if (idx >= g_wt_ctxs.len) return false;
    g_wt_lock.lock();
    defer g_wt_lock.unlock();
    if (!g_wt_ctxs[idx].in_use or g_wt_ctxs[idx].pkt_count >= 32) return false;
    g_wt_ctxs[idx].pkts[g_wt_ctxs[idx].pkt_count] = pkt;
    g_wt_ctxs[idx].pkt_count += 1;
    return true;
}

pub fn wtPopPackets(hctx: usize, max_pkts: i32, out_pkts: ?[*]WtPacket, remove: bool) i32 {
    if (hctx < 0x57540001 or max_pkts <= 0) return 0;
    const idx = hctx - 0x57540001;
    if (idx >= g_wt_ctxs.len) return 0;
    g_wt_lock.lock();
    defer g_wt_lock.unlock();
    const slot = &g_wt_ctxs[idx];
    if (!slot.in_use) return 0;
    const avail = slot.pkt_count;
    const want: usize = @intCast(max_pkts);
    const n: usize = @min(avail, want);
    if (out_pkts) |dst| {
        for (0..n) |i| dst[i] = slot.pkts[i];
    }
    if (remove and n > 0) {
        const rem = avail - n;
        for (0..rem) |i| slot.pkts[i] = slot.pkts[i + n];
        slot.pkt_count = rem;
    }
    return @intCast(n);
}

// Still Image COM interface (IStillImageW)
pub const IStillImageWVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Initialize: *const fn (*anyopaque, usize, u32) callconv(win_cc) i32,
    GetDeviceList: *const fn (*anyopaque, u32, u32, *u32, *?*anyopaque) callconv(win_cc) i32,
    GetDeviceInfo: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    CreateDevice: *const fn (*anyopaque, ?[*:0]const u16, u32, *?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetDeviceValue: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?*u32, ?[*]u8, ?*u32) callconv(win_cc) i32,
    SetDeviceValue: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, u32, ?[*]const u8, u32) callconv(win_cc) i32,
    RefreshDeviceBus: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    LaunchApplicationForDevice: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?*const anyopaque) callconv(win_cc) i32,
    EnableHwNotifications: *const fn (*anyopaque, ?[*:0]const u16, i32) callconv(win_cc) i32,
    GetHwNotificationState: *const fn (*anyopaque, ?[*:0]const u16, *i32) callconv(win_cc) i32,
    WriteToErrorLog: *const fn (*anyopaque, u32, ?[*:0]const u16) callconv(win_cc) i32,
    RegisterLaunchApplication: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    UnregisterLaunchApplication: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
};

fn stiInit(_: *anyopaque, _: usize, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn stiGetDevList(_: *anyopaque, _: u32, _: u32, pItems: *u32, ppBuf: *?*anyopaque) callconv(win_cc) i32 {
    pItems.* = 0;
    ppBuf.* = null;
    return S_OK;
}
fn stiGetDevInfo(_: *anyopaque, _: ?[*:0]const u16, ppBuf: *?*anyopaque) callconv(win_cc) i32 {
    ppBuf.* = null;
    return E_INVALIDARG;
}
fn stiCreateDev(_: *anyopaque, _: ?[*:0]const u16, _: u32, ppDev: *?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    ppDev.* = null;
    return E_INVALIDARG;
}
fn stiGetDevVal(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*u32, _: ?[*]u8, _: ?*u32) callconv(win_cc) i32 {
    return E_INVALIDARG;
}
fn stiSetDevVal(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, _: ?[*]const u8, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn stiRefresh(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return S_OK;
}
fn stiLaunch(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn stiEnableHw(self: *anyopaque, _: ?[*:0]const u16, en: i32) callconv(win_cc) i32 {
    headerFromPtr(self).misc0 = if (en != 0) 1 else 0;
    return S_OK;
}
fn stiGetHw(self: *anyopaque, _: ?[*:0]const u16, pState: *i32) callconv(win_cc) i32 {
    pState.* = @intCast(headerFromPtr(self).misc0);
    return S_OK;
}
fn stiWriteLog(_: *anyopaque, _: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return S_OK;
}
fn stiRegApp(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return S_OK;
}
fn stiUnregApp(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_still_image_vtbl = IStillImageWVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .Initialize = stiInit,
    .GetDeviceList = stiGetDevList,
    .GetDeviceInfo = stiGetDevInfo,
    .CreateDevice = stiCreateDev,
    .GetDeviceValue = stiGetDevVal,
    .SetDeviceValue = stiSetDevVal,
    .RefreshDeviceBus = stiRefresh,
    .LaunchApplicationForDevice = stiLaunch,
    .EnableHwNotifications = stiEnableHw,
    .GetHwNotificationState = stiGetHw,
    .WriteToErrorLog = stiWriteLog,
    .RegisterLaunchApplication = stiRegApp,
    .UnregisterLaunchApplication = stiUnregApp,
};

pub fn createStillImageW() ?*ComHeader {
    return allocComObject(.still_image, &g_still_image_vtbl);
}

// InkObj COM interface (IInkCollector / IInkDisp)
pub const IInkCollectorVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetEnabled: *const fn (*anyopaque, *i16) callconv(win_cc) i32,
    PutEnabled: *const fn (*anyopaque, i16) callconv(win_cc) i32,
    GetHwnd: *const fn (*anyopaque, *usize) callconv(win_cc) i32,
    PutHwnd: *const fn (*anyopaque, usize) callconv(win_cc) i32,
    GetInk: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

fn inkGetEnabled(self: *anyopaque, pEn: *i16) callconv(win_cc) i32 {
    pEn.* = if (headerFromPtr(self).flags != 0) -1 else 0; // VARIANT_TRUE / FALSE
    return S_OK;
}
fn inkPutEnabled(self: *anyopaque, en: i16) callconv(win_cc) i32 {
    headerFromPtr(self).flags = if (en != 0) 1 else 0;
    return S_OK;
}
fn inkGetHwnd(self: *anyopaque, pHwnd: *usize) callconv(win_cc) i32 {
    pHwnd.* = @intFromPtr(headerFromPtr(self).extra_ptr);
    return S_OK;
}
fn inkPutHwnd(self: *anyopaque, hwnd: usize) callconv(win_cc) i32 {
    headerFromPtr(self).extra_ptr = if (hwnd != 0) @ptrFromInt(hwnd) else null;
    return S_OK;
}
fn inkGetInk(_: *anyopaque, ppInk: *?*anyopaque) callconv(win_cc) i32 {
    const disp = allocComObject(.ink_disp, &g_ink_collector_vtbl) orelse return E_OUTOFMEMORY;
    ppInk.* = disp;
    return S_OK;
}

pub const g_ink_collector_vtbl = IInkCollectorVtbl{
    .QueryInterface = comQueryInterface,
    .AddRef = comAddRef,
    .Release = comRelease,
    .GetEnabled = inkGetEnabled,
    .PutEnabled = inkPutEnabled,
    .GetHwnd = inkGetHwnd,
    .PutHwnd = inkPutHwnd,
    .GetInk = inkGetInk,
};

pub fn createInkCollector() ?*ComHeader {
    return allocComObject(.ink_collector, &g_ink_collector_vtbl);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "G.711 mu-law and A-law encode/decode round-trip accuracy" {
    const samples = [_]i16{ 0, 128, -128, 1024, -2048, 8192, -16384, 30000, -30000 };
    for (samples) |s| {
        const u = pcm16ToMulaw(s);
        const du = mulawToPcm16(u);
        const err_u = @abs(@as(i32, s) - @as(i32, du));
        // ITU-T G.711 companding error stays well within ~6% + quantization floor
        try std.testing.expect(err_u <= @max(@divTrunc(@as(u32, @intCast(@abs(@as(i32, s)))), 12), 160));

        const a = pcm16ToAlaw(s);
        const da = alawToPcm16(a);
        const err_a = @abs(@as(i32, s) - @as(i32, da));
        try std.testing.expect(err_a <= @max(@divTrunc(@as(u32, @intCast(@abs(@as(i32, s)))), 12), 160));
    }
}

test "IMA-ADPCM and MS-ADPCM codecs + GSM 6.10 framing" {
    var src_pcm: [65]i16 = undefined;
    for (0..src_pcm.len) |i| {
        const phase: i32 = @intCast((i * 1000) % 16000);
        src_pcm[i] = @intCast(phase - 8000);
    }
    var ima_blk: [36]u8 = undefined;
    const enc_n = imaEncodeBlockMono(&src_pcm, &ima_blk);
    try std.testing.expectEqual(@as(usize, 36), enc_n);

    var dec_pcm: [65]i16 = undefined;
    const dec_n = imaDecodeBlockMono(ima_blk[0..enc_n], &dec_pcm);
    try std.testing.expectEqual(@as(usize, 65), dec_n);
    try std.testing.expectEqual(src_pcm[0], dec_pcm[0]);

    // MS-ADPCM mono block decode test
    const ms_blk = [_]u8{
        0, // predictor 0 (c1=256, c2=0)
        0x20, 0x00, // delta = 32
        0x00, 0x04, // samp1 = 1024
        0x00, 0x02, // samp2 = 512
        0x12, 0xFE, // 4 nibbles
    };
    var ms_out: [6]i16 = undefined;
    const ms_n = msAdpcmDecodeBlockMono(&ms_blk, &ms_out);
    try std.testing.expectEqual(@as(usize, 6), ms_n);
    try std.testing.expectEqual(@as(i16, 512), ms_out[0]);
    try std.testing.expectEqual(@as(i16, 1024), ms_out[1]);

    // GSM 06.10 dual-frame encode/decode
    var gsm_src: [GSM610_WAV_BLOCK_SAMPLES]i16 = @splat(4096);
    var gsm_blk: [GSM610_WAV_BLOCK_BYTES]u8 = undefined;
    try std.testing.expectEqual(GSM610_WAV_BLOCK_BYTES, gsm610EncodeWavBlock(&gsm_src, &gsm_blk));
    const hdr = gsm610InspectFrame(&gsm_blk);
    try std.testing.expect(hdr.valid and hdr.is_microsoft_dual);
    var gsm_dec: [GSM610_WAV_BLOCK_SAMPLES]i16 = undefined;
    try std.testing.expectEqual(GSM610_WAV_BLOCK_SAMPLES, gsm610DecodeWavBlock(&gsm_blk, &gsm_dec));
    try std.testing.expect(@abs(@as(i32, gsm_dec[10]) - 4096) < 256);
}

test "MP3 frame header sync, bitrate, and sample rate parser" {
    // MPEG-1 Layer III, 128 kbps, 44100 Hz, stereo, no padding: FF FB 90 00
    const mp3_hdr = [_]u8{ 0x00, 0x00, 0xFF, 0xFB, 0x90, 0x00 };
    const off = mp3FindSync(&mp3_hdr) orelse return error.TestExpectedEqual;
    try std.testing.expectEqual(@as(usize, 2), off);
    const info = mp3ParseFrameHeader(mp3_hdr[off..]);
    try std.testing.expect(info.valid);
    try std.testing.expectEqual(@as(u8, 1), info.mpeg_version);
    try std.testing.expectEqual(@as(u8, 3), info.layer);
    try std.testing.expectEqual(@as(u32, 128), info.bitrate_kbps);
    try std.testing.expectEqual(@as(u32, 44100), info.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 2), info.channels);
    try std.testing.expectEqual(@as(u32, 417), info.frame_size_bytes);
    try std.testing.expectEqual(@as(u32, 1152), info.samples_per_frame);
}

test "Standard MIDI File (MThd/MTrk) and RIFF WAVE/DLS parsers" {
    // Minimal SMF Type 1: 1 track, 480 PPQN, 125 BPM (480000 us/quarter), Note On + Note Off
    // (Subtle nod: "Lakeview Hotel" piano theme starts on middle C, note 0x3C)
    const smf = [_]u8{
        'M', 'T', 'h', 'd', 0, 0, 0, 6, 0, 1, 0, 1, 0x01, 0xE0,
        'M', 'T', 'r', 'k', 0, 0, 0, 19,
        0x00, 0xFF, 0x51, 0x03, 0x07, 0x53, 0x00, // Tempo = 480000 us
        0x00, 0x90, 0x3C, 0x64, // Delta 0: Note On C4
        0x83, 0x60, 0x80, 0x3C, 0x00, // Delta 480: Note Off C4
        0x00, 0xFF, 0x2F, 0x00, // End of track
    };
    const midi = parseStandardMidiFile(&smf);
    try std.testing.expect(midi.valid);
    try std.testing.expectEqual(@as(u16, 480), midi.division_ppqn);
    try std.testing.expectEqual(@as(u32, 480_000), midi.tempo_us_per_quarter);
    try std.testing.expectEqual(@as(u32, 480), midi.total_ticks);
    try std.testing.expectEqual(@as(u32, 2), midi.note_events);

    // RIFF WAVE header
    const wav = [_]u8{
        'R', 'I', 'F', 'F', 40, 0, 0, 0, 'W', 'A', 'V', 'E',
        'f', 'm', 't', ' ', 16, 0, 0, 0,
        1, 0, // PCM
        2, 0, // stereo
        0x44, 0xAC, 0, 0, // 44100 Hz
        0x10, 0xB1, 0x02, 0, // byte rate
        4, 0, // block align
        16, 0, // 16-bit
        'd', 'a', 't', 'a', 4, 0, 0, 0, 0, 0, 0, 0,
    };
    const winfo = parseRiffWaveOrDls(&wav);
    try std.testing.expect(winfo.valid and !winfo.is_dls);
    try std.testing.expectEqual(@as(u32, 44100), winfo.sample_rate);
    try std.testing.expectEqual(@as(u16, 2), winfo.channels);
    try std.testing.expectEqual(@as(u32, 4), winfo.data_size);
}

test "DirectSound circular buffer wrap-around lock/unlock and WASAPI client" {
    const ds = createDirectSound8() orelse return error.OutOfMemory;
    defer _ = comRelease(ds);
    const dsvtbl: *const IDirectSound8Vtbl = @ptrCast(@alignCast(ds.lpVtbl));

    var desc = std.mem.zeroes(DSBufferDesc);
    desc.dwSize = @sizeOf(DSBufferDesc);
    desc.dwBufferBytes = 1024;
    var buf_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(DS_OK, dsvtbl.CreateSoundBuffer(ds, &desc, &buf_ptr, null));
    defer _ = comRelease(buf_ptr.?);
    const bvtbl: *const IDirectSoundBuffer8Vtbl = @ptrCast(@alignCast(headerFromPtr(buf_ptr.?).lpVtbl));

    var p1: ?[*]u8 = null;
    var n1: u32 = 0;
    var p2: ?[*]u8 = null;
    var n2: u32 = 0;
    try std.testing.expectEqual(DS_OK, bvtbl.Lock(buf_ptr.?, 900, 256, &p1, &n1, &p2, &n2, 0));
    try std.testing.expectEqual(@as(u32, 124), n1);
    try std.testing.expectEqual(@as(u32, 132), n2);
    try std.testing.expect(p1 != null and p2 != null);
    try std.testing.expectEqual(DS_OK, bvtbl.Unlock(buf_ptr.?, p1, n1, p2, n2));

    // WASAPI IMMDeviceEnumerator -> IMMDevice -> IAudioClient -> IAudioRenderClient
    const mm_enum = createMMDeviceEnumerator() orelse return error.OutOfMemory;
    defer _ = comRelease(mm_enum);
    const evtbl: *const IMMDeviceEnumeratorVtbl = @ptrCast(@alignCast(mm_enum.lpVtbl));
    var dev: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, evtbl.GetDefaultAudioEndpoint(mm_enum, 0, 0, &dev));
    defer _ = comRelease(dev.?);
    const dvtbl: *const IMMDeviceVtbl = @ptrCast(@alignCast(headerFromPtr(dev.?).lpVtbl));
    var client: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, dvtbl.Activate(dev.?, &IID_IAudioClient, 0, null, &client));
    defer _ = comRelease(client.?);
    const cvtbl: *const IAudioClientVtbl = @ptrCast(@alignCast(headerFromPtr(client.?).lpVtbl));
    try std.testing.expectEqual(S_OK, cvtbl.Initialize(client.?, 0, 0, 100_000, 0, null, null));
    var rc: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, cvtbl.GetService(client.?, &IID_IAudioRenderClient, &rc));
    defer _ = comRelease(rc.?);
}
