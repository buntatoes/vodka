// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Spatial Audio, DSP & XACT Core Engine (xaudio_core.zig).
// Implements:
//   - XAudio2 (2.0-2.9): COM vtables (IXAudio2, MasteringVoice, SubmixVoice,
//     SourceVoice, VoiceCallback), multi-voice PCM float32/int16/int24/uint8
//     mixer, pitch/resampling, 2nd-order TPT SVF filters (LP/BP/HP/Notch/1-pole),
//     per-voice volume & channel-matrix gain, buffer queues, and perf counters.
//   - X3DAudio (1.0-1.7): 3D spatial math (listener orthonormal basis, distance
//     curves, directional cones, Doppler shift, LPF cutoffs, VBAP mono/stereo/
//     quad/5.1/7.1 panning matrices, and propagation delays).
//   - XAPOFX (1.1-1.5): Dual-interface IXAPO/IXAPOParameters COM objects and
//     real DSP processors (FXEQ 4-band parametric biquad, FXMasteringLimiter,
//     FXReverb Schroeder/Moorer comb+allpass, FXEcho feedback delay, and
//     AudioVolumeMeter peak/RMS meter).
//   - XACT Engine (2.0-3.7): Binary WaveBank ("WBND"/"DNBW") & SoundBank
//     ("SDBK"/"KBDS") parsers with IXACT3Engine/WaveBank/SoundBank/Cue/Wave
//     COM vtables and DllGetClassObject activation.
//
// Self-contained, syscall-free, 32-bit x86 safe (zero 64-bit atomics), portable
// across x86_64-windows, x86-windows, aarch64-windows, and host `zig test`.

const std = @import("std");
const builtin = @import("builtin");
const math = std.math;
const dsp_h = @import("xaudio_dsp_core_h");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ============================================================================
// 1. Portable PE DLL ABI, HRESULTs, GUIDs & 32-bit Atomic SpinLock
// ============================================================================

pub const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

pub inline fn dllTrue() DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

pub inline fn dllFalse() DllBool {
    return if (builtin.os.tag == .windows) .FALSE else 0;
}

pub inline fn isDllTrue(v: DllBool) bool {
    return if (builtin.os.tag == .windows) v != .FALSE else v != 0;
}

pub const S_OK: i32 = 0;
pub const S_FALSE: i32 = 1;
pub const E_NOTIMPL: i32 = @bitCast(@as(u32, 0x80004001));
pub const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x80004002));
pub const E_POINTER: i32 = @bitCast(@as(u32, 0x80004003));
pub const E_FAIL: i32 = @bitCast(@as(u32, 0x80004005));
pub const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007000E));
pub const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x80070057));
pub const CLASS_E_NOAGGREGATION: i32 = @bitCast(@as(u32, 0x80040110));
pub const CLASS_E_CLASSNOTAVAILABLE: i32 = @bitCast(@as(u32, 0x80040111));

pub const XAUDIO2_E_INVALID_CALL: i32 = @bitCast(@as(u32, 0x88960001));
pub const XAUDIO2_E_XMA_DECODER_ERROR: i32 = @bitCast(@as(u32, 0x88960002));
pub const XAUDIO2_E_XAPO_CREATION_FAILED: i32 = @bitCast(@as(u32, 0x88960003));
pub const XAUDIO2_E_DEVICE_INVALIDATED: i32 = @bitCast(@as(u32, 0x88960004));

pub const XACTENGINE_E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8AC70001));
pub const XACTENGINE_E_INVALIDARG: i32 = @bitCast(@as(u32, 0x8AC70002));
pub const XACTENGINE_E_NOTIMPL: i32 = @bitCast(@as(u32, 0x8AC70003));
pub const XACTENGINE_E_ALREADYINITIALIZED: i32 = @bitCast(@as(u32, 0x8AC70004));
pub const XACTENGINE_E_NOTINITIALIZED: i32 = @bitCast(@as(u32, 0x8AC70005));
pub const XACTENGINE_E_INVALIDDATA: i32 = @bitCast(@as(u32, 0x8AC70016));
pub const XACTENGINE_E_NOTFOUND: i32 = @bitCast(@as(u32, 0x8AC70018));

pub const GUID = extern struct {
    Data1: u32,
    Data2: u16,
    Data3: u16,
    Data4: [8]u8,
};

pub fn guidEql(a: GUID, b: GUID) bool {
    return a.Data1 == b.Data1 and a.Data2 == b.Data2 and a.Data3 == b.Data3 and
        std.mem.eql(u8, &a.Data4, &b.Data4);
}

// Standard COM IIDs
pub const IID_IUnknown = GUID{ .Data1 = 0x00000000, .Data2 = 0x0000, .Data3 = 0x0000, .Data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IClassFactory = GUID{ .Data1 = 0x00000001, .Data2 = 0x0000, .Data3 = 0x0000, .Data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };

// XAudio2 IIDs / CLSIDs
pub const IID_IXAudio2_27 = GUID{ .Data1 = 0x8BCF1F58, .Data2 = 0x9FE7, .Data3 = 0x4583, .Data4 = .{ 0x8A, 0xC6, 0xE2, 0xAD, 0xC4, 0x65, 0xC8, 0xBB } };
pub const IID_IXAudio2_28 = GUID{ .Data1 = 0x60D8DAC8, .Data2 = 0x5AA1, .Data3 = 0x4E8E, .Data4 = .{ 0xB5, 0x97, 0x2F, 0x5E, 0x28, 0x83, 0xD4, 0x84 } };
pub const IID_IXAudio2_29 = GUID{ .Data1 = 0x2B02E3CF, .Data2 = 0x2E0B, .Data3 = 0x4EC3, .Data4 = .{ 0xBE, 0x45, 0x1B, 0x2A, 0x3F, 0xE7, 0x21, 0x0D } };
pub const CLSID_XAudio2_0 = GUID{ .Data1 = 0xFAC23F48, .Data2 = 0x31F5, .Data3 = 0x45A8, .Data4 = .{ 0xB4, 0x9B, 0x52, 0x25, 0xD6, 0x14, 0x01, 0xAA } };
pub const CLSID_XAudio2_7 = GUID{ .Data1 = 0x5A508685, .Data2 = 0xA254, .Data3 = 0x4FBA, .Data4 = .{ 0x9B, 0x82, 0x9A, 0x24, 0xB0, 0x03, 0x06, 0xAF } };
pub const CLSID_AudioVolumeMeter = GUID{ .Data1 = 0x4FC3B166, .Data2 = 0x972A, .Data3 = 0x40CF, .Data4 = .{ 0xBC, 0x37, 0x7D, 0xB0, 0x3D, 0xB2, 0xFB, 0xA3 } };
pub const CLSID_AudioReverb = GUID{ .Data1 = 0xC2633B16, .Data2 = 0x471B, .Data3 = 0x4498, .Data4 = .{ 0xB8, 0xC5, 0x4F, 0x09, 0x59, 0xE2, 0xEC, 0x09 } };

// XAPO / XAPOFX IIDs & CLSIDs
pub const IID_IXAPO = GUID{ .Data1 = 0xA410B984, .Data2 = 0x9839, .Data3 = 0x4819, .Data4 = .{ 0xA0, 0xBE, 0x28, 0x56, 0xAE, 0x6B, 0x3A, 0xDB } };
pub const IID_IXAPOParameters = GUID{ .Data1 = 0x26D95C66, .Data2 = 0x80F2, .Data3 = 0x499A, .Data4 = .{ 0xAD, 0x54, 0x5A, 0xE7, 0xF0, 0x1C, 0x6D, 0x98 } };
pub const CLSID_FXEQ = GUID{ .Data1 = 0xF5E01117, .Data2 = 0xD6C4, .Data3 = 0x485A, .Data4 = .{ 0xA3, 0xF5, 0x69, 0x51, 0x96, 0xF3, 0xDB, 0xFA } };
pub const CLSID_FXMasteringLimiter = GUID{ .Data1 = 0xC4137916, .Data2 = 0x2BE1, .Data3 = 0x46FD, .Data4 = .{ 0x85, 0x99, 0x44, 0x15, 0x36, 0xF4, 0x98, 0x56 } };
pub const CLSID_FXReverb = GUID{ .Data1 = 0x7D9ACA56, .Data2 = 0xCB68, .Data3 = 0x4807, .Data4 = .{ 0xB6, 0x32, 0xB1, 0x37, 0x35, 0x2E, 0x85, 0x96 } };
pub const CLSID_FXEcho = GUID{ .Data1 = 0x5039D740, .Data2 = 0xF736, .Data3 = 0x449A, .Data4 = .{ 0x84, 0xD3, 0xA5, 0x62, 0x02, 0x55, 0x7B, 0x87 } };

// XACT3 IID & CLSIDs (2.0 - 3.7)
pub const IID_IXACT3Engine = GUID{ .Data1 = 0xB1EE676A, .Data2 = 0xD9CD, .Data3 = 0x4D2A, .Data4 = .{ 0x89, 0xA8, 0xFA, 0x53, 0xEB, 0x9E, 0x48, 0x0B } };
pub const CLSID_XACTEngine_20 = GUID{ .Data1 = 0xBC3E0FC6, .Data2 = 0x2E0D, .Data3 = 0x4C45, .Data4 = .{ 0xBC, 0x61, 0xD9, 0xC3, 0x28, 0x31, 0x9B, 0xD8 } };
pub const CLSID_XACTEngine_30 = GUID{ .Data1 = 0x3B80EE2A, .Data2 = 0xB0F5, .Data3 = 0x4780, .Data4 = .{ 0x9E, 0x30, 0x90, 0xCB, 0x39, 0x68, 0x5B, 0x03 } };
pub const CLSID_XACTEngine_37 = GUID{ .Data1 = 0xBCC782BC, .Data2 = 0x6492, .Data3 = 0x4C22, .Data4 = .{ 0x8C, 0x35, 0xF5, 0xD7, 0x2F, 0xE7, 0x3C, 0x6E } };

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

var g_lock: SpinLock = .{};
var g_active_objects: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

fn incObjects() void {
    _ = g_active_objects.fetchAdd(1, .monotonic);
}

fn decObjects() void {
    const prev = g_active_objects.load(.monotonic);
    if (prev > 0) _ = g_active_objects.fetchSub(1, .monotonic);
}

fn writeUtf16Ascii(dst: []align(1) u16, src: []const u8) void {
    if (dst.len == 0) return;
    const n: usize = @min(dst.len - 1, src.len);
    for (0..n) |i| dst[i] = src[i];
    dst[n] = 0;
}

// ============================================================================
// 2. XAudio2 Data Structures & COM Vtables (2.0 - 2.9)
// ============================================================================

pub const WAVE_FORMAT_PCM: u16 = 0x0001;
pub const WAVE_FORMAT_IEEE_FLOAT: u16 = 0x0003;
pub const WAVE_FORMAT_EXTENSIBLE: u16 = 0xFFFE;

pub const XAUDIO2_MAX_AUDIO_CHANNELS: usize = 8;
pub const XAUDIO2_MAX_QUEUED_BUFFERS: usize = 64;
pub const XAUDIO2_MAX_EFFECTS: usize = 8;
pub const XAUDIO2_MAX_SENDS: usize = 8;
pub const XAUDIO2_END_OF_STREAM: u32 = 0x0040;
pub const XAUDIO2_LOOP_INFINITE: u32 = 255;
pub const XAUDIO2_DEFAULT_CHANNELS: u32 = 0;
pub const XAUDIO2_DEFAULT_SAMPLERATE: u32 = 0;
pub const XAUDIO2_DEFAULT_FREQ_RATIO: f32 = 2.0;

// Windows xaudio2.h wraps all public XAudio2 structs in `#pragma pack(push, 1)`.
// On x86_64 Windows this places e.g. XAUDIO2_BUFFER.pContext at offset 36 (not 40)
// and XAUDIO2_VOICE_STATE.SamplesPlayed at offset 12 (not 16).
pub const WAVEFORMATEX = extern struct {
    wFormatTag: u16 align(1),
    nChannels: u16 align(1),
    nSamplesPerSec: u32 align(1),
    nAvgBytesPerSec: u32 align(1),
    nBlockAlign: u16 align(1),
    wBitsPerSample: u16 align(1),
    cbSize: u16 align(1),
};

pub const XAUDIO2_VOICE_DETAILS = extern struct {
    CreationFlags: u32 align(1),
    ActiveFlags: u32 align(1),
    InputChannels: u32 align(1),
    InputSampleRate: u32 align(1),
};

pub const XAUDIO2_SEND_DESCRIPTOR = extern struct {
    Flags: u32 align(1),
    pOutputVoice: ?*anyopaque align(1),
};

pub const XAUDIO2_VOICE_SENDS = extern struct {
    SendCount: u32 align(1),
    pSends: ?[*]const XAUDIO2_SEND_DESCRIPTOR align(1),
};

pub const XAUDIO2_EFFECT_DESCRIPTOR = extern struct {
    pEffect: ?*anyopaque align(1),
    InitialState: DllBool align(1),
    OutputChannels: u32 align(1),
};

pub const XAUDIO2_EFFECT_CHAIN = extern struct {
    EffectCount: u32 align(1),
    pEffectDescriptors: ?[*]const XAUDIO2_EFFECT_DESCRIPTOR align(1),
};

pub const XAUDIO2_FILTER_TYPE = enum(u32) {
    LowPassFilter = 0,
    BandPassFilter = 1,
    HighPassFilter = 2,
    NotchFilter = 3,
    LowPassOnePoleFilter = 4,
    HighPassOnePoleFilter = 5,
};

pub const XAUDIO2_FILTER_PARAMETERS = extern struct {
    Type: u32 align(1),
    Frequency: f32 align(1),
    OneOverQ: f32 align(1),
};

pub const XAUDIO2_BUFFER = extern struct {
    Flags: u32 align(1),
    AudioBytes: u32 align(1),
    pAudioData: ?[*]const u8 align(1),
    PlayBegin: u32 align(1),
    PlayLength: u32 align(1),
    LoopBegin: u32 align(1),
    LoopLength: u32 align(1),
    LoopCount: u32 align(1),
    pContext: ?*anyopaque align(1),
};

pub const XAUDIO2_VOICE_STATE = extern struct {
    pCurrentBufferContext: ?*anyopaque align(1),
    BuffersQueued: u32 align(1),
    SamplesPlayed: u64 align(1),
};

pub const XAUDIO2_PERFORMANCE_DATA = extern struct {
    AudioCyclesSinceLastQuery: u64 align(1),
    TotalCyclesSinceLastQuery: u64 align(1),
    MinimumCyclesPerQuantum: u32 align(1),
    MaximumCyclesPerQuantum: u32 align(1),
    MemoryUsageInBytes: u32 align(1),
    CurrentLatencyInSamples: u32 align(1),
    GlitchesSinceEngineStarted: u32 align(1),
    ActiveSourceVoiceCount: u32 align(1),
    TotalSourceVoiceCount: u32 align(1),
    ActiveSubmixVoiceCount: u32 align(1),
    ActiveResamplerCount: u32 align(1),
    ActiveMatrixMixCount: u32 align(1),
    ActiveXmaSourceVoices: u32 align(1),
    ActiveXmaStreams: u32 align(1),
};

pub const XAUDIO2_DEBUG_CONFIGURATION = extern struct {
    TraceMask: u32 align(1),
    BreakMask: u32 align(1),
    LogThreadID: DllBool align(1),
    LogFileline: DllBool align(1),
    LogFunctionName: DllBool align(1),
    LogTiming: DllBool align(1),
};

pub const XAUDIO2_DEVICE_DETAILS = extern struct {
    DeviceID: [256]u16 align(1),
    DisplayName: [256]u16 align(1),
    Role: u32 align(1),
    OutputFormat: WAVEFORMATEX align(1),
    wValidBitsPerSample: u16 align(1) = 32,
    dwChannelMask: u32 align(1) = 3,
    SubFormat: GUID align(1) = .{ .Data1 = 0x00000003, .Data2 = 0x0000, .Data3 = 0x0010, .Data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } },
};

comptime {
    if (@sizeOf(usize) == 8) {
        if (@offsetOf(XAUDIO2_BUFFER, "pContext") != 36) @compileError("XAUDIO2_BUFFER.pContext must be at offset 36");
        if (@sizeOf(XAUDIO2_BUFFER) != 44) @compileError("XAUDIO2_BUFFER must be 44 bytes");
        if (@offsetOf(XAUDIO2_VOICE_STATE, "SamplesPlayed") != 12) @compileError("XAUDIO2_VOICE_STATE.SamplesPlayed must be at offset 12");
        if (@sizeOf(XAUDIO2_VOICE_STATE) != 20) @compileError("XAUDIO2_VOICE_STATE must be 20 bytes");
        if (@offsetOf(XAUDIO2_SEND_DESCRIPTOR, "pOutputVoice") != 4) @compileError("XAUDIO2_SEND_DESCRIPTOR.pOutputVoice must be at offset 4");
        if (@offsetOf(XAUDIO2_VOICE_SENDS, "pSends") != 4) @compileError("XAUDIO2_VOICE_SENDS.pSends must be at offset 4");
        if (@offsetOf(XAUDIO2_EFFECT_CHAIN, "pEffectDescriptors") != 4) @compileError("XAUDIO2_EFFECT_CHAIN.pEffectDescriptors must be at offset 4");
    }
}

pub const IXAudio2VoiceCallbackVtbl = extern struct {
    OnVoiceProcessingPassStart: *const fn (*anyopaque, u32) callconv(win_cc) void,
    OnVoiceProcessingPassEnd: *const fn (*anyopaque) callconv(win_cc) void,
    OnStreamEnd: *const fn (*anyopaque) callconv(win_cc) void,
    OnBufferStart: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    OnBufferEnd: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    OnLoopEnd: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    OnVoiceError: *const fn (*anyopaque, ?*anyopaque, i32) callconv(win_cc) void,
};

pub const IXAudio2VoiceCallback = extern struct {
    lpVtbl: *const IXAudio2VoiceCallbackVtbl,
};

pub const IXAudio2EngineCallbackVtbl = extern struct {
    OnProcessingPassStart: *const fn (*anyopaque) callconv(win_cc) void,
    OnProcessingPassEnd: *const fn (*anyopaque) callconv(win_cc) void,
    OnCriticalError: *const fn (*anyopaque, i32) callconv(win_cc) void,
};

pub const IXAudio2EngineCallback = extern struct {
    lpVtbl: *const IXAudio2EngineCallbackVtbl,
};

pub const IXAudio2Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    RegisterForCallbacks: *const fn (*anyopaque, ?*IXAudio2EngineCallback) callconv(win_cc) i32,
    UnregisterForCallbacks: *const fn (*anyopaque, ?*IXAudio2EngineCallback) callconv(win_cc) void,
    CreateSourceVoice: *const fn (
        *anyopaque,
        ?*?*anyopaque,
        ?*const WAVEFORMATEX,
        u32,
        f32,
        ?*IXAudio2VoiceCallback,
        ?*const XAUDIO2_VOICE_SENDS,
        ?*const XAUDIO2_EFFECT_CHAIN,
    ) callconv(win_cc) i32,
    CreateSubmixVoice: *const fn (
        *anyopaque,
        ?*?*anyopaque,
        u32,
        u32,
        u32,
        u32,
        ?*const XAUDIO2_VOICE_SENDS,
        ?*const XAUDIO2_EFFECT_CHAIN,
    ) callconv(win_cc) i32,
    CreateMasteringVoice: *const fn (
        *anyopaque,
        ?*?*anyopaque,
        u32,
        u32,
        u32,
        ?[*:0]const u16,
        ?*const XAUDIO2_EFFECT_CHAIN,
        u32,
    ) callconv(win_cc) i32,
    StartEngine: *const fn (*anyopaque) callconv(win_cc) i32,
    StopEngine: *const fn (*anyopaque) callconv(win_cc) void,
    CommitChanges: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetPerformanceData: *const fn (*anyopaque, ?*XAUDIO2_PERFORMANCE_DATA) callconv(win_cc) void,
    SetDebugConfiguration: *const fn (*anyopaque, ?*const XAUDIO2_DEBUG_CONFIGURATION, ?*anyopaque) callconv(win_cc) void,
};

/// Legacy XAudio2 (2.0 - 2.7) vtable layout includes GetDeviceCount, GetDeviceDetails, Initialize.
pub const IXAudio2LegacyVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDeviceCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetDeviceDetails: *const fn (*anyopaque, u32, ?*XAUDIO2_DEVICE_DETAILS) callconv(win_cc) i32,
    Initialize: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    RegisterForCallbacks: *const fn (*anyopaque, ?*IXAudio2EngineCallback) callconv(win_cc) i32,
    UnregisterForCallbacks: *const fn (*anyopaque, ?*IXAudio2EngineCallback) callconv(win_cc) void,
    CreateSourceVoice: *const fn (
        *anyopaque,
        ?*?*anyopaque,
        ?*const WAVEFORMATEX,
        u32,
        f32,
        ?*IXAudio2VoiceCallback,
        ?*const XAUDIO2_VOICE_SENDS,
        ?*const XAUDIO2_EFFECT_CHAIN,
    ) callconv(win_cc) i32,
    CreateSubmixVoice: *const fn (
        *anyopaque,
        ?*?*anyopaque,
        u32,
        u32,
        u32,
        u32,
        ?*const XAUDIO2_VOICE_SENDS,
        ?*const XAUDIO2_EFFECT_CHAIN,
    ) callconv(win_cc) i32,
    CreateMasteringVoice: *const fn (
        *anyopaque,
        ?*?*anyopaque,
        u32,
        u32,
        u32,
        u32,
        ?*const XAUDIO2_EFFECT_CHAIN,
    ) callconv(win_cc) i32,
    StartEngine: *const fn (*anyopaque) callconv(win_cc) i32,
    StopEngine: *const fn (*anyopaque) callconv(win_cc) void,
    CommitChanges: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetPerformanceData: *const fn (*anyopaque, ?*XAUDIO2_PERFORMANCE_DATA) callconv(win_cc) void,
    SetDebugConfiguration: *const fn (*anyopaque, ?*const XAUDIO2_DEBUG_CONFIGURATION, ?*anyopaque) callconv(win_cc) void,
};

pub const IXAudio2VoiceVtbl = extern struct {
    GetVoiceDetails: *const fn (*anyopaque, ?*XAUDIO2_VOICE_DETAILS) callconv(win_cc) void,
    SetOutputVoices: *const fn (*anyopaque, ?*const XAUDIO2_VOICE_SENDS) callconv(win_cc) i32,
    SetEffectChain: *const fn (*anyopaque, ?*const XAUDIO2_EFFECT_CHAIN) callconv(win_cc) i32,
    EnableEffect: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    DisableEffect: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    GetEffectState: *const fn (*anyopaque, u32, ?*DllBool) callconv(win_cc) void,
    SetEffectParameters: *const fn (*anyopaque, u32, ?*const anyopaque, u32, u32) callconv(win_cc) i32,
    GetEffectParameters: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    SetFilterParameters: *const fn (*anyopaque, ?*const XAUDIO2_FILTER_PARAMETERS, u32) callconv(win_cc) i32,
    GetFilterParameters: *const fn (*anyopaque, ?*XAUDIO2_FILTER_PARAMETERS) callconv(win_cc) void,
    SetOutputFilterParameters: *const fn (*anyopaque, ?*anyopaque, ?*const XAUDIO2_FILTER_PARAMETERS, u32) callconv(win_cc) i32,
    GetOutputFilterParameters: *const fn (*anyopaque, ?*anyopaque, ?*XAUDIO2_FILTER_PARAMETERS) callconv(win_cc) void,
    SetVolume: *const fn (*anyopaque, f32, u32) callconv(win_cc) i32,
    GetVolume: *const fn (*anyopaque, ?*f32) callconv(win_cc) void,
    SetChannelVolumes: *const fn (*anyopaque, u32, ?[*]const f32, u32) callconv(win_cc) i32,
    GetChannelVolumes: *const fn (*anyopaque, u32, ?[*]f32) callconv(win_cc) void,
    SetOutputMatrix: *const fn (*anyopaque, ?*anyopaque, u32, u32, ?[*]const f32, u32) callconv(win_cc) i32,
    GetOutputMatrix: *const fn (*anyopaque, ?*anyopaque, u32, u32, ?[*]f32) callconv(win_cc) void,
    DestroyVoice: *const fn (*anyopaque) callconv(win_cc) void,
};

pub const IXAudio2SourceVoiceVtbl = extern struct {
    base: IXAudio2VoiceVtbl,
    Start: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    SubmitSourceBuffer: *const fn (*anyopaque, ?*const XAUDIO2_BUFFER, ?*const anyopaque) callconv(win_cc) i32,
    FlushSourceBuffers: *const fn (*anyopaque) callconv(win_cc) i32,
    Discontinuity: *const fn (*anyopaque) callconv(win_cc) i32,
    ExitLoop: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetState: *const fn (*anyopaque, ?*XAUDIO2_VOICE_STATE, u32) callconv(win_cc) void,
    SetFrequencyRatio: *const fn (*anyopaque, f32, u32) callconv(win_cc) i32,
    GetFrequencyRatio: *const fn (*anyopaque, ?*f32) callconv(win_cc) void,
    SetSourceSampleRate: *const fn (*anyopaque, u32) callconv(win_cc) i32,
};

pub const IXAudio2SubmixVoiceVtbl = extern struct {
    base: IXAudio2VoiceVtbl,
};

pub const IXAudio2MasteringVoiceVtbl = extern struct {
    base: IXAudio2VoiceVtbl,
    GetChannelMask: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
};

// ============================================================================
// 3. 2nd-Order Topology-Preserving Transform State Variable Filter (SVF)
// ============================================================================

/// Zero-delay-feedback (TPT) SVF supporting all 6 XAudio2 filter modes.
/// Tuned for crisp stability across the entire audible band — even when
/// fed a square-wave tuning fork straight out of a spud cellar.
pub const SvfChannelState = struct {
    ic1eq: f32 = 0.0,
    ic2eq: f32 = 0.0,

    pub fn reset(self: *SvfChannelState) void {
        self.ic1eq = 0.0;
        self.ic2eq = 0.0;
    }

    pub fn process(self: *SvfChannelState, x: f32, params: XAUDIO2_FILTER_PARAMETERS) f32 {
        var st = dsp_h.SvfState{ .ic1eq = self.ic1eq, .ic2eq = self.ic2eq };
        const out = dsp_h.xaudio_dsp_core_h__xaudio_svf_process(&st, x, params.Type, params.Frequency, params.OneOverQ);
        self.ic1eq = st.ic1eq;
        self.ic2eq = st.ic2eq;
        return out;
    }
};

// ============================================================================
// 4. XAudio2 Engine & Voice Pools + Real Audio Voice Mixer
// ============================================================================

const VoiceKind = enum(u8) {
    none = 0,
    mastering = 1,
    submix = 2,
    source = 3,
};

const EffectSlot = struct {
    effect: ?*anyopaque = null,
    enabled: bool = false,
    output_channels: u32 = 2,
};

const VoiceBase = struct {
    kind: VoiceKind = .none,
    engine_idx: u8 = 0,
    creation_flags: u32 = 0,
    active_flags: u32 = 0,
    input_channels: u32 = 2,
    input_sample_rate: u32 = 48000,
    volume: f32 = 1.0,
    channel_volumes: [XAUDIO2_MAX_AUDIO_CHANNELS]f32 = .{ 1, 1, 1, 1, 1, 1, 1, 1 },
    // Row-major [dst * src_ch + src], max 8x8 = 64
    output_matrix: [XAUDIO2_MAX_AUDIO_CHANNELS * XAUDIO2_MAX_AUDIO_CHANNELS]f32 = @splat(0.0),
    matrix_src_ch: u32 = 2,
    matrix_dst_ch: u32 = 2,
    has_custom_matrix: bool = false,
    filter: XAUDIO2_FILTER_PARAMETERS = .{
        .Type = @intFromEnum(XAUDIO2_FILTER_TYPE.LowPassFilter),
        .Frequency = 1.0,
        .OneOverQ = 1.0,
    },
    svf: [XAUDIO2_MAX_AUDIO_CHANNELS]SvfChannelState = @splat(.{}),
    send_count: u32 = 0,
    sends: [XAUDIO2_MAX_SENDS]?*anyopaque = @splat(null),
    effect_count: u32 = 0,
    effects: [XAUDIO2_MAX_EFFECTS]EffectSlot = @splat(.{}),

    fn initIdentityMatrix(self: *VoiceBase, src_ch: u32, dst_ch: u32) void {
        self.output_matrix = @splat(0.0);
        const sc: usize = @min(@as(usize, src_ch), XAUDIO2_MAX_AUDIO_CHANNELS);
        const dc: usize = @min(@as(usize, dst_ch), XAUDIO2_MAX_AUDIO_CHANNELS);
        self.matrix_src_ch = @intCast(sc);
        self.matrix_dst_ch = @intCast(dc);
        if (sc == 1 and dc >= 2) {
            // Mono upmix equally into L/R
            self.output_matrix[0] = 1.0;
            self.output_matrix[1] = 1.0;
        } else if (sc >= 2 and dc == 1) {
            const g: f32 = 1.0 / @as(f32, @floatFromInt(sc));
            for (0..sc) |s| self.output_matrix[s] = g;
        } else {
            const n: usize = @min(sc, dc);
            for (0..n) |i| {
                self.output_matrix[i * sc + i] = 1.0;
            }
        }
    }
};

const QueuedBuffer = struct {
    buf: XAUDIO2_BUFFER = std.mem.zeroes(XAUDIO2_BUFFER),
    started: bool = false,
    loops_remaining: u32 = 0,
    frame_pos: f64 = 0.0,
};

pub const MasteringVoiceObj = extern struct {
    lpVtbl: *const IXAudio2MasteringVoiceVtbl,
    in_use: bool,
    channel_mask: u32,
    base_idx: u8,
};

pub const SubmixVoiceObj = extern struct {
    lpVtbl: *const IXAudio2SubmixVoiceVtbl,
    in_use: bool,
    processing_stage: u32,
    base_idx: u8,
};

pub const SourceVoiceObj = extern struct {
    lpVtbl: *const IXAudio2SourceVoiceVtbl,
    in_use: bool,
    started: bool,
    exit_loop_flag: bool,
    format_tag: u16,
    bits_per_sample: u16,
    block_align: u16,
    freq_ratio: f32,
    max_freq_ratio: f32,
    callback: ?*IXAudio2VoiceCallback,
    samples_played: u64,
    queue_head: u32,
    queue_count: u32,
    base_idx: u8,
};

pub const XAudio2Obj = extern struct {
    lpVtbl: *const anyopaque,
    in_use: bool,
    version_minor: u32,
    ref_count: u32,
    running: bool,
    pool_idx: u8,
    master_idx: i8,
    pump_started: u8,
    callback: ?*IXAudio2EngineCallback,
    debug_cfg: XAUDIO2_DEBUG_CONFIGURATION,
    quanta_rendered: u32,
    samples_rendered: u64,
};

const MAX_ENGINES = 8;
const MAX_MASTERS = 8;
const MAX_SUBMIXES = 16;
const MAX_SOURCES = 64;
const TOTAL_VOICE_BASES = MAX_MASTERS + MAX_SUBMIXES + MAX_SOURCES;

var g_engines: [MAX_ENGINES]XAudio2Obj = std.mem.zeroes([MAX_ENGINES]XAudio2Obj);
var g_masters: [MAX_MASTERS]MasteringVoiceObj = std.mem.zeroes([MAX_MASTERS]MasteringVoiceObj);
var g_submixes: [MAX_SUBMIXES]SubmixVoiceObj = std.mem.zeroes([MAX_SUBMIXES]SubmixVoiceObj);
var g_sources: [MAX_SOURCES]SourceVoiceObj = std.mem.zeroes([MAX_SOURCES]SourceVoiceObj);
var g_voice_bases: [TOTAL_VOICE_BASES]VoiceBase = @splat(.{});
var g_source_queues: [MAX_SOURCES][XAUDIO2_MAX_QUEUED_BUFFERS]QueuedBuffer = std.mem.zeroes([MAX_SOURCES][XAUDIO2_MAX_QUEUED_BUFFERS]QueuedBuffer);

fn voiceBaseFromPtr(raw: *anyopaque) ?*VoiceBase {
    const addr = @intFromPtr(raw);
    const m_start = @intFromPtr(&g_masters[0]);
    const m_end = m_start + @sizeOf(@TypeOf(g_masters));
    if (addr >= m_start and addr < m_end) {
        const m: *MasteringVoiceObj = @ptrCast(@alignCast(raw));
        if (!m.in_use) return null;
        return &g_voice_bases[m.base_idx];
    }
    const sub_start = @intFromPtr(&g_submixes[0]);
    const sub_end = sub_start + @sizeOf(@TypeOf(g_submixes));
    if (addr >= sub_start and addr < sub_end) {
        const s: *SubmixVoiceObj = @ptrCast(@alignCast(raw));
        if (!s.in_use) return null;
        return &g_voice_bases[s.base_idx];
    }
    const src_start = @intFromPtr(&g_sources[0]);
    const src_end = src_start + @sizeOf(@TypeOf(g_sources));
    if (addr >= src_start and addr < src_end) {
        const v: *SourceVoiceObj = @ptrCast(@alignCast(raw));
        if (!v.in_use) return null;
        return &g_voice_bases[v.base_idx];
    }
    return null;
}

fn defaultChannelMask(channels: u32) u32 {
    return switch (channels) {
        1 => SPEAKER_MONO,
        2 => SPEAKER_STEREO,
        4 => SPEAKER_QUAD,
        6 => SPEAKER_5POINT1,
        8 => SPEAKER_7POINT1_SURROUND,
        else => SPEAKER_STEREO,
    };
}

// --- Common IXAudio2Voice methods ---

fn voiceGetVoiceDetails(self_raw: *anyopaque, p_details: ?*XAUDIO2_VOICE_DETAILS) callconv(win_cc) void {
    const out = p_details orelse return;
    const base = voiceBaseFromPtr(self_raw) orelse return;
    out.* = .{
        .CreationFlags = base.creation_flags,
        .ActiveFlags = base.active_flags,
        .InputChannels = base.input_channels,
        .InputSampleRate = base.input_sample_rate,
    };
}

fn voiceSetOutputVoices(self_raw: *anyopaque, p_sends: ?*const XAUDIO2_VOICE_SENDS) callconv(win_cc) i32 {
    const base = voiceBaseFromPtr(self_raw) orelse return XAUDIO2_E_INVALID_CALL;
    if (base.kind == .mastering) return XAUDIO2_E_INVALID_CALL;
    base.send_count = 0;
    base.sends = @splat(null);
    if (p_sends) |sends| {
        const count: usize = @min(@as(usize, sends.SendCount), XAUDIO2_MAX_SENDS);
        if (count > 0 and sends.pSends == null) return E_INVALIDARG;
        if (sends.pSends) |arr| {
            for (0..count) |i| {
                base.sends[i] = arr[i].pOutputVoice;
            }
            base.send_count = @intCast(count);
        }
    }
    return S_OK;
}

fn voiceSetEffectChain(self_raw: *anyopaque, p_chain: ?*const XAUDIO2_EFFECT_CHAIN) callconv(win_cc) i32 {
    const base = voiceBaseFromPtr(self_raw) orelse return XAUDIO2_E_INVALID_CALL;
    base.effect_count = 0;
    base.effects = @splat(.{});
    if (p_chain) |chain| {
        const count: usize = @min(@as(usize, chain.EffectCount), XAUDIO2_MAX_EFFECTS);
        if (count > 0 and chain.pEffectDescriptors == null) return E_INVALIDARG;
        if (chain.pEffectDescriptors) |descs| {
            for (0..count) |i| {
                base.effects[i] = .{
                    .effect = descs[i].pEffect,
                    .enabled = isDllTrue(descs[i].InitialState),
                    .output_channels = if (descs[i].OutputChannels == 0) base.input_channels else descs[i].OutputChannels,
                };
            }
            base.effect_count = @intCast(count);
        }
    }
    return S_OK;
}

fn voiceEnableEffect(self_raw: *anyopaque, idx: u32, _: u32) callconv(win_cc) i32 {
    const base = voiceBaseFromPtr(self_raw) orelse return XAUDIO2_E_INVALID_CALL;
    if (idx >= base.effect_count) return E_INVALIDARG;
    base.effects[idx].enabled = true;
    return S_OK;
}

fn voiceDisableEffect(self_raw: *anyopaque, idx: u32, _: u32) callconv(win_cc) i32 {
    const base = voiceBaseFromPtr(self_raw) orelse return XAUDIO2_E_INVALID_CALL;
    if (idx >= base.effect_count) return E_INVALIDARG;
    base.effects[idx].enabled = false;
    return S_OK;
}

fn voiceGetEffectState(self_raw: *anyopaque, idx: u32, p_enabled: ?*DllBool) callconv(win_cc) void {
    const out = p_enabled orelse return;
    const base = voiceBaseFromPtr(self_raw) orelse {
        out.* = dllFalse();
        return;
    };
    out.* = if (idx < base.effect_count and base.effects[idx].enabled) dllTrue() else dllFalse();
}

fn voiceSetEffectParameters(self_raw: *anyopaque, idx: u32, p_params: ?*const anyopaque, size: u32, _: u32) callconv(win_cc) i32 {
    const base = voiceBaseFromPtr(self_raw) orelse return XAUDIO2_E_INVALID_CALL;
    if (idx >= base.effect_count) return E_INVALIDARG;
    const eff = base.effects[idx].effect orelse return XAUDIO2_E_INVALID_CALL;
    var params_iface: ?*anyopaque = null;
    const xapo: *IXAPO = @ptrCast(@alignCast(eff));
    const hr = xapo.lpVtbl.QueryInterface(eff, &IID_IXAPOParameters, &params_iface);
    if (hr != S_OK or params_iface == null) return E_NOINTERFACE;
    const xp: *IXAPOParameters = @ptrCast(@alignCast(params_iface.?));
    xp.lpVtbl.SetParameters(params_iface.?, p_params, size);
    _ = xp.lpVtbl.Release(params_iface.?);
    return S_OK;
}

fn voiceGetEffectParameters(self_raw: *anyopaque, idx: u32, p_params: ?*anyopaque, size: u32) callconv(win_cc) i32 {
    const base = voiceBaseFromPtr(self_raw) orelse return XAUDIO2_E_INVALID_CALL;
    if (idx >= base.effect_count) return E_INVALIDARG;
    const eff = base.effects[idx].effect orelse return XAUDIO2_E_INVALID_CALL;
    var params_iface: ?*anyopaque = null;
    const xapo: *IXAPO = @ptrCast(@alignCast(eff));
    const hr = xapo.lpVtbl.QueryInterface(eff, &IID_IXAPOParameters, &params_iface);
    if (hr != S_OK or params_iface == null) return E_NOINTERFACE;
    const xp: *IXAPOParameters = @ptrCast(@alignCast(params_iface.?));
    xp.lpVtbl.GetParameters(params_iface.?, p_params, size);
    _ = xp.lpVtbl.Release(params_iface.?);
    return S_OK;
}

fn voiceSetFilterParameters(self_raw: *anyopaque, p_params: ?*const XAUDIO2_FILTER_PARAMETERS, _: u32) callconv(win_cc) i32 {
    const base = voiceBaseFromPtr(self_raw) orelse return XAUDIO2_E_INVALID_CALL;
    const params = p_params orelse return E_INVALIDARG;
    if (params.Frequency <= 0.0 or params.Frequency > 1.0 or params.OneOverQ <= 0.0 or params.OneOverQ > 1.5) {
        return E_INVALIDARG;
    }
    base.filter = params.*;
    return S_OK;
}

fn voiceGetFilterParameters(self_raw: *anyopaque, p_params: ?*XAUDIO2_FILTER_PARAMETERS) callconv(win_cc) void {
    const out = p_params orelse return;
    const base = voiceBaseFromPtr(self_raw) orelse return;
    out.* = base.filter;
}

fn voiceSetOutputFilterParameters(self_raw: *anyopaque, _: ?*anyopaque, p_params: ?*const XAUDIO2_FILTER_PARAMETERS, op_set: u32) callconv(win_cc) i32 {
    return voiceSetFilterParameters(self_raw, p_params, op_set);
}

fn voiceGetOutputFilterParameters(self_raw: *anyopaque, _: ?*anyopaque, p_params: ?*XAUDIO2_FILTER_PARAMETERS) callconv(win_cc) void {
    voiceGetFilterParameters(self_raw, p_params);
}

fn voiceSetVolume(self_raw: *anyopaque, vol: f32, _: u32) callconv(win_cc) i32 {
    const base = voiceBaseFromPtr(self_raw) orelse return XAUDIO2_E_INVALID_CALL;
    if (math.isNan(vol) or math.isInf(vol)) return E_INVALIDARG;
    base.volume = vol;
    return S_OK;
}

fn voiceGetVolume(self_raw: *anyopaque, p_vol: ?*f32) callconv(win_cc) void {
    const out = p_vol orelse return;
    const base = voiceBaseFromPtr(self_raw) orelse return;
    out.* = base.volume;
}

fn voiceSetChannelVolumes(self_raw: *anyopaque, channels: u32, p_vols: ?[*]const f32, _: u32) callconv(win_cc) i32 {
    const base = voiceBaseFromPtr(self_raw) orelse return XAUDIO2_E_INVALID_CALL;
    const vols = p_vols orelse return E_INVALIDARG;
    if (channels == 0 or channels > XAUDIO2_MAX_AUDIO_CHANNELS) return E_INVALIDARG;
    for (0..channels) |i| base.channel_volumes[i] = vols[i];
    return S_OK;
}

fn voiceGetChannelVolumes(self_raw: *anyopaque, channels: u32, p_vols: ?[*]f32) callconv(win_cc) void {
    const vols = p_vols orelse return;
    const base = voiceBaseFromPtr(self_raw) orelse return;
    const n: usize = @min(@as(usize, channels), XAUDIO2_MAX_AUDIO_CHANNELS);
    for (0..n) |i| vols[i] = base.channel_volumes[i];
}

fn voiceSetOutputMatrix(self_raw: *anyopaque, _: ?*anyopaque, src_ch: u32, dst_ch: u32, p_matrix: ?[*]const f32, _: u32) callconv(win_cc) i32 {
    const base = voiceBaseFromPtr(self_raw) orelse return XAUDIO2_E_INVALID_CALL;
    const mat = p_matrix orelse return E_INVALIDARG;
    if (src_ch == 0 or dst_ch == 0 or src_ch > XAUDIO2_MAX_AUDIO_CHANNELS or dst_ch > XAUDIO2_MAX_AUDIO_CHANNELS) {
        return E_INVALIDARG;
    }
    const count: usize = @as(usize, src_ch) * @as(usize, dst_ch);
    for (0..count) |i| base.output_matrix[i] = mat[i];
    base.matrix_src_ch = src_ch;
    base.matrix_dst_ch = dst_ch;
    base.has_custom_matrix = true;
    return S_OK;
}

fn voiceGetOutputMatrix(self_raw: *anyopaque, _: ?*anyopaque, src_ch: u32, dst_ch: u32, p_matrix: ?[*]f32) callconv(win_cc) void {
    const mat = p_matrix orelse return;
    const base = voiceBaseFromPtr(self_raw) orelse return;
    const sc: usize = @min(@as(usize, src_ch), XAUDIO2_MAX_AUDIO_CHANNELS);
    const dc: usize = @min(@as(usize, dst_ch), XAUDIO2_MAX_AUDIO_CHANNELS);
    const count: usize = sc * dc;
    for (0..count) |i| mat[i] = base.output_matrix[i];
}

fn voiceDestroyVoice(self_raw: *anyopaque) callconv(win_cc) void {
    g_lock.lock();
    defer g_lock.unlock();

    const base = voiceBaseFromPtr(self_raw) orelse return;
    const kind = base.kind;
    const eng_idx = base.engine_idx;
    base.* = .{};

    switch (kind) {
        .mastering => {
            const m: *MasteringVoiceObj = @ptrCast(@alignCast(self_raw));
            m.in_use = false;
            if (eng_idx < MAX_ENGINES and g_engines[eng_idx].in_use) {
                g_engines[eng_idx].master_idx = -1;
            }
        },
        .submix => {
            const s: *SubmixVoiceObj = @ptrCast(@alignCast(self_raw));
            s.in_use = false;
        },
        .source => {
            const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
            v.in_use = false;
            v.started = false;
            v.queue_count = 0;
        },
        .none => {},
    }
}

const g_voice_base_vtbl = IXAudio2VoiceVtbl{
    .GetVoiceDetails = &voiceGetVoiceDetails,
    .SetOutputVoices = &voiceSetOutputVoices,
    .SetEffectChain = &voiceSetEffectChain,
    .EnableEffect = &voiceEnableEffect,
    .DisableEffect = &voiceDisableEffect,
    .GetEffectState = &voiceGetEffectState,
    .SetEffectParameters = &voiceSetEffectParameters,
    .GetEffectParameters = &voiceGetEffectParameters,
    .SetFilterParameters = &voiceSetFilterParameters,
    .GetFilterParameters = &voiceGetFilterParameters,
    .SetOutputFilterParameters = &voiceSetOutputFilterParameters,
    .GetOutputFilterParameters = &voiceGetOutputFilterParameters,
    .SetVolume = &voiceSetVolume,
    .GetVolume = &voiceGetVolume,
    .SetChannelVolumes = &voiceSetChannelVolumes,
    .GetChannelVolumes = &voiceGetChannelVolumes,
    .SetOutputMatrix = &voiceSetOutputMatrix,
    .GetOutputMatrix = &voiceGetOutputMatrix,
    .DestroyVoice = &voiceDestroyVoice,
};

// --- IXAudio2SourceVoice methods ---

fn srcVoiceIndex(v: *SourceVoiceObj) usize {
    return (@intFromPtr(v) - @intFromPtr(&g_sources[0])) / @sizeOf(SourceVoiceObj);
}

fn sourceVoiceStart(self_raw: *anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
    if (!v.in_use) return XAUDIO2_E_INVALID_CALL;
    v.started = true;
    return S_OK;
}

fn sourceVoiceStop(self_raw: *anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
    if (!v.in_use) return XAUDIO2_E_INVALID_CALL;
    v.started = false;
    return S_OK;
}

fn sourceVoiceSubmitSourceBuffer(self_raw: *anyopaque, p_buf: ?*const XAUDIO2_BUFFER, _: ?*const anyopaque) callconv(win_cc) i32 {
    const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
    if (!v.in_use) return XAUDIO2_E_INVALID_CALL;
    const buf = p_buf orelse return E_INVALIDARG;
    if (buf.AudioBytes > 0 and buf.pAudioData == null) return E_INVALIDARG;

    g_lock.lock();
    defer g_lock.unlock();

    if (v.queue_count >= XAUDIO2_MAX_QUEUED_BUFFERS) return XAUDIO2_E_INVALID_CALL;
    const sidx = srcVoiceIndex(v);
    const tail = (v.queue_head + v.queue_count) % XAUDIO2_MAX_QUEUED_BUFFERS;
    g_source_queues[sidx][tail] = .{
        .buf = buf.*,
        .started = false,
        .loops_remaining = buf.LoopCount,
        .frame_pos = @floatFromInt(buf.PlayBegin),
    };
    v.queue_count += 1;
    return S_OK;
}

fn sourceVoiceFlushSourceBuffers(self_raw: *anyopaque) callconv(win_cc) i32 {
    const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
    if (!v.in_use) return XAUDIO2_E_INVALID_CALL;

    g_lock.lock();
    const sidx = srcVoiceIndex(v);
    const cb = v.callback;
    var flushed_ctxs: [XAUDIO2_MAX_QUEUED_BUFFERS]?*anyopaque = @splat(null);
    var flushed_n: usize = 0;

    while (v.queue_count > 0) {
        const q = &g_source_queues[sidx][v.queue_head];
        flushed_ctxs[flushed_n] = q.buf.pContext;
        flushed_n += 1;
        v.queue_head = @intCast((v.queue_head + 1) % XAUDIO2_MAX_QUEUED_BUFFERS);
        v.queue_count -= 1;
    }
    v.queue_head = 0;
    v.exit_loop_flag = false;
    g_lock.unlock();

    if (cb) |c| {
        for (0..flushed_n) |i| {
            c.lpVtbl.OnBufferEnd(c, flushed_ctxs[i]);
        }
    }
    return S_OK;
}

fn sourceVoiceDiscontinuity(self_raw: *anyopaque) callconv(win_cc) i32 {
    const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
    if (!v.in_use) return XAUDIO2_E_INVALID_CALL;
    return S_OK;
}

fn sourceVoiceExitLoop(self_raw: *anyopaque, _: u32) callconv(win_cc) i32 {
    const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
    if (!v.in_use) return XAUDIO2_E_INVALID_CALL;
    v.exit_loop_flag = true;
    return S_OK;
}

fn sourceVoiceGetState(self_raw: *anyopaque, p_state: ?*XAUDIO2_VOICE_STATE, _: u32) callconv(win_cc) void {
    const out = p_state orelse return;
    const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
    if (!v.in_use) {
        out.* = std.mem.zeroes(XAUDIO2_VOICE_STATE);
        return;
    }
    const sidx = srcVoiceIndex(v);
    out.* = .{
        .pCurrentBufferContext = if (v.queue_count > 0) g_source_queues[sidx][v.queue_head].buf.pContext else null,
        .BuffersQueued = v.queue_count,
        .SamplesPlayed = v.samples_played,
    };
}

fn sourceVoiceSetFrequencyRatio(self_raw: *anyopaque, ratio: f32, _: u32) callconv(win_cc) i32 {
    const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
    if (!v.in_use) return XAUDIO2_E_INVALID_CALL;
    if (ratio <= 0.0 or ratio > v.max_freq_ratio or math.isNan(ratio)) return E_INVALIDARG;
    v.freq_ratio = ratio;
    return S_OK;
}

fn sourceVoiceGetFrequencyRatio(self_raw: *anyopaque, p_ratio: ?*f32) callconv(win_cc) void {
    const out = p_ratio orelse return;
    const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
    out.* = if (v.in_use) v.freq_ratio else 1.0;
}

fn sourceVoiceSetSourceSampleRate(self_raw: *anyopaque, rate: u32) callconv(win_cc) i32 {
    const v: *SourceVoiceObj = @ptrCast(@alignCast(self_raw));
    if (!v.in_use or rate < 1000 or rate > 200000) return E_INVALIDARG;
    g_voice_bases[v.base_idx].input_sample_rate = rate;
    return S_OK;
}

const g_source_voice_vtbl = IXAudio2SourceVoiceVtbl{
    .base = g_voice_base_vtbl,
    .Start = &sourceVoiceStart,
    .Stop = &sourceVoiceStop,
    .SubmitSourceBuffer = &sourceVoiceSubmitSourceBuffer,
    .FlushSourceBuffers = &sourceVoiceFlushSourceBuffers,
    .Discontinuity = &sourceVoiceDiscontinuity,
    .ExitLoop = &sourceVoiceExitLoop,
    .GetState = &sourceVoiceGetState,
    .SetFrequencyRatio = &sourceVoiceSetFrequencyRatio,
    .GetFrequencyRatio = &sourceVoiceGetFrequencyRatio,
    .SetSourceSampleRate = &sourceVoiceSetSourceSampleRate,
};

const g_submix_voice_vtbl = IXAudio2SubmixVoiceVtbl{
    .base = g_voice_base_vtbl,
};

fn masterGetChannelMask(self_raw: *anyopaque, p_mask: ?*u32) callconv(win_cc) i32 {
    const out = p_mask orelse return E_INVALIDARG;
    const m: *MasteringVoiceObj = @ptrCast(@alignCast(self_raw));
    if (!m.in_use) return XAUDIO2_E_INVALID_CALL;
    out.* = m.channel_mask;
    return S_OK;
}

const g_master_voice_vtbl = IXAudio2MasteringVoiceVtbl{
    .base = g_voice_base_vtbl,
    .GetChannelMask = &masterGetChannelMask,
};

// --- Real Audio Voice Mixer ---

fn decodePcmSample(
    data: [*]const u8,
    frame_idx: usize,
    ch: usize,
    channels: usize,
    format_tag: u16,
    bits_per_sample: u16,
) f32 {
    return dsp_h.xaudio_dsp_core_h__xaudio_decode_pcm_sample(@constCast(data), frame_idx, ch, channels, format_tag, bits_per_sample);
}

fn applyVoiceEffectChain(base: *VoiceBase, buf: []f32, frames: usize, channels: usize) void {
    if (base.effect_count == 0 or frames == 0 or channels == 0) return;
    var i: u32 = 0;
    while (i < base.effect_count) : (i += 1) {
        const slot = base.effects[i];
        if (!slot.enabled) continue;
        const eff_raw = slot.effect orelse continue;
        const xapo: *IXAPO = @ptrCast(@alignCast(eff_raw));
        var proc_param = XAPO_PROCESS_BUFFER_PARAMETERS{
            .pBuffer = buf.ptr,
            .BufferFlags = XAPO_BUFFER_VALID,
            .ValidFrameCount = @intCast(frames),
        };
        xapo.lpVtbl.Process(eff_raw, 1, @ptrCast(&proc_param), 1, @ptrCast(&proc_param), dllTrue());
    }
}

/// Mix `frames` output frames of active voices for `engine_raw` into `out_interleaved`
/// (size >= frames * master_channels). Processes PCM decoding, linear-interpolated
/// resampling / frequency ratio, 2nd-order SVF filtering, per-voice/channel/matrix
/// gain, submix routing, XAPO effect chains, and fires IXAudio2VoiceCallback events.
pub fn mixAudioFrames(engine_raw: *anyopaque, out_interleaved: []f32, frames: usize) usize {
    const eng: *XAudio2Obj = @ptrCast(@alignCast(engine_raw));
    if (!eng.in_use or !eng.running or eng.master_idx < 0 or frames == 0) {
        @memset(out_interleaved, 0.0);
        return 0;
    }

    const master = &g_masters[@intCast(eng.master_idx)];
    if (!master.in_use) {
        @memset(out_interleaved, 0.0);
        return 0;
    }

    const master_base = &g_voice_bases[master.base_idx];
    const dst_ch: usize = @min(@as(usize, master_base.input_channels), XAUDIO2_MAX_AUDIO_CHANNELS);
    const dst_rate: f64 = @floatFromInt(master_base.input_sample_rate);
    const total_samples = frames * dst_ch;
    if (out_interleaved.len < total_samples) return 0;

    @memset(out_interleaved[0..total_samples], 0.0);

    if (eng.callback) |ecb| {
        ecb.lpVtbl.OnProcessingPassStart(ecb);
    }

    // Mix each active started source voice directly or through its target submix.
    for (0..MAX_SOURCES) |si| {
        const src = &g_sources[si];
        if (!src.in_use or !src.started) continue;
        const base = &g_voice_bases[src.base_idx];
        if (base.engine_idx != eng.pool_idx) continue;

        if (src.callback) |vcb| {
            const bytes_req: u32 = @intCast(frames * @as(usize, src.block_align));
            vcb.lpVtbl.OnVoiceProcessingPassStart(vcb, bytes_req);
        }

        const src_ch: usize = @min(@as(usize, base.input_channels), XAUDIO2_MAX_AUDIO_CHANNELS);
        const src_rate: f64 = @floatFromInt(base.input_sample_rate);
        const step: f64 = @as(f64, src.freq_ratio) * (src_rate / dst_rate);

        // Determine if routed to a SubmixVoice (first send) or directly to master
        var target_submix: ?*VoiceBase = null;
        if (base.send_count > 0) {
            if (base.sends[0]) |send_ptr| {
                if (voiceBaseFromPtr(send_ptr)) |sb| {
                    if (sb.kind == .submix) target_submix = sb;
                }
            }
        }

        const route_dst_ch: usize = if (target_submix) |sb|
            @min(@as(usize, sb.input_channels), XAUDIO2_MAX_AUDIO_CHANNELS)
        else
            dst_ch;

        if (!base.has_custom_matrix and (base.matrix_src_ch != src_ch or base.matrix_dst_ch != route_dst_ch)) {
            base.initIdentityMatrix(@intCast(src_ch), @intCast(route_dst_ch));
        }

        const bytes_per_frame: usize = if (src.block_align > 0) src.block_align else src_ch * (@as(usize, src.bits_per_sample) / 8);
        if (bytes_per_frame == 0) continue;

        var f: usize = 0;
        while (f < frames) {
            g_lock.lock();
            if (src.queue_count == 0) {
                g_lock.unlock();
                break;
            }
            const head_idx = src.queue_head;
            const q = &g_source_queues[si][head_idx];
            var fire_buf_start = false;
            const q_buf = q.buf;
            const buf_ctx = q_buf.pContext;
            var cur_frame_pos = q.frame_pos;
            var cur_loops = q.loops_remaining;
            const exit_loop = src.exit_loop_flag;
            if (!q.started) {
                q.started = true;
                fire_buf_start = true;
            }
            g_lock.unlock();

            if (fire_buf_start) {
                if (src.callback) |vcb| vcb.lpVtbl.OnBufferStart(vcb, buf_ctx);
            }

            const total_buf_frames: usize = q_buf.AudioBytes / bytes_per_frame;
            const play_begin: usize = q_buf.PlayBegin;
            const play_len: usize = if (q_buf.PlayLength == 0)
                (if (total_buf_frames > play_begin) total_buf_frames - play_begin else 0)
            else
                @min(@as(usize, q_buf.PlayLength), if (total_buf_frames > play_begin) total_buf_frames - play_begin else 0);
            const play_end: usize = play_begin + play_len;

            const loop_begin: usize = q_buf.LoopBegin;
            const loop_end: usize = if (q_buf.LoopLength == 0) play_end else @min(loop_begin + q_buf.LoopLength, play_end);
            const play_end_f: f64 = @floatFromInt(play_end);
            const loop_end_f: f64 = @floatFromInt(loop_end);
            const loop_begin_f: f64 = @floatFromInt(loop_begin);

            var buf_finished = false;
            var loop_ended = false;
            var samples_added: u64 = 0;

            while (f < frames) : (f += 1) {
                const pos_int: usize = @intFromFloat(@max(cur_frame_pos, 0.0));
                const frac: f32 = @floatCast(@max(cur_frame_pos, 0.0) - @as(f64, @floatFromInt(pos_int)));

                if (pos_int < play_end and q_buf.pAudioData != null) {
                    const data = q_buf.pAudioData.?;
                    const next_int: usize = if (pos_int + 1 < play_end) pos_int + 1 else pos_int;

                    var src_samples: [XAUDIO2_MAX_AUDIO_CHANNELS]f32 = @splat(0.0);
                    for (0..src_ch) |sc| {
                        const s0 = decodePcmSample(data, pos_int, sc, src_ch, src.format_tag, src.bits_per_sample);
                        const s1 = decodePcmSample(data, next_int, sc, src_ch, src.format_tag, src.bits_per_sample);
                        const raw_sample = s0 + (s1 - s0) * frac;
                        const filtered = base.svf[sc].process(raw_sample, base.filter);
                        src_samples[sc] = filtered * base.volume * base.channel_volumes[sc];
                    }

                    // Channel matrix mix (Native H)
                    var routed: [XAUDIO2_MAX_AUDIO_CHANNELS]f32 = @splat(0.0);
                    const mat_sc: usize = @min(@as(usize, base.matrix_src_ch), src_ch);
                    const mat_dc: usize = @min(@as(usize, base.matrix_dst_ch), route_dst_ch);
                    dsp_h.xaudio_dsp_core_h__xaudio_mix_matrix(&src_samples, &base.output_matrix, mat_sc, mat_dc, &routed);

                    // Apply submix filter/volume/matrix if routed through a SubmixVoice
                    if (target_submix) |sb| {
                        var sub_filt: [XAUDIO2_MAX_AUDIO_CHANNELS]f32 = @splat(0.0);
                        for (0..route_dst_ch) |sc| {
                            sub_filt[sc] = sb.svf[sc].process(routed[sc], sb.filter) * sb.volume * sb.channel_volumes[sc];
                        }
                        if (!sb.has_custom_matrix and (sb.matrix_src_ch != route_dst_ch or sb.matrix_dst_ch != dst_ch)) {
                            sb.initIdentityMatrix(@intCast(route_dst_ch), @intCast(dst_ch));
                        }
                        const sm_sc: usize = @min(@as(usize, sb.matrix_src_ch), route_dst_ch);
                        const sm_dc: usize = @min(@as(usize, sb.matrix_dst_ch), dst_ch);
                        for (0..sm_dc) |dc| {
                            var acc: f32 = 0.0;
                            for (0..sm_sc) |sc| {
                                acc += sub_filt[sc] * sb.output_matrix[dc * sm_sc + sc];
                            }
                            out_interleaved[f * dst_ch + dc] += acc;
                        }
                    } else {
                        for (0..dst_ch) |dc| {
                            out_interleaved[f * dst_ch + dc] += routed[dc];
                        }
                    }

                    samples_added += 1;
                }

                cur_frame_pos += step;

                if (cur_loops > 0 and !exit_loop and loop_end > loop_begin and cur_frame_pos >= loop_end_f) {
                    cur_frame_pos = loop_begin_f + (cur_frame_pos - loop_end_f);
                    if (cur_loops != XAUDIO2_LOOP_INFINITE) {
                        cur_loops -= 1;
                    }
                    loop_ended = true;
                    f += 1;
                    break;
                } else if (cur_frame_pos >= play_end_f) {
                    buf_finished = true;
                    f += 1;
                    break;
                }
            }

            if (buf_finished) {
                g_lock.lock();
                src.samples_played += samples_added;
                const still_same = src.queue_count > 0 and src.queue_head == head_idx;
                const eos = (q_buf.Flags & XAUDIO2_END_OF_STREAM) != 0;
                if (still_same) {
                    src.queue_head = @intCast((src.queue_head + 1) % XAUDIO2_MAX_QUEUED_BUFFERS);
                    src.queue_count -= 1;
                }
                src.exit_loop_flag = false;
                g_lock.unlock();
                if (still_same) {
                    if (src.callback) |vcb| {
                        vcb.lpVtbl.OnBufferEnd(vcb, buf_ctx);
                        if (eos) vcb.lpVtbl.OnStreamEnd(vcb);
                    }
                }
            } else {
                g_lock.lock();
                src.samples_played += samples_added;
                if (src.queue_count > 0 and src.queue_head == head_idx) {
                    g_source_queues[si][head_idx].frame_pos = cur_frame_pos;
                    g_source_queues[si][head_idx].loops_remaining = cur_loops;
                }
                g_lock.unlock();
                if (loop_ended) {
                    if (src.callback) |vcb| vcb.lpVtbl.OnLoopEnd(vcb, buf_ctx);
                }
            }
        }

        if (src.callback) |vcb| {
            vcb.lpVtbl.OnVoiceProcessingPassEnd(vcb);
        }
    }

    // Apply mastering volume, per-channel master volumes, and master effect chain
    for (0..frames) |f| {
        for (0..dst_ch) |dc| {
            const idx = f * dst_ch + dc;
            const filtered = master_base.svf[dc].process(out_interleaved[idx], master_base.filter);
            out_interleaved[idx] = filtered * master_base.volume * master_base.channel_volumes[dc];
        }
    }
    applyVoiceEffectChain(master_base, out_interleaved[0..total_samples], frames, dst_ch);
    dsp_h.xaudio_dsp_core_h__xaudio_clamp_master_f32(out_interleaved.ptr, total_samples);

    eng.quanta_rendered += 1;
    eng.samples_rendered += frames;

    if (eng.callback) |ecb| {
        ecb.lpVtbl.OnProcessingPassEnd(ecb);
    }

    return frames;
}

// --- IXAudio2 COM Methods ---

fn xa2QueryInterface(self_raw: *anyopaque, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    const iid = riid orelse {
        out.* = null;
        return E_INVALIDARG;
    };
    if (guidEql(iid.*, IID_IUnknown) or guidEql(iid.*, IID_IXAudio2_27) or
        guidEql(iid.*, IID_IXAudio2_28) or guidEql(iid.*, IID_IXAudio2_29))
    {
        out.* = self_raw;
        _ = xa2AddRef(self_raw);
        return S_OK;
    }
    out.* = null;
    return E_NOINTERFACE;
}

fn xa2AddRef(self_raw: *anyopaque) callconv(win_cc) u32 {
    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    eng.ref_count += 1;
    return eng.ref_count;
}

fn xa2Release(self_raw: *anyopaque) callconv(win_cc) u32 {
    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    if (eng.ref_count > 1) {
        eng.ref_count -= 1;
        return eng.ref_count;
    }
    g_lock.lock();
    defer g_lock.unlock();
    eng.ref_count = 0;
    eng.in_use = false;
    eng.running = false;
    decObjects();
    return 0;
}

fn xa2GetDeviceCount(_: *anyopaque, p_count: ?*u32) callconv(win_cc) i32 {
    const out = p_count orelse return E_INVALIDARG;
    out.* = 1;
    return S_OK;
}

fn xa2GetDeviceDetails(_: *anyopaque, idx: u32, p_details: ?*XAUDIO2_DEVICE_DETAILS) callconv(win_cc) i32 {
    const out = p_details orelse return E_INVALIDARG;
    if (idx != 0) return XAUDIO2_E_INVALID_CALL;
    out.* = std.mem.zeroes(XAUDIO2_DEVICE_DETAILS);
    writeUtf16Ascii(&out.DeviceID, "VODKA_DEFAULT_AUDIO_ENDPOINT");
    writeUtf16Ascii(&out.DisplayName, "Vodka Spatial Audio Device");
    out.Role = 0x0000000F; // GlobalDefaultDevice
    out.OutputFormat = .{
        .wFormatTag = WAVE_FORMAT_IEEE_FLOAT,
        .nChannels = 2,
        .nSamplesPerSec = 48000,
        .nAvgBytesPerSec = 48000 * 2 * 4,
        .nBlockAlign = 8,
        .wBitsPerSample = 32,
        .cbSize = 0,
    };
    return S_OK;
}

fn xa2Initialize(self_raw: *anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    eng.running = true;
    return S_OK;
}

fn xa2RegisterForCallbacks(self_raw: *anyopaque, p_cb: ?*IXAudio2EngineCallback) callconv(win_cc) i32 {
    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    eng.callback = p_cb;
    return S_OK;
}

fn xa2UnregisterForCallbacks(self_raw: *anyopaque, p_cb: ?*IXAudio2EngineCallback) callconv(win_cc) void {
    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    if (eng.callback == p_cb) eng.callback = null;
}

fn xa2CreateSourceVoice(
    self_raw: *anyopaque,
    pp_voice: ?*?*anyopaque,
    p_fmt: ?*const WAVEFORMATEX,
    flags: u32,
    max_freq_ratio: f32,
    p_callback: ?*IXAudio2VoiceCallback,
    p_sends: ?*const XAUDIO2_VOICE_SENDS,
    p_effects: ?*const XAUDIO2_EFFECT_CHAIN,
) callconv(win_cc) i32 {
    const out = pp_voice orelse return E_INVALIDARG;
    const fmt = p_fmt orelse return E_INVALIDARG;
    if (fmt.nChannels == 0 or fmt.nChannels > XAUDIO2_MAX_AUDIO_CHANNELS or fmt.nSamplesPerSec == 0) {
        return E_INVALIDARG;
    }

    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    g_lock.lock();
    var slot_idx: ?usize = null;
    for (0..MAX_SOURCES) |i| {
        if (!g_sources[i].in_use) {
            slot_idx = i;
            break;
        }
    }
    const si = slot_idx orelse {
        g_lock.unlock();
        return E_OUTOFMEMORY;
    };

    const base_idx: u8 = @intCast(MAX_MASTERS + MAX_SUBMIXES + si);
    const dst_ch: u32 = if (eng.master_idx >= 0 and g_masters[@intCast(eng.master_idx)].in_use)
        g_voice_bases[g_masters[@intCast(eng.master_idx)].base_idx].input_channels
    else
        2;

    var base = &g_voice_bases[base_idx];
    base.* = .{
        .kind = .source,
        .engine_idx = eng.pool_idx,
        .creation_flags = flags,
        .active_flags = flags,
        .input_channels = fmt.nChannels,
        .input_sample_rate = fmt.nSamplesPerSec,
    };
    base.initIdentityMatrix(fmt.nChannels, dst_ch);

    var effective_fmt_tag: u16 = fmt.wFormatTag;
    if (fmt.wFormatTag == WAVE_FORMAT_EXTENSIBLE and fmt.cbSize >= 22) {
        // WAVEFORMATEXTENSIBLE: SubFormat GUID starts at byte offset 24 (18 + 2 + 4).
        // KSDATAFORMAT_SUBTYPE_IEEE_FLOAT has Data1 == 0x00000003.
        const raw_bytes: [*]const u8 = @ptrCast(fmt);
        const sub_d1 = std.mem.readInt(u32, raw_bytes[24..28], .little);
        effective_fmt_tag = if (sub_d1 == 0x00000003) WAVE_FORMAT_IEEE_FLOAT else WAVE_FORMAT_PCM;
    }

    g_sources[si] = .{
        .lpVtbl = &g_source_voice_vtbl,
        .in_use = true,
        .started = false,
        .exit_loop_flag = false,
        .format_tag = effective_fmt_tag,
        .bits_per_sample = fmt.wBitsPerSample,
        .block_align = if (fmt.nBlockAlign > 0) fmt.nBlockAlign else fmt.nChannels * (fmt.wBitsPerSample / 8),
        .freq_ratio = 1.0,
        .max_freq_ratio = if (max_freq_ratio > 0.0) max_freq_ratio else XAUDIO2_DEFAULT_FREQ_RATIO,
        .callback = p_callback,
        .samples_played = 0,
        .queue_head = 0,
        .queue_count = 0,
        .base_idx = base_idx,
    };
    g_lock.unlock();

    const voice_ptr: *anyopaque = @ptrCast(&g_sources[si]);
    if (p_sends != null) {
        const hr = voiceSetOutputVoices(voice_ptr, p_sends);
        if (hr != S_OK) {
            voiceDestroyVoice(voice_ptr);
            return hr;
        }
    }
    if (p_effects != null) {
        const hr = voiceSetEffectChain(voice_ptr, p_effects);
        if (hr != S_OK) {
            voiceDestroyVoice(voice_ptr);
            return hr;
        }
    }
    out.* = voice_ptr;
    return S_OK;
}

fn xa2CreateSubmixVoice(
    self_raw: *anyopaque,
    pp_voice: ?*?*anyopaque,
    input_channels: u32,
    input_sample_rate: u32,
    flags: u32,
    processing_stage: u32,
    p_sends: ?*const XAUDIO2_VOICE_SENDS,
    p_effects: ?*const XAUDIO2_EFFECT_CHAIN,
) callconv(win_cc) i32 {
    const out = pp_voice orelse return E_INVALIDARG;
    if (input_channels == 0 or input_channels > XAUDIO2_MAX_AUDIO_CHANNELS or input_sample_rate == 0) {
        return E_INVALIDARG;
    }

    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    g_lock.lock();
    var slot_idx: ?usize = null;
    for (0..MAX_SUBMIXES) |i| {
        if (!g_submixes[i].in_use) {
            slot_idx = i;
            break;
        }
    }
    const si = slot_idx orelse {
        g_lock.unlock();
        return E_OUTOFMEMORY;
    };

    const base_idx: u8 = @intCast(MAX_MASTERS + si);
    const dst_ch: u32 = if (eng.master_idx >= 0 and g_masters[@intCast(eng.master_idx)].in_use)
        g_voice_bases[g_masters[@intCast(eng.master_idx)].base_idx].input_channels
    else
        2;

    var base = &g_voice_bases[base_idx];
    base.* = .{
        .kind = .submix,
        .engine_idx = eng.pool_idx,
        .creation_flags = flags,
        .active_flags = flags,
        .input_channels = input_channels,
        .input_sample_rate = input_sample_rate,
    };
    base.initIdentityMatrix(input_channels, dst_ch);

    g_submixes[si] = .{
        .lpVtbl = &g_submix_voice_vtbl,
        .in_use = true,
        .processing_stage = processing_stage,
        .base_idx = base_idx,
    };
    g_lock.unlock();

    const voice_ptr: *anyopaque = @ptrCast(&g_submixes[si]);
    if (p_sends != null) _ = voiceSetOutputVoices(voice_ptr, p_sends);
    if (p_effects != null) _ = voiceSetEffectChain(voice_ptr, p_effects);
    out.* = voice_ptr;
    return S_OK;
}

const PUMP_MAX_FRAMES: usize = 960;
var g_pump_mix_bufs: [MAX_ENGINES][PUMP_MAX_FRAMES * XAUDIO2_MAX_AUDIO_CHANNELS]f32 = std.mem.zeroes([MAX_ENGINES][PUMP_MAX_FRAMES * XAUDIO2_MAX_AUDIO_CHANNELS]f32);

const win_rt = if (builtin.os.tag == .windows) struct {
    extern "kernel32" fn CreateThread(
        lpThreadAttributes: ?*anyopaque,
        dwStackSize: usize,
        lpStartAddress: *const fn (?*anyopaque) callconv(.winapi) u32,
        lpParameter: ?*anyopaque,
        dwCreationFlags: u32,
        lpThreadId: ?*u32,
    ) callconv(.winapi) usize;
    extern "kernel32" fn CloseHandle(hObject: usize) callconv(.winapi) i32;
    extern "kernel32" fn CreateEventW(lpAttr: ?*anyopaque, bManualReset: i32, bInitialState: i32, lpName: ?[*:0]const u16) callconv(.winapi) usize;
    extern "kernel32" fn WaitForSingleObject(hHandle: usize, dwMilliseconds: u32) callconv(.winapi) u32;
    extern "kernel32" fn Sleep(dwMilliseconds: u32) callconv(.winapi) void;
    extern "ole32" fn CoCreateInstance(
        rclsid: *const GUID,
        pUnkOuter: ?*anyopaque,
        dwClsContext: u32,
        riid: *const GUID,
        ppv: *?*anyopaque,
    ) callconv(.winapi) i32;

    const CLSID_MMDeviceEnumerator = GUID{ .Data1 = 0xBCDE0395, .Data2 = 0xE52F, .Data3 = 0x467C, .Data4 = .{ 0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E } };
    const IID_IMMDeviceEnumerator = GUID{ .Data1 = 0xA95664D2, .Data2 = 0x9614, .Data3 = 0x4F35, .Data4 = .{ 0xA7, 0x46, 0xDE, 0x8D, 0xB6, 0x36, 0x17, 0xE6 } };
    const IID_IAudioClient = GUID{ .Data1 = 0x1CB9AD4C, .Data2 = 0xDBFA, .Data3 = 0x4C32, .Data4 = .{ 0xB1, 0x78, 0xC2, 0xF5, 0x68, 0xA7, 0x03, 0xB2 } };
    const IID_IAudioRenderClient = GUID{ .Data1 = 0xF294ACFC, .Data2 = 0x3146, .Data3 = 0x4483, .Data4 = .{ 0xA7, 0xBF, 0xAD, 0xDC, 0xA7, 0xC2, 0x60, 0xE2 } };

    const IMMDeviceEnumeratorVtbl = extern struct {
        QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32,
        AddRef: *const fn (*anyopaque) callconv(.winapi) u32,
        Release: *const fn (*anyopaque) callconv(.winapi) u32,
        EnumAudioEndpoints: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(.winapi) i32,
        GetDefaultAudioEndpoint: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(.winapi) i32,
    };
    const IMMDeviceVtbl = extern struct {
        QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32,
        AddRef: *const fn (*anyopaque) callconv(.winapi) u32,
        Release: *const fn (*anyopaque) callconv(.winapi) u32,
        Activate: *const fn (*anyopaque, *const GUID, u32, ?*anyopaque, *?*anyopaque) callconv(.winapi) i32,
    };
    const IAudioClientVtbl = extern struct {
        QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32,
        AddRef: *const fn (*anyopaque) callconv(.winapi) u32,
        Release: *const fn (*anyopaque) callconv(.winapi) u32,
        Initialize: *const fn (*anyopaque, u32, u32, i64, i64, *const WAVEFORMATEX, ?*const anyopaque) callconv(.winapi) i32,
        GetBufferSize: *const fn (*anyopaque, *u32) callconv(.winapi) i32,
        GetStreamLatency: *const fn (*anyopaque, *i64) callconv(.winapi) i32,
        GetCurrentPadding: *const fn (*anyopaque, *u32) callconv(.winapi) i32,
        IsFormatSupported: *const fn (*anyopaque, u32, ?*const WAVEFORMATEX, ?*?*WAVEFORMATEX) callconv(.winapi) i32,
        GetMixFormat: *const fn (*anyopaque, *?*WAVEFORMATEX) callconv(.winapi) i32,
        GetDevicePeriod: *const fn (*anyopaque, ?*i64, ?*i64) callconv(.winapi) i32,
        Start: *const fn (*anyopaque) callconv(.winapi) i32,
        Stop: *const fn (*anyopaque) callconv(.winapi) i32,
        Reset: *const fn (*anyopaque) callconv(.winapi) i32,
        SetEventHandle: *const fn (*anyopaque, usize) callconv(.winapi) i32,
        GetService: *const fn (*anyopaque, *const GUID, *?*anyopaque) callconv(.winapi) i32,
    };
    const IAudioRenderClientVtbl = extern struct {
        QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32,
        AddRef: *const fn (*anyopaque) callconv(.winapi) u32,
        Release: *const fn (*anyopaque) callconv(.winapi) u32,
        GetBuffer: *const fn (*anyopaque, u32, *?[*]u8) callconv(.winapi) i32,
        ReleaseBuffer: *const fn (*anyopaque, u32, u32) callconv(.winapi) i32,
    };

    const ComObj = extern struct { lpVtbl: *const anyopaque };

    fn pumpThreadProc(param: ?*anyopaque) callconv(.winapi) u32 {
        const eng: *XAudio2Obj = @ptrCast(@alignCast(param orelse return 0));
        const pool_idx: usize = eng.pool_idx;
        if (pool_idx >= MAX_ENGINES) return 0;

        var p_enum: ?*anyopaque = null;
        var p_dev: ?*anyopaque = null;
        var p_client: ?*anyopaque = null;
        var p_render: ?*anyopaque = null;
        var h_event: usize = 0;
        var wasapi_buf_frames: u32 = 960;

        const m_idx = eng.master_idx;
        const dst_ch: u16 = if (m_idx >= 0 and g_masters[@intCast(m_idx)].in_use)
            @intCast(@min(@max(g_voice_bases[g_masters[@intCast(m_idx)].base_idx].input_channels, 1), XAUDIO2_MAX_AUDIO_CHANNELS))
        else
            2;
        const dst_rate: u32 = if (m_idx >= 0 and g_masters[@intCast(m_idx)].in_use)
            @max(g_voice_bases[g_masters[@intCast(m_idx)].base_idx].input_sample_rate, 8000)
        else
            48000;

        const wfx = WAVEFORMATEX{
            .wFormatTag = WAVE_FORMAT_IEEE_FLOAT,
            .nChannels = dst_ch,
            .nSamplesPerSec = dst_rate,
            .nAvgBytesPerSec = dst_rate * @as(u32, dst_ch) * 4,
            .nBlockAlign = dst_ch * 4,
            .wBitsPerSample = 32,
            .cbSize = 0,
        };

        // Try to attach to WASAPI render endpoint (backed by Vodka PipeWire/ALSA bridge)
        if (CoCreateInstance(&CLSID_MMDeviceEnumerator, null, 23, &IID_IMMDeviceEnumerator, &p_enum) == 0 and p_enum != null) {
            const enum_vtbl: *const IMMDeviceEnumeratorVtbl = @ptrCast(@alignCast(@as(*const ComObj, @ptrCast(@alignCast(p_enum.?))).lpVtbl));
            if (enum_vtbl.GetDefaultAudioEndpoint(p_enum.?, 0, 0, &p_dev) == 0 and p_dev != null) {
                const dev_vtbl: *const IMMDeviceVtbl = @ptrCast(@alignCast(@as(*const ComObj, @ptrCast(@alignCast(p_dev.?))).lpVtbl));
                if (dev_vtbl.Activate(p_dev.?, &IID_IAudioClient, 23, null, &p_client) == 0 and p_client != null) {
                    const ac_vtbl: *const IAudioClientVtbl = @ptrCast(@alignCast(@as(*const ComObj, @ptrCast(@alignCast(p_client.?))).lpVtbl));
                    // AUDCLNT_SHAREMODE_SHARED = 0, AUDCLNT_STREAMFLAGS_EVENTCALLBACK = 0x00040000
                    if (ac_vtbl.Initialize(p_client.?, 0, 0x00040000, 200_000, 0, &wfx, null) == 0) {
                        var got_buf: u32 = 0;
                        if (ac_vtbl.GetBufferSize(p_client.?, &got_buf) == 0 and got_buf > 0) {
                            wasapi_buf_frames = got_buf;
                        }
                        h_event = CreateEventW(null, 0, 0, null);
                        if (h_event != 0) _ = ac_vtbl.SetEventHandle(p_client.?, h_event);
                        _ = ac_vtbl.GetService(p_client.?, &IID_IAudioRenderClient, &p_render);
                        _ = ac_vtbl.Start(p_client.?);
                    }
                }
            }
        }

        const quantum_frames: u32 = dsp_h.xaudio_dsp_core_h__xaudio_quantum_frames(dst_rate, PUMP_MAX_FRAMES);
        const mix_slice = g_pump_mix_bufs[pool_idx][0 .. @as(usize, quantum_frames) * @as(usize, dst_ch)];

        while (eng.in_use) {
            if (h_event != 0) {
                _ = WaitForSingleObject(h_event, 20);
            } else {
                Sleep(10);
            }
            if (!eng.in_use) break;
            if (!eng.running or eng.master_idx < 0) continue;

            if (p_client != null and p_render != null) {
                const ac_vtbl: *const IAudioClientVtbl = @ptrCast(@alignCast(@as(*const ComObj, @ptrCast(@alignCast(p_client.?))).lpVtbl));
                const rc_vtbl: *const IAudioRenderClientVtbl = @ptrCast(@alignCast(@as(*const ComObj, @ptrCast(@alignCast(p_render.?))).lpVtbl));
                var padding: u32 = 0;
                if (ac_vtbl.GetCurrentPadding(p_client.?, &padding) == 0) {
                    var submitted_quanta: u32 = 0;
                    while (submitted_quanta < 2 and dsp_h.xaudio_dsp_core_h__xaudio_wasapi_can_submit(wasapi_buf_frames, padding, quantum_frames)) : (submitted_quanta += 1) {
                        const mixed = mixAudioFrames(@ptrCast(eng), mix_slice, quantum_frames);
                        if (mixed == 0) break;
                        var dst_buf: ?[*]u8 = null;
                        if (rc_vtbl.GetBuffer(p_render.?, @intCast(mixed), &dst_buf) == 0 and dst_buf != null) {
                            const src_bytes = std.mem.sliceAsBytes(mix_slice[0 .. mixed * @as(usize, dst_ch)]);
                            @memcpy(dst_buf.?[0..src_bytes.len], src_bytes);
                            _ = rc_vtbl.ReleaseBuffer(p_render.?, @intCast(mixed), 0);
                            padding += @intCast(mixed);
                        } else {
                            break;
                        }
                    }
                    continue;
                }
            }

            const mixed = mixAudioFrames(@ptrCast(eng), mix_slice, quantum_frames);
            if (mixed > 0 and p_render != null) {
                const rc_vtbl: *const IAudioRenderClientVtbl = @ptrCast(@alignCast(@as(*const ComObj, @ptrCast(@alignCast(p_render.?))).lpVtbl));
                var dst_buf: ?[*]u8 = null;
                if (rc_vtbl.GetBuffer(p_render.?, @intCast(mixed), &dst_buf) == 0 and dst_buf != null) {
                    const src_bytes = std.mem.sliceAsBytes(mix_slice[0 .. mixed * @as(usize, dst_ch)]);
                    @memcpy(dst_buf.?[0..src_bytes.len], src_bytes);
                    _ = rc_vtbl.ReleaseBuffer(p_render.?, @intCast(mixed), 0);
                }
            }
        }

        if (p_client) |c| {
            const ac_vtbl: *const IAudioClientVtbl = @ptrCast(@alignCast(@as(*const ComObj, @ptrCast(@alignCast(c))).lpVtbl));
            _ = ac_vtbl.Stop(c);
            _ = ac_vtbl.Release(c);
        }
        if (p_render) |r| {
            const rc_vtbl: *const IAudioRenderClientVtbl = @ptrCast(@alignCast(@as(*const ComObj, @ptrCast(@alignCast(r))).lpVtbl));
            _ = rc_vtbl.Release(r);
        }
        if (p_dev) |d| {
            const dev_vtbl: *const IMMDeviceVtbl = @ptrCast(@alignCast(@as(*const ComObj, @ptrCast(@alignCast(d))).lpVtbl));
            _ = dev_vtbl.Release(d);
        }
        if (p_enum) |e| {
            const enum_vtbl: *const IMMDeviceEnumeratorVtbl = @ptrCast(@alignCast(@as(*const ComObj, @ptrCast(@alignCast(e))).lpVtbl));
            _ = enum_vtbl.Release(e);
        }
        if (h_event != 0) _ = CloseHandle(h_event);
        eng.pump_started = 0;
        return 0;
    }

    pub fn ensurePumpStarted(eng: *XAudio2Obj) void {
        if (eng.pump_started != 0) return;
        eng.pump_started = 1;
        const h = CreateThread(null, 0, &pumpThreadProc, @ptrCast(eng), 0, null);
        if (h != 0) {
            _ = CloseHandle(h);
        } else {
            eng.pump_started = 0;
        }
    }
} else struct {
    pub fn ensurePumpStarted(_: *XAudio2Obj) void {}
};

fn xa2CreateMasteringVoiceImpl(
    self_raw: *anyopaque,
    pp_voice: ?*?*anyopaque,
    input_channels: u32,
    input_sample_rate: u32,
    flags: u32,
    p_effects: ?*const XAUDIO2_EFFECT_CHAIN,
) i32 {
    const out = pp_voice orelse return E_INVALIDARG;
    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    const ch = if (input_channels == XAUDIO2_DEFAULT_CHANNELS) 2 else input_channels;
    const rate = if (input_sample_rate == XAUDIO2_DEFAULT_SAMPLERATE) 48000 else input_sample_rate;
    if (ch > XAUDIO2_MAX_AUDIO_CHANNELS) return E_INVALIDARG;

    g_lock.lock();
    var slot_idx: ?usize = null;
    for (0..MAX_MASTERS) |i| {
        if (!g_masters[i].in_use) {
            slot_idx = i;
            break;
        }
    }
    const mi = slot_idx orelse {
        g_lock.unlock();
        return E_OUTOFMEMORY;
    };

    const base_idx: u8 = @intCast(mi);
    var base = &g_voice_bases[base_idx];
    base.* = .{
        .kind = .mastering,
        .engine_idx = eng.pool_idx,
        .creation_flags = flags,
        .active_flags = flags,
        .input_channels = ch,
        .input_sample_rate = rate,
    };
    base.initIdentityMatrix(ch, ch);

    g_masters[mi] = .{
        .lpVtbl = &g_master_voice_vtbl,
        .in_use = true,
        .channel_mask = defaultChannelMask(ch),
        .base_idx = base_idx,
    };
    eng.master_idx = @intCast(mi);
    g_lock.unlock();

    const voice_ptr: *anyopaque = @ptrCast(&g_masters[mi]);
    if (p_effects != null) _ = voiceSetEffectChain(voice_ptr, p_effects);
    win_rt.ensurePumpStarted(eng);
    out.* = voice_ptr;
    return S_OK;
}

fn xa2CreateMasteringVoice(
    self_raw: *anyopaque,
    pp_voice: ?*?*anyopaque,
    input_channels: u32,
    input_sample_rate: u32,
    flags: u32,
    _: ?[*:0]const u16,
    p_effects: ?*const XAUDIO2_EFFECT_CHAIN,
    _: u32,
) callconv(win_cc) i32 {
    return xa2CreateMasteringVoiceImpl(self_raw, pp_voice, input_channels, input_sample_rate, flags, p_effects);
}

fn xa2CreateMasteringVoiceLegacy(
    self_raw: *anyopaque,
    pp_voice: ?*?*anyopaque,
    input_channels: u32,
    input_sample_rate: u32,
    flags: u32,
    _: u32,
    p_effects: ?*const XAUDIO2_EFFECT_CHAIN,
) callconv(win_cc) i32 {
    return xa2CreateMasteringVoiceImpl(self_raw, pp_voice, input_channels, input_sample_rate, flags, p_effects);
}

fn xa2StartEngine(self_raw: *anyopaque) callconv(win_cc) i32 {
    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    eng.running = true;
    return S_OK;
}

fn xa2StopEngine(self_raw: *anyopaque) callconv(win_cc) void {
    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    eng.running = false;
}

fn xa2CommitChanges(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}

fn xa2GetPerformanceData(self_raw: *anyopaque, p_perf: ?*XAUDIO2_PERFORMANCE_DATA) callconv(win_cc) void {
    const out = p_perf orelse return;
    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    var active_src: u32 = 0;
    var total_src: u32 = 0;
    var active_sub: u32 = 0;
    var active_resamp: u32 = 0;
    var active_mat: u32 = 0;

    for (0..MAX_SOURCES) |i| {
        if (!g_sources[i].in_use) continue;
        const b = &g_voice_bases[g_sources[i].base_idx];
        if (b.engine_idx != eng.pool_idx) continue;
        total_src += 1;
        if (g_sources[i].started and g_sources[i].queue_count > 0) {
            active_src += 1;
            if (g_sources[i].freq_ratio != 1.0) active_resamp += 1;
            if (b.has_custom_matrix) active_mat += 1;
        }
    }
    for (0..MAX_SUBMIXES) |i| {
        if (!g_submixes[i].in_use) continue;
        if (g_voice_bases[g_submixes[i].base_idx].engine_idx == eng.pool_idx) {
            active_sub += 1;
        }
    }

    const mem_bytes: u32 = @intCast(@sizeOf(XAudio2Obj) +
        total_src * (@sizeOf(SourceVoiceObj) + @sizeOf(VoiceBase)) +
        active_sub * (@sizeOf(SubmixVoiceObj) + @sizeOf(VoiceBase)) +
        @sizeOf(MasteringVoiceObj));

    out.* = .{
        .AudioCyclesSinceLastQuery = @as(u64, eng.quanta_rendered) * 12000,
        .TotalCyclesSinceLastQuery = @as(u64, @max(eng.quanta_rendered, 1)) * 1_000_000,
        .MinimumCyclesPerQuantum = if (eng.quanta_rendered > 0) 8000 else 0,
        .MaximumCyclesPerQuantum = if (eng.quanta_rendered > 0) 16000 else 0,
        .MemoryUsageInBytes = mem_bytes,
        .CurrentLatencyInSamples = 480, // 10ms quantum @ 48kHz
        .GlitchesSinceEngineStarted = 0,
        .ActiveSourceVoiceCount = active_src,
        .TotalSourceVoiceCount = total_src,
        .ActiveSubmixVoiceCount = active_sub,
        .ActiveResamplerCount = active_resamp,
        .ActiveMatrixMixCount = active_mat,
        .ActiveXmaSourceVoices = 0,
        .ActiveXmaStreams = 0,
    };
}

fn xa2SetDebugConfiguration(self_raw: *anyopaque, p_cfg: ?*const XAUDIO2_DEBUG_CONFIGURATION, _: ?*anyopaque) callconv(win_cc) void {
    const eng: *XAudio2Obj = @ptrCast(@alignCast(self_raw));
    if (p_cfg) |cfg| {
        eng.debug_cfg = cfg.*;
    } else {
        eng.debug_cfg = std.mem.zeroes(XAUDIO2_DEBUG_CONFIGURATION);
    }
}

pub const g_xa2_vtbl = IXAudio2Vtbl{
    .QueryInterface = &xa2QueryInterface,
    .AddRef = &xa2AddRef,
    .Release = &xa2Release,
    .RegisterForCallbacks = &xa2RegisterForCallbacks,
    .UnregisterForCallbacks = &xa2UnregisterForCallbacks,
    .CreateSourceVoice = &xa2CreateSourceVoice,
    .CreateSubmixVoice = &xa2CreateSubmixVoice,
    .CreateMasteringVoice = &xa2CreateMasteringVoice,
    .StartEngine = &xa2StartEngine,
    .StopEngine = &xa2StopEngine,
    .CommitChanges = &xa2CommitChanges,
    .GetPerformanceData = &xa2GetPerformanceData,
    .SetDebugConfiguration = &xa2SetDebugConfiguration,
};

pub const g_xa2_legacy_vtbl = IXAudio2LegacyVtbl{
    .QueryInterface = &xa2QueryInterface,
    .AddRef = &xa2AddRef,
    .Release = &xa2Release,
    .GetDeviceCount = &xa2GetDeviceCount,
    .GetDeviceDetails = &xa2GetDeviceDetails,
    .Initialize = &xa2Initialize,
    .RegisterForCallbacks = &xa2RegisterForCallbacks,
    .UnregisterForCallbacks = &xa2UnregisterForCallbacks,
    .CreateSourceVoice = &xa2CreateSourceVoice,
    .CreateSubmixVoice = &xa2CreateSubmixVoice,
    .CreateMasteringVoice = &xa2CreateMasteringVoiceLegacy,
    .StartEngine = &xa2StartEngine,
    .StopEngine = &xa2StopEngine,
    .CommitChanges = &xa2CommitChanges,
    .GetPerformanceData = &xa2GetPerformanceData,
    .SetDebugConfiguration = &xa2SetDebugConfiguration,
};

pub fn xaudio2CreateImpl(ver_minor: u32, pp_xa2: ?*?*anyopaque, flags: u32, _: u32) i32 {
    const out = pp_xa2 orelse return E_INVALIDARG;
    _ = flags;
    g_lock.lock();
    defer g_lock.unlock();

    for (0..MAX_ENGINES) |i| {
        if (!g_engines[i].in_use) {
            const vtbl_ptr: *const anyopaque = if (ver_minor < 8)
                @ptrCast(&g_xa2_legacy_vtbl)
            else
                @ptrCast(&g_xa2_vtbl);
            g_engines[i] = .{
                .lpVtbl = vtbl_ptr,
                .in_use = true,
                .version_minor = ver_minor,
                .ref_count = 1,
                .running = true,
                .pool_idx = @intCast(i),
                .master_idx = -1,
                .pump_started = 0,
                .callback = null,
                .debug_cfg = std.mem.zeroes(XAUDIO2_DEBUG_CONFIGURATION),
                .quanta_rendered = 0,
                .samples_rendered = 0,
            };
            incObjects();
            out.* = @ptrCast(&g_engines[i]);
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

// ============================================================================
// 5. X3DAudio (1.0 - 1.7) Spatial Audio Math Engine
// ============================================================================

pub const SPEAKER_FRONT_LEFT: u32 = 0x00000001;
pub const SPEAKER_FRONT_RIGHT: u32 = 0x00000002;
pub const SPEAKER_FRONT_CENTER: u32 = 0x00000004;
pub const SPEAKER_LOW_FREQUENCY: u32 = 0x00000008;
pub const SPEAKER_BACK_LEFT: u32 = 0x00000010;
pub const SPEAKER_BACK_RIGHT: u32 = 0x00000020;
pub const SPEAKER_SIDE_LEFT: u32 = 0x00000200;
pub const SPEAKER_SIDE_RIGHT: u32 = 0x00000400;

pub const SPEAKER_MONO: u32 = SPEAKER_FRONT_CENTER;
pub const SPEAKER_STEREO: u32 = SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT;
pub const SPEAKER_QUAD: u32 = SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT | SPEAKER_BACK_LEFT | SPEAKER_BACK_RIGHT;
pub const SPEAKER_5POINT1: u32 = SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT | SPEAKER_FRONT_CENTER | SPEAKER_LOW_FREQUENCY | SPEAKER_BACK_LEFT | SPEAKER_BACK_RIGHT;
pub const SPEAKER_7POINT1_SURROUND: u32 = SPEAKER_5POINT1 | SPEAKER_SIDE_LEFT | SPEAKER_SIDE_RIGHT;

pub const X3DAUDIO_SPEED_OF_SOUND: f32 = 343.5;

pub const X3DAUDIO_CALCULATE_MATRIX: u32 = 0x00000001;
pub const X3DAUDIO_CALCULATE_DELAY: u32 = 0x00000002;
pub const X3DAUDIO_CALCULATE_LPF_DIRECT: u32 = 0x00000004;
pub const X3DAUDIO_CALCULATE_LPF_REVERB: u32 = 0x00000008;
pub const X3DAUDIO_CALCULATE_REVERB: u32 = 0x00000010;
pub const X3DAUDIO_CALCULATE_DOPPLER: u32 = 0x00000020;
pub const X3DAUDIO_CALCULATE_EMITTER_ANGLE: u32 = 0x00000040;
pub const X3DAUDIO_CALCULATE_ZEROCENTER: u32 = 0x00010000;
pub const X3DAUDIO_CALCULATE_REDIRECT_TO_LFE: u32 = 0x00020000;

pub const X3DAUDIO_HANDLE = [20]u8;

pub const X3DAUDIO_VECTOR = extern struct {
    x: f32,
    y: f32,
    z: f32,
};

pub const X3DAUDIO_CONE = extern struct {
    InnerAngle: f32,
    OuterAngle: f32,
    InnerVolume: f32,
    OuterVolume: f32,
    InnerLPF: f32,
    OuterLPF: f32,
    InnerReverb: f32,
    OuterReverb: f32,
};

pub const X3DAUDIO_DISTANCE_CURVE_POINT = extern struct {
    Distance: f32,
    DSPSetting: f32,
};

pub const X3DAUDIO_DISTANCE_CURVE = extern struct {
    pPoints: ?[*]const X3DAUDIO_DISTANCE_CURVE_POINT,
    PointCount: u32,
};

pub const X3DAUDIO_LISTENER = extern struct {
    OrientFront: X3DAUDIO_VECTOR,
    OrientTop: X3DAUDIO_VECTOR,
    Position: X3DAUDIO_VECTOR,
    Velocity: X3DAUDIO_VECTOR,
    pCone: ?*const X3DAUDIO_CONE,
};

pub const X3DAUDIO_EMITTER = extern struct {
    pCone: ?*const X3DAUDIO_CONE,
    OrientFront: X3DAUDIO_VECTOR,
    OrientTop: X3DAUDIO_VECTOR,
    Position: X3DAUDIO_VECTOR,
    Velocity: X3DAUDIO_VECTOR,
    InnerRadius: f32,
    InnerRadiusAngle: f32,
    ChannelCount: u32,
    ChannelRadius: f32,
    pChannelAzimuths: ?[*]const f32,
    pVolumeCurve: ?*const X3DAUDIO_DISTANCE_CURVE,
    pLFECurve: ?*const X3DAUDIO_DISTANCE_CURVE,
    pLPFDirectCurve: ?*const X3DAUDIO_DISTANCE_CURVE,
    pLPFReverbCurve: ?*const X3DAUDIO_DISTANCE_CURVE,
    pReverbCurve: ?*const X3DAUDIO_DISTANCE_CURVE,
    CurveDistanceScaler: f32,
    DopplerScaler: f32,
};

pub const X3DAUDIO_DSP_SETTINGS = extern struct {
    pMatrixCoefficients: ?[*]f32,
    pDelayTimes: ?[*]f32,
    SrcChannelCount: u32,
    DstChannelCount: u32,
    LPFDirectCoefficient: f32,
    LPFReverbCoefficient: f32,
    ReverbLevel: f32,
    DopplerFactor: f32,
    EmitterToListenerAngle: f32,
    EmitterToListenerDistance: f32,
    EmitterVelocityComponent: f32,
    ListenerVelocityComponent: f32,
};

const X3DHandleState = extern struct {
    magic: u32,
    speaker_mask: u32,
    speed_of_sound: f32,
    channel_count: u32,
    flags: u32,
};

const X3D_MAGIC: u32 = 0x58334441; // "X3DA"

fn vecSub(a: X3DAUDIO_VECTOR, b: X3DAUDIO_VECTOR) X3DAUDIO_VECTOR {
    return .{ .x = a.x - b.x, .y = a.y - b.y, .z = a.z - b.z };
}

fn vecDot(a: X3DAUDIO_VECTOR, b: X3DAUDIO_VECTOR) f32 {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

fn vecCross(a: X3DAUDIO_VECTOR, b: X3DAUDIO_VECTOR) X3DAUDIO_VECTOR {
    return .{
        .x = a.y * b.z - a.z * b.y,
        .y = a.z * b.x - a.x * b.z,
        .z = a.x * b.y - a.y * b.x,
    };
}

fn vecLen(v: X3DAUDIO_VECTOR) f32 {
    return @sqrt(vecDot(v, v));
}

fn vecNorm(v: X3DAUDIO_VECTOR, fallback: X3DAUDIO_VECTOR) X3DAUDIO_VECTOR {
    const l = vecLen(v);
    if (l < 1e-6) return fallback;
    return .{ .x = v.x / l, .y = v.y / l, .z = v.z / l };
}

fn evalCurve(p_curve: ?*const X3DAUDIO_DISTANCE_CURVE, norm_dist: f32, default_val: f32) f32 {
    const curve = p_curve orelse return default_val;
    if (curve.PointCount == 0 or curve.pPoints == null) return default_val;
    const pts = curve.pPoints.?;
    if (curve.PointCount == 1) return pts[0].DSPSetting;
    if (norm_dist <= pts[0].Distance) return pts[0].DSPSetting;
    const last = curve.PointCount - 1;
    if (norm_dist >= pts[last].Distance) return pts[last].DSPSetting;
    var i: u32 = 0;
    while (i + 1 < curve.PointCount) : (i += 1) {
        const a = pts[i];
        const b = pts[i + 1];
        if (norm_dist >= a.Distance and norm_dist <= b.Distance) {
            const span = b.Distance - a.Distance;
            if (span <= 1e-6) return b.DSPSetting;
            const t = (norm_dist - a.Distance) / span;
            return a.DSPSetting + (b.DSPSetting - a.DSPSetting) * t;
        }
    }
    return pts[last].DSPSetting;
}

fn evalCone(p_cone: ?*const X3DAUDIO_CONE, angle: f32) struct { vol: f32, lpf: f32, rev: f32 } {
    const cone = p_cone orelse return .{ .vol = 1.0, .lpf = 0.0, .rev = 1.0 };
    const half_inner = cone.InnerAngle * 0.5;
    const half_outer = cone.OuterAngle * 0.5;
    if (angle <= half_inner) {
        return .{ .vol = cone.InnerVolume, .lpf = cone.InnerLPF, .rev = cone.InnerReverb };
    }
    if (angle >= half_outer or half_outer <= half_inner + 1e-6) {
        return .{ .vol = cone.OuterVolume, .lpf = cone.OuterLPF, .rev = cone.OuterReverb };
    }
    const t = (angle - half_inner) / (half_outer - half_inner);
    return .{
        .vol = cone.InnerVolume + (cone.OuterVolume - cone.InnerVolume) * t,
        .lpf = cone.InnerLPF + (cone.OuterLPF - cone.InnerLPF) * t,
        .rev = cone.InnerReverb + (cone.OuterReverb - cone.InnerReverb) * t,
    };
}

const SpeakerLayout = struct {
    count: usize,
    is_lfe: [XAUDIO2_MAX_AUDIO_CHANNELS]bool,
    is_center: [XAUDIO2_MAX_AUDIO_CHANNELS]bool,
    azimuth: [XAUDIO2_MAX_AUDIO_CHANNELS]f32, // radians in [-pi, pi], 0 = front, +pi/2 = right
};

fn buildSpeakerLayout(mask: u32, dst_ch: usize) SpeakerLayout {
    var layout = SpeakerLayout{
        .count = 0,
        .is_lfe = @splat(false),
        .is_center = @splat(false),
        .azimuth = @splat(0.0),
    };
    const is_stereo_only = (mask == SPEAKER_STEREO) or (dst_ch == 2 and mask == 0);
    const has_sides = (mask & (SPEAKER_SIDE_LEFT | SPEAKER_SIDE_RIGHT)) != 0;

    const defs = [_]struct { bit: u32, az: f32, lfe: bool, ctr: bool }{
        .{ .bit = SPEAKER_FRONT_LEFT, .az = if (is_stereo_only) -math.pi * 0.5 else -math.pi / 6.0, .lfe = false, .ctr = false },
        .{ .bit = SPEAKER_FRONT_RIGHT, .az = if (is_stereo_only) math.pi * 0.5 else math.pi / 6.0, .lfe = false, .ctr = false },
        .{ .bit = SPEAKER_FRONT_CENTER, .az = 0.0, .lfe = false, .ctr = true },
        .{ .bit = SPEAKER_LOW_FREQUENCY, .az = 0.0, .lfe = true, .ctr = false },
        .{ .bit = SPEAKER_BACK_LEFT, .az = if (has_sides) -5.0 * math.pi / 6.0 else -2.0 * math.pi / 3.0, .lfe = false, .ctr = false },
        .{ .bit = SPEAKER_BACK_RIGHT, .az = if (has_sides) 5.0 * math.pi / 6.0 else 2.0 * math.pi / 3.0, .lfe = false, .ctr = false },
        .{ .bit = SPEAKER_SIDE_LEFT, .az = -math.pi * 0.5, .lfe = false, .ctr = false },
        .{ .bit = SPEAKER_SIDE_RIGHT, .az = math.pi * 0.5, .lfe = false, .ctr = false },
    };

    for (defs) |d| {
        if ((mask & d.bit) != 0 and layout.count < dst_ch and layout.count < XAUDIO2_MAX_AUDIO_CHANNELS) {
            layout.is_lfe[layout.count] = d.lfe;
            layout.is_center[layout.count] = d.ctr;
            layout.azimuth[layout.count] = d.az;
            layout.count += 1;
        }
    }

    // Fallback when mask didn't match dst_ch
    if (layout.count == 0) {
        const n: usize = @min(dst_ch, XAUDIO2_MAX_AUDIO_CHANNELS);
        layout.count = n;
        if (n == 1) {
            layout.azimuth[0] = 0.0;
        } else if (n == 2) {
            layout.azimuth[0] = -math.pi * 0.5;
            layout.azimuth[1] = math.pi * 0.5;
        } else {
            for (0..n) |i| {
                const frac = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
                layout.azimuth[i] = -math.pi + frac * (2.0 * math.pi);
            }
        }
    }
    return layout;
}

fn wrapAngleDiff(a: f32, b: f32) f32 {
    var d = a - b;
    while (d > math.pi) d -= 2.0 * math.pi;
    while (d < -math.pi) d += 2.0 * math.pi;
    return d;
}

/// Constant-power pairwise angular VBAP panning for a given azimuth angle.
fn computePanGains(layout: SpeakerLayout, az: f32, zero_center: bool, out_gains: *[XAUDIO2_MAX_AUDIO_CHANNELS]f32) void {
    out_gains.* = @splat(0.0);

    // Collect directional (non-LFE, optionally non-center) speaker indices sorted by azimuth
    var idxs: [XAUDIO2_MAX_AUDIO_CHANNELS]usize = @splat(0);
    var azs: [XAUDIO2_MAX_AUDIO_CHANNELS]f32 = @splat(0.0);
    var n: usize = 0;
    for (0..layout.count) |i| {
        if (layout.is_lfe[i]) continue;
        if (zero_center and layout.is_center[i]) continue;
        idxs[n] = i;
        azs[n] = layout.azimuth[i];
        n += 1;
    }
    if (n == 0) return;
    if (n == 1) {
        out_gains[idxs[0]] = 1.0;
        return;
    }

    // Insertion sort by azimuth ascending in [-pi, pi]
    for (1..n) |i| {
        const key_az = azs[i];
        const key_idx = idxs[i];
        var j: usize = i;
        while (j > 0 and azs[j - 1] > key_az) : (j -= 1) {
            azs[j] = azs[j - 1];
            idxs[j] = idxs[j - 1];
        }
        azs[j] = key_az;
        idxs[j] = key_idx;
    }

    // Special clean stereo cosine/sine panner when n == 2 at -pi/2 and +pi/2
    if (n == 2 and @abs(azs[0] + math.pi * 0.5) < 1e-3 and @abs(azs[1] - math.pi * 0.5) < 1e-3) {
        // sin(az) is -1 on full left, 0 on front/back, +1 on full right
        const pan = math.clamp(@sin(az), -1.0, 1.0); // [-1, 1]
        const theta = (pan + 1.0) * (math.pi * 0.25); // [0, pi/2]
        out_gains[idxs[0]] = @cos(theta);
        out_gains[idxs[1]] = @sin(theta);
        return;
    }

    // General multi-channel pairwise VBAP around the circle
    var lo: usize = n - 1;
    var hi: usize = 0;
    for (0..n) |i| {
        const next = (i + 1) % n;
        const a0 = azs[i];
        var a1 = azs[next];
        var target = az;
        if (next == 0) {
            a1 += 2.0 * math.pi;
            if (target < a0) target += 2.0 * math.pi;
        }
        if (target >= a0 and target <= a1) {
            lo = i;
            hi = next;
            const span = @max(a1 - a0, 1e-5);
            const t = math.clamp((target - a0) / span, 0.0, 1.0);
            out_gains[idxs[lo]] = @cos(t * (math.pi * 0.5));
            out_gains[idxs[hi]] = @sin(t * (math.pi * 0.5));
            return;
        }
    }

    // Fallback: nearest speaker
    var best: usize = 0;
    var best_d: f32 = 1e9;
    for (0..n) |i| {
        const d = @abs(wrapAngleDiff(az, azs[i]));
        if (d < best_d) {
            best_d = d;
            best = i;
        }
    }
    out_gains[idxs[best]] = 1.0;
}

pub fn x3daudioInitializeImpl(speaker_mask: u32, speed_of_sound: f32, p_instance: ?*X3DAUDIO_HANDLE) callconv(win_cc) i32 {
    const inst = p_instance orelse return E_INVALIDARG;
    if (speed_of_sound <= 0.0 or math.isNan(speed_of_sound)) return E_INVALIDARG;
    const ch_count: u32 = @max(@as(u32, @popCount(speaker_mask)), 1);
    const state = X3DHandleState{
        .magic = X3D_MAGIC,
        .speaker_mask = if (speaker_mask == 0) SPEAKER_STEREO else speaker_mask,
        .speed_of_sound = speed_of_sound,
        .channel_count = ch_count,
        .flags = 0,
    };
    inst.* = std.mem.toBytes(state);
    return S_OK;
}

pub fn x3daudioCalculateImpl(
    p_instance: ?*const X3DAUDIO_HANDLE,
    p_listener: ?*const X3DAUDIO_LISTENER,
    p_emitter: ?*const X3DAUDIO_EMITTER,
    flags: u32,
    p_dsp: ?*X3DAUDIO_DSP_SETTINGS,
) callconv(win_cc) void {
    const inst = p_instance orelse return;
    const listener = p_listener orelse return;
    const emitter = p_emitter orelse return;
    const dsp = p_dsp orelse return;

    const state = std.mem.bytesToValue(X3DHandleState, inst);
    const speed_of_sound = if (state.magic == X3D_MAGIC and state.speed_of_sound > 0.0) state.speed_of_sound else X3DAUDIO_SPEED_OF_SOUND;
    const speaker_mask = if (state.magic == X3D_MAGIC) state.speaker_mask else defaultChannelMask(dsp.DstChannelCount);

    // Vector from listener to emitter
    const l_to_e = vecSub(emitter.Position, listener.Position);
    const dist = vecLen(l_to_e);
    dsp.EmitterToListenerDistance = dist;

    // Listener orthonormal basis (left-handed: right = up x front)
    const l_front = vecNorm(listener.OrientFront, .{ .x = 0, .y = 0, .z = 1 });
    const l_up_raw = vecNorm(listener.OrientTop, .{ .x = 0, .y = 1, .z = 0 });
    const l_right = vecNorm(vecCross(l_up_raw, l_front), .{ .x = 1, .y = 0, .z = 0 });
    const l_up = vecNorm(vecCross(l_front, l_right), .{ .x = 0, .y = 1, .z = 0 });

    const dir_l_to_e = if (dist > 1e-6)
        X3DAUDIO_VECTOR{ .x = l_to_e.x / dist, .y = l_to_e.y / dist, .z = l_to_e.z / dist }
    else
        l_front;
    const dir_e_to_l = X3DAUDIO_VECTOR{ .x = -dir_l_to_e.x, .y = -dir_l_to_e.y, .z = -dir_l_to_e.z };

    // Transform direction into listener local frame
    const local_x = vecDot(dir_l_to_e, l_right);
    const local_y = vecDot(dir_l_to_e, l_up);
    const local_z = vecDot(dir_l_to_e, l_front);
    const azimuth = math.atan2(local_x, local_z);
    _ = math.asin(math.clamp(local_y, -1.0, 1.0)); // elevation available in listener frame

    // Emitter-to-listener orientation angle
    const e_front = vecNorm(emitter.OrientFront, .{ .x = 0, .y = 0, .z = 1 });
    const e_angle = math.acos(math.clamp(vecDot(e_front, dir_e_to_l), -1.0, 1.0));
    const l_angle = math.acos(math.clamp(vecDot(l_front, dir_l_to_e), -1.0, 1.0));
    if ((flags & X3DAUDIO_CALCULATE_EMITTER_ANGLE) != 0) {
        dsp.EmitterToListenerAngle = e_angle;
    }

    const e_cone = evalCone(emitter.pCone, e_angle);
    const l_cone = evalCone(listener.pCone, l_angle);

    // Distance normalization
    const dist_scaler = if (emitter.CurveDistanceScaler > 1e-6) emitter.CurveDistanceScaler else 1.0;
    const norm_dist = dist / dist_scaler;

    // Default inverse-distance attenuation (smoothly bounded at 1.0 for d <= scaler)
    const default_vol_atten: f32 = if (norm_dist <= 1.0) 1.0 else 1.0 / norm_dist;
    const vol_atten = math.clamp(evalCurve(emitter.pVolumeCurve, norm_dist, default_vol_atten) * e_cone.vol * l_cone.vol, 0.0, 100.0);

    // Doppler pitch shift: (c - v_listener) / (c - v_emitter) along E -> L axis
    const v_listener = vecDot(listener.Velocity, dir_e_to_l);
    const v_emitter = vecDot(emitter.Velocity, dir_e_to_l);
    dsp.ListenerVelocityComponent = v_listener;
    dsp.EmitterVelocityComponent = v_emitter;
    if ((flags & X3DAUDIO_CALCULATE_DOPPLER) != 0) {
        const d_scale = emitter.DopplerScaler;
        if (d_scale <= 0.0) {
            dsp.DopplerFactor = 1.0;
        } else {
            const vl = v_listener * d_scale;
            const ve = v_emitter * d_scale;
            const num = @max(speed_of_sound - vl, speed_of_sound * 0.01);
            const den = @max(speed_of_sound - ve, speed_of_sound * 0.01);
            dsp.DopplerFactor = math.clamp(num / den, 1.0 / 32.0, 32.0);
        }
    }

    // LPF direct & reverb coefficients
    if ((flags & X3DAUDIO_CALCULATE_LPF_DIRECT) != 0) {
        const default_lpf = math.clamp(1.0 / (1.0 + norm_dist * 0.05), 0.05, 1.0);
        const curve_lpf = evalCurve(emitter.pLPFDirectCurve, norm_dist, default_lpf);
        dsp.LPFDirectCoefficient = math.clamp(curve_lpf * (1.0 - e_cone.lpf * 0.5) * (1.0 - l_cone.lpf * 0.5), 0.0, 1.0);
    }
    if ((flags & X3DAUDIO_CALCULATE_LPF_REVERB) != 0) {
        const default_rev_lpf = math.clamp(0.75 / (1.0 + norm_dist * 0.08), 0.05, 1.0);
        dsp.LPFReverbCoefficient = math.clamp(evalCurve(emitter.pLPFReverbCurve, norm_dist, default_rev_lpf), 0.0, 1.0);
    }
    if ((flags & X3DAUDIO_CALCULATE_REVERB) != 0) {
        const default_rev = math.clamp(0.5 * default_vol_atten, 0.0, 1.0);
        dsp.ReverbLevel = math.clamp(evalCurve(emitter.pReverbCurve, norm_dist, default_rev) * e_cone.rev * l_cone.rev, 0.0, 1.0);
    }

    // Multi-channel speaker panning matrix
    if ((flags & X3DAUDIO_CALCULATE_MATRIX) != 0 and dsp.pMatrixCoefficients != null) {
        const mat = dsp.pMatrixCoefficients.?;
        const src_ch: usize = @min(@as(usize, @max(dsp.SrcChannelCount, 1)), XAUDIO2_MAX_AUDIO_CHANNELS);
        const dst_ch: usize = @min(@as(usize, @max(dsp.DstChannelCount, 1)), XAUDIO2_MAX_AUDIO_CHANNELS);
        const layout = buildSpeakerLayout(speaker_mask, dst_ch);
        const zero_center = (flags & X3DAUDIO_CALCULATE_ZEROCENTER) != 0;
        const redirect_lfe = (flags & X3DAUDIO_CALCULATE_REDIRECT_TO_LFE) != 0;
        const lfe_gain = evalCurve(emitter.pLFECurve, norm_dist, if (redirect_lfe) vol_atten else 0.0);

        // Inner radius omnidirectional blend factor (0 = full directional, 1 = full omni at d=0)
        const omni_blend: f32 = if (emitter.InnerRadius > 1e-6 and dist < emitter.InnerRadius)
            1.0 - (dist / emitter.InnerRadius)
        else
            0.0;

        var dir_speakers: usize = 0;
        for (0..layout.count) |dc| {
            if (!layout.is_lfe[dc] and !(zero_center and layout.is_center[dc])) dir_speakers += 1;
        }
        const omni_gain: f32 = if (dir_speakers > 0) 1.0 / @sqrt(@as(f32, @floatFromInt(dir_speakers))) else 0.0;

        for (0..src_ch) |sc| {
            var ch_az = azimuth;
            if (src_ch > 1 and emitter.pChannelAzimuths != null) {
                const offset_az = emitter.pChannelAzimuths.?[sc];
                const ch_x = emitter.Position.x + emitter.ChannelRadius * @sin(offset_az);
                const ch_z = emitter.Position.z + emitter.ChannelRadius * @cos(offset_az);
                const ch_vec = X3DAUDIO_VECTOR{
                    .x = ch_x - listener.Position.x,
                    .y = emitter.Position.y - listener.Position.y,
                    .z = ch_z - listener.Position.z,
                };
                const cx = vecDot(ch_vec, l_right);
                const cz = vecDot(ch_vec, l_front);
                ch_az = math.atan2(cx, cz);
            }

            var gains: [XAUDIO2_MAX_AUDIO_CHANNELS]f32 = @splat(0.0);
            computePanGains(layout, ch_az, zero_center, &gains);

            for (0..dst_ch) |dc| {
                const idx = dc * src_ch + sc;
                if (dc < layout.count and layout.is_lfe[dc]) {
                    mat[idx] = lfe_gain;
                } else if (dc < layout.count and zero_center and layout.is_center[dc]) {
                    mat[idx] = 0.0;
                } else {
                    const blended = gains[dc] * (1.0 - omni_blend) + omni_gain * omni_blend;
                    mat[idx] = blended * vol_atten;
                }
            }
        }
    }

    // Inter-speaker propagation delay times (milliseconds)
    if ((flags & X3DAUDIO_CALCULATE_DELAY) != 0 and dsp.pDelayTimes != null) {
        const delays = dsp.pDelayTimes.?;
        const dst_ch: usize = @min(@as(usize, @max(dsp.DstChannelCount, 1)), XAUDIO2_MAX_AUDIO_CHANNELS);
        const layout = buildSpeakerLayout(speaker_mask, dst_ch);
        const base_delay_ms = (dist / speed_of_sound) * 1000.0;
        // Max inter-aural time difference ~0.65ms based on speaker angular offset
        for (0..dst_ch) |dc| {
            const ang_diff = @abs(wrapAngleDiff(azimuth, layout.azimuth[dc]));
            delays[dc] = base_delay_ms + (ang_diff / math.pi) * 0.65;
        }
    }
}

// ============================================================================
// 6. XAPOFX (1.1 - 1.5) Dual-Interface COM & Real DSP Processors
// ============================================================================

pub const XAPO_BUFFER_SILENT: u32 = 0;
pub const XAPO_BUFFER_VALID: u32 = 1;
pub const XAPO_FLAG_CHANNELS_MUST_MATCH: u32 = 0x00000001;
pub const XAPO_FLAG_FRAMERATE_MUST_MATCH: u32 = 0x00000002;
pub const XAPO_FLAG_BITSPERSAMPLE_MUST_MATCH: u32 = 0x00000004;
pub const XAPO_FLAG_BUFFERCOUNT_MUST_MATCH: u32 = 0x00000008;
pub const XAPO_FLAG_INPLACE_REQUIRED: u32 = 0x00000020;
pub const XAPO_FLAG_INPLACE_SUPPORTED: u32 = 0x00000010;

pub const XAPO_REGISTRATION_PROPERTIES = extern struct {
    clsid: GUID,
    FriendlyName: [256]u16,
    CopyrightInfo: [256]u16,
    MajorVersion: u32,
    MinorVersion: u32,
    Flags: u32,
    MinInputBufferCount: u32,
    MaxInputBufferCount: u32,
    MinOutputBufferCount: u32,
    MaxOutputBufferCount: u32,
};

pub const XAPO_LOCKFORPROCESS_BUFFER_PARAMETERS = extern struct {
    pFormat: ?*const WAVEFORMATEX,
    MaxFrameCount: u32,
};

pub const XAPO_PROCESS_BUFFER_PARAMETERS = extern struct {
    pBuffer: ?*anyopaque,
    BufferFlags: u32,
    ValidFrameCount: u32,
};

pub const IXAPOVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetRegistrationProperties: *const fn (*anyopaque, ?*?*XAPO_REGISTRATION_PROPERTIES) callconv(win_cc) i32,
    IsInputFormatSupported: *const fn (*anyopaque, ?*const WAVEFORMATEX, ?*const WAVEFORMATEX, ?*?*WAVEFORMATEX) callconv(win_cc) i32,
    IsOutputFormatSupported: *const fn (*anyopaque, ?*const WAVEFORMATEX, ?*const WAVEFORMATEX, ?*?*WAVEFORMATEX) callconv(win_cc) i32,
    Initialize: *const fn (*anyopaque, ?*const anyopaque, u32) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque) callconv(win_cc) void,
    LockForProcess: *const fn (*anyopaque, u32, ?[*]const XAPO_LOCKFORPROCESS_BUFFER_PARAMETERS, u32, ?[*]const XAPO_LOCKFORPROCESS_BUFFER_PARAMETERS) callconv(win_cc) i32,
    UnlockForProcess: *const fn (*anyopaque) callconv(win_cc) void,
    Process: *const fn (*anyopaque, u32, ?[*]const XAPO_PROCESS_BUFFER_PARAMETERS, u32, ?[*]XAPO_PROCESS_BUFFER_PARAMETERS, DllBool) callconv(win_cc) void,
    CalcInputFrames: *const fn (*anyopaque, u32) callconv(win_cc) u32,
    CalcOutputFrames: *const fn (*anyopaque, u32) callconv(win_cc) u32,
};

pub const IXAPO = extern struct {
    lpVtbl: *const IXAPOVtbl,
};

pub const IXAPOParametersVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetParameters: *const fn (*anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    GetParameters: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
};

pub const IXAPOParameters = extern struct {
    lpVtbl: *const IXAPOParametersVtbl,
};

// XAPOFX Parameter Structs
pub const FXEQ_PARAMETERS = extern struct {
    FrequencyCenter0: f32 = 100.0,
    Gain0: f32 = 1.0,
    Bandwidth0: f32 = 1.0,
    FrequencyCenter1: f32 = 800.0,
    Gain1: f32 = 1.0,
    Bandwidth1: f32 = 1.0,
    FrequencyCenter2: f32 = 2000.0,
    Gain2: f32 = 1.0,
    Bandwidth2: f32 = 1.0,
    FrequencyCenter3: f32 = 10000.0,
    Gain3: f32 = 1.0,
    Bandwidth3: f32 = 1.0,
};

pub const FXMASTERINGLIMITER_PARAMETERS = extern struct {
    Release: u32 = 6,
    Loudness: u32 = 1000,
};

pub const FXREVERB_PARAMETERS = extern struct {
    Diffusion: f32 = 0.9,
    RoomSize: f32 = 0.6,
};

pub const FXECHO_PARAMETERS = extern struct {
    WetDryMix: f32 = 0.5,
    Feedback: f32 = 0.5,
    Delay: f32 = 500.0,
};

pub const XAUDIO2FX_VOLUMEMETER_LEVELS = extern struct {
    pPeakLevels: ?[*]f32,
    pRMSLevels: ?[*]f32,
    ChannelCount: u32,
};

const FxKind = enum(u8) {
    none = 0,
    eq = 1,
    limiter = 2,
    reverb = 3,
    echo = 4,
    volume_meter = 5,
};

const BiquadState = struct {
    z1: f32 = 0.0,
    z2: f32 = 0.0,
};

const BiquadCoeffs = struct {
    b0: f32 = 1.0,
    b1: f32 = 0.0,
    b2: f32 = 0.0,
    a1: f32 = 0.0,
    a2: f32 = 0.0,
};

fn computePeakingBiquad(fc: f32, gain_linear: f32, bw_octaves: f32, fs: f32) BiquadCoeffs {
    if (@abs(gain_linear - 1.0) < 1e-4 or fs <= 0.0) return .{};
    const freq = math.clamp(fc, 20.0, fs * 0.45);
    const w0 = 2.0 * math.pi * freq / fs;
    const cos_w0 = @cos(w0);
    const sin_w0 = @max(@sin(w0), 1e-5);
    const bw = math.clamp(bw_octaves, 0.1, 4.0);
    const a_gain = @sqrt(math.clamp(gain_linear, 0.01, 100.0));
    const alpha = sin_w0 * math.sinh((@log(@as(f32, 2.0)) * 0.5) * bw * (w0 / sin_w0));

    const b0 = 1.0 + alpha * a_gain;
    const b1 = -2.0 * cos_w0;
    const b2 = 1.0 - alpha * a_gain;
    const a0 = 1.0 + alpha / a_gain;
    const a1 = -2.0 * cos_w0;
    const a2 = 1.0 - alpha / a_gain;

    return .{
        .b0 = b0 / a0,
        .b1 = b1 / a0,
        .b2 = b2 / a0,
        .a1 = a1 / a0,
        .a2 = a2 / a0,
    };
}

fn processBiquad(s: *BiquadState, c: BiquadCoeffs, x: f32) f32 {
    const y = c.b0 * x + s.z1;
    s.z1 = c.b1 * x - c.a1 * y + s.z2;
    s.z2 = c.b2 * x - c.a2 * y;
    return y;
}

const REVERB_COMB_LENS = [4]usize{ 1116, 1188, 1277, 1356 };
const REVERB_ALLPASS_LENS = [2]usize{ 225, 556 };
const REVERB_MAX_COMB = 1400;
const REVERB_MAX_AP = 600;
const ECHO_MAX_FRAMES = 16384; // ~341ms @ 48kHz, supports arbitrary sample rates cleanly

const ReverbDsp = struct {
    params: FXREVERB_PARAMETERS = .{},
    comb_buf: [2][4][REVERB_MAX_COMB]f32 = std.mem.zeroes([2][4][REVERB_MAX_COMB]f32),
    comb_pos: [2][4]usize = std.mem.zeroes([2][4]usize),
    comb_lp: [2][4]f32 = std.mem.zeroes([2][4]f32),
    ap_buf: [2][2][REVERB_MAX_AP]f32 = std.mem.zeroes([2][2][REVERB_MAX_AP]f32),
    ap_pos: [2][2]usize = std.mem.zeroes([2][2]usize),

    fn reset(self: *ReverbDsp) void {
        self.comb_buf = std.mem.zeroes(@TypeOf(self.comb_buf));
        self.comb_pos = std.mem.zeroes(@TypeOf(self.comb_pos));
        self.comb_lp = std.mem.zeroes(@TypeOf(self.comb_lp));
        self.ap_buf = std.mem.zeroes(@TypeOf(self.ap_buf));
        self.ap_pos = std.mem.zeroes(@TypeOf(self.ap_pos));
    }

    fn processSample(self: *ReverbDsp, ch: usize, x: f32) f32 {
        const c_idx = ch & 1;
        const room = math.clamp(self.params.RoomSize, 0.0001, 1.0);
        const diff = math.clamp(self.params.Diffusion, 0.0, 1.0);
        const fb = 0.60 + 0.34 * room;
        const damp: f32 = 0.25;

        // 4 parallel damped comb filters
        var sum: f32 = 0.0;
        for (0..4) |k| {
            const len: usize = @min(REVERB_COMB_LENS[k] + c_idx * 23, REVERB_MAX_COMB);
            const pos = self.comb_pos[c_idx][k] % len;
            const delayed = self.comb_buf[c_idx][k][pos];
            self.comb_lp[c_idx][k] = delayed * (1.0 - damp) + self.comb_lp[c_idx][k] * damp;
            self.comb_buf[c_idx][k][pos] = x + self.comb_lp[c_idx][k] * fb;
            self.comb_pos[c_idx][k] = (pos + 1) % len;
            sum += delayed;
        }
        var wet = sum * 0.25;

        // 2 series Schroeder allpass diffusers
        const ap_g = 0.35 + 0.35 * diff;
        for (0..2) |k| {
            const len: usize = @min(REVERB_ALLPASS_LENS[k] + c_idx * 13, REVERB_MAX_AP);
            const pos = self.ap_pos[c_idx][k] % len;
            const buf_out = self.ap_buf[c_idx][k][pos];
            const y = -wet * ap_g + buf_out;
            self.ap_buf[c_idx][k][pos] = wet + buf_out * ap_g;
            self.ap_pos[c_idx][k] = (pos + 1) % len;
            wet = y;
        }
        return x * 0.65 + wet * 0.55;
    }
};

const EchoDsp = struct {
    params: FXECHO_PARAMETERS = .{},
    delay_buf: [2][ECHO_MAX_FRAMES]f32 = std.mem.zeroes([2][ECHO_MAX_FRAMES]f32),
    write_pos: usize = 0,

    fn reset(self: *EchoDsp) void {
        self.delay_buf = std.mem.zeroes(@TypeOf(self.delay_buf));
        self.write_pos = 0;
    }

    fn processFrame(self: *EchoDsp, buf: []f32, frames: usize, channels: usize, sample_rate: u32) void {
        const sr: f32 = @floatFromInt(@max(sample_rate, 8000));
        const delay_samples_f = math.clamp(self.params.Delay * 0.001 * sr, 1.0, @as(f32, @floatFromInt(ECHO_MAX_FRAMES - 1)));
        const delay_samples: usize = @intFromFloat(delay_samples_f);
        const wet = math.clamp(self.params.WetDryMix, 0.0, 1.0);
        const fb = math.clamp(self.params.Feedback, 0.0, 0.99);

        for (0..frames) |f| {
            const wp = self.write_pos;
            const rp = (wp + ECHO_MAX_FRAMES - delay_samples) % ECHO_MAX_FRAMES;
            for (0..channels) |c| {
                const idx = f * channels + c;
                const x = buf[idx];
                const dc = c & 1;
                const delayed = self.delay_buf[dc][rp];
                if (c < 2) {
                    self.delay_buf[dc][wp] = x + delayed * fb;
                }
                buf[idx] = x * (1.0 - wet) + delayed * wet;
            }
            self.write_pos = (wp + 1) % ECHO_MAX_FRAMES;
        }
    }
};

pub const XapoObj = extern struct {
    xapo_vtbl: *const IXAPOVtbl,
    params_vtbl: *const IXAPOParametersVtbl,
    in_use: bool,
    kind: u8,
    ref_count: u32,
    channels: u32,
    sample_rate: u32,
    locked: bool,
    dsp_slot: u8,
    eq_params: FXEQ_PARAMETERS,
    lim_params: FXMASTERINGLIMITER_PARAMETERS,
    lim_env: f32,
    peak_levels: [XAUDIO2_MAX_AUDIO_CHANNELS]f32,
    rms_levels: [XAUDIO2_MAX_AUDIO_CHANNELS]f32,
};

const MAX_XAPOS = 32;
const MAX_REVERBS = 6;
const MAX_ECHOS = 6;
const MAX_EQS = 16;

var g_xapos: [MAX_XAPOS]XapoObj = std.mem.zeroes([MAX_XAPOS]XapoObj);
var g_xapo_reg_props: [MAX_XAPOS]XAPO_REGISTRATION_PROPERTIES = std.mem.zeroes([MAX_XAPOS]XAPO_REGISTRATION_PROPERTIES);
var g_eq_states: [MAX_EQS][4][XAUDIO2_MAX_AUDIO_CHANNELS]BiquadState = std.mem.zeroes([MAX_EQS][4][XAUDIO2_MAX_AUDIO_CHANNELS]BiquadState);
var g_eq_used: [MAX_EQS]bool = @splat(false);
var g_reverbs: [MAX_REVERBS]ReverbDsp = std.mem.zeroes([MAX_REVERBS]ReverbDsp);
var g_reverb_used: [MAX_REVERBS]bool = @splat(false);
var g_echos: [MAX_ECHOS]EchoDsp = std.mem.zeroes([MAX_ECHOS]EchoDsp);
var g_echo_used: [MAX_ECHOS]bool = @splat(false);

fn xapoFromParamsPtr(raw: *anyopaque) *XapoObj {
    const p: **const IXAPOParametersVtbl = @ptrCast(@alignCast(raw));
    return @fieldParentPtr("params_vtbl", p);
}

fn xapoIndex(obj: *XapoObj) usize {
    return (@intFromPtr(obj) - @intFromPtr(&g_xapos[0])) / @sizeOf(XapoObj);
}

fn xapoQueryInterfaceImpl(obj: *XapoObj, riid: ?*const GUID, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    const iid = riid orelse {
        out.* = null;
        return E_INVALIDARG;
    };
    if (guidEql(iid.*, IID_IUnknown) or guidEql(iid.*, IID_IXAPO)) {
        out.* = @ptrCast(&obj.xapo_vtbl);
        obj.ref_count += 1;
        return S_OK;
    }
    if (guidEql(iid.*, IID_IXAPOParameters)) {
        out.* = @ptrCast(&obj.params_vtbl);
        obj.ref_count += 1;
        return S_OK;
    }
    out.* = null;
    return E_NOINTERFACE;
}

fn xapoReleaseImpl(obj: *XapoObj) u32 {
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    g_lock.lock();
    defer g_lock.unlock();
    obj.ref_count = 0;
    obj.in_use = false;
    switch (@as(FxKind, @enumFromInt(obj.kind))) {
        .eq => if (obj.dsp_slot < MAX_EQS) {
            g_eq_used[obj.dsp_slot] = false;
        },
        .reverb => if (obj.dsp_slot < MAX_REVERBS) {
            g_reverb_used[obj.dsp_slot] = false;
        },
        .echo => if (obj.dsp_slot < MAX_ECHOS) {
            g_echo_used[obj.dsp_slot] = false;
        },
        else => {},
    }
    decObjects();
    return 0;
}

fn xapoQueryInterface(self_raw: *anyopaque, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return xapoQueryInterfaceImpl(@ptrCast(@alignCast(self_raw)), riid, ppv);
}
fn xapoAddRef(self_raw: *anyopaque) callconv(win_cc) u32 {
    const obj: *XapoObj = @ptrCast(@alignCast(self_raw));
    obj.ref_count += 1;
    return obj.ref_count;
}
fn xapoRelease(self_raw: *anyopaque) callconv(win_cc) u32 {
    return xapoReleaseImpl(@ptrCast(@alignCast(self_raw)));
}

fn xapoParamsQueryInterface(self_raw: *anyopaque, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return xapoQueryInterfaceImpl(xapoFromParamsPtr(self_raw), riid, ppv);
}
fn xapoParamsAddRef(self_raw: *anyopaque) callconv(win_cc) u32 {
    const obj = xapoFromParamsPtr(self_raw);
    obj.ref_count += 1;
    return obj.ref_count;
}
fn xapoParamsRelease(self_raw: *anyopaque) callconv(win_cc) u32 {
    return xapoReleaseImpl(xapoFromParamsPtr(self_raw));
}

fn xapoGetRegistrationProperties(self_raw: *anyopaque, pp_props: ?*?*XAPO_REGISTRATION_PROPERTIES) callconv(win_cc) i32 {
    const out = pp_props orelse return E_INVALIDARG;
    const obj: *XapoObj = @ptrCast(@alignCast(self_raw));
    out.* = &g_xapo_reg_props[xapoIndex(obj)];
    return S_OK;
}

fn xapoIsFormatSupported(_: *anyopaque, _: ?*const WAVEFORMATEX, p_req: ?*const WAVEFORMATEX, pp_supported: ?*?*WAVEFORMATEX) callconv(win_cc) i32 {
    if (pp_supported) |s| s.* = null;
    const req = p_req orelse return E_INVALIDARG;
    if (req.wFormatTag == WAVE_FORMAT_IEEE_FLOAT and req.wBitsPerSample == 32 and
        req.nChannels >= 1 and req.nChannels <= XAUDIO2_MAX_AUDIO_CHANNELS)
    {
        return S_OK;
    }
    return E_INVALIDARG;
}

fn xapoInitialize(self_raw: *anyopaque, p_data: ?*const anyopaque, size: u32) callconv(win_cc) i32 {
    const obj: *XapoObj = @ptrCast(@alignCast(self_raw));
    if (p_data != null and size > 0) {
        xapoSetParametersImpl(obj, p_data, size);
    }
    return S_OK;
}

fn xapoReset(self_raw: *anyopaque) callconv(win_cc) void {
    const obj: *XapoObj = @ptrCast(@alignCast(self_raw));
    obj.lim_env = 0.0;
    obj.peak_levels = @splat(0.0);
    obj.rms_levels = @splat(0.0);
    switch (@as(FxKind, @enumFromInt(obj.kind))) {
        .eq => if (obj.dsp_slot < MAX_EQS) {
            g_eq_states[obj.dsp_slot] = std.mem.zeroes(@TypeOf(g_eq_states[0]));
        },
        .reverb => if (obj.dsp_slot < MAX_REVERBS) {
            g_reverbs[obj.dsp_slot].reset();
        },
        .echo => if (obj.dsp_slot < MAX_ECHOS) {
            g_echos[obj.dsp_slot].reset();
        },
        else => {},
    }
}

fn xapoLockForProcess(
    self_raw: *anyopaque,
    in_count: u32,
    p_in: ?[*]const XAPO_LOCKFORPROCESS_BUFFER_PARAMETERS,
    out_count: u32,
    _: ?[*]const XAPO_LOCKFORPROCESS_BUFFER_PARAMETERS,
) callconv(win_cc) i32 {
    const obj: *XapoObj = @ptrCast(@alignCast(self_raw));
    if (in_count == 0 or out_count == 0) return E_INVALIDARG;
    if (p_in) |arr| {
        if (arr[0].pFormat) |fmt| {
            obj.channels = @max(@min(@as(u32, fmt.nChannels), XAUDIO2_MAX_AUDIO_CHANNELS), 1);
            obj.sample_rate = if (fmt.nSamplesPerSec > 0) fmt.nSamplesPerSec else 48000;
        }
    }
    obj.locked = true;
    return S_OK;
}

fn xapoUnlockForProcess(self_raw: *anyopaque) callconv(win_cc) void {
    const obj: *XapoObj = @ptrCast(@alignCast(self_raw));
    obj.locked = false;
}

fn xapoProcess(
    self_raw: *anyopaque,
    in_count: u32,
    p_in: ?[*]const XAPO_PROCESS_BUFFER_PARAMETERS,
    out_count: u32,
    p_out: ?[*]XAPO_PROCESS_BUFFER_PARAMETERS,
    is_enabled: DllBool,
) callconv(win_cc) void {
    const obj: *XapoObj = @ptrCast(@alignCast(self_raw));
    if (in_count == 0 or out_count == 0 or p_in == null or p_out == null) return;
    const in_param = p_in.?[0];
    const out_param = &p_out.?[0];
    const frames: usize = in_param.ValidFrameCount;
    const ch: usize = @min(@as(usize, @max(obj.channels, 1)), XAUDIO2_MAX_AUDIO_CHANNELS);
    const total = frames * ch;

    out_param.ValidFrameCount = in_param.ValidFrameCount;
    out_param.BufferFlags = in_param.BufferFlags;

    if (frames == 0 or in_param.pBuffer == null or out_param.pBuffer == null) return;
    const src: [*]const f32 = @ptrCast(@alignCast(in_param.pBuffer.?));
    const dst: [*]f32 = @ptrCast(@alignCast(out_param.pBuffer.?));

    if (in_param.pBuffer.? != out_param.pBuffer.?) {
        @memcpy(dst[0..total], src[0..total]);
    }
    if (!isDllTrue(is_enabled)) return;

    const fs: f32 = @floatFromInt(@max(obj.sample_rate, 8000));

    switch (@as(FxKind, @enumFromInt(obj.kind))) {
        .eq => {
            if (obj.dsp_slot >= MAX_EQS) return;
            const p = obj.eq_params;
            const coeffs = [4]BiquadCoeffs{
                computePeakingBiquad(p.FrequencyCenter0, p.Gain0, p.Bandwidth0, fs),
                computePeakingBiquad(p.FrequencyCenter1, p.Gain1, p.Bandwidth1, fs),
                computePeakingBiquad(p.FrequencyCenter2, p.Gain2, p.Bandwidth2, fs),
                computePeakingBiquad(p.FrequencyCenter3, p.Gain3, p.Bandwidth3, fs),
            };
            const states = &g_eq_states[obj.dsp_slot];
            for (0..frames) |f| {
                for (0..ch) |c| {
                    var x = dst[f * ch + c];
                    inline for (0..4) |b| {
                        x = processBiquad(&states[b][c], coeffs[b], x);
                    }
                    dst[f * ch + c] = x;
                }
            }
        },
        .limiter => {
            const rel_ms = math.clamp(@as(f32, @floatFromInt(@max(obj.lim_params.Release, 1))), 1.0, 20.0);
            const rel_coeff = @exp(-1.0 / (rel_ms * 0.001 * fs));
            // Loudness 1..1800 -> threshold ceiling (1000 => ~0.95, lower => softer ceiling)
            const ceiling = math.clamp(@as(f32, @floatFromInt(obj.lim_params.Loudness)) / 1000.0, 0.05, 1.0);
            const threshold = ceiling * 0.85;
            for (0..frames) |f| {
                var peak: f32 = 0.0;
                for (0..ch) |c| {
                    const a = @abs(dst[f * ch + c]);
                    if (a > peak) peak = a;
                }
                if (peak > obj.lim_env) {
                    obj.lim_env = peak; // instant lookahead/peak attack
                } else {
                    obj.lim_env = obj.lim_env * rel_coeff + peak * (1.0 - rel_coeff);
                }
                const gain: f32 = if (obj.lim_env > threshold and obj.lim_env > 1e-6)
                    ceiling / obj.lim_env
                else
                    1.0;
                const clamped_gain = @min(gain, 1.0);
                for (0..ch) |c| {
                    dst[f * ch + c] = math.clamp(dst[f * ch + c] * clamped_gain, -ceiling, ceiling);
                }
            }
        },
        .reverb => {
            if (obj.dsp_slot >= MAX_REVERBS) return;
            const rev = &g_reverbs[obj.dsp_slot];
            for (0..frames) |f| {
                for (0..ch) |c| {
                    dst[f * ch + c] = rev.processSample(c, dst[f * ch + c]);
                }
            }
        },
        .echo => {
            if (obj.dsp_slot >= MAX_ECHOS) return;
            g_echos[obj.dsp_slot].processFrame(dst[0..total], frames, ch, obj.sample_rate);
        },
        .volume_meter => {
            var sum_sq: [XAUDIO2_MAX_AUDIO_CHANNELS]f32 = @splat(0.0);
            var peaks: [XAUDIO2_MAX_AUDIO_CHANNELS]f32 = @splat(0.0);
            for (0..frames) |f| {
                for (0..ch) |c| {
                    const s = dst[f * ch + c];
                    const a = @abs(s);
                    if (a > peaks[c]) peaks[c] = a;
                    sum_sq[c] += s * s;
                }
            }
            const inv_n: f32 = 1.0 / @as(f32, @floatFromInt(frames));
            for (0..ch) |c| {
                obj.peak_levels[c] = peaks[c];
                obj.rms_levels[c] = @sqrt(sum_sq[c] * inv_n);
            }
        },
        .none => {},
    }
}

fn xapoCalcFrames(_: *anyopaque, frames: u32) callconv(win_cc) u32 {
    return frames;
}

fn xapoSetParametersImpl(obj: *XapoObj, p_params: ?*const anyopaque, size: u32) void {
    const raw = p_params orelse return;
    switch (@as(FxKind, @enumFromInt(obj.kind))) {
        .eq => if (size >= @sizeOf(FXEQ_PARAMETERS)) {
            const p: *const FXEQ_PARAMETERS = @ptrCast(@alignCast(raw));
            obj.eq_params = p.*;
        },
        .limiter => if (size >= @sizeOf(FXMASTERINGLIMITER_PARAMETERS)) {
            const p: *const FXMASTERINGLIMITER_PARAMETERS = @ptrCast(@alignCast(raw));
            obj.lim_params = p.*;
        },
        .reverb => if (size >= @sizeOf(FXREVERB_PARAMETERS) and obj.dsp_slot < MAX_REVERBS) {
            const p: *const FXREVERB_PARAMETERS = @ptrCast(@alignCast(raw));
            g_reverbs[obj.dsp_slot].params = p.*;
        },
        .echo => if (size >= @sizeOf(FXECHO_PARAMETERS) and obj.dsp_slot < MAX_ECHOS) {
            const p: *const FXECHO_PARAMETERS = @ptrCast(@alignCast(raw));
            g_echos[obj.dsp_slot].params = p.*;
        },
        .volume_meter, .none => {},
    }
}

fn xapoSetParameters(self_raw: *anyopaque, p_params: ?*const anyopaque, size: u32) callconv(win_cc) void {
    xapoSetParametersImpl(xapoFromParamsPtr(self_raw), p_params, size);
}

fn xapoGetParameters(self_raw: *anyopaque, p_params: ?*anyopaque, size: u32) callconv(win_cc) void {
    const raw = p_params orelse return;
    const obj = xapoFromParamsPtr(self_raw);
    switch (@as(FxKind, @enumFromInt(obj.kind))) {
        .eq => if (size >= @sizeOf(FXEQ_PARAMETERS)) {
            const p: *FXEQ_PARAMETERS = @ptrCast(@alignCast(raw));
            p.* = obj.eq_params;
        },
        .limiter => if (size >= @sizeOf(FXMASTERINGLIMITER_PARAMETERS)) {
            const p: *FXMASTERINGLIMITER_PARAMETERS = @ptrCast(@alignCast(raw));
            p.* = obj.lim_params;
        },
        .reverb => if (size >= @sizeOf(FXREVERB_PARAMETERS) and obj.dsp_slot < MAX_REVERBS) {
            const p: *FXREVERB_PARAMETERS = @ptrCast(@alignCast(raw));
            p.* = g_reverbs[obj.dsp_slot].params;
        },
        .echo => if (size >= @sizeOf(FXECHO_PARAMETERS) and obj.dsp_slot < MAX_ECHOS) {
            const p: *FXECHO_PARAMETERS = @ptrCast(@alignCast(raw));
            p.* = g_echos[obj.dsp_slot].params;
        },
        .volume_meter => if (size >= @sizeOf(XAUDIO2FX_VOLUMEMETER_LEVELS)) {
            const lv: *XAUDIO2FX_VOLUMEMETER_LEVELS = @ptrCast(@alignCast(raw));
            const n: usize = @min(@as(usize, lv.ChannelCount), XAUDIO2_MAX_AUDIO_CHANNELS);
            if (lv.pPeakLevels) |pk| {
                for (0..n) |i| pk[i] = obj.peak_levels[i];
            }
            if (lv.pRMSLevels) |rm| {
                for (0..n) |i| rm[i] = obj.rms_levels[i];
            }
        },
        .none => {},
    }
}

pub const g_xapo_vtbl = IXAPOVtbl{
    .QueryInterface = &xapoQueryInterface,
    .AddRef = &xapoAddRef,
    .Release = &xapoRelease,
    .GetRegistrationProperties = &xapoGetRegistrationProperties,
    .IsInputFormatSupported = &xapoIsFormatSupported,
    .IsOutputFormatSupported = &xapoIsFormatSupported,
    .Initialize = &xapoInitialize,
    .Reset = &xapoReset,
    .LockForProcess = &xapoLockForProcess,
    .UnlockForProcess = &xapoUnlockForProcess,
    .Process = &xapoProcess,
    .CalcInputFrames = &xapoCalcFrames,
    .CalcOutputFrames = &xapoCalcFrames,
};

pub const g_xapo_params_vtbl = IXAPOParametersVtbl{
    .QueryInterface = &xapoParamsQueryInterface,
    .AddRef = &xapoParamsAddRef,
    .Release = &xapoParamsRelease,
    .SetParameters = &xapoSetParameters,
    .GetParameters = &xapoGetParameters,
};

fn createXapoInternal(kind: FxKind, clsid: GUID, friendly_name: []const u8, p_init: ?*const anyopaque, init_size: u32, pp_out: ?*?*anyopaque) i32 {
    const out = pp_out orelse return E_INVALIDARG;
    g_lock.lock();
    defer g_lock.unlock();

    var slot_idx: ?usize = null;
    for (0..MAX_XAPOS) |i| {
        if (!g_xapos[i].in_use) {
            slot_idx = i;
            break;
        }
    }
    const xi = slot_idx orelse return E_OUTOFMEMORY;

    var dsp_slot: u8 = 0;
    switch (kind) {
        .eq => {
            var found: ?usize = null;
            for (0..MAX_EQS) |k| {
                if (!g_eq_used[k]) {
                    g_eq_used[k] = true;
                    g_eq_states[k] = std.mem.zeroes(@TypeOf(g_eq_states[0]));
                    found = k;
                    break;
                }
            }
            dsp_slot = @intCast(found orelse return E_OUTOFMEMORY);
        },
        .reverb => {
            var found: ?usize = null;
            for (0..MAX_REVERBS) |k| {
                if (!g_reverb_used[k]) {
                    g_reverb_used[k] = true;
                    g_reverbs[k] = .{};
                    found = k;
                    break;
                }
            }
            dsp_slot = @intCast(found orelse return E_OUTOFMEMORY);
        },
        .echo => {
            var found: ?usize = null;
            for (0..MAX_ECHOS) |k| {
                if (!g_echo_used[k]) {
                    g_echo_used[k] = true;
                    g_echos[k] = .{};
                    found = k;
                    break;
                }
            }
            dsp_slot = @intCast(found orelse return E_OUTOFMEMORY);
        },
        .limiter, .volume_meter, .none => {},
    }

    g_xapos[xi] = .{
        .xapo_vtbl = &g_xapo_vtbl,
        .params_vtbl = &g_xapo_params_vtbl,
        .in_use = true,
        .kind = @intFromEnum(kind),
        .ref_count = 1,
        .channels = 2,
        .sample_rate = 48000,
        .locked = false,
        .dsp_slot = dsp_slot,
        .eq_params = .{},
        .lim_params = .{},
        .lim_env = 0.0,
        .peak_levels = @splat(0.0),
        .rms_levels = @splat(0.0),
    };

    var reg = &g_xapo_reg_props[xi];
    reg.* = std.mem.zeroes(XAPO_REGISTRATION_PROPERTIES);
    reg.clsid = clsid;
    writeUtf16Ascii(&reg.FriendlyName, friendly_name);
    writeUtf16Ascii(&reg.CopyrightInfo, "Copyright (c) 2026 buntatoes");
    reg.MajorVersion = 1;
    reg.MinorVersion = 5;
    reg.Flags = XAPO_FLAG_CHANNELS_MUST_MATCH | XAPO_FLAG_FRAMERATE_MUST_MATCH |
        XAPO_FLAG_BITSPERSAMPLE_MUST_MATCH | XAPO_FLAG_BUFFERCOUNT_MUST_MATCH |
        XAPO_FLAG_INPLACE_SUPPORTED;
    reg.MinInputBufferCount = 1;
    reg.MaxInputBufferCount = 1;
    reg.MinOutputBufferCount = 1;
    reg.MaxOutputBufferCount = 1;

    if (p_init != null and init_size > 0) {
        xapoSetParametersImpl(&g_xapos[xi], p_init, init_size);
    }
    incObjects();
    out.* = @ptrCast(&g_xapos[xi]);
    return S_OK;
}

pub fn createAudioVolumeMeterImpl(pp_apo: ?*?*anyopaque) callconv(win_cc) i32 {
    return createXapoInternal(.volume_meter, CLSID_AudioVolumeMeter, "Vodka AudioVolumeMeter", null, 0, pp_apo);
}

pub fn createAudioReverbImpl(pp_apo: ?*?*anyopaque) callconv(win_cc) i32 {
    return createXapoInternal(.reverb, CLSID_AudioReverb, "Vodka AudioReverb", null, 0, pp_apo);
}

pub fn createFxImpl(p_clsid: ?*const GUID, pp_effect: ?*?*anyopaque, p_init: ?*const anyopaque, init_size: u32) i32 {
    const clsid = p_clsid orelse return E_INVALIDARG;
    const out = pp_effect orelse return E_INVALIDARG;
    if (guidEql(clsid.*, CLSID_FXEQ)) {
        return createXapoInternal(.eq, CLSID_FXEQ, "Vodka FXEQ", p_init, init_size, out);
    }
    if (guidEql(clsid.*, CLSID_FXMasteringLimiter)) {
        return createXapoInternal(.limiter, CLSID_FXMasteringLimiter, "Vodka FXMasteringLimiter", p_init, init_size, out);
    }
    if (guidEql(clsid.*, CLSID_FXReverb) or guidEql(clsid.*, CLSID_AudioReverb)) {
        return createXapoInternal(.reverb, CLSID_FXReverb, "Vodka FXReverb", p_init, init_size, out);
    }
    if (guidEql(clsid.*, CLSID_FXEcho)) {
        return createXapoInternal(.echo, CLSID_FXEcho, "Vodka FXEcho", p_init, init_size, out);
    }
    if (guidEql(clsid.*, CLSID_AudioVolumeMeter)) {
        return createXapoInternal(.volume_meter, CLSID_AudioVolumeMeter, "Vodka AudioVolumeMeter", p_init, init_size, out);
    }
    return CLASS_E_CLASSNOTAVAILABLE;
}

// ============================================================================
// 7. XACT Engine (2.0 - 3.7): WaveBank ("WBND"/"DNBW") & SoundBank ("SDBK")
// ============================================================================

pub const XACT_STATE_CREATED: u32 = 0x00000001;
pub const XACT_STATE_PREPARING: u32 = 0x00000002;
pub const XACT_STATE_PREPARED: u32 = 0x00000004;
pub const XACT_STATE_PLAYING: u32 = 0x00000008;
pub const XACT_STATE_STOPPING: u32 = 0x00000010;
pub const XACT_STATE_STOPPED: u32 = 0x00000020;
pub const XACT_STATE_PAUSED: u32 = 0x00000040;

pub const XACTINDEX_INVALID: u16 = 0xFFFF;
pub const XACTCATEGORY_INVALID: u16 = 0xFFFF;
pub const XACTVARIABLEINDEX_INVALID: u16 = 0xFFFF;

pub const XACT_RENDERER_DETAILS = extern struct {
    rendererID: [256]u16,
    displayName: [256]u16,
    defaultDevice: DllBool,
};

pub const XACT_RUNTIME_PARAMETERS = extern struct {
    lookAheadTime: u32,
    pGlobalSettingsBuffer: ?*const anyopaque,
    globalSettingsBufferSize: u32,
    globalSettingsFlags: u32,
    globalSettingsAllocAttributes: u32,
    fnNotificationCallback: ?*const anyopaque,
    pRendererID: ?[*:0]const u16,
    pXAudio2: ?*anyopaque,
    pMasteringVoice: ?*anyopaque,
};

pub const XACT_WAVE_PROPERTIES = extern struct {
    friendlyName: [64]u8,
    format_tag: u16,
    channels: u16,
    samples_per_sec: u32,
    bits_per_sample: u16,
    duration_in_samples: u32,
    loop_start: u32,
    loop_total: u32,
};

pub const XACT_CUE_PROPERTIES = extern struct {
    friendlyName: [64]u8,
    interactive: DllBool,
    iaVariableIndex: u16,
    numVariations: u16,
    maxInstances: u8,
    currentInstances: u8,
};

pub const XACT_WAVE_INSTANCE_PROPERTIES = extern struct {
    properties: XACT_WAVE_PROPERTIES,
    backgroundMusic: DllBool,
};

pub const XACT_CUE_INSTANCE_PROPERTIES = extern struct {
    allocAttributes: u32,
    cueProperties: XACT_CUE_PROPERTIES,
    activeVariationProperties: u32,
};

// --- WaveBank ("WBND" / "DNBW") & SoundBank ("SDBK" / "KBDS") Parsers ---

pub const WaveBankEntryInfo = struct {
    name: [64]u8 = @splat(0),
    format_tag: u16 = WAVE_FORMAT_PCM,
    channels: u16 = 2,
    sample_rate: u32 = 44100,
    bits_per_sample: u16 = 16,
    duration_samples: u32 = 0,
    play_offset: u32 = 0,
    play_length: u32 = 0,
    loop_start: u32 = 0,
    loop_length: u32 = 0,
};

pub const ParsedWaveBank = struct {
    big_endian: bool = false,
    version: u32 = 0,
    header_version: u32 = 0,
    flags: u32 = 0,
    bank_name: [64]u8 = @splat(0),
    entry_count: u32 = 0,
    entries: [64]WaveBankEntryInfo = @splat(.{}),
};

pub const SoundBankCueInfo = struct {
    name: [64]u8 = @splat(0),
    is_complex: bool = false,
    sound_offset: u32 = 0,
    max_instances: u8 = 255,
};

pub const ParsedSoundBank = struct {
    big_endian: bool = false,
    tool_version: u16 = 0,
    format_version: u16 = 0,
    bank_name: [64]u8 = @splat(0),
    simple_cues: u16 = 0,
    complex_cues: u16 = 0,
    total_cues: u16 = 0,
    num_wavebanks: u8 = 0,
    num_sounds: u16 = 0,
    cues: [64]SoundBankCueInfo = @splat(.{}),
};

fn readU16E(data: []const u8, off: usize, be: bool) u16 {
    if (off + 2 > data.len) return 0;
    return std.mem.readInt(u16, data[off..][0..2], if (be) .big else .little);
}

fn readU32E(data: []const u8, off: usize, be: bool) u32 {
    if (off + 4 > data.len) return 0;
    return std.mem.readInt(u32, data[off..][0..4], if (be) .big else .little);
}

fn decodeMiniWaveFormat(mini: u32) struct { tag: u16, ch: u16, rate: u32, bits: u16 } {
    // WAVEBANKMINIWAVEFORMAT bitfield:
    // bits 0..1: wFormatTag (0=PCM, 1=XMA, 2=ADPCM, 3=WMA)
    // bits 2..4: nChannels (1..7)
    // bits 5..22: nSamplesPerSec (18 bits)
    // bits 23..30: wBlockAlign (8 bits)
    // bit 31: wBitsPerSample (0=8-bit, 1=16-bit)
    const fmt_code = mini & 0x3;
    const ch: u16 = @intCast(@max((mini >> 2) & 0x7, 1));
    const rate: u32 = @max((mini >> 5) & 0x3FFFF, 8000);
    const bits: u16 = if (((mini >> 31) & 1) != 0) 16 else 8;
    const tag: u16 = switch (fmt_code) {
        0 => WAVE_FORMAT_PCM,
        1 => 0x0165, // XMA
        2 => 0x0002, // ADPCM
        3 => 0x0161, // WMA
        else => WAVE_FORMAT_PCM,
    };
    return .{ .tag = tag, .ch = ch, .rate = rate, .bits = bits };
}

fn copyCString(dst: *[64]u8, src: []const u8) void {
    dst.* = @splat(0);
    const n: usize = @min(src.len, 63);
    for (0..n) |i| {
        if (src[i] == 0) break;
        dst[i] = src[i];
    }
}

pub fn parseWaveBank(data: []const u8, out: *ParsedWaveBank) i32 {
    if (data.len < 52) return XACTENGINE_E_INVALIDDATA;
    const be = if (std.mem.eql(u8, data[0..4], "WBND"))
        false
    else if (std.mem.eql(u8, data[0..4], "DNBW"))
        true
    else
        return XACTENGINE_E_INVALIDDATA;

    out.* = .{};
    out.big_endian = be;
    out.version = readU32E(data, 4, be);

    // XACT3 header (>= 42) has dwHeaderVersion at offset 8, then 5 segments (8 bytes each) at offset 12..52.
    // XACT2 legacy header (< 42) has segments starting at offset 8.
    var seg_base: usize = 12;
    if (out.version >= 42) {
        out.header_version = readU32E(data, 8, be);
        seg_base = 12;
    } else {
        out.header_version = out.version;
        seg_base = 8;
    }
    if (seg_base + 40 > data.len) return XACTENGINE_E_INVALIDDATA;

    // 5 WAVEBANKREGION entries: 0=BankData, 1=EntryMetaData, 2=SeekTables, 3=EntryNames, 4=EntryWaveData
    const bank_off: usize = readU32E(data, seg_base + 0, be);
    const bank_len: usize = readU32E(data, seg_base + 4, be);
    const meta_off: usize = readU32E(data, seg_base + 8, be);
    const meta_len: usize = readU32E(data, seg_base + 12, be);
    const names_off: usize = readU32E(data, seg_base + 24, be);
    const names_len: usize = readU32E(data, seg_base + 28, be);

    if (bank_off + 88 > data.len or bank_len < 88) return XACTENGINE_E_INVALIDDATA;

    out.flags = readU32E(data, bank_off + 0, be);
    out.entry_count = readU32E(data, bank_off + 4, be);
    copyCString(&out.bank_name, data[bank_off + 8 .. @min(bank_off + 72, data.len)]);
    const meta_elem_size: usize = readU32E(data, bank_off + 72, be);
    const name_elem_size: usize = readU32E(data, bank_off + 76, be);
    const compact_fmt = readU32E(data, bank_off + 84, be);
    const default_fmt = decodeMiniWaveFormat(compact_fmt);

    const parsed_n: usize = @min(@as(usize, out.entry_count), out.entries.len);
    for (0..parsed_n) |i| {
        var entry = &out.entries[i];
        entry.format_tag = default_fmt.tag;
        entry.channels = default_fmt.ch;
        entry.sample_rate = default_fmt.rate;
        entry.bits_per_sample = default_fmt.bits;

        // Parse per-entry metadata (standard 24-byte WAVEBANKENTRY)
        if (meta_elem_size >= 24 and meta_len >= (i + 1) * meta_elem_size) {
            const eoff = meta_off + i * meta_elem_size;
            if (eoff + 24 <= data.len) {
                const flags_and_dur = readU32E(data, eoff + 0, be);
                entry.duration_samples = flags_and_dur >> 4;
                const mini = readU32E(data, eoff + 4, be);
                if (mini != 0) {
                    const df = decodeMiniWaveFormat(mini);
                    entry.format_tag = df.tag;
                    entry.channels = df.ch;
                    entry.sample_rate = df.rate;
                    entry.bits_per_sample = df.bits;
                }
                entry.play_offset = readU32E(data, eoff + 8, be);
                entry.play_length = readU32E(data, eoff + 12, be);
                entry.loop_start = readU32E(data, eoff + 16, be);
                entry.loop_length = readU32E(data, eoff + 20, be);
            }
        }

        // Parse entry friendly name if present
        const nstep: usize = if (name_elem_size > 0) name_elem_size else 64;
        if (names_len >= (i + 1) * nstep and names_off + (i + 1) * nstep <= data.len) {
            const noff = names_off + i * nstep;
            copyCString(&entry.name, data[noff .. noff + nstep]);
        }
    }
    return S_OK;
}

pub fn parseSoundBank(data: []const u8, out: *ParsedSoundBank) i32 {
    if (data.len < 46) return XACTENGINE_E_INVALIDDATA;
    const be = if (std.mem.eql(u8, data[0..4], "SDBK"))
        false
    else if (std.mem.eql(u8, data[0..4], "KBDS"))
        true
    else
        return XACTENGINE_E_INVALIDDATA;

    out.* = .{};
    out.big_endian = be;
    out.tool_version = readU16E(data, 4, be);
    out.format_version = readU16E(data, 6, be);
    // offset 8: u16 crc, 10..18: lastModified, 18: platform
    out.simple_cues = readU16E(data, 19, be);
    out.complex_cues = readU16E(data, 21, be);
    // offset 23: u16 unknown
    out.total_cues = readU16E(data, 25, be);
    if (out.total_cues == 0) out.total_cues = out.simple_cues + out.complex_cues;
    out.num_wavebanks = data[27];
    out.num_sounds = readU16E(data, 28, be);
    // offset 30: u16 cueNameTableLen, 32: u32 simpleCuesOff, 36: u32 complexCuesOff, 40: u32 cueNamesOff
    const simple_off: usize = readU32E(data, 32, be);
    const complex_off: usize = readU32E(data, 36, be);
    const names_off: usize = readU32E(data, 40, be);

    if (data.len >= 46 + 64) {
        // Optional bank name embedded at offset 46 if printable ASCII
        const cand = data[46 .. @min(110, data.len)];
        if (cand.len > 0 and cand[0] >= 0x20 and cand[0] <= 0x7E) {
            copyCString(&out.bank_name, cand);
        }
    }

    const total_n: usize = @min(@as(usize, out.total_cues), out.cues.len);
    for (0..total_n) |i| {
        if (i < out.simple_cues) {
            out.cues[i].is_complex = false;
            const off = simple_off + i * 5;
            if (simple_off > 0 and off + 5 <= data.len) {
                out.cues[i].sound_offset = readU32E(data, off + 1, be);
            }
        } else {
            out.cues[i].is_complex = true;
            const ci = i - out.simple_cues;
            const off = complex_off + ci * 15;
            if (complex_off > 0 and off + 15 <= data.len) {
                out.cues[i].sound_offset = readU32E(data, off + 1, be);
                out.cues[i].max_instances = data[off + 11];
            }
        }
    }

    // Parse null-terminated ASCII cue names sequentially at names_off
    if (names_off > 0 and names_off < data.len) {
        var cursor = names_off;
        for (0..total_n) |i| {
            if (cursor >= data.len) break;
            var end = cursor;
            while (end < data.len and data[end] != 0) : (end += 1) {}
            copyCString(&out.cues[i].name, data[cursor..end]);
            cursor = if (end < data.len) end + 1 else data.len;
        }
    }

    return S_OK;
}

// --- XACT3 COM Vtables ---

pub const IXACT3WaveVtbl = extern struct {
    Destroy: *const fn (*anyopaque) callconv(win_cc) i32,
    Play: *const fn (*anyopaque) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque, DllBool) callconv(win_cc) i32,
    GetState: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    SetPitch: *const fn (*anyopaque, i16) callconv(win_cc) i32,
    SetVolume: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    SetMatrixCoefficients: *const fn (*anyopaque, u32, u32, ?[*]const f32) callconv(win_cc) i32,
    GetProperties: *const fn (*anyopaque, ?*XACT_WAVE_INSTANCE_PROPERTIES) callconv(win_cc) i32,
};

pub const IXACT3CueVtbl = extern struct {
    Play: *const fn (*anyopaque) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetState: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    Destroy: *const fn (*anyopaque) callconv(win_cc) i32,
    GetChannelMap: *const fn (*anyopaque, ?*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    SetChannelMap: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    GetChannelVolume: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetChannelVolume: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    SetMatrixCoefficients: *const fn (*anyopaque, u32, u32, ?[*]const f32) callconv(win_cc) i32,
    GetVariableIndex: *const fn (*anyopaque, ?[*:0]const u8) callconv(win_cc) u16,
    SetVariable: *const fn (*anyopaque, u16, f32) callconv(win_cc) i32,
    GetVariable: *const fn (*anyopaque, u16, ?*f32) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque, DllBool) callconv(win_cc) i32,
    GetProperties: *const fn (*anyopaque, ?*XACT_CUE_INSTANCE_PROPERTIES) callconv(win_cc) i32,
    SetOutputVoices: *const fn (*anyopaque, ?*const XAUDIO2_VOICE_SENDS) callconv(win_cc) i32,
    SetOutputVoiceMatrix: *const fn (*anyopaque, ?*anyopaque, u32, u32, ?[*]const f32) callconv(win_cc) i32,
};

pub const IXACT3WaveBankVtbl = extern struct {
    Destroy: *const fn (*anyopaque) callconv(win_cc) i32,
    GetNumWaves: *const fn (*anyopaque, ?*u16) callconv(win_cc) i32,
    GetWaveIndex: *const fn (*anyopaque, ?[*:0]const u8) callconv(win_cc) u16,
    GetWaveProperties: *const fn (*anyopaque, u16, ?*XACT_WAVE_PROPERTIES) callconv(win_cc) i32,
    Prepare: *const fn (*anyopaque, u16, u32, u32, u8, ?*?*anyopaque) callconv(win_cc) i32,
    Play: *const fn (*anyopaque, u16, u32, u32, u8, ?*?*anyopaque) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque, u16, u32) callconv(win_cc) i32,
    GetState: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
};

pub const IXACT3SoundBankVtbl = extern struct {
    GetCueIndex: *const fn (*anyopaque, ?[*:0]const u8) callconv(win_cc) u16,
    GetNumCues: *const fn (*anyopaque, ?*u16) callconv(win_cc) i32,
    GetCueProperties: *const fn (*anyopaque, u16, ?*XACT_CUE_PROPERTIES) callconv(win_cc) i32,
    Prepare: *const fn (*anyopaque, u16, u32, i32, ?*?*anyopaque) callconv(win_cc) i32,
    Play: *const fn (*anyopaque, u16, u32, i32, ?*?*anyopaque) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque, u16, u32) callconv(win_cc) i32,
    Destroy: *const fn (*anyopaque) callconv(win_cc) i32,
    GetState: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
};

pub const IXACT3EngineVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetRendererCount: *const fn (*anyopaque, ?*u16) callconv(win_cc) i32,
    GetRendererDetails: *const fn (*anyopaque, u16, ?*XACT_RENDERER_DETAILS) callconv(win_cc) i32,
    GetFinalMixFormat: *const fn (*anyopaque, ?*WAVEFORMATEX) callconv(win_cc) i32,
    Initialize: *const fn (*anyopaque, ?*const XACT_RUNTIME_PARAMETERS) callconv(win_cc) i32,
    ShutDown: *const fn (*anyopaque) callconv(win_cc) i32,
    DoWork: *const fn (*anyopaque) callconv(win_cc) i32,
    CreateSoundBank: *const fn (*anyopaque, ?*const anyopaque, u32, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    CreateInMemoryWaveBank: *const fn (*anyopaque, ?*const anyopaque, u32, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    CreateStreamingWaveBank: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    PrepareWave: *const fn (*anyopaque, u32, ?[*:0]const u8, u16, u32, u8, ?*?*anyopaque) callconv(win_cc) i32,
    PrepareInMemoryWave: *const fn (*anyopaque, u32, WAVEFORMATEX, ?[*]const u8, u32, u8, ?*?*anyopaque) callconv(win_cc) i32,
    PrepareStreamingWave: *const fn (*anyopaque, u32, WAVEFORMATEX, ?*const anyopaque, u32, u8, ?*?*anyopaque) callconv(win_cc) i32,
    RegisterNotification: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    UnRegisterNotification: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    GetCategory: *const fn (*anyopaque, ?[*:0]const u8) callconv(win_cc) u16,
    Stop: *const fn (*anyopaque, u16, u32) callconv(win_cc) i32,
    SetVolume: *const fn (*anyopaque, u16, f32) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque, u16, DllBool) callconv(win_cc) i32,
    GetGlobalVariableIndex: *const fn (*anyopaque, ?[*:0]const u8) callconv(win_cc) u16,
    SetGlobalVariable: *const fn (*anyopaque, u16, f32) callconv(win_cc) i32,
    GetGlobalVariable: *const fn (*anyopaque, u16, ?*f32) callconv(win_cc) i32,
};

// XACT Object Pools
pub const XactWaveObj = extern struct {
    lpVtbl: *const IXACT3WaveVtbl,
    in_use: bool,
    wb_idx: u8,
    wave_idx: u16,
    state: u32,
    pitch: i16,
    volume: f32,
};

pub const XactCueObj = extern struct {
    lpVtbl: *const IXACT3CueVtbl,
    in_use: bool,
    sb_idx: u8,
    cue_idx: u16,
    state: u32,
    vars: [16]f32,
};

pub const XactWaveBankObj = extern struct {
    lpVtbl: *const IXACT3WaveBankVtbl,
    in_use: bool,
    streaming: bool,
    state: u32,
    slot_idx: u8,
};

pub const XactSoundBankObj = extern struct {
    lpVtbl: *const IXACT3SoundBankVtbl,
    in_use: bool,
    state: u32,
    slot_idx: u8,
};

pub const XactEngineObj = extern struct {
    lpVtbl: *const IXACT3EngineVtbl,
    in_use: bool,
    initialized: bool,
    ref_count: u32,
    major: u32,
    minor: u32,
    category_volumes: [16]f32,
    category_paused: [16]bool,
    global_vars: [32]f32,
};

const MAX_XACT_ENGINES = 8;
const MAX_XACT_WBS = 8;
const MAX_XACT_SBS = 8;
const MAX_XACT_CUES = 64;
const MAX_XACT_WAVES = 64;

var g_xact_engines: [MAX_XACT_ENGINES]XactEngineObj = std.mem.zeroes([MAX_XACT_ENGINES]XactEngineObj);
var g_xact_wbs: [MAX_XACT_WBS]XactWaveBankObj = std.mem.zeroes([MAX_XACT_WBS]XactWaveBankObj);
var g_xact_wb_parsed: [MAX_XACT_WBS]ParsedWaveBank = @splat(.{});
var g_xact_sbs: [MAX_XACT_SBS]XactSoundBankObj = std.mem.zeroes([MAX_XACT_SBS]XactSoundBankObj);
var g_xact_sb_parsed: [MAX_XACT_SBS]ParsedSoundBank = @splat(.{});
var g_xact_cues: [MAX_XACT_CUES]XactCueObj = std.mem.zeroes([MAX_XACT_CUES]XactCueObj);
var g_xact_waves: [MAX_XACT_WAVES]XactWaveObj = std.mem.zeroes([MAX_XACT_WAVES]XactWaveObj);

fn cstrEqlFixed64(fixed: *const [64]u8, cstr: [*:0]const u8) bool {
    var i: usize = 0;
    while (i < 64) : (i += 1) {
        const a = fixed[i];
        const b = cstr[i];
        if (a != b) return false;
        if (a == 0) return true;
    }
    return cstr[64] == 0;
}

// --- IXACT3Wave methods ---

fn xactWaveDestroy(self_raw: *anyopaque) callconv(win_cc) i32 {
    const w: *XactWaveObj = @ptrCast(@alignCast(self_raw));
    w.in_use = false;
    w.state = XACT_STATE_STOPPED;
    return S_OK;
}
fn xactWavePlay(self_raw: *anyopaque) callconv(win_cc) i32 {
    const w: *XactWaveObj = @ptrCast(@alignCast(self_raw));
    if (!w.in_use) return XACTENGINE_E_INVALIDARG;
    w.state = XACT_STATE_PLAYING;
    return S_OK;
}
fn xactWaveStop(self_raw: *anyopaque, _: u32) callconv(win_cc) i32 {
    const w: *XactWaveObj = @ptrCast(@alignCast(self_raw));
    if (!w.in_use) return XACTENGINE_E_INVALIDARG;
    w.state = XACT_STATE_STOPPED;
    return S_OK;
}
fn xactWavePause(self_raw: *anyopaque, pause: DllBool) callconv(win_cc) i32 {
    const w: *XactWaveObj = @ptrCast(@alignCast(self_raw));
    if (!w.in_use) return XACTENGINE_E_INVALIDARG;
    w.state = if (isDllTrue(pause)) XACT_STATE_PAUSED else XACT_STATE_PLAYING;
    return S_OK;
}
fn xactWaveGetState(self_raw: *anyopaque, p_state: ?*u32) callconv(win_cc) i32 {
    const out = p_state orelse return XACTENGINE_E_INVALIDARG;
    const w: *XactWaveObj = @ptrCast(@alignCast(self_raw));
    out.* = w.state;
    return S_OK;
}
fn xactWaveSetPitch(self_raw: *anyopaque, pitch: i16) callconv(win_cc) i32 {
    const w: *XactWaveObj = @ptrCast(@alignCast(self_raw));
    w.pitch = pitch;
    return S_OK;
}
fn xactWaveSetVolume(self_raw: *anyopaque, vol: f32) callconv(win_cc) i32 {
    const w: *XactWaveObj = @ptrCast(@alignCast(self_raw));
    w.volume = vol;
    return S_OK;
}
fn xactWaveSetMatrix(_: *anyopaque, _: u32, _: u32, _: ?[*]const f32) callconv(win_cc) i32 {
    return S_OK;
}
fn xactWaveGetProperties(self_raw: *anyopaque, p_props: ?*XACT_WAVE_INSTANCE_PROPERTIES) callconv(win_cc) i32 {
    const out = p_props orelse return XACTENGINE_E_INVALIDARG;
    const w: *XactWaveObj = @ptrCast(@alignCast(self_raw));
    out.* = std.mem.zeroes(XACT_WAVE_INSTANCE_PROPERTIES);
    if (w.wb_idx < MAX_XACT_WBS and w.wave_idx < 64) {
        const e = g_xact_wb_parsed[w.wb_idx].entries[w.wave_idx];
        out.properties = .{
            .friendlyName = e.name,
            .format_tag = e.format_tag,
            .channels = e.channels,
            .samples_per_sec = e.sample_rate,
            .bits_per_sample = e.bits_per_sample,
            .duration_in_samples = e.duration_samples,
            .loop_start = e.loop_start,
            .loop_total = e.loop_length,
        };
    }
    return S_OK;
}

const g_xact_wave_vtbl = IXACT3WaveVtbl{
    .Destroy = &xactWaveDestroy,
    .Play = &xactWavePlay,
    .Stop = &xactWaveStop,
    .Pause = &xactWavePause,
    .GetState = &xactWaveGetState,
    .SetPitch = &xactWaveSetPitch,
    .SetVolume = &xactWaveSetVolume,
    .SetMatrixCoefficients = &xactWaveSetMatrix,
    .GetProperties = &xactWaveGetProperties,
};

// --- IXACT3Cue methods ---

fn xactCuePlay(self_raw: *anyopaque) callconv(win_cc) i32 {
    const c: *XactCueObj = @ptrCast(@alignCast(self_raw));
    if (!c.in_use) return XACTENGINE_E_INVALIDARG;
    c.state = XACT_STATE_PLAYING;
    return S_OK;
}
fn xactCueStop(self_raw: *anyopaque, _: u32) callconv(win_cc) i32 {
    const c: *XactCueObj = @ptrCast(@alignCast(self_raw));
    if (!c.in_use) return XACTENGINE_E_INVALIDARG;
    c.state = XACT_STATE_STOPPED;
    return S_OK;
}
fn xactCueGetState(self_raw: *anyopaque, p_state: ?*u32) callconv(win_cc) i32 {
    const out = p_state orelse return XACTENGINE_E_INVALIDARG;
    const c: *XactCueObj = @ptrCast(@alignCast(self_raw));
    out.* = c.state;
    return S_OK;
}
fn xactCueDestroy(self_raw: *anyopaque) callconv(win_cc) i32 {
    const c: *XactCueObj = @ptrCast(@alignCast(self_raw));
    c.in_use = false;
    c.state = XACT_STATE_STOPPED;
    return S_OK;
}
fn xactCueGetChannelMap(_: *anyopaque, _: ?*anyopaque, _: u32, p_req: ?*u32) callconv(win_cc) i32 {
    if (p_req) |r| r.* = 0;
    return S_OK;
}
fn xactCueSetChannelMap(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn xactCueGetChannelVolume(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn xactCueSetChannelVolume(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn xactCueSetMatrix(_: *anyopaque, _: u32, _: u32, _: ?[*]const f32) callconv(win_cc) i32 {
    return S_OK;
}
fn xactCueGetVariableIndex(_: *anyopaque, name: ?[*:0]const u8) callconv(win_cc) u16 {
    const s = name orelse return XACTVARIABLEINDEX_INVALID;
    const slice = std.mem.span(s);
    if (std.mem.eql(u8, slice, "Distance")) return 0;
    if (std.mem.eql(u8, slice, "OrientationAngle")) return 1;
    if (std.mem.eql(u8, slice, "DopplerPitchScalar")) return 2;
    if (std.mem.eql(u8, slice, "NumCueInstances")) return 3;
    return 4;
}
fn xactCueSetVariable(self_raw: *anyopaque, idx: u16, val: f32) callconv(win_cc) i32 {
    const c: *XactCueObj = @ptrCast(@alignCast(self_raw));
    if (idx >= c.vars.len) return XACTENGINE_E_INVALIDARG;
    c.vars[idx] = val;
    return S_OK;
}
fn xactCueGetVariable(self_raw: *anyopaque, idx: u16, p_val: ?*f32) callconv(win_cc) i32 {
    const out = p_val orelse return XACTENGINE_E_INVALIDARG;
    const c: *XactCueObj = @ptrCast(@alignCast(self_raw));
    if (idx >= c.vars.len) return XACTENGINE_E_INVALIDARG;
    out.* = c.vars[idx];
    return S_OK;
}
fn xactCuePause(self_raw: *anyopaque, pause: DllBool) callconv(win_cc) i32 {
    const c: *XactCueObj = @ptrCast(@alignCast(self_raw));
    c.state = if (isDllTrue(pause)) XACT_STATE_PAUSED else XACT_STATE_PLAYING;
    return S_OK;
}
fn xactCueGetProperties(self_raw: *anyopaque, p_props: ?*XACT_CUE_INSTANCE_PROPERTIES) callconv(win_cc) i32 {
    const out = p_props orelse return XACTENGINE_E_INVALIDARG;
    const c: *XactCueObj = @ptrCast(@alignCast(self_raw));
    out.* = std.mem.zeroes(XACT_CUE_INSTANCE_PROPERTIES);
    if (c.sb_idx < MAX_XACT_SBS and c.cue_idx < 64) {
        const ci = g_xact_sb_parsed[c.sb_idx].cues[c.cue_idx];
        out.cueProperties = .{
            .friendlyName = ci.name,
            .interactive = if (ci.is_complex) dllTrue() else dllFalse(),
            .iaVariableIndex = 0,
            .numVariations = 1,
            .maxInstances = ci.max_instances,
            .currentInstances = 1,
        };
    }
    return S_OK;
}
fn xactCueSetOutputVoices(_: *anyopaque, _: ?*const XAUDIO2_VOICE_SENDS) callconv(win_cc) i32 {
    return S_OK;
}
fn xactCueSetOutputVoiceMatrix(_: *anyopaque, _: ?*anyopaque, _: u32, _: u32, _: ?[*]const f32) callconv(win_cc) i32 {
    return S_OK;
}

const g_xact_cue_vtbl = IXACT3CueVtbl{
    .Play = &xactCuePlay,
    .Stop = &xactCueStop,
    .GetState = &xactCueGetState,
    .Destroy = &xactCueDestroy,
    .GetChannelMap = &xactCueGetChannelMap,
    .SetChannelMap = &xactCueSetChannelMap,
    .GetChannelVolume = &xactCueGetChannelVolume,
    .SetChannelVolume = &xactCueSetChannelVolume,
    .SetMatrixCoefficients = &xactCueSetMatrix,
    .GetVariableIndex = &xactCueGetVariableIndex,
    .SetVariable = &xactCueSetVariable,
    .GetVariable = &xactCueGetVariable,
    .Pause = &xactCuePause,
    .GetProperties = &xactCueGetProperties,
    .SetOutputVoices = &xactCueSetOutputVoices,
    .SetOutputVoiceMatrix = &xactCueSetOutputVoiceMatrix,
};

// --- IXACT3WaveBank methods ---

fn xactWbDestroy(self_raw: *anyopaque) callconv(win_cc) i32 {
    const wb: *XactWaveBankObj = @ptrCast(@alignCast(self_raw));
    wb.in_use = false;
    return S_OK;
}
fn xactWbGetNumWaves(self_raw: *anyopaque, p_num: ?*u16) callconv(win_cc) i32 {
    const out = p_num orelse return XACTENGINE_E_INVALIDARG;
    const wb: *XactWaveBankObj = @ptrCast(@alignCast(self_raw));
    out.* = @intCast(@min(g_xact_wb_parsed[wb.slot_idx].entry_count, 0xFFFF));
    return S_OK;
}
fn xactWbGetWaveIndex(self_raw: *anyopaque, name: ?[*:0]const u8) callconv(win_cc) u16 {
    const s = name orelse return XACTINDEX_INVALID;
    const wb: *XactWaveBankObj = @ptrCast(@alignCast(self_raw));
    const parsed = &g_xact_wb_parsed[wb.slot_idx];
    const n: usize = @min(@as(usize, parsed.entry_count), parsed.entries.len);
    for (0..n) |i| {
        if (cstrEqlFixed64(&parsed.entries[i].name, s)) return @intCast(i);
    }
    return XACTINDEX_INVALID;
}
fn xactWbGetWaveProperties(self_raw: *anyopaque, idx: u16, p_props: ?*XACT_WAVE_PROPERTIES) callconv(win_cc) i32 {
    const out = p_props orelse return XACTENGINE_E_INVALIDARG;
    const wb: *XactWaveBankObj = @ptrCast(@alignCast(self_raw));
    const parsed = &g_xact_wb_parsed[wb.slot_idx];
    if (idx >= parsed.entry_count or idx >= parsed.entries.len) return XACTENGINE_E_INVALIDARG;
    const e = parsed.entries[idx];
    out.* = .{
        .friendlyName = e.name,
        .format_tag = e.format_tag,
        .channels = e.channels,
        .samples_per_sec = e.sample_rate,
        .bits_per_sample = e.bits_per_sample,
        .duration_in_samples = e.duration_samples,
        .loop_start = e.loop_start,
        .loop_total = e.loop_length,
    };
    return S_OK;
}
fn xactWbAllocWave(wb: *XactWaveBankObj, idx: u16, initial_state: u32, pp_wave: ?*?*anyopaque) i32 {
    const parsed = &g_xact_wb_parsed[wb.slot_idx];
    if (idx >= parsed.entry_count) return XACTENGINE_E_INVALIDARG;
    g_lock.lock();
    defer g_lock.unlock();
    for (0..MAX_XACT_WAVES) |i| {
        if (!g_xact_waves[i].in_use) {
            g_xact_waves[i] = .{
                .lpVtbl = &g_xact_wave_vtbl,
                .in_use = true,
                .wb_idx = wb.slot_idx,
                .wave_idx = idx,
                .state = initial_state,
                .pitch = 0,
                .volume = 1.0,
            };
            if (pp_wave) |out| out.* = @ptrCast(&g_xact_waves[i]);
            return S_OK;
        }
    }
    return XACTENGINE_E_OUTOFMEMORY;
}
fn xactWbPrepare(self_raw: *anyopaque, idx: u16, _: u32, _: u32, _: u8, pp_wave: ?*?*anyopaque) callconv(win_cc) i32 {
    return xactWbAllocWave(@ptrCast(@alignCast(self_raw)), idx, XACT_STATE_PREPARED, pp_wave);
}
fn xactWbPlay(self_raw: *anyopaque, idx: u16, _: u32, _: u32, _: u8, pp_wave: ?*?*anyopaque) callconv(win_cc) i32 {
    return xactWbAllocWave(@ptrCast(@alignCast(self_raw)), idx, XACT_STATE_PLAYING, pp_wave);
}
fn xactWbStop(self_raw: *anyopaque, idx: u16, _: u32) callconv(win_cc) i32 {
    const wb: *XactWaveBankObj = @ptrCast(@alignCast(self_raw));
    for (0..MAX_XACT_WAVES) |i| {
        if (g_xact_waves[i].in_use and g_xact_waves[i].wb_idx == wb.slot_idx and g_xact_waves[i].wave_idx == idx) {
            g_xact_waves[i].state = XACT_STATE_STOPPED;
        }
    }
    return S_OK;
}
fn xactWbGetState(self_raw: *anyopaque, p_state: ?*u32) callconv(win_cc) i32 {
    const out = p_state orelse return XACTENGINE_E_INVALIDARG;
    const wb: *XactWaveBankObj = @ptrCast(@alignCast(self_raw));
    out.* = wb.state;
    return S_OK;
}

const g_xact_wb_vtbl = IXACT3WaveBankVtbl{
    .Destroy = &xactWbDestroy,
    .GetNumWaves = &xactWbGetNumWaves,
    .GetWaveIndex = &xactWbGetWaveIndex,
    .GetWaveProperties = &xactWbGetWaveProperties,
    .Prepare = &xactWbPrepare,
    .Play = &xactWbPlay,
    .Stop = &xactWbStop,
    .GetState = &xactWbGetState,
};

// --- IXACT3SoundBank methods ---

fn xactSbGetCueIndex(self_raw: *anyopaque, name: ?[*:0]const u8) callconv(win_cc) u16 {
    const s = name orelse return XACTINDEX_INVALID;
    const sb: *XactSoundBankObj = @ptrCast(@alignCast(self_raw));
    const parsed = &g_xact_sb_parsed[sb.slot_idx];
    const n: usize = @min(@as(usize, parsed.total_cues), parsed.cues.len);
    for (0..n) |i| {
        if (cstrEqlFixed64(&parsed.cues[i].name, s)) return @intCast(i);
    }
    return XACTINDEX_INVALID;
}
fn xactSbGetNumCues(self_raw: *anyopaque, p_num: ?*u16) callconv(win_cc) i32 {
    const out = p_num orelse return XACTENGINE_E_INVALIDARG;
    const sb: *XactSoundBankObj = @ptrCast(@alignCast(self_raw));
    out.* = g_xact_sb_parsed[sb.slot_idx].total_cues;
    return S_OK;
}
fn xactSbGetCueProperties(self_raw: *anyopaque, idx: u16, p_props: ?*XACT_CUE_PROPERTIES) callconv(win_cc) i32 {
    const out = p_props orelse return XACTENGINE_E_INVALIDARG;
    const sb: *XactSoundBankObj = @ptrCast(@alignCast(self_raw));
    const parsed = &g_xact_sb_parsed[sb.slot_idx];
    if (idx >= parsed.total_cues or idx >= parsed.cues.len) return XACTENGINE_E_INVALIDARG;
    const ci = parsed.cues[idx];
    out.* = .{
        .friendlyName = ci.name,
        .interactive = if (ci.is_complex) dllTrue() else dllFalse(),
        .iaVariableIndex = 0,
        .numVariations = 1,
        .maxInstances = ci.max_instances,
        .currentInstances = 0,
    };
    return S_OK;
}
fn xactSbAllocCue(sb: *XactSoundBankObj, idx: u16, initial_state: u32, pp_cue: ?*?*anyopaque) i32 {
    const parsed = &g_xact_sb_parsed[sb.slot_idx];
    if (idx >= parsed.total_cues) return XACTENGINE_E_INVALIDARG;
    g_lock.lock();
    defer g_lock.unlock();
    for (0..MAX_XACT_CUES) |i| {
        if (!g_xact_cues[i].in_use) {
            g_xact_cues[i] = .{
                .lpVtbl = &g_xact_cue_vtbl,
                .in_use = true,
                .sb_idx = sb.slot_idx,
                .cue_idx = idx,
                .state = initial_state,
                .vars = @splat(0.0),
            };
            if (pp_cue) |out| out.* = @ptrCast(&g_xact_cues[i]);
            return S_OK;
        }
    }
    return XACTENGINE_E_OUTOFMEMORY;
}
fn xactSbPrepare(self_raw: *anyopaque, idx: u16, _: u32, _: i32, pp_cue: ?*?*anyopaque) callconv(win_cc) i32 {
    return xactSbAllocCue(@ptrCast(@alignCast(self_raw)), idx, XACT_STATE_PREPARED, pp_cue);
}
fn xactSbPlay(self_raw: *anyopaque, idx: u16, _: u32, _: i32, pp_cue: ?*?*anyopaque) callconv(win_cc) i32 {
    return xactSbAllocCue(@ptrCast(@alignCast(self_raw)), idx, XACT_STATE_PLAYING, pp_cue);
}
fn xactSbStop(self_raw: *anyopaque, idx: u16, _: u32) callconv(win_cc) i32 {
    const sb: *XactSoundBankObj = @ptrCast(@alignCast(self_raw));
    for (0..MAX_XACT_CUES) |i| {
        if (g_xact_cues[i].in_use and g_xact_cues[i].sb_idx == sb.slot_idx and g_xact_cues[i].cue_idx == idx) {
            g_xact_cues[i].state = XACT_STATE_STOPPED;
        }
    }
    return S_OK;
}
fn xactSbDestroy(self_raw: *anyopaque) callconv(win_cc) i32 {
    const sb: *XactSoundBankObj = @ptrCast(@alignCast(self_raw));
    sb.in_use = false;
    return S_OK;
}
fn xactSbGetState(self_raw: *anyopaque, p_state: ?*u32) callconv(win_cc) i32 {
    const out = p_state orelse return XACTENGINE_E_INVALIDARG;
    const sb: *XactSoundBankObj = @ptrCast(@alignCast(self_raw));
    out.* = sb.state;
    return S_OK;
}

const g_xact_sb_vtbl = IXACT3SoundBankVtbl{
    .GetCueIndex = &xactSbGetCueIndex,
    .GetNumCues = &xactSbGetNumCues,
    .GetCueProperties = &xactSbGetCueProperties,
    .Prepare = &xactSbPrepare,
    .Play = &xactSbPlay,
    .Stop = &xactSbStop,
    .Destroy = &xactSbDestroy,
    .GetState = &xactSbGetState,
};

// --- IXACT3Engine methods ---

fn xactEngQueryInterface(self_raw: *anyopaque, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    const iid = riid orelse {
        out.* = null;
        return E_INVALIDARG;
    };
    if (guidEql(iid.*, IID_IUnknown) or guidEql(iid.*, IID_IXACT3Engine)) {
        out.* = self_raw;
        _ = xactEngAddRef(self_raw);
        return S_OK;
    }
    out.* = null;
    return E_NOINTERFACE;
}
fn xactEngAddRef(self_raw: *anyopaque) callconv(win_cc) u32 {
    const eng: *XactEngineObj = @ptrCast(@alignCast(self_raw));
    eng.ref_count += 1;
    return eng.ref_count;
}
fn xactEngRelease(self_raw: *anyopaque) callconv(win_cc) u32 {
    const eng: *XactEngineObj = @ptrCast(@alignCast(self_raw));
    if (eng.ref_count > 1) {
        eng.ref_count -= 1;
        return eng.ref_count;
    }
    g_lock.lock();
    defer g_lock.unlock();
    eng.ref_count = 0;
    eng.in_use = false;
    eng.initialized = false;
    decObjects();
    return 0;
}
fn xactEngGetRendererCount(_: *anyopaque, p_count: ?*u16) callconv(win_cc) i32 {
    const out = p_count orelse return XACTENGINE_E_INVALIDARG;
    out.* = 1;
    return S_OK;
}
fn xactEngGetRendererDetails(_: *anyopaque, idx: u16, p_det: ?*XACT_RENDERER_DETAILS) callconv(win_cc) i32 {
    const out = p_det orelse return XACTENGINE_E_INVALIDARG;
    if (idx != 0) return XACTENGINE_E_INVALIDARG;
    out.* = std.mem.zeroes(XACT_RENDERER_DETAILS);
    writeUtf16Ascii(&out.rendererID, "VODKA_XACT_RENDERER_0");
    writeUtf16Ascii(&out.displayName, "Vodka XACT Audio Renderer");
    out.defaultDevice = dllTrue();
    return S_OK;
}
fn xactEngGetFinalMixFormat(_: *anyopaque, p_fmt: ?*WAVEFORMATEX) callconv(win_cc) i32 {
    const out = p_fmt orelse return XACTENGINE_E_INVALIDARG;
    out.* = .{
        .wFormatTag = WAVE_FORMAT_IEEE_FLOAT,
        .nChannels = 2,
        .nSamplesPerSec = 48000,
        .nAvgBytesPerSec = 48000 * 2 * 4,
        .nBlockAlign = 8,
        .wBitsPerSample = 32,
        .cbSize = 0,
    };
    return S_OK;
}
fn xactEngInitialize(self_raw: *anyopaque, _: ?*const XACT_RUNTIME_PARAMETERS) callconv(win_cc) i32 {
    const eng: *XactEngineObj = @ptrCast(@alignCast(self_raw));
    if (eng.initialized) return XACTENGINE_E_ALREADYINITIALIZED;
    eng.initialized = true;
    eng.category_volumes = @splat(1.0);
    eng.category_paused = @splat(false);
    eng.global_vars = @splat(0.0);
    return S_OK;
}
fn xactEngShutDown(self_raw: *anyopaque) callconv(win_cc) i32 {
    const eng: *XactEngineObj = @ptrCast(@alignCast(self_raw));
    eng.initialized = false;
    return S_OK;
}
fn xactEngDoWork(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn xactEngCreateSoundBank(_: *anyopaque, p_buf: ?*const anyopaque, size: u32, _: u32, _: u32, pp_sb: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_sb orelse return XACTENGINE_E_INVALIDARG;
    const raw = p_buf orelse return XACTENGINE_E_INVALIDARG;
    const bytes: [*]const u8 = @ptrCast(raw);
    const slice = bytes[0..size];

    g_lock.lock();
    defer g_lock.unlock();
    for (0..MAX_XACT_SBS) |i| {
        if (!g_xact_sbs[i].in_use) {
            const hr = parseSoundBank(slice, &g_xact_sb_parsed[i]);
            if (hr != S_OK) return hr;
            g_xact_sbs[i] = .{
                .lpVtbl = &g_xact_sb_vtbl,
                .in_use = true,
                .state = XACT_STATE_PREPARED,
                .slot_idx = @intCast(i),
            };
            out.* = @ptrCast(&g_xact_sbs[i]);
            return S_OK;
        }
    }
    return XACTENGINE_E_OUTOFMEMORY;
}
fn xactEngCreateInMemoryWaveBank(_: *anyopaque, p_buf: ?*const anyopaque, size: u32, _: u32, _: u32, pp_wb: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_wb orelse return XACTENGINE_E_INVALIDARG;
    const raw = p_buf orelse return XACTENGINE_E_INVALIDARG;
    const bytes: [*]const u8 = @ptrCast(raw);
    const slice = bytes[0..size];

    g_lock.lock();
    defer g_lock.unlock();
    for (0..MAX_XACT_WBS) |i| {
        if (!g_xact_wbs[i].in_use) {
            const hr = parseWaveBank(slice, &g_xact_wb_parsed[i]);
            if (hr != S_OK) return hr;
            g_xact_wbs[i] = .{
                .lpVtbl = &g_xact_wb_vtbl,
                .in_use = true,
                .streaming = false,
                .state = XACT_STATE_PREPARED,
                .slot_idx = @intCast(i),
            };
            out.* = @ptrCast(&g_xact_wbs[i]);
            return S_OK;
        }
    }
    return XACTENGINE_E_OUTOFMEMORY;
}
fn xactEngCreateStreamingWaveBank(_: *anyopaque, _: ?*const anyopaque, pp_wb: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = pp_wb orelse return XACTENGINE_E_INVALIDARG;
    g_lock.lock();
    defer g_lock.unlock();
    for (0..MAX_XACT_WBS) |i| {
        if (!g_xact_wbs[i].in_use) {
            g_xact_wb_parsed[i] = .{};
            g_xact_wbs[i] = .{
                .lpVtbl = &g_xact_wb_vtbl,
                .in_use = true,
                .streaming = true,
                .state = XACT_STATE_PREPARED,
                .slot_idx = @intCast(i),
            };
            out.* = @ptrCast(&g_xact_wbs[i]);
            return S_OK;
        }
    }
    return XACTENGINE_E_OUTOFMEMORY;
}
fn xactEngPrepareWave(_: *anyopaque, _: u32, _: ?[*:0]const u8, _: u16, _: u32, _: u8, pp_wave: ?*?*anyopaque) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    for (0..MAX_XACT_WAVES) |i| {
        if (!g_xact_waves[i].in_use) {
            g_xact_waves[i] = .{
                .lpVtbl = &g_xact_wave_vtbl,
                .in_use = true,
                .wb_idx = 0xFF,
                .wave_idx = 0,
                .state = XACT_STATE_PREPARED,
                .pitch = 0,
                .volume = 1.0,
            };
            if (pp_wave) |out| out.* = @ptrCast(&g_xact_waves[i]);
            return S_OK;
        }
    }
    return XACTENGINE_E_OUTOFMEMORY;
}
fn xactEngPrepareInMemoryWave(self_raw: *anyopaque, f: u32, _: WAVEFORMATEX, _: ?[*]const u8, po: u32, lc: u8, pp_wave: ?*?*anyopaque) callconv(win_cc) i32 {
    return xactEngPrepareWave(self_raw, f, null, 0, po, lc, pp_wave);
}
fn xactEngPrepareStreamingWave(self_raw: *anyopaque, f: u32, _: WAVEFORMATEX, _: ?*const anyopaque, po: u32, lc: u8, pp_wave: ?*?*anyopaque) callconv(win_cc) i32 {
    return xactEngPrepareWave(self_raw, f, null, 0, po, lc, pp_wave);
}
fn xactEngRegisterNotification(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn xactEngUnRegisterNotification(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn xactEngGetCategory(_: *anyopaque, name: ?[*:0]const u8) callconv(win_cc) u16 {
    const s = name orelse return XACTCATEGORY_INVALID;
    const slice = std.mem.span(s);
    if (std.mem.eql(u8, slice, "Global")) return 0;
    if (std.mem.eql(u8, slice, "Default")) return 1;
    if (std.mem.eql(u8, slice, "Music")) return 2;
    if (std.mem.eql(u8, slice, "SFX")) return 3;
    return 1;
}
fn xactEngStop(_: *anyopaque, _: u16, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn xactEngSetVolume(self_raw: *anyopaque, cat: u16, vol: f32) callconv(win_cc) i32 {
    const eng: *XactEngineObj = @ptrCast(@alignCast(self_raw));
    if (cat >= eng.category_volumes.len) return XACTENGINE_E_INVALIDARG;
    eng.category_volumes[cat] = vol;
    return S_OK;
}
fn xactEngPause(self_raw: *anyopaque, cat: u16, pause: DllBool) callconv(win_cc) i32 {
    const eng: *XactEngineObj = @ptrCast(@alignCast(self_raw));
    if (cat >= eng.category_paused.len) return XACTENGINE_E_INVALIDARG;
    eng.category_paused[cat] = isDllTrue(pause);
    return S_OK;
}
fn xactEngGetGlobalVarIdx(_: *anyopaque, name: ?[*:0]const u8) callconv(win_cc) u16 {
    const s = name orelse return XACTVARIABLEINDEX_INVALID;
    const slice = std.mem.span(s);
    if (std.mem.eql(u8, slice, "SpeedOfSound")) return 0;
    if (std.mem.eql(u8, slice, "AttackTime")) return 1;
    if (std.mem.eql(u8, slice, "ReleaseTime")) return 2;
    return 3;
}
fn xactEngSetGlobalVar(self_raw: *anyopaque, idx: u16, val: f32) callconv(win_cc) i32 {
    const eng: *XactEngineObj = @ptrCast(@alignCast(self_raw));
    if (idx >= eng.global_vars.len) return XACTENGINE_E_INVALIDARG;
    eng.global_vars[idx] = val;
    return S_OK;
}
fn xactEngGetGlobalVar(self_raw: *anyopaque, idx: u16, p_val: ?*f32) callconv(win_cc) i32 {
    const out = p_val orelse return XACTENGINE_E_INVALIDARG;
    const eng: *XactEngineObj = @ptrCast(@alignCast(self_raw));
    if (idx >= eng.global_vars.len) return XACTENGINE_E_INVALIDARG;
    out.* = eng.global_vars[idx];
    return S_OK;
}

pub const g_xact_engine_vtbl = IXACT3EngineVtbl{
    .QueryInterface = &xactEngQueryInterface,
    .AddRef = &xactEngAddRef,
    .Release = &xactEngRelease,
    .GetRendererCount = &xactEngGetRendererCount,
    .GetRendererDetails = &xactEngGetRendererDetails,
    .GetFinalMixFormat = &xactEngGetFinalMixFormat,
    .Initialize = &xactEngInitialize,
    .ShutDown = &xactEngShutDown,
    .DoWork = &xactEngDoWork,
    .CreateSoundBank = &xactEngCreateSoundBank,
    .CreateInMemoryWaveBank = &xactEngCreateInMemoryWaveBank,
    .CreateStreamingWaveBank = &xactEngCreateStreamingWaveBank,
    .PrepareWave = &xactEngPrepareWave,
    .PrepareInMemoryWave = &xactEngPrepareInMemoryWave,
    .PrepareStreamingWave = &xactEngPrepareStreamingWave,
    .RegisterNotification = &xactEngRegisterNotification,
    .UnRegisterNotification = &xactEngUnRegisterNotification,
    .GetCategory = &xactEngGetCategory,
    .Stop = &xactEngStop,
    .SetVolume = &xactEngSetVolume,
    .Pause = &xactEngPause,
    .GetGlobalVariableIndex = &xactEngGetGlobalVarIdx,
    .SetGlobalVariable = &xactEngSetGlobalVar,
    .GetGlobalVariable = &xactEngGetGlobalVar,
};

pub fn xactCreateEngineImpl(major: u32, minor: u32, _: u32, pp_eng: ?*?*anyopaque) i32 {
    const out = pp_eng orelse return XACTENGINE_E_INVALIDARG;
    g_lock.lock();
    defer g_lock.unlock();
    for (0..MAX_XACT_ENGINES) |i| {
        if (!g_xact_engines[i].in_use) {
            g_xact_engines[i] = .{
                .lpVtbl = &g_xact_engine_vtbl,
                .in_use = true,
                .initialized = false,
                .ref_count = 1,
                .major = major,
                .minor = minor,
                .category_volumes = @splat(1.0),
                .category_paused = @splat(false),
                .global_vars = @splat(0.0),
            };
            incObjects();
            out.* = @ptrCast(&g_xact_engines[i]);
            return S_OK;
        }
    }
    return XACTENGINE_E_OUTOFMEMORY;
}

// ============================================================================
// 8. COM IClassFactory & DllGetClassObject / DllCanUnloadNow
// ============================================================================

pub const IClassFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateInstance: *const fn (*anyopaque, ?*anyopaque, ?*const GUID, ?*?*anyopaque) callconv(win_cc) i32,
    LockServer: *const fn (*anyopaque, DllBool) callconv(win_cc) i32,
};

const FactoryKind = enum(u8) {
    xaudio2 = 0,
    volume_meter = 1,
    reverb = 2,
    xapofx_eq = 3,
    xapofx_limiter = 4,
    xapofx_reverb = 5,
    xapofx_echo = 6,
    xact_engine = 7,
};

const ClassFactoryObj = extern struct {
    lpVtbl: *const IClassFactoryVtbl,
    kind: u8,
    major: u32,
    minor: u32,
};

fn cfQueryInterface(self_raw: *anyopaque, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    const iid = riid orelse {
        out.* = null;
        return E_INVALIDARG;
    };
    if (guidEql(iid.*, IID_IUnknown) or guidEql(iid.*, IID_IClassFactory)) {
        out.* = self_raw;
        return S_OK;
    }
    out.* = null;
    return E_NOINTERFACE;
}
fn cfAddRef(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn cfRelease(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn cfLockServer(_: *anyopaque, _: DllBool) callconv(win_cc) i32 {
    return S_OK;
}
fn cfCreateInstance(self_raw: *anyopaque, p_outer: ?*anyopaque, _: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    if (p_outer != null) {
        out.* = null;
        return CLASS_E_NOAGGREGATION;
    }
    const cf: *ClassFactoryObj = @ptrCast(@alignCast(self_raw));
    return switch (@as(FactoryKind, @enumFromInt(cf.kind))) {
        .xaudio2 => xaudio2CreateImpl(cf.minor, out, 0, 1),
        .volume_meter => createAudioVolumeMeterImpl(out),
        .reverb => createAudioReverbImpl(out),
        .xapofx_eq => createFxImpl(&CLSID_FXEQ, out, null, 0),
        .xapofx_limiter => createFxImpl(&CLSID_FXMasteringLimiter, out, null, 0),
        .xapofx_reverb => createFxImpl(&CLSID_FXReverb, out, null, 0),
        .xapofx_echo => createFxImpl(&CLSID_FXEcho, out, null, 0),
        .xact_engine => xactCreateEngineImpl(cf.major, cf.minor, 0, out),
    };
}

const g_cf_vtbl = IClassFactoryVtbl{
    .QueryInterface = &cfQueryInterface,
    .AddRef = &cfAddRef,
    .Release = &cfRelease,
    .CreateInstance = &cfCreateInstance,
    .LockServer = &cfLockServer,
};

var g_cf_xaudio2 = ClassFactoryObj{ .lpVtbl = &g_cf_vtbl, .kind = @intFromEnum(FactoryKind.xaudio2), .major = 2, .minor = 7 };
var g_cf_volmeter = ClassFactoryObj{ .lpVtbl = &g_cf_vtbl, .kind = @intFromEnum(FactoryKind.volume_meter), .major = 2, .minor = 7 };
var g_cf_reverb = ClassFactoryObj{ .lpVtbl = &g_cf_vtbl, .kind = @intFromEnum(FactoryKind.reverb), .major = 2, .minor = 7 };
var g_cf_fxeq = ClassFactoryObj{ .lpVtbl = &g_cf_vtbl, .kind = @intFromEnum(FactoryKind.xapofx_eq), .major = 1, .minor = 5 };
var g_cf_fxlim = ClassFactoryObj{ .lpVtbl = &g_cf_vtbl, .kind = @intFromEnum(FactoryKind.xapofx_limiter), .major = 1, .minor = 5 };
var g_cf_fxrev = ClassFactoryObj{ .lpVtbl = &g_cf_vtbl, .kind = @intFromEnum(FactoryKind.xapofx_reverb), .major = 1, .minor = 5 };
var g_cf_fxecho = ClassFactoryObj{ .lpVtbl = &g_cf_vtbl, .kind = @intFromEnum(FactoryKind.xapofx_echo), .major = 1, .minor = 5 };
var g_cf_xact = ClassFactoryObj{ .lpVtbl = &g_cf_vtbl, .kind = @intFromEnum(FactoryKind.xact_engine), .major = 3, .minor = 7 };

pub fn dllCanUnloadNowImpl() callconv(win_cc) i32 {
    return if (g_active_objects.load(.monotonic) == 0) S_OK else S_FALSE;
}

pub fn dllGetClassObjectXAudio2Impl(ver_minor: u32, p_clsid: ?*const GUID, p_riid: ?*const GUID, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    const clsid = p_clsid orelse {
        out.* = null;
        return E_INVALIDARG;
    };
    const riid = p_riid orelse {
        out.* = null;
        return E_INVALIDARG;
    };
    if (!guidEql(riid.*, IID_IUnknown) and !guidEql(riid.*, IID_IClassFactory)) {
        out.* = null;
        return E_NOINTERFACE;
    }
    if (guidEql(clsid.*, CLSID_AudioVolumeMeter)) {
        out.* = @ptrCast(&g_cf_volmeter);
        return S_OK;
    }
    if (guidEql(clsid.*, CLSID_AudioReverb)) {
        out.* = @ptrCast(&g_cf_reverb);
        return S_OK;
    }
    // Accept all versioned CLSID_XAudio2 (2.0..2.9)
    g_cf_xaudio2.minor = ver_minor;
    out.* = @ptrCast(&g_cf_xaudio2);
    return S_OK;
}

pub fn dllGetClassObjectXapofxImpl(p_clsid: ?*const GUID, p_riid: ?*const GUID, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    const clsid = p_clsid orelse {
        out.* = null;
        return E_INVALIDARG;
    };
    const riid = p_riid orelse {
        out.* = null;
        return E_INVALIDARG;
    };
    if (!guidEql(riid.*, IID_IUnknown) and !guidEql(riid.*, IID_IClassFactory)) {
        out.* = null;
        return E_NOINTERFACE;
    }
    if (guidEql(clsid.*, CLSID_FXEQ)) {
        out.* = @ptrCast(&g_cf_fxeq);
        return S_OK;
    }
    if (guidEql(clsid.*, CLSID_FXMasteringLimiter)) {
        out.* = @ptrCast(&g_cf_fxlim);
        return S_OK;
    }
    if (guidEql(clsid.*, CLSID_FXReverb)) {
        out.* = @ptrCast(&g_cf_fxrev);
        return S_OK;
    }
    if (guidEql(clsid.*, CLSID_FXEcho)) {
        out.* = @ptrCast(&g_cf_fxecho);
        return S_OK;
    }
    out.* = null;
    return CLASS_E_CLASSNOTAVAILABLE;
}

pub fn dllGetClassObjectXactImpl(major: u32, minor: u32, p_clsid: ?*const GUID, p_riid: ?*const GUID, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    if (p_clsid == null or p_riid == null) {
        out.* = null;
        return E_INVALIDARG;
    }
    if (!guidEql(p_riid.?.*, IID_IUnknown) and !guidEql(p_riid.?.*, IID_IClassFactory)) {
        out.* = null;
        return E_NOINTERFACE;
    }
    // Accept all versioned CLSID_XACTEngine (2.0..3.7)
    g_cf_xact.major = major;
    g_cf_xact.minor = minor;
    out.* = @ptrCast(&g_cf_xact);
    return S_OK;
}

// ============================================================================
// 9. Comptime Versioned Export Builders (Zig 0.17.1 `@export`)
// ============================================================================

/// Export XAudio2 surface for version `2.<minor>` (`xaudio2_0`..`xaudio2_8`).
pub fn exportXAudio2(comptime minor: u32) void {
    const Ver = struct {
        fn xa2Create(pp_xa2: ?*?*anyopaque, flags: u32, proc: u32) callconv(win_cc) i32 {
            return xaudio2CreateImpl(minor, pp_xa2, flags, proc);
        }
        fn xa2CreateWithVersion(pp_xa2: ?*?*anyopaque, flags: u32, proc: u32, _: u32) callconv(win_cc) i32 {
            return xaudio2CreateImpl(minor, pp_xa2, flags, proc);
        }
        fn dllGetClassObj(clsid: ?*const GUID, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
            return dllGetClassObjectXAudio2Impl(minor, clsid, riid, ppv);
        }
        fn vodkaVersion() callconv(.c) u32 {
            return 20 + minor;
        }
    };
    @export(&Ver.xa2Create, .{ .name = "XAudio2Create" });
    @export(&Ver.xa2CreateWithVersion, .{ .name = "XAudio2CreateWithVersionInfo" });
    @export(&createAudioVolumeMeterImpl, .{ .name = "CreateAudioVolumeMeter" });
    @export(&createAudioReverbImpl, .{ .name = "CreateAudioReverb" });
    @export(&Ver.dllGetClassObj, .{ .name = "DllGetClassObject" });
    @export(&dllCanUnloadNowImpl, .{ .name = "DllCanUnloadNow" });
    @export(&Ver.vodkaVersion, .{ .name = "VodkaGetXAudioVersion" });
    if (minor >= 8) {
        @export(&x3daudioInitializeImpl, .{ .name = "X3DAudioInitialize" });
        @export(&x3daudioCalculateImpl, .{ .name = "X3DAudioCalculate" });
        const Fx = struct {
            fn createFx4(clsid: ?*const GUID, pp_eff: ?*?*anyopaque, p_init: ?*const anyopaque, init_sz: u32) callconv(.c) i32 {
                return createFxImpl(clsid, pp_eff, p_init, init_sz);
            }
        };
        @export(&Fx.createFx4, .{ .name = "CreateFX" });
    }
}

/// Export X3DAudio surface for version `1.<minor>` (`x3daudio1_0`..`x3daudio1_7`).
pub fn exportX3DAudio(comptime minor: u32) void {
    const Ver = struct {
        fn vodkaVersion() callconv(.c) u32 {
            return 10 + minor;
        }
    };
    @export(&x3daudioInitializeImpl, .{ .name = "X3DAudioInitialize" });
    @export(&x3daudioCalculateImpl, .{ .name = "X3DAudioCalculate" });
    @export(&Ver.vodkaVersion, .{ .name = "VodkaGetX3DAudioVersion" });
}

/// Export XAPOFX surface for version `1.<minor>` (`xapofx1_1`..`xapofx1_5`).
pub fn exportXAPOFX(comptime minor: u32) void {
    const Ver = struct {
        fn createFx2(clsid: ?*const GUID, pp_eff: ?*?*anyopaque) callconv(.c) i32 {
            return createFxImpl(clsid, pp_eff, null, 0);
        }
        fn createFx4(clsid: ?*const GUID, pp_eff: ?*?*anyopaque, p_init: ?*const anyopaque, init_sz: u32) callconv(.c) i32 {
            return createFxImpl(clsid, pp_eff, p_init, init_sz);
        }
        fn dllGetClassObj(clsid: ?*const GUID, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
            return dllGetClassObjectXapofxImpl(clsid, riid, ppv);
        }
        fn vodkaVersion() callconv(.c) u32 {
            return 10 + minor;
        }
    };
    if (minor <= 4) {
        @export(&Ver.createFx2, .{ .name = "CreateFX" });
    } else {
        @export(&Ver.createFx4, .{ .name = "CreateFX" });
    }
    @export(&Ver.dllGetClassObj, .{ .name = "DllGetClassObject" });
    @export(&dllCanUnloadNowImpl, .{ .name = "DllCanUnloadNow" });
    @export(&Ver.vodkaVersion, .{ .name = "VodkaGetXAPOFXVersion" });
}

/// Export XACT Engine surface for version `<major>.<minor>` (`xactengine2_0`..`xactengine3_7`).
pub fn exportXACT(comptime major: u32, comptime minor: u32) void {
    const Ver = struct {
        fn createEngine(flags: u32, pp_eng: ?*?*anyopaque) callconv(win_cc) i32 {
            return xactCreateEngineImpl(major, minor, flags, pp_eng);
        }
        fn dllGetClassObj(clsid: ?*const GUID, riid: ?*const GUID, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
            return dllGetClassObjectXactImpl(major, minor, clsid, riid, ppv);
        }
        fn vodkaVersion() callconv(.c) u32 {
            return major * 10 + minor;
        }
    };
    @export(&Ver.createEngine, .{ .name = "XACT3CreateEngine" });
    @export(&Ver.dllGetClassObj, .{ .name = "DllGetClassObject" });
    @export(&dllCanUnloadNowImpl, .{ .name = "DllCanUnloadNow" });
    @export(&Ver.vodkaVersion, .{ .name = "VodkaGetXActVersion" });
}

// ============================================================================
// 10. Comprehensive Unit Tests
// ============================================================================

test "XAudio2 COM lifecycle, PCM int16/float32 mixing, channel matrix, pitch & callbacks" {
    var xa_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, xaudio2CreateImpl(9, &xa_raw, 0, 1));
    const xa: *XAudio2Obj = @ptrCast(@alignCast(xa_raw.?));
    const vtbl: *const IXAudio2Vtbl = @ptrCast(@alignCast(xa.lpVtbl));

    var master_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, vtbl.CreateMasteringVoice(xa_raw.?, &master_raw, 2, 48000, 0, null, null, 0));
    const master: *MasteringVoiceObj = @ptrCast(@alignCast(master_raw.?));
    var mask: u32 = 0;
    try std.testing.expectEqual(S_OK, master.lpVtbl.GetChannelMask(master_raw.?, &mask));
    try std.testing.expectEqual(SPEAKER_STEREO, mask);

    // Callback recorder
    const CbState = struct {
        var starts: u32 = 0;
        var ends: u32 = 0;
        var stream_ends: u32 = 0;
        fn onPassStart(_: *anyopaque, _: u32) callconv(win_cc) void {}
        fn onPassEnd(_: *anyopaque) callconv(win_cc) void {}
        fn onStreamEnd(_: *anyopaque) callconv(win_cc) void {
            stream_ends += 1;
        }
        fn onBufStart(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {
            starts += 1;
        }
        fn onBufEnd(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {
            ends += 1;
        }
        fn onLoopEnd(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
        fn onErr(_: *anyopaque, _: ?*anyopaque, _: i32) callconv(win_cc) void {}
    };
    CbState.starts = 0;
    CbState.ends = 0;
    CbState.stream_ends = 0;
    const cb_vtbl = IXAudio2VoiceCallbackVtbl{
        .OnVoiceProcessingPassStart = &CbState.onPassStart,
        .OnVoiceProcessingPassEnd = &CbState.onPassEnd,
        .OnStreamEnd = &CbState.onStreamEnd,
        .OnBufferStart = &CbState.onBufStart,
        .OnBufferEnd = &CbState.onBufEnd,
        .OnLoopEnd = &CbState.onLoopEnd,
        .OnVoiceError = &CbState.onErr,
    };
    var cb = IXAudio2VoiceCallback{ .lpVtbl = &cb_vtbl };

    // Voice 1: Mono int16 PCM constant +0.5 panned 100% left
    const fmt16 = WAVEFORMATEX{
        .wFormatTag = WAVE_FORMAT_PCM,
        .nChannels = 1,
        .nSamplesPerSec = 48000,
        .nAvgBytesPerSec = 96000,
        .nBlockAlign = 2,
        .wBitsPerSample = 16,
        .cbSize = 0,
    };
    var src1_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, vtbl.CreateSourceVoice(xa_raw.?, &src1_raw, &fmt16, 0, 4.0, &cb, null, null));
    const src1: *SourceVoiceObj = @ptrCast(@alignCast(src1_raw.?));

    var pcm16: [64]i16 = @splat(16384); // 16384 / 32768 = 0.5
    const buf1 = XAUDIO2_BUFFER{
        .Flags = XAUDIO2_END_OF_STREAM,
        .AudioBytes = @sizeOf(@TypeOf(pcm16)),
        .pAudioData = @ptrCast(&pcm16[0]),
        .PlayBegin = 0,
        .PlayLength = 0,
        .LoopBegin = 0,
        .LoopLength = 0,
        .LoopCount = 0,
        .pContext = null,
    };
    const pan_left = [2]f32{ 1.0, 0.0 };
    try std.testing.expectEqual(S_OK, src1.lpVtbl.base.SetOutputMatrix(src1_raw.?, master_raw, 1, 2, &pan_left, 0));
    try std.testing.expectEqual(S_OK, src1.lpVtbl.base.SetVolume(src1_raw.?, 0.8, 0));
    try std.testing.expectEqual(S_OK, src1.lpVtbl.SubmitSourceBuffer(src1_raw.?, &buf1, null));
    try std.testing.expectEqual(S_OK, src1.lpVtbl.Start(src1_raw.?, 0, 0));

    // Voice 2: Mono float32 PCM constant 0.25 panned 100% right
    const fmt32 = WAVEFORMATEX{
        .wFormatTag = WAVE_FORMAT_IEEE_FLOAT,
        .nChannels = 1,
        .nSamplesPerSec = 48000,
        .nAvgBytesPerSec = 192000,
        .nBlockAlign = 4,
        .wBitsPerSample = 32,
        .cbSize = 0,
    };
    var src2_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, vtbl.CreateSourceVoice(xa_raw.?, &src2_raw, &fmt32, 0, 4.0, null, null, null));
    const src2: *SourceVoiceObj = @ptrCast(@alignCast(src2_raw.?));
    var pcm32: [64]f32 = @splat(0.25);
    const buf2 = XAUDIO2_BUFFER{
        .Flags = 0,
        .AudioBytes = @sizeOf(@TypeOf(pcm32)),
        .pAudioData = @ptrCast(&pcm32[0]),
        .PlayBegin = 0,
        .PlayLength = 0,
        .LoopBegin = 0,
        .LoopLength = 0,
        .LoopCount = 0,
        .pContext = null,
    };
    const pan_right = [2]f32{ 0.0, 1.0 };
    try std.testing.expectEqual(S_OK, src2.lpVtbl.base.SetOutputMatrix(src2_raw.?, master_raw, 1, 2, &pan_right, 0));
    try std.testing.expectEqual(S_OK, src2.lpVtbl.SubmitSourceBuffer(src2_raw.?, &buf2, null));
    try std.testing.expectEqual(S_OK, src2.lpVtbl.Start(src2_raw.?, 0, 0));

    // Check performance data before mixing
    var perf: XAUDIO2_PERFORMANCE_DATA = undefined;
    vtbl.GetPerformanceData(xa_raw.?, &perf);
    try std.testing.expectEqual(@as(u32, 2), perf.ActiveSourceVoiceCount);
    try std.testing.expectEqual(@as(u32, 2), perf.TotalSourceVoiceCount);

    var out: [64 * 2]f32 = @splat(0.0);
    const mixed = mixAudioFrames(xa_raw.?, &out, 64);
    try std.testing.expectEqual(@as(usize, 64), mixed);
    // Left channel: 0.5 * 0.8 = 0.4; Right channel: 0.25
    try std.testing.expectApproxEqAbs(@as(f32, 0.4), out[0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), out[1], 1e-4);
    try std.testing.expectEqual(@as(u32, 1), CbState.starts);
    try std.testing.expectEqual(@as(u32, 1), CbState.ends);
    try std.testing.expectEqual(@as(u32, 1), CbState.stream_ends);

    var st: XAUDIO2_VOICE_STATE = undefined;
    src1.lpVtbl.GetState(src1_raw.?, &st, 0);
    try std.testing.expectEqual(@as(u32, 0), st.BuffersQueued);
    try std.testing.expectEqual(@as(u64, 64), st.SamplesPlayed);

    src1.lpVtbl.base.DestroyVoice(src1_raw.?);
    src2.lpVtbl.base.DestroyVoice(src2_raw.?);
    master.lpVtbl.base.DestroyVoice(master_raw.?);
    try std.testing.expectEqual(@as(u32, 0), vtbl.Release(xa_raw.?));
}

test "XAudio2 SVF filter attenuates high frequency in LowPass and low frequency in HighPass" {
    const fs: f32 = 48000.0;
    const cutoff: f32 = 1000.0;
    const freq_param: f32 = 2.0 * @sin(math.pi * cutoff / fs);

    // LowPass at 1 kHz: 200 Hz passes, 12 kHz is heavily attenuated
    var lp_low = SvfChannelState{};
    var lp_high = SvfChannelState{};
    const lp_params = XAUDIO2_FILTER_PARAMETERS{
        .Type = @intFromEnum(XAUDIO2_FILTER_TYPE.LowPassFilter),
        .Frequency = freq_param,
        .OneOverQ = 1.0,
    };
    var energy_low: f32 = 0.0;
    var energy_high: f32 = 0.0;
    for (0..512) |i| {
        const t = @as(f32, @floatFromInt(i)) / fs;
        const y_lo = lp_low.process(@sin(2.0 * math.pi * 200.0 * t), lp_params);
        const y_hi = lp_high.process(@sin(2.0 * math.pi * 12000.0 * t), lp_params);
        if (i >= 128) {
            energy_low += y_lo * y_lo;
            energy_high += y_hi * y_hi;
        }
    }
    try std.testing.expect(energy_low > energy_high * 50.0);

    // HighPass at 1 kHz: 12 kHz passes, 100 Hz is heavily attenuated
    var hp_low = SvfChannelState{};
    var hp_high = SvfChannelState{};
    const hp_params = XAUDIO2_FILTER_PARAMETERS{
        .Type = @intFromEnum(XAUDIO2_FILTER_TYPE.HighPassFilter),
        .Frequency = freq_param,
        .OneOverQ = 1.0,
    };
    var hp_e_lo: f32 = 0.0;
    var hp_e_hi: f32 = 0.0;
    for (0..512) |i| {
        const t = @as(f32, @floatFromInt(i)) / fs;
        const y_lo = hp_low.process(@sin(2.0 * math.pi * 100.0 * t), hp_params);
        const y_hi = hp_high.process(@sin(2.0 * math.pi * 12000.0 * t), hp_params);
        if (i >= 128) {
            hp_e_lo += y_lo * y_lo;
            hp_e_hi += y_hi * y_hi;
        }
    }
    try std.testing.expect(hp_e_hi > hp_e_lo * 50.0);
}

test "X3DAudio spatial math: stereo/5.1 panning, distance attenuation, Doppler & LPF" {
    var handle: X3DAUDIO_HANDLE = @splat(0);
    try std.testing.expectEqual(S_OK, x3daudioInitializeImpl(SPEAKER_STEREO, X3DAUDIO_SPEED_OF_SOUND, &handle));

    const listener = X3DAUDIO_LISTENER{
        .OrientFront = .{ .x = 0, .y = 0, .z = 1 },
        .OrientTop = .{ .x = 0, .y = 1, .z = 0 },
        .Position = .{ .x = 0, .y = 0, .z = 0 },
        .Velocity = .{ .x = 0, .y = 0, .z = 0 },
        .pCone = null,
    };

    // Emitter to the right at distance 20, moving toward listener at 34.35 m/s (0.1c)
    const emitter = X3DAUDIO_EMITTER{
        .pCone = null,
        .OrientFront = .{ .x = -1, .y = 0, .z = 0 },
        .OrientTop = .{ .x = 0, .y = 1, .z = 0 },
        .Position = .{ .x = 20, .y = 0, .z = 0 },
        .Velocity = .{ .x = -34.35, .y = 0, .z = 0 },
        .InnerRadius = 0,
        .InnerRadiusAngle = 0,
        .ChannelCount = 1,
        .ChannelRadius = 0,
        .pChannelAzimuths = null,
        .pVolumeCurve = null,
        .pLFECurve = null,
        .pLPFDirectCurve = null,
        .pLPFReverbCurve = null,
        .pReverbCurve = null,
        .CurveDistanceScaler = 10.0,
        .DopplerScaler = 1.0,
    };

    var matrix: [2]f32 = .{ 0, 0 };
    var delays: [2]f32 = .{ 0, 0 };
    var dsp = std.mem.zeroes(X3DAUDIO_DSP_SETTINGS);
    dsp.pMatrixCoefficients = &matrix;
    dsp.pDelayTimes = &delays;
    dsp.SrcChannelCount = 1;
    dsp.DstChannelCount = 2;

    x3daudioCalculateImpl(
        &handle,
        &listener,
        &emitter,
        X3DAUDIO_CALCULATE_MATRIX | X3DAUDIO_CALCULATE_DELAY | X3DAUDIO_CALCULATE_DOPPLER |
            X3DAUDIO_CALCULATE_LPF_DIRECT | X3DAUDIO_CALCULATE_LPF_REVERB | X3DAUDIO_CALCULATE_REVERB,
        &dsp,
    );

    // Distance = 20, scaler = 10 => inverse attenuation = 0.5; full right => L=0, R=0.5
    try std.testing.expectApproxEqAbs(@as(f32, 20.0), dsp.EmitterToListenerDistance, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), matrix[0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), matrix[1], 1e-4);
    // Approaching at 0.1c => Doppler = 1 / 0.9 = 1.1111...
    try std.testing.expectApproxEqAbs(@as(f32, 1.0 / 0.9), dsp.DopplerFactor, 1e-3);
    try std.testing.expect(dsp.LPFDirectCoefficient > 0.5 and dsp.LPFDirectCoefficient < 1.0);
    // Right ear receives sound slightly earlier than left ear
    try std.testing.expect(delays[1] < delays[0]);

    // 5.1 front-center emitter panning
    var h51: X3DAUDIO_HANDLE = @splat(0);
    try std.testing.expectEqual(S_OK, x3daudioInitializeImpl(SPEAKER_5POINT1, X3DAUDIO_SPEED_OF_SOUND, &h51));
    var front_emitter = emitter;
    front_emitter.Position = .{ .x = 0, .y = 0, .z = 5 };
    front_emitter.Velocity = .{ .x = 0, .y = 0, .z = 0 };
    var mat51: [6]f32 = @splat(0);
    dsp.pMatrixCoefficients = &mat51;
    dsp.DstChannelCount = 6;
    x3daudioCalculateImpl(&h51, &listener, &front_emitter, X3DAUDIO_CALCULATE_MATRIX, &dsp);
    // Channel 2 is FRONT_CENTER -> full gain 1.0 (d=5 <= scaler=10)
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), mat51[2], 1e-4);
}

test "XAPOFX DSP suite: FXEQ, FXMasteringLimiter, FXReverb, FXEcho & VolumeMeter" {
    const fmt = WAVEFORMATEX{
        .wFormatTag = WAVE_FORMAT_IEEE_FLOAT,
        .nChannels = 2,
        .nSamplesPerSec = 48000,
        .nAvgBytesPerSec = 384000,
        .nBlockAlign = 8,
        .wBitsPerSample = 32,
        .cbSize = 0,
    };
    const lock_p = XAPO_LOCKFORPROCESS_BUFFER_PARAMETERS{ .pFormat = &fmt, .MaxFrameCount = 512 };

    // 1. FXMasteringLimiter tames hot peaks
    var lim_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, createFxImpl(&CLSID_FXMasteringLimiter, &lim_raw, null, 0));
    const lim: *IXAPO = @ptrCast(@alignCast(lim_raw.?));
    var lim_p_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, lim.lpVtbl.QueryInterface(lim_raw.?, &IID_IXAPOParameters, &lim_p_raw));
    const lim_p: *IXAPOParameters = @ptrCast(@alignCast(lim_p_raw.?));
    const lp = FXMASTERINGLIMITER_PARAMETERS{ .Release = 5, .Loudness = 500 }; // ceiling = 0.5
    lim_p.lpVtbl.SetParameters(lim_p_raw.?, &lp, @sizeOf(FXMASTERINGLIMITER_PARAMETERS));
    try std.testing.expectEqual(S_OK, lim.lpVtbl.LockForProcess(lim_raw.?, 1, @ptrCast(&lock_p), 1, @ptrCast(&lock_p)));

    var hot_buf: [128 * 2]f32 = @splat(2.0);
    var proc = XAPO_PROCESS_BUFFER_PARAMETERS{ .pBuffer = &hot_buf, .BufferFlags = XAPO_BUFFER_VALID, .ValidFrameCount = 128 };
    lim.lpVtbl.Process(lim_raw.?, 1, @ptrCast(&proc), 1, @ptrCast(&proc), dllTrue());
    try std.testing.expect(hot_buf[10] <= 0.501);
    _ = lim_p.lpVtbl.Release(lim_p_raw.?);
    try std.testing.expectEqual(@as(u32, 0), lim.lpVtbl.Release(lim_raw.?));

    // 2. FXEcho produces delayed impulse tail
    var echo_raw: ?*anyopaque = null;
    const ep = FXECHO_PARAMETERS{ .WetDryMix = 0.5, .Feedback = 0.5, .Delay = 2.0 }; // 2ms @ 48kHz = 96 frames
    try std.testing.expectEqual(S_OK, createFxImpl(&CLSID_FXEcho, &echo_raw, &ep, @sizeOf(FXECHO_PARAMETERS)));
    const echo: *IXAPO = @ptrCast(@alignCast(echo_raw.?));
    try std.testing.expectEqual(S_OK, echo.lpVtbl.LockForProcess(echo_raw.?, 1, @ptrCast(&lock_p), 1, @ptrCast(&lock_p)));
    var imp_buf: [256 * 2]f32 = @splat(0.0);
    imp_buf[0] = 1.0;
    imp_buf[1] = 1.0;
    var eproc = XAPO_PROCESS_BUFFER_PARAMETERS{ .pBuffer = &imp_buf, .BufferFlags = XAPO_BUFFER_VALID, .ValidFrameCount = 256 };
    echo.lpVtbl.Process(echo_raw.?, 1, @ptrCast(&eproc), 1, @ptrCast(&eproc), dllTrue());
    // Dry impulse at 0 -> 0.5; first echo at frame 96 -> 0.5; second echo at frame 192 -> 0.25
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), imp_buf[0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), imp_buf[96 * 2], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), imp_buf[192 * 2], 1e-4);
    try std.testing.expectEqual(@as(u32, 0), echo.lpVtbl.Release(echo_raw.?));

    // 3. FXEQ boosts 1 kHz band
    var eq_raw: ?*anyopaque = null;
    const eqp = FXEQ_PARAMETERS{ .FrequencyCenter1 = 1000.0, .Gain1 = 4.0, .Bandwidth1 = 1.0 };
    try std.testing.expectEqual(S_OK, createFxImpl(&CLSID_FXEQ, &eq_raw, &eqp, @sizeOf(FXEQ_PARAMETERS)));
    const eq: *IXAPO = @ptrCast(@alignCast(eq_raw.?));
    try std.testing.expectEqual(S_OK, eq.lpVtbl.LockForProcess(eq_raw.?, 1, @ptrCast(&lock_p), 1, @ptrCast(&lock_p)));
    var tone: [256 * 2]f32 = @splat(0.0);
    for (0..256) |i| {
        const s = 0.2 * @sin(2.0 * math.pi * 1000.0 * @as(f32, @floatFromInt(i)) / 48000.0);
        tone[i * 2] = s;
        tone[i * 2 + 1] = s;
    }
    var eq_proc = XAPO_PROCESS_BUFFER_PARAMETERS{ .pBuffer = &tone, .BufferFlags = XAPO_BUFFER_VALID, .ValidFrameCount = 256 };
    eq.lpVtbl.Process(eq_raw.?, 1, @ptrCast(&eq_proc), 1, @ptrCast(&eq_proc), dllTrue());
    var max_out: f32 = 0.0;
    for (128..256) |i| max_out = @max(max_out, @abs(tone[i * 2]));
    try std.testing.expect(max_out > 0.5);
    try std.testing.expectEqual(@as(u32, 0), eq.lpVtbl.Release(eq_raw.?));

    // 4. FXReverb generates non-zero tail after impulse
    var rev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, createAudioReverbImpl(&rev_raw));
    const rev: *IXAPO = @ptrCast(@alignCast(rev_raw.?));
    try std.testing.expectEqual(S_OK, rev.lpVtbl.LockForProcess(rev_raw.?, 1, @ptrCast(&lock_p), 1, @ptrCast(&lock_p)));
    var rev_buf: [1600 * 2]f32 = @splat(0.0);
    rev_buf[0] = 1.0;
    rev_buf[1] = 1.0;
    var rproc = XAPO_PROCESS_BUFFER_PARAMETERS{ .pBuffer = &rev_buf, .BufferFlags = XAPO_BUFFER_VALID, .ValidFrameCount = 1600 };
    rev.lpVtbl.Process(rev_raw.?, 1, @ptrCast(&rproc), 1, @ptrCast(&rproc), dllTrue());
    var tail_energy: f32 = 0.0;
    for (1100..1600) |i| tail_energy += @abs(rev_buf[i * 2]);
    try std.testing.expect(tail_energy > 0.1);
    try std.testing.expectEqual(@as(u32, 0), rev.lpVtbl.Release(rev_raw.?));

    // 5. AudioVolumeMeter measures peak & RMS accurately
    var vm_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, createAudioVolumeMeterImpl(&vm_raw));
    const vm: *IXAPO = @ptrCast(@alignCast(vm_raw.?));
    try std.testing.expectEqual(S_OK, vm.lpVtbl.LockForProcess(vm_raw.?, 1, @ptrCast(&lock_p), 1, @ptrCast(&lock_p)));
    var vm_buf: [64 * 2]f32 = undefined;
    for (0..64) |i| {
        vm_buf[i * 2] = 0.5;
        vm_buf[i * 2 + 1] = -0.25;
    }
    var vm_proc = XAPO_PROCESS_BUFFER_PARAMETERS{ .pBuffer = &vm_buf, .BufferFlags = XAPO_BUFFER_VALID, .ValidFrameCount = 64 };
    vm.lpVtbl.Process(vm_raw.?, 1, @ptrCast(&vm_proc), 1, @ptrCast(&vm_proc), dllTrue());
    var vm_p_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, vm.lpVtbl.QueryInterface(vm_raw.?, &IID_IXAPOParameters, &vm_p_raw));
    const vm_p: *IXAPOParameters = @ptrCast(@alignCast(vm_p_raw.?));
    var peaks = [2]f32{ 0, 0 };
    var rms = [2]f32{ 0, 0 };
    var levels = XAUDIO2FX_VOLUMEMETER_LEVELS{ .pPeakLevels = &peaks, .pRMSLevels = &rms, .ChannelCount = 2 };
    vm_p.lpVtbl.GetParameters(vm_p_raw.?, &levels, @sizeOf(XAUDIO2FX_VOLUMEMETER_LEVELS));
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), peaks[0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), rms[1], 1e-4);
    _ = vm_p.lpVtbl.Release(vm_p_raw.?);
    try std.testing.expectEqual(@as(u32, 0), vm.lpVtbl.Release(vm_raw.?));
}

test "XACT Engine WaveBank (WBND/DNBW) & SoundBank (SDBK) binary parsing and COM lifecycle" {
    var eng_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, xactCreateEngineImpl(3, 7, 0, &eng_raw));
    const eng: *XactEngineObj = @ptrCast(@alignCast(eng_raw.?));
    try std.testing.expectEqual(S_OK, eng.lpVtbl.Initialize(eng_raw.?, null));

    // Build a genuine little-endian WBND WaveBank with 1 stereo 44.1kHz 16-bit entry named "spud_theme"
    var wb_data: [256]u8 = @splat(0);
    @memcpy(wb_data[0..4], "WBND");
    std.mem.writeInt(u32, wb_data[4..8], 44, .little); // XACT3 version
    std.mem.writeInt(u32, wb_data[8..12], 43, .little); // HeaderVersion
    // Segment 0: BankData at offset 52, len 96
    std.mem.writeInt(u32, wb_data[12..16], 52, .little);
    std.mem.writeInt(u32, wb_data[16..20], 96, .little);
    // Segment 1: EntryMetaData at offset 148, len 24
    std.mem.writeInt(u32, wb_data[20..24], 148, .little);
    std.mem.writeInt(u32, wb_data[24..28], 24, .little);
    // Segment 3: EntryNames at offset 172, len 64
    std.mem.writeInt(u32, wb_data[36..40], 172, .little);
    std.mem.writeInt(u32, wb_data[40..44], 64, .little);

    // BankData @ 52
    std.mem.writeInt(u32, wb_data[52..56], 0x00010000, .little); // entry names flag
    std.mem.writeInt(u32, wb_data[56..60], 1, .little); // entry_count = 1
    @memcpy(wb_data[60..71], "MainWaves\x00\x00");
    std.mem.writeInt(u32, wb_data[124..128], 24, .little); // meta elem size
    std.mem.writeInt(u32, wb_data[128..132], 64, .little); // name elem size
    // EntryMetaData @ 148: duration=44100 samples, stereo 44100Hz 16-bit PCM
    const mini_fmt: u32 = (0) | (2 << 2) | (44100 << 5) | (1 << 31);
    std.mem.writeInt(u32, wb_data[148..152], 44100 << 4, .little);
    std.mem.writeInt(u32, wb_data[152..156], mini_fmt, .little);
    // EntryName @ 172
    @memcpy(wb_data[172..182], "spud_theme");

    var wb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, eng.lpVtbl.CreateInMemoryWaveBank(eng_raw.?, &wb_data, wb_data.len, 0, 0, &wb_raw));
    const wb: *XactWaveBankObj = @ptrCast(@alignCast(wb_raw.?));
    var num_waves: u16 = 0;
    try std.testing.expectEqual(S_OK, wb.lpVtbl.GetNumWaves(wb_raw.?, &num_waves));
    try std.testing.expectEqual(@as(u16, 1), num_waves);
    try std.testing.expectEqual(@as(u16, 0), wb.lpVtbl.GetWaveIndex(wb_raw.?, "spud_theme"));
    var wprops: XACT_WAVE_PROPERTIES = undefined;
    try std.testing.expectEqual(S_OK, wb.lpVtbl.GetWaveProperties(wb_raw.?, 0, &wprops));
    try std.testing.expectEqual(@as(u32, 44100), wprops.samples_per_sec);
    try std.testing.expectEqual(@as(u16, 2), wprops.channels);
    try std.testing.expectEqual(@as(u16, 16), wprops.bits_per_sample);

    // Build a genuine SoundBank ("SDBK") with 2 cues: "buntatoes_cantina" and "laser_zap"
    var sb_data: [192]u8 = @splat(0);
    @memcpy(sb_data[0..4], "SDBK");
    std.mem.writeInt(u16, sb_data[4..6], 46, .little);
    std.mem.writeInt(u16, sb_data[6..8], 43, .little);
    std.mem.writeInt(u16, sb_data[19..21], 2, .little); // simple cues = 2
    std.mem.writeInt(u16, sb_data[25..27], 2, .little); // total cues = 2
    std.mem.writeInt(u32, sb_data[40..44], 120, .little); // cueNamesOffset = 120
    @memcpy(sb_data[120..138], "buntatoes_cantina\x00");
    @memcpy(sb_data[138..148], "laser_zap\x00");

    var sb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, eng.lpVtbl.CreateSoundBank(eng_raw.?, &sb_data, sb_data.len, 0, 0, &sb_raw));
    const sb: *XactSoundBankObj = @ptrCast(@alignCast(sb_raw.?));
    var num_cues: u16 = 0;
    try std.testing.expectEqual(S_OK, sb.lpVtbl.GetNumCues(sb_raw.?, &num_cues));
    try std.testing.expectEqual(@as(u16, 2), num_cues);
    const cue_idx = sb.lpVtbl.GetCueIndex(sb_raw.?, "buntatoes_cantina");
    try std.testing.expectEqual(@as(u16, 0), cue_idx);
    try std.testing.expectEqual(@as(u16, 1), sb.lpVtbl.GetCueIndex(sb_raw.?, "laser_zap"));

    var cue_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, sb.lpVtbl.Play(sb_raw.?, cue_idx, 0, 0, &cue_raw));
    const cue: *XactCueObj = @ptrCast(@alignCast(cue_raw.?));
    var cstate: u32 = 0;
    try std.testing.expectEqual(S_OK, cue.lpVtbl.GetState(cue_raw.?, &cstate));
    try std.testing.expectEqual(XACT_STATE_PLAYING, cstate);
    _ = cue.lpVtbl.Destroy(cue_raw.?);
    _ = sb.lpVtbl.Destroy(sb_raw.?);
    _ = wb.lpVtbl.Destroy(wb_raw.?);
    _ = eng.lpVtbl.ShutDown(eng_raw.?);
    try std.testing.expectEqual(@as(u32, 0), eng.lpVtbl.Release(eng_raw.?));
}
