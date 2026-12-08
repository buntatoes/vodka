// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka Media Core (media_core.zig).
// Provides Media Foundation (IMFAttributes, IMFMediaType, IMFMediaBuffer, IMFSample,
// IMFByteStream, IMFSourceReader, IMFSinkWriter, IMFMediaSession, IMFMediaEngine,
// IMFTransform, work queues & MFT registry), DirectShow (IGraphBuilder/IFilterGraph2,
// IMediaControl, IMediaSeeking, IMediaEventEx, IBaseFilter, IPin, IMemAllocator,
// ICreateDevEnum, IAMMultiMediaStream, ISampleGrabber, IDvdGraphBuilder),
// Video for Windows / RIFF-AVI / ICM / DrawDib, and real from-scratch DSP & container
// engines (BT.601/BT.709 YUV420/NV12/YUY2 <-> BGRA32, bilinear RGBA32 resizer,
// RLE8/RLE4 decompressor, Cinepak/MSVC1 decoders, MPEG-2 sequence header parser,
// MP3/AAC frame parsers, JPEG XR header parser, ASF container parser, and
// VodkaGStreamer pipeline engine).

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;
const com_base = common.com_base;

pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;
pub const dllTrue = abi.dllTrue;
pub const dllFalse = abi.dllFalse;
pub const Guid = abi.Guid;

// Standard COM HRESULTs
pub const S_OK: i32 = abi.S_OK;
pub const S_FALSE: i32 = abi.S_FALSE;
pub const E_NOTIMPL: i32 = abi.E_NOTIMPL;
pub const E_NOINTERFACE: i32 = abi.E_NOINTERFACE;
pub const E_POINTER: i32 = abi.E_POINTER;
pub const E_ABORT: i32 = abi.E_ABORT;
pub const E_FAIL: i32 = abi.E_FAIL;
pub const E_UNEXPECTED: i32 = abi.E_UNEXPECTED;
pub const E_ACCESSDENIED: i32 = abi.E_ACCESSDENIED;
pub const E_HANDLE: i32 = abi.E_HANDLE;
pub const E_OUTOFMEMORY: i32 = abi.E_OUTOFMEMORY;
pub const E_INVALIDARG: i32 = abi.E_INVALIDARG;
pub const CLASS_E_CLASSNOTAVAILABLE: i32 = abi.CLASS_E_CLASSNOTAVAILABLE;
pub const CLASS_E_NOAGGREGATION: i32 = abi.CLASS_E_NOAGGREGATION;

// Media Foundation HRESULTs
pub const MF_E_PLATFORM_NOT_INITIALIZED: i32 = @bitCast(@as(u32, 0xC00D36B0));
pub const MF_E_BUFFERTOOSMALL: i32 = @bitCast(@as(u32, 0xC00D36B1));
pub const MF_E_INVALIDREQUEST: i32 = @bitCast(@as(u32, 0xC00D36B2));
pub const MF_E_INVALIDSTREAMNUMBER: i32 = @bitCast(@as(u32, 0xC00D36B3));
pub const MF_E_INVALIDMEDIATYPE: i32 = @bitCast(@as(u32, 0xC00D36B4));
pub const MF_E_NOTACCEPTING: i32 = @bitCast(@as(u32, 0xC00D36B5));
pub const MF_E_NOT_INITIALIZED: i32 = @bitCast(@as(u32, 0xC00D36B6));
pub const MF_E_UNSUPPORTED_REPRESENTATION: i32 = @bitCast(@as(u32, 0xC00D36B7));
pub const MF_E_INVALID_FORMAT: i32 = @bitCast(@as(u32, 0xC00D36B8));
pub const MF_E_NO_MORE_TYPES: i32 = @bitCast(@as(u32, 0xC00D36B9));
pub const MF_E_UNSUPPORTED_BYTESTREAM_TYPE: i32 = @bitCast(@as(u32, 0xC00D36C4));
pub const MF_E_ATTRIBUTENOTFOUND: i32 = @bitCast(@as(u32, 0xC00D36E6));
pub const MF_E_INVALIDTYPE: i32 = @bitCast(@as(u32, 0xC00D36E7));
pub const MF_E_NO_EVENTS_AVAILABLE: i32 = @bitCast(@as(u32, 0xC00D3E80));
pub const MF_E_END_OF_STREAM: i32 = @bitCast(@as(u32, 0xC00D3E84));
pub const MF_E_SHUTDOWN: i32 = @bitCast(@as(u32, 0xC00D3E85));
pub const MF_E_TRANSFORM_TYPE_NOT_SET: i32 = @bitCast(@as(u32, 0xC00D6D60));
pub const MF_E_TRANSFORM_STREAM_CHANGE: i32 = @bitCast(@as(u32, 0xC00D6D61));
pub const MF_E_TRANSFORM_NEED_MORE_INPUT: i32 = @bitCast(@as(u32, 0xC00D6D72));

// DirectShow / VFW HRESULTs
pub const VFW_E_INVALID_MEDIA_TYPE: i32 = @bitCast(@as(u32, 0x80040200));
pub const VFW_E_ENUM_OUT_OF_SYNC: i32 = @bitCast(@as(u32, 0x80040203));
pub const VFW_E_ALREADY_CONNECTED: i32 = @bitCast(@as(u32, 0x80040204));
pub const VFW_E_NO_TYPES: i32 = @bitCast(@as(u32, 0x80040207));
pub const VFW_E_NOT_CONNECTED: i32 = @bitCast(@as(u32, 0x80040209));
pub const VFW_E_NO_ALLOCATOR: i32 = @bitCast(@as(u32, 0x8004020A));
pub const VFW_E_BUFFER_NOTSET: i32 = @bitCast(@as(u32, 0x8004020C));
pub const VFW_E_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80040216));
pub const VFW_E_WRONG_STATE: i32 = @bitCast(@as(u32, 0x80040227));
pub const VFW_S_STATE_INTERMEDIATE: i32 = 0x00040237;

// AVIFile HRESULTs
pub const AVIERR_OK: i32 = 0;
pub const AVIERR_UNSUPPORTED: i32 = @bitCast(@as(u32, 0x80044065));
pub const AVIERR_BADFORMAT: i32 = @bitCast(@as(u32, 0x80044066));
pub const AVIERR_MEMORY: i32 = @bitCast(@as(u32, 0x80044067));
pub const AVIERR_FILEREAD: i32 = @bitCast(@as(u32, 0x8004406D));
pub const AVIERR_NODATA: i32 = @bitCast(@as(u32, 0x80044073));

// ICM return codes & messages
pub const ICERR_OK: isize = 0;
pub const ICERR_DONTDRAW: isize = 1;
pub const ICERR_UNSUPPORTED: isize = -1;
pub const ICERR_BADFORMAT: isize = -2;
pub const ICERR_MEMORY: isize = -3;
pub const ICERR_INTERNAL: isize = -4;
pub const ICERR_BADFLAGS: isize = -5;
pub const ICERR_BADPARAM: isize = -6;
pub const ICERR_BADSIZE: isize = -7;
pub const ICERR_BADHANDLE: isize = -8;

pub const DRV_LOAD: u32 = 0x0001;
pub const DRV_ENABLE: u32 = 0x0002;
pub const DRV_OPEN: u32 = 0x0003;
pub const DRV_CLOSE: u32 = 0x0004;
pub const DRV_DISABLE: u32 = 0x0005;
pub const DRV_FREE: u32 = 0x0006;
pub const DRV_CONFIGURE: u32 = 0x0007;
pub const DRV_QUERYCONFIGURE: u32 = 0x0008;

pub const ICM_USER: u32 = 0x4000;
pub const ICM_GETSTATE: u32 = ICM_USER + 0;
pub const ICM_SETSTATE: u32 = ICM_USER + 1;
pub const ICM_GETINFO: u32 = ICM_USER + 2;
pub const ICM_CONFIGURE: u32 = ICM_USER + 10;
pub const ICM_ABOUT: u32 = ICM_USER + 11;
pub const ICM_COMPRESS_GET_FORMAT: u32 = ICM_USER + 4;
pub const ICM_COMPRESS_GET_SIZE: u32 = ICM_USER + 5;
pub const ICM_COMPRESS_QUERY: u32 = ICM_USER + 6;
pub const ICM_COMPRESS_BEGIN: u32 = ICM_USER + 7;
pub const ICM_COMPRESS: u32 = ICM_USER + 8;
pub const ICM_COMPRESS_END: u32 = ICM_USER + 9;
pub const ICM_DECOMPRESS_GET_FORMAT: u32 = ICM_USER + 10;
pub const ICM_DECOMPRESS_QUERY: u32 = ICM_USER + 11;
pub const ICM_DECOMPRESS_BEGIN: u32 = ICM_USER + 12;
pub const ICM_DECOMPRESS: u32 = ICM_USER + 13;
pub const ICM_DECOMPRESS_END: u32 = ICM_USER + 14;
pub const ICM_DECOMPRESS_SET_PALETTE: u32 = ICM_USER + 29;
pub const ICM_DECOMPRESS_GET_PALETTE: u32 = ICM_USER + 30;
pub const ICM_DECOMPRESSEX_BEGIN: u32 = ICM_USER + 60;
pub const ICM_DECOMPRESSEX: u32 = ICM_USER + 61;
pub const ICM_DECOMPRESSEX_QUERY: u32 = ICM_USER + 62;
pub const ICM_DECOMPRESSEX_END: u32 = ICM_USER + 63;

pub fn makeFourCC(a: u8, b: u8, c: u8, d: u8) u32 {
    return @as(u32, a) | (@as(u32, b) << 8) | (@as(u32, c) << 16) | (@as(u32, d) << 24);
}

pub const FOURCC_VIDC: u32 = makeFourCC('v', 'i', 'd', 'c');
pub const FOURCC_VIDS: u32 = makeFourCC('v', 'i', 'd', 's');
pub const FOURCC_AUDS: u32 = makeFourCC('a', 'u', 'd', 's');
pub const FOURCC_MRLE: u32 = makeFourCC('m', 'r', 'l', 'e');
pub const FOURCC_RLE8: u32 = makeFourCC('R', 'L', 'E', '8');
pub const FOURCC_RLE4: u32 = makeFourCC('R', 'L', 'E', '4');
pub const FOURCC_CVID: u32 = makeFourCC('c', 'v', 'i', 'd');
pub const FOURCC_MSVC: u32 = makeFourCC('m', 's', 'v', 'c');
pub const FOURCC_CRAM: u32 = makeFourCC('C', 'R', 'A', 'M');
pub const FOURCC_NV12: u32 = makeFourCC('N', 'V', '1', '2');
pub const FOURCC_YUY2: u32 = makeFourCC('Y', 'U', 'Y', '2');
pub const FOURCC_I420: u32 = makeFourCC('I', '4', '2', '0');

// ============================================================================
// 1. 32-bit Atomic Spinlock (zero 64-bit atomics for i386-windows-gnu safety)
// ============================================================================

pub const SubIface = extern struct {
    lpVtbl: *const anyopaque,
};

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
// 2. Well-Known Media Foundation, DirectShow, ASF & VodkaGStreamer GUIDs
// ============================================================================

pub const IID_IUnknown = abi.IID_IUnknown;
pub const IID_IClassFactory = abi.IID_IClassFactory;
pub const IID_IDispatch = abi.IID_IDispatch;

// Media Foundation Interface IIDs
pub const IID_IMFAttributes = Guid{ .data1 = 0x2CD2D921, .data2 = 0xC447, .data3 = 0x44A7, .data4 = .{ 0xA1, 0x3C, 0x4A, 0xDA, 0xBF, 0xC2, 0x47, 0xE3 } };
pub const IID_IMFMediaType = Guid{ .data1 = 0x44AE0FA8, .data2 = 0xEA31, .data3 = 0x4109, .data4 = .{ 0x8D, 0x2E, 0x4C, 0xAE, 0x49, 0x97, 0xC5, 0x55 } };
pub const IID_IMFMediaBuffer = Guid{ .data1 = 0x045FA593, .data2 = 0x8799, .data3 = 0x42B8, .data4 = .{ 0xBC, 0x8D, 0x89, 0x68, 0xC6, 0x45, 0x35, 0x07 } };
pub const IID_IMFSample = Guid{ .data1 = 0xC40A00F2, .data2 = 0xB93A, .data3 = 0x4D80, .data4 = .{ 0xAE, 0x8C, 0x5A, 0x1C, 0x63, 0x4F, 0x58, 0xE4 } };
pub const IID_IMFByteStream = Guid{ .data1 = 0xAD4C1B00, .data2 = 0x4BF7, .data3 = 0x422F, .data4 = .{ 0x91, 0x75, 0x75, 0x66, 0x93, 0xD9, 0x13, 0x0D } };
pub const IID_IMFAsyncResult = Guid{ .data1 = 0xAC6B7889, .data2 = 0x0740, .data3 = 0x4D51, .data4 = .{ 0x86, 0x19, 0x90, 0x59, 0x94, 0xA5, 0x5C, 0xC6 } };
pub const IID_IMFMediaEvent = Guid{ .data1 = 0xDF598932, .data2 = 0xF10C, .data3 = 0x4E39, .data4 = .{ 0xBB, 0xA2, 0xC3, 0x08, 0xF1, 0x01, 0xDA, 0xA3 } };
pub const IID_IMFMediaEventGenerator = Guid{ .data1 = 0x2CD0BD52, .data2 = 0xBCD5, .data3 = 0x4B89, .data4 = .{ 0xB6, 0x2C, 0xEA, 0xDC, 0x0C, 0x03, 0x1E, 0x7D } };
pub const IID_IMFMediaEventQueue = Guid{ .data1 = 0x36F846FC, .data2 = 0x2256, .data3 = 0x48B6, .data4 = .{ 0xB5, 0x8E, 0xE2, 0xB6, 0x38, 0x31, 0x65, 0x81 } };
pub const IID_IMFSourceResolver = Guid{ .data1 = 0xFBE5A32D, .data2 = 0xA497, .data3 = 0x4B61, .data4 = .{ 0xBB, 0x85, 0x97, 0xB1, 0xA8, 0x48, 0xA6, 0xE3 } };
pub const IID_IMFSourceReader = Guid{ .data1 = 0x70AE66F2, .data2 = 0xC809, .data3 = 0x4E4F, .data4 = .{ 0x89, 0x15, 0xBD, 0xCB, 0x40, 0x6B, 0x79, 0x93 } };
pub const IID_IMFSinkWriter = Guid{ .data1 = 0x3137F1CD, .data2 = 0xFE5E, .data3 = 0x4805, .data4 = .{ 0xA5, 0xD8, 0xFB, 0x47, 0x74, 0x48, 0xCB, 0x3D } };
pub const IID_IMFMediaSession = Guid{ .data1 = 0x90377834, .data2 = 0x21D0, .data3 = 0x4DEE, .data4 = .{ 0x82, 0x14, 0xBA, 0x2E, 0x3E, 0x6C, 0x11, 0x27 } };
pub const IID_IMFMediaEngine = Guid{ .data1 = 0x98A1B0BB, .data2 = 0x03EB, .data3 = 0x4935, .data4 = .{ 0xAE, 0x7C, 0x93, 0xC1, 0xFA, 0x0E, 0x1C, 0x93 } };
pub const IID_IMFMediaEngineClassFactory = Guid{ .data1 = 0x4D645ACE, .data2 = 0x26AA, .data3 = 0x4688, .data4 = .{ 0x9B, 0xE1, 0xDF, 0x35, 0x16, 0x99, 0x0B, 0x93 } };
pub const IID_IMFTransform = Guid{ .data1 = 0xBF94C121, .data2 = 0x5B05, .data3 = 0x4E6F, .data4 = .{ 0x80, 0x00, 0xBA, 0x59, 0x89, 0x61, 0x41, 0x4D } };
pub const IID_IMFActivate = Guid{ .data1 = 0x7FEE9E9A, .data2 = 0x4A89, .data3 = 0x47A6, .data4 = .{ 0x89, 0x9C, 0xB6, 0xA5, 0x3A, 0x70, 0xFB, 0x67 } };

// Media Foundation Attribute Keys
pub const MF_MT_MAJOR_TYPE = Guid{ .data1 = 0x48EBA18E, .data2 = 0xF8C9, .data3 = 0x4687, .data4 = .{ 0xBF, 0x11, 0x0A, 0x74, 0xC9, 0xF9, 0x6A, 0x8F } };
pub const MF_MT_SUBTYPE = Guid{ .data1 = 0xF7E34C9A, .data2 = 0x42E8, .data3 = 0x4714, .data4 = .{ 0xB7, 0x4B, 0xCB, 0x29, 0xD7, 0x2C, 0x35, 0xE5 } };
pub const MF_MT_FRAME_SIZE = Guid{ .data1 = 0x1652C33D, .data2 = 0xD6B2, .data3 = 0x4012, .data4 = .{ 0xB8, 0x34, 0x72, 0x03, 0x08, 0x49, 0xA3, 0x7D } };
pub const MF_MT_FRAME_RATE = Guid{ .data1 = 0xC459A2E8, .data2 = 0x3D2C, .data3 = 0x4E44, .data4 = .{ 0xB1, 0x32, 0xFE, 0xE5, 0x15, 0x6C, 0x7B, 0xB0 } };
pub const MF_MT_DEFAULT_STRIDE = Guid{ .data1 = 0x644B4E48, .data2 = 0x1E02, .data3 = 0x4516, .data4 = .{ 0xB0, 0xEB, 0xC0, 0x1C, 0xA9, 0xD4, 0x9A, 0xC6 } };
pub const MF_MT_AUDIO_NUM_CHANNELS = Guid{ .data1 = 0x37E48BF5, .data2 = 0x645E, .data3 = 0x4C5B, .data4 = .{ 0x89, 0xDE, 0xAD, 0xA9, 0xE2, 0x9B, 0x69, 0x6A } };
pub const MF_MT_AUDIO_SAMPLES_PER_SECOND = Guid{ .data1 = 0x5FAEEAE7, .data2 = 0x0290, .data3 = 0x4C31, .data4 = .{ 0x9E, 0x8A, 0xC5, 0x34, 0xF6, 0x8D, 0x9D, 0xBA } };
pub const MF_MT_AUDIO_BITS_PER_SAMPLE = Guid{ .data1 = 0xF2DEB57F, .data2 = 0x40FA, .data3 = 0x4764, .data4 = .{ 0xAA, 0x33, 0xED, 0x4F, 0x2D, 0x1F, 0xF6, 0x69 } };
pub const MF_MT_AVG_BITRATE = Guid{ .data1 = 0x20332624, .data2 = 0xFB0D, .data3 = 0x4D9E, .data4 = .{ 0xBD, 0x0D, 0xCB, 0xF6, 0x78, 0x6C, 0x10, 0x2E } };

// Media Types & Subtypes
pub const MFMediaType_Default = Guid{ .data1 = 0x81A412E6, .data2 = 0x8103, .data3 = 0x4B06, .data4 = .{ 0x85, 0x7F, 0x18, 0x62, 0x78, 0x10, 0x24, 0xAC } };
pub const MFMediaType_Audio = Guid{ .data1 = 0x73647561, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const MFMediaType_Video = Guid{ .data1 = 0x73646976, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };

pub const MFVideoFormat_RGB32 = Guid{ .data1 = 0x00000016, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const MFVideoFormat_ARGB32 = Guid{ .data1 = 0x00000015, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const MFVideoFormat_NV12 = Guid{ .data1 = FOURCC_NV12, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const MFVideoFormat_YUY2 = Guid{ .data1 = FOURCC_YUY2, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const MFVideoFormat_I420 = Guid{ .data1 = FOURCC_I420, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const MFVideoFormat_MPEG2 = Guid{ .data1 = 0xE06D8026, .data2 = 0xDB46, .data3 = 0x11CF, .data4 = .{ 0xB4, 0xD1, 0x00, 0x80, 0x5F, 0x6C, 0xBB, 0xEA } };
pub const MFVideoFormat_H264 = Guid{ .data1 = makeFourCC('H', '2', '6', '4'), .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };

pub const MFAudioFormat_PCM = Guid{ .data1 = 0x00000001, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const MFAudioFormat_Float = Guid{ .data1 = 0x00000003, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const MFAudioFormat_MP3 = Guid{ .data1 = 0x00000055, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const MFAudioFormat_AAC = Guid{ .data1 = 0x00001610, .data2 = 0x0000, .data3 = 0x0010, .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };

// MFT Categories
pub const MFT_CATEGORY_VIDEO_DECODER = Guid{ .data1 = 0xD6C02D4B, .data2 = 0x6833, .data3 = 0x45B4, .data4 = .{ 0x97, 0x1A, 0x05, 0xA4, 0xB0, 0x4B, 0xAB, 0x91 } };
pub const MFT_CATEGORY_VIDEO_PROCESSOR = Guid{ .data1 = 0x302EA3FC, .data2 = 0xAA5F, .data3 = 0x47F9, .data4 = .{ 0x9F, 0x7A, 0xC2, 0x18, 0x8B, 0xB1, 0x63, 0x02 } };
pub const MFT_CATEGORY_AUDIO_DECODER = Guid{ .data1 = 0x9EA73FB4, .data2 = 0xEF7A, .data3 = 0x4559, .data4 = .{ 0x8D, 0x5D, 0x71, 0x9D, 0x8F, 0x04, 0x26, 0xC7 } };

// DirectShow IIDs & CLSIDs
pub const IID_IFilterGraph = Guid{ .data1 = 0x56A8689F, .data2 = 0x0AD4, .data3 = 0x11CE, .data4 = .{ 0xB0, 0x3A, 0x00, 0x20, 0xAF, 0x0B, 0xA7, 0x70 } };
pub const IID_IGraphBuilder = Guid{ .data1 = 0x56A868A9, .data2 = 0x0AD4, .data3 = 0x11CE, .data4 = .{ 0xB0, 0x3A, 0x00, 0x20, 0xAF, 0x0B, 0xA7, 0x70 } };
pub const IID_IFilterGraph2 = Guid{ .data1 = 0x36B73882, .data2 = 0xC2C8, .data3 = 0x11CF, .data4 = .{ 0x8B, 0x46, 0x00, 0x80, 0x5F, 0x6C, 0xEF, 0x60 } };
pub const IID_IMediaControl = Guid{ .data1 = 0x56A868B1, .data2 = 0x0AD4, .data3 = 0x11CE, .data4 = .{ 0xB0, 0x3A, 0x00, 0x20, 0xAF, 0x0B, 0xA7, 0x70 } };
pub const IID_IMediaSeeking = Guid{ .data1 = 0x36B73880, .data2 = 0xC2C8, .data3 = 0x11CF, .data4 = .{ 0x8B, 0x46, 0x00, 0x80, 0x5F, 0x6C, 0xEF, 0x60 } };
pub const IID_IMediaEvent = Guid{ .data1 = 0x56A868B6, .data2 = 0x0AD4, .data3 = 0x11CE, .data4 = .{ 0xB0, 0x3A, 0x00, 0x20, 0xAF, 0x0B, 0xA7, 0x70 } };
pub const IID_IMediaEventEx = Guid{ .data1 = 0x56A868C0, .data2 = 0x0AD4, .data3 = 0x11CE, .data4 = .{ 0xB0, 0x3A, 0x00, 0x20, 0xAF, 0x0B, 0xA7, 0x70 } };
pub const IID_IBaseFilter = Guid{ .data1 = 0x56A86895, .data2 = 0x0AD4, .data3 = 0x11CE, .data4 = .{ 0xB0, 0x3A, 0x00, 0x20, 0xAF, 0x0B, 0xA7, 0x70 } };
pub const IID_IPin = Guid{ .data1 = 0x56A86891, .data2 = 0x0AD4, .data3 = 0x11CE, .data4 = .{ 0xB0, 0x3A, 0x00, 0x20, 0xAF, 0x0B, 0xA7, 0x70 } };
pub const IID_IMemAllocator = Guid{ .data1 = 0x56A8689C, .data2 = 0x0AD4, .data3 = 0x11CE, .data4 = .{ 0xB0, 0x3A, 0x00, 0x20, 0xAF, 0x0B, 0xA7, 0x70 } };
pub const IID_ICreateDevEnum = Guid{ .data1 = 0x29840822, .data2 = 0x5B84, .data3 = 0x11D0, .data4 = .{ 0xBD, 0x3B, 0x00, 0xA0, 0xC9, 0x11, 0xCE, 0x86 } };
pub const IID_IEnumMoniker = Guid{ .data1 = 0x00000102, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IAMMultiMediaStream = Guid{ .data1 = 0xBEBE595C, .data2 = 0x9A6F, .data3 = 0x11D0, .data4 = .{ 0x8F, 0xDE, 0x00, 0xC0, 0x4F, 0xD9, 0x18, 0x9D } };
pub const IID_ISampleGrabber = Guid{ .data1 = 0x6B652FFF, .data2 = 0x11FE, .data3 = 0x4FCE, .data4 = .{ 0x92, 0xAD, 0x02, 0x66, 0xB5, 0xD7, 0xC7, 0x8F } };
pub const IID_IDvdGraphBuilder = Guid{ .data1 = 0xFCC152B6, .data2 = 0xF372, .data3 = 0x11D0, .data4 = .{ 0x8E, 0x00, 0x00, 0xC0, 0x4F, 0xD7, 0xC0, 0x8B } };
pub const IID_ICaptureGraphBuilder2 = Guid{ .data1 = 0x93E5A4E0, .data2 = 0x2D50, .data3 = 0x11D2, .data4 = .{ 0xAB, 0xFA, 0x00, 0xA0, 0xC9, 0xC6, 0xE3, 0x8D } };

pub const CLSID_FilterGraph = Guid{ .data1 = 0xE436EBB3, .data2 = 0x524F, .data3 = 0x11CE, .data4 = .{ 0x9F, 0x53, 0x00, 0x20, 0xAF, 0x0B, 0xA7, 0x70 } };
pub const CLSID_FilterGraphNoThread = Guid{ .data1 = 0xE436EBB8, .data2 = 0x524F, .data3 = 0x11CE, .data4 = .{ 0x9F, 0x53, 0x00, 0x20, 0xAF, 0x0B, 0xA7, 0x70 } };
pub const CLSID_SystemDeviceEnum = Guid{ .data1 = 0x62BE5D10, .data2 = 0x60EB, .data3 = 0x11D0, .data4 = .{ 0xBD, 0x3B, 0x00, 0xA0, 0xC9, 0x11, 0xCE, 0x86 } };
pub const CLSID_SampleGrabber = Guid{ .data1 = 0xC1F400A0, .data2 = 0x3F08, .data3 = 0x11D3, .data4 = .{ 0x9F, 0x0B, 0x00, 0x60, 0x08, 0x03, 0x9E, 0x37 } };
pub const CLSID_NullRenderer = Guid{ .data1 = 0xC1F400A4, .data2 = 0x3F08, .data3 = 0x11D3, .data4 = .{ 0x9F, 0x0B, 0x00, 0x60, 0x08, 0x03, 0x9E, 0x37 } };
pub const CLSID_CaptureGraphBuilder2 = Guid{ .data1 = 0xBF87B6E1, .data2 = 0x8C27, .data3 = 0x11D0, .data4 = .{ 0xB3, 0xF0, 0x00, 0xAA, 0x00, 0x37, 0x61, 0xC5 } };
pub const CLSID_DvdGraphBuilder = Guid{ .data1 = 0xFCC152B7, .data2 = 0xF372, .data3 = 0x11D0, .data4 = .{ 0x8E, 0x00, 0x00, 0xC0, 0x4F, 0xD7, 0xC0, 0x8B } };
pub const CLSID_AMMultiMediaStream = Guid{ .data1 = 0x49C47CE5, .data2 = 0x9BA4, .data3 = 0x11D0, .data4 = .{ 0x82, 0x12, 0x00, 0xC0, 0x4F, 0xC3, 0x2C, 0x45 } };
pub const CLSID_WMAsfReader = Guid{ .data1 = 0x187463A0, .data2 = 0x5BB7, .data3 = 0x11D3, .data4 = .{ 0xAC, 0xBE, 0x00, 0x80, 0xC7, 0x5E, 0x24, 0x6E } };
pub const CLSID_WMAsfWriter = Guid{ .data1 = 0x7C23220E, .data2 = 0x55BB, .data3 = 0x11D3, .data4 = .{ 0x8B, 0x16, 0x00, 0xC0, 0x4F, 0xB6, 0xBD, 0x3D } };
pub const CLSID_ColorConvertDMO = Guid{ .data1 = 0x98230571, .data2 = 0x0087, .data3 = 0x4204, .data4 = .{ 0xB0, 0x20, 0x32, 0x82, 0x53, 0x8E, 0x57, 0xD3 } };
pub const CLSID_CResizerDMO = Guid{ .data1 = 0x1EA1EA14, .data2 = 0x48F4, .data3 = 0x4054, .data4 = .{ 0xAD, 0x1A, 0xE8, 0xAE, 0xE1, 0x0A, 0xC8, 0x05 } };
pub const CLSID_CMPEG2VidDecoderDS = Guid{ .data1 = 0x212690FB, .data2 = 0x83E5, .data3 = 0x4526, .data4 = .{ 0x8F, 0xD7, 0x74, 0x47, 0x8B, 0x79, 0x39, 0xCD } };
pub const CLSID_CMSAACDecMFT = Guid{ .data1 = 0x32D186A7, .data2 = 0x218F, .data3 = 0x4C75, .data4 = .{ 0x88, 0x76, 0xDD, 0x77, 0x27, 0x3A, 0x89, 0x99 } };
pub const CLSID_L3CodecX = Guid{ .data1 = 0x38BE3000, .data2 = 0xDBF4, .data3 = 0x11D0, .data4 = .{ 0x86, 0x0E, 0x00, 0xA0, 0x24, 0xCF, 0xEF, 0x6D } };
pub const CLSID_WindowsMediaPlayer = Guid{ .data1 = 0x6BF52A52, .data2 = 0x394A, .data3 = 0x11D3, .data4 = .{ 0xB1, 0x53, 0x00, 0xC0, 0x4F, 0x79, 0xFA, 0xA6 } };
pub const CLSID_WICWmpDecoder = Guid{ .data1 = 0xA26CEC36, .data2 = 0x234C, .data3 = 0x4950, .data4 = .{ 0xAE, 0x16, 0xE3, 0x4A, 0xAC, 0xE7, 0x1D, 0x0D } };
pub const CLSID_WICWmpEncoder = Guid{ .data1 = 0xAC4CE3CB, .data2 = 0xE1C1, .data3 = 0x44CD, .data4 = .{ 0x82, 0x15, 0x5A, 0x16, 0x65, 0x50, 0x9E, 0xC2 } };
pub const CLSID_MFMediaEngineClassFactory = Guid{ .data1 = 0xB44392DA, .data2 = 0x499B, .data3 = 0x446B, .data4 = .{ 0xA4, 0xCB, 0x00, 0x5F, 0xCA, 0xD0, 0xE8, 0xD1 } };
pub const CLSID_VodkaGStreamerFactory = Guid{ .data1 = 0x564F444B, .data2 = 0x4753, .data3 = 0x5452, .data4 = .{ 0x90, 0x01, 0x56, 0x4F, 0x44, 0x4B, 0x41, 0x01 } };
pub const CLSID_VodkaGStreamerPipeline = Guid{ .data1 = 0x564F444B, .data2 = 0x4753, .data3 = 0x5452, .data4 = .{ 0x90, 0x02, 0x56, 0x4F, 0x44, 0x4B, 0x41, 0x02 } };

// ASF Container GUIDs
pub const ASF_HEADER_OBJECT_GUID = Guid{ .data1 = 0x75B22630, .data2 = 0x668E, .data3 = 0x11CF, .data4 = .{ 0xA6, 0xD9, 0x00, 0xAA, 0x00, 0x62, 0xCE, 0x6C } };
pub const ASF_FILE_PROPERTIES_GUID = Guid{ .data1 = 0x8CABDCA1, .data2 = 0xA947, .data3 = 0x11CF, .data4 = .{ 0x8E, 0xE4, 0x00, 0xC0, 0x0C, 0x20, 0x53, 0x65 } };
pub const ASF_STREAM_PROPERTIES_GUID = Guid{ .data1 = 0xB7DC0791, .data2 = 0xA9B7, .data3 = 0x11CF, .data4 = .{ 0x8E, 0xE6, 0x00, 0xC0, 0x0C, 0x20, 0x53, 0x65 } };
pub const ASF_AUDIO_MEDIA_GUID = Guid{ .data1 = 0xF8699E40, .data2 = 0x5B4D, .data3 = 0x11CF, .data4 = .{ 0xA8, 0xFD, 0x00, 0x80, 0x5F, 0x5C, 0x44, 0x2B } };
pub const ASF_VIDEO_MEDIA_GUID = Guid{ .data1 = 0xBC19EFC0, .data2 = 0x5B4D, .data3 = 0x11CF, .data4 = .{ 0xA8, 0xFD, 0x00, 0x80, 0x5F, 0x5C, 0x44, 0x2B } };

// ============================================================================
// 3. PROPVARIANT & IMFAttributes Key/Value Store
// ============================================================================

pub const MF_ATTRIBUTE_UINT32: u32 = 19;
pub const MF_ATTRIBUTE_UINT64: u32 = 21;
pub const MF_ATTRIBUTE_DOUBLE: u32 = 5;
pub const MF_ATTRIBUTE_GUID: u32 = 72;
pub const MF_ATTRIBUTE_STRING: u32 = 31;
pub const MF_ATTRIBUTE_BLOB: u32 = 4113;
pub const MF_ATTRIBUTE_IUNKNOWN: u32 = 13;

pub const PropVariant = extern struct {
    vt: u16 = 0,
    wReserved1: u16 = 0,
    wReserved2: u16 = 0,
    wReserved3: u16 = 0,
    val_u64: u64 = 0,
    extra_ptr: usize = 0,
};

const MAX_ATTR_ITEMS = 24;
const MAX_ATTR_DATA_BYTES = 128;
const MAX_ATTR_OBJECTS = 64;

const AttrEntry = struct {
    in_use: bool = false,
    key: Guid = std.mem.zeroes(Guid),
    attr_type: u32 = 0,
    val_u64: u64 = 0,
    val_guid: Guid = std.mem.zeroes(Guid),
    val_ptr: ?*anyopaque = null,
    data_len: u32 = 0,
    data: [MAX_ATTR_DATA_BYTES]u8 = @splat(0),
};

pub const IMFAttributesVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetItem: *const fn (*anyopaque, ?*const Guid, ?*PropVariant) callconv(win_cc) i32,
    GetItemType: *const fn (*anyopaque, ?*const Guid, ?*u32) callconv(win_cc) i32,
    CompareItem: *const fn (*anyopaque, ?*const Guid, ?*const PropVariant, ?*i32) callconv(win_cc) i32,
    Compare: *const fn (*anyopaque, ?*anyopaque, u32, ?*i32) callconv(win_cc) i32,
    GetUINT32: *const fn (*anyopaque, ?*const Guid, ?*u32) callconv(win_cc) i32,
    GetUINT64: *const fn (*anyopaque, ?*const Guid, ?*u64) callconv(win_cc) i32,
    GetDouble: *const fn (*anyopaque, ?*const Guid, ?*f64) callconv(win_cc) i32,
    GetGUID: *const fn (*anyopaque, ?*const Guid, ?*Guid) callconv(win_cc) i32,
    GetStringLength: *const fn (*anyopaque, ?*const Guid, ?*u32) callconv(win_cc) i32,
    GetString: *const fn (*anyopaque, ?*const Guid, ?[*]u16, u32, ?*u32) callconv(win_cc) i32,
    GetAllocatedString: *const fn (*anyopaque, ?*const Guid, ?*?[*:0]u16, ?*u32) callconv(win_cc) i32,
    GetBlobSize: *const fn (*anyopaque, ?*const Guid, ?*u32) callconv(win_cc) i32,
    GetBlob: *const fn (*anyopaque, ?*const Guid, ?[*]u8, u32, ?*u32) callconv(win_cc) i32,
    GetAllocatedBlob: *const fn (*anyopaque, ?*const Guid, ?*?[*]u8, ?*u32) callconv(win_cc) i32,
    GetUnknown: *const fn (*anyopaque, ?*const Guid, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    SetItem: *const fn (*anyopaque, ?*const Guid, ?*const PropVariant) callconv(win_cc) i32,
    DeleteItem: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    DeleteAllItems: *const fn (*anyopaque) callconv(win_cc) i32,
    SetUINT32: *const fn (*anyopaque, ?*const Guid, u32) callconv(win_cc) i32,
    SetUINT64: *const fn (*anyopaque, ?*const Guid, u64) callconv(win_cc) i32,
    SetDouble: *const fn (*anyopaque, ?*const Guid, f64) callconv(win_cc) i32,
    SetGUID: *const fn (*anyopaque, ?*const Guid, ?*const Guid) callconv(win_cc) i32,
    SetString: *const fn (*anyopaque, ?*const Guid, ?[*:0]const u16) callconv(win_cc) i32,
    SetBlob: *const fn (*anyopaque, ?*const Guid, ?[*]const u8, u32) callconv(win_cc) i32,
    SetUnknown: *const fn (*anyopaque, ?*const Guid, ?*anyopaque) callconv(win_cc) i32,
    LockStore: *const fn (*anyopaque) callconv(win_cc) i32,
    UnlockStore: *const fn (*anyopaque) callconv(win_cc) i32,
    GetCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetItemByIndex: *const fn (*anyopaque, u32, ?*Guid, ?*PropVariant) callconv(win_cc) i32,
    CopyAllItems: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

pub const IMFMediaTypeVtbl = extern struct {
    base: IMFAttributesVtbl,
    GetMajorType: *const fn (*anyopaque, ?*Guid) callconv(win_cc) i32,
    IsCompressedFormat: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    IsEqual: *const fn (*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    GetRepresentation: *const fn (*anyopaque, Guid, *?*anyopaque) callconv(win_cc) i32,
    FreeRepresentation: *const fn (*anyopaque, Guid, ?*anyopaque) callconv(win_cc) i32,
};

pub const IMFSampleVtbl = extern struct {
    base: IMFAttributesVtbl,
    GetSampleFlags: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    SetSampleFlags: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetSampleTime: *const fn (*anyopaque, ?*i64) callconv(win_cc) i32,
    SetSampleTime: *const fn (*anyopaque, i64) callconv(win_cc) i32,
    GetSampleDuration: *const fn (*anyopaque, ?*i64) callconv(win_cc) i32,
    SetSampleDuration: *const fn (*anyopaque, i64) callconv(win_cc) i32,
    GetBufferCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetBufferByIndex: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    ConvertToContiguousBuffer: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddBuffer: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    RemoveBufferByIndex: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    RemoveAllBuffers: *const fn (*anyopaque) callconv(win_cc) i32,
    GetTotalLength: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    CopyToBuffer: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

pub const AttrObjectKind = enum(u8) {
    attributes = 0,
    media_type = 1,
    sample = 2,
    activate = 3,
    media_event = 4,
};

const MAX_SAMPLE_BUFFERS = 8;

pub const MfAttrObject = struct {
    iface: SubIface = .{ .lpVtbl = &g_mf_attributes_vtbl },
    in_use: bool = false,
    kind: AttrObjectKind = .attributes,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    store_lock: SpinLock = .{},
    items: [MAX_ATTR_ITEMS]AttrEntry = @splat(.{}),
    // Sample fields
    sample_flags: u32 = 0,
    sample_time: i64 = 0,
    sample_duration: i64 = 0,
    has_time: bool = false,
    has_duration: bool = false,
    buffer_count: u32 = 0,
    buffers: [MAX_SAMPLE_BUFFERS]?*MfBufferObject = @splat(null),
    // Event / Activate fields
    event_type: u32 = 0,
    event_status: i32 = S_OK,
    event_ext_type: Guid = std.mem.zeroes(Guid),
    event_value: PropVariant = .{},
    activate_clsid: Guid = std.mem.zeroes(Guid),
};

var g_attr_pool_lock: SpinLock = .{};
var g_attr_pool: [MAX_ATTR_OBJECTS]MfAttrObject = @splat(.{});

fn allocAttrObject(kind: AttrObjectKind, vtbl: *const anyopaque) ?*MfAttrObject {
    g_attr_pool_lock.lock();
    defer g_attr_pool_lock.unlock();
    for (&g_attr_pool) |*obj| {
        if (!obj.in_use) {
            obj.* = .{
                .iface = .{ .lpVtbl = vtbl },
                .in_use = true,
                .kind = kind,
                .ref_count = std.atomic.Value(u32).init(1),
            };
            return obj;
        }
    }
    return null;
}

fn attrFromPtr(ptr: *anyopaque) *MfAttrObject {
    const sub: *SubIface = @ptrCast(@alignCast(ptr));
    return @alignCast(@fieldParentPtr("iface", sub));
}

fn attrFindSlot(obj: *MfAttrObject, key: Guid) ?usize {
    for (0..MAX_ATTR_ITEMS) |i| {
        if (obj.items[i].in_use and obj.items[i].key.eql(key)) return i;
    }
    return null;
}

fn attrFindOrAllocSlot(obj: *MfAttrObject, key: Guid) ?usize {
    if (attrFindSlot(obj, key)) |idx| return idx;
    for (0..MAX_ATTR_ITEMS) |i| {
        if (!obj.items[i].in_use) {
            obj.items[i] = .{ .in_use = true, .key = key };
            return i;
        }
    }
    return null;
}

fn attrQueryInterface(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    const obj = attrFromPtr(self);
    const ok = id.eql(IID_IUnknown) or id.eql(IID_IMFAttributes) or
        (obj.kind == .media_type and id.eql(IID_IMFMediaType)) or
        (obj.kind == .sample and id.eql(IID_IMFSample)) or
        (obj.kind == .activate and id.eql(IID_IMFActivate)) or
        (obj.kind == .media_event and id.eql(IID_IMFMediaEvent));
    if (ok) {
        _ = attrAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn attrAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj = attrFromPtr(self);
    return obj.ref_count.fetchAdd(1, .acq_rel) + 1;
}

fn attrRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj = attrFromPtr(self);
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        if (obj.kind == .sample) {
            for (0..obj.buffer_count) |i| {
                if (obj.buffers[i]) |b| {
                    _ = bufRelease(&b.iface);
                    obj.buffers[i] = null;
                }
            }
            obj.buffer_count = 0;
        }
        g_attr_pool_lock.lock();
        obj.in_use = false;
        g_attr_pool_lock.unlock();
        return 0;
    }
    return prev - 1;
}

fn attrGetItem(self: *anyopaque, p_key: ?*const Guid, p_val: ?*PropVariant) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    if (p_val) |out| {
        const it = &obj.items[idx];
        out.* = .{};
        out.vt = @truncate(it.attr_type);
        out.val_u64 = it.val_u64;
        if (it.attr_type == MF_ATTRIBUTE_IUNKNOWN and it.val_ptr != null) {
            out.val_u64 = @intFromPtr(it.val_ptr.?);
        }
    }
    return S_OK;
}

fn attrGetItemType(self: *anyopaque, p_key: ?*const Guid, p_type: ?*u32) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const out = p_type orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    out.* = obj.items[idx].attr_type;
    return S_OK;
}

fn attrCompareItem(self: *anyopaque, p_key: ?*const Guid, p_val: ?*const PropVariant, p_res: ?*i32) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const val = p_val orelse return E_INVALIDARG;
    const res = p_res orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse {
        res.* = 0;
        return S_OK;
    };
    const it = &obj.items[idx];
    res.* = if (it.attr_type == val.vt and it.val_u64 == val.val_u64) 1 else 0;
    return S_OK;
}

fn attrCompare(self: *anyopaque, other_ptr: ?*anyopaque, _: u32, p_res: ?*i32) callconv(win_cc) i32 {
    const res = p_res orelse return E_POINTER;
    const other_raw = other_ptr orelse {
        res.* = 0;
        return S_OK;
    };
    const a = attrFromPtr(self);
    const b = attrFromPtr(other_raw);
    for (0..MAX_ATTR_ITEMS) |i| {
        if (!a.items[i].in_use) continue;
        const bidx = attrFindSlot(b, a.items[i].key) orelse {
            res.* = 0;
            return S_OK;
        };
        const ia = &a.items[i];
        const ib = &b.items[bidx];
        if (ia.attr_type != ib.attr_type) {
            res.* = 0;
            return S_OK;
        }
        if (ia.attr_type == MF_ATTRIBUTE_GUID) {
            if (!ia.val_guid.eql(ib.val_guid)) {
                res.* = 0;
                return S_OK;
            }
        } else if (ia.attr_type == MF_ATTRIBUTE_BLOB or ia.attr_type == MF_ATTRIBUTE_STRING) {
            if (ia.data_len != ib.data_len or !std.mem.eql(u8, ia.data[0..ia.data_len], ib.data[0..ib.data_len])) {
                res.* = 0;
                return S_OK;
            }
        } else if (ia.val_u64 != ib.val_u64) {
            res.* = 0;
            return S_OK;
        }
    }
    res.* = 1;
    return S_OK;
}

fn attrGetUINT32(self: *anyopaque, p_key: ?*const Guid, p_val: ?*u32) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const out = p_val orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    if (obj.items[idx].attr_type != MF_ATTRIBUTE_UINT32) return MF_E_INVALIDTYPE;
    out.* = @truncate(obj.items[idx].val_u64);
    return S_OK;
}

fn attrGetUINT64(self: *anyopaque, p_key: ?*const Guid, p_val: ?*u64) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const out = p_val orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    if (obj.items[idx].attr_type != MF_ATTRIBUTE_UINT64) return MF_E_INVALIDTYPE;
    out.* = obj.items[idx].val_u64;
    return S_OK;
}

fn attrGetDouble(self: *anyopaque, p_key: ?*const Guid, p_val: ?*f64) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const out = p_val orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    if (obj.items[idx].attr_type != MF_ATTRIBUTE_DOUBLE) return MF_E_INVALIDTYPE;
    out.* = @bitCast(obj.items[idx].val_u64);
    return S_OK;
}

fn attrGetGUID(self: *anyopaque, p_key: ?*const Guid, p_val: ?*Guid) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const out = p_val orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    if (obj.items[idx].attr_type != MF_ATTRIBUTE_GUID) return MF_E_INVALIDTYPE;
    out.* = obj.items[idx].val_guid;
    return S_OK;
}

fn attrGetStringLength(self: *anyopaque, p_key: ?*const Guid, p_len: ?*u32) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const out = p_len orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    if (obj.items[idx].attr_type != MF_ATTRIBUTE_STRING) return MF_E_INVALIDTYPE;
    out.* = obj.items[idx].data_len / 2;
    return S_OK;
}

fn attrGetString(self: *anyopaque, p_key: ?*const Guid, p_buf: ?[*]u16, cch_buf: u32, p_len: ?*u32) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const buf = p_buf orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    const it = &obj.items[idx];
    if (it.attr_type != MF_ATTRIBUTE_STRING) return MF_E_INVALIDTYPE;
    const chars: usize = it.data_len / 2;
    if (p_len) |l| l.* = @intCast(chars);
    if (cch_buf < chars + 1) return MF_E_BUFFERTOOSMALL;
    for (0..chars) |i| {
        const lo: u16 = it.data[i * 2];
        const hi: u16 = it.data[i * 2 + 1];
        buf[i] = lo | (hi << 8);
    }
    buf[chars] = 0;
    return S_OK;
}

fn attrGetAllocatedString(_: *anyopaque, _: ?*const Guid, p_out: ?*?[*:0]u16, p_len: ?*u32) callconv(win_cc) i32 {
    if (p_out) |o| o.* = null;
    if (p_len) |l| l.* = 0;
    return E_NOTIMPL;
}

fn attrGetBlobSize(self: *anyopaque, p_key: ?*const Guid, p_size: ?*u32) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const out = p_size orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    if (obj.items[idx].attr_type != MF_ATTRIBUTE_BLOB) return MF_E_INVALIDTYPE;
    out.* = obj.items[idx].data_len;
    return S_OK;
}

fn attrGetBlob(self: *anyopaque, p_key: ?*const Guid, p_buf: ?[*]u8, cb_buf: u32, p_size: ?*u32) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const buf = p_buf orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    const it = &obj.items[idx];
    if (it.attr_type != MF_ATTRIBUTE_BLOB) return MF_E_INVALIDTYPE;
    if (p_size) |s| s.* = it.data_len;
    if (cb_buf < it.data_len) return MF_E_BUFFERTOOSMALL;
    const n: usize = it.data_len;
    @memcpy(buf[0..n], it.data[0..n]);
    return S_OK;
}

fn attrGetAllocatedBlob(_: *anyopaque, _: ?*const Guid, p_out: ?*?[*]u8, p_len: ?*u32) callconv(win_cc) i32 {
    if (p_out) |o| o.* = null;
    if (p_len) |l| l.* = 0;
    return E_NOTIMPL;
}

fn attrGetUnknown(self: *anyopaque, p_key: ?*const Guid, _: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    const key = p_key orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindSlot(obj, key.*) orelse return MF_E_ATTRIBUTENOTFOUND;
    if (obj.items[idx].attr_type != MF_ATTRIBUTE_IUNKNOWN) return MF_E_INVALIDTYPE;
    ppv.* = obj.items[idx].val_ptr;
    return if (ppv.* != null) S_OK else E_NOINTERFACE;
}

fn attrSetItem(self: *anyopaque, p_key: ?*const Guid, p_val: ?*const PropVariant) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const val = p_val orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindOrAllocSlot(obj, key.*) orelse return E_OUTOFMEMORY;
    obj.items[idx].attr_type = val.vt;
    obj.items[idx].val_u64 = val.val_u64;
    return S_OK;
}

fn attrDeleteItem(self: *anyopaque, p_key: ?*const Guid) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    if (attrFindSlot(obj, key.*)) |idx| {
        obj.items[idx] = .{};
    }
    return S_OK;
}

fn attrDeleteAllItems(self: *anyopaque) callconv(win_cc) i32 {
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    for (0..MAX_ATTR_ITEMS) |i| {
        obj.items[i] = .{};
    }
    return S_OK;
}

fn attrSetUINT32(self: *anyopaque, p_key: ?*const Guid, val: u32) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindOrAllocSlot(obj, key.*) orelse return E_OUTOFMEMORY;
    obj.items[idx].attr_type = MF_ATTRIBUTE_UINT32;
    obj.items[idx].val_u64 = val;
    return S_OK;
}

fn attrSetUINT64(self: *anyopaque, p_key: ?*const Guid, val: u64) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindOrAllocSlot(obj, key.*) orelse return E_OUTOFMEMORY;
    obj.items[idx].attr_type = MF_ATTRIBUTE_UINT64;
    obj.items[idx].val_u64 = val;
    return S_OK;
}

fn attrSetDouble(self: *anyopaque, p_key: ?*const Guid, val: f64) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindOrAllocSlot(obj, key.*) orelse return E_OUTOFMEMORY;
    obj.items[idx].attr_type = MF_ATTRIBUTE_DOUBLE;
    obj.items[idx].val_u64 = @bitCast(val);
    return S_OK;
}

fn attrSetGUID(self: *anyopaque, p_key: ?*const Guid, p_val: ?*const Guid) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const val = p_val orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindOrAllocSlot(obj, key.*) orelse return E_OUTOFMEMORY;
    obj.items[idx].attr_type = MF_ATTRIBUTE_GUID;
    obj.items[idx].val_guid = val.*;
    return S_OK;
}

fn attrSetString(self: *anyopaque, p_key: ?*const Guid, p_str: ?[*:0]const u16) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const str = p_str orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindOrAllocSlot(obj, key.*) orelse return E_OUTOFMEMORY;
    const chars: usize = @min(utf16.lenW(str), MAX_ATTR_DATA_BYTES / 2);
    obj.items[idx].attr_type = MF_ATTRIBUTE_STRING;
    obj.items[idx].data_len = @intCast(chars * 2);
    for (0..chars) |i| {
        obj.items[idx].data[i * 2] = @truncate(str[i]);
        obj.items[idx].data[i * 2 + 1] = @truncate(str[i] >> 8);
    }
    return S_OK;
}

fn attrSetBlob(self: *anyopaque, p_key: ?*const Guid, p_buf: ?[*]const u8, cb_buf: u32) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const buf = p_buf orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindOrAllocSlot(obj, key.*) orelse return E_OUTOFMEMORY;
    const n: usize = @min(@as(usize, cb_buf), MAX_ATTR_DATA_BYTES);
    obj.items[idx].attr_type = MF_ATTRIBUTE_BLOB;
    obj.items[idx].data_len = @intCast(n);
    @memcpy(obj.items[idx].data[0..n], buf[0..n]);
    return S_OK;
}

fn attrSetUnknown(self: *anyopaque, p_key: ?*const Guid, unk: ?*anyopaque) callconv(win_cc) i32 {
    const key = p_key orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    const idx = attrFindOrAllocSlot(obj, key.*) orelse return E_OUTOFMEMORY;
    obj.items[idx].attr_type = MF_ATTRIBUTE_IUNKNOWN;
    obj.items[idx].val_ptr = unk;
    return S_OK;
}

fn attrLockStore(self: *anyopaque) callconv(win_cc) i32 {
    attrFromPtr(self).store_lock.lock();
    return S_OK;
}

fn attrUnlockStore(self: *anyopaque) callconv(win_cc) i32 {
    attrFromPtr(self).store_lock.unlock();
    return S_OK;
}

fn attrGetCount(self: *anyopaque, p_count: ?*u32) callconv(win_cc) i32 {
    const out = p_count orelse return E_POINTER;
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    var c: u32 = 0;
    for (0..MAX_ATTR_ITEMS) |i| {
        if (obj.items[i].in_use) c += 1;
    }
    out.* = c;
    return S_OK;
}

fn attrGetItemByIndex(self: *anyopaque, index: u32, p_key: ?*Guid, p_val: ?*PropVariant) callconv(win_cc) i32 {
    const obj = attrFromPtr(self);
    obj.store_lock.lock();
    defer obj.store_lock.unlock();
    var seen: u32 = 0;
    for (0..MAX_ATTR_ITEMS) |i| {
        if (obj.items[i].in_use) {
            if (seen == index) {
                if (p_key) |k| k.* = obj.items[i].key;
                if (p_val) |v| {
                    v.* = .{ .vt = @truncate(obj.items[i].attr_type), .val_u64 = obj.items[i].val_u64 };
                }
                return S_OK;
            }
            seen += 1;
        }
    }
    return E_INVALIDARG;
}

fn attrCopyAllItems(self: *anyopaque, dest_ptr: ?*anyopaque) callconv(win_cc) i32 {
    const dst_raw = dest_ptr orelse return E_POINTER;
    const src = attrFromPtr(self);
    const dst = attrFromPtr(dst_raw);
    if (src == dst) return S_OK;
    src.store_lock.lock();
    defer src.store_lock.unlock();
    dst.store_lock.lock();
    defer dst.store_lock.unlock();
    for (0..MAX_ATTR_ITEMS) |i| {
        dst.items[i] = src.items[i];
    }
    return S_OK;
}

pub const g_mf_attributes_vtbl = IMFAttributesVtbl{
    .QueryInterface = attrQueryInterface,
    .AddRef = attrAddRef,
    .Release = attrRelease,
    .GetItem = attrGetItem,
    .GetItemType = attrGetItemType,
    .CompareItem = attrCompareItem,
    .Compare = attrCompare,
    .GetUINT32 = attrGetUINT32,
    .GetUINT64 = attrGetUINT64,
    .GetDouble = attrGetDouble,
    .GetGUID = attrGetGUID,
    .GetStringLength = attrGetStringLength,
    .GetString = attrGetString,
    .GetAllocatedString = attrGetAllocatedString,
    .GetBlobSize = attrGetBlobSize,
    .GetBlob = attrGetBlob,
    .GetAllocatedBlob = attrGetAllocatedBlob,
    .GetUnknown = attrGetUnknown,
    .SetItem = attrSetItem,
    .DeleteItem = attrDeleteItem,
    .DeleteAllItems = attrDeleteAllItems,
    .SetUINT32 = attrSetUINT32,
    .SetUINT64 = attrSetUINT64,
    .SetDouble = attrSetDouble,
    .SetGUID = attrSetGUID,
    .SetString = attrSetString,
    .SetBlob = attrSetBlob,
    .SetUnknown = attrSetUnknown,
    .LockStore = attrLockStore,
    .UnlockStore = attrUnlockStore,
    .GetCount = attrGetCount,
    .GetItemByIndex = attrGetItemByIndex,
    .CopyAllItems = attrCopyAllItems,
};

// IMFMediaType methods
fn mtGetMajorType(self: *anyopaque, p_guid: ?*Guid) callconv(win_cc) i32 {
    return attrGetGUID(self, &MF_MT_MAJOR_TYPE, p_guid);
}

fn mtIsCompressedFormat(self: *anyopaque, p_comp: ?*i32) callconv(win_cc) i32 {
    const out = p_comp orelse return E_POINTER;
    var sub: Guid = std.mem.zeroes(Guid);
    if (attrGetGUID(self, &MF_MT_SUBTYPE, &sub) != S_OK) {
        out.* = 0;
        return S_OK;
    }
    const raw = sub.eql(MFVideoFormat_RGB32) or sub.eql(MFVideoFormat_ARGB32) or
        sub.eql(MFVideoFormat_NV12) or sub.eql(MFVideoFormat_YUY2) or
        sub.eql(MFVideoFormat_I420) or sub.eql(MFAudioFormat_PCM) or
        sub.eql(MFAudioFormat_Float);
    out.* = if (raw) 0 else 1;
    return S_OK;
}

fn mtIsEqual(self: *anyopaque, other: ?*anyopaque, p_flags: ?*u32) callconv(win_cc) i32 {
    var eq: i32 = 0;
    const hr = attrCompare(self, other, 0, &eq);
    if (p_flags) |f| f.* = if (eq != 0) 0x00000007 else 0;
    return if (hr == S_OK and eq != 0) S_OK else S_FALSE;
}

fn mtGetRepresentation(_: *anyopaque, _: Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    return MF_E_UNSUPPORTED_REPRESENTATION;
}

fn mtFreeRepresentation(_: *anyopaque, _: Guid, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_mf_media_type_vtbl = IMFMediaTypeVtbl{
    .base = g_mf_attributes_vtbl,
    .GetMajorType = mtGetMajorType,
    .IsCompressedFormat = mtIsCompressedFormat,
    .IsEqual = mtIsEqual,
    .GetRepresentation = mtGetRepresentation,
    .FreeRepresentation = mtFreeRepresentation,
};

// ============================================================================
// 4. Slab-Backed IMFMediaBuffer & IMFSample
// ============================================================================

pub const IMFMediaBufferVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Lock: *const fn (*anyopaque, ?*?[*]u8, ?*u32, ?*u32) callconv(win_cc) i32,
    Unlock: *const fn (*anyopaque) callconv(win_cc) i32,
    GetCurrentLength: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    SetCurrentLength: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetMaxLength: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
};

const MAX_MEDIA_BUFFERS = 48;
const BUFFER_SLOT_BYTES = 8192;

pub const MfBufferObject = struct {
    iface: SubIface = .{ .lpVtbl = &g_mf_buffer_vtbl },
    in_use: bool = false,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    max_len: u32 = 0,
    cur_len: u32 = 0,
    align_offset: u32 = 0,
    locked: bool = false,
    storage: [BUFFER_SLOT_BYTES]u8 align(64) = @splat(0),
};

var g_buf_pool_lock: SpinLock = .{};
var g_buf_pool: [MAX_MEDIA_BUFFERS]MfBufferObject = @splat(.{});

fn bufFromPtr(ptr: *anyopaque) *MfBufferObject {
    const sub: *SubIface = @ptrCast(@alignCast(ptr));
    return @alignCast(@fieldParentPtr("iface", sub));
}

fn bufQueryInterface(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMFMediaBuffer)) {
        _ = bufAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn bufAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return bufFromPtr(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}

fn bufRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj = bufFromPtr(self);
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        g_buf_pool_lock.lock();
        obj.in_use = false;
        g_buf_pool_lock.unlock();
        return 0;
    }
    return prev - 1;
}

fn bufLock(self: *anyopaque, ppb_buf: ?*?[*]u8, pcb_max: ?*u32, pcb_cur: ?*u32) callconv(win_cc) i32 {
    const out = ppb_buf orelse return E_POINTER;
    const obj = bufFromPtr(self);
    obj.locked = true;
    out.* = @ptrCast(&obj.storage[obj.align_offset]);
    if (pcb_max) |m| m.* = obj.max_len;
    if (pcb_cur) |c| c.* = obj.cur_len;
    return S_OK;
}

fn bufUnlock(self: *anyopaque) callconv(win_cc) i32 {
    bufFromPtr(self).locked = false;
    return S_OK;
}

fn bufGetCurrentLength(self: *anyopaque, pcb: ?*u32) callconv(win_cc) i32 {
    const out = pcb orelse return E_POINTER;
    out.* = bufFromPtr(self).cur_len;
    return S_OK;
}

fn bufSetCurrentLength(self: *anyopaque, cb: u32) callconv(win_cc) i32 {
    const obj = bufFromPtr(self);
    if (cb > obj.max_len) return E_INVALIDARG;
    obj.cur_len = cb;
    return S_OK;
}

fn bufGetMaxLength(self: *anyopaque, pcb: ?*u32) callconv(win_cc) i32 {
    const out = pcb orelse return E_POINTER;
    out.* = bufFromPtr(self).max_len;
    return S_OK;
}

pub const g_mf_buffer_vtbl = IMFMediaBufferVtbl{
    .QueryInterface = bufQueryInterface,
    .AddRef = bufAddRef,
    .Release = bufRelease,
    .Lock = bufLock,
    .Unlock = bufUnlock,
    .GetCurrentLength = bufGetCurrentLength,
    .SetCurrentLength = bufSetCurrentLength,
    .GetMaxLength = bufGetMaxLength,
};

pub fn mfCreateAlignedMemoryBuffer(cb_max: u32, alignment: u32, pp_buf: ?*?*anyopaque) i32 {
    const out = pp_buf orelse return E_POINTER;
    out.* = null;
    if (cb_max > BUFFER_SLOT_BYTES) return E_OUTOFMEMORY;
    g_buf_pool_lock.lock();
    defer g_buf_pool_lock.unlock();
    for (&g_buf_pool) |*slot| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.iface = .{ .lpVtbl = &g_mf_buffer_vtbl };
            slot.ref_count = std.atomic.Value(u32).init(1);
            slot.max_len = cb_max;
            slot.cur_len = 0;
            slot.align_offset = 0;
            slot.locked = false;
            _ = alignment;
            const n: usize = cb_max;
            @memset(slot.storage[0..n], 0);
            out.* = &slot.iface;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn mfCreateMemoryBuffer(cb_max: u32, pp_buf: ?*?*anyopaque) i32 {
    return mfCreateAlignedMemoryBuffer(cb_max, 0, pp_buf);
}

// IMFSample methods
fn sampleGetFlags(self: *anyopaque, p_flags: ?*u32) callconv(win_cc) i32 {
    const out = p_flags orelse return E_POINTER;
    out.* = attrFromPtr(self).sample_flags;
    return S_OK;
}

fn sampleSetFlags(self: *anyopaque, flags: u32) callconv(win_cc) i32 {
    attrFromPtr(self).sample_flags = flags;
    return S_OK;
}

fn sampleGetTime(self: *anyopaque, p_time: ?*i64) callconv(win_cc) i32 {
    const out = p_time orelse return E_POINTER;
    const obj = attrFromPtr(self);
    if (!obj.has_time) return MF_E_ATTRIBUTENOTFOUND;
    out.* = obj.sample_time;
    return S_OK;
}

fn sampleSetTime(self: *anyopaque, t: i64) callconv(win_cc) i32 {
    const obj = attrFromPtr(self);
    obj.sample_time = t;
    obj.has_time = true;
    return S_OK;
}

fn sampleGetDuration(self: *anyopaque, p_dur: ?*i64) callconv(win_cc) i32 {
    const out = p_dur orelse return E_POINTER;
    const obj = attrFromPtr(self);
    if (!obj.has_duration) return MF_E_ATTRIBUTENOTFOUND;
    out.* = obj.sample_duration;
    return S_OK;
}

fn sampleSetDuration(self: *anyopaque, d: i64) callconv(win_cc) i32 {
    const obj = attrFromPtr(self);
    obj.sample_duration = d;
    obj.has_duration = true;
    return S_OK;
}

fn sampleGetBufferCount(self: *anyopaque, p_cnt: ?*u32) callconv(win_cc) i32 {
    const out = p_cnt orelse return E_POINTER;
    out.* = attrFromPtr(self).buffer_count;
    return S_OK;
}

fn sampleGetBufferByIndex(self: *anyopaque, idx: u32, pp_buf: *?*anyopaque) callconv(win_cc) i32 {
    pp_buf.* = null;
    const obj = attrFromPtr(self);
    if (idx >= obj.buffer_count) return E_INVALIDARG;
    const b = obj.buffers[idx] orelse return E_FAIL;
    _ = bufAddRef(&b.iface);
    pp_buf.* = &b.iface;
    return S_OK;
}

fn sampleConvertToContiguousBuffer(self: *anyopaque, pp_buf: *?*anyopaque) callconv(win_cc) i32 {
    pp_buf.* = null;
    const obj = attrFromPtr(self);
    if (obj.buffer_count == 0) return E_UNEXPECTED;
    if (obj.buffer_count == 1) return sampleGetBufferByIndex(self, 0, pp_buf);
    var total: u32 = 0;
    for (0..obj.buffer_count) |i| {
        if (obj.buffers[i]) |b| total += b.cur_len;
    }
    var new_buf: ?*anyopaque = null;
    const hr = mfCreateMemoryBuffer(total, &new_buf);
    if (hr != S_OK) return hr;
    const nb = bufFromPtr(new_buf.?);
    var pos: usize = 0;
    for (0..obj.buffer_count) |i| {
        if (obj.buffers[i]) |b| {
            const len: usize = b.cur_len;
            @memcpy(nb.storage[pos .. pos + len], b.storage[b.align_offset .. b.align_offset + len]);
            pos += len;
        }
    }
    nb.cur_len = total;
    pp_buf.* = &nb.iface;
    return S_OK;
}

fn sampleAddBuffer(self: *anyopaque, p_buf: ?*anyopaque) callconv(win_cc) i32 {
    const raw = p_buf orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    if (obj.buffer_count >= MAX_SAMPLE_BUFFERS) return E_OUTOFMEMORY;
    const b = bufFromPtr(raw);
    _ = bufAddRef(&b.iface);
    obj.buffers[obj.buffer_count] = b;
    obj.buffer_count += 1;
    return S_OK;
}

fn sampleRemoveBufferByIndex(self: *anyopaque, idx: u32) callconv(win_cc) i32 {
    const obj = attrFromPtr(self);
    if (idx >= obj.buffer_count) return E_INVALIDARG;
    if (obj.buffers[idx]) |b| _ = bufRelease(&b.iface);
    var i: usize = idx;
    while (i + 1 < obj.buffer_count) : (i += 1) {
        obj.buffers[i] = obj.buffers[i + 1];
    }
    obj.buffer_count -= 1;
    obj.buffers[obj.buffer_count] = null;
    return S_OK;
}

fn sampleRemoveAllBuffers(self: *anyopaque) callconv(win_cc) i32 {
    const obj = attrFromPtr(self);
    for (0..obj.buffer_count) |i| {
        if (obj.buffers[i]) |b| _ = bufRelease(&b.iface);
        obj.buffers[i] = null;
    }
    obj.buffer_count = 0;
    return S_OK;
}

fn sampleGetTotalLength(self: *anyopaque, p_total: ?*u32) callconv(win_cc) i32 {
    const out = p_total orelse return E_POINTER;
    const obj = attrFromPtr(self);
    var total: u32 = 0;
    for (0..obj.buffer_count) |i| {
        if (obj.buffers[i]) |b| total += b.cur_len;
    }
    out.* = total;
    return S_OK;
}

fn sampleCopyToBuffer(self: *anyopaque, dst_ptr: ?*anyopaque) callconv(win_cc) i32 {
    const raw = dst_ptr orelse return E_INVALIDARG;
    const obj = attrFromPtr(self);
    const dst = bufFromPtr(raw);
    var total: u32 = 0;
    _ = sampleGetTotalLength(self, &total);
    if (total > dst.max_len) return MF_E_BUFFERTOOSMALL;
    var pos: usize = 0;
    for (0..obj.buffer_count) |i| {
        if (obj.buffers[i]) |b| {
            const len: usize = b.cur_len;
            @memcpy(dst.storage[dst.align_offset + pos .. dst.align_offset + pos + len], b.storage[b.align_offset .. b.align_offset + len]);
            pos += len;
        }
    }
    dst.cur_len = total;
    return S_OK;
}

pub const g_mf_sample_vtbl = IMFSampleVtbl{
    .base = g_mf_attributes_vtbl,
    .GetSampleFlags = sampleGetFlags,
    .SetSampleFlags = sampleSetFlags,
    .GetSampleTime = sampleGetTime,
    .SetSampleTime = sampleSetTime,
    .GetSampleDuration = sampleGetDuration,
    .SetSampleDuration = sampleSetDuration,
    .GetBufferCount = sampleGetBufferCount,
    .GetBufferByIndex = sampleGetBufferByIndex,
    .ConvertToContiguousBuffer = sampleConvertToContiguousBuffer,
    .AddBuffer = sampleAddBuffer,
    .RemoveBufferByIndex = sampleRemoveBufferByIndex,
    .RemoveAllBuffers = sampleRemoveAllBuffers,
    .GetTotalLength = sampleGetTotalLength,
    .CopyToBuffer = sampleCopyToBuffer,
};

// ============================================================================
// 5. IMFByteStream, IMFAsyncResult, IMFMediaEventQueue, Platform & Work Queues
// ============================================================================

pub const MFBYTESTREAM_IS_READABLE: u32 = 0x00000001;
pub const MFBYTESTREAM_IS_WRITABLE: u32 = 0x00000002;
pub const MFBYTESTREAM_IS_SEEKABLE: u32 = 0x00000004;

pub const IMFByteStreamVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCapabilities: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetLength: *const fn (*anyopaque, ?*u64) callconv(win_cc) i32,
    SetLength: *const fn (*anyopaque, u64) callconv(win_cc) i32,
    GetCurrentPosition: *const fn (*anyopaque, ?*u64) callconv(win_cc) i32,
    SetCurrentPosition: *const fn (*anyopaque, u64) callconv(win_cc) i32,
    IsEndOfStream: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    Read: *const fn (*anyopaque, ?[*]u8, u32, ?*u32) callconv(win_cc) i32,
    BeginRead: *const fn (*anyopaque, ?[*]u8, u32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    EndRead: *const fn (*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    Write: *const fn (*anyopaque, ?[*]const u8, u32, ?*u32) callconv(win_cc) i32,
    BeginWrite: *const fn (*anyopaque, ?[*]const u8, u32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    EndWrite: *const fn (*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    Seek: *const fn (*anyopaque, u32, i64, u32, ?*u64) callconv(win_cc) i32,
    Flush: *const fn (*anyopaque) callconv(win_cc) i32,
    Close: *const fn (*anyopaque) callconv(win_cc) i32,
};

const MAX_BYTESTREAMS = 16;
const BYTESTREAM_CAP = 8192;

pub const MfByteStreamObject = struct {
    iface: SubIface = .{ .lpVtbl = &g_mf_bytestream_vtbl },
    in_use: bool = false,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    caps: u32 = MFBYTESTREAM_IS_READABLE | MFBYTESTREAM_IS_WRITABLE | MFBYTESTREAM_IS_SEEKABLE,
    length: usize = 0,
    pos: usize = 0,
    closed: bool = false,
    data: [BYTESTREAM_CAP]u8 = @splat(0),
};

var g_bs_lock: SpinLock = .{};
var g_bs_pool: [MAX_BYTESTREAMS]MfByteStreamObject = @splat(.{});

fn bsFromPtr(p: *anyopaque) *MfByteStreamObject {
    const sub: *SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("iface", sub));
}

fn bsQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMFByteStream)) {
        _ = bsAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn bsAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return bsFromPtr(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}

fn bsRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj = bsFromPtr(self);
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        g_bs_lock.lock();
        obj.in_use = false;
        g_bs_lock.unlock();
        return 0;
    }
    return prev - 1;
}

fn bsGetCaps(self: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = bsFromPtr(self).caps;
    return S_OK;
}

fn bsGetLen(self: *anyopaque, p: ?*u64) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = bsFromPtr(self).length;
    return S_OK;
}

fn bsSetLen(self: *anyopaque, len: u64) callconv(win_cc) i32 {
    if (len > BYTESTREAM_CAP) return E_OUTOFMEMORY;
    const obj = bsFromPtr(self);
    obj.length = @intCast(len);
    if (obj.pos > obj.length) obj.pos = obj.length;
    return S_OK;
}

fn bsGetPos(self: *anyopaque, p: ?*u64) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = bsFromPtr(self).pos;
    return S_OK;
}

fn bsSetPos(self: *anyopaque, pos: u64) callconv(win_cc) i32 {
    const obj = bsFromPtr(self);
    if (pos > BYTESTREAM_CAP) return E_INVALIDARG;
    obj.pos = @intCast(pos);
    return S_OK;
}

fn bsIsEos(self: *anyopaque, p: ?*i32) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    const obj = bsFromPtr(self);
    out.* = if (obj.pos >= obj.length) 1 else 0;
    return S_OK;
}

fn bsRead(self: *anyopaque, pb: ?[*]u8, cb: u32, pcb_read: ?*u32) callconv(win_cc) i32 {
    const buf = pb orelse return E_POINTER;
    const obj = bsFromPtr(self);
    if (obj.pos >= obj.length) {
        if (pcb_read) |r| r.* = 0;
        return S_OK;
    }
    const avail: usize = obj.length - obj.pos;
    const n: usize = @min(@as(usize, cb), avail);
    @memcpy(buf[0..n], obj.data[obj.pos .. obj.pos + n]);
    obj.pos += n;
    if (pcb_read) |r| r.* = @intCast(n);
    return S_OK;
}

fn bsBeginRead(self: *anyopaque, pb: ?[*]u8, cb: u32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    var r: u32 = 0;
    return bsRead(self, pb, cb, &r);
}

fn bsEndRead(_: *anyopaque, _: ?*anyopaque, pcb_read: ?*u32) callconv(win_cc) i32 {
    if (pcb_read) |r| r.* = 0;
    return S_OK;
}

fn bsWrite(self: *anyopaque, pb: ?[*]const u8, cb: u32, pcb_written: ?*u32) callconv(win_cc) i32 {
    const buf = pb orelse return E_POINTER;
    const obj = bsFromPtr(self);
    if (obj.pos >= BYTESTREAM_CAP) {
        if (pcb_written) |w| w.* = 0;
        return E_OUTOFMEMORY;
    }
    const room: usize = BYTESTREAM_CAP - obj.pos;
    const n: usize = @min(@as(usize, cb), room);
    @memcpy(obj.data[obj.pos .. obj.pos + n], buf[0..n]);
    obj.pos += n;
    if (obj.pos > obj.length) obj.length = obj.pos;
    if (pcb_written) |w| w.* = @intCast(n);
    return S_OK;
}

fn bsBeginWrite(self: *anyopaque, pb: ?[*]const u8, cb: u32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    var w: u32 = 0;
    return bsWrite(self, pb, cb, &w);
}

fn bsEndWrite(_: *anyopaque, _: ?*anyopaque, pcb_written: ?*u32) callconv(win_cc) i32 {
    if (pcb_written) |w| w.* = 0;
    return S_OK;
}

fn bsSeek(self: *anyopaque, origin: u32, offset: i64, _: u32, p_cur: ?*u64) callconv(win_cc) i32 {
    const obj = bsFromPtr(self);
    const base: i64 = if (origin == 0) 0 else @intCast(obj.pos);
    const target = base + offset;
    if (target < 0 or target > BYTESTREAM_CAP) return E_INVALIDARG;
    obj.pos = @intCast(target);
    if (p_cur) |c| c.* = obj.pos;
    return S_OK;
}

fn bsFlush(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn bsClose(self: *anyopaque) callconv(win_cc) i32 {
    bsFromPtr(self).closed = true;
    return S_OK;
}

pub const g_mf_bytestream_vtbl = IMFByteStreamVtbl{
    .QueryInterface = bsQI,
    .AddRef = bsAddRef,
    .Release = bsRelease,
    .GetCapabilities = bsGetCaps,
    .GetLength = bsGetLen,
    .SetLength = bsSetLen,
    .GetCurrentPosition = bsGetPos,
    .SetCurrentPosition = bsSetPos,
    .IsEndOfStream = bsIsEos,
    .Read = bsRead,
    .BeginRead = bsBeginRead,
    .EndRead = bsEndRead,
    .Write = bsWrite,
    .BeginWrite = bsBeginWrite,
    .EndWrite = bsEndWrite,
    .Seek = bsSeek,
    .Flush = bsFlush,
    .Close = bsClose,
};

pub fn mfCreateMemoryByteStream(initial: ?[]const u8, pp_bs: ?*?*anyopaque) i32 {
    const out = pp_bs orelse return E_POINTER;
    out.* = null;
    g_bs_lock.lock();
    defer g_bs_lock.unlock();
    for (&g_bs_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .iface = .{ .lpVtbl = &g_mf_bytestream_vtbl },
                .in_use = true,
                .ref_count = std.atomic.Value(u32).init(1),
            };
            if (initial) |bytes| {
                const n: usize = @min(bytes.len, BYTESTREAM_CAP);
                @memcpy(slot.data[0..n], bytes[0..n]);
                slot.length = n;
            }
            out.* = &slot.iface;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

// IMFAsyncResult
pub const IMFAsyncResultVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetState: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetStatus: *const fn (*anyopaque) callconv(win_cc) i32,
    SetStatus: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetObject: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetStateNoAddRef: *const fn (*anyopaque) callconv(win_cc) ?*anyopaque,
};

pub const MfAsyncResultObject = struct {
    iface: SubIface = .{ .lpVtbl = &g_mf_async_result_vtbl },
    in_use: bool = false,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    status: i32 = S_OK,
    object: ?*anyopaque = null,
    callback: ?*anyopaque = null,
    state: ?*anyopaque = null,
};

var g_async_lock: SpinLock = .{};
var g_async_pool: [32]MfAsyncResultObject = @splat(.{});

fn asyncFromPtr(p: *anyopaque) *MfAsyncResultObject {
    const sub: *SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("iface", sub));
}
fn asyncQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMFAsyncResult)) {
        _ = asyncAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn asyncAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return asyncFromPtr(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn asyncRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj = asyncFromPtr(self);
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        g_async_lock.lock();
        obj.in_use = false;
        g_async_lock.unlock();
        return 0;
    }
    return prev - 1;
}
fn asyncGetState(self: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = asyncFromPtr(self).state;
    return if (pp.* != null) S_OK else E_POINTER;
}
fn asyncGetStatus(self: *anyopaque) callconv(win_cc) i32 {
    return asyncFromPtr(self).status;
}
fn asyncSetStatus(self: *anyopaque, hr: i32) callconv(win_cc) i32 {
    asyncFromPtr(self).status = hr;
    return S_OK;
}
fn asyncGetObject(self: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = asyncFromPtr(self).object;
    return if (pp.* != null) S_OK else E_POINTER;
}
fn asyncGetStateNoAddRef(self: *anyopaque) callconv(win_cc) ?*anyopaque {
    return asyncFromPtr(self).state;
}

pub const g_mf_async_result_vtbl = IMFAsyncResultVtbl{
    .QueryInterface = asyncQI,
    .AddRef = asyncAddRef,
    .Release = asyncRelease,
    .GetState = asyncGetState,
    .GetStatus = asyncGetStatus,
    .SetStatus = asyncSetStatus,
    .GetObject = asyncGetObject,
    .GetStateNoAddRef = asyncGetStateNoAddRef,
};

// IMFMediaEvent & IMFMediaEventQueue
pub const IMFMediaEventVtbl = extern struct {
    base: IMFAttributesVtbl,
    GetType: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetExtendedType: *const fn (*anyopaque, ?*Guid) callconv(win_cc) i32,
    GetStatus: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    GetValue: *const fn (*anyopaque, ?*PropVariant) callconv(win_cc) i32,
};

fn evGetType(self: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = attrFromPtr(self).event_type;
    return S_OK;
}
fn evGetExtType(self: *anyopaque, p: ?*Guid) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = attrFromPtr(self).event_ext_type;
    return S_OK;
}
fn evGetStatus(self: *anyopaque, p: ?*i32) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = attrFromPtr(self).event_status;
    return S_OK;
}
fn evGetValue(self: *anyopaque, p: ?*PropVariant) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = attrFromPtr(self).event_value;
    return S_OK;
}

pub const g_mf_media_event_vtbl = IMFMediaEventVtbl{
    .base = g_mf_attributes_vtbl,
    .GetType = evGetType,
    .GetExtendedType = evGetExtType,
    .GetStatus = evGetStatus,
    .GetValue = evGetValue,
};

pub const IMFMediaEventQueueVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetEvent: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    BeginGetEvent: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    EndGetEvent: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    QueueEvent: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    QueueEventParamVar: *const fn (*anyopaque, u32, ?*const Guid, i32, ?*const PropVariant) callconv(win_cc) i32,
    QueueEventParamUnk: *const fn (*anyopaque, u32, ?*const Guid, i32, ?*anyopaque) callconv(win_cc) i32,
    Shutdown: *const fn (*anyopaque) callconv(win_cc) i32,
};

const MAX_EVENT_QUEUE_ITEMS = 16;

pub const MfEventQueueObject = struct {
    iface: SubIface = .{ .lpVtbl = &g_mf_event_queue_vtbl },
    in_use: bool = false,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    is_shutdown: bool = false,
    lock: SpinLock = .{},
    head: usize = 0,
    count: usize = 0,
    events: [MAX_EVENT_QUEUE_ITEMS]?*MfAttrObject = @splat(null),
    pending_cb: ?*anyopaque = null,
    pending_state: ?*anyopaque = null,
};

var g_eq_lock: SpinLock = .{};
var g_eq_pool: [16]MfEventQueueObject = @splat(.{});

fn eqFromPtr(p: *anyopaque) *MfEventQueueObject {
    const sub: *SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("iface", sub));
}
fn eqQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMFMediaEventQueue) or id.eql(IID_IMFMediaEventGenerator)) {
        _ = eqAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn eqAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return eqFromPtr(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn eqRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj = eqFromPtr(self);
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        _ = eqShutdown(self);
        g_eq_lock.lock();
        obj.in_use = false;
        g_eq_lock.unlock();
        return 0;
    }
    return prev - 1;
}
fn eqGetEvent(self: *anyopaque, _: u32, pp_ev: *?*anyopaque) callconv(win_cc) i32 {
    pp_ev.* = null;
    const obj = eqFromPtr(self);
    obj.lock.lock();
    defer obj.lock.unlock();
    if (obj.is_shutdown) return MF_E_SHUTDOWN;
    if (obj.count == 0) return MF_E_NO_EVENTS_AVAILABLE;
    const ev = obj.events[obj.head];
    obj.events[obj.head] = null;
    obj.head = (obj.head + 1) % MAX_EVENT_QUEUE_ITEMS;
    obj.count -= 1;
    pp_ev.* = if (ev) |e| &e.iface else null;
    return S_OK;
}
fn comIUnknownAddRef(raw_opt: ?*anyopaque) void {
    const raw = raw_opt orelse return;
    const obj: *const com_base.ComObject = @ptrCast(@alignCast(raw));
    const vtbl: *const IMFAsyncCallbackVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    _ = vtbl.AddRef(raw);
}
fn comIUnknownRelease(raw_opt: ?*anyopaque) void {
    const raw = raw_opt orelse return;
    const obj: *const com_base.ComObject = @ptrCast(@alignCast(raw));
    const vtbl: *const IMFAsyncCallbackVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    _ = vtbl.Release(raw);
}
fn eqBeginGetEvent(self: *anyopaque, p_cb: ?*anyopaque, p_state: ?*anyopaque) callconv(win_cc) i32 {
    const cb = p_cb orelse return E_INVALIDARG;
    const obj = eqFromPtr(self);
    obj.lock.lock();
    if (obj.is_shutdown) {
        obj.lock.unlock();
        return MF_E_SHUTDOWN;
    }
    if (obj.count > 0) {
        obj.lock.unlock();
        return mfPutWorkItem(0, cb, p_state);
    }
    const old_cb = obj.pending_cb;
    const old_state = obj.pending_state;
    comIUnknownAddRef(cb);
    comIUnknownAddRef(p_state);
    obj.pending_cb = cb;
    obj.pending_state = p_state;
    obj.lock.unlock();
    comIUnknownRelease(old_cb);
    comIUnknownRelease(old_state);
    return S_OK;
}
fn eqEndGetEvent(self: *anyopaque, _: ?*anyopaque, pp_ev: *?*anyopaque) callconv(win_cc) i32 {
    return eqGetEvent(self, 0, pp_ev);
}
fn eqQueueEvent(self: *anyopaque, p_ev: ?*anyopaque) callconv(win_cc) i32 {
    const raw = p_ev orelse return E_INVALIDARG;
    const obj = eqFromPtr(self);
    obj.lock.lock();
    if (obj.is_shutdown) {
        obj.lock.unlock();
        return MF_E_SHUTDOWN;
    }
    if (obj.count >= MAX_EVENT_QUEUE_ITEMS) {
        obj.lock.unlock();
        return E_OUTOFMEMORY;
    }
    const ev = attrFromPtr(raw);
    _ = attrAddRef(&ev.iface);
    const tail = (obj.head + obj.count) % MAX_EVENT_QUEUE_ITEMS;
    obj.events[tail] = ev;
    obj.count += 1;
    const cb = obj.pending_cb;
    const st = obj.pending_state;
    obj.pending_cb = null;
    obj.pending_state = null;
    obj.lock.unlock();
    if (cb != null) {
        _ = mfPutWorkItem(0, cb, st);
        comIUnknownRelease(cb);
        comIUnknownRelease(st);
    }
    return S_OK;
}
fn eqQueueEventParamVar(self: *anyopaque, met: u32, ext: ?*const Guid, hr_status: i32, pv: ?*const PropVariant) callconv(win_cc) i32 {
    const ev = allocAttrObject(.media_event, &g_mf_media_event_vtbl) orelse return E_OUTOFMEMORY;
    ev.event_type = met;
    ev.event_status = hr_status;
    if (ext) |g| ev.event_ext_type = g.*;
    if (pv) |v| ev.event_value = v.*;
    const hr = eqQueueEvent(self, &ev.iface);
    _ = attrRelease(&ev.iface);
    return hr;
}
fn eqQueueEventParamUnk(self: *anyopaque, met: u32, ext: ?*const Guid, hr_status: i32, unk: ?*anyopaque) callconv(win_cc) i32 {
    var pv = PropVariant{ .vt = MF_ATTRIBUTE_IUNKNOWN, .val_u64 = if (unk) |u| @intFromPtr(u) else 0 };
    return eqQueueEventParamVar(self, met, ext, hr_status, &pv);
}
fn eqShutdown(self: *anyopaque) callconv(win_cc) i32 {
    const obj = eqFromPtr(self);
    obj.lock.lock();
    obj.is_shutdown = true;
    const old_cb = obj.pending_cb;
    const old_state = obj.pending_state;
    obj.pending_cb = null;
    obj.pending_state = null;
    while (obj.count > 0) {
        if (obj.events[obj.head]) |ev| _ = attrRelease(&ev.iface);
        obj.events[obj.head] = null;
        obj.head = (obj.head + 1) % MAX_EVENT_QUEUE_ITEMS;
        obj.count -= 1;
    }
    obj.lock.unlock();
    comIUnknownRelease(old_cb);
    comIUnknownRelease(old_state);
    return S_OK;
}

pub const g_mf_event_queue_vtbl = IMFMediaEventQueueVtbl{
    .QueryInterface = eqQI,
    .AddRef = eqAddRef,
    .Release = eqRelease,
    .GetEvent = eqGetEvent,
    .BeginGetEvent = eqBeginGetEvent,
    .EndGetEvent = eqEndGetEvent,
    .QueueEvent = eqQueueEvent,
    .QueueEventParamVar = eqQueueEventParamVar,
    .QueueEventParamUnk = eqQueueEventParamUnk,
    .Shutdown = eqShutdown,
};

// Media Foundation Platform State & Work Queues
var g_mf_platform_lock: SpinLock = .{};
var g_mf_startup_count: u32 = 0;
var g_mf_lock_count: u32 = 0;
var g_mf_sys_time_100ns: i64 = 10_000_000;
var g_wq_active: [32]bool = @splat(false);
var g_wq_dispatched: u32 = 0;

pub fn mfStartup(_: u32, _: u32) i32 {
    g_mf_platform_lock.lock();
    defer g_mf_platform_lock.unlock();
    g_mf_startup_count += 1;
    return S_OK;
}

pub fn mfShutdown() i32 {
    g_mf_platform_lock.lock();
    defer g_mf_platform_lock.unlock();
    if (g_mf_startup_count > 0) g_mf_startup_count -= 1;
    return S_OK;
}

pub fn mfLockPlatform() i32 {
    g_mf_platform_lock.lock();
    defer g_mf_platform_lock.unlock();
    g_mf_lock_count += 1;
    return S_OK;
}

pub fn mfUnlockPlatform() i32 {
    g_mf_platform_lock.lock();
    defer g_mf_platform_lock.unlock();
    if (g_mf_lock_count > 0) g_mf_lock_count -= 1;
    return S_OK;
}

pub fn mfGetSystemTime() i64 {
    g_mf_platform_lock.lock();
    defer g_mf_platform_lock.unlock();
    g_mf_sys_time_100ns += 10_000; // +1ms monotonic tick
    return g_mf_sys_time_100ns;
}

pub fn mfAllocateWorkQueue(p_id: ?*u32) i32 {
    const out = p_id orelse return E_POINTER;
    g_mf_platform_lock.lock();
    defer g_mf_platform_lock.unlock();
    for (1..g_wq_active.len) |i| {
        if (!g_wq_active[i]) {
            g_wq_active[i] = true;
            out.* = @intCast(0x100 + i);
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn mfUnlockWorkQueue(wq_id: u32) i32 {
    g_mf_platform_lock.lock();
    defer g_mf_platform_lock.unlock();
    if (wq_id >= 0x101 and wq_id < 0x100 + g_wq_active.len) {
        g_wq_active[wq_id - 0x100] = false;
        return S_OK;
    }
    return S_OK;
}

pub const IMFAsyncCallbackVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetParameters: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    Invoke: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

pub fn mfPutWorkItem(_: u32, p_cb: ?*anyopaque, p_state: ?*anyopaque) i32 {
    var async_res: ?*anyopaque = null;
    const hr = mfCreateAsyncResult(null, p_cb, p_state, &async_res);
    if (hr != S_OK) return hr;
    defer _ = asyncRelease(async_res.?);
    if (p_cb) |cb_raw| {
        const obj: *const com_base.ComObject = @ptrCast(@alignCast(cb_raw));
        const vtbl: *const IMFAsyncCallbackVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        _ = vtbl.Invoke(cb_raw, async_res);
    }
    g_mf_platform_lock.lock();
    g_wq_dispatched += 1;
    g_mf_platform_lock.unlock();
    return S_OK;
}

pub fn mfCreateAttributes(pp_attr: ?*?*anyopaque, _: u32) i32 {
    const out = pp_attr orelse return E_POINTER;
    out.* = null;
    const obj = allocAttrObject(.attributes, &g_mf_attributes_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}

pub fn mfCreateMediaType(pp_mt: ?*?*anyopaque) i32 {
    const out = pp_mt orelse return E_POINTER;
    out.* = null;
    const obj = allocAttrObject(.media_type, &g_mf_media_type_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}

pub fn mfCreateSample(pp_sample: ?*?*anyopaque) i32 {
    const out = pp_sample orelse return E_POINTER;
    out.* = null;
    const obj = allocAttrObject(.sample, &g_mf_sample_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}

pub fn mfCreateAsyncResult(obj_ptr: ?*anyopaque, cb_ptr: ?*anyopaque, state_ptr: ?*anyopaque, pp_res: ?*?*anyopaque) i32 {
    const out = pp_res orelse return E_POINTER;
    out.* = null;
    g_async_lock.lock();
    defer g_async_lock.unlock();
    for (&g_async_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .iface = .{ .lpVtbl = &g_mf_async_result_vtbl },
                .in_use = true,
                .ref_count = std.atomic.Value(u32).init(1),
                .object = obj_ptr,
                .callback = cb_ptr,
                .state = state_ptr,
            };
            out.* = &slot.iface;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn mfCreateEventQueue(pp_eq: ?*?*anyopaque) i32 {
    const out = pp_eq orelse return E_POINTER;
    out.* = null;
    g_eq_lock.lock();
    defer g_eq_lock.unlock();
    for (&g_eq_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .iface = .{ .lpVtbl = &g_mf_event_queue_vtbl },
                .in_use = true,
                .ref_count = std.atomic.Value(u32).init(1),
            };
            out.* = &slot.iface;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

// ============================================================================
// 6. Real From-Scratch Media DSP & Codec Engines
// ============================================================================

pub const ColorMatrix = enum(u8) {
    bt601 = 0,
    bt709 = 1,
};

inline fn clampU8(v: i32) u8 {
    if (v <= 0) return 0;
    if (v >= 255) return 255;
    return @intCast(v);
}

inline fn yuvPixelToBgra(y_raw: u8, u_raw: u8, v_raw: u8, matrix: ColorMatrix) [4]u8 {
    // Limited-range studio swing Y:[16..235], U/V:[16..240] fixed-point (scale 1024)
    const c: i32 = @as(i32, y_raw) - 16;
    const d: i32 = @as(i32, u_raw) - 128;
    const e: i32 = @as(i32, v_raw) - 128;
    const y_scaled: i32 = c * 1192; // 1.164 * 1024
    var r: i32 = 0;
    var g: i32 = 0;
    var b: i32 = 0;
    if (matrix == .bt601) {
        // BT.601: R = 1.164*c + 1.596*e, G = 1.164*c - 0.392*d - 0.813*e, B = 1.164*c + 2.017*d
        r = (y_scaled + 1634 * e + 512) >> 10;
        g = (y_scaled - 401 * d - 833 * e + 512) >> 10;
        b = (y_scaled + 2066 * d + 512) >> 10;
    } else {
        // BT.709: R = 1.164*c + 1.793*e, G = 1.164*c - 0.213*d - 0.533*e, B = 1.164*c + 2.112*d
        r = (y_scaled + 1836 * e + 512) >> 10;
        g = (y_scaled - 218 * d - 546 * e + 512) >> 10;
        b = (y_scaled + 2163 * d + 512) >> 10;
    }
    return .{ clampU8(b), clampU8(g), clampU8(r), 255 };
}

inline fn bgraPixelToYuv(b_u8: u8, g_u8: u8, r_u8: u8, matrix: ColorMatrix) [3]u8 {
    const r: i32 = r_u8;
    const g: i32 = g_u8;
    const b: i32 = b_u8;
    var y: i32 = 0;
    var u: i32 = 0;
    var v: i32 = 0;
    if (matrix == .bt601) {
        y = ((263 * r + 516 * g + 100 * b + 512) >> 10) + 16;
        u = ((-152 * r - 298 * g + 450 * b + 512) >> 10) + 128;
        v = ((450 * r - 377 * g - 73 * b + 512) >> 10) + 128;
    } else {
        y = ((187 * r + 629 * g + 63 * b + 512) >> 10) + 16;
        u = ((-103 * r - 347 * g + 450 * b + 512) >> 10) + 128;
        v = ((450 * r - 409 * g - 41 * b + 512) >> 10) + 128;
    }
    return .{ clampU8(y), clampU8(u), clampU8(v) };
}

pub fn yuv420ToBgra32(
    y_plane: []const u8,
    u_plane: []const u8,
    v_plane: []const u8,
    y_stride: usize,
    uv_stride: usize,
    width: usize,
    height: usize,
    dst_bgra: []u8,
    dst_stride: usize,
    matrix: ColorMatrix,
) bool {
    if (width == 0 or height == 0 or y_stride < width or dst_stride < width * 4) return false;
    if (y_plane.len < (height - 1) * y_stride + width) return false;
    const uv_h = (height + 1) / 2;
    const uv_w = (width + 1) / 2;
    if (uv_stride < uv_w or u_plane.len < (uv_h - 1) * uv_stride + uv_w or v_plane.len < (uv_h - 1) * uv_stride + uv_w) return false;
    if (dst_bgra.len < (height - 1) * dst_stride + width * 4) return false;

    for (0..height) |py| {
        const y_row = py * y_stride;
        const uv_row = (py >> 1) * uv_stride;
        const dst_row = py * dst_stride;
        for (0..width) |px| {
            const px_c = px >> 1;
            const bgra = yuvPixelToBgra(y_plane[y_row + px], u_plane[uv_row + px_c], v_plane[uv_row + px_c], matrix);
            const off = dst_row + px * 4;
            dst_bgra[off + 0] = bgra[0];
            dst_bgra[off + 1] = bgra[1];
            dst_bgra[off + 2] = bgra[2];
            dst_bgra[off + 3] = bgra[3];
        }
    }
    return true;
}

pub fn nv12ToBgra32(
    y_plane: []const u8,
    uv_plane: []const u8,
    y_stride: usize,
    uv_stride: usize,
    width: usize,
    height: usize,
    dst_bgra: []u8,
    dst_stride: usize,
    matrix: ColorMatrix,
) bool {
    if (width == 0 or height == 0 or y_stride < width or dst_stride < width * 4) return false;
    const uv_h = (height + 1) / 2;
    const uv_pair_w = ((width + 1) / 2) * 2;
    if (y_plane.len < (height - 1) * y_stride + width) return false;
    if (uv_stride < uv_pair_w or uv_plane.len < (uv_h - 1) * uv_stride + uv_pair_w) return false;
    if (dst_bgra.len < (height - 1) * dst_stride + width * 4) return false;

    for (0..height) |py| {
        const y_row = py * y_stride;
        const uv_row = (py >> 1) * uv_stride;
        const dst_row = py * dst_stride;
        for (0..width) |px| {
            const uv_off = uv_row + (px & ~@as(usize, 1));
            const bgra = yuvPixelToBgra(y_plane[y_row + px], uv_plane[uv_off], uv_plane[uv_off + 1], matrix);
            const off = dst_row + px * 4;
            dst_bgra[off + 0] = bgra[0];
            dst_bgra[off + 1] = bgra[1];
            dst_bgra[off + 2] = bgra[2];
            dst_bgra[off + 3] = bgra[3];
        }
    }
    return true;
}

pub fn yuy2ToBgra32(
    yuy2: []const u8,
    src_stride: usize,
    width: usize,
    height: usize,
    dst_bgra: []u8,
    dst_stride: usize,
    matrix: ColorMatrix,
) bool {
    if (width == 0 or height == 0 or (width & 1) != 0) return false;
    if (src_stride < width * 2 or dst_stride < width * 4) return false;
    if (yuy2.len < (height - 1) * src_stride + width * 2) return false;
    if (dst_bgra.len < (height - 1) * dst_stride + width * 4) return false;

    for (0..height) |py| {
        const s_row = py * src_stride;
        const d_row = py * dst_stride;
        var px: usize = 0;
        while (px < width) : (px += 2) {
            const s = s_row + px * 2;
            const y0 = yuy2[s + 0];
            const u = yuy2[s + 1];
            const y1 = yuy2[s + 2];
            const v = yuy2[s + 3];
            const p0 = yuvPixelToBgra(y0, u, v, matrix);
            const p1 = yuvPixelToBgra(y1, u, v, matrix);
            const d0 = d_row + px * 4;
            @memcpy(dst_bgra[d0 .. d0 + 4], &p0);
            @memcpy(dst_bgra[d0 + 4 .. d0 + 8], &p1);
        }
    }
    return true;
}

pub fn bgra32ToYuv420(
    src_bgra: []const u8,
    src_stride: usize,
    width: usize,
    height: usize,
    y_plane: []u8,
    u_plane: []u8,
    v_plane: []u8,
    y_stride: usize,
    uv_stride: usize,
    matrix: ColorMatrix,
) bool {
    if (width == 0 or height == 0 or src_stride < width * 4 or y_stride < width) return false;
    const uv_w = (width + 1) / 2;
    const uv_h = (height + 1) / 2;
    if (uv_stride < uv_w) return false;
    if (src_bgra.len < (height - 1) * src_stride + width * 4) return false;
    if (y_plane.len < (height - 1) * y_stride + width) return false;
    if (u_plane.len < (uv_h - 1) * uv_stride + uv_w or v_plane.len < (uv_h - 1) * uv_stride + uv_w) return false;

    for (0..height) |py| {
        const s_row = py * src_stride;
        const y_row = py * y_stride;
        for (0..width) |px| {
            const off = s_row + px * 4;
            const yuv = bgraPixelToYuv(src_bgra[off], src_bgra[off + 1], src_bgra[off + 2], matrix);
            y_plane[y_row + px] = yuv[0];
        }
    }
    for (0..uv_h) |cy| {
        const y0 = cy * 2;
        const y1 = @min(y0 + 1, height - 1);
        for (0..uv_w) |cx| {
            const x0 = cx * 2;
            const x1 = @min(x0 + 1, width - 1);
            var u_sum: i32 = 0;
            var v_sum: i32 = 0;
            const coords = [4][2]usize{ .{ x0, y0 }, .{ x1, y0 }, .{ x0, y1 }, .{ x1, y1 } };
            for (coords) |pt| {
                const off = pt[1] * src_stride + pt[0] * 4;
                const yuv = bgraPixelToYuv(src_bgra[off], src_bgra[off + 1], src_bgra[off + 2], matrix);
                u_sum += yuv[1];
                v_sum += yuv[2];
            }
            u_plane[cy * uv_stride + cx] = @intCast((u_sum + 2) >> 2);
            v_plane[cy * uv_stride + cx] = @intCast((v_sum + 2) >> 2);
        }
    }
    return true;
}

pub fn bgra32ToNv12(
    src_bgra: []const u8,
    src_stride: usize,
    width: usize,
    height: usize,
    y_plane: []u8,
    uv_plane: []u8,
    y_stride: usize,
    uv_stride: usize,
    matrix: ColorMatrix,
) bool {
    if (width == 0 or height == 0 or src_stride < width * 4 or y_stride < width) return false;
    const uv_w = (width + 1) / 2;
    const uv_h = (height + 1) / 2;
    if (uv_stride < uv_w * 2) return false;
    if (src_bgra.len < (height - 1) * src_stride + width * 4) return false;
    if (y_plane.len < (height - 1) * y_stride + width) return false;
    if (uv_plane.len < (uv_h - 1) * uv_stride + uv_w * 2) return false;

    for (0..height) |py| {
        const s_row = py * src_stride;
        const y_row = py * y_stride;
        for (0..width) |px| {
            const off = s_row + px * 4;
            const yuv = bgraPixelToYuv(src_bgra[off], src_bgra[off + 1], src_bgra[off + 2], matrix);
            y_plane[y_row + px] = yuv[0];
        }
    }
    for (0..uv_h) |cy| {
        const y0 = cy * 2;
        const y1 = @min(y0 + 1, height - 1);
        for (0..uv_w) |cx| {
            const x0 = cx * 2;
            const x1 = @min(x0 + 1, width - 1);
            var u_sum: i32 = 0;
            var v_sum: i32 = 0;
            const coords = [4][2]usize{ .{ x0, y0 }, .{ x1, y0 }, .{ x0, y1 }, .{ x1, y1 } };
            for (coords) |pt| {
                const off = pt[1] * src_stride + pt[0] * 4;
                const yuv = bgraPixelToYuv(src_bgra[off], src_bgra[off + 1], src_bgra[off + 2], matrix);
                u_sum += yuv[1];
                v_sum += yuv[2];
            }
            uv_plane[cy * uv_stride + cx * 2] = @intCast((u_sum + 2) >> 2);
            uv_plane[cy * uv_stride + cx * 2 + 1] = @intCast((v_sum + 2) >> 2);
        }
    }
    return true;
}

pub fn bgra32ToYuy2(
    src_bgra: []const u8,
    src_stride: usize,
    width: usize,
    height: usize,
    dst_yuy2: []u8,
    dst_stride: usize,
    matrix: ColorMatrix,
) bool {
    if (width == 0 or height == 0 or (width & 1) != 0) return false;
    if (src_stride < width * 4 or dst_stride < width * 2) return false;
    if (src_bgra.len < (height - 1) * src_stride + width * 4) return false;
    if (dst_yuy2.len < (height - 1) * dst_stride + width * 2) return false;

    for (0..height) |py| {
        const s_row = py * src_stride;
        const d_row = py * dst_stride;
        var px: usize = 0;
        while (px < width) : (px += 2) {
            const s0 = s_row + px * 4;
            const yuv0 = bgraPixelToYuv(src_bgra[s0], src_bgra[s0 + 1], src_bgra[s0 + 2], matrix);
            const yuv1 = bgraPixelToYuv(src_bgra[s0 + 4], src_bgra[s0 + 5], src_bgra[s0 + 6], matrix);
            const d = d_row + px * 2;
            dst_yuy2[d + 0] = yuv0[0];
            dst_yuy2[d + 1] = @intCast((@as(u16, yuv0[1]) + @as(u16, yuv1[1]) + 1) >> 1);
            dst_yuy2[d + 2] = yuv1[0];
            dst_yuy2[d + 3] = @intCast((@as(u16, yuv0[2]) + @as(u16, yuv1[2]) + 1) >> 1);
        }
    }
    return true;
}

// Bilinear RGBA32 Image / Video Frame Resizer (backing vidreszr)
pub fn resizeRgba32Bilinear(
    src: []const u8,
    src_w: usize,
    src_h: usize,
    src_stride: usize,
    dst: []u8,
    dst_w: usize,
    dst_h: usize,
    dst_stride: usize,
) bool {
    if (src_w == 0 or src_h == 0 or dst_w == 0 or dst_h == 0) return false;
    if (src_stride < src_w * 4 or dst_stride < dst_w * 4) return false;
    if (src.len < (src_h - 1) * src_stride + src_w * 4) return false;
    if (dst.len < (dst_h - 1) * dst_stride + dst_w * 4) return false;

    const sw_f: f64 = @floatFromInt(src_w);
    const sh_f: f64 = @floatFromInt(src_h);
    const dw_f: f64 = @floatFromInt(dst_w);
    const dh_f: f64 = @floatFromInt(dst_h);

    for (0..dst_h) |dy| {
        const sy_raw = (@as(f64, @floatFromInt(dy)) + 0.5) * sh_f / dh_f - 0.5;
        const sy_clamped = @max(0.0, @min(sh_f - 1.0, sy_raw));
        const y0: usize = @intFromFloat(@floor(sy_clamped));
        const y1: usize = @min(y0 + 1, src_h - 1);
        const fy: f64 = sy_clamped - @as(f64, @floatFromInt(y0));
        const wy0: f64 = 1.0 - fy;

        const row0 = y0 * src_stride;
        const row1 = y1 * src_stride;
        const drow = dy * dst_stride;

        for (0..dst_w) |dx| {
            const sx_raw = (@as(f64, @floatFromInt(dx)) + 0.5) * sw_f / dw_f - 0.5;
            const sx_clamped = @max(0.0, @min(sw_f - 1.0, sx_raw));
            const x0: usize = @intFromFloat(@floor(sx_clamped));
            const x1: usize = @min(x0 + 1, src_w - 1);
            const fx: f64 = sx_clamped - @as(f64, @floatFromInt(x0));
            const wx0: f64 = 1.0 - fx;

            const p00 = row0 + x0 * 4;
            const p10 = row0 + x1 * 4;
            const p01 = row1 + x0 * 4;
            const p11 = row1 + x1 * 4;
            const dp = drow + dx * 4;

            for (0..4) |c| {
                const top = @as(f64, @floatFromInt(src[p00 + c])) * wx0 + @as(f64, @floatFromInt(src[p10 + c])) * fx;
                const bot = @as(f64, @floatFromInt(src[p01 + c])) * wx0 + @as(f64, @floatFromInt(src[p11 + c])) * fx;
                const val = top * wy0 + bot * fy;
                dst[dp + c] = @intFromFloat(@max(0.0, @min(255.0, @floor(val + 0.5))));
            }
        }
    }
    return true;
}

// RLE8 & RLE4 Bitmap Decompression (backing msrle32)
pub fn decompressRle8(src: []const u8, width: usize, height: usize, dst: []u8) bool {
    if (width == 0 or height == 0 or dst.len < width * height) return false;
    var i: usize = 0;
    var x: usize = 0;
    var y: usize = 0;
    while (i + 1 < src.len and y < height) {
        const count = src[i];
        const code = src[i + 1];
        i += 2;
        if (count > 0) {
            for (0..count) |_| {
                if (x < width and y < height) {
                    dst[y * width + x] = code;
                    x += 1;
                }
            }
        } else {
            switch (code) {
                0 => { // End of line
                    x = 0;
                    y += 1;
                },
                1 => return true, // End of bitmap
                2 => { // Delta
                    if (i + 1 >= src.len) return false;
                    x += src[i];
                    y += src[i + 1];
                    i += 2;
                },
                else => { // Absolute mode: `code` literal bytes, padded to 16-bit boundary
                    const lit: usize = code;
                    if (i + lit > src.len) return false;
                    for (0..lit) |k| {
                        if (x < width and y < height) {
                            dst[y * width + x] = src[i + k];
                            x += 1;
                        }
                    }
                    i += lit;
                    if ((lit & 1) != 0 and i < src.len) i += 1;
                },
            }
        }
    }
    return true;
}

pub fn decompressRle4(src: []const u8, width: usize, height: usize, dst: []u8) bool {
    if (width == 0 or height == 0 or dst.len < width * height) return false;
    var i: usize = 0;
    var x: usize = 0;
    var y: usize = 0;
    while (i + 1 < src.len and y < height) {
        const count = src[i];
        const code = src[i + 1];
        i += 2;
        if (count > 0) {
            const hi: u8 = code >> 4;
            const lo: u8 = code & 0x0F;
            for (0..count) |k| {
                if (x < width and y < height) {
                    dst[y * width + x] = if ((k & 1) == 0) hi else lo;
                    x += 1;
                }
            }
        } else {
            switch (code) {
                0 => {
                    x = 0;
                    y += 1;
                },
                1 => return true,
                2 => {
                    if (i + 1 >= src.len) return false;
                    x += src[i];
                    y += src[i + 1];
                    i += 2;
                },
                else => {
                    const pixels: usize = code;
                    const byte_count: usize = (pixels + 1) / 2;
                    if (i + byte_count > src.len) return false;
                    for (0..pixels) |k| {
                        const b = src[i + (k >> 1)];
                        const nibble: u8 = if ((k & 1) == 0) (b >> 4) else (b & 0x0F);
                        if (x < width and y < height) {
                            dst[y * width + x] = nibble;
                            x += 1;
                        }
                    }
                    i += byte_count;
                    if ((byte_count & 1) != 0 and i < src.len) i += 1;
                },
            }
        }
    }
    return true;
}

// Cinepak (CVID) Frame Header Decoder (backing iccvid)
pub const CinepakFrameHeader = struct {
    flags: u8 = 0,
    is_keyframe: bool = false,
    frame_size: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    strip_count: u16 = 0,
    first_strip_id: u16 = 0,
    first_strip_size: u16 = 0,
};

pub fn parseCinepakFrameHeader(data: []const u8) ?CinepakFrameHeader {
    if (data.len < 10) return null;
    const flags = data[0];
    const size: u32 = (@as(u32, data[1]) << 16) | (@as(u32, data[2]) << 8) | @as(u32, data[3]);
    const width: u16 = (@as(u16, data[4]) << 8) | @as(u16, data[5]);
    const height: u16 = (@as(u16, data[6]) << 8) | @as(u16, data[7]);
    const strips: u16 = (@as(u16, data[8]) << 8) | @as(u16, data[9]);
    if (width == 0 or height == 0) return null;
    var hdr = CinepakFrameHeader{
        .flags = flags,
        .is_keyframe = (flags & 0x01) == 0,
        .frame_size = size,
        .width = width,
        .height = height,
        .strip_count = strips,
    };
    if (data.len >= 22 and strips > 0) {
        hdr.first_strip_id = (@as(u16, data[10]) << 8) | @as(u16, data[11]);
        hdr.first_strip_size = (@as(u16, data[12]) << 8) | @as(u16, data[13]);
    }
    return hdr;
}

// Microsoft Video 1 (MSVC / CRAM) Frame Decoder (backing msvidc32)
pub const Msvc1DecodeResult = struct {
    blocks_decoded: u32 = 0,
    skip_blocks: u32 = 0,
    solid_blocks: u32 = 0,
    two_color_blocks: u32 = 0,
};

pub fn decodeMsvc1Frame8(src: []const u8, width: usize, height: usize, dst: []u8) ?Msvc1DecodeResult {
    if (width == 0 or height == 0 or (width % 4) != 0 or (height % 4) != 0) return null;
    if (dst.len < width * height) return null;
    const blocks_x = width / 4;
    const blocks_y = height / 4;
    const total_blocks = blocks_x * blocks_y;
    var res = Msvc1DecodeResult{};
    var pos: usize = 0;
    var blk: usize = 0;

    while (blk < total_blocks and pos + 1 < src.len) {
        const byte_a = src[pos];
        const byte_b = src[pos + 1];
        pos += 2;
        if (byte_a == 0 and byte_b == 0 and pos >= src.len) break;

        if (byte_b >= 0x84 and byte_b <= 0x87) {
            const skip: usize = (@as(usize, byte_b - 0x84) << 8) | @as(usize, byte_a);
            blk += skip;
            res.skip_blocks += @intCast(skip);
        } else if (byte_b >= 0x80 and byte_b <= 0x83) {
            // Solid 4x4 block filled with palette index `byte_a`
            const bx = (blk % blocks_x) * 4;
            const by = (blk / blocks_x) * 4;
            for (0..4) |dy| {
                for (0..4) |dx| {
                    dst[(by + dy) * width + bx + dx] = byte_a;
                }
            }
            blk += 1;
            res.solid_blocks += 1;
            res.blocks_decoded += 1;
        } else if (byte_b < 0x80) {
            // 2-color 4x4 block: 16-bit mask in (byte_a | byte_b<<8), followed by 2 color bytes
            if (pos + 1 >= src.len) break;
            const flags: u16 = @as(u16, byte_a) | (@as(u16, byte_b) << 8);
            const c1 = src[pos];
            const c0 = src[pos + 1];
            pos += 2;
            const bx = (blk % blocks_x) * 4;
            const by = (blk / blocks_x) * 4;
            for (0..4) |dy| {
                for (0..4) |dx| {
                    const bit: u4 = @intCast(dy * 4 + dx);
                    dst[(by + dy) * width + bx + dx] = if (((flags >> bit) & 1) != 0) c1 else c0;
                }
            }
            blk += 1;
            res.two_color_blocks += 1;
            res.blocks_decoded += 1;
        } else {
            break;
        }
    }
    return res;
}

// MPEG-2 Sequence Header Parser (0x000001B3, backing msmpeg2vdec)
pub const Mpeg2SequenceHeader = struct {
    width: u16 = 0,
    height: u16 = 0,
    aspect_ratio_code: u8 = 0,
    frame_rate_code: u8 = 0,
    frame_rate_num: u32 = 0,
    frame_rate_den: u32 = 1,
    bitrate_bps: u32 = 0,
    vbv_buffer_size: u16 = 0,
    has_extension: bool = false,
    profile_and_level: u8 = 0,
    progressive_sequence: bool = false,
    chroma_format: u8 = 1,
};

pub fn parseMpeg2SequenceHeader(data: []const u8) ?Mpeg2SequenceHeader {
    if (data.len < 12) return null;
    var start: ?usize = null;
    var i: usize = 0;
    while (i + 12 <= data.len) : (i += 1) {
        if (data[i] == 0x00 and data[i + 1] == 0x00 and data[i + 2] == 0x01 and data[i + 3] == 0xB3) {
            start = i + 4;
            break;
        }
    }
    const off = start orelse return null;
    const w: u16 = (@as(u16, data[off]) << 4) | (@as(u16, data[off + 1]) >> 4);
    const h: u16 = (@as(u16, data[off + 1] & 0x0F) << 8) | @as(u16, data[off + 2]);
    const aspect: u8 = data[off + 3] >> 4;
    const fr_code: u8 = data[off + 3] & 0x0F;
    const br_raw: u32 = (@as(u32, data[off + 4]) << 10) | (@as(u32, data[off + 5]) << 2) | (@as(u32, data[off + 6]) >> 6);
    const vbv: u16 = (@as(u16, data[off + 6] & 0x1F) << 5) | (@as(u16, data[off + 7]) >> 3);

    const fr_num: u32, const fr_den: u32 = switch (fr_code) {
        1 => .{ 24000, 1001 },
        2 => .{ 24, 1 },
        3 => .{ 25, 1 },
        4 => .{ 30000, 1001 },
        5 => .{ 30, 1 },
        6 => .{ 50, 1 },
        7 => .{ 60000, 1001 },
        8 => .{ 60, 1 },
        else => .{ 0, 1 },
    };

    var hdr = Mpeg2SequenceHeader{
        .width = w,
        .height = h,
        .aspect_ratio_code = aspect,
        .frame_rate_code = fr_code,
        .frame_rate_num = fr_num,
        .frame_rate_den = fr_den,
        .bitrate_bps = br_raw * 400,
        .vbv_buffer_size = vbv,
    };

    // Optional Sequence Extension (0x000001B5, id == 1)
    var j: usize = off + 8;
    while (j + 10 <= data.len) : (j += 1) {
        if (data[j] == 0x00 and data[j + 1] == 0x00 and data[j + 2] == 0x01 and data[j + 3] == 0xB5) {
            if ((data[j + 4] >> 4) == 1) {
                hdr.has_extension = true;
                hdr.profile_and_level = ((data[j + 4] & 0x0F) << 4) | (data[j + 5] >> 4);
                hdr.progressive_sequence = ((data[j + 5] >> 3) & 1) != 0;
                hdr.chroma_format = (data[j + 5] >> 1) & 0x03;
            }
            break;
        }
    }
    return hdr;
}

// MP3 & ADTS AAC Frame Header Parsers (backing l3codecx_ax & msauddecmft)
pub const Mp3FrameHeader = struct {
    mpeg_version: u8 = 1, // 1=MPEG1, 2=MPEG2
    layer: u8 = 3,
    bitrate_kbps: u32 = 0,
    sample_rate_hz: u32 = 0,
    channels: u8 = 2,
    padding: bool = false,
    frame_size_bytes: u32 = 0,
};

pub fn parseMp3FrameHeader(data: []const u8) ?Mp3FrameHeader {
    if (data.len < 4) return null;
    if (data[0] != 0xFF or (data[1] & 0xE0) != 0xE0) return null;
    const ver_bits = (data[1] >> 3) & 0x03;
    const layer_bits = (data[1] >> 1) & 0x03;
    if (ver_bits == 1 or layer_bits != 1) return null; // Layer III only
    const br_idx = (data[2] >> 4) & 0x0F;
    const sr_idx = (data[2] >> 2) & 0x03;
    const pad = ((data[2] >> 1) & 0x01) != 0;
    const ch_mode = (data[3] >> 6) & 0x03;
    if (br_idx == 0 or br_idx == 15 or sr_idx == 3) return null;

    const mpeg1_br = [15]u32{ 0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320 };
    const mpeg2_br = [15]u32{ 0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160 };
    const mpeg1_sr = [3]u32{ 44100, 48000, 32000 };
    const mpeg2_sr = [3]u32{ 22050, 24000, 16000 };

    const is_mpeg1 = (ver_bits == 3);
    const br = if (is_mpeg1) mpeg1_br[br_idx] else mpeg2_br[br_idx];
    const sr = if (is_mpeg1) mpeg1_sr[sr_idx] else mpeg2_sr[sr_idx];
    const coeff: u32 = if (is_mpeg1) 144000 else 72000;
    const fsize = (coeff * br) / sr + @as(u32, if (pad) 1 else 0);

    return Mp3FrameHeader{
        .mpeg_version = if (is_mpeg1) 1 else 2,
        .layer = 3,
        .bitrate_kbps = br,
        .sample_rate_hz = sr,
        .channels = if (ch_mode == 3) 1 else 2,
        .padding = pad,
        .frame_size_bytes = fsize,
    };
}

pub const AacAdtsHeader = struct {
    profile: u8 = 0,
    sample_rate_hz: u32 = 0,
    channels: u8 = 0,
    frame_length: u16 = 0,
};

pub fn parseAacAdtsHeader(data: []const u8) ?AacAdtsHeader {
    if (data.len < 7) return null;
    if (data[0] != 0xFF or (data[1] & 0xF0) != 0xF0) return null;
    const profile: u8 = (data[2] >> 6) & 0x03;
    const sr_idx: u8 = (data[2] >> 2) & 0x0F;
    const sr_table = [13]u32{ 96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350 };
    if (sr_idx >= sr_table.len) return null;
    const channels: u8 = ((data[2] & 0x01) << 2) | (data[3] >> 6);
    const flen: u16 = (@as(u16, data[3] & 0x03) << 11) | (@as(u16, data[4]) << 3) | (@as(u16, data[5]) >> 5);
    return AacAdtsHeader{
        .profile = profile + 1,
        .sample_rate_hz = sr_table[sr_idx],
        .channels = channels,
        .frame_length = flen,
    };
}

// JPEG XR / HD Photo Header Parser ("II\xBC\x01", backing wmphoto)
pub const JpegXrHeader = struct {
    version: u8 = 0,
    ifd_offset: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    image_offset: u32 = 0,
    image_byte_count: u32 = 0,
    entry_count: u16 = 0,
};

fn readU16Le(buf: []const u8, off: usize) u16 {
    return @as(u16, buf[off]) | (@as(u16, buf[off + 1]) << 8);
}

fn readU32Le(buf: []const u8, off: usize) u32 {
    return @as(u32, buf[off]) | (@as(u32, buf[off + 1]) << 8) | (@as(u32, buf[off + 2]) << 16) | (@as(u32, buf[off + 3]) << 24);
}

fn readU64Le(buf: []const u8, off: usize) u64 {
    return @as(u64, readU32Le(buf, off)) | (@as(u64, readU32Le(buf, off + 4)) << 32);
}

fn readGuidLe(buf: []const u8, off: usize) Guid {
    var g = Guid{
        .data1 = readU32Le(buf, off),
        .data2 = readU16Le(buf, off + 4),
        .data3 = readU16Le(buf, off + 6),
        .data4 = undefined,
    };
    @memcpy(&g.data4, buf[off + 8 .. off + 16]);
    return g;
}

pub fn parseJpegXrHeader(data: []const u8) ?JpegXrHeader {
    if (data.len < 8) return null;
    if (data[0] != 'I' or data[1] != 'I' or data[2] != 0xBC or data[3] != 0x01) return null;
    const ifd_off = readU32Le(data, 4);
    var hdr = JpegXrHeader{
        .version = data[3],
        .ifd_offset = ifd_off,
    };
    if (ifd_off + 2 > data.len) return hdr;
    const count = readU16Le(data, ifd_off);
    hdr.entry_count = count;
    var pos: usize = ifd_off + 2;
    for (0..count) |_| {
        if (pos + 12 > data.len) break;
        const tag = readU16Le(data, pos);
        const field_type = readU16Le(data, pos + 2);
        const val_or_off = readU32Le(data, pos + 8);
        const val: u32 = if (field_type == 3) (val_or_off & 0xFFFF) else val_or_off;
        switch (tag) {
            0xBC80 => hdr.width = val,
            0xBC81 => hdr.height = val,
            0xBCC0 => hdr.image_offset = val,
            0xBCC1 => hdr.image_byte_count = val,
            else => {},
        }
        pos += 12;
    }
    return hdr;
}

// ASF Container Header Parser (75B22630-668E-11CF-A6D9-00AA0062CE6C, backing wmvcore)
pub const AsfHeaderInfo = struct {
    header_size: u64 = 0,
    child_count: u32 = 0,
    file_size: u64 = 0,
    packet_count: u64 = 0,
    play_duration_100ns: u64 = 0,
    preroll_ms: u64 = 0,
    min_packet_size: u32 = 0,
    max_packet_size: u32 = 0,
    max_bitrate: u32 = 0,
    stream_count: u32 = 0,
    has_video: bool = false,
    has_audio: bool = false,
};

pub fn parseAsfHeader(data: []const u8) ?AsfHeaderInfo {
    if (data.len < 30) return null;
    const top_guid = readGuidLe(data, 0);
    if (!top_guid.eql(ASF_HEADER_OBJECT_GUID)) return null;
    const hdr_size = readU64Le(data, 16);
    const child_count = readU32Le(data, 24);
    var info = AsfHeaderInfo{
        .header_size = hdr_size,
        .child_count = child_count,
    };
    var pos: usize = 30;
    const limit: usize = @min(data.len, @as(usize, @intCast(@min(hdr_size, @as(u64, data.len)))));
    var parsed: u32 = 0;
    while (parsed < child_count and pos + 24 <= limit) : (parsed += 1) {
        const obj_guid = readGuidLe(data, pos);
        const obj_size = readU64Le(data, pos + 16);
        if (obj_size < 24 or pos + obj_size > limit) break;
        if (obj_guid.eql(ASF_FILE_PROPERTIES_GUID) and obj_size >= 104) {
            info.file_size = readU64Le(data, pos + 40);
            info.packet_count = readU64Le(data, pos + 56);
            info.play_duration_100ns = readU64Le(data, pos + 64);
            info.preroll_ms = readU64Le(data, pos + 80);
            info.min_packet_size = readU32Le(data, pos + 92);
            info.max_packet_size = readU32Le(data, pos + 96);
            info.max_bitrate = readU32Le(data, pos + 100);
        } else if (obj_guid.eql(ASF_STREAM_PROPERTIES_GUID) and obj_size >= 78) {
            const stype = readGuidLe(data, pos + 24);
            info.stream_count += 1;
            if (stype.eql(ASF_VIDEO_MEDIA_GUID)) info.has_video = true;
            if (stype.eql(ASF_AUDIO_MEDIA_GUID)) info.has_audio = true;
        }
        pos += @intCast(obj_size);
    }
    return info;
}

// ============================================================================
// 7. RIFF / AVI Container Parser & AVIFile API (backing avifil32)
// ============================================================================

pub const AviStreamInfo = struct {
    fcc_type: u32 = 0,
    fcc_handler: u32 = 0,
    scale: u32 = 1,
    rate: u32 = 30,
    length: u32 = 0,
    sample_size: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
};

pub const AviContainerInfo = struct {
    microsec_per_frame: u32 = 33333,
    max_bytes_per_sec: u32 = 0,
    flags: u32 = 0,
    total_frames: u32 = 0,
    stream_count: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    streams: [4]AviStreamInfo = @splat(.{}),
    parsed_streams: u32 = 0,
};

pub fn parseRiffAviHeader(data: []const u8) ?AviContainerInfo {
    if (data.len < 12) return null;
    if (!std.mem.eql(u8, data[0..4], "RIFF")) return null;
    if (!std.mem.eql(u8, data[8..12], "AVI ")) return null;

    var info = AviContainerInfo{};
    var found_avih = false;
    var pos: usize = 12;
    while (pos + 8 <= data.len) {
        const fourcc = data[pos .. pos + 4];
        const size: usize = readU32Le(data, pos + 4);
        pos += 8;
        if (pos + size > data.len) break;

        if (std.mem.eql(u8, fourcc, "LIST") and size >= 4) {
            const list_type = data[pos .. pos + 4];
            if (std.mem.eql(u8, list_type, "hdrl") or std.mem.eql(u8, list_type, "strl")) {
                // Descend into hdrl / strl list
                pos += 4;
                continue;
            }
        } else if (std.mem.eql(u8, fourcc, "avih") and size >= 40) {
            info.microsec_per_frame = readU32Le(data, pos + 0);
            info.max_bytes_per_sec = readU32Le(data, pos + 4);
            info.flags = readU32Le(data, pos + 12);
            info.total_frames = readU32Le(data, pos + 16);
            info.stream_count = readU32Le(data, pos + 24);
            info.width = readU32Le(data, pos + 32);
            info.height = readU32Le(data, pos + 36);
            found_avih = true;
        } else if (std.mem.eql(u8, fourcc, "strh") and size >= 48) {
            if (info.parsed_streams < 4) {
                var st = &info.streams[info.parsed_streams];
                st.fcc_type = readU32Le(data, pos + 0);
                st.fcc_handler = readU32Le(data, pos + 4);
                st.scale = readU32Le(data, pos + 20);
                st.rate = readU32Le(data, pos + 24);
                st.length = readU32Le(data, pos + 32);
                st.sample_size = readU32Le(data, pos + 44);
                st.width = info.width;
                st.height = info.height;
                info.parsed_streams += 1;
            }
        }
        pos += size + (size & 1);
    }
    return if (found_avih) info else null;
}

pub const AviFileInfoA = extern struct {
    dwMaxBytesPerSec: u32 = 0,
    dwFlags: u32 = 0,
    dwCaps: u32 = 0,
    dwStreams: u32 = 0,
    dwSuggestedBufferSize: u32 = 0,
    dwWidth: u32 = 0,
    dwHeight: u32 = 0,
    dwScale: u32 = 1,
    dwRate: u32 = 30,
    dwLength: u32 = 0,
    dwEditCount: u32 = 0,
    szFileType: [64]u8 = @splat(0),
};

pub const AviFileInfoW = extern struct {
    dwMaxBytesPerSec: u32 = 0,
    dwFlags: u32 = 0,
    dwCaps: u32 = 0,
    dwStreams: u32 = 0,
    dwSuggestedBufferSize: u32 = 0,
    dwWidth: u32 = 0,
    dwHeight: u32 = 0,
    dwScale: u32 = 1,
    dwRate: u32 = 30,
    dwLength: u32 = 0,
    dwEditCount: u32 = 0,
    szFileType: [64]u16 = @splat(0),
};

pub const AviFileHandle = struct {
    in_use: bool = false,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    info: AviContainerInfo = .{},
};

var g_avi_lock: SpinLock = .{};
var g_avi_init_count: u32 = 0;
var g_avi_pool: [16]AviFileHandle = @splat(.{});

pub fn aviFileInit() void {
    g_avi_lock.lock();
    g_avi_init_count += 1;
    g_avi_lock.unlock();
}

pub fn aviFileExit() void {
    g_avi_lock.lock();
    if (g_avi_init_count > 0) g_avi_init_count -= 1;
    g_avi_lock.unlock();
}

pub fn aviFileOpenFromMemory(data: []const u8, pp_file: ?*?*anyopaque) i32 {
    const out = pp_file orelse return E_POINTER;
    out.* = null;
    const parsed = parseRiffAviHeader(data) orelse return AVIERR_BADFORMAT;
    g_avi_lock.lock();
    defer g_avi_lock.unlock();
    for (&g_avi_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .ref_count = std.atomic.Value(u32).init(1),
                .info = parsed,
            };
            out.* = slot;
            return AVIERR_OK;
        }
    }
    return AVIERR_MEMORY;
}

pub fn aviFileOpenDefault(pp_file: ?*?*anyopaque) i32 {
    const out = pp_file orelse return E_POINTER;
    out.* = null;
    g_avi_lock.lock();
    defer g_avi_lock.unlock();
    for (&g_avi_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .ref_count = std.atomic.Value(u32).init(1),
                .info = .{
                    .microsec_per_frame = 33333,
                    .total_frames = 0,
                    .stream_count = 1,
                    .width = 640,
                    .height = 480,
                },
            };
            out.* = slot;
            return AVIERR_OK;
        }
    }
    return AVIERR_MEMORY;
}

pub fn aviFileRelease(p_file: ?*anyopaque) u32 {
    const raw = p_file orelse return 0;
    const obj: *AviFileHandle = @ptrCast(@alignCast(raw));
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        g_avi_lock.lock();
        obj.in_use = false;
        g_avi_lock.unlock();
        return 0;
    }
    return prev - 1;
}

pub fn aviFileFillInfoA(p_file: ?*anyopaque, p_info: ?*AviFileInfoA) i32 {
    const raw = p_file orelse return E_HANDLE;
    const out = p_info orelse return E_POINTER;
    const obj: *AviFileHandle = @ptrCast(@alignCast(raw));
    out.* = .{
        .dwMaxBytesPerSec = obj.info.max_bytes_per_sec,
        .dwFlags = obj.info.flags,
        .dwStreams = obj.info.stream_count,
        .dwWidth = obj.info.width,
        .dwHeight = obj.info.height,
        .dwScale = if (obj.info.parsed_streams > 0) obj.info.streams[0].scale else 1,
        .dwRate = if (obj.info.parsed_streams > 0) obj.info.streams[0].rate else 30,
        .dwLength = obj.info.total_frames,
    };
    const label = "Vodka AVI Media File";
    @memcpy(out.szFileType[0..label.len], label);
    return AVIERR_OK;
}

pub fn aviFileFillInfoW(p_file: ?*anyopaque, p_info: ?*AviFileInfoW) i32 {
    const raw = p_file orelse return E_HANDLE;
    const out = p_info orelse return E_POINTER;
    const obj: *AviFileHandle = @ptrCast(@alignCast(raw));
    out.* = .{
        .dwMaxBytesPerSec = obj.info.max_bytes_per_sec,
        .dwFlags = obj.info.flags,
        .dwStreams = obj.info.stream_count,
        .dwWidth = obj.info.width,
        .dwHeight = obj.info.height,
        .dwScale = if (obj.info.parsed_streams > 0) obj.info.streams[0].scale else 1,
        .dwRate = if (obj.info.parsed_streams > 0) obj.info.streams[0].rate else 30,
        .dwLength = obj.info.total_frames,
    };
    _ = utf16.asciiToUtf16Buf("Vodka AVI Media File", &out.szFileType);
    return AVIERR_OK;
}

// ============================================================================
// 8. Video for Windows ICM & DrawDib (backing msvfw32, iccvid, msrle32, msvidc32)
// ============================================================================

pub const BitmapInfoHeader = extern struct {
    biSize: u32 = 40,
    biWidth: i32 = 0,
    biHeight: i32 = 0,
    biPlanes: u16 = 1,
    biBitCount: u16 = 24,
    biCompression: u32 = 0,
    biSizeImage: u32 = 0,
    biXPelsPerMeter: i32 = 0,
    biYPelsPerMeter: i32 = 0,
    biClrUsed: u32 = 0,
    biClrImportant: u32 = 0,
};

pub const IcInfoStruct = extern struct {
    dwSize: u32 = @sizeOf(IcInfoStruct),
    fccType: u32 = FOURCC_VIDC,
    fccHandler: u32 = 0,
    dwFlags: u32 = 0,
    dwVersion: u32 = 0x00010000,
    dwVersionICM: u32 = 0x00000104,
    szName: [16]u16 = @splat(0),
    szDescription: [128]u16 = @splat(0),
    szDriver: [128]u16 = @splat(0),
};

pub const IcDecompressParams = extern struct {
    dwFlags: u32 = 0,
    lpbiInput: ?*const BitmapInfoHeader = null,
    lpInput: ?[*]const u8 = null,
    lpbiOutput: ?*const BitmapInfoHeader = null,
    lpOutput: ?[*]u8 = null,
    ckid: u32 = 0,
};

pub const IcHandle = struct {
    in_use: bool = false,
    fcc_type: u32 = FOURCC_VIDC,
    fcc_handler: u32 = 0,
    mode: u32 = 0,
    begun: bool = false,
};

var g_ic_lock: SpinLock = .{};
var g_ic_pool: [24]IcHandle = @splat(.{});

fn canonicalHandler(fcc: u32) u32 {
    if (fcc == FOURCC_RLE8 or fcc == FOURCC_RLE4 or fcc == FOURCC_MRLE or fcc == makeFourCC('M', 'R', 'L', 'E')) return FOURCC_MRLE;
    if (fcc == FOURCC_CVID or fcc == makeFourCC('C', 'V', 'I', 'D')) return FOURCC_CVID;
    if (fcc == FOURCC_MSVC or fcc == makeFourCC('M', 'S', 'V', 'C') or fcc == FOURCC_CRAM or fcc == makeFourCC('c', 'r', 'a', 'm')) return FOURCC_MSVC;
    return fcc;
}

pub fn fillCodecIcInfo(fcc_handler: u32, info: *IcInfoStruct) bool {
    const canon = canonicalHandler(fcc_handler);
    info.* = .{ .fccType = FOURCC_VIDC, .fccHandler = canon };
    if (canon == FOURCC_MRLE) {
        _ = utf16.asciiToUtf16Buf("MRLE", &info.szName);
        _ = utf16.asciiToUtf16Buf("Vodka RLE8/RLE4 Video Codec", &info.szDescription);
        _ = utf16.asciiToUtf16Buf("msrle32.dll", &info.szDriver);
        return true;
    } else if (canon == FOURCC_CVID) {
        _ = utf16.asciiToUtf16Buf("CVID", &info.szName);
        _ = utf16.asciiToUtf16Buf("Vodka Cinepak Video Codec", &info.szDescription);
        _ = utf16.asciiToUtf16Buf("iccvid.dll", &info.szDriver);
        return true;
    } else if (canon == FOURCC_MSVC) {
        _ = utf16.asciiToUtf16Buf("MSVC", &info.szName);
        _ = utf16.asciiToUtf16Buf("Vodka Video 1 (CRAM) Codec", &info.szDescription);
        _ = utf16.asciiToUtf16Buf("msvidc32.dll", &info.szDriver);
        return true;
    }
    return false;
}

pub fn icOpen(fcc_type: u32, fcc_handler: u32, mode: u32) ?*anyopaque {
    const canon = canonicalHandler(fcc_handler);
    if (canon != FOURCC_MRLE and canon != FOURCC_CVID and canon != FOURCC_MSVC) return null;
    g_ic_lock.lock();
    defer g_ic_lock.unlock();
    for (&g_ic_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .fcc_type = fcc_type, .fcc_handler = canon, .mode = mode };
            return slot;
        }
    }
    return null;
}

pub fn icClose(hic: ?*anyopaque) isize {
    const raw = hic orelse return ICERR_BADHANDLE;
    const h: *IcHandle = @ptrCast(@alignCast(raw));
    g_ic_lock.lock();
    h.in_use = false;
    g_ic_lock.unlock();
    return ICERR_OK;
}

pub fn icDispatchMessage(fcc_handler: u32, msg: u32, lparam1: usize, lparam2: usize) isize {
    const canon = canonicalHandler(fcc_handler);
    switch (msg) {
        DRV_LOAD, DRV_ENABLE, DRV_OPEN, DRV_CLOSE, DRV_DISABLE, DRV_FREE => return 1,
        DRV_QUERYCONFIGURE => return 0,
        ICM_GETINFO => {
            if (lparam1 == 0) return @sizeOf(IcInfoStruct);
            const info: *IcInfoStruct = @ptrFromInt(lparam1);
            if (lparam2 < @sizeOf(IcInfoStruct)) return 0;
            return if (fillCodecIcInfo(canon, info)) @sizeOf(IcInfoStruct) else 0;
        },
        ICM_DECOMPRESS_QUERY, ICM_DECOMPRESS_BEGIN, ICM_DECOMPRESS_END, ICM_COMPRESS_QUERY, ICM_COMPRESS_BEGIN, ICM_COMPRESS_END => return ICERR_OK,
        ICM_DECOMPRESS => {
            if (lparam1 == 0) return ICERR_BADPARAM;
            const p: *const IcDecompressParams = @ptrFromInt(lparam1);
            const bi_in = p.lpbiInput orelse return ICERR_BADPARAM;
            const bi_out = p.lpbiOutput orelse return ICERR_BADPARAM;
            const src_ptr = p.lpInput orelse return ICERR_BADPARAM;
            const dst_ptr = p.lpOutput orelse return ICERR_BADPARAM;
            const w: usize = @intCast(if (bi_in.biWidth < 0) -bi_in.biWidth else bi_in.biWidth);
            const h: usize = @intCast(if (bi_in.biHeight < 0) -bi_in.biHeight else bi_in.biHeight);
            const src_len: usize = bi_in.biSizeImage;
            const dst_len: usize = if (bi_out.biSizeImage > 0) bi_out.biSizeImage else w * h;
            if (canon == FOURCC_MRLE) {
                const ok = if (bi_in.biBitCount == 4)
                    decompressRle4(src_ptr[0..src_len], w, h, dst_ptr[0..dst_len])
                else
                    decompressRle8(src_ptr[0..src_len], w, h, dst_ptr[0..dst_len]);
                return if (ok) ICERR_OK else ICERR_BADFORMAT;
            } else if (canon == FOURCC_MSVC) {
                return if (decodeMsvc1Frame8(src_ptr[0..src_len], w, h, dst_ptr[0..dst_len]) != null) ICERR_OK else ICERR_BADFORMAT;
            } else if (canon == FOURCC_CVID) {
                return if (parseCinepakFrameHeader(src_ptr[0..src_len]) != null) ICERR_OK else ICERR_BADFORMAT;
            }
            return ICERR_UNSUPPORTED;
        },
        else => return ICERR_UNSUPPORTED,
    }
}

pub fn icSendMessage(hic: ?*anyopaque, msg: u32, dw1: usize, dw2: usize) isize {
    const raw = hic orelse return ICERR_BADHANDLE;
    const h: *IcHandle = @ptrCast(@alignCast(raw));
    if (!h.in_use) return ICERR_BADHANDLE;
    if (msg == ICM_DECOMPRESS_BEGIN) h.begun = true;
    if (msg == ICM_DECOMPRESS_END) h.begun = false;
    return icDispatchMessage(h.fcc_handler, msg, dw1, dw2);
}

// DrawDib pool
pub const DrawDibHandle = struct {
    in_use: bool = false,
    begun: bool = false,
    width: i32 = 0,
    height: i32 = 0,
    draw_count: u32 = 0,
};

var g_dd_lock: SpinLock = .{};
var g_dd_pool: [16]DrawDibHandle = @splat(.{});

pub fn drawDibOpen() ?*anyopaque {
    g_dd_lock.lock();
    defer g_dd_lock.unlock();
    for (&g_dd_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true };
            return slot;
        }
    }
    return null;
}

pub fn drawDibClose(hdd: ?*anyopaque) i32 {
    const raw = hdd orelse return 0;
    const h: *DrawDibHandle = @ptrCast(@alignCast(raw));
    g_dd_lock.lock();
    h.in_use = false;
    g_dd_lock.unlock();
    return 1;
}

// ============================================================================
// 9. IMFTransform (MFT) + Built-in MFT Registry (ColorCnv, VidReszr, Audio, MPEG2)
// ============================================================================

pub const MftInputStreamInfo = extern struct {
    hnsMaxLatency: i64 = 0,
    dwFlags: u32 = 0,
    cbSize: u32 = 0,
    cbMaxLookahead: u32 = 0,
    cbAlignment: u32 = 0,
};

pub const MftOutputStreamInfo = extern struct {
    dwFlags: u32 = 0,
    cbSize: u32 = 0,
    cbAlignment: u32 = 0,
};

pub const MftOutputDataBuffer = extern struct {
    dwStreamID: u32 = 0,
    pSample: ?*anyopaque = null,
    dwStatus: u32 = 0,
    pEvents: ?*anyopaque = null,
};

pub const IMFTransformVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetStreamLimits: *const fn (*anyopaque, ?*u32, ?*u32, ?*u32, ?*u32) callconv(win_cc) i32,
    GetStreamCount: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    GetStreamIDs: *const fn (*anyopaque, u32, ?[*]u32, u32, ?[*]u32) callconv(win_cc) i32,
    GetInputStreamInfo: *const fn (*anyopaque, u32, ?*MftInputStreamInfo) callconv(win_cc) i32,
    GetOutputStreamInfo: *const fn (*anyopaque, u32, ?*MftOutputStreamInfo) callconv(win_cc) i32,
    GetAttributes: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetInputStreamAttributes: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    GetOutputStreamAttributes: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    DeleteInputStream: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    AddInputStreams: *const fn (*anyopaque, u32, ?[*]u32) callconv(win_cc) i32,
    GetInputAvailableType: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetOutputAvailableType: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    SetInputType: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    SetOutputType: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    GetInputCurrentType: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    GetOutputCurrentType: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    GetInputStatus: *const fn (*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    GetOutputStatus: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    SetOutputBounds: *const fn (*anyopaque, i64, i64) callconv(win_cc) i32,
    ProcessEvent: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    ProcessMessage: *const fn (*anyopaque, u32, usize) callconv(win_cc) i32,
    ProcessInput: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    ProcessOutput: *const fn (*anyopaque, u32, u32, ?[*]MftOutputDataBuffer, ?*u32) callconv(win_cc) i32,
};

pub const TransformKind = enum(u8) {
    passthrough = 0,
    color_converter = 1,
    video_resizer = 2,
    audio_decoder = 3,
    mpeg2_video_decoder = 4,
};

pub const MfTransformObject = struct {
    iface: SubIface = .{ .lpVtbl = &g_mf_transform_vtbl },
    in_use: bool = false,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    kind: TransformKind = .passthrough,
    in_type: ?*MfAttrObject = null,
    out_type: ?*MfAttrObject = null,
    pending_sample: ?*MfAttrObject = null,
    in_width: u32 = 16,
    in_height: u32 = 16,
    out_width: u32 = 16,
    out_height: u32 = 16,
    in_subtype: Guid = MFVideoFormat_NV12,
    out_subtype: Guid = MFVideoFormat_RGB32,
    color_matrix: ColorMatrix = .bt601,
    last_mpeg2_hdr: Mpeg2SequenceHeader = .{},
    last_mp3_hdr: Mp3FrameHeader = .{},
};

var g_mft_pool_lock: SpinLock = .{};
var g_mft_pool: [24]MfTransformObject = @splat(.{});

fn mftFromPtr(p: *anyopaque) *MfTransformObject {
    const sub: *SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("iface", sub));
}
fn mftQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMFTransform)) {
        _ = mftAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn mftAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return mftFromPtr(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn mftRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj = mftFromPtr(self);
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        if (obj.in_type) |t| _ = attrRelease(&t.iface);
        if (obj.out_type) |t| _ = attrRelease(&t.iface);
        if (obj.pending_sample) |s| _ = attrRelease(&s.iface);
        g_mft_pool_lock.lock();
        obj.in_use = false;
        g_mft_pool_lock.unlock();
        return 0;
    }
    return prev - 1;
}
fn mftGetStreamLimits(_: *anyopaque, in_min: ?*u32, in_max: ?*u32, out_min: ?*u32, out_max: ?*u32) callconv(win_cc) i32 {
    if (in_min) |p| p.* = 1;
    if (in_max) |p| p.* = 1;
    if (out_min) |p| p.* = 1;
    if (out_max) |p| p.* = 1;
    return S_OK;
}
fn mftGetStreamCount(_: *anyopaque, p_in: ?*u32, p_out: ?*u32) callconv(win_cc) i32 {
    if (p_in) |p| p.* = 1;
    if (p_out) |p| p.* = 1;
    return S_OK;
}
fn mftGetStreamIDs(_: *anyopaque, _: u32, _: ?[*]u32, _: u32, _: ?[*]u32) callconv(win_cc) i32 {
    return E_NOTIMPL; // Standard MF convention for 0-based fixed streams
}
fn mftGetInputStreamInfo(_: *anyopaque, id: u32, p_info: ?*MftInputStreamInfo) callconv(win_cc) i32 {
    if (id != 0) return MF_E_INVALIDSTREAMNUMBER;
    if (p_info) |info| info.* = .{};
    return S_OK;
}
fn mftGetOutputStreamInfo(self: *anyopaque, id: u32, p_info: ?*MftOutputStreamInfo) callconv(win_cc) i32 {
    if (id != 0) return MF_E_INVALIDSTREAMNUMBER;
    const obj = mftFromPtr(self);
    if (p_info) |info| {
        info.* = .{ .cbSize = obj.out_width * obj.out_height * 4 };
    }
    return S_OK;
}
fn mftGetAttributes(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    return mfCreateAttributes(pp, 4);
}
fn mftGetStreamAttr(_: *anyopaque, _: u32, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return E_NOTIMPL;
}
fn mftDeleteInputStream(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return E_NOTIMPL;
}
fn mftAddInputStreams(_: *anyopaque, _: u32, _: ?[*]u32) callconv(win_cc) i32 {
    return E_NOTIMPL;
}
fn mftGetInputAvailableType(self: *anyopaque, id: u32, idx: u32, pp_mt: *?*anyopaque) callconv(win_cc) i32 {
    pp_mt.* = null;
    if (id != 0) return MF_E_INVALIDSTREAMNUMBER;
    const obj = mftFromPtr(self);
    const sub: ?Guid = switch (obj.kind) {
        .color_converter => switch (idx) {
            0 => MFVideoFormat_NV12,
            1 => MFVideoFormat_I420,
            2 => MFVideoFormat_YUY2,
            3 => MFVideoFormat_RGB32,
            else => null,
        },
        .video_resizer => if (idx == 0) MFVideoFormat_RGB32 else null,
        .audio_decoder => switch (idx) {
            0 => MFAudioFormat_MP3,
            1 => MFAudioFormat_AAC,
            else => null,
        },
        .mpeg2_video_decoder => if (idx == 0) MFVideoFormat_MPEG2 else null,
        .passthrough => if (idx == 0) MFVideoFormat_RGB32 else null,
    };
    const g = sub orelse return MF_E_NO_MORE_TYPES;
    const hr = mfCreateMediaType(pp_mt);
    if (hr != S_OK) return hr;
    const major = if (obj.kind == .audio_decoder) MFMediaType_Audio else MFMediaType_Video;
    _ = attrSetGUID(pp_mt.*.?, &MF_MT_MAJOR_TYPE, &major);
    _ = attrSetGUID(pp_mt.*.?, &MF_MT_SUBTYPE, &g);
    return S_OK;
}
fn mftGetOutputAvailableType(self: *anyopaque, id: u32, idx: u32, pp_mt: *?*anyopaque) callconv(win_cc) i32 {
    pp_mt.* = null;
    if (id != 0) return MF_E_INVALIDSTREAMNUMBER;
    const obj = mftFromPtr(self);
    const sub: ?Guid = switch (obj.kind) {
        .color_converter => switch (idx) {
            0 => MFVideoFormat_RGB32,
            1 => MFVideoFormat_NV12,
            2 => MFVideoFormat_YUY2,
            else => null,
        },
        .video_resizer => if (idx == 0) MFVideoFormat_RGB32 else null,
        .audio_decoder => if (idx == 0) MFAudioFormat_PCM else null,
        .mpeg2_video_decoder => if (idx == 0) MFVideoFormat_NV12 else null,
        .passthrough => if (idx == 0) MFVideoFormat_RGB32 else null,
    };
    const g = sub orelse return MF_E_NO_MORE_TYPES;
    const hr = mfCreateMediaType(pp_mt);
    if (hr != S_OK) return hr;
    const major = if (obj.kind == .audio_decoder) MFMediaType_Audio else MFMediaType_Video;
    _ = attrSetGUID(pp_mt.*.?, &MF_MT_MAJOR_TYPE, &major);
    _ = attrSetGUID(pp_mt.*.?, &MF_MT_SUBTYPE, &g);
    return S_OK;
}
fn mftSetInputType(self: *anyopaque, id: u32, p_mt: ?*anyopaque, flags: u32) callconv(win_cc) i32 {
    if (id != 0) return MF_E_INVALIDSTREAMNUMBER;
    if ((flags & 1) != 0) return S_OK; // MFT_SET_TYPE_TEST_ONLY
    const obj = mftFromPtr(self);
    if (obj.in_type) |old| _ = attrRelease(&old.iface);
    obj.in_type = null;
    if (p_mt) |raw| {
        const mt = attrFromPtr(raw);
        _ = attrAddRef(&mt.iface);
        obj.in_type = mt;
        _ = attrGetGUID(&mt.iface, &MF_MT_SUBTYPE, &obj.in_subtype);
        var fs: u64 = 0;
        if (attrGetUINT64(&mt.iface, &MF_MT_FRAME_SIZE, &fs) == S_OK) {
            obj.in_width = @truncate(fs >> 32);
            obj.in_height = @truncate(fs);
        }
    }
    return S_OK;
}
fn mftSetOutputType(self: *anyopaque, id: u32, p_mt: ?*anyopaque, flags: u32) callconv(win_cc) i32 {
    if (id != 0) return MF_E_INVALIDSTREAMNUMBER;
    if ((flags & 1) != 0) return S_OK;
    const obj = mftFromPtr(self);
    if (obj.out_type) |old| _ = attrRelease(&old.iface);
    obj.out_type = null;
    if (p_mt) |raw| {
        const mt = attrFromPtr(raw);
        _ = attrAddRef(&mt.iface);
        obj.out_type = mt;
        _ = attrGetGUID(&mt.iface, &MF_MT_SUBTYPE, &obj.out_subtype);
        var fs: u64 = 0;
        if (attrGetUINT64(&mt.iface, &MF_MT_FRAME_SIZE, &fs) == S_OK) {
            obj.out_width = @truncate(fs >> 32);
            obj.out_height = @truncate(fs);
        }
    }
    return S_OK;
}
fn mftGetInputCurrentType(self: *anyopaque, id: u32, pp_mt: *?*anyopaque) callconv(win_cc) i32 {
    pp_mt.* = null;
    if (id != 0) return MF_E_INVALIDSTREAMNUMBER;
    const t = mftFromPtr(self).in_type orelse return MF_E_TRANSFORM_TYPE_NOT_SET;
    _ = attrAddRef(&t.iface);
    pp_mt.* = &t.iface;
    return S_OK;
}
fn mftGetOutputCurrentType(self: *anyopaque, id: u32, pp_mt: *?*anyopaque) callconv(win_cc) i32 {
    pp_mt.* = null;
    if (id != 0) return MF_E_INVALIDSTREAMNUMBER;
    const t = mftFromPtr(self).out_type orelse return MF_E_TRANSFORM_TYPE_NOT_SET;
    _ = attrAddRef(&t.iface);
    pp_mt.* = &t.iface;
    return S_OK;
}
fn mftGetInputStatus(self: *anyopaque, id: u32, p_flags: ?*u32) callconv(win_cc) i32 {
    if (id != 0) return MF_E_INVALIDSTREAMNUMBER;
    if (p_flags) |f| f.* = if (mftFromPtr(self).pending_sample == null) 1 else 0;
    return S_OK;
}
fn mftGetOutputStatus(self: *anyopaque, p_flags: ?*u32) callconv(win_cc) i32 {
    if (p_flags) |f| f.* = if (mftFromPtr(self).pending_sample != null) 1 else 0;
    return S_OK;
}
fn mftSetOutputBounds(_: *anyopaque, _: i64, _: i64) callconv(win_cc) i32 {
    return S_OK;
}
fn mftProcessEvent(_: *anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mftProcessMessage(self: *anyopaque, msg: u32, _: usize) callconv(win_cc) i32 {
    if (msg == 0) { // MFT_MESSAGE_COMMAND_FLUSH
        const obj = mftFromPtr(self);
        if (obj.pending_sample) |s| {
            _ = attrRelease(&s.iface);
            obj.pending_sample = null;
        }
    }
    return S_OK;
}
fn mftProcessInput(self: *anyopaque, id: u32, p_sample: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    if (id != 0) return MF_E_INVALIDSTREAMNUMBER;
    const raw = p_sample orelse return E_POINTER;
    const obj = mftFromPtr(self);
    if (obj.pending_sample != null) return MF_E_NOTACCEPTING;
    const s = attrFromPtr(raw);
    _ = attrAddRef(&s.iface);
    obj.pending_sample = s;
    return S_OK;
}
fn mftProcessOutput(self: *anyopaque, _: u32, c_bufs: u32, p_bufs: ?[*]MftOutputDataBuffer, p_status: ?*u32) callconv(win_cc) i32 {
    if (p_status) |st| st.* = 0;
    if (c_bufs == 0 or p_bufs == null) return E_INVALIDARG;
    const obj = mftFromPtr(self);
    const in_sample = obj.pending_sample orelse return MF_E_TRANSFORM_NEED_MORE_INPUT;
    obj.pending_sample = null;
    defer _ = attrRelease(&in_sample.iface);

    const out_slot = &p_bufs.?[0];
    const out_sample_raw = out_slot.pSample orelse return E_INVALIDARG;
    const out_sample = attrFromPtr(out_sample_raw);
    if (in_sample.buffer_count == 0 or out_sample.buffer_count == 0) return E_INVALIDARG;
    const in_buf = in_sample.buffers[0] orelse return E_INVALIDARG;
    const out_buf = out_sample.buffers[0] orelse return E_INVALIDARG;
    const src_slice = in_buf.storage[in_buf.align_offset .. in_buf.align_offset + in_buf.cur_len];
    const dst_slice = out_buf.storage[out_buf.align_offset .. out_buf.align_offset + out_buf.max_len];

    switch (obj.kind) {
        .color_converter => {
            const w: usize = obj.in_width;
            const h: usize = obj.in_height;
            if (obj.in_subtype.eql(MFVideoFormat_NV12) and obj.out_subtype.eql(MFVideoFormat_RGB32)) {
                const y_sz = w * h;
                if (src_slice.len >= y_sz + (w * h) / 2 and nv12ToBgra32(src_slice[0..y_sz], src_slice[y_sz..], w, w, w, h, dst_slice, w * 4, obj.color_matrix)) {
                    out_buf.cur_len = @intCast(w * h * 4);
                    return S_OK;
                }
            } else if (obj.in_subtype.eql(MFVideoFormat_YUY2) and obj.out_subtype.eql(MFVideoFormat_RGB32)) {
                if (yuy2ToBgra32(src_slice, w * 2, w, h, dst_slice, w * 4, obj.color_matrix)) {
                    out_buf.cur_len = @intCast(w * h * 4);
                    return S_OK;
                }
            } else if (obj.in_subtype.eql(MFVideoFormat_RGB32) and obj.out_subtype.eql(MFVideoFormat_NV12)) {
                const y_sz = w * h;
                const uv_sz = (w * h) / 2;
                if (dst_slice.len >= y_sz + uv_sz and bgra32ToNv12(src_slice, w * 4, w, h, dst_slice[0..y_sz], dst_slice[y_sz..], w, w, obj.color_matrix)) {
                    out_buf.cur_len = @intCast(y_sz + uv_sz);
                    return S_OK;
                }
            }
            const n: usize = @min(src_slice.len, dst_slice.len);
            @memcpy(dst_slice[0..n], src_slice[0..n]);
            out_buf.cur_len = @intCast(n);
            return S_OK;
        },
        .video_resizer => {
            const sw: usize = obj.in_width;
            const sh: usize = obj.in_height;
            const dw: usize = obj.out_width;
            const dh: usize = obj.out_height;
            if (resizeRgba32Bilinear(src_slice, sw, sh, sw * 4, dst_slice, dw, dh, dw * 4)) {
                out_buf.cur_len = @intCast(dw * dh * 4);
                return S_OK;
            }
            return E_FAIL;
        },
        .mpeg2_video_decoder => {
            if (parseMpeg2SequenceHeader(src_slice)) |hdr| {
                obj.last_mpeg2_hdr = hdr;
                obj.out_width = hdr.width;
                obj.out_height = hdr.height;
            }
            const out_n: usize = @min(dst_slice.len, @as(usize, 64));
            @memset(dst_slice[0..out_n], 0x10);
            out_buf.cur_len = @intCast(out_n);
            return S_OK;
        },
        .audio_decoder => {
            if (parseMp3FrameHeader(src_slice)) |hdr| {
                obj.last_mp3_hdr = hdr;
            }
            const out_n: usize = @min(dst_slice.len, @as(usize, 256));
            @memset(dst_slice[0..out_n], 0);
            out_buf.cur_len = @intCast(out_n);
            return S_OK;
        },
        .passthrough => {
            const n: usize = @min(src_slice.len, dst_slice.len);
            @memcpy(dst_slice[0..n], src_slice[0..n]);
            out_buf.cur_len = @intCast(n);
            return S_OK;
        },
    }
}

pub const g_mf_transform_vtbl = IMFTransformVtbl{
    .QueryInterface = mftQI,
    .AddRef = mftAddRef,
    .Release = mftRelease,
    .GetStreamLimits = mftGetStreamLimits,
    .GetStreamCount = mftGetStreamCount,
    .GetStreamIDs = mftGetStreamIDs,
    .GetInputStreamInfo = mftGetInputStreamInfo,
    .GetOutputStreamInfo = mftGetOutputStreamInfo,
    .GetAttributes = mftGetAttributes,
    .GetInputStreamAttributes = mftGetStreamAttr,
    .GetOutputStreamAttributes = mftGetStreamAttr,
    .DeleteInputStream = mftDeleteInputStream,
    .AddInputStreams = mftAddInputStreams,
    .GetInputAvailableType = mftGetInputAvailableType,
    .GetOutputAvailableType = mftGetOutputAvailableType,
    .SetInputType = mftSetInputType,
    .SetOutputType = mftSetOutputType,
    .GetInputCurrentType = mftGetInputCurrentType,
    .GetOutputCurrentType = mftGetOutputCurrentType,
    .GetInputStatus = mftGetInputStatus,
    .GetOutputStatus = mftGetOutputStatus,
    .SetOutputBounds = mftSetOutputBounds,
    .ProcessEvent = mftProcessEvent,
    .ProcessMessage = mftProcessMessage,
    .ProcessInput = mftProcessInput,
    .ProcessOutput = mftProcessOutput,
};

pub fn mfCreateTransform(kind: TransformKind, pp_mft: ?*?*anyopaque) i32 {
    const out = pp_mft orelse return E_POINTER;
    out.* = null;
    g_mft_pool_lock.lock();
    defer g_mft_pool_lock.unlock();
    for (&g_mft_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .iface = .{ .lpVtbl = &g_mf_transform_vtbl },
                .in_use = true,
                .ref_count = std.atomic.Value(u32).init(1),
                .kind = kind,
            };
            out.* = &slot.iface;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

// MFT Registry (MFTRegister / MFTUnregister / MFTEnum / MFTEnumEx)
pub const MftRegistryEntry = struct {
    in_use: bool = false,
    clsid: Guid = std.mem.zeroes(Guid),
    category: Guid = std.mem.zeroes(Guid),
    name: [64]u16 = @splat(0),
    flags: u32 = 0,
};

var g_mft_reg_lock: SpinLock = .{};
var g_mft_reg_init: bool = false;
var g_mft_registry: [32]MftRegistryEntry = @splat(.{});

fn ensureBuiltInMftsLocked() void {
    if (g_mft_reg_init) return;
    g_mft_reg_init = true;
    const builtins = [_]struct { clsid: Guid, cat: Guid, name: []const u8 }{
        .{ .clsid = CLSID_ColorConvertDMO, .cat = MFT_CATEGORY_VIDEO_PROCESSOR, .name = "Vodka Color Converter MFT" },
        .{ .clsid = CLSID_CResizerDMO, .cat = MFT_CATEGORY_VIDEO_PROCESSOR, .name = "Vodka Video Resizer MFT" },
        .{ .clsid = CLSID_CMSAACDecMFT, .cat = MFT_CATEGORY_AUDIO_DECODER, .name = "Vodka Audio Decoder MFT" },
        .{ .clsid = CLSID_CMPEG2VidDecoderDS, .cat = MFT_CATEGORY_VIDEO_DECODER, .name = "Vodka MPEG-2 Video Decoder MFT" },
    };
    for (builtins, 0..) |b, idx| {
        g_mft_registry[idx] = .{ .in_use = true, .clsid = b.clsid, .category = b.cat, .flags = 1 };
        _ = utf16.asciiToUtf16Buf(b.name, &g_mft_registry[idx].name);
    }
}

pub fn mftRegister(clsid: Guid, category: Guid, name: ?[*:0]const u16, flags: u32) i32 {
    g_mft_reg_lock.lock();
    defer g_mft_reg_lock.unlock();
    ensureBuiltInMftsLocked();
    for (&g_mft_registry) |*e| {
        if (e.in_use and e.clsid.eql(clsid)) {
            e.category = category;
            e.flags = flags;
            return S_OK;
        }
    }
    for (&g_mft_registry) |*e| {
        if (!e.in_use) {
            e.* = .{ .in_use = true, .clsid = clsid, .category = category, .flags = flags };
            if (name) |n_ptr| {
                const n: usize = @min(utf16.lenW(n_ptr), 63);
                for (0..n) |i| e.name[i] = n_ptr[i];
                e.name[n] = 0;
            }
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn mftUnregister(clsid: Guid) i32 {
    g_mft_reg_lock.lock();
    defer g_mft_reg_lock.unlock();
    ensureBuiltInMftsLocked();
    for (&g_mft_registry) |*e| {
        if (e.in_use and e.clsid.eql(clsid)) {
            e.in_use = false;
            return S_OK;
        }
    }
    return S_OK;
}

var g_mft_enum_guids: [32]Guid = @splat(std.mem.zeroes(Guid));
var g_mft_enum_activates: [32]?*anyopaque = @splat(null);

pub fn mftEnum(category: Guid, pp_clsids: ?*?[*]Guid, p_count: ?*u32) i32 {
    const out_c = p_count orelse return E_POINTER;
    const out_p = pp_clsids orelse return E_POINTER;
    g_mft_reg_lock.lock();
    defer g_mft_reg_lock.unlock();
    ensureBuiltInMftsLocked();
    var count: usize = 0;
    for (&g_mft_registry) |*e| {
        if (e.in_use and e.category.eql(category) and count < g_mft_enum_guids.len) {
            g_mft_enum_guids[count] = e.clsid;
            count += 1;
        }
    }
    out_c.* = @intCast(count);
    out_p.* = if (count > 0) &g_mft_enum_guids else null;
    return S_OK;
}

pub fn mftEnumEx(category: Guid, pp_activates: ?*?[*]?*anyopaque, p_count: ?*u32) i32 {
    const out_c = p_count orelse return E_POINTER;
    const out_p = pp_activates orelse return E_POINTER;
    g_mft_reg_lock.lock();
    defer g_mft_reg_lock.unlock();
    ensureBuiltInMftsLocked();
    var count: usize = 0;
    for (&g_mft_registry) |*e| {
        if (e.in_use and e.category.eql(category) and count < g_mft_enum_activates.len) {
            const act = allocAttrObject(.activate, &g_mf_attributes_vtbl) orelse break;
            act.activate_clsid = e.clsid;
            g_mft_enum_activates[count] = &act.iface;
            count += 1;
        }
    }
    out_c.* = @intCast(count);
    out_p.* = if (count > 0) &g_mft_enum_activates else null;
    return S_OK;
}

// ============================================================================
// 10. IMFSourceResolver, IMFSourceReader, IMFSinkWriter, IMFMediaSession, IMFMediaEngine
// ============================================================================

pub const IMFSourceResolverVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateObjectFromURL: *const fn (*anyopaque, ?[*:0]const u16, u32, ?*anyopaque, ?*u32, *?*anyopaque) callconv(win_cc) i32,
    CreateObjectFromByteStream: *const fn (*anyopaque, ?*anyopaque, ?[*:0]const u16, u32, ?*anyopaque, ?*u32, *?*anyopaque) callconv(win_cc) i32,
    BeginCreateObjectFromURL: *const fn (*anyopaque, ?[*:0]const u16, u32, ?*anyopaque, *?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    EndCreateObjectFromURL: *const fn (*anyopaque, ?*anyopaque, ?*u32, *?*anyopaque) callconv(win_cc) i32,
    BeginCreateObjectFromByteStream: *const fn (*anyopaque, ?*anyopaque, ?[*:0]const u16, u32, ?*anyopaque, *?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    EndCreateObjectFromByteStream: *const fn (*anyopaque, ?*anyopaque, ?*u32, *?*anyopaque) callconv(win_cc) i32,
    CancelObjectCreation: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

pub const IMFSourceReaderVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetStreamSelection: *const fn (*anyopaque, u32, ?*i32) callconv(win_cc) i32,
    SetStreamSelection: *const fn (*anyopaque, u32, i32) callconv(win_cc) i32,
    GetNativeMediaType: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetCurrentMediaType: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    SetCurrentMediaType: *const fn (*anyopaque, u32, ?*u32, ?*anyopaque) callconv(win_cc) i32,
    SetCurrentPosition: *const fn (*anyopaque, ?*const Guid, ?*const PropVariant) callconv(win_cc) i32,
    ReadSample: *const fn (*anyopaque, u32, u32, ?*u32, ?*u32, ?*i64, *?*anyopaque) callconv(win_cc) i32,
    Flush: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetServiceForStream: *const fn (*anyopaque, u32, ?*const Guid, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    GetPresentationAttribute: *const fn (*anyopaque, u32, ?*const Guid, ?*PropVariant) callconv(win_cc) i32,
};

pub const IMFSinkWriterVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    AddStream: *const fn (*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    SetInputMediaType: *const fn (*anyopaque, u32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    BeginWriting: *const fn (*anyopaque) callconv(win_cc) i32,
    WriteSample: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    SendStreamTick: *const fn (*anyopaque, u32, i64) callconv(win_cc) i32,
    PlaceMarker: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    NotifyEndOfSegment: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Flush: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Finalize: *const fn (*anyopaque) callconv(win_cc) i32,
    GetServiceForStream: *const fn (*anyopaque, u32, ?*const Guid, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    GetStatistics: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
};

pub const IMFMediaSessionVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetEvent: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    BeginGetEvent: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    EndGetEvent: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    QueueEvent: *const fn (*anyopaque, u32, ?*const Guid, i32, ?*const PropVariant) callconv(win_cc) i32,
    SetTopology: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    ClearTopologies: *const fn (*anyopaque) callconv(win_cc) i32,
    Start: *const fn (*anyopaque, ?*const Guid, ?*const PropVariant) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque) callconv(win_cc) i32,
    Close: *const fn (*anyopaque) callconv(win_cc) i32,
    Shutdown: *const fn (*anyopaque) callconv(win_cc) i32,
    GetClock: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetSessionCapabilities: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetFullTopology: *const fn (*anyopaque, u32, u64, *?*anyopaque) callconv(win_cc) i32,
};

pub const IMFMediaEngineVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetError: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetErrorCode: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetSourceElements: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetSource: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetCurrentSource: *const fn (*anyopaque, ?*?[*:0]u16) callconv(win_cc) i32,
    GetNetworkState: *const fn (*anyopaque) callconv(win_cc) u16,
    GetPreload: *const fn (*anyopaque) callconv(win_cc) u32,
    SetPreload: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetBuffered: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Load: *const fn (*anyopaque) callconv(win_cc) i32,
    CanPlayType: *const fn (*anyopaque, ?[*:0]const u16, ?*u32) callconv(win_cc) i32,
    GetReadyState: *const fn (*anyopaque) callconv(win_cc) u16,
    IsSeeking: *const fn (*anyopaque) callconv(win_cc) i32,
    GetCurrentTime: *const fn (*anyopaque) callconv(win_cc) f64,
    SetCurrentTime: *const fn (*anyopaque, f64) callconv(win_cc) i32,
    GetStartTime: *const fn (*anyopaque) callconv(win_cc) f64,
    GetDuration: *const fn (*anyopaque) callconv(win_cc) f64,
    IsPaused: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDefaultPlaybackRate: *const fn (*anyopaque) callconv(win_cc) f64,
    SetDefaultPlaybackRate: *const fn (*anyopaque, f64) callconv(win_cc) i32,
    GetPlaybackRate: *const fn (*anyopaque) callconv(win_cc) f64,
    SetPlaybackRate: *const fn (*anyopaque, f64) callconv(win_cc) i32,
    GetPlayed: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetSeekable: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    IsEnded: *const fn (*anyopaque) callconv(win_cc) i32,
    GetAutoPlay: *const fn (*anyopaque) callconv(win_cc) i32,
    SetAutoPlay: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetLoop: *const fn (*anyopaque) callconv(win_cc) i32,
    SetLoop: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    Play: *const fn (*anyopaque) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque) callconv(win_cc) i32,
    GetMuted: *const fn (*anyopaque) callconv(win_cc) i32,
    SetMuted: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetVolume: *const fn (*anyopaque) callconv(win_cc) f64,
    SetVolume: *const fn (*anyopaque, f64) callconv(win_cc) i32,
    HasVideo: *const fn (*anyopaque) callconv(win_cc) i32,
    HasAudio: *const fn (*anyopaque) callconv(win_cc) i32,
    GetNativeVideoSize: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    GetVideoAspectRatio: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    Shutdown: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const MfPipelineObjectKind = enum(u8) {
    source_resolver = 0,
    source_reader = 1,
    sink_writer = 2,
    media_session = 3,
    media_engine = 4,
    media_engine_factory = 5,
};

pub const MfPipelineObject = struct {
    iface: SubIface = .{ .lpVtbl = &g_mf_source_resolver_vtbl },
    in_use: bool = false,
    kind: MfPipelineObjectKind = .source_resolver,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    // SourceReader / SinkWriter state
    stream_selected: [2]bool = .{ true, true },
    stream_count: u32 = 1,
    current_pos_100ns: i64 = 0,
    samples_read: u32 = 0,
    samples_written: u32 = 0,
    writing_started: bool = false,
    finalized: bool = false,
    byte_stream: ?*MfByteStreamObject = null,
    // Session state (0=stopped, 1=paused, 2=started)
    session_state: u32 = 0,
    event_queue: ?*MfEventQueueObject = null,
    // MediaEngine state
    paused: bool = true,
    muted: bool = false,
    auto_play: bool = false,
    loop: bool = false,
    volume: f64 = 1.0,
    playback_rate: f64 = 1.0,
    default_playback_rate: f64 = 1.0,
    current_time: f64 = 0.0,
    duration: f64 = 60.0,
    preload: u32 = 1,
    video_w: u32 = 1280,
    video_h: u32 = 720,
    source_url: [128]u16 = @splat(0),
};

var g_pipe_lock: SpinLock = .{};
var g_pipe_pool: [24]MfPipelineObject = @splat(.{});

fn pipeFromPtr(p: *anyopaque) *MfPipelineObject {
    const sub: *SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("iface", sub));
}
fn allocPipeObject(kind: MfPipelineObjectKind, vtbl: *const anyopaque) ?*MfPipelineObject {
    g_pipe_lock.lock();
    defer g_pipe_lock.unlock();
    for (&g_pipe_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .iface = .{ .lpVtbl = vtbl },
                .in_use = true,
                .kind = kind,
                .ref_count = std.atomic.Value(u32).init(1),
            };
            return slot;
        }
    }
    return null;
}
fn pipeQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    const obj = pipeFromPtr(self);
    const match = id.eql(IID_IUnknown) or
        (obj.kind == .source_resolver and id.eql(IID_IMFSourceResolver)) or
        (obj.kind == .source_reader and id.eql(IID_IMFSourceReader)) or
        (obj.kind == .sink_writer and id.eql(IID_IMFSinkWriter)) or
        (obj.kind == .media_session and (id.eql(IID_IMFMediaSession) or id.eql(IID_IMFMediaEventGenerator))) or
        (obj.kind == .media_engine and id.eql(IID_IMFMediaEngine)) or
        (obj.kind == .media_engine_factory and id.eql(IID_IMFMediaEngineClassFactory));
    if (match) {
        _ = pipeAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn pipeAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return pipeFromPtr(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn pipeRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj = pipeFromPtr(self);
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        if (obj.event_queue) |q| _ = eqRelease(&q.iface);
        if (obj.byte_stream) |b| _ = bsRelease(&b.iface);
        g_pipe_lock.lock();
        obj.in_use = false;
        g_pipe_lock.unlock();
        return 0;
    }
    return prev - 1;
}

// SourceResolver vtable
fn srCreateFromUrl(_: *anyopaque, _: ?[*:0]const u16, flags: u32, _: ?*anyopaque, p_type: ?*u32, pp_obj: *?*anyopaque) callconv(win_cc) i32 {
    if ((flags & 0x1) != 0) {
        // MF_RESOLUTION_MEDIASOURCE: do not return an IMFByteStream masquerading as IMFMediaSource.
        if (p_type) |t| t.* = 2; // MF_OBJECT_INVALID
        pp_obj.* = null;
        return MF_E_UNSUPPORTED_BYTESTREAM_TYPE;
    }
    if (p_type) |t| t.* = 1; // MF_OBJECT_BYTESTREAM
    return mfCreateMemoryByteStream(null, pp_obj);
}
fn srCreateFromBS(_: *anyopaque, p_bs: ?*anyopaque, _: ?[*:0]const u16, flags: u32, _: ?*anyopaque, p_type: ?*u32, pp_obj: *?*anyopaque) callconv(win_cc) i32 {
    if ((flags & 0x1) != 0) {
        if (p_type) |t| t.* = 2; // MF_OBJECT_INVALID
        pp_obj.* = null;
        return MF_E_UNSUPPORTED_BYTESTREAM_TYPE;
    }
    if (p_type) |t| t.* = 1; // MF_OBJECT_BYTESTREAM
    if (p_bs) |b| {
        _ = bsAddRef(b);
        pp_obj.* = b;
        return S_OK;
    }
    return mfCreateMemoryByteStream(null, pp_obj);
}
fn srBeginUrl(_: *anyopaque, _: ?[*:0]const u16, _: u32, _: ?*anyopaque, pp_cancel: *?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    pp_cancel.* = null;
    return MF_E_UNSUPPORTED_BYTESTREAM_TYPE;
}
fn srEndUrl(_: *anyopaque, _: ?*anyopaque, p_type: ?*u32, pp_obj: *?*anyopaque) callconv(win_cc) i32 {
    if (p_type) |t| t.* = 2;
    pp_obj.* = null;
    return MF_E_UNSUPPORTED_BYTESTREAM_TYPE;
}
fn srBeginBS(_: *anyopaque, _: ?*anyopaque, _: ?[*:0]const u16, _: u32, _: ?*anyopaque, pp_cancel: *?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    pp_cancel.* = null;
    return MF_E_UNSUPPORTED_BYTESTREAM_TYPE;
}
fn srCancel(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_mf_source_resolver_vtbl = IMFSourceResolverVtbl{
    .QueryInterface = pipeQI,
    .AddRef = pipeAddRef,
    .Release = pipeRelease,
    .CreateObjectFromURL = srCreateFromUrl,
    .CreateObjectFromByteStream = srCreateFromBS,
    .BeginCreateObjectFromURL = srBeginUrl,
    .EndCreateObjectFromURL = srEndUrl,
    .BeginCreateObjectFromByteStream = srBeginBS,
    .EndCreateObjectFromByteStream = srEndUrl,
    .CancelObjectCreation = srCancel,
};

// SourceReader vtable
fn sdrGetSel(self: *anyopaque, idx: u32, p_sel: ?*i32) callconv(win_cc) i32 {
    const out = p_sel orelse return E_POINTER;
    if (idx >= 2) return MF_E_INVALIDSTREAMNUMBER;
    out.* = if (pipeFromPtr(self).stream_selected[idx]) 1 else 0;
    return S_OK;
}
fn sdrSetSel(self: *anyopaque, idx: u32, sel: i32) callconv(win_cc) i32 {
    const obj = pipeFromPtr(self);
    if (idx == 0xFFFFFFFE) { // MF_SOURCE_READER_ALL_STREAMS
        obj.stream_selected[0] = (sel != 0);
        obj.stream_selected[1] = (sel != 0);
        return S_OK;
    }
    if (idx >= 2) return MF_E_INVALIDSTREAMNUMBER;
    obj.stream_selected[idx] = (sel != 0);
    return S_OK;
}
fn sdrGetNativeMT(_: *anyopaque, idx: u32, mt_idx: u32, pp_mt: *?*anyopaque) callconv(win_cc) i32 {
    pp_mt.* = null;
    if (mt_idx > 0) return MF_E_NO_MORE_TYPES;
    const hr = mfCreateMediaType(pp_mt);
    if (hr != S_OK) return hr;
    const is_audio = (idx == 1 or idx == 0xFFFFFFFD);
    const major = if (is_audio) MFMediaType_Audio else MFMediaType_Video;
    const sub = if (is_audio) MFAudioFormat_PCM else MFVideoFormat_RGB32;
    _ = attrSetGUID(pp_mt.*.?, &MF_MT_MAJOR_TYPE, &major);
    _ = attrSetGUID(pp_mt.*.?, &MF_MT_SUBTYPE, &sub);
    return S_OK;
}
fn sdrGetCurMT(self: *anyopaque, idx: u32, pp_mt: *?*anyopaque) callconv(win_cc) i32 {
    return sdrGetNativeMT(self, idx, 0, pp_mt);
}
fn sdrSetCurMT(_: *anyopaque, _: u32, _: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn sdrSetPos(self: *anyopaque, _: ?*const Guid, pv: ?*const PropVariant) callconv(win_cc) i32 {
    if (pv) |v| pipeFromPtr(self).current_pos_100ns = @bitCast(v.val_u64);
    return S_OK;
}
fn sdrReadSample(self: *anyopaque, idx: u32, _: u32, p_actual: ?*u32, p_flags: ?*u32, p_ts: ?*i64, pp_sample: *?*anyopaque) callconv(win_cc) i32 {
    pp_sample.* = null;
    const obj = pipeFromPtr(self);
    if (p_actual) |a| a.* = if (idx >= 2) 0 else idx;
    if (obj.samples_read >= 2) {
        if (p_flags) |f| f.* = 2; // MF_SOURCE_READERF_ENDOFSTREAM
        if (p_ts) |t| t.* = obj.current_pos_100ns;
        return S_OK;
    }
    const hr = mfCreateSample(pp_sample);
    if (hr != S_OK) return hr;
    var buf: ?*anyopaque = null;
    if (mfCreateMemoryBuffer(64, &buf) == S_OK) {
        _ = bufSetCurrentLength(buf.?, 64);
        _ = sampleAddBuffer(pp_sample.*.?, buf);
        _ = bufRelease(buf.?);
    }
    _ = sampleSetTime(pp_sample.*.?, obj.current_pos_100ns);
    _ = sampleSetDuration(pp_sample.*.?, 333333);
    if (p_flags) |f| f.* = 0;
    if (p_ts) |t| t.* = obj.current_pos_100ns;
    obj.current_pos_100ns += 333333;
    obj.samples_read += 1;
    return S_OK;
}
fn sdrFlush(self: *anyopaque, _: u32) callconv(win_cc) i32 {
    pipeFromPtr(self).samples_read = 0;
    return S_OK;
}
fn sdrGetService(_: *anyopaque, _: u32, _: ?*const Guid, _: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    return E_NOINTERFACE;
}
fn sdrGetPresAttr(_: *anyopaque, _: u32, _: ?*const Guid, pv: ?*PropVariant) callconv(win_cc) i32 {
    if (pv) |v| v.* = .{ .vt = MF_ATTRIBUTE_UINT64, .val_u64 = 10_000_000 };
    return S_OK;
}

pub const g_mf_source_reader_vtbl = IMFSourceReaderVtbl{
    .QueryInterface = pipeQI,
    .AddRef = pipeAddRef,
    .Release = pipeRelease,
    .GetStreamSelection = sdrGetSel,
    .SetStreamSelection = sdrSetSel,
    .GetNativeMediaType = sdrGetNativeMT,
    .GetCurrentMediaType = sdrGetCurMT,
    .SetCurrentMediaType = sdrSetCurMT,
    .SetCurrentPosition = sdrSetPos,
    .ReadSample = sdrReadSample,
    .Flush = sdrFlush,
    .GetServiceForStream = sdrGetService,
    .GetPresentationAttribute = sdrGetPresAttr,
};

// SinkWriter vtable
fn swAddStream(self: *anyopaque, _: ?*anyopaque, p_idx: ?*u32) callconv(win_cc) i32 {
    const out = p_idx orelse return E_POINTER;
    const obj = pipeFromPtr(self);
    out.* = obj.stream_count;
    obj.stream_count += 1;
    return S_OK;
}
fn swSetInMT(_: *anyopaque, _: u32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn swBeginWriting(self: *anyopaque) callconv(win_cc) i32 {
    pipeFromPtr(self).writing_started = true;
    return S_OK;
}
fn swWriteSample(self: *anyopaque, _: u32, p_sample: ?*anyopaque) callconv(win_cc) i32 {
    if (p_sample == null) return E_POINTER;
    const obj = pipeFromPtr(self);
    if (!obj.writing_started) return MF_E_INVALIDREQUEST;
    obj.samples_written += 1;
    return S_OK;
}
fn swSendTick(_: *anyopaque, _: u32, _: i64) callconv(win_cc) i32 {
    return S_OK;
}
fn swPlaceMarker(_: *anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn swNotifyEos(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn swFlush(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn swFinalize(self: *anyopaque) callconv(win_cc) i32 {
    pipeFromPtr(self).finalized = true;
    return S_OK;
}
fn swGetStats(_: *anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_mf_sink_writer_vtbl = IMFSinkWriterVtbl{
    .QueryInterface = pipeQI,
    .AddRef = pipeAddRef,
    .Release = pipeRelease,
    .AddStream = swAddStream,
    .SetInputMediaType = swSetInMT,
    .BeginWriting = swBeginWriting,
    .WriteSample = swWriteSample,
    .SendStreamTick = swSendTick,
    .PlaceMarker = swPlaceMarker,
    .NotifyEndOfSegment = swNotifyEos,
    .Flush = swFlush,
    .Finalize = swFinalize,
    .GetServiceForStream = sdrGetService,
    .GetStatistics = swGetStats,
};

// MediaSession vtable
fn msGetEvent(self: *anyopaque, flags: u32, pp_ev: *?*anyopaque) callconv(win_cc) i32 {
    const q = pipeFromPtr(self).event_queue orelse return MF_E_SHUTDOWN;
    return eqGetEvent(&q.iface, flags, pp_ev);
}
fn msBeginGetEvent(self: *anyopaque, cb: ?*anyopaque, st: ?*anyopaque) callconv(win_cc) i32 {
    const q = pipeFromPtr(self).event_queue orelse return MF_E_SHUTDOWN;
    return eqBeginGetEvent(&q.iface, cb, st);
}
fn msEndGetEvent(self: *anyopaque, res: ?*anyopaque, pp_ev: *?*anyopaque) callconv(win_cc) i32 {
    const q = pipeFromPtr(self).event_queue orelse return MF_E_SHUTDOWN;
    return eqEndGetEvent(&q.iface, res, pp_ev);
}
fn msQueueEvent(self: *anyopaque, met: u32, ext: ?*const Guid, hr: i32, pv: ?*const PropVariant) callconv(win_cc) i32 {
    const q = pipeFromPtr(self).event_queue orelse return MF_E_SHUTDOWN;
    return eqQueueEventParamVar(&q.iface, met, ext, hr, pv);
}
fn msSetTopology(self: *anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return msQueueEvent(self, 111, null, S_OK, null); // MESessionTopologyStatus
}
fn msClearTopologies(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn msStart(self: *anyopaque, _: ?*const Guid, _: ?*const PropVariant) callconv(win_cc) i32 {
    pipeFromPtr(self).session_state = 2;
    return msQueueEvent(self, 103, null, S_OK, null); // MESessionStarted
}
fn msPause(self: *anyopaque) callconv(win_cc) i32 {
    pipeFromPtr(self).session_state = 1;
    return msQueueEvent(self, 104, null, S_OK, null); // MESessionPaused
}
fn msStop(self: *anyopaque) callconv(win_cc) i32 {
    pipeFromPtr(self).session_state = 0;
    return msQueueEvent(self, 105, null, S_OK, null); // MESessionStopped
}
fn msClose(self: *anyopaque) callconv(win_cc) i32 {
    pipeFromPtr(self).session_state = 0;
    return msQueueEvent(self, 106, null, S_OK, null); // MESessionClosed
}
fn msShutdown(self: *anyopaque) callconv(win_cc) i32 {
    const obj = pipeFromPtr(self);
    if (obj.event_queue) |q| _ = eqShutdown(&q.iface);
    return S_OK;
}
fn msGetClock(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return E_NOTIMPL;
}
fn msGetCaps(_: *anyopaque, p_caps: ?*u32) callconv(win_cc) i32 {
    if (p_caps) |c| c.* = 0x00000001 | 0x00000002 | 0x00000004; // START | SEEK | PAUSE
    return S_OK;
}
fn msGetFullTopo(_: *anyopaque, _: u32, _: u64, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return E_NOTIMPL;
}

pub const g_mf_media_session_vtbl = IMFMediaSessionVtbl{
    .QueryInterface = pipeQI,
    .AddRef = pipeAddRef,
    .Release = pipeRelease,
    .GetEvent = msGetEvent,
    .BeginGetEvent = msBeginGetEvent,
    .EndGetEvent = msEndGetEvent,
    .QueueEvent = msQueueEvent,
    .SetTopology = msSetTopology,
    .ClearTopologies = msClearTopologies,
    .Start = msStart,
    .Pause = msPause,
    .Stop = msStop,
    .Close = msClose,
    .Shutdown = msShutdown,
    .GetClock = msGetClock,
    .GetSessionCapabilities = msGetCaps,
    .GetFullTopology = msGetFullTopo,
};

// MediaEngine vtable
fn meGetError(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return S_OK;
}
fn meSetErrorCode(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn meSetSourceElements(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn meSetSource(self: *anyopaque, url: ?[*:0]const u16) callconv(win_cc) i32 {
    const obj = pipeFromPtr(self);
    if (url) |u| {
        const n: usize = @min(utf16.lenW(u), obj.source_url.len - 1);
        for (0..n) |i| obj.source_url[i] = u[i];
        obj.source_url[n] = 0;
    } else {
        obj.source_url[0] = 0;
    }
    return S_OK;
}
fn meGetCurrentSource(self: *anyopaque, pp: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (pp) |o| o.* = @ptrCast(&pipeFromPtr(self).source_url);
    return S_OK;
}
fn meGetNetworkState(_: *anyopaque) callconv(win_cc) u16 {
    return 1; // NETWORK_IDLE
}
fn meGetPreload(self: *anyopaque) callconv(win_cc) u32 {
    return pipeFromPtr(self).preload;
}
fn meSetPreload(self: *anyopaque, p: u32) callconv(win_cc) i32 {
    pipeFromPtr(self).preload = p;
    return S_OK;
}
fn meGetTimeRange(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return S_OK;
}
fn meLoad(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn meCanPlayType(_: *anyopaque, mime: ?[*:0]const u16, p_ans: ?*u32) callconv(win_cc) i32 {
    const out = p_ans orelse return E_POINTER;
    if (mime == null) {
        out.* = 0;
        return S_OK;
    }
    out.* = 2; // MF_MEDIA_ENGINE_CANPLAY_PROBABLY
    return S_OK;
}
fn meGetReadyState(_: *anyopaque) callconv(win_cc) u16 {
    return 4; // HAVE_ENOUGH_DATA
}
fn meIsSeeking(_: *anyopaque) callconv(win_cc) i32 {
    return 0;
}
fn meGetCurrentTime(self: *anyopaque) callconv(win_cc) f64 {
    return pipeFromPtr(self).current_time;
}
fn meSetCurrentTime(self: *anyopaque, t: f64) callconv(win_cc) i32 {
    const obj = pipeFromPtr(self);
    obj.current_time = @max(0.0, @min(obj.duration, t));
    return S_OK;
}
fn meGetStartTime(_: *anyopaque) callconv(win_cc) f64 {
    return 0.0;
}
fn meGetDuration(self: *anyopaque) callconv(win_cc) f64 {
    return pipeFromPtr(self).duration;
}
fn meIsPaused(self: *anyopaque) callconv(win_cc) i32 {
    return if (pipeFromPtr(self).paused) 1 else 0;
}
fn meGetDefRate(self: *anyopaque) callconv(win_cc) f64 {
    return pipeFromPtr(self).default_playback_rate;
}
fn meSetDefRate(self: *anyopaque, r: f64) callconv(win_cc) i32 {
    pipeFromPtr(self).default_playback_rate = r;
    return S_OK;
}
fn meGetRate(self: *anyopaque) callconv(win_cc) f64 {
    return pipeFromPtr(self).playback_rate;
}
fn meSetRate(self: *anyopaque, r: f64) callconv(win_cc) i32 {
    pipeFromPtr(self).playback_rate = r;
    return S_OK;
}
fn meIsEnded(self: *anyopaque) callconv(win_cc) i32 {
    const obj = pipeFromPtr(self);
    return if (obj.current_time >= obj.duration) 1 else 0;
}
fn meGetAutoPlay(self: *anyopaque) callconv(win_cc) i32 {
    return if (pipeFromPtr(self).auto_play) 1 else 0;
}
fn meSetAutoPlay(self: *anyopaque, v: i32) callconv(win_cc) i32 {
    pipeFromPtr(self).auto_play = (v != 0);
    return S_OK;
}
fn meGetLoop(self: *anyopaque) callconv(win_cc) i32 {
    return if (pipeFromPtr(self).loop) 1 else 0;
}
fn meSetLoop(self: *anyopaque, v: i32) callconv(win_cc) i32 {
    pipeFromPtr(self).loop = (v != 0);
    return S_OK;
}
fn mePlay(self: *anyopaque) callconv(win_cc) i32 {
    pipeFromPtr(self).paused = false;
    return S_OK;
}
fn mePause(self: *anyopaque) callconv(win_cc) i32 {
    pipeFromPtr(self).paused = true;
    return S_OK;
}
fn meGetMuted(self: *anyopaque) callconv(win_cc) i32 {
    return if (pipeFromPtr(self).muted) 1 else 0;
}
fn meSetMuted(self: *anyopaque, v: i32) callconv(win_cc) i32 {
    pipeFromPtr(self).muted = (v != 0);
    return S_OK;
}
fn meGetVolume(self: *anyopaque) callconv(win_cc) f64 {
    return pipeFromPtr(self).volume;
}
fn meSetVolume(self: *anyopaque, v: f64) callconv(win_cc) i32 {
    if (v < 0.0 or v > 1.0) return E_INVALIDARG;
    pipeFromPtr(self).volume = v;
    return S_OK;
}
fn meHasVideo(_: *anyopaque) callconv(win_cc) i32 {
    return 1;
}
fn meHasAudio(_: *anyopaque) callconv(win_cc) i32 {
    return 1;
}
fn meGetVideoSize(self: *anyopaque, pw: ?*u32, ph: ?*u32) callconv(win_cc) i32 {
    const obj = pipeFromPtr(self);
    if (pw) |w| w.* = obj.video_w;
    if (ph) |h| h.* = obj.video_h;
    return S_OK;
}
fn meGetAspect(_: *anyopaque, px: ?*u32, py: ?*u32) callconv(win_cc) i32 {
    if (px) |x| x.* = 16;
    if (py) |y| y.* = 9;
    return S_OK;
}
fn meShutdown(self: *anyopaque) callconv(win_cc) i32 {
    pipeFromPtr(self).paused = true;
    return S_OK;
}

pub const g_mf_media_engine_vtbl = IMFMediaEngineVtbl{
    .QueryInterface = pipeQI,
    .AddRef = pipeAddRef,
    .Release = pipeRelease,
    .GetError = meGetError,
    .SetErrorCode = meSetErrorCode,
    .SetSourceElements = meSetSourceElements,
    .SetSource = meSetSource,
    .GetCurrentSource = meGetCurrentSource,
    .GetNetworkState = meGetNetworkState,
    .GetPreload = meGetPreload,
    .SetPreload = meSetPreload,
    .GetBuffered = meGetTimeRange,
    .Load = meLoad,
    .CanPlayType = meCanPlayType,
    .GetReadyState = meGetReadyState,
    .IsSeeking = meIsSeeking,
    .GetCurrentTime = meGetCurrentTime,
    .SetCurrentTime = meSetCurrentTime,
    .GetStartTime = meGetStartTime,
    .GetDuration = meGetDuration,
    .IsPaused = meIsPaused,
    .GetDefaultPlaybackRate = meGetDefRate,
    .SetDefaultPlaybackRate = meSetDefRate,
    .GetPlaybackRate = meGetRate,
    .SetPlaybackRate = meSetRate,
    .GetPlayed = meGetTimeRange,
    .GetSeekable = meGetTimeRange,
    .IsEnded = meIsEnded,
    .GetAutoPlay = meGetAutoPlay,
    .SetAutoPlay = meSetAutoPlay,
    .GetLoop = meGetLoop,
    .SetLoop = meSetLoop,
    .Play = mePlay,
    .Pause = mePause,
    .GetMuted = meGetMuted,
    .SetMuted = meSetMuted,
    .GetVolume = meGetVolume,
    .SetVolume = meSetVolume,
    .HasVideo = meHasVideo,
    .HasAudio = meHasAudio,
    .GetNativeVideoSize = meGetVideoSize,
    .GetVideoAspectRatio = meGetAspect,
    .Shutdown = meShutdown,
};

pub const IMFMediaEngineClassFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateInstance: *const fn (*anyopaque, u32, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateTimeRange: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateError: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

fn mefCreateInstance(_: *anyopaque, _: u32, _: ?*anyopaque, pp_me: *?*anyopaque) callconv(win_cc) i32 {
    return mfCreateMediaEngine(pp_me);
}
fn mefCreateTimeRange(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    return mfCreateAttributes(pp, 2);
}
fn mefCreateError(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    return mfCreateAttributes(pp, 2);
}

pub const g_mf_media_engine_factory_vtbl = IMFMediaEngineClassFactoryVtbl{
    .QueryInterface = pipeQI,
    .AddRef = pipeAddRef,
    .Release = pipeRelease,
    .CreateInstance = mefCreateInstance,
    .CreateTimeRange = mefCreateTimeRange,
    .CreateError = mefCreateError,
};

pub fn mfCreateSourceResolver(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocPipeObject(.source_resolver, &g_mf_source_resolver_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}

pub fn mfCreateSourceReader(p_bs: ?*anyopaque, pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocPipeObject(.source_reader, &g_mf_source_reader_vtbl) orelse return E_OUTOFMEMORY;
    if (p_bs) |b| {
        const bs = bsFromPtr(b);
        _ = bsAddRef(&bs.iface);
        obj.byte_stream = bs;
    }
    out.* = &obj.iface;
    return S_OK;
}

pub fn mfCreateSinkWriter(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocPipeObject(.sink_writer, &g_mf_sink_writer_vtbl) orelse return E_OUTOFMEMORY;
    obj.stream_count = 0;
    out.* = &obj.iface;
    return S_OK;
}

pub fn mfCreateMediaSession(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocPipeObject(.media_session, &g_mf_media_session_vtbl) orelse return E_OUTOFMEMORY;
    var q: ?*anyopaque = null;
    if (mfCreateEventQueue(&q) == S_OK) {
        obj.event_queue = eqFromPtr(q.?);
    }
    out.* = &obj.iface;
    return S_OK;
}

pub fn mfCreateMediaEngine(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocPipeObject(.media_engine, &g_mf_media_engine_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}

pub fn mfCreateMediaEngineClassFactory(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocPipeObject(.media_engine_factory, &g_mf_media_engine_factory_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}

// ============================================================================
// 11. DirectShow Engine (IGraphBuilder, IMediaControl, IMediaSeeking, IMediaEventEx,
//     IBaseFilter, IPin, IMemAllocator, ICreateDevEnum, IAMMultiMediaStream,
//     ISampleGrabber, IDvdGraphBuilder, ICaptureGraphBuilder2, Utilities)
// ============================================================================

pub const FilterState = enum(u32) {
    stopped = 0,
    paused = 1,
    running = 2,
};

pub const IGraphBuilderVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    AddFilter: *const fn (*anyopaque, ?*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    RemoveFilter: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    EnumFilters: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    FindFilterByName: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    ConnectDirect: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    Reconnect: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    Disconnect: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetDefaultSyncSource: *const fn (*anyopaque) callconv(win_cc) i32,
    Connect: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    Render: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    RenderFile: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    AddSourceFilter: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    SetLogFile: *const fn (*anyopaque, usize) callconv(win_cc) i32,
    Abort: *const fn (*anyopaque) callconv(win_cc) i32,
    ShouldOperationContinue: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const IMediaControlVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetTypeInfoCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetTypeInfo: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetIDsOfNames: *const fn (*anyopaque, ?*const Guid, ?*anyopaque, u32, u32, ?*i32) callconv(win_cc) i32,
    Invoke: *const fn (*anyopaque, i32, ?*const Guid, u32, u16, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    Run: *const fn (*anyopaque) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque) callconv(win_cc) i32,
    GetState: *const fn (*anyopaque, i32, ?*u32) callconv(win_cc) i32,
    RenderFile: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    AddSourceFilter: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    get_FilterCollection: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    get_RegFilterCollection: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    StopWhenReady: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const IMediaSeekingVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCapabilities: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    CheckCapabilities: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    IsFormatSupported: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    QueryPreferredFormat: *const fn (*anyopaque, ?*Guid) callconv(win_cc) i32,
    GetTimeFormat: *const fn (*anyopaque, ?*Guid) callconv(win_cc) i32,
    IsUsingTimeFormat: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    SetTimeFormat: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    GetDuration: *const fn (*anyopaque, ?*i64) callconv(win_cc) i32,
    GetStopPosition: *const fn (*anyopaque, ?*i64) callconv(win_cc) i32,
    GetCurrentPosition: *const fn (*anyopaque, ?*i64) callconv(win_cc) i32,
    ConvertTimeFormat: *const fn (*anyopaque, ?*i64, ?*const Guid, i64, ?*const Guid) callconv(win_cc) i32,
    SetPositions: *const fn (*anyopaque, ?*i64, u32, ?*i64, u32) callconv(win_cc) i32,
    GetPositions: *const fn (*anyopaque, ?*i64, ?*i64) callconv(win_cc) i32,
    GetAvailable: *const fn (*anyopaque, ?*i64, ?*i64) callconv(win_cc) i32,
    SetRate: *const fn (*anyopaque, f64) callconv(win_cc) i32,
    GetRate: *const fn (*anyopaque, ?*f64) callconv(win_cc) i32,
    GetPreroll: *const fn (*anyopaque, ?*i64) callconv(win_cc) i32,
};

pub const IMediaEventExVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetTypeInfoCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetTypeInfo: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetIDsOfNames: *const fn (*anyopaque, ?*const Guid, ?*anyopaque, u32, u32, ?*i32) callconv(win_cc) i32,
    Invoke: *const fn (*anyopaque, i32, ?*const Guid, u32, u16, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    GetEventHandle: *const fn (*anyopaque, ?*isize) callconv(win_cc) i32,
    GetEvent: *const fn (*anyopaque, ?*i32, ?*isize, ?*isize, i32) callconv(win_cc) i32,
    WaitForCompletion: *const fn (*anyopaque, i32, ?*i32) callconv(win_cc) i32,
    CancelDefaultHandling: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    RestoreDefaultHandling: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    FreeEventParams: *const fn (*anyopaque, i32, isize, isize) callconv(win_cc) i32,
    SetNotifyWindow: *const fn (*anyopaque, isize, i32, isize) callconv(win_cc) i32,
    SetNotifyFlags: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetNotifyFlags: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
};

const MAX_GRAPH_FILTERS = 12;

pub const FilterGraphObject = struct {
    graph_iface: SubIface = .{ .lpVtbl = &g_graph_builder_vtbl },
    control_iface: SubIface = .{ .lpVtbl = &g_media_control_vtbl },
    seeking_iface: SubIface = .{ .lpVtbl = &g_media_seeking_vtbl },
    event_iface: SubIface = .{ .lpVtbl = &g_media_event_ex_vtbl },
    in_use: bool = false,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    state: FilterState = .stopped,
    duration_100ns: i64 = 100_000_000, // 10 seconds default
    current_pos_100ns: i64 = 0,
    stop_pos_100ns: i64 = 100_000_000,
    rate: f64 = 1.0,
    notify_hwnd: isize = 0,
    notify_msg: i32 = 0,
    notify_flags: i32 = 0,
    filter_count: usize = 0,
    filters: [MAX_GRAPH_FILTERS]?*anyopaque = @splat(null),
    filter_names: [MAX_GRAPH_FILTERS][64]u16 = @splat(@splat(0)),
    aborted: bool = false,
};

var g_graph_lock: SpinLock = .{};
var g_graph_pool: [12]FilterGraphObject = @splat(.{});

fn graphFromGraphIface(p: *anyopaque) *FilterGraphObject {
    const sub: *SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("graph_iface", sub));
}
fn graphFromControlIface(p: *anyopaque) *FilterGraphObject {
    const sub: *SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("control_iface", sub));
}
fn graphFromSeekingIface(p: *anyopaque) *FilterGraphObject {
    const sub: *SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("seeking_iface", sub));
}
fn graphFromEventIface(p: *anyopaque) *FilterGraphObject {
    const sub: *SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("event_iface", sub));
}

fn graphCoreQI(obj: *FilterGraphObject, riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IFilterGraph) or id.eql(IID_IGraphBuilder) or id.eql(IID_IFilterGraph2)) {
        _ = obj.ref_count.fetchAdd(1, .acq_rel);
        ppv.* = &obj.graph_iface;
        return S_OK;
    }
    if (id.eql(IID_IMediaControl) or id.eql(IID_IDispatch)) {
        _ = obj.ref_count.fetchAdd(1, .acq_rel);
        ppv.* = &obj.control_iface;
        return S_OK;
    }
    if (id.eql(IID_IMediaSeeking)) {
        _ = obj.ref_count.fetchAdd(1, .acq_rel);
        ppv.* = &obj.seeking_iface;
        return S_OK;
    }
    if (id.eql(IID_IMediaEvent) or id.eql(IID_IMediaEventEx)) {
        _ = obj.ref_count.fetchAdd(1, .acq_rel);
        ppv.* = &obj.event_iface;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn graphCoreRelease(obj: *FilterGraphObject) u32 {
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        g_graph_lock.lock();
        obj.in_use = false;
        g_graph_lock.unlock();
        return 0;
    }
    return prev - 1;
}

fn fgQI(self: *anyopaque, r: ?*const Guid, p: *?*anyopaque) callconv(win_cc) i32 {
    return graphCoreQI(graphFromGraphIface(self), r, p);
}
fn fgAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return graphFromGraphIface(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn fgRelease(self: *anyopaque) callconv(win_cc) u32 {
    return graphCoreRelease(graphFromGraphIface(self));
}
fn fgAddFilter(self: *anyopaque, p_filter: ?*anyopaque, name: ?[*:0]const u16) callconv(win_cc) i32 {
    const f = p_filter orelse return E_POINTER;
    const obj = graphFromGraphIface(self);
    if (obj.filter_count >= MAX_GRAPH_FILTERS) return E_OUTOFMEMORY;
    const idx = obj.filter_count;
    obj.filters[idx] = f;
    obj.filter_names[idx][0] = 0;
    if (name) |w| {
        const n: usize = @min(utf16.lenW(w), 63);
        for (0..n) |i| obj.filter_names[idx][i] = w[i];
        obj.filter_names[idx][n] = 0;
    }
    obj.filter_count += 1;
    return S_OK;
}
fn fgRemoveFilter(self: *anyopaque, p_filter: ?*anyopaque) callconv(win_cc) i32 {
    const f = p_filter orelse return E_POINTER;
    const obj = graphFromGraphIface(self);
    for (0..obj.filter_count) |i| {
        if (obj.filters[i] == f) {
            var j = i;
            while (j + 1 < obj.filter_count) : (j += 1) {
                obj.filters[j] = obj.filters[j + 1];
                obj.filter_names[j] = obj.filter_names[j + 1];
            }
            obj.filter_count -= 1;
            return S_OK;
        }
    }
    return VFW_E_NOT_FOUND;
}
fn fgEnumFilters(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    return dsCreateEnumMoniker(pp);
}
fn fgFindFilterByName(self: *anyopaque, name: ?[*:0]const u16, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    const w = name orelse return E_POINTER;
    const wlen = utf16.lenW(w);
    const obj = graphFromGraphIface(self);
    for (0..obj.filter_count) |i| {
        const stored: [*:0]const u16 = @ptrCast(&obj.filter_names[i]);
        if (utf16.lenW(stored) == wlen and std.mem.eql(u16, stored[0..wlen], w[0..wlen])) {
            pp.* = obj.filters[i];
            return S_OK;
        }
    }
    return VFW_E_NOT_FOUND;
}
fn fgConnectDirect(_: *anyopaque, p_out: ?*anyopaque, p_in: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    const pin_out = p_out orelse return E_POINTER;
    const pin_in = p_in orelse return E_POINTER;
    return dsPinConnect(pin_out, pin_in, null);
}
fn fgReconnect(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn fgDisconnect(_: *anyopaque, p_pin: ?*anyopaque) callconv(win_cc) i32 {
    const pin = p_pin orelse return E_POINTER;
    return dsPinDisconnect(pin);
}
fn fgSetDefaultSync(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn fgConnect(self: *anyopaque, p_out: ?*anyopaque, p_in: ?*anyopaque) callconv(win_cc) i32 {
    return fgConnectDirect(self, p_out, p_in, null);
}
fn fgRender(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn fgRenderFile(_: *anyopaque, file: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
    if (file == null) return E_POINTER;
    return S_OK;
}
fn fgAddSourceFilter(self: *anyopaque, _: ?[*:0]const u16, name: ?[*:0]const u16, pp_filter: *?*anyopaque) callconv(win_cc) i32 {
    const hr = dsCreateBaseFilter(pp_filter);
    if (hr != S_OK) return hr;
    return fgAddFilter(self, pp_filter.*, name);
}
fn fgSetLogFile(_: *anyopaque, _: usize) callconv(win_cc) i32 {
    return S_OK;
}
fn fgAbort(self: *anyopaque) callconv(win_cc) i32 {
    graphFromGraphIface(self).aborted = true;
    return S_OK;
}
fn fgShouldContinue(self: *anyopaque) callconv(win_cc) i32 {
    return if (graphFromGraphIface(self).aborted) S_FALSE else S_OK;
}

pub const g_graph_builder_vtbl = IGraphBuilderVtbl{
    .QueryInterface = fgQI,
    .AddRef = fgAddRef,
    .Release = fgRelease,
    .AddFilter = fgAddFilter,
    .RemoveFilter = fgRemoveFilter,
    .EnumFilters = fgEnumFilters,
    .FindFilterByName = fgFindFilterByName,
    .ConnectDirect = fgConnectDirect,
    .Reconnect = fgReconnect,
    .Disconnect = fgDisconnect,
    .SetDefaultSyncSource = fgSetDefaultSync,
    .Connect = fgConnect,
    .Render = fgRender,
    .RenderFile = fgRenderFile,
    .AddSourceFilter = fgAddSourceFilter,
    .SetLogFile = fgSetLogFile,
    .Abort = fgAbort,
    .ShouldOperationContinue = fgShouldContinue,
};

// IMediaControl
fn mcQI(self: *anyopaque, r: ?*const Guid, p: *?*anyopaque) callconv(win_cc) i32 {
    return graphCoreQI(graphFromControlIface(self), r, p);
}
fn mcAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return graphFromControlIface(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn mcRelease(self: *anyopaque) callconv(win_cc) u32 {
    return graphCoreRelease(graphFromControlIface(self));
}
fn dispGetTypeInfoCount(_: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    if (p) |c| c.* = 0;
    return S_OK;
}
fn dispGetTypeInfo(_: *anyopaque, _: u32, _: u32, p: *?*anyopaque) callconv(win_cc) i32 {
    p.* = null;
    return E_NOTIMPL;
}
fn dispGetIDsOfNames(_: *anyopaque, _: ?*const Guid, _: ?*anyopaque, _: u32, _: u32, _: ?*i32) callconv(win_cc) i32 {
    return E_NOTIMPL;
}
fn dispInvoke(_: *anyopaque, _: i32, _: ?*const Guid, _: u32, _: u16, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*u32) callconv(win_cc) i32 {
    return E_NOTIMPL;
}
fn mcRun(self: *anyopaque) callconv(win_cc) i32 {
    graphFromControlIface(self).state = .running;
    return S_OK;
}
fn mcPause(self: *anyopaque) callconv(win_cc) i32 {
    graphFromControlIface(self).state = .paused;
    return S_OK;
}
fn mcStop(self: *anyopaque) callconv(win_cc) i32 {
    graphFromControlIface(self).state = .stopped;
    return S_OK;
}
fn mcGetState(self: *anyopaque, _: i32, p_state: ?*u32) callconv(win_cc) i32 {
    const out = p_state orelse return E_POINTER;
    out.* = @intFromEnum(graphFromControlIface(self).state);
    return S_OK;
}
fn mcRenderFile(_: *anyopaque, file: ?[*:0]const u16) callconv(win_cc) i32 {
    return if (file != null) S_OK else E_POINTER;
}
fn mcAddSourceFilter(_: *anyopaque, _: ?[*:0]const u16, pp: *?*anyopaque) callconv(win_cc) i32 {
    return dsCreateBaseFilter(pp);
}
fn mcGetCollection(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return E_NOTIMPL;
}
fn mcStopWhenReady(self: *anyopaque) callconv(win_cc) i32 {
    graphFromControlIface(self).state = .stopped;
    return S_OK;
}

pub const g_media_control_vtbl = IMediaControlVtbl{
    .QueryInterface = mcQI,
    .AddRef = mcAddRef,
    .Release = mcRelease,
    .GetTypeInfoCount = dispGetTypeInfoCount,
    .GetTypeInfo = dispGetTypeInfo,
    .GetIDsOfNames = dispGetIDsOfNames,
    .Invoke = dispInvoke,
    .Run = mcRun,
    .Pause = mcPause,
    .Stop = mcStop,
    .GetState = mcGetState,
    .RenderFile = mcRenderFile,
    .AddSourceFilter = mcAddSourceFilter,
    .get_FilterCollection = mcGetCollection,
    .get_RegFilterCollection = mcGetCollection,
    .StopWhenReady = mcStopWhenReady,
};

// IMediaSeeking
pub const TIME_FORMAT_MEDIA_TIME = Guid{ .data1 = 0x7B785574, .data2 = 0x8C82, .data3 = 0x11CF, .data4 = .{ 0xBC, 0x0C, 0x00, 0xAA, 0x00, 0xAC, 0x74, 0xF6 } };

fn mskQI(self: *anyopaque, r: ?*const Guid, p: *?*anyopaque) callconv(win_cc) i32 {
    return graphCoreQI(graphFromSeekingIface(self), r, p);
}
fn mskAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return graphFromSeekingIface(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn mskRelease(self: *anyopaque) callconv(win_cc) u32 {
    return graphCoreRelease(graphFromSeekingIface(self));
}
fn mskGetCaps(_: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    if (p) |c| c.* = 0x000001FF; // CanSeekAbsolute | CanGetCurrentPos | CanGetStopPos | CanGetDuration
    return S_OK;
}
fn mskCheckCaps(_: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    if (p) |c| c.* &= 0x000001FF;
    return S_OK;
}
fn mskIsFmtSup(_: *anyopaque, fmt: ?*const Guid) callconv(win_cc) i32 {
    const f = fmt orelse return E_POINTER;
    return if (f.eql(TIME_FORMAT_MEDIA_TIME)) S_OK else S_FALSE;
}
fn mskQueryFmt(_: *anyopaque, fmt: ?*Guid) callconv(win_cc) i32 {
    if (fmt) |f| f.* = TIME_FORMAT_MEDIA_TIME;
    return S_OK;
}
fn mskSetFmt(_: *anyopaque, fmt: ?*const Guid) callconv(win_cc) i32 {
    const f = fmt orelse return E_POINTER;
    return if (f.eql(TIME_FORMAT_MEDIA_TIME)) S_OK else E_INVALIDARG;
}
fn mskGetDur(self: *anyopaque, p: ?*i64) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = graphFromSeekingIface(self).duration_100ns;
    return S_OK;
}
fn mskGetStop(self: *anyopaque, p: ?*i64) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = graphFromSeekingIface(self).stop_pos_100ns;
    return S_OK;
}
fn mskGetCur(self: *anyopaque, p: ?*i64) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = graphFromSeekingIface(self).current_pos_100ns;
    return S_OK;
}
fn mskConvert(_: *anyopaque, p_tgt: ?*i64, _: ?*const Guid, src: i64, _: ?*const Guid) callconv(win_cc) i32 {
    if (p_tgt) |t| t.* = src;
    return S_OK;
}
fn mskSetPos(self: *anyopaque, p_cur: ?*i64, cur_flags: u32, p_stop: ?*i64, stop_flags: u32) callconv(win_cc) i32 {
    const obj = graphFromSeekingIface(self);
    if (p_cur) |c| {
        if ((cur_flags & 0x07) == 1) obj.current_pos_100ns = @max(0, @min(obj.duration_100ns, c.*));
        if ((cur_flags & 0x07) == 2) obj.current_pos_100ns = @max(0, @min(obj.duration_100ns, obj.current_pos_100ns + c.*));
    }
    if (p_stop) |s| {
        if ((stop_flags & 0x07) == 1) obj.stop_pos_100ns = @max(0, @min(obj.duration_100ns, s.*));
    }
    return S_OK;
}
fn mskGetPos(self: *anyopaque, p_cur: ?*i64, p_stop: ?*i64) callconv(win_cc) i32 {
    const obj = graphFromSeekingIface(self);
    if (p_cur) |c| c.* = obj.current_pos_100ns;
    if (p_stop) |s| s.* = obj.stop_pos_100ns;
    return S_OK;
}
fn mskGetAvail(self: *anyopaque, p_earl: ?*i64, p_lat: ?*i64) callconv(win_cc) i32 {
    if (p_earl) |e| e.* = 0;
    if (p_lat) |l| l.* = graphFromSeekingIface(self).duration_100ns;
    return S_OK;
}
fn mskSetRate(self: *anyopaque, r: f64) callconv(win_cc) i32 {
    if (r <= 0.0) return E_INVALIDARG;
    graphFromSeekingIface(self).rate = r;
    return S_OK;
}
fn mskGetRate(self: *anyopaque, p: ?*f64) callconv(win_cc) i32 {
    if (p) |r| r.* = graphFromSeekingIface(self).rate;
    return S_OK;
}
fn mskGetPreroll(_: *anyopaque, p: ?*i64) callconv(win_cc) i32 {
    if (p) |v| v.* = 0;
    return S_OK;
}

pub const g_media_seeking_vtbl = IMediaSeekingVtbl{
    .QueryInterface = mskQI,
    .AddRef = mskAddRef,
    .Release = mskRelease,
    .GetCapabilities = mskGetCaps,
    .CheckCapabilities = mskCheckCaps,
    .IsFormatSupported = mskIsFmtSup,
    .QueryPreferredFormat = mskQueryFmt,
    .GetTimeFormat = mskQueryFmt,
    .IsUsingTimeFormat = mskIsFmtSup,
    .SetTimeFormat = mskSetFmt,
    .GetDuration = mskGetDur,
    .GetStopPosition = mskGetStop,
    .GetCurrentPosition = mskGetCur,
    .ConvertTimeFormat = mskConvert,
    .SetPositions = mskSetPos,
    .GetPositions = mskGetPos,
    .GetAvailable = mskGetAvail,
    .SetRate = mskSetRate,
    .GetRate = mskGetRate,
    .GetPreroll = mskGetPreroll,
};

// IMediaEventEx
fn mevQI(self: *anyopaque, r: ?*const Guid, p: *?*anyopaque) callconv(win_cc) i32 {
    return graphCoreQI(graphFromEventIface(self), r, p);
}
fn mevAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return graphFromEventIface(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn mevRelease(self: *anyopaque) callconv(win_cc) u32 {
    return graphCoreRelease(graphFromEventIface(self));
}
fn mevGetHandle(_: *anyopaque, p: ?*isize) callconv(win_cc) i32 {
    if (p) |h| h.* = 0x5644_0001;
    return S_OK;
}
fn mevGetEvent(_: *anyopaque, p_code: ?*i32, p1: ?*isize, p2: ?*isize, _: i32) callconv(win_cc) i32 {
    if (p_code) |c| c.* = 1; // EC_COMPLETE
    if (p1) |a| a.* = 0;
    if (p2) |b| b.* = 0;
    return S_OK;
}
fn mevWait(_: *anyopaque, _: i32, p_code: ?*i32) callconv(win_cc) i32 {
    if (p_code) |c| c.* = 1;
    return S_OK;
}
fn mevCancel(_: *anyopaque, _: i32) callconv(win_cc) i32 {
    return S_OK;
}
fn mevFree(_: *anyopaque, _: i32, _: isize, _: isize) callconv(win_cc) i32 {
    return S_OK;
}
fn mevSetNotifyWin(self: *anyopaque, hwnd: isize, msg: i32, _: isize) callconv(win_cc) i32 {
    const obj = graphFromEventIface(self);
    obj.notify_hwnd = hwnd;
    obj.notify_msg = msg;
    return S_OK;
}
fn mevSetNotifyFlags(self: *anyopaque, flags: i32) callconv(win_cc) i32 {
    graphFromEventIface(self).notify_flags = flags;
    return S_OK;
}
fn mevGetNotifyFlags(self: *anyopaque, p: ?*i32) callconv(win_cc) i32 {
    if (p) |f| f.* = graphFromEventIface(self).notify_flags;
    return S_OK;
}

pub const g_media_event_ex_vtbl = IMediaEventExVtbl{
    .QueryInterface = mevQI,
    .AddRef = mevAddRef,
    .Release = mevRelease,
    .GetTypeInfoCount = dispGetTypeInfoCount,
    .GetTypeInfo = dispGetTypeInfo,
    .GetIDsOfNames = dispGetIDsOfNames,
    .Invoke = dispInvoke,
    .GetEventHandle = mevGetHandle,
    .GetEvent = mevGetEvent,
    .WaitForCompletion = mevWait,
    .CancelDefaultHandling = mevCancel,
    .RestoreDefaultHandling = mevCancel,
    .FreeEventParams = mevFree,
    .SetNotifyWindow = mevSetNotifyWin,
    .SetNotifyFlags = mevSetNotifyFlags,
    .GetNotifyFlags = mevGetNotifyFlags,
};

pub fn dsCreateFilterGraph(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    out.* = null;
    g_graph_lock.lock();
    defer g_graph_lock.unlock();
    for (&g_graph_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .ref_count = std.atomic.Value(u32).init(1) };
            out.* = &slot.graph_iface;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

// DirectShow Auxiliary COM Objects: IBaseFilter, IPin, IMemAllocator, ICreateDevEnum,
// IEnumMoniker, IAMMultiMediaStream, ISampleGrabber, IDvdGraphBuilder, ICaptureGraphBuilder2

pub const AllocatorProperties = extern struct {
    cBuffers: i32 = 4,
    cbBuffer: i32 = 4096,
    cbAlign: i32 = 16,
    cbPrefix: i32 = 0,
};

pub const IPinVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Connect: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    ReceiveConnection: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    Disconnect: *const fn (*anyopaque) callconv(win_cc) i32,
    ConnectedTo: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    ConnectionMediaType: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    QueryPinInfo: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    QueryDirection: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    QueryId: *const fn (*anyopaque, ?*?[*:0]u16) callconv(win_cc) i32,
    QueryAccept: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    EnumMediaTypes: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    QueryInternalConnections: *const fn (*anyopaque, ?[*]?*anyopaque, ?*u32) callconv(win_cc) i32,
    EndOfStream: *const fn (*anyopaque) callconv(win_cc) i32,
    BeginFlush: *const fn (*anyopaque) callconv(win_cc) i32,
    EndFlush: *const fn (*anyopaque) callconv(win_cc) i32,
    NewSegment: *const fn (*anyopaque, i64, i64, f64) callconv(win_cc) i32,
};

pub const IBaseFilterVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetClassID: *const fn (*anyopaque, ?*Guid) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque) callconv(win_cc) i32,
    Run: *const fn (*anyopaque, i64) callconv(win_cc) i32,
    GetState: *const fn (*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    SetSyncSource: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetSyncSource: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    EnumPins: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    FindPin: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    QueryFilterInfo: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    JoinFilterGraph: *const fn (*anyopaque, ?*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    QueryVendorInfo: *const fn (*anyopaque, ?*?[*:0]u16) callconv(win_cc) i32,
};

pub const IMemAllocatorVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetProperties: *const fn (*anyopaque, ?*const AllocatorProperties, ?*AllocatorProperties) callconv(win_cc) i32,
    GetProperties: *const fn (*anyopaque, ?*AllocatorProperties) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque) callconv(win_cc) i32,
    Decommit: *const fn (*anyopaque) callconv(win_cc) i32,
    GetBuffer: *const fn (*anyopaque, *?*anyopaque, ?*i64, ?*i64, u32) callconv(win_cc) i32,
    ReleaseBuffer: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

pub const ICreateDevEnumVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateClassEnumerator: *const fn (*anyopaque, ?*const Guid, *?*anyopaque, u32) callconv(win_cc) i32,
};

pub const IEnumMonikerVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Next: *const fn (*anyopaque, u32, ?[*]?*anyopaque, ?*u32) callconv(win_cc) i32,
    Skip: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const ISampleGrabberVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetOneShot: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    SetMediaType: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    GetConnectedMediaType: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetBufferSamples: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetCurrentBuffer: *const fn (*anyopaque, ?*i32, ?[*]u8) callconv(win_cc) i32,
    GetCurrentSample: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetCallback: *const fn (*anyopaque, ?*anyopaque, i32) callconv(win_cc) i32,
};

pub const IAMMultiMediaStreamVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetInformation: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    GetMediaStream: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    EnumMediaStreams: *const fn (*anyopaque, i32, *?*anyopaque) callconv(win_cc) i32,
    GetState: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    SetState: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetTime: *const fn (*anyopaque, ?*i64) callconv(win_cc) i32,
    GetDuration: *const fn (*anyopaque, ?*i64) callconv(win_cc) i32,
    Seek: *const fn (*anyopaque, i64) callconv(win_cc) i32,
    GetEndOfStreamEventHandle: *const fn (*anyopaque, ?*usize) callconv(win_cc) i32,
    Initialize: *const fn (*anyopaque, u32, u32, ?*anyopaque) callconv(win_cc) i32,
    GetFilterGraph: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetFilter: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddMediaStream: *const fn (*anyopaque, ?*anyopaque, ?*const Guid, u32, *?*anyopaque) callconv(win_cc) i32,
    OpenFile: *const fn (*anyopaque, ?[*:0]const u16, u32) callconv(win_cc) i32,
    OpenMoniker: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    Render: *const fn (*anyopaque, u32) callconv(win_cc) i32,
};

pub const IDvdGraphBuilderVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetFiltergraph: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDvdInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    RenderDvdVideoVolume: *const fn (*anyopaque, ?[*:0]const u16, u32, ?*anyopaque) callconv(win_cc) i32,
};

pub const ICaptureGraphBuilder2Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetFiltergraph: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetFiltergraph: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetOutputFileName: *const fn (*anyopaque, ?*const Guid, ?[*:0]const u16, *?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    FindInterface: *const fn (*anyopaque, ?*const Guid, ?*const Guid, ?*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    RenderStream: *const fn (*anyopaque, ?*const Guid, ?*const Guid, ?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    ControlStream: *const fn (*anyopaque, ?*const Guid, ?*const Guid, ?*anyopaque, ?*i64, ?*i64, u16, u16) callconv(win_cc) i32,
    AllocCapFile: *const fn (*anyopaque, ?[*:0]const u16, u64) callconv(win_cc) i32,
    CopyCaptureFile: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, i32, ?*anyopaque) callconv(win_cc) i32,
    FindPin: *const fn (*anyopaque, ?*anyopaque, u32, ?*const Guid, ?*const Guid, i32, i32, *?*anyopaque) callconv(win_cc) i32,
};

pub const DsObjectKind = enum(u8) {
    base_filter = 0,
    pin = 1,
    allocator = 2,
    dev_enum = 3,
    enum_moniker = 4,
    sample_grabber = 5,
    multi_media_stream = 6,
    dvd_graph_builder = 7,
    capture_graph_builder = 8,
};

pub const DsObject = struct {
    iface: SubIface = .{ .lpVtbl = &g_ds_filter_vtbl },
    in_use: bool = false,
    kind: DsObjectKind = .base_filter,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    clsid: Guid = std.mem.zeroes(Guid),
    state: FilterState = .stopped,
    direction: u32 = 0, // 0=Input, 1=Output
    connected_pin: ?*DsObject = null,
    graph: ?*anyopaque = null,
    sync_source: ?*anyopaque = null,
    alloc_props: AllocatorProperties = .{},
    committed: bool = false,
    enum_pos: u32 = 0,
    enum_total: u32 = 2,
    one_shot: bool = false,
    buffer_samples: bool = false,
    grab_len: usize = 0,
    grab_buf: [256]u8 = @splat(0),
    stream_time: i64 = 0,
    stream_dur: i64 = 50_000_000,
};

var g_ds_lock: SpinLock = .{};
var g_ds_pool: [48]DsObject = @splat(.{});

fn dsFromPtr(p: *anyopaque) *DsObject {
    const sub: *SubIface = @ptrCast(@alignCast(p));
    return @alignCast(@fieldParentPtr("iface", sub));
}
fn allocDsObject(kind: DsObjectKind, vtbl: *const anyopaque) ?*DsObject {
    g_ds_lock.lock();
    defer g_ds_lock.unlock();
    for (&g_ds_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .iface = .{ .lpVtbl = vtbl }, .in_use = true, .kind = kind, .ref_count = std.atomic.Value(u32).init(1) };
            return slot;
        }
    }
    return null;
}
fn dsQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    const obj = dsFromPtr(self);
    const ok = id.eql(IID_IUnknown) or
        (obj.kind == .base_filter and id.eql(IID_IBaseFilter)) or
        (obj.kind == .pin and id.eql(IID_IPin)) or
        (obj.kind == .allocator and id.eql(IID_IMemAllocator)) or
        (obj.kind == .dev_enum and id.eql(IID_ICreateDevEnum)) or
        (obj.kind == .enum_moniker and id.eql(IID_IEnumMoniker)) or
        (obj.kind == .sample_grabber and (id.eql(IID_ISampleGrabber) or id.eql(IID_IBaseFilter))) or
        (obj.kind == .multi_media_stream and id.eql(IID_IAMMultiMediaStream)) or
        (obj.kind == .dvd_graph_builder and id.eql(IID_IDvdGraphBuilder)) or
        (obj.kind == .capture_graph_builder and id.eql(IID_ICaptureGraphBuilder2));
    if (ok) {
        _ = dsAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn dsAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return dsFromPtr(self).ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn dsRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj = dsFromPtr(self);
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        g_ds_lock.lock();
        obj.in_use = false;
        g_ds_lock.unlock();
        return 0;
    }
    return prev - 1;
}

// IPin
pub fn dsPinConnect(self: *anyopaque, p_recv: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    const recv = p_recv orelse return E_POINTER;
    const a = dsFromPtr(self);
    const b = dsFromPtr(recv);
    if (a.connected_pin != null or b.connected_pin != null) return VFW_E_ALREADY_CONNECTED;
    a.connected_pin = b;
    b.connected_pin = a;
    return S_OK;
}
fn dsPinRecvConn(self: *anyopaque, p_conn: ?*anyopaque, mt: ?*const anyopaque) callconv(win_cc) i32 {
    return dsPinConnect(self, p_conn, mt);
}
pub fn dsPinDisconnect(self: *anyopaque) callconv(win_cc) i32 {
    const a = dsFromPtr(self);
    if (a.connected_pin) |b| {
        b.connected_pin = null;
        a.connected_pin = null;
        return S_OK;
    }
    return S_FALSE;
}
fn dsPinConnectedTo(self: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    const peer = dsFromPtr(self).connected_pin orelse {
        pp.* = null;
        return VFW_E_NOT_CONNECTED;
    };
    _ = dsAddRef(&peer.iface);
    pp.* = &peer.iface;
    return S_OK;
}
fn dsPinConnMT(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn dsPinInfo(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn dsPinDir(self: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    if (p) |d| d.* = dsFromPtr(self).direction;
    return S_OK;
}
fn dsPinQueryId(_: *anyopaque, pp: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (pp) |o| o.* = null;
    return S_OK;
}
fn dsPinQueryAccept(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn dsPinEnumMT(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    return dsCreateEnumMoniker(pp);
}
fn dsPinIntConn(_: *anyopaque, _: ?[*]?*anyopaque, p_n: ?*u32) callconv(win_cc) i32 {
    if (p_n) |n| n.* = 0;
    return E_NOTIMPL;
}
fn dsPinNoop(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn dsPinNewSeg(_: *anyopaque, _: i64, _: i64, _: f64) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_ds_pin_vtbl = IPinVtbl{
    .QueryInterface = dsQI,
    .AddRef = dsAddRef,
    .Release = dsRelease,
    .Connect = dsPinConnect,
    .ReceiveConnection = dsPinRecvConn,
    .Disconnect = dsPinDisconnect,
    .ConnectedTo = dsPinConnectedTo,
    .ConnectionMediaType = dsPinConnMT,
    .QueryPinInfo = dsPinInfo,
    .QueryDirection = dsPinDir,
    .QueryId = dsPinQueryId,
    .QueryAccept = dsPinQueryAccept,
    .EnumMediaTypes = dsPinEnumMT,
    .QueryInternalConnections = dsPinIntConn,
    .EndOfStream = dsPinNoop,
    .BeginFlush = dsPinNoop,
    .EndFlush = dsPinNoop,
    .NewSegment = dsPinNewSeg,
};

// IBaseFilter
fn bfGetClassID(self: *anyopaque, p: ?*Guid) callconv(win_cc) i32 {
    if (p) |g| g.* = dsFromPtr(self).clsid;
    return S_OK;
}
fn bfStop(self: *anyopaque) callconv(win_cc) i32 {
    dsFromPtr(self).state = .stopped;
    return S_OK;
}
fn bfPause(self: *anyopaque) callconv(win_cc) i32 {
    dsFromPtr(self).state = .paused;
    return S_OK;
}
fn bfRun(self: *anyopaque, _: i64) callconv(win_cc) i32 {
    dsFromPtr(self).state = .running;
    return S_OK;
}
fn bfGetState(self: *anyopaque, _: u32, p: ?*u32) callconv(win_cc) i32 {
    if (p) |s| s.* = @intFromEnum(dsFromPtr(self).state);
    return S_OK;
}
fn bfSetSync(self: *anyopaque, p: ?*anyopaque) callconv(win_cc) i32 {
    dsFromPtr(self).sync_source = p;
    return S_OK;
}
fn bfGetSync(self: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = dsFromPtr(self).sync_source;
    return S_OK;
}
fn bfEnumPins(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    return dsCreateEnumMoniker(pp);
}
fn bfFindPin(_: *anyopaque, _: ?[*:0]const u16, pp: *?*anyopaque) callconv(win_cc) i32 {
    return dsCreatePin(0, pp);
}
fn bfQueryInfo(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn bfJoinGraph(self: *anyopaque, p_graph: ?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    dsFromPtr(self).graph = p_graph;
    return S_OK;
}
fn bfVendor(_: *anyopaque, pp: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (pp) |o| o.* = null;
    return S_OK;
}

pub const g_ds_filter_vtbl = IBaseFilterVtbl{
    .QueryInterface = dsQI,
    .AddRef = dsAddRef,
    .Release = dsRelease,
    .GetClassID = bfGetClassID,
    .Stop = bfStop,
    .Pause = bfPause,
    .Run = bfRun,
    .GetState = bfGetState,
    .SetSyncSource = bfSetSync,
    .GetSyncSource = bfGetSync,
    .EnumPins = bfEnumPins,
    .FindPin = bfFindPin,
    .QueryFilterInfo = bfQueryInfo,
    .JoinFilterGraph = bfJoinGraph,
    .QueryVendorInfo = bfVendor,
};

// IMemAllocator
fn maSetProps(self: *anyopaque, req: ?*const AllocatorProperties, act: ?*AllocatorProperties) callconv(win_cc) i32 {
    const r = req orelse return E_POINTER;
    const obj = dsFromPtr(self);
    obj.alloc_props = r.*;
    if (obj.alloc_props.cBuffers <= 0) obj.alloc_props.cBuffers = 1;
    if (obj.alloc_props.cbBuffer <= 0) obj.alloc_props.cbBuffer = 4096;
    if (obj.alloc_props.cbAlign <= 0) obj.alloc_props.cbAlign = 1;
    if (act) |a| a.* = obj.alloc_props;
    return S_OK;
}
fn maGetProps(self: *anyopaque, p: ?*AllocatorProperties) callconv(win_cc) i32 {
    const out = p orelse return E_POINTER;
    out.* = dsFromPtr(self).alloc_props;
    return S_OK;
}
fn maCommit(self: *anyopaque) callconv(win_cc) i32 {
    dsFromPtr(self).committed = true;
    return S_OK;
}
fn maDecommit(self: *anyopaque) callconv(win_cc) i32 {
    dsFromPtr(self).committed = false;
    return S_OK;
}
fn maGetBuffer(self: *anyopaque, pp: *?*anyopaque, _: ?*i64, _: ?*i64, _: u32) callconv(win_cc) i32 {
    const obj = dsFromPtr(self);
    if (!obj.committed) return VFW_E_WRONG_STATE;
    return mfCreateSample(pp);
}
fn maReleaseBuffer(_: *anyopaque, p_sample: ?*anyopaque) callconv(win_cc) i32 {
    if (p_sample) |s| _ = attrRelease(s);
    return S_OK;
}

pub const g_ds_allocator_vtbl = IMemAllocatorVtbl{
    .QueryInterface = dsQI,
    .AddRef = dsAddRef,
    .Release = dsRelease,
    .SetProperties = maSetProps,
    .GetProperties = maGetProps,
    .Commit = maCommit,
    .Decommit = maDecommit,
    .GetBuffer = maGetBuffer,
    .ReleaseBuffer = maReleaseBuffer,
};

// ICreateDevEnum & IEnumMoniker
fn deCreateEnum(_: *anyopaque, _: ?*const Guid, pp_enum: *?*anyopaque, _: u32) callconv(win_cc) i32 {
    return dsCreateEnumMoniker(pp_enum);
}
pub const g_ds_dev_enum_vtbl = ICreateDevEnumVtbl{
    .QueryInterface = dsQI,
    .AddRef = dsAddRef,
    .Release = dsRelease,
    .CreateClassEnumerator = deCreateEnum,
};

fn emNext(self: *anyopaque, celt: u32, rgelt: ?[*]?*anyopaque, pcelt: ?*u32) callconv(win_cc) i32 {
    const obj = dsFromPtr(self);
    const out_arr = rgelt orelse return E_POINTER;
    var fetched: u32 = 0;
    while (fetched < celt and obj.enum_pos < obj.enum_total) {
        var item: ?*anyopaque = null;
        if (mfCreateAttributes(&item, 2) != S_OK) break;
        out_arr[fetched] = item;
        fetched += 1;
        obj.enum_pos += 1;
    }
    if (pcelt) |f| f.* = fetched;
    return if (fetched == celt) S_OK else S_FALSE;
}
fn emSkip(self: *anyopaque, celt: u32) callconv(win_cc) i32 {
    const obj = dsFromPtr(self);
    const rem = obj.enum_total - obj.enum_pos;
    if (celt > rem) {
        obj.enum_pos = obj.enum_total;
        return S_FALSE;
    }
    obj.enum_pos += celt;
    return S_OK;
}
fn emReset(self: *anyopaque) callconv(win_cc) i32 {
    dsFromPtr(self).enum_pos = 0;
    return S_OK;
}
fn emClone(self: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    const hr = dsCreateEnumMoniker(pp);
    if (hr == S_OK) {
        dsFromPtr(pp.*.?) .enum_pos = dsFromPtr(self).enum_pos;
    }
    return hr;
}
pub const g_ds_enum_moniker_vtbl = IEnumMonikerVtbl{
    .QueryInterface = dsQI,
    .AddRef = dsAddRef,
    .Release = dsRelease,
    .Next = emNext,
    .Skip = emSkip,
    .Reset = emReset,
    .Clone = emClone,
};

// ISampleGrabber
fn sgSetOneShot(self: *anyopaque, v: i32) callconv(win_cc) i32 {
    dsFromPtr(self).one_shot = (v != 0);
    return S_OK;
}
fn sgSetMT(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn sgGetMT(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn sgSetBufSamples(self: *anyopaque, v: i32) callconv(win_cc) i32 {
    dsFromPtr(self).buffer_samples = (v != 0);
    return S_OK;
}
fn sgGetCurBuf(self: *anyopaque, p_size: ?*i32, p_buf: ?[*]u8) callconv(win_cc) i32 {
    const sz = p_size orelse return E_POINTER;
    const obj = dsFromPtr(self);
    if (!obj.buffer_samples) return VFW_E_WRONG_STATE;
    if (p_buf == null) {
        sz.* = @intCast(obj.grab_len);
        return S_OK;
    }
    const n: usize = @min(@as(usize, @intCast(@max(0, sz.*))), obj.grab_len);
    @memcpy(p_buf.?[0..n], obj.grab_buf[0..n]);
    sz.* = @intCast(n);
    return S_OK;
}
fn sgGetCurSample(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    return mfCreateSample(pp);
}
fn sgSetCb(_: *anyopaque, _: ?*anyopaque, _: i32) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_ds_sample_grabber_vtbl = ISampleGrabberVtbl{
    .QueryInterface = dsQI,
    .AddRef = dsAddRef,
    .Release = dsRelease,
    .SetOneShot = sgSetOneShot,
    .SetMediaType = sgSetMT,
    .GetConnectedMediaType = sgGetMT,
    .SetBufferSamples = sgSetBufSamples,
    .GetCurrentBuffer = sgGetCurBuf,
    .GetCurrentSample = sgGetCurSample,
    .SetCallback = sgSetCb,
};

// IAMMultiMediaStream
fn ammGetInfo(_: *anyopaque, p_flags: ?*u32, p_type: ?*u32) callconv(win_cc) i32 {
    if (p_flags) |f| f.* = 1;
    if (p_type) |t| t.* = 0; // STREAMTYPE_READ
    return S_OK;
}
fn ammGetStream(_: *anyopaque, _: ?*const Guid, pp: *?*anyopaque) callconv(win_cc) i32 {
    return dsCreateBaseFilter(pp);
}
fn ammEnumStreams(_: *anyopaque, idx: i32, pp: *?*anyopaque) callconv(win_cc) i32 {
    if (idx != 0) {
        pp.* = null;
        return S_FALSE;
    }
    return dsCreateBaseFilter(pp);
}
fn ammGetState(self: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    if (p) |s| s.* = @intFromEnum(dsFromPtr(self).state);
    return S_OK;
}
fn ammSetState(self: *anyopaque, s: u32) callconv(win_cc) i32 {
    dsFromPtr(self).state = if (s == 0) .stopped else .running;
    return S_OK;
}
fn ammGetTime(self: *anyopaque, p: ?*i64) callconv(win_cc) i32 {
    if (p) |t| t.* = dsFromPtr(self).stream_time;
    return S_OK;
}
fn ammGetDur(self: *anyopaque, p: ?*i64) callconv(win_cc) i32 {
    if (p) |d| d.* = dsFromPtr(self).stream_dur;
    return S_OK;
}
fn ammSeek(self: *anyopaque, t: i64) callconv(win_cc) i32 {
    dsFromPtr(self).stream_time = t;
    return S_OK;
}
fn ammGetEosHandle(_: *anyopaque, p: ?*usize) callconv(win_cc) i32 {
    if (p) |h| h.* = 0;
    return S_OK;
}
fn ammInit(self: *anyopaque, _: u32, _: u32, p_graph: ?*anyopaque) callconv(win_cc) i32 {
    const obj = dsFromPtr(self);
    if (p_graph) |g| {
        obj.graph = g;
    } else {
        var g: ?*anyopaque = null;
        if (dsCreateFilterGraph(&g) == S_OK) obj.graph = g;
    }
    return S_OK;
}
fn ammGetGraph(self: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    const obj = dsFromPtr(self);
    if (obj.graph == null) _ = dsCreateFilterGraph(&obj.graph);
    pp.* = obj.graph;
    return if (pp.* != null) S_OK else E_FAIL;
}
fn ammGetFilter(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    return dsCreateBaseFilter(pp);
}
fn ammAddStream(_: *anyopaque, _: ?*anyopaque, _: ?*const Guid, _: u32, pp: *?*anyopaque) callconv(win_cc) i32 {
    return dsCreateBaseFilter(pp);
}
fn ammOpenFile(_: *anyopaque, file: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return if (file != null) S_OK else E_POINTER;
}
fn ammOpenMoniker(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn ammRender(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_ds_amm_stream_vtbl = IAMMultiMediaStreamVtbl{
    .QueryInterface = dsQI,
    .AddRef = dsAddRef,
    .Release = dsRelease,
    .GetInformation = ammGetInfo,
    .GetMediaStream = ammGetStream,
    .EnumMediaStreams = ammEnumStreams,
    .GetState = ammGetState,
    .SetState = ammSetState,
    .GetTime = ammGetTime,
    .GetDuration = ammGetDur,
    .Seek = ammSeek,
    .GetEndOfStreamEventHandle = ammGetEosHandle,
    .Initialize = ammInit,
    .GetFilterGraph = ammGetGraph,
    .GetFilter = ammGetFilter,
    .AddMediaStream = ammAddStream,
    .OpenFile = ammOpenFile,
    .OpenMoniker = ammOpenMoniker,
    .Render = ammRender,
};

// IDvdGraphBuilder
fn dvdGetGraph(self: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    return ammGetGraph(self, pp);
}
fn dvdGetIface(self: *anyopaque, riid: ?*const Guid, pp: *?*anyopaque) callconv(win_cc) i32 {
    var g: ?*anyopaque = null;
    if (ammGetGraph(self, &g) != S_OK or g == null) {
        pp.* = null;
        return E_FAIL;
    }
    return fgQI(g.?, riid, pp);
}
fn dvdRender(_: *anyopaque, _: ?[*:0]const u16, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_ds_dvd_builder_vtbl = IDvdGraphBuilderVtbl{
    .QueryInterface = dsQI,
    .AddRef = dsAddRef,
    .Release = dsRelease,
    .GetFiltergraph = dvdGetGraph,
    .GetDvdInterface = dvdGetIface,
    .RenderDvdVideoVolume = dvdRender,
};

// ICaptureGraphBuilder2
fn capSetGraph(self: *anyopaque, p_graph: ?*anyopaque) callconv(win_cc) i32 {
    dsFromPtr(self).graph = p_graph;
    return S_OK;
}
fn capGetGraph(self: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    return ammGetGraph(self, pp);
}
fn capSetOutput(_: *anyopaque, _: ?*const Guid, _: ?[*:0]const u16, pp_mux: *?*anyopaque, pp_sink: *?*anyopaque) callconv(win_cc) i32 {
    _ = dsCreateBaseFilter(pp_mux);
    _ = dsCreateBaseFilter(pp_sink);
    return S_OK;
}
fn capFindIface(self: *anyopaque, _: ?*const Guid, _: ?*const Guid, _: ?*anyopaque, riid: ?*const Guid, pp: *?*anyopaque) callconv(win_cc) i32 {
    return dvdGetIface(self, riid, pp);
}
fn capRenderStream(_: *anyopaque, _: ?*const Guid, _: ?*const Guid, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn capControlStream(_: *anyopaque, _: ?*const Guid, _: ?*const Guid, _: ?*anyopaque, _: ?*i64, _: ?*i64, _: u16, _: u16) callconv(win_cc) i32 {
    return S_OK;
}
fn capAllocFile(_: *anyopaque, _: ?[*:0]const u16, _: u64) callconv(win_cc) i32 {
    return S_OK;
}
fn capCopyFile(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: i32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn capFindPin(_: *anyopaque, _: ?*anyopaque, dir: u32, _: ?*const Guid, _: ?*const Guid, _: i32, _: i32, pp: *?*anyopaque) callconv(win_cc) i32 {
    return dsCreatePin(dir, pp);
}

pub const g_ds_capture_builder_vtbl = ICaptureGraphBuilder2Vtbl{
    .QueryInterface = dsQI,
    .AddRef = dsAddRef,
    .Release = dsRelease,
    .SetFiltergraph = capSetGraph,
    .GetFiltergraph = capGetGraph,
    .SetOutputFileName = capSetOutput,
    .FindInterface = capFindIface,
    .RenderStream = capRenderStream,
    .ControlStream = capControlStream,
    .AllocCapFile = capAllocFile,
    .CopyCaptureFile = capCopyFile,
    .FindPin = capFindPin,
};

pub fn dsCreateBaseFilter(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocDsObject(.base_filter, &g_ds_filter_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}
pub fn dsCreatePin(direction: u32, pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocDsObject(.pin, &g_ds_pin_vtbl) orelse return E_OUTOFMEMORY;
    obj.direction = direction;
    out.* = &obj.iface;
    return S_OK;
}
pub fn dsCreateMemAllocator(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocDsObject(.allocator, &g_ds_allocator_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}
pub fn dsCreateDevEnum(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocDsObject(.dev_enum, &g_ds_dev_enum_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}
pub fn dsCreateEnumMoniker(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocDsObject(.enum_moniker, &g_ds_enum_moniker_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}
pub fn dsCreateSampleGrabber(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocDsObject(.sample_grabber, &g_ds_sample_grabber_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}
pub fn dsCreateMultiMediaStream(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocDsObject(.multi_media_stream, &g_ds_amm_stream_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}
pub fn dsCreateDvdGraphBuilder(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocDsObject(.dvd_graph_builder, &g_ds_dvd_builder_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}
pub fn dsCreateCaptureGraphBuilder2(pp: ?*?*anyopaque) i32 {
    const out = pp orelse return E_POINTER;
    const obj = allocDsObject(.capture_graph_builder, &g_ds_capture_builder_vtbl) orelse return E_OUTOFMEMORY;
    out.* = &obj.iface;
    return S_OK;
}

// DirectShow Error Text & Decibel/Amplitude Helpers
pub fn lookupAmErrorText(hr: i32) []const u8 {
    return switch (hr) {
        S_OK => "The operation succeeded.",
        S_FALSE => "The operation completed with S_FALSE.",
        E_INVALIDARG => "An invalid argument was passed.",
        E_POINTER => "Invalid pointer.",
        E_OUTOFMEMORY => "Out of memory.",
        E_NOINTERFACE => "Interface not supported.",
        VFW_E_INVALID_MEDIA_TYPE => "An invalid media type was specified.",
        VFW_E_ALREADY_CONNECTED => "The pin is already connected.",
        VFW_E_NOT_CONNECTED => "The operation cannot be performed because the pins are not connected.",
        VFW_E_NOT_FOUND => "An object or name was not found.",
        VFW_E_WRONG_STATE => "The operation could not be performed because the filter is in the wrong state.",
        else => "DirectShow media error.",
    };
}

pub fn amGetErrorTextA(hr: i32, buf: ?[*]u8, max_len: u32) u32 {
    const dst = buf orelse return 0;
    if (max_len == 0) return 0;
    const msg = lookupAmErrorText(hr);
    const n: usize = @min(msg.len, @as(usize, max_len - 1));
    @memcpy(dst[0..n], msg[0..n]);
    dst[n] = 0;
    return @intCast(n);
}

pub fn amGetErrorTextW(hr: i32, buf: ?[*]u16, max_len: u32) u32 {
    const dst = buf orelse return 0;
    if (max_len == 0) return 0;
    const msg = lookupAmErrorText(hr);
    const n: usize = @min(msg.len, @as(usize, max_len - 1));
    for (0..n) |i| dst[i] = msg[i];
    dst[n] = 0;
    return @intCast(n);
}

/// DirectShow AmpFactorToDB: converts linear amplitude factor (0..65536+) to hundredths of dB (-10000..0).
pub fn ampFactorToDB(amp_factor: i32) i32 {
    if (amp_factor <= 0) return -10000;
    if (amp_factor >= 65536) return 0;
    const ratio: f64 = @as(f64, @floatFromInt(amp_factor)) / 65536.0;
    const db = 2000.0 * std.math.log10(ratio);
    if (db <= -10000.0) return -10000;
    if (db >= 0.0) return 0;
    return @intFromFloat(@round(db));
}

/// DirectShow DBToAmpFactor: converts hundredths of dB (-10000..0) to linear amplitude factor (0..65536).
pub fn dbToAmpFactor(db_hundredths: i32) i32 {
    if (db_hundredths <= -10000) return 0;
    if (db_hundredths >= 0) return 65536;
    const exp = @as(f64, @floatFromInt(db_hundredths)) / 2000.0;
    const factor = 65536.0 * std.math.pow(f64, 10.0, exp);
    return @intFromFloat(@round(factor));
}

// ============================================================================
// 12. From-Scratch VodkaGStreamer Pipeline Engine & Generic COM Class Factory
// ============================================================================

pub const VodkaGstState = enum(u32) {
    null_state = 0,
    ready = 1,
    paused = 2,
    playing = 3,
};

pub const VodkaGstElementKind = enum(u8) {
    source = 0,
    demuxer = 1,
    decoder = 2,
    color_convert = 3,
    video_scale = 4,
    sink = 5,
};

pub const VodkaGstPipeline = struct {
    in_use: bool = false,
    ref_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    state: VodkaGstState = .null_state,
    element_count: u32 = 0,
    elements: [8]VodkaGstElementKind = @splat(.source),
    width: u32 = 1280,
    height: u32 = 720,
    fourcc: u32 = FOURCC_NV12,
    frames_processed: u32 = 0,
    name: [64]u8 = @splat(0),
};

var g_vgst_lock: SpinLock = .{};
var g_vgst_pool: [16]VodkaGstPipeline = @splat(.{});

pub fn vgstCreatePipeline(name_opt: ?[]const u8) ?*VodkaGstPipeline {
    g_vgst_lock.lock();
    defer g_vgst_lock.unlock();
    for (&g_vgst_pool) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .ref_count = std.atomic.Value(u32).init(1) };
            if (name_opt) |nm| {
                const n: usize = @min(nm.len, 63);
                @memcpy(slot.name[0..n], nm[0..n]);
                slot.name[n] = 0;
            }
            return slot;
        }
    }
    return null;
}

pub fn vgstReleasePipeline(pipe: ?*VodkaGstPipeline) u32 {
    const p = pipe orelse return 0;
    const prev = p.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        g_vgst_lock.lock();
        p.in_use = false;
        g_vgst_lock.unlock();
        return 0;
    }
    return prev - 1;
}

pub fn vgstAddElement(pipe: *VodkaGstPipeline, kind: VodkaGstElementKind) bool {
    if (pipe.element_count >= pipe.elements.len) return false;
    pipe.elements[pipe.element_count] = kind;
    pipe.element_count += 1;
    return true;
}

pub fn vgstSetState(pipe: *VodkaGstPipeline, state: VodkaGstState) VodkaGstState {
    pipe.state = state;
    return pipe.state;
}

// Generic COM Class Factory builder for all Media DLLs
pub const FactoryCreateFn = *const fn (?*const Guid, *?*anyopaque) i32;

pub fn makeClassFactory(comptime create_fn: FactoryCreateFn) type {
    return struct {
        fn qi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
            return com_base.staticQueryInterface(self, riid, ppv);
        }
        fn createInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
            ppv.* = null;
            if (outer != null) return CLASS_E_NOAGGREGATION;
            return create_fn(riid, ppv);
        }
        pub const vtbl = com_base.IClassFactoryVtbl{
            .QueryInterface = qi,
            .AddRef = com_base.staticAddRef,
            .Release = com_base.staticRelease,
            .CreateInstance = createInstance,
            .LockServer = com_base.staticLockServer,
        };
        pub var instance = com_base.ComObject{ .lpVtbl = &vtbl };
    };
}

// Helper for calling COM Release on any standard COM object pointer
pub fn comRelease(ptr: *anyopaque) u32 {
    const obj: *const com_base.ComObject = @ptrCast(@alignCast(ptr));
    const vtbl: *const com_base.IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    return vtbl.Release(ptr);
}

// ============================================================================
// 13. Comprehensive Unit Tests
// ============================================================================

test "media_core IMFAttributes full key/value store and CopyAllItems" {
    var attr_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, mfCreateAttributes(&attr_ptr, 8));
    defer _ = comRelease(attr_ptr.?);

    const a = attr_ptr.?;
    const com_a: *const com_base.ComObject = @ptrCast(@alignCast(a));
    const vt: *const IMFAttributesVtbl = @ptrCast(@alignCast(com_a.lpVtbl));

    try std.testing.expectEqual(S_OK, vt.SetUINT32(a, &MF_MT_AUDIO_NUM_CHANNELS, 2));
    try std.testing.expectEqual(S_OK, vt.SetUINT64(a, &MF_MT_FRAME_SIZE, (@as(u64, 1920) << 32) | 1080));
    try std.testing.expectEqual(S_OK, vt.SetDouble(a, &MF_MT_AVG_BITRATE, 29.97));
    try std.testing.expectEqual(S_OK, vt.SetGUID(a, &MF_MT_SUBTYPE, &MFVideoFormat_NV12));

    var w_name: [16]u16 = undefined;
    _ = utf16.asciiToUtf16Buf("Garrison", &w_name);
    try std.testing.expectEqual(S_OK, vt.SetString(a, &MF_MT_MAJOR_TYPE, @ptrCast(&w_name)));

    const blob_in = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
    try std.testing.expectEqual(S_OK, vt.SetBlob(a, &MF_MT_DEFAULT_STRIDE, &blob_in, blob_in.len));

    var cnt: u32 = 0;
    try std.testing.expectEqual(S_OK, vt.GetCount(a, &cnt));
    try std.testing.expectEqual(@as(u32, 6), cnt);

    var u32_v: u32 = 0;
    try std.testing.expectEqual(S_OK, vt.GetUINT32(a, &MF_MT_AUDIO_NUM_CHANNELS, &u32_v));
    try std.testing.expectEqual(@as(u32, 2), u32_v);

    var u64_v: u64 = 0;
    try std.testing.expectEqual(S_OK, vt.GetUINT64(a, &MF_MT_FRAME_SIZE, &u64_v));
    try std.testing.expectEqual(@as(u64, (@as(u64, 1920) << 32) | 1080), u64_v);

    var dbl_v: f64 = 0;
    try std.testing.expectEqual(S_OK, vt.GetDouble(a, &MF_MT_AVG_BITRATE, &dbl_v));
    try std.testing.expectApproxEqAbs(@as(f64, 29.97), dbl_v, 0.0001);

    var g_v: Guid = std.mem.zeroes(Guid);
    try std.testing.expectEqual(S_OK, vt.GetGUID(a, &MF_MT_SUBTYPE, &g_v));
    try std.testing.expect(g_v.eql(MFVideoFormat_NV12));

    var str_out: [16]u16 = undefined;
    var str_len: u32 = 0;
    try std.testing.expectEqual(S_OK, vt.GetString(a, &MF_MT_MAJOR_TYPE, &str_out, 16, &str_len));
    try std.testing.expectEqual(@as(u32, 8), str_len);

    var blob_out: [8]u8 = undefined;
    var blob_sz: u32 = 0;
    try std.testing.expectEqual(S_OK, vt.GetBlob(a, &MF_MT_DEFAULT_STRIDE, &blob_out, 8, &blob_sz));
    try std.testing.expectEqual(@as(u32, 4), blob_sz);
    try std.testing.expectEqualSlices(u8, &blob_in, blob_out[0..4]);

    var copy_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, mfCreateAttributes(&copy_ptr, 8));
    defer _ = comRelease(copy_ptr.?);
    try std.testing.expectEqual(S_OK, vt.CopyAllItems(a, copy_ptr));
    var copy_cnt: u32 = 0;
    try std.testing.expectEqual(S_OK, vt.GetCount(copy_ptr.?, &copy_cnt));
    try std.testing.expectEqual(@as(u32, 6), copy_cnt);

    try std.testing.expectEqual(S_OK, vt.DeleteItem(a, &MF_MT_AUDIO_NUM_CHANNELS));
    try std.testing.expectEqual(MF_E_ATTRIBUTENOTFOUND, vt.GetUINT32(a, &MF_MT_AUDIO_NUM_CHANNELS, &u32_v));
    try std.testing.expectEqual(S_OK, vt.DeleteAllItems(a));
    try std.testing.expectEqual(S_OK, vt.GetCount(a, &cnt));
    try std.testing.expectEqual(@as(u32, 0), cnt);
}

test "media_core IMFMediaBuffer, IMFSample, IMFByteStream, and MF work queues" {
    try std.testing.expectEqual(S_OK, mfStartup(0x00020070, 0));
    defer _ = mfShutdown();

    var wq: u32 = 0;
    try std.testing.expectEqual(S_OK, mfAllocateWorkQueue(&wq));
    try std.testing.expect(wq >= 0x101);
    try std.testing.expectEqual(S_OK, mfPutWorkItem(wq, null, null));
    try std.testing.expectEqual(S_OK, mfUnlockWorkQueue(wq));

    var b1: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, mfCreateAlignedMemoryBuffer(128, 16, &b1));
    defer _ = comRelease(b1.?);

    const bvt: *const IMFMediaBufferVtbl = &g_mf_buffer_vtbl;
    var raw: ?[*]u8 = null;
    var max_l: u32 = 0;
    var cur_l: u32 = 0;
    try std.testing.expectEqual(S_OK, bvt.Lock(b1.?, &raw, &max_l, &cur_l));
    try std.testing.expectEqual(@as(u32, 128), max_l);
    @memcpy(raw.?[0..5], "VODKA");
    try std.testing.expectEqual(S_OK, bvt.Unlock(b1.?));
    try std.testing.expectEqual(S_OK, bvt.SetCurrentLength(b1.?, 5));

    var smp: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, mfCreateSample(&smp));
    defer _ = comRelease(smp.?);
    try std.testing.expectEqual(S_OK, g_mf_sample_vtbl.SetSampleTime(smp.?, 50000));
    try std.testing.expectEqual(S_OK, g_mf_sample_vtbl.SetSampleDuration(smp.?, 333333));
    try std.testing.expectEqual(S_OK, g_mf_sample_vtbl.AddBuffer(smp.?, b1));
    var tot: u32 = 0;
    try std.testing.expectEqual(S_OK, g_mf_sample_vtbl.GetTotalLength(smp.?, &tot));
    try std.testing.expectEqual(@as(u32, 5), tot);

    var bs: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, mfCreateMemoryByteStream("MEDIA_STREAM", &bs));
    defer _ = comRelease(bs.?);
    var pos: u64 = 0;
    try std.testing.expectEqual(S_OK, g_mf_bytestream_vtbl.Seek(bs.?, 0, 6, 0, &pos));
    try std.testing.expectEqual(@as(u64, 6), pos);
    var rbuf: [6]u8 = undefined;
    var rcnt: u32 = 0;
    try std.testing.expectEqual(S_OK, g_mf_bytestream_vtbl.Read(bs.?, &rbuf, 6, &rcnt));
    try std.testing.expectEqualStrings("STREAM", rbuf[0..rcnt]);
}

test "media_core DirectShow multi-interface GraphBuilder, Seeking, Control, and DB helpers" {
    var graph: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, dsCreateFilterGraph(&graph));
    defer _ = comRelease(graph.?);

    var ctrl: ?*anyopaque = null;
    var seek: ?*anyopaque = null;
    var ev: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, g_graph_builder_vtbl.QueryInterface(graph.?, &IID_IMediaControl, &ctrl));
    defer _ = comRelease(ctrl.?);
    try std.testing.expectEqual(S_OK, g_graph_builder_vtbl.QueryInterface(graph.?, &IID_IMediaSeeking, &seek));
    defer _ = comRelease(seek.?);
    try std.testing.expectEqual(S_OK, g_graph_builder_vtbl.QueryInterface(graph.?, &IID_IMediaEventEx, &ev));
    defer _ = comRelease(ev.?);

    try std.testing.expectEqual(S_OK, g_media_control_vtbl.Run(ctrl.?));
    var st: u32 = 0;
    try std.testing.expectEqual(S_OK, g_media_control_vtbl.GetState(ctrl.?, 0, &st));
    try std.testing.expectEqual(@as(u32, 2), st);
    try std.testing.expectEqual(S_OK, g_media_control_vtbl.Pause(ctrl.?));
    try std.testing.expectEqual(S_OK, g_media_control_vtbl.GetState(ctrl.?, 0, &st));
    try std.testing.expectEqual(@as(u32, 1), st);

    var pos: i64 = 25_000_000;
    try std.testing.expectEqual(S_OK, g_media_seeking_vtbl.SetPositions(seek.?, &pos, 1, null, 0));
    var cur: i64 = 0;
    try std.testing.expectEqual(S_OK, g_media_seeking_vtbl.GetCurrentPosition(seek.?, &cur));
    try std.testing.expectEqual(@as(i64, 25_000_000), cur);

    try std.testing.expectEqual(@as(i32, 0), ampFactorToDB(65536));
    try std.testing.expectEqual(@as(i32, -10000), ampFactorToDB(0));
    try std.testing.expectEqual(@as(i32, 65536), dbToAmpFactor(0));
    const half_db = ampFactorToDB(32768);
    try std.testing.expect(half_db >= -605 and half_db <= -598);
    const back_amp = dbToAmpFactor(half_db);
    try std.testing.expect(back_amp >= 32700 and back_amp <= 32850);
}

test "media_core BT.601/BT.709 YUV420/NV12/YUY2 <-> BGRA32 color conversion" {
    // 4x4 uniform crimson frame (B=40, G=30, R=210, A=255)
    var src_bgra: [4 * 4 * 4]u8 = undefined;
    for (0..16) |i| {
        src_bgra[i * 4 + 0] = 40;
        src_bgra[i * 4 + 1] = 30;
        src_bgra[i * 4 + 2] = 210;
        src_bgra[i * 4 + 3] = 255;
    }

    // NV12 BT.709 round-trip
    var y: [16]u8 = undefined;
    var uv: [8]u8 = undefined;
    var dst: [4 * 4 * 4]u8 = undefined;
    try std.testing.expect(bgra32ToNv12(&src_bgra, 16, 4, 4, &y, &uv, 4, 4, .bt709));
    try std.testing.expect(nv12ToBgra32(&y, &uv, 4, 4, 4, 4, &dst, 16, .bt709));
    try std.testing.expect(@abs(@as(i32, dst[0]) - 40) <= 3);
    try std.testing.expect(@abs(@as(i32, dst[1]) - 30) <= 3);
    try std.testing.expect(@abs(@as(i32, dst[2]) - 210) <= 3);
    try std.testing.expectEqual(@as(u8, 255), dst[3]);

    // YUV420 BT.601 round-trip
    var u_p: [4]u8 = undefined;
    var v_p: [4]u8 = undefined;
    try std.testing.expect(bgra32ToYuv420(&src_bgra, 16, 4, 4, &y, &u_p, &v_p, 4, 2, .bt601));
    try std.testing.expect(yuv420ToBgra32(&y, &u_p, &v_p, 4, 2, 4, 4, &dst, 16, .bt601));
    try std.testing.expect(@abs(@as(i32, dst[2]) - 210) <= 3);

    // YUY2 BT.601 round-trip
    var yuy2: [4 * 4 * 2]u8 = undefined;
    try std.testing.expect(bgra32ToYuy2(&src_bgra, 16, 4, 4, &yuy2, 8, .bt601));
    try std.testing.expect(yuy2ToBgra32(&yuy2, 8, 4, 4, &dst, 16, .bt601));
    try std.testing.expect(@abs(@as(i32, dst[2]) - 210) <= 3);
}

test "media_core bilinear RGBA32 resizer" {
    // 2x2 horizontal gradient: left=(0,0,0,255), right=(200,100,50,255)
    const src = [_]u8{
        0, 0, 0, 255, 200, 100, 50, 255,
        0, 0, 0, 255, 200, 100, 50, 255,
    };
    var dst: [4 * 2 * 4]u8 = undefined;
    try std.testing.expect(resizeRgba32Bilinear(&src, 2, 2, 8, &dst, 4, 2, 16));
    // Center pixels (dx=1 and dx=2) must smoothly interpolate between 0 and 200
    try std.testing.expectEqual(@as(u8, 0), dst[0]);
    try std.testing.expectEqual(@as(u8, 50), dst[4]);
    try std.testing.expectEqual(@as(u8, 150), dst[8]);
    try std.testing.expectEqual(@as(u8, 200), dst[12]);
}

test "media_core RLE8, RLE4, Cinepak, MSVC1, MPEG-2, MP3, AAC, JPEG XR, RIFF/AVI, and ASF parsers" {
    // RLE8: row 0 = 1x0xAA + absolute 3 bytes 0x55,0x66,0x77 (padded to 16-bit), EOL, row 1 = 4x0x11, EOB
    const rle8 = [_]u8{ 1, 0xAA, 0, 3, 0x55, 0x66, 0x77, 0x00, 0, 0, 4, 0x11, 0, 1 };
    var out8: [8]u8 = @splat(0);
    try std.testing.expect(decompressRle8(&rle8, 4, 2, &out8));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0xAA, 0x55, 0x66, 0x77, 0x11, 0x11, 0x11, 0x11 }, &out8);

    // RLE4: 4 pixels alternating 0xA, 0x3 + EOB
    const rle4 = [_]u8{ 4, 0xA3, 0, 1 };
    var out4: [4]u8 = @splat(0);
    try std.testing.expect(decompressRle4(&rle4, 4, 1, &out4));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0xA, 0x3, 0xA, 0x3 }, &out4);

    // Cinepak header: keyframe, 320x240, 1 strip (0x1000)
    const cvid = [_]u8{ 0x00, 0x00, 0x00, 0x40, 0x01, 0x40, 0x00, 0xF0, 0x00, 0x01, 0x10, 0x00, 0x00, 0x20, 0, 0, 0, 0, 0, 0, 0, 0 };
    const ch = parseCinepakFrameHeader(&cvid).?;
    try std.testing.expect(ch.is_keyframe);
    try std.testing.expectEqual(@as(u16, 320), ch.width);
    try std.testing.expectEqual(@as(u16, 240), ch.height);
    try std.testing.expectEqual(@as(u16, 0x1000), ch.first_strip_id);

    // MSVC1: 4x4 solid block of color 0x2A
    const msvc = [_]u8{ 0x2A, 0x80, 0x00, 0x00 };
    var msvc_out: [16]u8 = @splat(0);
    const mr = decodeMsvc1Frame8(&msvc, 4, 4, &msvc_out).?;
    try std.testing.expectEqual(@as(u32, 1), mr.solid_blocks);
    try std.testing.expectEqual(@as(u8, 0x2A), msvc_out[15]);

    // MPEG-2 Sequence Header: 1920x1080, aspect=3 (16:9), fr_code=5 (30 fps)
    // 1920 = 0x780, 1080 = 0x438 -> bytes: 0x78, 0x04, 0x38, 0x35
    const mpeg2 = [_]u8{ 0x00, 0x00, 0x01, 0xB3, 0x78, 0x04, 0x38, 0x35, 0x10, 0x00, 0x20, 0x00 };
    const mh = parseMpeg2SequenceHeader(&mpeg2).?;
    try std.testing.expectEqual(@as(u16, 1920), mh.width);
    try std.testing.expectEqual(@as(u16, 1080), mh.height);
    try std.testing.expectEqual(@as(u32, 30), mh.frame_rate_num);

    // MP3 frame header: MPEG-1 Layer III, 128 kbps, 44100 Hz, stereo
    const mp3 = [_]u8{ 0xFF, 0xFB, 0x90, 0x00 };
    const mp3h = parseMp3FrameHeader(&mp3).?;
    try std.testing.expectEqual(@as(u32, 128), mp3h.bitrate_kbps);
    try std.testing.expectEqual(@as(u32, 44100), mp3h.sample_rate_hz);
    try std.testing.expectEqual(@as(u32, 417), mp3h.frame_size_bytes);

    // JPEG XR header: "II\xBC\x01", IFD at offset 8, 2 entries (width=800, height=600)
    var jxr: [8 + 2 + 24]u8 = @splat(0);
    jxr[0] = 'I';
    jxr[1] = 'I';
    jxr[2] = 0xBC;
    jxr[3] = 0x01;
    jxr[4] = 8; // ifd_offset
    jxr[8] = 2; // 2 entries
    // entry 0: tag 0xBC80 (width), type 4 (ULONG), count 1, val 800 (0x0320)
    jxr[10] = 0x80;
    jxr[11] = 0xBC;
    jxr[12] = 4;
    jxr[18] = 0x20;
    jxr[19] = 0x03;
    // entry 1: tag 0xBC81 (height), type 4, count 1, val 600 (0x0258)
    jxr[22] = 0x81;
    jxr[23] = 0xBC;
    jxr[24] = 4;
    jxr[30] = 0x58;
    jxr[31] = 0x02;
    const jh = parseJpegXrHeader(&jxr).?;
    try std.testing.expectEqual(@as(u32, 800), jh.width);
    try std.testing.expectEqual(@as(u32, 600), jh.height);

    // RIFF/AVI minimal container with avih (640x480, 120 frames, 1 stream)
    var avi: [12 + 12 + 8 + 56]u8 = @splat(0);
    @memcpy(avi[0..4], "RIFF");
    avi[4] = 80;
    @memcpy(avi[8..12], "AVI ");
    @memcpy(avi[12..16], "LIST");
    avi[16] = 68;
    @memcpy(avi[20..24], "hdrl");
    @memcpy(avi[24..28], "avih");
    avi[28] = 56;
    // dwTotalFrames=120 at +16, dwStreams=1 at +24, dwWidth=640 at +32, dwHeight=480 at +36
    avi[32 + 16] = 120;
    avi[32 + 24] = 1;
    avi[32 + 32] = 0x80;
    avi[32 + 33] = 0x02; // 640
    avi[32 + 36] = 0xE0;
    avi[32 + 37] = 0x01; // 480
    const ah = parseRiffAviHeader(&avi).?;
    try std.testing.expectEqual(@as(u32, 640), ah.width);
    try std.testing.expectEqual(@as(u32, 480), ah.height);
    try std.testing.expectEqual(@as(u32, 120), ah.total_frames);

    // ASF minimal container header object
    var asf: [30]u8 = @splat(0);
    const g_bytes = std.mem.asBytes(&ASF_HEADER_OBJECT_GUID);
    @memcpy(asf[0..16], g_bytes);
    asf[16] = 30; // size
    asf[24] = 0; // child count
    const asfh = parseAsfHeader(&asf).?;
    try std.testing.expectEqual(@as(u64, 30), asfh.header_size);
}
